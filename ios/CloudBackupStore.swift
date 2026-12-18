// Zsound iOS: cross-reinstall persistence (Keychain local + iCloud Keychain synchronizable + NSUbiquitousKeyValueStore best-effort)
// plus portable .zsound / .json backup envelope compatible with Android.
// No heavy audio files are stored in the cloud — only the lightweight downloadedTrackManifest metadata list.
import Foundation
import Security

struct ZsoundPortableBackup: Codable, Sendable {
    var schemaVersion: Int = 4
    var userId: String = ""
    var updatedAt: Date = Date()
    var theme: String? = nil
    var likes: [Track] = []
    var recents: [Track] = []
    var recentCols: [CollectionItem] = []
    var playlists: [LocalPlaylist] = []
    var saved: [CollectionItem] = []
    var searches: [String] = []
    var recentSearchItems: [RecentSearchItem] = []
    var playCounts: [String: Int] = [:]
    var artistPlayCounts: [String: Int] = [:]
    var totalListeningSeconds: Int = 0
    var playLog: [PlayRecord] = []
    var skippedTracks: [String: Int] = [:]
    var skippedArtists: [String: Int] = [:]
    var dislikedTrackIds: [String] = []
    var recommendationState: RecommendationState = RecommendationState()
    var preferences: UserPreferencesSnapshot? = nil
    var downloadedTrackManifest: [Track] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        userId = try c.decodeIfPresent(String.self, forKey: .userId) ?? ""
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        theme = try c.decodeIfPresent(String.self, forKey: .theme)
        likes = try c.decodeIfPresent([Track].self, forKey: .likes) ?? []
        recents = try c.decodeIfPresent([Track].self, forKey: .recents) ?? []
        recentCols = try c.decodeIfPresent([CollectionItem].self, forKey: .recentCols) ?? []
        playlists = try c.decodeIfPresent([LocalPlaylist].self, forKey: .playlists) ?? []
        saved = try c.decodeIfPresent([CollectionItem].self, forKey: .saved) ?? []
        searches = try c.decodeIfPresent([String].self, forKey: .searches) ?? []
        recentSearchItems = try c.decodeIfPresent([RecentSearchItem].self, forKey: .recentSearchItems) ?? []
        playCounts = try c.decodeIfPresent([String: Int].self, forKey: .playCounts) ?? [:]
        artistPlayCounts = try c.decodeIfPresent([String: Int].self, forKey: .artistPlayCounts) ?? [:]
        totalListeningSeconds = try c.decodeIfPresent(Int.self, forKey: .totalListeningSeconds) ?? 0
        playLog = try c.decodeIfPresent([PlayRecord].self, forKey: .playLog) ?? []
        skippedTracks = try c.decodeIfPresent([String: Int].self, forKey: .skippedTracks) ?? [:]
        skippedArtists = try c.decodeIfPresent([String: Int].self, forKey: .skippedArtists) ?? [:]
        dislikedTrackIds = try c.decodeIfPresent([String].self, forKey: .dislikedTrackIds) ?? []
        recommendationState = try c.decodeIfPresent(RecommendationState.self, forKey: .recommendationState) ?? RecommendationState()
        preferences = try c.decodeIfPresent(UserPreferencesSnapshot.self, forKey: .preferences)
        downloadedTrackManifest = try c.decodeIfPresent([Track].self, forKey: .downloadedTrackManifest) ?? []
    }

    var hasMeaningfulData: Bool {
        !likes.isEmpty
            || !playlists.isEmpty
            || !saved.isEmpty
            || !recents.isEmpty
            || !playLog.isEmpty
            || !downloadedTrackManifest.isEmpty
    }
}

enum CloudBackupStore {
    private static let service = "app.zsound.proto.backup"
    private static let userIdAccount = "zs.userid.v1"
    private static let backupAccount = "zs.backup.zlib.v1"
    private static let kvsKey = "zs.backup.zlib.v1"
    private static let maxKeychainBytes = 480_000
    private static let maxKVSBytes = 900_000

    static func stableUserId() -> String {
        if let raw = readKeychain(account: userIdAccount, synchronizable: false),
           let id = String(data: raw, encoding: .utf8),
           !id.isEmpty {
            return id
        }
        if let raw = readKeychain(account: userIdAccount, synchronizable: true),
           let id = String(data: raw, encoding: .utf8),
           !id.isEmpty {
            writeKeychain(raw, account: userIdAccount, synchronizable: false)
            return id
        }
        let fresh = "zs-\(UUID().uuidString.lowercased())"
        if let data = fresh.data(using: .utf8) {
            writeKeychain(data, account: userIdAccount, synchronizable: false)
            writeKeychain(data, account: userIdAccount, synchronizable: true)
        }
        return fresh
    }

