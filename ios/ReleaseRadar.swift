// Zsound iOS: Friday Release Radar (disk-cached weekly drops from followed/top artists) & optional local Friday morning notification.
import Foundation
import UserNotifications

@MainActor
final class ReleaseRadarStore: ObservableObject {
    @Published var items: [ReleaseRadarItem] = []
    @Published var isLoading: Bool = false
    @Published var lastUpdated: Date?

    private struct DiskRadarPayload: Codable {
        let savedAt: Date
        let items: [ReleaseRadarItem]
    }

    private struct ItunesReleaseHint {
        let normTitle: String
        let date: Date
        let releaseType: String?
    }

    private let cacheURL: URL
    private var refreshTask: Task<Void, Never>?

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheURL = base.appendingPathComponent("zs_release_radar.json")
        loadDiskCache()
    }

    func item(forCollectionId id: String) -> ReleaseRadarItem? {
        items.first { $0.id == id || $0.collection.id == id }
    }

    private func loadDiskCache() {
        guard let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode(DiskRadarPayload.self, from: data)
        else { return }
        let now = Date()
        items = decoded.items.filter { item in
            DiscographyHelper.isWithinFreshnessWindow(
                date: item.releaseDate,
                year: item.releaseYear,
                maxDays: 30,
                now: now
            )
        }
        lastUpdated = decoded.savedAt
    }

    private func saveDiskCache(_ newItems: [ReleaseRadarItem]) {
        let payload = DiskRadarPayload(savedAt: Date(), items: newItems)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    func refreshIfStale(library: LibraryStore) {
        if let last = lastUpdated, Date().timeIntervalSince(last) < 3 * 3600, !items.isEmpty {
            return
        }
        refresh(library: library, force: false)
    }

    func refresh(library: LibraryStore, force: Bool = true) {
        guard !library.offlineMode else { return }
        if !force, let last = lastUpdated, Date().timeIntervalSince(last) < 3 * 3600, !items.isEmpty {
            return
        }
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            await self?.runRefresh(library: library, forceRefresh: force)
        }
    }

    func refreshAsync(library: LibraryStore, force: Bool = true) async {
        guard !library.offlineMode else { return }
        if force {
            try? FileManager.default.removeItem(at: cacheURL)
            lastUpdated = nil
        }
        refreshTask?.cancel()
        let task = Task<Void, Never> { [weak self] in
            await self?.runRefresh(library: library, forceRefresh: force)
            return
        }
        refreshTask = task
        await task.value
    }

    private func runRefresh(library: LibraryStore, forceRefresh: Bool) async {
        let followedArtists = library.saved.filter { $0.kind == .artist }
        let topNames = library.topRecommendedArtists(limit: 5)
        if followedArtists.isEmpty && topNames.isEmpty {
            items = []
            isLoading = false
            return
        }

        isLoading = true
        defer { isLoading = false }

        var targets: [(id: String, name: String)] = followedArtists.prefix(6).map { ($0.id, $0.title) }
        var seenIds = Set(targets.map(\.id))
        var seenNames = Set(targets.map { $0.name.lowercased() })

        for rawName in topNames where targets.count < 8 {
            let norm = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !norm.isEmpty, !seenNames.contains(norm) else { continue }
            if Task.isCancelled { return }
            if let res = try? await YouTube.searchAll(rawName),
               let artistCol = res.artists.first(where: { $0.id.hasPrefix("UC") }) ?? (res.top?.kind == .artist ? res.top : nil),
               seenIds.insert(artistCol.id).inserted {
                seenNames.insert(norm)
                targets.append((artistCol.id, artistCol.title))
            }
        }

        let now = Date()
        var collected: [ReleaseRadarItem] = []

        async let globalNewReleasesTask = YouTube.newReleases()

        var hintsByArtist: [String: [ItunesReleaseHint]] = [:]

        await withTaskGroup(of: (String, [ItunesReleaseHint], [ReleaseRadarItem]).self) { group in
            for target in targets {
                group.addTask {
                    guard !Task.isCancelled else { return (target.id, [], []) }
                    async let pageTask = try? YouTube.artist(id: target.id, forceRefresh: forceRefresh)
                    async let hintsTask = Self.fetchItunesReleaseDates(artistName: target.name)
                    let hints = await hintsTask
                    guard let page = await pageTask else { return (target.id, hints, []) }
                    let artistDisplay = page.name.isEmpty ? target.name : page.name
                    let discog = DiscographyHelper.categorize(artist: page, now: now)

                    // Collect singles, albums/EPs AND recent "Apparaît sur" feats
                    var candidates: [(col: CollectionItem, isTopInShelf: Bool)] = []
                    var seenCand = Set<String>()
                    let buckets: [[CollectionItem]] = [
                        Array(discog.singles.prefix(3)),
                        Array(discog.albumsAndEPs.prefix(2)),
                        Array(discog.appearsOnCollections.prefix(3)),
                    ]
                    for bucket in buckets {
                        for (pos, col) in bucket.enumerated() where seenCand.insert(col.id).inserted {
                            candidates.append((col, pos == 0))
                        }
                    }

                    var out: [ReleaseRadarItem] = []
                    for entry in candidates {
                        let col = entry.col
                        let yr = DiscographyHelper.extractYear(from: "\(col.title) \(col.subtitle)")
                        let matchedHint = Self.matchHint(forTitle: col.title, in: hints)
                        let explicitDate = DiscographyHelper.parseExplicitDate(from: col.subtitle, now: now)
                        let exactDate = matchedHint?.date ?? explicitDate
                        let effectiveYr = exactDate.map { Calendar.current.component(.year, from: $0) } ?? yr

                        // Strict freshness window: max 30 days; never keep 2022/2023/2024 old drops
                        guard DiscographyHelper.isWithinFreshnessWindow(
                            date: exactDate,
                            year: effectiveYr,
                            maxDays: 30,
                            now: now
                        ) else { continue }

                        if exactDate == nil && !entry.isTopInShelf {
                            // Avoid cluttering radar with undated secondary catalogue items
                            continue
                        }

                        var cleanType = matchedHint?.releaseType ?? DiscographyHelper.releaseTypeLabel(for: col)
                        if cleanType.isEmpty { cleanType = "Single" }

                        let badge: ReleaseBadge = {
                            if DiscographyHelper.isReleasedToday(date: exactDate, subtitle: col.subtitle, now: now) {
                                return .today
                            }
                            if let d = exactDate {
                                let days = Calendar.current.dateComponents(
                                    [.day],
                                    from: Calendar.current.startOfDay(for: d),
                                    to: Calendar.current.startOfDay(for: now)
                                ).day ?? 99
                                return days <= 7 ? .new : .none
                            }
                            return DiscographyHelper.isRecentDrop(
                                subtitle: col.subtitle,
                                year: effectiveYr,
                                isTopItem: entry.isTopInShelf,
                                now: now
                            )
                        }()

                        let sortEpoch: Int = {
                            if let exactDate {
                                return Int(exactDate.timeIntervalSince1970)
                            }
                            switch badge {
                            case .today: return Int(now.timeIntervalSince1970) - 3600
                            case .new: return Int(now.timeIntervalSince1970) - 10 * 86_400
                            case .none: return Int(now.timeIntervalSince1970) - 25 * 86_400
                            }
                        }()

                        out.append(ReleaseRadarItem(
                            id: col.id,
                            collection: col,
                            artistName: artistDisplay,
                            artistId: page.id,
                            releaseYear: effectiveYr,
                            releaseDate: exactDate,
                            releaseType: cleanType,
                            badge: badge,
                            sortScore: sortEpoch
                        ))
                    }
                    return (target.id, hints, out)
                }
            }
            for await (tid, h, chunk) in group {
                if !h.isEmpty { hintsByArtist[tid] = h }
                collected.append(contentsOf: chunk)
            }
        }

        // Cross-match YouTube Music's global FEmusic_new_releases feed with followed/top artists
        let globalNewDrops = await globalNewReleasesTask
        for col in globalNewDrops {
            let subLower = col.subtitle.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
            let matchingTarget = targets.first { target in
                let tNorm = target.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
                return !tNorm.isEmpty && subLower.contains(tNorm)
            }
            if let matchingTarget {
                let targetHints = hintsByArtist[matchingTarget.id] ?? []
                let matchedHint = Self.matchHint(forTitle: col.title, in: targetHints)
                let explicitDate = matchedHint?.date ?? DiscographyHelper.parseExplicitDate(from: col.subtitle, now: now)
                let yr = explicitDate.map { Calendar.current.component(.year, from: $0) }
                    ?? DiscographyHelper.extractYear(from: "\(col.title) \(col.subtitle)")
                    ?? Calendar.current.component(.year, from: now)
                let badge: ReleaseBadge = {
                    if DiscographyHelper.isReleasedToday(date: explicitDate, subtitle: col.subtitle, now: now) {
                        return .today
                    }
                    if let d = explicitDate {
                        let days = Calendar.current.dateComponents(
                            [.day],
                            from: Calendar.current.startOfDay(for: d),
                            to: Calendar.current.startOfDay(for: now)
                        ).day ?? 99
                        return (days >= 1 && days <= 6) ? .new : .none
                    }
                    return .none
                }()
                let sortEpoch: Int = {
                    if let explicitDate { return Int(explicitDate.timeIntervalSince1970) }
                    return Int(now.timeIntervalSince1970) - 20 * 86_400
                }()
                let rawType = matchedHint?.releaseType ?? DiscographyHelper.releaseTypeLabel(for: col)
                let cleanType = rawType.isEmpty ? "Single" : rawType
                collected.append(ReleaseRadarItem(
                    id: col.id,
                    collection: col,
                    artistName: matchingTarget.name,
                    artistId: matchingTarget.id,
                    releaseYear: yr,
                    releaseDate: explicitDate,
                    releaseType: cleanType,
                    badge: badge,
                    sortScore: sortEpoch
                ))
            }
        }

        guard !Task.isCancelled else { return }
        var seenColIds = Set<String>()
        var seenTitleArtist = Set<String>()
        let sorted = collected
            .sorted { lhs, rhs in
                if lhs.sortScore != rhs.sortScore {
                    return lhs.sortScore > rhs.sortScore
                }
                return lhs.collection.title.localizedCaseInsensitiveCompare(rhs.collection.title) == .orderedAscending
            }
            .filter { item in
                guard seenColIds.insert(item.id).inserted else { return false }
                let normKey = "\(Self.normalizeTitle(item.collection.title))|\(item.artistName.lowercased())"
                return seenTitleArtist.insert(normKey).inserted
            }

        items = Array(sorted.prefix(24))
        lastUpdated = Date()
        saveDiskCache(items)
    }

    private nonisolated static func normalizeTitle(_ raw: String) -> String {
        var s = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        if let idx = s.range(of: "(")?.lowerBound {
            s = String(s[..<idx])
        }
        if let idx = s.range(of: "[")?.lowerBound {
            s = String(s[..<idx])
        }
        let allowed = s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(allowed))
            .split(separator: " ")
            .joined(separator: " ")
            .lowercased()
    }

    private nonisolated static func matchHint(forTitle title: String, in hints: [ItunesReleaseHint]) -> ItunesReleaseHint? {
        let needle = normalizeTitle(title)
        guard !needle.isEmpty else { return nil }
        if let exact = hints.first(where: { $0.normTitle == needle }) {
            return exact
        }
        return hints.first { $0.normTitle.contains(needle) || needle.contains($0.normTitle) }
    }

    private nonisolated static func fetchItunesReleaseDates(artistName: String) async -> [ItunesReleaseHint] {
        let trimmed = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&entity=album&country=FR&limit=15")
        else { return [] }

        var req = URLRequest(url: url, timeoutInterval: 4.5)
        req.setValue("Zsound/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["results"] as? [[String: Any]]
        else { return [] }

        let isoFmt = ISO8601DateFormatter()
        isoFmt.formatOptions = [.withInternetDateTime]
        let normArtist = normalizeTitle(trimmed)

        var out: [ItunesReleaseHint] = []
        for row in rows {
            let rowArtist = normalizeTitle(row["artistName"] as? String ?? "")
            if !normArtist.isEmpty && !rowArtist.isEmpty && !rowArtist.contains(normArtist) && !normArtist.contains(rowArtist) {
                continue
            }
            guard let colName = row["collectionName"] as? String,
                  let dateStr = row["releaseDate"] as? String,
                  let parsedDate = isoFmt.date(from: dateStr)
            else { continue }
            let trackCount = row["trackCount"] as? Int
            let lowName = colName.lowercased()
            let kind: String? = {
                if lowName.contains("- single") || (trackCount != nil && trackCount! <= 2) { return "Single" }
                if lowName.contains("- ep") || (trackCount != nil && trackCount! <= 6) { return "EP" }
                if trackCount != nil && trackCount! > 6 { return "Album" }
                return nil
            }()
            let cleanNorm = normalizeTitle(colName.replacingOccurrences(of: " - Single", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: " - EP", with: "", options: .caseInsensitive))
            if !cleanNorm.isEmpty {
                out.append(ItunesReleaseHint(normTitle: cleanNorm, date: parsedDate, releaseType: kind))
            }
        }
        return out
    }
}

enum FridayRadarNotifications {
    private static let requestIdentifier = "zs.friday.radar"

    @discardableResult
    static func sync(enabled: Bool) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [requestIdentifier])
        guard enabled else { return true }

        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return false }

        let content = UNMutableNotificationContent()
        content.title = "Radar des sorties Zsound"
        content.body = "Découvre les nouvelles sorties du vendredi de tes artistes suivis."
        content.sound = .default

        var comps = DateComponents()
        comps.weekday = 6 // Vendredi
        comps.hour = 9
        comps.minute = 0

        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        let req = UNNotificationRequest(identifier: requestIdentifier, content: content, trigger: trigger)
        try? await center.add(req)
        return true
    }
}
