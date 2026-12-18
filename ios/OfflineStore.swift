// Zsound iOS: local offline storage manager (Documents/Offline/ + offline_library.json) for audio, covers & synced lyrics.
import Foundation
import UIKit

@MainActor
final class OfflineStore: ObservableObject {
    @Published private(set) var entries: [OfflineTrackEntry] = []
    @Published private(set) var activeProgress: [String: Double] = [:]
    @Published private(set) var totalBytes: Int64 = 0
    @Published var lastErrorMessage: String?

    private let offlineDir: URL
    private let indexURL: URL
    private var entryById: [String: OfflineTrackEntry] = [:]
    private var downloadTasks: [String: Task<Void, Never>] = [:]

    private static let coverLock = NSLock()
    private nonisolated(unsafe) static var coverPathByURL: [String: URL] = [:]
    private nonisolated(unsafe) static var coverPathByTrackId: [String: URL] = [:]

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        var dir = docs.appendingPathComponent("Offline", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? dir.setResourceValues(rv)

        self.offlineDir = dir
        self.indexURL = dir.appendingPathComponent("offline_library.json")
        loadIndex()
    }

    // MARK: - Queries

    func isDownloaded(_ trackId: String) -> Bool {
        entryById[trackId] != nil
    }

    func isDownloading(_ trackId: String) -> Bool {
        activeProgress[trackId] != nil
    }

    func progress(for trackId: String) -> Double? {
        activeProgress[trackId]
    }

    func entry(for trackId: String) -> OfflineTrackEntry? {
        entryById[trackId]
    }

    var tracks: [Track] {
        entries.map(\.track)
    }

