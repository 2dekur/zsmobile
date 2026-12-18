// Zsound iOS: Foundation-only LRU disk audio cache for zero-latency replays and seamless offline-first playback.
import Foundation

struct CachedAudioEntry: Codable, Hashable, Sendable {
    let id: String
    let fileName: String
    let sizeBytes: Int64
    var lastAccessedAt: TimeInterval
    let codec: String
    let kbps: Int
    let sampleRate: Int
    let bitDepth: Int?
    let qualityRaw: String
}

actor ZsoundAudioDiskCache {
    static let shared = ZsoundAudioDiskCache()
    static let maxCapKey = "zs.audioCacheMaxMB"
    static let allowedCapsMB: [Int] = [250, 500, 1024]
    static let defaultCapMB: Int = 500

    private let baseDir: URL
    private let indexURL: URL
    private let maxConcurrentDownloads = 2
    private var entries: [String: CachedAudioEntry] = [:]
    private var loaded = false
    private var inFlight: [String: Task<Void, Never>] = [:]
    private var saveTask: Task<Void, Never>?

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 90
        cfg.httpMaximumConnectionsPerHost = 3
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    init(baseDirectory: URL? = nil) {
        if let baseDirectory {
            self.baseDir = baseDirectory
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.baseDir = caches.appendingPathComponent("ZsoundAudioCache", isDirectory: true)
        }
        self.indexURL = self.baseDir.appendingPathComponent("index.json")
    }

    static func currentMaxSizeMB() -> Int {
        let raw = UserDefaults.standard.integer(forKey: maxCapKey)
        if allowedCapsMB.contains(raw) { return raw }
        return defaultCapMB
    }

    func maxSizeMB() -> Int {
        Self.currentMaxSizeMB()
    }

    func setMaxSizeMB(_ mb: Int) {
        let valid = Self.allowedCapsMB.contains(mb) ? mb : Self.defaultCapMB
        UserDefaults.standard.set(valid, forKey: Self.maxCapKey)
        ensureLoaded()
        evictIfNeeded()
        scheduleSave()
    }

    func totalUsageBytes() -> Int64 {
        ensureLoaded()
        return entries.values.reduce(0) { $0 + max(0, $1.sizeBytes) }
    }

    func cachedFile(for trackId: String) -> (url: URL, entry: CachedAudioEntry)? {
        ensureLoaded()
        guard var entry = entries[trackId] else { return nil }
        let fileURL = baseDir.appendingPathComponent(entry.fileName)
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path),
              let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
              let size = attrs[.size] as? Int64,
              size > 4096
        else {
            entries.removeValue(forKey: trackId)
            scheduleSave()
            return nil
        }
        entry.lastAccessedAt = Date().timeIntervalSince1970
        entries[trackId] = entry
        scheduleSave()
        return (fileURL, entry)
    }

    func isCached(_ trackId: String) -> Bool {
        ensureLoaded()
        guard let entry = entries[trackId] else { return false }
        let fileURL = baseDir.appendingPathComponent(entry.fileName)
        return FileManager.default.fileExists(atPath: fileURL.path)
    }

    func cacheInBackground(trackId: String, format: AudioFormat, quality: AudioQuality) {
        guard !trackId.isEmpty, !format.isHLS else { return }
        ensureLoaded()
        if let existing = entries[trackId] {
            let url = baseDir.appendingPathComponent(existing.fileName)
            if FileManager.default.fileExists(atPath: url.path) { return }
            entries.removeValue(forKey: trackId)
        }
        if inFlight[trackId] != nil { return }
        if inFlight.count >= maxConcurrentDownloads { return }

        let safeName = Self.sanitizedFileName(trackId: trackId, codec: format.codec)
        let destURL = baseDir.appendingPathComponent(safeName)
        let partURL = baseDir.appendingPathComponent("\(safeName).part")
        let ua = format.userAgent.isEmpty ? ZsoundAudioExtractor.iosMusicUserAgent : format.userAgent
        let sess = self.session
        let formatURL = format.url
        let codec = format.codec
        let kbps = format.kbps
        let sampleRate = format.sampleRate
        let bitDepth = format.bitDepth
        let qRaw = quality.rawValue

        let task = Task<Void, Never> { [weak self] in
            defer {
                Task { await self?.finishInFlight(trackId: trackId) }
            }
            var req = URLRequest(url: formatURL)
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
            req.setValue("*/*", forHTTPHeaderField: "Accept")
            guard !Task.isCancelled else { return }
            do {
                let (tempURL, resp) = try await sess.download(for: req)
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: tempURL)
                    return
                }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard code == 200 || code == 206 else {
                    try? FileManager.default.removeItem(at: tempURL)
                    return
                }
                let fm = FileManager.default
                try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? fm.removeItem(at: partURL)
                try fm.moveItem(at: tempURL, to: partURL)
                let attrs = try fm.attributesOfItem(atPath: partURL.path)
                let size = (attrs[.size] as? Int64) ?? 0
                guard size > 4096 else {
                    try? fm.removeItem(at: partURL)
                    return
                }
                try? fm.removeItem(at: destURL)
                try fm.moveItem(at: partURL, to: destURL)
                let entry = CachedAudioEntry(
                    id: trackId,
                    fileName: safeName,
                    sizeBytes: size,
                    lastAccessedAt: Date().timeIntervalSince1970,
                    codec: codec,
                    kbps: kbps,
                    sampleRate: sampleRate,
                    bitDepth: bitDepth,
                    qualityRaw: qRaw
                )
                await self?.recordEntry(entry)
            } catch {
                try? FileManager.default.removeItem(at: partURL)
            }
        }
        inFlight[trackId] = task
    }

    func clearAll() {
        for task in inFlight.values { task.cancel() }
        inFlight.removeAll()
        saveTask?.cancel()
        entries.removeAll()
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: baseDir, includingPropertiesForKeys: nil) {
            for item in items { try? fm.removeItem(at: item) }
        }
        loaded = true
    }

    func trimForMemoryPressure() {
        for task in inFlight.values { task.cancel() }
        inFlight.removeAll()
    }

    // Pure LRU eviction planner (unit-tested in ios/check/main.swift).
    static func evictLRU(entries: [CachedAudioEntry], maxBytes: Int64) -> (kept: [CachedAudioEntry], evicted: [CachedAudioEntry]) {
        guard maxBytes >= 0 else { return ([], entries) }
        let sorted = entries.sorted { $0.lastAccessedAt > $1.lastAccessedAt }
        var total: Int64 = 0
        var kept: [CachedAudioEntry] = []
        var evicted: [CachedAudioEntry] = []
        for entry in sorted {
            let sz = max(0, entry.sizeBytes)
            if total + sz <= maxBytes {
                total += sz
                kept.append(entry)
            } else {
                evicted.append(entry)
            }
        }
        return (kept, evicted)
    }

    private func finishInFlight(trackId: String) {
        inFlight.removeValue(forKey: trackId)
    }

    private func recordEntry(_ entry: CachedAudioEntry) {
        ensureLoaded()
        entries[entry.id] = entry
        evictIfNeeded()
        scheduleSave()
    }

    private func evictIfNeeded() {
        let capBytes = Int64(Self.currentMaxSizeMB()) * 1024 * 1024
        let result = Self.evictLRU(entries: Array(entries.values), maxBytes: capBytes)
        if result.evicted.isEmpty { return }
        let fm = FileManager.default
        for victim in result.evicted {
            entries.removeValue(forKey: victim.id)
            try? fm.removeItem(at: baseDir.appendingPathComponent(victim.fileName))
        }
    }

    private func ensureLoaded() {
        guard !loaded else { return }
        loaded = true
        let fm = FileManager.default
        try? fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        guard let data = try? Data(contentsOf: indexURL),
              let list = try? JSONDecoder().decode([CachedAudioEntry].self, from: data)
        else { return }
        var map: [String: CachedAudioEntry] = [:]
        for item in list {
            let url = baseDir.appendingPathComponent(item.fileName)
            if fm.fileExists(atPath: url.path) {
                map[item.id] = item
            }
        }
        entries = map
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = Array(entries.values)
        let target = indexURL
        let dir = baseDir
        saveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: target, options: .atomic)
            }
        }
    }

    private static func sanitizedFileName(trackId: String, codec: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let safe = String(trackId.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }.prefix(80))
        let low = codec.lowercased()
        let ext = (low.contains("opus") || low.contains("webm")) ? "webm" : "m4a"
        return "\(safe).\(ext)"
    }
}
