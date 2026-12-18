// Zsound iOS: maison yt-dlp-inspired audio extraction layer (Foundation-only for macOS parser-check parity).
// Resolves native bestaudio streams directly without transcoding, with bounded TTL cache & request coalescing.
import Foundation

actor ZsoundAudioExtractor {
    static let shared = ZsoundAudioExtractor()

    static let iosMusicUserAgent = "com.google.ios.youtubemusic/8.10.52 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"
    static let producerUserAgent = "com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"
    static let androidVRUserAgent = "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"
    static let iosUserAgent = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"

    struct ClientProfile: Sendable {
        let id: String
        let name: String
        let version: String
        let userAgent: String
        let deviceMake: String
        let deviceModel: String
        let osName: String
        let osVersion: String
        let androidSdkVersion: Int?
        let origin: String
        let host: String
        let sendsVisitorData: Bool

        func clientDictionary(visitorData: String?) -> [String: Any] {
            var dict: [String: Any] = [
                "clientName": name,
                "clientVersion": version,
                "deviceMake": deviceMake,
                "deviceModel": deviceModel,
                "osName": osName,
                "osVersion": osVersion,
                "hl": "fr",
                "gl": "FR",
            ]
            if let androidSdkVersion {
                dict["androidSdkVersion"] = androidSdkVersion
            }
            if sendsVisitorData, let visitorData, !visitorData.isEmpty {
                dict["visitorData"] = visitorData
            }
            return dict
        }
    }

    struct TrackMetadataSnapshot: Sendable {
        let videoId: String
        let title: String
        let artist: String
        let thumbnail: String
        let durationSeconds: Double?
        let savedAt: Date
    }

    private static let clientProfiles: [ClientProfile] = [
        ClientProfile(
            id: "26",
            name: "IOS_MUSIC",
            version: "8.10.52",
            userAgent: iosMusicUserAgent,
            deviceMake: "Apple",
            deviceModel: "iPhone16,2",
            osName: "iPhone",
            osVersion: "18.3.2.22D82",
            androidSdkVersion: nil,
            origin: "https://music.youtube.com",
            host: "https://music.youtube.com",
            sendsVisitorData: false
        ),
        ClientProfile(
            id: "92",
            name: "IOS_PRODUCER",
            version: "0.147.945",
            userAgent: producerUserAgent,
            deviceMake: "Apple",
            deviceModel: "iPhone16,2",
            osName: "iPhone",
            osVersion: "18.3.2.22D82",
            androidSdkVersion: nil,
            origin: "https://www.youtube.com",
            host: "https://www.youtube.com",
            sendsVisitorData: false
        ),
        ClientProfile(
            id: "28",
            name: "ANDROID_VR",
            version: "1.65.10",
            userAgent: androidVRUserAgent,
            deviceMake: "Oculus",
            deviceModel: "Quest 3",
            osName: "Android",
            osVersion: "12L",
            androidSdkVersion: 32,
            origin: "https://www.youtube.com",
            host: "https://www.youtube.com",
            sendsVisitorData: true
        ),
        ClientProfile(
            id: "5",
            name: "IOS",
            version: "20.10.4",
            userAgent: iosUserAgent,
            deviceMake: "Apple",
            deviceModel: "iPhone16,2",
            osName: "iPhone",
            osVersion: "18.3.2.22D82",
            androidSdkVersion: nil,
            origin: "https://www.youtube.com",
            host: "https://www.youtube.com",
            sendsVisitorData: false
        ),
    ]

    static let refreshMarginSeconds: TimeInterval = 600

    private struct PersistedAudioFormat: Codable {
        let itag: Int
        let url: String
        let codec: String
        let kbps: Int
        let sampleRate: Int
        let contentLength: Int64
        let isHLS: Bool
        let userAgent: String
        let durationSeconds: Double?
        let bitDepth: Int?
    }

    private struct PersistedStream: Codable {
        let formats: [PersistedAudioFormat]
        let loudnessDb: Double?
        let expiresAt: TimeInterval
        let durationSeconds: Double?
    }

    private let maxCacheEntries = 200
    private var streamCache: [String: ResolvedStream] = [:]
    private var metadataCache: [String: TrackMetadataSnapshot] = [:]
    private var upgradedVideoIds: [String: String] = [:]
    private var inFlight: [String: Task<ResolvedStream, Error>] = [:]
    private var visitorData: String?
    private var diskCacheLoaded = false
    private var saveDiskTask: Task<Void, Never>?
    private let diskCacheURL: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return dir.appendingPathComponent("ZsoundStreamURLCache.json")
    }()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 18
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    func updateVisitorData(_ value: String?) {
        if let value, !value.isEmpty {
            visitorData = value
        }
    }

    func clearCache() {
        streamCache.removeAll(keepingCapacity: false)
        metadataCache.removeAll(keepingCapacity: false)
        upgradedVideoIds.removeAll(keepingCapacity: false)
        saveDiskTask?.cancel()
        try? FileManager.default.removeItem(at: diskCacheURL)
        diskCacheLoaded = true
    }

    func evict(videoId: String) {
        loadDiskCacheIfNeeded()
        streamCache.removeValue(forKey: videoId)
        if let upgraded = upgradedVideoIds[videoId] {
            streamCache.removeValue(forKey: upgraded)
        }
        scheduleSaveDiskCache()
    }

    func cachedMetadata(for videoId: String) -> TrackMetadataSnapshot? {
        guard let hit = metadataCache[videoId], Date().timeIntervalSince(hit.savedAt) < 3600 else {
            return nil
        }
        return hit
    }

    func wasUpgradedToOfficial(_ trackId: String) -> Bool {
        upgradedVideoIds[trackId] != nil
    }

    func resolve(track: Track, bypassCache: Bool = false) async throws -> (stream: ResolvedStream, upgraded: Bool) {
        loadDiskCacheIfNeeded()
        if !bypassCache, let hit = streamCache[track.id], hit.expiresAt > Date() {
            if hit.expiresAt.timeIntervalSinceNow < Self.refreshMarginSeconds {
                let refreshId = upgradedVideoIds[track.id] ?? track.id
                Task { [weak self] in
                    _ = try? await self?.resolve(videoId: refreshId, bypassCache: true)
                }
            }
            return (hit, upgradedVideoIds[track.id] != nil)
        }
        var targetId = track.id
        if let mapped = upgradedVideoIds[track.id] {
            targetId = mapped
        } else if AudioVersionFilter.isExplicitClip(track),
                  let official = await upgradeToOfficialAudio(for: track) {
            targetId = official.id
            upgradedVideoIds[track.id] = targetId
        }

        let stream = try await resolve(videoId: targetId, bypassCache: bypassCache)
        if targetId != track.id {
            insertStream(stream, forKey: track.id)
        }
        if metadataCache.count >= maxCacheEntries {
            pruneOldestMetadata()
        }
        metadataCache[track.id] = TrackMetadataSnapshot(
            videoId: targetId,
            title: AudioVersionFilter.cleanTitle(track.title),
            artist: track.artist,
            thumbnail: track.thumbnail,
            durationSeconds: stream.durationSeconds ?? (track.seconds > 0 ? Double(track.seconds) : nil),
            savedAt: Date()
        )
        return (stream, targetId != track.id)
    }

    func resolve(videoId: String, bypassCache: Bool = false) async throws -> ResolvedStream {
        loadDiskCacheIfNeeded()
        if !bypassCache, let hit = streamCache[videoId], hit.expiresAt > Date() {
            if hit.expiresAt.timeIntervalSinceNow < Self.refreshMarginSeconds {
                Task { [weak self] in
                    _ = try? await self?.resolve(videoId: videoId, bypassCache: true)
                }
            }
            return hit
        }
        if !bypassCache, let running = inFlight[videoId] {
            return try await running.value
        }

        let currentVisitor = self.visitorData
        let sess = self.session
        let task = Task<ResolvedStream, Error> {
            try await Self.fetchBestNativeStream(videoId: videoId, visitorData: currentVisitor, session: sess)
        }
        inFlight[videoId] = task
        defer { inFlight.removeValue(forKey: videoId) }

        let resolved = try await task.value
        insertStream(resolved, forKey: videoId)
        return resolved
    }

    func prefetch(track: Track) async {
        _ = try? await resolve(track: track, bypassCache: false)
    }

    func upgradeToOfficialAudio(for track: Track) async -> Track? {
        guard AudioVersionFilter.isExplicitClip(track) else { return nil }
        return await YouTube.findStudioVersion(for: track)
    }

    private func insertStream(_ stream: ResolvedStream, forKey key: String) {
        if streamCache.count >= maxCacheEntries {
            let now = Date()
            streamCache = streamCache.filter { $0.value.expiresAt > now }
            if streamCache.count >= maxCacheEntries {
                let overflow = streamCache.count - maxCacheEntries + 24
                let keysToDrop = streamCache
                    .sorted { $0.value.expiresAt < $1.value.expiresAt }
                    .prefix(max(1, overflow))
                    .map(\.key)
                for k in keysToDrop {
                    streamCache.removeValue(forKey: k)
                }
            }
        }
        streamCache[key] = stream
        scheduleSaveDiskCache()
    }

    private func loadDiskCacheIfNeeded() {
        guard !diskCacheLoaded else { return }
        diskCacheLoaded = true
        guard let data = try? Data(contentsOf: diskCacheURL),
              let decoded = try? JSONDecoder().decode([String: PersistedStream].self, from: data)
        else { return }
        let now = Date().timeIntervalSince1970
        for (key, item) in decoded where item.expiresAt > now {
            let formats: [AudioFormat] = item.formats.compactMap { f in
                guard let url = URL(string: f.url) else { return nil }
                return AudioFormat(
                    itag: f.itag,
                    url: url,
                    codec: f.codec,
                    kbps: f.kbps,
                    sampleRate: f.sampleRate,
                    contentLength: f.contentLength,
                    isHLS: f.isHLS,
                    userAgent: f.userAgent,
                    durationSeconds: f.durationSeconds,
                    bitDepth: f.bitDepth
                )
            }
            if !formats.isEmpty {
                streamCache[key] = ResolvedStream(
                    formats: formats,
                    loudnessDb: item.loudnessDb,
                    expiresAt: Date(timeIntervalSince1970: item.expiresAt),
                    durationSeconds: item.durationSeconds
                )
            }
        }
    }

    private func scheduleSaveDiskCache() {
        saveDiskTask?.cancel()
        let now = Date().timeIntervalSince1970
        let snapshot = streamCache
            .filter { $0.value.expiresAt.timeIntervalSince1970 > now }
            .sorted { $0.value.expiresAt > $1.value.expiresAt }
            .prefix(160)
        var encodedMap: [String: PersistedStream] = [:]
        for (key, s) in snapshot {
            let pFormats = s.formats.map { f in
                PersistedAudioFormat(
                    itag: f.itag,
                    url: f.url.absoluteString,
                    codec: f.codec,
                    kbps: f.kbps,
                    sampleRate: f.sampleRate,
                    contentLength: f.contentLength,
                    isHLS: f.isHLS,
                    userAgent: f.userAgent,
                    durationSeconds: f.durationSeconds,
                    bitDepth: f.bitDepth
                )
            }
            encodedMap[key] = PersistedStream(
                formats: pFormats,
                loudnessDb: s.loudnessDb,
                expiresAt: s.expiresAt.timeIntervalSince1970,
                durationSeconds: s.durationSeconds
            )
        }
        let target = diskCacheURL
        saveDiskTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            if let data = try? JSONEncoder().encode(encodedMap) {
                try? data.write(to: target, options: .atomic)
            }
        }
    }

    private func pruneOldestMetadata() {
        let keysToDrop = metadataCache
            .sorted { $0.value.savedAt < $1.value.savedAt }
            .prefix(24)
            .map(\.key)
        for k in keysToDrop {
            metadataCache.removeValue(forKey: k)
        }
    }

    // MARK: - Multi-client yt-dlp-style extraction (no transcoding)

    private static func fetchBestNativeStream(
        videoId: String,
        visitorData: String?,
        session: URLSession
    ) async throws -> ResolvedStream {
        var lastStatus: String?
        var lastReason: String?
        var bestMerged: ResolvedStream?

        for profile in clientProfiles {
            do {
                guard let json = try await postPlayer(
                    profile: profile,
                    videoId: videoId,
                    visitorData: visitorData,
                    session: session
                ) else { continue }
                let parsed = parseAudioStream(from: json, userAgent: profile.userAgent)
                if let stream = parsed.stream {
                    let merged = mergeResolvedStreams(bestMerged, stream)
                    bestMerged = merged
                    // Stop early once we have native lossless or true high-bitrate (>= 192 kbps) direct audio
                    if merged.formats.contains(where: { !$0.isHLS && ($0.isLossless || $0.kbps >= 192) }) {
                        return merged
                    }
                } else {
                    lastStatus = parsed.status
                    lastReason = parsed.reason
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastReason = error.localizedDescription
            }
        }

        if let bestMerged {
            // If only HLS manifest was returned, try expanding highest-bitrate audio variant
            if bestMerged.formats.allSatisfy(\.isHLS), let hls = bestMerged.formats.first {
                let extra = await parseHLSAudioVariants(from: hls.url, userAgent: hls.userAgent, durationSeconds: bestMerged.durationSeconds, session: session)
                if !extra.isEmpty {
                    return ResolvedStream(
                        formats: extra,
                        loudnessDb: bestMerged.loudnessDb,
                        expiresAt: bestMerged.expiresAt,
                        durationSeconds: bestMerged.durationSeconds
                    )
                }
            }
            return bestMerged
        }

        if lastStatus == "LOGIN_REQUIRED" {
            throw Failure("Limite temporaire anti-bot détectée sur cette connexion. Passe en 4G/5G ou réessaie dans un instant.")
        }
        throw Failure("Flux indisponible : \(lastReason ?? "source non accessible")")
    }

    private static func postPlayer(
        profile: ClientProfile,
        videoId: String,
        visitorData: String?,
        session: URLSession
    ) async throws -> [String: Any]? {
        guard let url = URL(string: "\(profile.host)/youtubei/v1/player?prettyPrint=false") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(profile.origin, forHTTPHeaderField: "Origin")
        request.setValue(profile.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(profile.id, forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(profile.version, forHTTPHeaderField: "X-YouTube-Client-Version")
        if profile.sendsVisitorData, let visitorData, !visitorData.isEmpty {
            request.setValue(visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id")
        }
        let body: [String: Any] = [
            "context": ["client": profile.clientDictionary(visitorData: visitorData)],
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    nonisolated static func parseAudioStream(
        from json: [String: Any]?,
        userAgent: String
    ) -> (stream: ResolvedStream?, status: String?, reason: String?) {
        let playability = json?["playabilityStatus"] as? [String: Any]
        let status = playability?["status"] as? String
        let reason = (playability?["reason"] as? String) ?? status

        guard status == "OK" else {
            return (nil, status, reason)
        }

        let streaming = json?["streamingData"] as? [String: Any]
        let adaptive = (streaming?["adaptiveFormats"] as? [[String: Any]]) ?? []
        var formats: [AudioFormat] = adaptive.compactMap { raw in
            guard let addr = raw["url"] as? String,
                  let url = URL(string: addr),
                  let mime = raw["mimeType"] as? String
            else { return nil }
            let lowMime = mime.lowercased()
            let isFlac = lowMime.hasPrefix("audio/flac") || lowMime.hasPrefix("audio/x-flac") || lowMime.contains("codecs=\"flac")
            let isAlac = lowMime.contains("alac")
            let isMp4 = lowMime.hasPrefix("audio/mp4")
            let isOpusInMp4 = isMp4 && lowMime.contains("opus")
            guard isMp4 || isFlac || isAlac else { return nil }

            let itag = raw["itag"] as? Int ?? 0
            let bitrate = (raw["averageBitrate"] as? Int) ?? (raw["bitrate"] as? Int) ?? 0
            let kbps = Int((Double(bitrate) / 1000.0).rounded())
            let sampleRate = Int((raw["audioSampleRate"] as? String) ?? "")
                ?? (raw["audioSampleRate"] as? Int)
                ?? (isOpusInMp4 ? 48000 : 44100)
            let length = Int64((raw["contentLength"] as? String) ?? "") ?? Int64(raw["contentLength"] as? Int ?? 0)
            let durMs = Double((raw["approxDurationMs"] as? String) ?? "") ?? (raw["approxDurationMs"] as? Double)
            let durSecs: Double? = (durMs ?? 0) > 1000 ? (durMs! / 1000.0) : nil
            let codecLabel: String = isFlac ? "FLAC" : (isAlac ? "ALAC" : (isOpusInMp4 ? "Opus" : "AAC"))
            let depth: Int? = (isFlac || isAlac) ? (sampleRate > 48000 ? 24 : 16) : nil
            let fallbackKbps = itag == 139 ? 48 : (itag == 141 || itag == 774 ? 256 : 128)
            return AudioFormat(
                itag: itag,
                url: url,
                codec: codecLabel,
                kbps: kbps > 0 ? kbps : fallbackKbps,
                sampleRate: sampleRate,
                contentLength: length,
                isHLS: false,
                userAgent: userAgent,
                durationSeconds: durSecs,
                bitDepth: depth
            )
        }

        let videoDetails = json?["videoDetails"] as? [String: Any]
        let lengthSecsRaw = Double((videoDetails?["lengthSeconds"] as? String) ?? "")
            ?? (videoDetails?["lengthSeconds"] as? Double)
            ?? (videoDetails?["lengthSeconds"] as? Int).map(Double.init)
        let formatDur = formats.compactMap(\.durationSeconds).first(where: { $0 > 1 })
        let streamDuration: Double? = formatDur ?? ((lengthSecsRaw ?? 0) > 0 ? lengthSecsRaw : nil)

        if formats.isEmpty, let hls = streaming?["hlsManifestUrl"] as? String, let hlsURL = URL(string: hls) {
            formats.append(AudioFormat(
                itag: 0,
                url: hlsURL,
                codec: "AAC HLS",
                kbps: 128,
                sampleRate: 44100,
                contentLength: 0,
                isHLS: true,
                userAgent: userAgent,
                durationSeconds: streamDuration
            ))
        }

        guard !formats.isEmpty else {
            return (nil, status, "Aucun flux audio compatible (AAC / FLAC / ALAC)")
        }

        let audioConfig = (json?["playerConfig"] as? [String: Any])?["audioConfig"] as? [String: Any]
        let loudnessDb = audioConfig?["loudnessDb"] as? Double
        let exp = formats.compactMap { format -> Date? in
            guard let comp = URLComponents(url: format.url, resolvingAgainstBaseURL: false),
                  let raw = comp.queryItems?.first(where: { $0.name == "expire" })?.value,
                  let ts = TimeInterval(raw)
            else { return nil }
            return Date(timeIntervalSince1970: ts)
        }.min() ?? Date().addingTimeInterval(4 * 3600)

        return (ResolvedStream(
            formats: formats,
            loudnessDb: loudnessDb,
            expiresAt: exp.addingTimeInterval(-600),
            durationSeconds: streamDuration
        ), status, nil)
    }

    private static func parseHLSAudioVariants(
        from manifestURL: URL,
        userAgent: String,
        durationSeconds: Double?,
        session: URLSession
    ) async -> [AudioFormat] {
        var req = URLRequest(url: manifestURL)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8)
        else { return [] }

        var out: [AudioFormat] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("#EXT-X-MEDIA:") && line.contains("TYPE=AUDIO") else { continue }
            guard let uriRange = line.range(of: "URI=\"") else { continue }
            let rest = line[uriRange.upperBound...]
            guard let endQuote = rest.firstIndex(of: "\"") else { continue }
            let uriString = String(rest[..<endQuote])
            guard let audioURL = URL(string: uriString, relativeTo: manifestURL)?.absoluteURL else { continue }
            let isHigh = line.lowercased().contains("256") || line.contains("group_id=\"234\"") || line.contains("GROUP-ID=\"234\"")
            out.append(AudioFormat(
                itag: isHigh ? 234 : 233,
                url: audioURL,
                codec: "AAC HLS",
                kbps: isHigh ? 128 : 48,
                sampleRate: 44100,
                contentLength: 0,
                isHLS: true,
                userAgent: userAgent,
                durationSeconds: durationSeconds
            ))
        }
        return out
    }

    nonisolated static func mergeResolvedStreams(_ base: ResolvedStream?, _ extra: ResolvedStream) -> ResolvedStream {
        guard let base else { return extra }
        var byItag: [Int: AudioFormat] = [:]
        for f in base.formats + extra.formats {
            if let cur = byItag[f.itag] {
                if (f.isLossless && !cur.isLossless)
                    || f.kbps > cur.kbps
                    || (f.kbps == cur.kbps && f.sampleRate > cur.sampleRate) {
                    byItag[f.itag] = f
                }
            } else {
                byItag[f.itag] = f
            }
        }
        let sorted = byItag.values.sorted { lhs, rhs in
            if lhs.isLossless != rhs.isLossless { return lhs.isLossless }
            if lhs.isHLS != rhs.isHLS { return !lhs.isHLS }
            if lhs.kbps != rhs.kbps { return lhs.kbps > rhs.kbps }
            return lhs.sampleRate > rhs.sampleRate
        }
        return ResolvedStream(
            formats: sorted,
            loudnessDb: base.loudnessDb ?? extra.loudnessDb,
            expiresAt: min(base.expiresAt, extra.expiresAt),
            durationSeconds: base.durationSeconds ?? extra.durationSeconds
        )
    }

    /// Selects the highest-quality native stream (`bestaudio`) without ever transcoding.
    nonisolated static func pickFormat(
        from resolved: ResolvedStream,
        quality: AudioQuality,
        isCellular: Bool,
        isConstrained: Bool
    ) -> (AudioFormat, AudioQuality)? {
        guard !resolved.formats.isEmpty else { return nil }
        let effective: AudioQuality
        switch quality {
        case .auto:
            if isConstrained { effective = .low }
            else if isCellular { effective = .normal }
            else { effective = .zs }
        default:
            effective = quality
        }

        let formats = resolved.formats
        switch effective {
        case .low:
            if let f = formats.first(where: { $0.itag == 139 }) { return (f, .low) }
            if let minF = formats.min(by: { $0.kbps < $1.kbps }) { return (minF, .low) }
        case .normal:
            if let f = formats.first(where: { $0.itag == 140 }) { return (f, .normal) }
            if let near = formats.min(by: { abs($0.kbps - 128) < abs($1.kbps - 128) }) { return (near, .normal) }
        case .zs, .auto:
            // Prefer native lossless (FLAC / ALAC) first, then highest native bitrate direct audio (no transcoding)
            if let lossless = formats
                .filter(\.isLossless)
                .max(by: { ($0.sampleRate, $0.bitDepth ?? 16, $0.kbps) < ($1.sampleRate, $1.bitDepth ?? 16, $1.kbps) }) {
                return (lossless, .zs)
            }
            let direct = formats.filter { !$0.isHLS }
            let pool = direct.isEmpty ? formats : direct
            if let hi = pool.filter({ $0.itag == 141 || $0.itag == 774 || $0.kbps >= 256 })
                .max(by: { ($0.kbps, $0.sampleRate) < ($1.kbps, $1.sampleRate) }) {
                return (hi, .zs)
            }
            if let maxF = pool.max(by: { ($0.kbps, $0.sampleRate) < ($1.kbps, $1.sampleRate) }) {
                return (maxF, .zs)
            }
        }
        return formats.first.map { ($0, effective) }
    }

    /// Picks a lighter direct audio format for weak-network fast fallback (> 850 ms initial stall).
    nonisolated static func pickFastFallbackFormat(from resolved: ResolvedStream, excluding itag: Int) -> AudioFormat? {
        let light = resolved.formats.filter { !$0.isHLS && $0.itag != itag && $0.kbps <= 140 }
        if let preferred = light.first(where: { $0.itag == 140 })
            ?? light.first(where: { $0.itag == 249 })
            ?? light.first(where: { $0.itag == 139 }) {
            return preferred
        }
        return light.min(by: { $0.kbps < $1.kbps })
    }
}
