// Zsound iOS: persistent user library, play log, skip profile, home cache, smart playlists & ZS algorithm settings.
import Foundation
import UIKit

struct UserPreferencesSnapshot: Codable, Hashable {
    var wifiQuality: String?
    var cellularQuality: String?
    var normalizeVolume: Bool?
    var autoplay: Bool?
    var preloadNext: Bool?
    var algoMode: String?
    var smartShuffle: Bool?
    var eqEnabled: Bool?
    var eqPreset: String?
    var eqBands: [Double]?
    var bassBoostDb: Double?
    var monoAudio: Bool?
    var crossfadeSeconds: Double?
    var playbackSpeed: Double?
    var dataSaver: Bool?
    var keepScreenAwakeLyrics: Bool?
    var offlineMode: Bool?
    var downloadQuality: String?
    var fridayRadarNotifications: Bool?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wifiQuality = try c.decodeIfPresent(String.self, forKey: .wifiQuality)
        cellularQuality = try c.decodeIfPresent(String.self, forKey: .cellularQuality)
        normalizeVolume = try c.decodeIfPresent(Bool.self, forKey: .normalizeVolume)
        autoplay = try c.decodeIfPresent(Bool.self, forKey: .autoplay)
        preloadNext = try c.decodeIfPresent(Bool.self, forKey: .preloadNext)
        algoMode = try c.decodeIfPresent(String.self, forKey: .algoMode)
        smartShuffle = try c.decodeIfPresent(Bool.self, forKey: .smartShuffle)
        eqEnabled = try c.decodeIfPresent(Bool.self, forKey: .eqEnabled)
        eqPreset = try c.decodeIfPresent(String.self, forKey: .eqPreset)
        eqBands = try c.decodeIfPresent([Double].self, forKey: .eqBands)
        bassBoostDb = try c.decodeIfPresent(Double.self, forKey: .bassBoostDb)
        monoAudio = try c.decodeIfPresent(Bool.self, forKey: .monoAudio)
        crossfadeSeconds = try c.decodeIfPresent(Double.self, forKey: .crossfadeSeconds)
        playbackSpeed = try c.decodeIfPresent(Double.self, forKey: .playbackSpeed)
        dataSaver = try c.decodeIfPresent(Bool.self, forKey: .dataSaver)
        keepScreenAwakeLyrics = try c.decodeIfPresent(Bool.self, forKey: .keepScreenAwakeLyrics)
        offlineMode = try c.decodeIfPresent(Bool.self, forKey: .offlineMode)
        downloadQuality = try c.decodeIfPresent(String.self, forKey: .downloadQuality)
        fridayRadarNotifications = try c.decodeIfPresent(Bool.self, forKey: .fridayRadarNotifications)
    }
}

private struct LibraryPayload: Codable {
    var schemaVersion: Int = 3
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
    var cachedHomeShelves: [Shelf] = []
    var cachedHomeAt: Date? = nil
    var dislikedTrackIds: [String] = []
    var discoverWeeklyWeek: Int? = nil
    var discoverWeeklyTracks: [Track] = []
    var preferencesSnapshot: UserPreferencesSnapshot? = nil
    var recommendationState: RecommendationState = RecommendationState()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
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
        cachedHomeShelves = try c.decodeIfPresent([Shelf].self, forKey: .cachedHomeShelves) ?? []
        cachedHomeAt = try c.decodeIfPresent(Date.self, forKey: .cachedHomeAt)
        dislikedTrackIds = try c.decodeIfPresent([String].self, forKey: .dislikedTrackIds) ?? []
        discoverWeeklyWeek = try c.decodeIfPresent(Int.self, forKey: .discoverWeeklyWeek)
        discoverWeeklyTracks = try c.decodeIfPresent([Track].self, forKey: .discoverWeeklyTracks) ?? []
        preferencesSnapshot = try c.decodeIfPresent(UserPreferencesSnapshot.self, forKey: .preferencesSnapshot)
        recommendationState = try c.decodeIfPresent(RecommendationState.self, forKey: .recommendationState) ?? RecommendationState()
    }
}

@MainActor
final class LibraryStore: ObservableObject {
    @Published var likes: [Track] = []
    @Published var recents: [Track] = []
    @Published var recentCols: [CollectionItem] = []
    @Published var playlists: [LocalPlaylist] = []
    @Published var saved: [CollectionItem] = []
    @Published var searches: [String] = []
    @Published var recentSearchItems: [RecentSearchItem] = []
    @Published var playCounts: [String: Int] = [:]
    @Published var artistPlayCounts: [String: Int] = [:]
    var totalListeningSeconds: Int = 0
    @Published var playLog: [PlayRecord] = []
    @Published var skippedTracks: [String: Int] = [:]
    @Published var skippedArtists: [String: Int] = [:]
    @Published var cachedHomeShelves: [Shelf] = []
    @Published var cachedHomeAt: Date?
    @Published var dislikedTrackIds: [String] = []
    @Published var discoverWeeklyWeek: Int?
    @Published var discoverWeeklyTracks: [Track] = []
    @Published var recommendationState = RecommendationState()
    @Published var pendingRedownloadTracks: [Track] = []
    @Published var restoredToastPending: Bool = false
    @Published var lastCloudBackupAt: Date? = nil
    @Published var lastRestoreSource: String? = nil

    private var downloadedManifestProvider: (() -> [Track])?
    private var localUserId: String = ""

