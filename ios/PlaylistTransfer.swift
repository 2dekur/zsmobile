// Zsound iOS: 100% local playlist import/export (Spotify, Apple Music, Deezer public links + CSV, M3U/M3U8, JSON files).
// Foundation-only so ios/check can compile and unit-test parsers cleanly.
import Foundation

struct ImportedTrackSpec: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let title: String
    let artist: String
    let durationSeconds: Int?

    init(id: String = UUID().uuidString, title: String, artist: String, durationSeconds: Int? = nil) {
        self.id = id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        self.durationSeconds = durationSeconds
    }
}

struct ImportedPlaylistDraft: Hashable, Sendable {
    let name: String
    let sourceLabel: String
    let tracks: [ImportedTrackSpec]
}

struct PlaylistImportProgress: Sendable {
    let current: Int
    let total: Int
    let matchedCount: Int
    let unmatchedCount: Int
    let currentTitle: String
}

struct PlaylistImportReport: Identifiable, Sendable {
    let id = UUID().uuidString
    let playlistId: String?
    let playlistName: String
    let sourceLabel: String
    let matched: [Track]
    let unmatched: [ImportedTrackSpec]
}

struct ZsoundExportBundle: Codable, Sendable {
    let app: String
    let schemaVersion: Int
    let exportedAt: String
    let playlists: [LocalPlaylist]
    let likes: [Track]

    init(playlists: [LocalPlaylist], likes: [Track], exportedAt: Date = Date()) {
        self.app = "Zsound"
        self.schemaVersion = 1
        let fmt = ISO8601DateFormatter()
        self.exportedAt = fmt.string(from: exportedAt)
        self.playlists = playlists
        self.likes = likes
    }
}

enum PlaylistTransferError: LocalizedError {
    case emptyInput
    case unsupportedLink
    case networkFailure(String)
    case noTracksFound
    case fileUnreadable

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Colle un lien public valide ou choisis un fichier."
        case .unsupportedLink:
            return "Lien non reconnu. Utilise une playlist publique Spotify, Apple Music ou Deezer."
        case .networkFailure(let detail):
            return detail
        case .noTracksFound:
            return "Aucun titre trouvé dans cette playlist (vérifie qu'elle est bien publique)."
        case .fileUnreadable:
            return "Impossible de lire ce fichier. Formats acceptés : .csv, .m3u, .m3u8, .json."
        }
    }
}

enum PlaylistTransferParser {
    // MARK: - CSV (Spotify / Exportify / TuneMyMusic / Apple Music / Deezer)

    static func parseCSV(_ rawText: String, defaultName: String = "Playlist importée") -> ImportedPlaylistDraft {
        var text = rawText
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        let rows = parseCSVRows(text)
        guard !rows.isEmpty else {
            return ImportedPlaylistDraft(name: defaultName, sourceLabel: "CSV", tracks: [])
        }

        let headers = rows[0].map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .replacingOccurrences(of: "_", with: " ")
        }

        let titleCol = firstMatchingColumn(headers, candidates: [
            "track name", "title", "song", "song name", "name", "titre", "nom du morceau", "track"
        ])
        let artistCol = firstMatchingColumn(headers, candidates: [
            "artist name(s)", "artist name", "artist", "artists", "artiste", "artistes", "track artist"
        ])
        let durMsCol = firstMatchingColumn(headers, candidates: ["duration (ms)", "duration ms", "duration_ms"])
        let durSecCol = firstMatchingColumn(headers, candidates: ["duration", "duration (s)", "length", "durée", "duree"])

        let hasHeader = titleCol != nil
        let startRow = hasHeader ? 1 : 0
        let tIdx = titleCol ?? 0
        let aIdx = artistCol ?? (rows[0].count > 1 ? 1 : -1)

        var specs: [ImportedTrackSpec] = []
        for row in rows.dropFirst(startRow) {
            guard row.indices.contains(tIdx) else { continue }
            let rawTitle = row[tIdx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawTitle.isEmpty else { continue }

            let rawArtist = (aIdx >= 0 && row.indices.contains(aIdx))
                ? row[aIdx].trimmingCharacters(in: .whitespacesAndNewlines)
                : ""

            var secs: Int?
            if let dMs = durMsCol, row.indices.contains(dMs), let msVal = Int(row[dMs].trimmingCharacters(in: .whitespacesAndNewlines)), msVal > 0 {
                secs = max(1, msVal / 1000)
            } else if let dSec = durSecCol, row.indices.contains(dSec) {
                secs = parseFlexibleDuration(row[dSec])
            }

            specs.append(ImportedTrackSpec(title: rawTitle, artist: rawArtist, durationSeconds: secs))
        }

        return ImportedPlaylistDraft(name: defaultName, sourceLabel: "CSV", tracks: specs)
    }

