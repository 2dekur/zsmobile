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

    private let cacheURL: URL
    private var refreshTask: Task<Void, Never>?

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheURL = base.appendingPathComponent("zs_release_radar.json")
        loadDiskCache()
    }

    private func loadDiskCache() {
        guard let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode(DiskRadarPayload.self, from: data)
        else { return }
        items = decoded.items
        lastUpdated = decoded.savedAt
    }

    private func saveDiskCache(_ newItems: [ReleaseRadarItem]) {
        let payload = DiskRadarPayload(savedAt: Date(), items: newItems)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    func refreshIfStale(library: LibraryStore) {
        if let last = lastUpdated, Date().timeIntervalSince(last) < 6 * 3600, !items.isEmpty {
            return
        }
        refresh(library: library, force: false)
    }

    func refresh(library: LibraryStore, force: Bool = true) {
        guard !library.offlineMode else { return }
        if !force, let last = lastUpdated, Date().timeIntervalSince(last) < 6 * 3600, !items.isEmpty {
            return
        }
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            await self?.runRefresh(library: library)
        }
    }

    private func runRefresh(library: LibraryStore) async {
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

        await withTaskGroup(of: [ReleaseRadarItem].self) { group in
            for (idx, target) in targets.enumerated() {
                group.addTask {
                    guard !Task.isCancelled else { return [] }
                    guard let page = try? await YouTube.artist(id: target.id) else { return [] }
                    let discog = DiscographyHelper.categorize(artist: page, now: now)
                    var out: [ReleaseRadarItem] = []
                    let candidates = Array((discog.singles.prefix(2) + discog.albumsAndEPs.prefix(1)).prefix(3))
                    for (pos, col) in candidates.enumerated() {
                        let yr = DiscographyHelper.extractYear(from: "\(col.title) \(col.subtitle)")
                        let badge = DiscographyHelper.isRecentDrop(
                            subtitle: col.subtitle,
                            year: yr,
                            isTopItem: pos == 0,
                            now: now
                        )
                        let score = (yr ?? 0) * 100 + (badge == .today ? 50 : (badge == .new ? 25 : 0)) + max(0, 10 - idx) - pos
                        out.append(ReleaseRadarItem(
                            id: col.id,
                            collection: col,
                            artistName: page.name.isEmpty ? target.name : page.name,
                            artistId: page.id,
                            releaseYear: yr,
                            badge: badge,
                            sortScore: score
                        ))
                    }
                    return out
                }
            }
            for await chunk in group {
                collected.append(contentsOf: chunk)
            }
        }

        guard !Task.isCancelled else { return }
        var seenColIds = Set<String>()
        let sorted = collected
            .sorted { $0.sortScore > $1.sortScore }
            .filter { seenColIds.insert($0.id).inserted }

        items = Array(sorted.prefix(24))
        lastUpdated = Date()
        saveDiskCache(items)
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