    // Audio, playback & ZS algorithm preferences
    @Published var wifiQuality: AudioQuality {
        didSet { UserDefaults.standard.set(wifiQuality.rawValue, forKey: "zs.wifiQuality"); onPrefChanged() }
    }
    @Published var cellularQuality: AudioQuality {
        didSet { UserDefaults.standard.set(cellularQuality.rawValue, forKey: "zs.cellularQuality"); onPrefChanged() }
    }
    @Published var normalizeVolume: Bool {
        didSet { UserDefaults.standard.set(normalizeVolume, forKey: "zs.normalizeVolume"); onPrefChanged() }
    }
    @Published var autoplay: Bool {
        didSet { UserDefaults.standard.set(autoplay, forKey: "zs.autoplay"); onPrefChanged() }
    }
    @Published var preloadNext: Bool {
        didSet { UserDefaults.standard.set(preloadNext, forKey: "zs.preloadNext"); onPrefChanged() }
    }
    @Published var algoMode: AlgoMode {
        didSet { UserDefaults.standard.set(algoMode.rawValue, forKey: "zs.algoMode"); onPrefChanged() }
    }
    @Published var smartShuffle: Bool {
        didSet { UserDefaults.standard.set(smartShuffle, forKey: "zs.smartShuffle"); onPrefChanged() }
    }
    @Published var eqEnabled: Bool {
        didSet { UserDefaults.standard.set(eqEnabled, forKey: "zs.eqEnabled"); onPrefChanged() }
    }
    @Published var eqPreset: EQPreset {
        didSet { UserDefaults.standard.set(eqPreset.rawValue, forKey: "zs.eqPreset"); onPrefChanged() }
    }
    @Published var eqBands: [Double] {
        didSet { UserDefaults.standard.set(eqBands, forKey: "zs.eqBands"); onPrefChanged() }
    }
    @Published var bassBoostDb: Double {
        didSet { UserDefaults.standard.set(bassBoostDb, forKey: "zs.bassBoost"); onPrefChanged() }
    }
    @Published var monoAudio: Bool {
        didSet { UserDefaults.standard.set(monoAudio, forKey: "zs.monoAudio"); onPrefChanged() }
    }
    @Published var crossfadeSeconds: Double {
        didSet { UserDefaults.standard.set(crossfadeSeconds, forKey: "zs.crossfade"); onPrefChanged() }
    }
    @Published var playbackSpeed: Double {
        didSet { UserDefaults.standard.set(playbackSpeed, forKey: "zs.speed"); onPrefChanged() }
    }
    @Published var dataSaver: Bool {
        didSet { UserDefaults.standard.set(dataSaver, forKey: "zs.dataSaver"); onPrefChanged() }
    }
    @Published var keepScreenAwakeLyrics: Bool {
        didSet { UserDefaults.standard.set(keepScreenAwakeLyrics, forKey: "zs.awakeLyrics"); onPrefChanged() }
    }
    @Published var offlineMode: Bool {
        didSet { UserDefaults.standard.set(offlineMode, forKey: "zs.offlineMode"); onPrefChanged() }
    }
    @Published var downloadQuality: AudioQuality {
        didSet { UserDefaults.standard.set(downloadQuality.rawValue, forKey: "zs.downloadQuality"); onPrefChanged() }
    }
    @Published var fridayRadarNotifications: Bool {
        didSet { UserDefaults.standard.set(fridayRadarNotifications, forKey: "zs.fridayRadarNotif"); onPrefChanged() }
    }

    private let fileURL: URL
    private let backupURL: URL
    private var saveWorkItem: DispatchWorkItem?
    private var isBootstrapping = true
    private var loadBlockedOverwrite = false
    private var dataVersion: Int = 0
    private var dayClusterCache: (day: Int, sig: Int, clusters: [MixCluster])?
    private var cachedDefaultProfile: (ver: Int, profile: ListenerProfile)?
    private var cachedTopAffinities: (ver: Int, limit: Int, stats: [ArtistAffinityStat])?
    private var cachedOnRepeat: (ver: Int, tracks: [Track])?
    private var cachedMoment: (ver: Int, moment: DayMoment, tracks: [Track])?
    private var cachedForgotten: (ver: Int, tracks: [Track])?