    /// Saves a compact zlib-compressed backup across local Keychain, iCloud Keychain (sync), and KVS (best-effort).
    static func save(_ backup: ZsoundPortableBackup) {
        var compact = backup
        if compact.userId.isEmpty {
            compact.userId = stableUserId()
        }
        // Trim oversized logs to keep Keychain & KVS well below platform quotas while preserving full user memory
        if compact.recents.count > 80 { compact.recents = Array(compact.recents.prefix(80)) }
        if compact.playLog.count > 400 { compact.playLog = Array(compact.playLog.suffix(400)) }
        if compact.recentSearchItems.count > 20 { compact.recentSearchItems = Array(compact.recentSearchItems.prefix(20)) }

        guard let compressed = encodeCompressed(compact) else { return }

        if compressed.count <= maxKeychainBytes {
            writeKeychain(compressed, account: backupAccount, synchronizable: false)
            writeKeychain(compressed, account: backupAccount, synchronizable: true)
        } else {
            // Secondary compaction pass (drop playLog details if library is huge)
            compact.playLog = []
            if let smaller = encodeCompressed(compact), smaller.count <= maxKeychainBytes {
                writeKeychain(smaller, account: backupAccount, synchronizable: false)
                writeKeychain(smaller, account: backupAccount, synchronizable: true)
            }
        }

        // Best-effort NSUbiquitousKeyValueStore (never requires entitlement failure handling)
        if compressed.count <= maxKVSBytes {
            let store = NSUbiquitousKeyValueStore.default
            store.set(compressed, forKey: kvsKey)
            store.synchronize()
        }
    }

    /// Loads the freshest available backup across iCloud Keychain, local Keychain, and KVS.
    static func loadLatestBackup() -> (backup: ZsoundPortableBackup, source: String)? {
        var candidates: [(ZsoundPortableBackup, String)] = []

        if let data = readKeychain(account: backupAccount, synchronizable: true),
           let decoded = decodeCompressed(data),
           decoded.hasMeaningfulData {
            candidates.append((decoded, "iCloud Keychain"))
        }

        if let data = readKeychain(account: backupAccount, synchronizable: false),
           let decoded = decodeCompressed(data),
           decoded.hasMeaningfulData {
            candidates.append((decoded, "Keychain"))
        }

        let kvs = NSUbiquitousKeyValueStore.default
        kvs.synchronize()
        if let data = kvs.data(forKey: kvsKey),
           let decoded = decodeCompressed(data),
           decoded.hasMeaningfulData {
            candidates.append((decoded, "iCloud"))
        }

        guard let best = candidates.max(by: { $0.0.updatedAt < $1.0.updatedAt }) else {
            return nil
        }
        return (best.0, best.1)
    }

    static func lastBackupDate() -> Date? {
        loadLatestBackup()?.backup.updatedAt
    }

    static func exportBackupFile(_ backup: ZsoundPortableBackup) throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(backup)
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        let fileName = "Zsound-backup-\(fmt.string(from: Date())).zsound"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func decodePortableData(_ data: Data) -> ZsoundPortableBackup? {
        let isoDecoder = JSONDecoder()
        isoDecoder.dateDecodingStrategy = .iso8601
        if let b = try? isoDecoder.decode(ZsoundPortableBackup.self, from: data) {
            return b
        }
        let defaultDecoder = JSONDecoder()
        if let b = try? defaultDecoder.decode(ZsoundPortableBackup.self, from: data) {
            return b
        }
        return decodeCompressed(data)
    }

    // MARK: - Compression

    private static func encodeCompressed(_ backup: ZsoundPortableBackup) -> Data? {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let raw = try? enc.encode(backup) else { return nil }
        return try? (raw as NSData).compressed(using: .zlib) as Data
    }

    private static func decodeCompressed(_ data: Data) -> ZsoundPortableBackup? {
        guard let raw = try? (data as NSData).decompressed(using: .zlib) as Data else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(ZsoundPortableBackup.self, from: raw)
    }

    // MARK: - Keychain helpers

    private static func baseQuery(account: String, synchronizable: Bool) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: synchronizable ? kCFBooleanTrue! : kCFBooleanFalse!,
        ]
    }

    private static func writeKeychain(_ data: Data, account: String, synchronizable: Bool) {
        var query = baseQuery(account: account, synchronizable: synchronizable)
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            _ = SecItemAdd(query as CFDictionary, nil)
        }
    }

    private static func readKeychain(account: String, synchronizable: Bool) -> Data? {
        var query = baseQuery(account: account, synchronizable: synchronizable)
        query[kSecReturnData as String] = kCFBooleanTrue!
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return data
    }
}