    private static func firstMatchingColumn(_ headers: [String], candidates: [String]) -> Int? {
        for candidate in candidates {
            if let idx = headers.firstIndex(of: candidate) { return idx }
        }
        for candidate in candidates {
            if let idx = headers.firstIndex(where: { $0.contains(candidate) }) { return idx }
        }
        return nil
    }

    private static func parseCSVRows(_ text: String) -> [[String]] {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let delimiter: Character = countOutsideQuotes(firstLine, char: ";") > countOutsideQuotes(firstLine, char: ",") ? ";" : ","

        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false
        var chars = Array(text)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if ch == "\"" {
                if inQuotes, i + 1 < chars.count, chars[i + 1] == "\"" {
                    currentField.append("\"")
                    i += 2
                    continue
                }
                inQuotes.toggle()
            } else if ch == delimiter && !inQuotes {
                currentRow.append(currentField)
                currentField = ""
            } else if (ch == "\n" || ch == "\r") && !inQuotes {
                if ch == "\r", i + 1 < chars.count, chars[i + 1] == "\n" {
                    i += 1
                }
                currentRow.append(currentField)
                if currentRow.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                    rows.append(currentRow)
                }
                currentRow = []
                currentField = ""
            } else {
                currentField.append(ch)
            }
            i += 1
        }
        currentRow.append(currentField)
        if currentRow.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            rows.append(currentRow)
        }
        return rows
    }

    private static func countOutsideQuotes(_ s: String, char: Character) -> Int {
        var inQuotes = false
        var count = 0
        for c in s {
            if c == "\"" { inQuotes.toggle() }
            else if c == char && !inQuotes { count += 1 }
        }
        return count
    }

    // MARK: - M3U / M3U8

    static func parseM3U(_ rawText: String, defaultName: String = "Playlist M3U") -> ImportedPlaylistDraft {
        var text = rawText
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        var playlistName = defaultName
        var pendingDuration: Int?
        var pendingInfo: String?
        var specs: [ImportedTrackSpec] = []

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.hasPrefix("#PLAYLIST:") {
                let n = String(line.dropFirst("#PLAYLIST:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !n.isEmpty { playlistName = n }
                continue
            }
            if line.hasPrefix("#EXTINF:") {
                let rest = String(line.dropFirst("#EXTINF:".count))
                if let commaIdx = rest.firstIndex(of: ",") {
                    let durRaw = String(rest[..<commaIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if let sec = Int(durRaw), sec > 0 { pendingDuration = sec }
                    pendingInfo = String(rest[rest.index(after: commaIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    pendingInfo = rest.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                continue
            }
            if line.hasPrefix("#") { continue }

            let candidate = pendingInfo ?? URL(fileURLWithPath: line).deletingPathExtension().lastPathComponent
            let (artist, title) = splitArtistTitle(candidate)
            if !title.isEmpty {
                specs.append(ImportedTrackSpec(title: title, artist: artist, durationSeconds: pendingDuration))
            }
            pendingDuration = nil
            pendingInfo = nil
        }

        if let trailing = pendingInfo, !trailing.isEmpty {
            let (artist, title) = splitArtistTitle(trailing)
            if !title.isEmpty {
                specs.append(ImportedTrackSpec(title: title, artist: artist, durationSeconds: pendingDuration))
            }
        }

        return ImportedPlaylistDraft(name: playlistName, sourceLabel: "M3U", tracks: specs)
    }

    // MARK: - JSON (ZsoundExportBundle, LocalPlaylist, Spotify/TuneMyMusic JSON)

    static func parseJSON(_ data: Data, defaultName: String = "Playlist JSON") -> [ImportedPlaylistDraft] {
        let dec = JSONDecoder()
        if let bundle = try? dec.decode(ZsoundExportBundle.self, from: data) {
            return bundle.playlists.compactMap { pl in
                let specs = pl.tracks.map {
                    ImportedTrackSpec(title: $0.title, artist: $0.artist, durationSeconds: $0.seconds > 0 ? $0.seconds : nil)
                }
                return specs.isEmpty ? nil : ImportedPlaylistDraft(name: pl.title, sourceLabel: "Zsound JSON", tracks: specs)
            }
        }
        if let single = try? dec.decode(LocalPlaylist.self, from: data) {
            let specs = single.tracks.map {
                ImportedTrackSpec(title: $0.title, artist: $0.artist, durationSeconds: $0.seconds > 0 ? $0.seconds : nil)
            }
            return specs.isEmpty ? [] : [ImportedPlaylistDraft(name: single.title, sourceLabel: "JSON", tracks: specs)]
        }

        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        if let dict = obj as? [String: Any] {
            if let pls = dict["playlists"] as? [[String: Any]] {
                return pls.compactMap { parseJSONPlaylistDict($0, defaultName: defaultName) }
            }
            if let one = parseJSONPlaylistDict(dict, defaultName: defaultName) {
                return [one]
            }
        } else if let arr = obj as? [[String: Any]] {
            let specs = arr.compactMap(parseJSONTrackDict)
            if !specs.isEmpty {
                return [ImportedPlaylistDraft(name: defaultName, sourceLabel: "JSON", tracks: specs)]
            }
        }
        return []
    }

    private static func parseJSONPlaylistDict(_ dict: [String: Any], defaultName: String) -> ImportedPlaylistDraft? {
        let name = (dict["title"] as? String)
            ?? (dict["name"] as? String)
            ?? defaultName
        let rawList = (dict["tracks"] as? [[String: Any]])
            ?? (dict["items"] as? [[String: Any]])
            ?? []
        let specs = rawList.compactMap { item -> ImportedTrackSpec? in
            if let inner = item["track"] as? [String: Any] {
                return parseJSONTrackDict(inner)
            }
            return parseJSONTrackDict(item)
        }
        guard !specs.isEmpty else { return nil }
        return ImportedPlaylistDraft(name: name, sourceLabel: "JSON", tracks: specs)
    }

    private static func parseJSONTrackDict(_ dict: [String: Any]) -> ImportedTrackSpec? {
        let title = ((dict["title"] as? String)
            ?? (dict["trackName"] as? String)
            ?? (dict["name"] as? String)
            ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        var artist = (dict["artist"] as? String)
            ?? (dict["artistName"] as? String)
            ?? ""
        if artist.isEmpty, let arr = dict["artists"] as? [[String: Any]] {
            artist = arr.compactMap { $0["name"] as? String }.joined(separator: ", ")
        } else if artist.isEmpty, let strArr = dict["artists"] as? [String] {
            artist = strArr.joined(separator: ", ")
        }

        var dur: Int?
        if let s = dict["seconds"] as? Int, s > 0 { dur = s }
        else if let d = dict["duration"] as? Int, d > 0 { dur = d > 10000 ? d / 1000 : d }
        else if let ms = dict["duration_ms"] as? Int, ms > 0 { dur = ms / 1000 }

        return ImportedTrackSpec(title: title, artist: artist, durationSeconds: dur)
    }

    static func parseFile(url: URL) throws -> [ImportedPlaylistDraft] {
        let ext = url.pathExtension.lowercased()
        let baseName = url.deletingPathExtension().lastPathComponent
        let defaultName = baseName.isEmpty ? "Playlist importée" : baseName
        guard let data = try? Data(contentsOf: url) else {
            throw PlaylistTransferError.fileUnreadable
        }
        switch ext {
        case "json":
            let drafts = parseJSON(data, defaultName: defaultName)
            guard !drafts.isEmpty else { throw PlaylistTransferError.noTracksFound }
            return drafts
        case "m3u", "m3u8":
            let raw = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            let draft = parseM3U(raw, defaultName: defaultName)
            guard !draft.tracks.isEmpty else { throw PlaylistTransferError.noTracksFound }
            return [draft]
        case "csv", "txt":
            let raw = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            let draft = parseCSV(raw, defaultName: defaultName)
            guard !draft.tracks.isEmpty else { throw PlaylistTransferError.noTracksFound }
            return [draft]
        default:
            throw PlaylistTransferError.fileUnreadable
        }
    }

    // MARK: - Helpers

    static func splitArtistTitle(_ line: String) -> (artist: String, title: String) {
        let seps = [" — ", " – ", " - "]
        for sep in seps {
            if let range = line.range(of: sep) {
                let left = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = String(line[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !left.isEmpty && !right.isEmpty {
                    return (left, right)
                }
            }
        }
        return ("", line.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func parseFlexibleDuration(_ raw: String) -> Int? {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return nil }
        if clean.contains(":") {
            let secs = YouTube.parseDuration(clean)
            return secs > 0 ? secs : nil
        }
        if let n = Int(clean), n > 0 {
            return n > 10000 ? n / 1000 : n
        }
        return nil
    }
}

enum PlaylistProvider: String, Sendable {
    case spotify = "Spotify"
    case appleMusic = "Apple Music"
    case deezer = "Deezer"
}

enum PlaylistLinkImporter {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 14
        cfg.timeoutIntervalForResource = 25
        return URLSession(configuration: cfg)
    }()

    static func detectProviderAndId(_ rawURL: String) -> (provider: PlaylistProvider, id: String, normalizedURL: String)? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else { return nil }
        let host = (url.host ?? "").lowercased()
        let path = url.path

        if host.contains("spotify.com") {
            let parts = path.split(separator: "/").map(String.init)
            if let idx = parts.firstIndex(of: "playlist"), idx + 1 < parts.count {
                return (.spotify, parts[idx + 1], trimmed)
            }
        } else if host.contains("deezer") {
            let parts = path.split(separator: "/").map(String.init)
            if let idx = parts.firstIndex(of: "playlist"), idx + 1 < parts.count {
                return (.deezer, parts[idx + 1], trimmed)
            }
            if host.contains("deezer.page.link") || host.contains("link.deezer.com") {
                return (.deezer, "short", trimmed)
            }
        } else if host.contains("music.apple.com") {
            if path.contains("/playlist/") {
                return (.appleMusic, url.lastPathComponent, trimmed)
            }
        }
        return nil
    }

    static func importFromURL(_ rawURL: String) async throws -> ImportedPlaylistDraft {
        let clean = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw PlaylistTransferError.emptyInput }
        guard let detected = detectProviderAndId(clean) else {
            throw PlaylistTransferError.unsupportedLink
        }

        switch detected.provider {
        case .deezer:
            return try await fetchDeezer(id: detected.id, rawURL: clean)
        case .spotify:
            return try await fetchSpotifyEmbed(playlistId: detected.id)
        case .appleMusic:
            return try await fetchAppleMusic(rawURL: clean)
        }
    }

    private static func fetchDeezer(id: String, rawURL: String) async throws -> ImportedPlaylistDraft {
        var playlistId = id
        if playlistId == "short", let url = URL(string: rawURL) {
            var req = URLRequest(url: url)
            req.setValue(YouTube.webUserAgent, forHTTPHeaderField: "User-Agent")
            let (_, resp) = try await session.data(for: req)
            if let resolved = (resp as? HTTPURLResponse)?.url?.absoluteString,
               let parsed = detectProviderAndId(resolved),
               parsed.id != "short" {
                playlistId = parsed.id
            }
        }
        guard let apiURL = URL(string: "https://api.deezer.com/playlist/\(playlistId)?limit=100") else {
            throw PlaylistTransferError.unsupportedLink
        }
        let (data, resp) = try await session.data(from: apiURL)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            throw PlaylistTransferError.networkFailure("Impossible de charger la playlist Deezer.")
        }
        if let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
            throw PlaylistTransferError.networkFailure("Deezer : \(msg)")
        }
        let title = (json["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Playlist Deezer"
        let items = ((json["tracks"] as? [String: Any])?["data"] as? [[String: Any]]) ?? []
        let specs: [ImportedTrackSpec] = items.compactMap { item in
            let t = (item["title"] as? String) ?? (item["title_short"] as? String) ?? ""
            let artistName = ((item["artist"] as? [String: Any])?["name"] as? String) ?? ""
            let dur = (item["duration"] as? Int).flatMap { $0 > 0 ? $0 : nil }
            guard !t.isEmpty else { return nil }
            return ImportedTrackSpec(title: t, artist: artistName, durationSeconds: dur)
        }
        guard !specs.isEmpty else { throw PlaylistTransferError.noTracksFound }
        return ImportedPlaylistDraft(name: title, sourceLabel: "Deezer", tracks: specs)
    }

    private static func fetchSpotifyEmbed(playlistId: String) async throws -> ImportedPlaylistDraft {
        guard let embedURL = URL(string: "https://open.spotify.com/embed/playlist/\(playlistId)") else {
            throw PlaylistTransferError.unsupportedLink
        }
        var req = URLRequest(url: embedURL)
        req.setValue(YouTube.webUserAgent, forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw PlaylistTransferError.networkFailure("Playlist Spotify inaccessible ou privée.")
        }
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        guard let jsonStr = extractScriptJSON(in: html, id: "__NEXT_DATA__"),
              let jsonData = jsonStr.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
        else {
            throw PlaylistTransferError.noTracksFound
        }

        let entity = ((((root["props"] as? [String: Any])?["pageProps"] as? [String: Any])?["state"] as? [String: Any])?["data"] as? [String: Any])?["entity"] as? [String: Any]
        let name = (entity?["name"] as? String) ?? (entity?["title"] as? String) ?? "Playlist Spotify"
        let trackList = (entity?["trackList"] as? [[String: Any]]) ?? []
        let specs: [ImportedTrackSpec] = trackList.compactMap { item in
            let title = (item["title"] as? String) ?? ""
            let artist = (item["subtitle"] as? String) ?? ""
            let ms = item["duration"] as? Int
            let dur = ms.flatMap { $0 > 0 ? $0 / 1000 : nil }
            guard !title.isEmpty else { return nil }
            return ImportedTrackSpec(title: title, artist: artist, durationSeconds: dur)
        }
        guard !specs.isEmpty else { throw PlaylistTransferError.noTracksFound }
        return ImportedPlaylistDraft(name: name, sourceLabel: "Spotify", tracks: specs)
    }

    private static func fetchAppleMusic(rawURL: String) async throws -> ImportedPlaylistDraft {
        guard let url = URL(string: rawURL) else { throw PlaylistTransferError.unsupportedLink }
        var req = URLRequest(url: url)
        req.setValue(YouTube.webUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("fr-FR,fr;q=0.9", forHTTPHeaderField: "Accept-Language")
        let (data, resp) = try await session.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw PlaylistTransferError.networkFailure("Playlist Apple Music inaccessible ou privée.")
        }
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)

        // Try JSON-LD MusicPlaylist schema blocks first
        let ldBlocks = extractAllScriptContents(in: html, matchingAttr: "application/ld+json")
        for block in ldBlocks {
            guard let bData = block.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: bData) as? [String: Any]
            else { continue }
            let tracksRaw = (json["track"] as? [[String: Any]]) ?? []
            if tracksRaw.isEmpty { continue }
            let title = (json["name"] as? String) ?? "Playlist Apple Music"
            let specs: [ImportedTrackSpec] = tracksRaw.compactMap { item in
                let t = (item["name"] as? String) ?? ""
                let artist = ((item["byArtist"] as? [[String: Any]])?.first?["name"] as? String)
                    ?? ((item["byArtist"] as? [String: Any])?["name"] as? String)
                    ?? ""
                let dur = parseISO8601Duration(item["duration"] as? String)
                guard !t.isEmpty else { return nil }
                return ImportedTrackSpec(title: t, artist: artist, durationSeconds: dur)
            }
            if !specs.isEmpty {
                return ImportedPlaylistDraft(name: title, sourceLabel: "Apple Music", tracks: specs)
            }
        }

        throw PlaylistTransferError.noTracksFound
    }

    private static func extractScriptJSON(in html: String, id: String) -> String? {
        let marker = "id=\"\(id)\""
        guard let markerRange = html.range(of: marker),
              let openEnd = html[markerRange.upperBound...].range(of: ">"),
              let closeStart = html[openEnd.upperBound...].range(of: "</script>")
        else { return nil }
        return String(html[openEnd.upperBound..<closeStart.lowerBound])
    }

    private static func extractAllScriptContents(in html: String, matchingAttr: String) -> [String] {
        var results: [String] = []
        var searchStart = html.startIndex
        while let attrRange = html.range(of: matchingAttr, range: searchStart..<html.endIndex),
              let gtRange = html.range(of: ">", range: attrRange.upperBound..<html.endIndex),
              let endRange = html.range(of: "</script>", range: gtRange.upperBound..<html.endIndex) {
            results.append(String(html[gtRange.upperBound..<endRange.lowerBound]))
            searchStart = endRange.upperBound
        }
        return results
    }

    static func parseISO8601Duration(_ raw: String?) -> Int? {
        guard let raw = raw?.uppercased(), raw.hasPrefix("P") else { return nil }
        var total = 0
        var numberBuf = ""
        for ch in raw {
            if ch.isNumber {
                numberBuf.append(ch)
            } else if ch == "H", let h = Int(numberBuf) {
                total += h * 3600
                numberBuf = ""
            } else if ch == "M", let m = Int(numberBuf) {
                total += m * 60
                numberBuf = ""
            } else if ch == "S", let s = Int(numberBuf) {
                total += s
                numberBuf = ""
            } else {
                numberBuf = ""
            }
        }
        return total > 0 ? total : nil
    }
}

enum PlaylistMatcher {
    static func matchTracks(
        draft: ImportedPlaylistDraft,
        onProgress: @escaping @MainActor (PlaylistImportProgress) -> Void
    ) async -> PlaylistImportReport {
        let total = draft.tracks.count
        var matched: [Track] = []
        var unmatched: [ImportedTrackSpec] = []

        for (idx, spec) in draft.tracks.enumerated() {
            if Task.isCancelled { break }
            await onProgress(PlaylistImportProgress(
                current: idx + 1,
                total: total,
                matchedCount: matched.count,
                unmatchedCount: unmatched.count,
                currentTitle: spec.title
            ))

            let query = spec.artist.isEmpty ? spec.title : "\(spec.title) \(spec.artist)"
            if let best = await findBestMatch(for: spec, query: query) {
                matched.append(best)
            } else {
                unmatched.append(spec)
            }
        }

        return PlaylistImportReport(
            playlistId: nil,
            playlistName: draft.name,
            sourceLabel: draft.sourceLabel,
            matched: matched,
            unmatched: unmatched
        )
    }

    private static func findBestMatch(for spec: ImportedTrackSpec, query: String) async -> Track? {
        guard !Task.isCancelled else { return nil }
        let candidates = (try? await YouTube.search(query)) ?? []
        guard !candidates.isEmpty else { return nil }

        let targetTitle = normalize(spec.title)
        let targetArtist = normalize(spec.artist)
        var bestScore = Double.leastNonzeroMagnitude
        var bestTrack: Track?

        for (idx, cand) in candidates.prefix(6).enumerated() {
            let cTitle = normalize(cand.title)
            let cArtist = normalize(cand.artist)
            var score = Double(6 - idx) * 0.4

            if cTitle == targetTitle {
                score += 6.0
            } else if cTitle.contains(targetTitle) || targetTitle.contains(cTitle) {
                score += 3.2
            } else {
                let words = Set(targetTitle.split(separator: " "))
                let cWords = Set(cTitle.split(separator: " "))
                let overlap = words.intersection(cWords).count
                score += Double(overlap) * 1.1
            }

            if !targetArtist.isEmpty {
                let firstArtist = targetArtist.split(separator: ",").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? targetArtist
                if cArtist.contains(firstArtist) || firstArtist.contains(cArtist) {
                    score += 4.5
                }
            }

            if let targetDur = spec.durationSeconds, targetDur > 0, cand.seconds > 0 {
                let diff = abs(targetDur - cand.seconds)
                if diff <= 5 { score += 2.0 }
                else if diff <= 15 { score += 1.0 }
                else if diff > 45 { score -= 2.0 }
            }

            if score > bestScore {
                bestScore = score
                bestTrack = cand
            }
        }
        return bestTrack
    }

    private static func normalize(_ s: String) -> String {
        s.folding(options: .diacriticInsensitive, locale: .current)
            .lowercased()
            .replacingOccurrences(of: "feat.", with: "")
            .replacingOccurrences(of: "ft.", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum PlaylistExporter {
    static func exportJSON(playlists: [LocalPlaylist], likes: [Track]) throws -> URL {
        let bundle = ZsoundExportBundle(playlists: playlists, likes: likes)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(bundle)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Zsound-Playlists.json")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func exportM3U(playlists: [LocalPlaylist], likes: [Track]) throws -> URL {
        var lines: [String] = ["#EXTM3U", "#PLAYLIST:Zsound Bibliothèque"]
        var allPlaylists = playlists
        if !likes.isEmpty {
            allPlaylists.insert(
                LocalPlaylist(id: "zs-likes", title: "Titres likés", tracks: likes, createdAt: Date()),
                at: 0
            )
        }
        for pl in allPlaylists where !pl.tracks.isEmpty {
            lines.append("#PLAYLIST:\(pl.title)")
            for t in pl.tracks {
                lines.append("#EXTINF:\(t.seconds),\(t.artist) - \(t.title)")
                lines.append("https://music.youtube.com/watch?v=\(t.id)")
            }
        }
        let content = lines.joined(separator: "\n")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Zsound-Playlists.m3u")
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