    private static let prefsSnapshotKey = "zs.prefs.v1"

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        var dir = appSupport.appendingPathComponent("Zsound", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = false
        try? dir.setResourceValues(rv)

        let primaryURL = dir.appendingPathComponent("library.json")
        let fallbackURL = dir.appendingPathComponent("library.backup.json")
        self.fileURL = primaryURL
        self.backupURL = fallbackURL

        let loadedResult = Self.readDiskPayload(primary: primaryURL, backup: fallbackURL)
        self.loadBlockedOverwrite = loadedResult.blockedOverwrite
        self.localUserId = CloudBackupStore.stableUserId()
        let hasLocalFile = loadedResult.payload != nil
        var restoredThemeRaw: String? = nil

        let udSnapshot: UserPreferencesSnapshot? = {
            guard let data = UserDefaults.standard.data(forKey: Self.prefsSnapshotKey) else { return nil }
            return try? JSONDecoder().decode(UserPreferencesSnapshot.self, from: data)
        }()
        let fileSnap = loadedResult.payload?.preferencesSnapshot
        var cloudBackup: ZsoundPortableBackup? = nil
        var cloudSource: String? = nil
        if !hasLocalFile && !loadedResult.blockedOverwrite {
            if let hit = CloudBackupStore.loadLatestBackup() {
                cloudBackup = hit.backup
                cloudSource = hit.source
                restoredThemeRaw = hit.backup.theme
            }
        }
        let cloudSnap = cloudBackup?.preferences
        let snap = udSnapshot ?? fileSnap ?? cloudSnap

        let wifiRaw = UserDefaults.standard.string(forKey: "zs.wifiQuality")
            ?? snap?.wifiQuality
            ?? fileSnap?.wifiQuality
            ?? AudioQuality.zs.rawValue
        self.wifiQuality = AudioQuality(rawValue: wifiRaw) ?? .zs

        let cellRaw = UserDefaults.standard.string(forKey: "zs.cellularQuality")
            ?? snap?.cellularQuality
            ?? fileSnap?.cellularQuality
            ?? AudioQuality.auto.rawValue
        self.cellularQuality = AudioQuality(rawValue: cellRaw) ?? .auto

        self.normalizeVolume = UserDefaults.standard.object(forKey: "zs.normalizeVolume") as? Bool
            ?? snap?.normalizeVolume ?? fileSnap?.normalizeVolume ?? true
        self.autoplay = UserDefaults.standard.object(forKey: "zs.autoplay") as? Bool
            ?? snap?.autoplay ?? fileSnap?.autoplay ?? true
        self.preloadNext = UserDefaults.standard.object(forKey: "zs.preloadNext") as? Bool
            ?? snap?.preloadNext ?? fileSnap?.preloadNext ?? true

        let algoRaw = UserDefaults.standard.string(forKey: "zs.algoMode")
            ?? snap?.algoMode ?? fileSnap?.algoMode ?? AlgoMode.balanced.rawValue
        self.algoMode = AlgoMode(rawValue: algoRaw) ?? .balanced

        self.smartShuffle = UserDefaults.standard.object(forKey: "zs.smartShuffle") as? Bool
            ?? snap?.smartShuffle ?? fileSnap?.smartShuffle ?? false
        self.eqEnabled = UserDefaults.standard.object(forKey: "zs.eqEnabled") as? Bool
            ?? snap?.eqEnabled ?? fileSnap?.eqEnabled ?? false

        let eqRaw = UserDefaults.standard.string(forKey: "zs.eqPreset")
            ?? snap?.eqPreset ?? fileSnap?.eqPreset ?? EQPreset.flat.rawValue
        let initialPreset = EQPreset(rawValue: eqRaw) ?? .flat
        self.eqPreset = initialPreset

        let storedBands = (UserDefaults.standard.array(forKey: "zs.eqBands") as? [Double])
            ?? snap?.eqBands ?? fileSnap?.eqBands
        self.eqBands = (storedBands?.count == 6) ? storedBands! : initialPreset.bands

        self.bassBoostDb = UserDefaults.standard.object(forKey: "zs.bassBoost") as? Double
            ?? snap?.bassBoostDb ?? fileSnap?.bassBoostDb ?? 0.0
        self.monoAudio = UserDefaults.standard.object(forKey: "zs.monoAudio") as? Bool
            ?? snap?.monoAudio ?? fileSnap?.monoAudio ?? false
        self.crossfadeSeconds = UserDefaults.standard.object(forKey: "zs.crossfade") as? Double
            ?? snap?.crossfadeSeconds ?? fileSnap?.crossfadeSeconds ?? 0.0

        let spd = UserDefaults.standard.object(forKey: "zs.speed") as? Double
            ?? snap?.playbackSpeed ?? fileSnap?.playbackSpeed ?? 1.0
        self.playbackSpeed = (0.5...2.0).contains(spd) ? spd : 1.0
        self.dataSaver = UserDefaults.standard.object(forKey: "zs.dataSaver") as? Bool
            ?? snap?.dataSaver ?? fileSnap?.dataSaver ?? false
        self.keepScreenAwakeLyrics = UserDefaults.standard.object(forKey: "zs.awakeLyrics") as? Bool
            ?? snap?.keepScreenAwakeLyrics ?? fileSnap?.keepScreenAwakeLyrics ?? true
        self.offlineMode = UserDefaults.standard.object(forKey: "zs.offlineMode") as? Bool
            ?? snap?.offlineMode ?? fileSnap?.offlineMode ?? false
        let dlRaw = UserDefaults.standard.string(forKey: "zs.downloadQuality")
            ?? snap?.downloadQuality
            ?? fileSnap?.downloadQuality
            ?? AudioQuality.zs.rawValue
        let parsedDl = AudioQuality(rawValue: dlRaw) ?? .zs
        self.downloadQuality = parsedDl == .auto ? .zs : parsedDl
        self.fridayRadarNotifications = UserDefaults.standard.object(forKey: "zs.fridayRadarNotif") as? Bool
            ?? snap?.fridayRadarNotifications ?? fileSnap?.fridayRadarNotifications ?? false

        if let payload = loadedResult.payload {
            applyPayload(payload)
            self.lastCloudBackupAt = CloudBackupStore.lastBackupDate()
        } else if let cloud = cloudBackup {
            applyPortableBackup(cloud, replaceAll: true)
            self.pendingRedownloadTracks = cloud.downloadedTrackManifest
            self.restoredToastPending = true
            self.lastRestoreSource = cloudSource
            self.lastCloudBackupAt = cloud.updatedAt
            if let restoredThemeRaw {
                UserDefaults.standard.set(restoredThemeRaw, forKey: "zs.theme")
            }
        }

        self.isBootstrapping = false
        persistPreferencesSnapshot()
        if cloudBackup != nil {
            flushToDisk()
        }

        for note in [
            UIApplication.willResignActiveNotification,
            UIApplication.didEnterBackgroundNotification,
            UIApplication.willTerminateNotification,
        ] {
            NotificationCenter.default.addObserver(forName: note, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.flushToDisk() }
            }
        }
    }

    // MARK: - Persistence

    private static func readDiskPayload(primary: URL, backup: URL) -> (payload: LibraryPayload?, blockedOverwrite: Bool) {
        let primaryData = try? Data(contentsOf: primary)
        if let primaryData, let p = try? JSONDecoder().decode(LibraryPayload.self, from: primaryData) {
            return (p, false)
        }
        let backupData = try? Data(contentsOf: backup)
        if let backupData, let b = try? JSONDecoder().decode(LibraryPayload.self, from: backupData) {
            return (b, false)
        }
        let hasCorruptNonEmpty = (primaryData?.count ?? 0) > 16 || (backupData?.count ?? 0) > 16
        return (nil, hasCorruptNonEmpty)
    }

    private func applyPayload(_ payload: LibraryPayload) {
        likes = payload.likes
        recents = payload.recents
        recentCols = payload.recentCols
        playlists = payload.playlists
        saved = payload.saved
        searches = payload.searches
        if payload.recentSearchItems.isEmpty && !payload.searches.isEmpty {
            recentSearchItems = payload.searches.map { RecentSearchItem(query: $0) }
        } else {
            recentSearchItems = payload.recentSearchItems
        }
        playCounts = payload.playCounts
        artistPlayCounts = payload.artistPlayCounts
        totalListeningSeconds = payload.totalListeningSeconds
        playLog = payload.playLog
        skippedTracks = payload.skippedTracks
        skippedArtists = payload.skippedArtists
        cachedHomeShelves = payload.cachedHomeShelves
        cachedHomeAt = payload.cachedHomeAt
        dislikedTrackIds = payload.dislikedTrackIds
        discoverWeeklyWeek = payload.discoverWeeklyWeek
        discoverWeeklyTracks = payload.discoverWeeklyTracks
        recommendationState = payload.recommendationState
        dataVersion += 1
    }

    private func currentPreferencesSnapshot() -> UserPreferencesSnapshot {
        var s = UserPreferencesSnapshot()
        s.wifiQuality = wifiQuality.rawValue
        s.cellularQuality = cellularQuality.rawValue
        s.normalizeVolume = normalizeVolume
        s.autoplay = autoplay
        s.preloadNext = preloadNext
        s.algoMode = algoMode.rawValue
        s.smartShuffle = smartShuffle
        s.eqEnabled = eqEnabled
        s.eqPreset = eqPreset.rawValue
        s.eqBands = eqBands
        s.bassBoostDb = bassBoostDb
        s.monoAudio = monoAudio
        s.crossfadeSeconds = crossfadeSeconds
        s.playbackSpeed = playbackSpeed
        s.dataSaver = dataSaver
        s.keepScreenAwakeLyrics = keepScreenAwakeLyrics
        s.offlineMode = offlineMode
        s.downloadQuality = downloadQuality.rawValue
        s.fridayRadarNotifications = fridayRadarNotifications
        return s
    }

    private func onPrefChanged() {
        guard !isBootstrapping else { return }
        persistPreferencesSnapshot()
        scheduleSave()
    }

    private func persistPreferencesSnapshot() {
        let snap = currentPreferencesSnapshot()
        if let data = try? JSONEncoder().encode(snap) {
            UserDefaults.standard.set(data, forKey: Self.prefsSnapshotKey)
        }
    }

    private func buildPayload() -> LibraryPayload {
        var payload = LibraryPayload()
        payload.schemaVersion = 3
        payload.likes = likes
        payload.recents = recents
        payload.recentCols = recentCols
        payload.playlists = playlists
        payload.saved = saved
        payload.searches = searches
        payload.recentSearchItems = recentSearchItems
        payload.playCounts = playCounts
        payload.artistPlayCounts = artistPlayCounts
        payload.totalListeningSeconds = totalListeningSeconds
        payload.playLog = playLog
        payload.skippedTracks = skippedTracks
        payload.skippedArtists = skippedArtists
        payload.cachedHomeShelves = cachedHomeShelves
        payload.cachedHomeAt = cachedHomeAt
        payload.dislikedTrackIds = dislikedTrackIds
        payload.discoverWeeklyWeek = discoverWeeklyWeek
        payload.discoverWeeklyTracks = discoverWeeklyTracks
        payload.preferencesSnapshot = currentPreferencesSnapshot()
        payload.recommendationState = recommendationState
        return payload
    }

    func attachManifestProvider(_ provider: @escaping () -> [Track]) {
        downloadedManifestProvider = provider
    }

    func syncDownloadedManifest(_ tracks: [Track]) {
        let downloadedIds = Set(tracks.map(\.id))
        pendingRedownloadTracks.removeAll { downloadedIds.contains($0.id) }
        scheduleCloudBackup(manifestOverride: tracks)
    }

    func clearPendingRedownloads() {
        pendingRedownloadTracks = []
    }

    func buildPortableBackup(manifestOverride: [Track]? = nil) -> ZsoundPortableBackup {
        var b = ZsoundPortableBackup()
        b.schemaVersion = 4
        b.userId = localUserId.isEmpty ? CloudBackupStore.stableUserId() : localUserId
        b.updatedAt = Date()
        b.theme = UserDefaults.standard.string(forKey: "zs.theme") ?? AppTheme.zsound.rawValue
        b.likes = likes
        b.recents = recents
        b.recentCols = recentCols
        b.playlists = playlists
        b.saved = saved
        b.searches = searches
        b.recentSearchItems = recentSearchItems
        b.playCounts = playCounts
        b.artistPlayCounts = artistPlayCounts
        b.totalListeningSeconds = totalListeningSeconds
        b.playLog = playLog
        b.skippedTracks = skippedTracks
        b.skippedArtists = skippedArtists
        b.dislikedTrackIds = dislikedTrackIds
        b.recommendationState = recommendationState
        b.preferences = currentPreferencesSnapshot()
        b.downloadedTrackManifest = manifestOverride ?? downloadedManifestProvider?() ?? pendingRedownloadTracks
        return b
    }

    private func scheduleCloudBackup(manifestOverride: [Track]? = nil) {
        guard !isBootstrapping, !loadBlockedOverwrite else { return }
        let backup = buildPortableBackup(manifestOverride: manifestOverride)
        guard backup.hasMeaningfulData else { return }
        lastCloudBackupAt = backup.updatedAt
        DispatchQueue.global(qos: .utility).async {
            CloudBackupStore.save(backup)
        }
    }

    private func applyPortableBackup(_ b: ZsoundPortableBackup, replaceAll: Bool) {
        if replaceAll {
            likes = b.likes
            recents = b.recents
            recentCols = b.recentCols
            playlists = b.playlists
            saved = b.saved
            searches = b.searches
            recentSearchItems = b.recentSearchItems.isEmpty
                ? b.searches.map { RecentSearchItem(query: $0) }
                : b.recentSearchItems
            playCounts = b.playCounts
            artistPlayCounts = b.artistPlayCounts
            totalListeningSeconds = b.totalListeningSeconds
            playLog = b.playLog
            skippedTracks = b.skippedTracks
            skippedArtists = b.skippedArtists
            dislikedTrackIds = b.dislikedTrackIds
            recommendationState = b.recommendationState
        } else {
            let existingLikeIds = Set(likes.map(\.id))
            for t in b.likes.reversed() where !existingLikeIds.contains(t.id) {
                likes.insert(t, at: 0)
            }
            let existingPlIds = Set(playlists.map(\.id))
            for pl in b.playlists where !existingPlIds.contains(pl.id) {
                playlists.append(pl)
            }
            let existingSavedIds = Set(saved.map(\.id))
            for s in b.saved where !existingSavedIds.contains(s.id) {
                saved.append(s)
            }
            let existingRecentIds = Set(recents.map(\.id))
            for r in b.recents where !existingRecentIds.contains(r.id) {
                recents.append(r)
            }
            if recents.count > 120 { recents = Array(recents.prefix(120)) }
            for id in b.dislikedTrackIds where !dislikedTrackIds.contains(id) {
                dislikedTrackIds.append(id)
            }
            playLog.append(contentsOf: b.playLog)
            if playLog.count > 2000 { playLog = Array(playLog.suffix(2000)) }
        }
        if let prefs = b.preferences {
            applyPreferencesSnapshot(prefs)
        }
        dataVersion += 1
    }

    private func applyPreferencesSnapshot(_ snap: UserPreferencesSnapshot) {
        if let v = snap.wifiQuality, let q = AudioQuality(rawValue: v) { wifiQuality = q }
        if let v = snap.cellularQuality, let q = AudioQuality(rawValue: v) { cellularQuality = q }
        if let v = snap.normalizeVolume { normalizeVolume = v }
        if let v = snap.autoplay { autoplay = v }
        if let v = snap.preloadNext { preloadNext = v }
        if let v = snap.algoMode, let m = AlgoMode(rawValue: v) { algoMode = m }
        if let v = snap.smartShuffle { smartShuffle = v }
        if let v = snap.eqEnabled { eqEnabled = v }
        if let v = snap.eqPreset, let p = EQPreset(rawValue: v) { eqPreset = p }
        if let v = snap.eqBands, v.count == 6 { eqBands = v }
        if let v = snap.bassBoostDb { bassBoostDb = v }
        if let v = snap.monoAudio { monoAudio = v }
        if let v = snap.crossfadeSeconds { crossfadeSeconds = v }
        if let v = snap.playbackSpeed, (0.5...2.0).contains(v) { playbackSpeed = v }
        if let v = snap.dataSaver { dataSaver = v }
        if let v = snap.keepScreenAwakeLyrics { keepScreenAwakeLyrics = v }
        if let v = snap.offlineMode { offlineMode = v }
        if let v = snap.downloadQuality, let q = AudioQuality(rawValue: v), q != .auto { downloadQuality = q }
        if let v = snap.fridayRadarNotifications { fridayRadarNotifications = v }
    }

    @discardableResult
    func importPortableBackup(_ data: Data, existingOfflineIds: Set<String> = []) -> (likes: Int, playlists: Int, pendingDownloads: Int)? {
        guard let backup = CloudBackupStore.decodePortableData(data) else { return nil }
        let beforeLikes = likes.count
        let beforePl = playlists.count
        applyPortableBackup(backup, replaceAll: false)
        let missing = backup.downloadedTrackManifest.filter { !existingOfflineIds.contains($0.id) }
        if !missing.isEmpty {
            let curIds = Set(pendingRedownloadTracks.map(\.id))
            pendingRedownloadTracks.append(contentsOf: missing.filter { !curIds.contains($0.id) })
        }
        scheduleSave()
        return (max(0, likes.count - beforeLikes), max(0, playlists.count - beforePl), missing.count)
    }

    private func scheduleSave() {
        guard !loadBlockedOverwrite else { return }
        saveWorkItem?.cancel()
        let payload = buildPayload()
        let backup = buildPortableBackup()
        let url = fileURL
        let bak = backupURL
        let work = DispatchWorkItem {
            guard let data = try? JSONEncoder().encode(payload) else { return }
            try? data.write(to: url, options: .atomic)
            try? data.write(to: bak, options: .atomic)
            if backup.hasMeaningfulData {
                CloudBackupStore.save(backup)
            }
        }
        saveWorkItem = work
        if backup.hasMeaningfulData {
            lastCloudBackupAt = backup.updatedAt
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func flushToDisk() {
        persistPreferencesSnapshot()
        guard !loadBlockedOverwrite else { return }
        saveWorkItem?.cancel()
        saveWorkItem = nil
        let payload = buildPayload()
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: fileURL, options: .atomic)
            try? data.write(to: backupURL, options: .atomic)
        }
        let backup = buildPortableBackup()
        if backup.hasMeaningfulData {
            lastCloudBackupAt = backup.updatedAt
            DispatchQueue.global(qos: .utility).async {
                CloudBackupStore.save(backup)
            }
        }
    }

    // MARK: - Equalizer & Backup Helpers

    func selectEQPreset(_ preset: EQPreset) {
        eqPreset = preset
        if preset != .custom {
            eqBands = preset.bands
        }
        if preset != .flat {
            eqEnabled = true
        }
    }

    func setEQBand(_ index: Int, gainDb: Double) {
        guard eqBands.indices.contains(index) else { return }
        var updated = eqBands
        updated[index] = min(12.0, max(-12.0, gainDb))
        eqBands = updated
        eqPreset = .custom
        eqEnabled = true
    }

    func resetEQ() {
        eqBands = [0, 0, 0, 0, 0, 0]
        bassBoostDb = 0.0
        eqPreset = .flat
    }

    func exportBackupJSON() -> String? {
        var payload = LibraryPayload()
        payload.likes = likes
        payload.recents = recents
        payload.recentCols = recentCols
        payload.playlists = playlists
        payload.saved = saved
        payload.searches = searches
        payload.playCounts = playCounts
        payload.artistPlayCounts = artistPlayCounts
        payload.totalListeningSeconds = totalListeningSeconds
        payload.playLog = playLog
        payload.skippedTracks = skippedTracks
        payload.skippedArtists = skippedArtists
        payload.dislikedTrackIds = dislikedTrackIds
        guard let data = try? JSONEncoder().encode(payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    func importBackupJSON(_ raw: String) -> (likes: Int, playlists: Int)? {
        guard let data = raw.data(using: .utf8),
              let payload = try? JSONDecoder().decode(LibraryPayload.self, from: data)
        else { return nil }

        var addedLikes = 0
        let existingLikeIds = Set(likes.map(\.id))
        for t in payload.likes.reversed() where !existingLikeIds.contains(t.id) {
            likes.insert(t, at: 0)
            addedLikes += 1
        }

        var addedPlaylists = 0
        let existingPlIds = Set(playlists.map(\.id))
        for pl in payload.playlists where !existingPlIds.contains(pl.id) {
            playlists.append(pl)
            addedPlaylists += 1
        }

        let existingSavedIds = Set(saved.map(\.id))
        for s in payload.saved where !existingSavedIds.contains(s.id) {
            saved.append(s)
        }

        let existingRecentIds = Set(recents.map(\.id))
        for r in payload.recents where !existingRecentIds.contains(r.id) {
            recents.append(r)
        }
        if recents.count > 120 { recents = Array(recents.prefix(120)) }

        for rec in payload.playLog {
            playLog.append(rec)
        }
        if playLog.count > 2000 { playLog = Array(playLog.suffix(2000)) }

        for id in payload.dislikedTrackIds where !dislikedTrackIds.contains(id) {
            dislikedTrackIds.append(id)
        }

        dataVersion += 1
        scheduleSave()
        return (addedLikes, addedPlaylists)
    }

    // MARK: - Likes & Saved Collections

    func isLiked(_ trackId: String) -> Bool {
        likes.contains { $0.id == trackId }
    }

    @discardableResult
    func toggleLike(_ track: Track) -> Bool {
        Haptics.light()
        if isLiked(track.id) {
            likes.removeAll { $0.id == track.id }
            RecommendationEngine.recordLike(track: track, liked: false, state: &recommendationState)
            dataVersion += 1
            scheduleSave()
            return false
        } else {
            likes.insert(track, at: 0)
            RecommendationEngine.recordLike(track: track, liked: true, state: &recommendationState)
            dataVersion += 1
            scheduleSave()
            return true
        }
    }

    func isSaved(_ id: String) -> Bool {
        saved.contains { $0.id == id }
    }

    @discardableResult
    func toggleSave(_ item: CollectionItem) -> Bool {
        Haptics.light()
        if isSaved(item.id) {
            saved.removeAll { $0.id == item.id }
            dataVersion += 1
            scheduleSave()
            return false
        } else {
            saved.insert(item, at: 0)
            dataVersion += 1
            scheduleSave()
            return true
        }
    }

    // MARK: - History, Listening Log & Skip Learning

    func recordTrackPlay(_ track: Track) {
        recents.removeAll { $0.id == track.id }
        recents.insert(track, at: 0)
        if recents.count > 120 { recents = Array(recents.prefix(120)) }
        playCounts[track.id, default: 0] += 1
        let primaryArtist = track.artist.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? track.artist
        if !primaryArtist.isEmpty {
            artistPlayCounts[primaryArtist, default: 0] += 1
        }
        dataVersion += 1
        scheduleSave()
    }

    func recordListen(track: Track, seconds: Int) {
        guard seconds >= 1 else { return }
        playLog.append(PlayRecord(track: track, at: Date(), secs: seconds))
        if playLog.count > 2000 {
            playLog = Array(playLog.suffix(2000))
        }
        if seconds >= 30 || (track.seconds > 0 && Double(seconds) >= Double(track.seconds) * 0.6) {
            RecommendationEngine.recordFullListen(track: track, state: &recommendationState)
        }
        dataVersion += 1
        scheduleSave()
    }

    func recordSkip(track: Track) {
        skippedTracks[track.id, default: 0] += 1
        let artist = ZSAlgorithm.primaryArtist(track)
        if !artist.isEmpty {
            skippedArtists[artist, default: 0] += 1
        }
        RecommendationEngine.recordEarlySkip(track: track, state: &recommendationState)
        dataVersion += 1
        scheduleSave()
    }

    func resumeTracks(limit: Int = 16) -> [Track] {
        var out: [Track] = []
        var seen = Set<String>()
        for t in recents where !isDisliked(t.id) && seen.insert(t.id).inserted {
            out.append(t)
            if out.count >= limit { break }
        }
        return out
    }

    func topRecommendedArtists(limit: Int = 5) -> [String] {
        recommendationState.artistScores
            .map { ($0.key, RecommendationEngine.effectiveArtistScore($0.key, state: recommendationState)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map(\.0)
    }

    func resetSkips() {
        skippedTracks = [:]
        skippedArtists = [:]
        dataVersion += 1
        scheduleSave()
    }

    func isDisliked(_ trackId: String) -> Bool {
        dislikedTrackIds.contains(trackId)
    }

    @discardableResult
    func toggleDislike(_ track: Track) -> Bool {
        Haptics.light()
        if let idx = dislikedTrackIds.firstIndex(of: track.id) {
            dislikedTrackIds.remove(at: idx)
            dataVersion += 1
            scheduleSave()
            return false
        } else {
            dislikedTrackIds.insert(track.id, at: 0)
            let artist = ZSAlgorithm.primaryArtist(track)
            if !artist.isEmpty {
                skippedArtists[artist, default: 0] += 1
            }
            dataVersion += 1
            scheduleSave()
            return true
        }
    }

    func clearDisliked() {
        dislikedTrackIds = []
        dataVersion += 1
        scheduleSave()
    }

    func addListeningSeconds(_ seconds: Int) {
        guard seconds > 0 else { return }
        totalListeningSeconds += seconds
        if totalListeningSeconds % 15 == 0 {
            scheduleSave()
        }
    }

    func listenerProfile(session: SessionContext = SessionContext()) -> ListenerProfile {
        let isEmptySession = session.boostedArtists.isEmpty
            && session.penalizedArtists.isEmpty
            && session.playedIds.isEmpty
            && session.seedArtists.isEmpty
        if isEmptySession, let cached = cachedDefaultProfile, cached.ver == dataVersion {
            return cached.profile
        }
        let built = ZSAlgorithm.buildTasteProfile(
            log: playLog,
            likes: likes,
            playlists: playlists,
            saved: saved,
            recents: recents,
            skippedTracks: skippedTracks,
            skippedArtists: skippedArtists,
            dislikedTrackIds: Set(dislikedTrackIds),
            session: session
        )
        if isEmptySession {
            cachedDefaultProfile = (dataVersion, built)
        }
        return built
    }

    func topArtistAffinities(limit: Int = 6) -> [ArtistAffinityStat] {
        if let cached = cachedTopAffinities, cached.ver == dataVersion, cached.limit == limit {
            return cached.stats
        }
        let stats = ZSAlgorithm.topArtistAffinities(profile: listenerProfile(), log: playLog, likes: likes, recents: recents, limit: limit)
        cachedTopAffinities = (dataVersion, limit, stats)
        return stats
    }

    func topTasteSeed() -> (artistName: String, seed: Track)? {
        let stats = topArtistAffinities(limit: 4)
        let pool = likes + recents + playLog.reversed().map(\.track)
        let currentTopArtist = recents.first.map(ZSAlgorithm.primaryArtist) ?? ""
        for stat in stats {
            if stats.count > 1 && stat.key == currentTopArtist { continue }
            if let t = pool.first(where: { ZSAlgorithm.primaryArtist($0) == stat.key }) {
                return (stat.name, t)
            }
        }
        if let first = stats.first, let t = pool.first(where: { ZSAlgorithm.primaryArtist($0) == first.key }) {
            return (first.name, t)
        }
        return nil
    }

    func discoverWeeklySeeds() -> [Track] {
        let stats = topArtistAffinities(limit: 6)
        let pool = likes + recents + playLog.reversed().map(\.track)
        var seeds: [Track] = []
        var usedArtists = Set<String>()
        for stat in stats {
            if seeds.count >= 4 { break }
            if let t = pool.first(where: { ZSAlgorithm.primaryArtist($0) == stat.key }),
               !usedArtists.contains(stat.key) {
                usedArtists.insert(stat.key)
                seeds.append(t)
            }
        }
        for t in pool {
            if seeds.count >= 4 { break }
            let a = ZSAlgorithm.primaryArtist(t)
            if !a.isEmpty && !usedArtists.contains(a) {
                usedArtists.insert(a)
                seeds.append(t)
            }
        }
        return seeds
    }

    func saveDiscoverWeekly(_ tracks: [Track], week: Int) {
        discoverWeeklyWeek = week
        discoverWeeklyTracks = tracks
        scheduleSave()
    }

    func isDiscoverWeeklyFresh() -> Bool {
        discoverWeeklyWeek == ZSAlgorithm.localWeek() && !discoverWeeklyTracks.isEmpty
    }

    func rememberCollection(_ col: CollectionItem?) {
        guard let col, !col.id.isEmpty, col.kind == .album || col.kind == .playlist || col.kind == .artist else { return }
        recentCols.removeAll { $0.id == col.id }
        recentCols.insert(col, at: 0)
        if recentCols.count > 12 { recentCols = Array(recentCols.prefix(12)) }
        scheduleSave()
    }

    func addSearch(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searches.removeAll { $0.caseInsensitiveCompare(q) == .orderedSame }
        searches.insert(q, at: 0)
        if searches.count > 10 { searches = Array(searches.prefix(10)) }
        let entry = RecentSearchItem(query: q)
        recentSearchItems.removeAll { $0.id == entry.id }
        recentSearchItems.insert(entry, at: 0)
        if recentSearchItems.count > 20 { recentSearchItems = Array(recentSearchItems.prefix(20)) }
        loadBlockedOverwrite = false
        scheduleSave()
    }

    func recordSearchTrack(_ track: Track) {
        let entry = RecentSearchItem(track: track)
        recentSearchItems.removeAll { $0.id == entry.id }
        recentSearchItems.insert(entry, at: 0)
        if recentSearchItems.count > 20 { recentSearchItems = Array(recentSearchItems.prefix(20)) }
        loadBlockedOverwrite = false
        scheduleSave()
    }

    func recordSearchCollection(_ col: CollectionItem) {
        let entry = RecentSearchItem(collection: col)
        recentSearchItems.removeAll { $0.id == entry.id }
        recentSearchItems.insert(entry, at: 0)
        if recentSearchItems.count > 20 { recentSearchItems = Array(recentSearchItems.prefix(20)) }
        loadBlockedOverwrite = false
        scheduleSave()
    }

    func removeRecentSearchItem(id: String) {
        if let hit = recentSearchItems.first(where: { $0.id == id }), let q = hit.query {
            searches.removeAll { $0.caseInsensitiveCompare(q) == .orderedSame }
        }
        recentSearchItems.removeAll { $0.id == id }
        scheduleSave()
    }

    func clearSearches() {
        searches = []
        recentSearchItems = []
        scheduleSave()
    }

    func clearHistory() {
        recents = []
        recentCols = []
        playLog = []
        dataVersion += 1
        scheduleSave()
    }

    // MARK: - Home Disk Cache (Stale-While-Revalidate like PC)

    func saveHomeCache(_ shelves: [Shelf]) {
        guard !shelves.isEmpty else { return }
        cachedHomeShelves = shelves
        cachedHomeAt = Date()
        scheduleSave()
    }

    func isHomeCacheFresh() -> Bool {
        guard !cachedHomeShelves.isEmpty, let at = cachedHomeAt else { return false }
        return Date().timeIntervalSince(at) < 20 * 60
    }

    // MARK: - Local Playlists

    @discardableResult
    func createPlaylist(title: String, initialTrack: Track? = nil) -> LocalPlaylist {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = clean.isEmpty ? "Ma playlist n° \(playlists.count + 1)" : clean
        let pl = LocalPlaylist(
            id: "zs-\(UUID().uuidString.prefix(8))",
            title: finalTitle,
            tracks: initialTrack.map { [$0] } ?? [],
            createdAt: Date()
        )
        playlists.insert(pl, at: 0)
        dataVersion += 1
        scheduleSave()
        return pl
    }

    @discardableResult
    func importPlaylist(name: String, tracks: [Track]) -> LocalPlaylist {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = clean.isEmpty ? "Playlist importée" : clean
        var seen = Set<String>()
        let uniqueTracks = tracks.filter { seen.insert($0.id).inserted }
        let pl = LocalPlaylist(
            id: "zs-\(UUID().uuidString.prefix(8))",
            title: finalTitle,
            tracks: uniqueTracks,
            createdAt: Date()
        )
        playlists.insert(pl, at: 0)
        dataVersion += 1
        scheduleSave()
        return pl
    }

    func listenCount(forArtistName name: String, artistId: String?) -> Int {
        let normName = name.folding(options: .diacriticInsensitive, locale: .current)
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var uniquePlayedTracks = Set<String>()
        var logHits = 0
        for rec in playLog {
            let matchId = artistId.map { id in
                !id.isEmpty && (rec.track.artistId == id || rec.track.resolvedArtists.contains(where: { $0.browseId == id }))
            } ?? false
            let matchName = !normName.isEmpty && rec.track.resolvedArtists.contains {
                $0.name.folding(options: .diacriticInsensitive, locale: .current).lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == normName
            }
            if matchId || matchName {
                logHits += 1
                uniquePlayedTracks.insert(rec.track.id)
            }
        }
        let countMapHit = artistPlayCounts.first {
            $0.key.folding(options: .diacriticInsensitive, locale: .current).lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == normName
        }?.value ?? 0
        return max(uniquePlayedTracks.count, countMapHit, logHits > 0 ? uniquePlayedTracks.count : 0)
    }

    func renamePlaylist(id: String, to newTitle: String) {
        let clean = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[idx].title = clean
        scheduleSave()
    }

    func deletePlaylist(id: String) {
        playlists.removeAll { $0.id == id }
        dataVersion += 1
        scheduleSave()
    }

    @discardableResult
    func addTrack(_ track: Track, to playlistId: String) -> Bool {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistId }) else { return false }
        if playlists[idx].tracks.contains(where: { $0.id == track.id }) { return false }
        playlists[idx].tracks.append(track)
        dataVersion += 1
        scheduleSave()
        return true
    }

    func removeTrack(_ trackId: String, from playlistId: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        playlists[idx].tracks.removeAll { $0.id == trackId }
        dataVersion += 1
        scheduleSave()
    }

    // MARK: - ZS Mixes, Smart Playlists & ZS Wrapped

    func zsMixes() -> [ZSMix] {
        let day = ZSAlgorithm.localDay()
        let sig = likes.count * 31 + recents.count * 7 + playLog.count
        let clusters: [MixCluster]
        if let cached = dayClusterCache, cached.day == day, cached.sig == sig, !cached.clusters.isEmpty {
            clusters = cached.clusters
        } else {
            let profile = listenerProfile()
            let computed = ZSAlgorithm.zsMixClusters(profile: profile, log: playLog, liked: likes, recent: recents, count: 6)
            dayClusterCache = (day, sig, computed)
            clusters = computed
        }
        let colors = ["2A5BF0", "1C3FB8", "4A63E0", "2D3F8F", "3B4FC9", "1F5FB0"]
        return clusters.enumerated().map { idx, cluster in
            let names = cluster.relatedArtistNames.filter { !$0.isEmpty }
            let subtitleText: String
            if names.isEmpty {
                subtitleText = "Sélection ZS personnalisée"
            } else {
                subtitleText = "Avec \(names.prefix(3).joined(separator: ", ")) et plus"
            }
            return ZSMix(
                id: "zs-mix-\(idx + 1)",
                index: idx + 1,
                title: "ZS Mix \(idx + 1)",
                subtitle: subtitleText,
                thumbnail: cluster.seed.thumbnail,
                seed: cluster.seed,
                tracks: [cluster.seed],
                accentHex: colors[idx % colors.count]
            )
        }
    }

    func onRepeatTracks() -> [Track] {
        if let cached = cachedOnRepeat, cached.ver == dataVersion { return cached.tracks }
        let res = ZSAlgorithm.onRepeat(log: playLog, limit: 30)
        cachedOnRepeat = (dataVersion, res)
        return res
    }

    func momentMixTracks() -> [Track] {
        let curMoment = DayMoment.current()
        if let cached = cachedMoment, cached.ver == dataVersion, cached.moment == curMoment {
            return cached.tracks
        }
        let res = ZSAlgorithm.momentTracks(log: playLog, liked: likes, limit: 20)
        cachedMoment = (dataVersion, curMoment, res)
        return res
    }

    func forgottenTracks() -> [Track] {
        if let cached = cachedForgotten, cached.ver == dataVersion { return cached.tracks }
        let res = ZSAlgorithm.forgottenFavorites(log: playLog, liked: likes, limit: 30)
        cachedForgotten = (dataVersion, res)
        return res
    }

    func wrappedSummary(days: Int? = nil) -> WrappedSummary {
        let since = days.map { Date().addingTimeInterval(-Double($0) * 86_400) } ?? .distantPast
        if !playLog.isEmpty {
            return ZSAlgorithm.summarize(log: playLog, since: since)
        }
        // Fallback if user has plays from v0.0.2 before playLog existed
        let map = Dictionary((likes + recents).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let tracks = playCounts
            .sorted { $0.value > $1.value }
            .compactMap { id, count in map[id].map { WrappedTrackStat(track: $0, plays: count, minutes: 0) } }
            .prefix(10)
        let artists = artistPlayCounts
            .sorted { $0.value > $1.value }
            .prefix(10)
            .map { WrappedArtistStat(name: $0.key, artistId: nil, thumbnail: "", minutes: 0, plays: $0.value) }
        return WrappedSummary(
            minutes: totalListeningSeconds / 60,
            plays: playCounts.values.reduce(0, +),
            distinctArtists: artistPlayCounts.count,
            artists: Array(artists),
            tracks: Array(tracks),
            topHour: nil
        )
    }
}