    func localAudioURL(for trackId: String) -> URL? {
        guard let entry = entryById[trackId] else { return nil }
        let url = offlineDir.appendingPathComponent(entry.audioFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func localCoverURL(for trackId: String) -> URL? {
        guard let entry = entryById[trackId], let file = entry.coverFileName else { return nil }
        let url = offlineDir.appendingPathComponent(file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func localLyrics(for trackId: String) -> LyricsResult? {
        guard let entry = entryById[trackId], let file = entry.lyricsFileName else { return nil }
        let url = offlineDir.appendingPathComponent(file)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LyricsResult.self, from: data)
    }

    nonisolated static func localCoverData(for urlString: String) -> Data? {
        guard !urlString.isEmpty else { return nil }
        coverLock.lock()
        let url = coverPathByURL[urlString]
        coverLock.unlock()
        guard let url else { return nil }
        return try? Data(contentsOf: url)
    }

    nonisolated static func localCoverData(trackId: String) -> Data? {
        guard !trackId.isEmpty else { return nil }
        coverLock.lock()
        let url = coverPathByTrackId[trackId]
        coverLock.unlock()
        guard let url else { return nil }
        return try? Data(contentsOf: url)
    }

    func batchProgress(for tracks: [Track]) -> (downloaded: Int, total: Int, isDownloading: Bool, progress: Double) {
        guard !tracks.isEmpty else { return (0, 0, false, 0) }
        var done = 0
        var activeCount = 0
        var sum = 0.0
        for t in tracks {
            if isDownloaded(t.id) {
                done += 1
                sum += 1.0
            } else if let p = activeProgress[t.id] {
                activeCount += 1
                sum += min(0.99, max(0.02, p))
            }
        }
        return (done, tracks.count, activeCount > 0, sum / Double(tracks.count))
    }

    func searchOffline(_ query: String) -> [Track] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return tracks }
        return entries.map(\.track).filter { t in
            t.title.localizedCaseInsensitiveContains(q)
                || t.artist.localizedCaseInsensitiveContains(q)
                || t.album.localizedCaseInsensitiveContains(q)
        }
    }

    // MARK: - Download Actions

    func download(_ track: Track, quality: AudioQuality, onStatus: ((String) -> Void)? = nil) {
        guard !track.id.isEmpty else { return }
        if isDownloaded(track.id) {
            onStatus?("Déjà téléchargé hors-ligne")
            return
        }
        if isDownloading(track.id) {
            cancelDownload(track.id)
            onStatus?("Téléchargement annulé")
            return
        }

        Haptics.light()
        activeProgress[track.id] = 0.02
        let targetQuality = quality == .auto ? .zs : quality

        let task = Task { [weak self] in
            guard let self else { return }
            await self.performDownload(track: track, quality: targetQuality, onStatus: onStatus)
        }
        downloadTasks[track.id] = task
    }

    func downloadBatch(_ tracks: [Track], quality: AudioQuality, onStatus: ((String) -> Void)? = nil) {
        let pending = tracks.filter { !isDownloaded($0.id) && !isDownloading($0.id) }
        guard !pending.isEmpty else {
            onStatus?("Tout est déjà disponible hors-ligne")
            return
        }
        Haptics.light()
        onStatus?("Téléchargement de \(pluralFR(pending.count, "titre"))…")
        let targetQuality = quality == .auto ? .zs : quality
        for t in pending {
            activeProgress[t.id] = 0.01
        }
        Task { [weak self] in
            guard let self else { return }
            var completed = 0
            for t in pending {
                guard self.activeProgress[t.id] != nil else { continue }
                let ok = await self.performDownload(track: t, quality: targetQuality, onStatus: nil)
                if ok { completed += 1 }
            }
            if completed > 0 {
                Haptics.success()
                onStatus?("\(pluralFR(completed, "titre")) prêt\(completed > 1 ? "s" : "") hors-ligne")
            }
        }
    }

    func cancelDownload(_ trackId: String) {
        downloadTasks[trackId]?.cancel()
        downloadTasks.removeValue(forKey: trackId)
        activeProgress.removeValue(forKey: trackId)
        let partURL = offlineDir.appendingPathComponent("\(safeFileId(trackId)).part")
        try? FileManager.default.removeItem(at: partURL)
    }

    func delete(_ trackId: String) {
        cancelDownload(trackId)
        if let existing = entryById.removeValue(forKey: trackId) {
            removeFiles(for: existing)
            entries.removeAll { $0.id == trackId }
            unregisterCovers(for: existing)
            recalcTotalBytes()
            saveIndex()
            Haptics.light()
        }
    }

    func deleteAll() {
        for id in Array(downloadTasks.keys) {
            downloadTasks[id]?.cancel()
        }
        downloadTasks.removeAll()
        activeProgress.removeAll()

        if let files = try? FileManager.default.contentsOfDirectory(at: offlineDir, includingPropertiesForKeys: nil) {
            for f in files where f.lastPathComponent != "offline_library.json" {
                try? FileManager.default.removeItem(at: f)
            }
        }
        Self.coverLock.lock()
        Self.coverPathByURL.removeAll()
        Self.coverPathByTrackId.removeAll()
        Self.coverLock.unlock()

        entries = []
        entryById = [:]
        totalBytes = 0
        saveIndex()
        Haptics.success()
    }

    // MARK: - Internal Pipeline

    @discardableResult
    private func performDownload(track: Track, quality: AudioQuality, onStatus: ((String) -> Void)?) async -> Bool {
        let tid = track.id
        let safeId = safeFileId(tid)
        let partURL = offlineDir.appendingPathComponent("\(safeId).part")
        var audioName = "\(safeId).m4a"
        var finalAudioURL = offlineDir.appendingPathComponent(audioName)

        defer {
            downloadTasks.removeValue(forKey: tid)
            activeProgress.removeValue(forKey: tid)
            try? FileManager.default.removeItem(at: partURL)
        }

        do {
            var streamTid = tid
            if AudioVersionFilter.isExplicitClip(track),
               let studio = await YouTube.findStudioVersion(for: track) {
                streamTid = studio.id
            }
            let resolved = try await YouTube.resolveAudio(streamTid)
            try Task.checkCancellation()

            let directFormats = resolved.formats.filter { !$0.isHLS }
            let sourceStream = ResolvedStream(
                formats: directFormats.isEmpty ? resolved.formats : directFormats,
                loudnessDb: resolved.loudnessDb,
                expiresAt: resolved.expiresAt,
                durationSeconds: resolved.durationSeconds
            )
            guard let (fmt, effective) = YouTube.pickFormat(
                from: sourceStream,
                quality: quality,
                isCellular: false,
                isConstrained: false
            ), !fmt.isHLS else {
                throw Failure("Aucun flux téléchargeable disponible")
            }

            if fmt.isLossless && fmt.codec.uppercased().contains("FLAC") {
                audioName = "\(safeId).flac"
                finalAudioURL = offlineDir.appendingPathComponent(audioName)
            }

            // Download audio stream with chunked progress
            var req = URLRequest(url: fmt.url)
            req.timeoutInterval = 45
            req.setValue(fmt.userAgent.isEmpty ? YouTube.producerUserAgent : fmt.userAgent, forHTTPHeaderField: "User-Agent")

            let (bytesStream, response) = try await URLSession.shared.bytes(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw Failure("Erreur HTTP \(http.statusCode) pendant le téléchargement")
            }
            let expectedBytes = max(
                response.expectedContentLength > 0 ? response.expectedContentLength : 0,
                fmt.contentLength
            )

            try? FileManager.default.removeItem(at: partURL)
            FileManager.default.createFile(atPath: partURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: partURL)
            var closeFailed = false
            defer {
                if !closeFailed {
                    try? handle.close()
                }
            }

            var received: Int64 = 0
            var buffer = Data()
            buffer.reserveCapacity(64 * 1024)
            var lastUIProgressUpdate = Date.distantPast
            var lastReportedFraction = 0.02

            for try await byte in bytesStream {
                try Task.checkCancellation()
                buffer.append(byte)
                if buffer.count >= 64 * 1024 {
                    try handle.write(contentsOf: buffer)
                    received += Int64(buffer.count)
                    buffer.removeAll(keepingCapacity: true)
                    let fraction = expectedBytes > 0
                        ? min(0.92, max(0.05, 0.05 + 0.87 * (Double(received) / Double(expectedBytes))))
                        : min(0.90, lastReportedFraction + 0.02)
                    let now = Date()
                    if fraction - lastReportedFraction >= 0.02 || now.timeIntervalSince(lastUIProgressUpdate) >= 0.12 {
                        lastReportedFraction = fraction
                        lastUIProgressUpdate = now
                        activeProgress[tid] = fraction
                    }
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
                received += Int64(buffer.count)
                buffer.removeAll()
            }
            try handle.close()
            closeFailed = true

            guard received > 2048 else {
                throw Failure("Fichier audio incomplet")
            }
            try? FileManager.default.removeItem(at: finalAudioURL)
            try FileManager.default.moveItem(at: partURL, to: finalAudioURL)

            activeProgress[tid] = 0.94

            // Download artwork & lyrics in parallel
            async let coverResult = downloadCover(for: track, safeId: safeId)
            async let lyricsResult = downloadLyrics(for: track, safeId: safeId)
            let (coverName, coverBytes) = await coverResult
            let (lyricsName, lyricsBytes) = await lyricsResult

            let resolvedTrack = Track(
                id: track.id,
                title: track.title,
                artist: track.artist,
                artistId: track.artistId,
                artists: track.artists,
                album: track.album,
                albumId: track.albumId,
                seconds: track.seconds > 0 ? track.seconds : Int((fmt.durationSeconds ?? resolved.durationSeconds ?? 0).rounded()),
                thumbnail: track.thumbnail
            )

            let entry = OfflineTrackEntry(
                track: resolvedTrack,
                audioFileName: audioName,
                coverFileName: coverName,
                lyricsFileName: lyricsName,
                codec: fmt.codec,
                kbps: fmt.kbps,
                sampleRate: fmt.sampleRate,
                qualityRaw: effective.rawValue,
                audioBytes: received,
                coverBytes: coverBytes,
                lyricsBytes: lyricsBytes,
                downloadedAt: Date(),
                bitDepth: fmt.bitDepth
            )

            entries.removeAll { $0.id == tid }
            entries.insert(entry, at: 0)
            entryById[tid] = entry
            registerCovers(for: entry)
            recalcTotalBytes()
            saveIndex()
            activeProgress[tid] = 1.0
            Haptics.success()
            onStatus?("Téléchargé hors-ligne")
            return true
        } catch is CancellationError {
            return false
        } catch {
            lastErrorMessage = error.localizedDescription
            onStatus?(error.localizedDescription)
            return false
        }
    }

    private func downloadCover(for track: Track, safeId: String) async -> (String?, Int64) {
        let thumbUrl = sizedThumb(track.thumbnail, px: 544)
        guard !thumbUrl.isEmpty, let url = URL(string: thumbUrl) else { return (nil, 0) }
        guard let (data, _) = try? await URLSession.shared.data(from: url), !data.isEmpty else {
            return (nil, 0)
        }
        let fileName = "\(safeId).cover.jpg"
        let dst = offlineDir.appendingPathComponent(fileName)
        do {
            try data.write(to: dst, options: .atomic)
            return (fileName, Int64(data.count))
        } catch {
            return (nil, 0)
        }
    }

    private func downloadLyrics(for track: Track, safeId: String) async -> (String?, Int64) {
        let res = await LyricsService.fetch(for: track)
        guard (res.synced?.isEmpty == false) || (res.plain?.isEmpty == false) else {
            return (nil, 0)
        }
        guard let data = try? JSONEncoder().encode(res) else { return (nil, 0) }
        let fileName = "\(safeId).lyrics.json"
        let dst = offlineDir.appendingPathComponent(fileName)
        do {
            try data.write(to: dst, options: .atomic)
            return (fileName, Int64(data.count))
        } catch {
            return (nil, 0)
        }
    }

    // MARK: - Persistence & Helpers

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let index = try? JSONDecoder().decode(OfflineLibraryIndex.self, from: data)
        else { return }
        var valid: [OfflineTrackEntry] = []
        var byId: [String: OfflineTrackEntry] = [:]
        for entry in index.entries {
            let audioURL = offlineDir.appendingPathComponent(entry.audioFileName)
            if FileManager.default.fileExists(atPath: audioURL.path) {
                valid.append(entry)
                byId[entry.id] = entry
                registerCovers(for: entry)
            }
        }
        entries = valid
        entryById = byId
        recalcTotalBytes()
        if valid.count != index.entries.count {
            saveIndex()
        }
    }

    private func saveIndex() {
        let payload = OfflineLibraryIndex(schemaVersion: 1, entries: entries)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    private func recalcTotalBytes() {
        totalBytes = entries.reduce(0) { $0 + $1.totalBytes }
    }

    private func removeFiles(for entry: OfflineTrackEntry) {
        try? FileManager.default.removeItem(at: offlineDir.appendingPathComponent(entry.audioFileName))
        if let c = entry.coverFileName {
            try? FileManager.default.removeItem(at: offlineDir.appendingPathComponent(c))
        }
        if let l = entry.lyricsFileName {
            try? FileManager.default.removeItem(at: offlineDir.appendingPathComponent(l))
        }
    }

    private func registerCovers(for entry: OfflineTrackEntry) {
        guard let coverFile = entry.coverFileName else { return }
        let localURL = offlineDir.appendingPathComponent(coverFile)
        let thumb = entry.track.thumbnail
        Self.coverLock.lock()
        Self.coverPathByTrackId[entry.id] = localURL
        if !thumb.isEmpty {
            Self.coverPathByURL[thumb] = localURL
            for px in [100, 120, 140, 160, 180, 240, 300, 340, 420, 544, 600, 720, 800] {
                Self.coverPathByURL[sizedThumb(thumb, px: px)] = localURL
            }
        }
        Self.coverLock.unlock()
    }

    private func unregisterCovers(for entry: OfflineTrackEntry) {
        let thumb = entry.track.thumbnail
        Self.coverLock.lock()
        Self.coverPathByTrackId.removeValue(forKey: entry.id)
        if !thumb.isEmpty {
            Self.coverPathByURL.removeValue(forKey: thumb)
            for px in [100, 120, 140, 160, 180, 240, 300, 340, 420, 544, 600, 720, 800] {
                Self.coverPathByURL.removeValue(forKey: sizedThumb(thumb, px: px))
            }
        }
        Self.coverLock.unlock()
    }

    private func safeFileId(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let out = String(cleaned)
        return out.isEmpty ? UUID().uuidString : out
    }
}
