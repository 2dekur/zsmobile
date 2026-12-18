// Zsound iOS: shared navigation routes, track/collection components, detail screens & action sheets.
import SwiftUI

enum AppTab: Int, CaseIterable, Hashable {
    case home
    case search
    case library
    case settings

    var title: String {
        switch self {
        case .home: return "Accueil"
        case .search: return "Recherche"
        case .library: return "Bibliothèque"
        case .settings: return "Réglages"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .search: return "magnifyingglass"
        case .library: return "square.stack"
        case .settings: return "gearshape"
        }
    }

    var activeIcon: String {
        switch self {
        case .home: return "house.fill"
        case .search: return "magnifyingglass"
        case .library: return "square.stack.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

enum NavigationRoute: Hashable {
    case collection(CollectionItem)
    case artist(id: String, name: String)
    case mood(MoodItem)
    case localPlaylist(id: String)
    case liked
    case recents
    case onRepeat
    case momentMix
    case forgotten
    case discoverWeekly
    case zsMix(ZSMix)
    case downloads
    case releaseRadar
}

enum ActiveSheet: Identifiable {
    case trackMenu(Track, playlistId: String?)
    case playlistPicker(Track)
    case artistPicker(Track)
    case queue
    case sleepTimer
    case wrapped
    case equalizer
    case playlistImport

    var id: String {
        switch self {
        case .trackMenu(let t, let pl): return "menu-\(t.id)-\(pl ?? "")"
        case .playlistPicker(let t): return "pick-\(t.id)"
        case .artistPicker(let t): return "artists-\(t.id)"
        case .queue: return "queue"
        case .sleepTimer: return "sleep"
        case .wrapped: return "wrapped"
        case .equalizer: return "equalizer"
        case .playlistImport: return "playlist-import"
        }
    }
}

@MainActor
final class NavigationCoordinator: ObservableObject {
    @Published var tab: AppTab = .home
    @Published var homePath = NavigationPath()
    @Published var searchPath = NavigationPath()
    @Published var libraryPath = NavigationPath()
    @Published var settingsPath = NavigationPath()
    @Published var fullPlayerPresented = false
    @Published var activeSheet: ActiveSheet?
    @Published var searchFocusPulse: Int = 0
    @Published var pendingSearchQuery: String? = nil

    func push(_ route: NavigationRoute) {
        switch tab {
        case .home: homePath.append(route)
        case .search: searchPath.append(route)
        case .library: libraryPath.append(route)
        case .settings: settingsPath.append(route)
        }
    }

    func selectTab(_ target: AppTab) {
        Haptics.light()
        if tab == target {
            switch target {
            case .home: homePath = NavigationPath()
            case .search:
                searchPath = NavigationPath()
                searchFocusPulse &+= 1
            case .library: libraryPath = NavigationPath()
            case .settings: settingsPath = NavigationPath()
            }
        } else {
            tab = target
        }
    }

    func openTrackMenu(_ track: Track, playlistId: String? = nil) {
        Haptics.medium()
        activeSheet = .trackMenu(track, playlistId: playlistId)
    }

    func openArtist(id: String, name: String) {
        fullPlayerPresented = false
        activeSheet = nil
        push(.artist(id: id, name: name))
    }

    func openArtists(for track: Track) {
        let list = track.resolvedArtists
        if list.count == 1, let only = list.first, let bid = only.browseId, !bid.isEmpty {
            openArtist(id: bid, name: only.name)
        } else {
            Haptics.light()
            activeSheet = .artistPicker(track)
        }
    }

    func openAlbum(id: String, title: String) {
        fullPlayerPresented = false
        activeSheet = nil
        push(.collection(CollectionItem(id: id, kind: .album, title: title)))
    }

    func searchPrefilled(_ query: String) {
        fullPlayerPresented = false
        activeSheet = nil
        tab = .search
        searchPath = NavigationPath()
        pendingSearchQuery = query
    }

    func openArtistCredit(_ credit: TrackArtist) {
        if let bid = credit.browseId, !bid.isEmpty {
            openArtist(id: bid, name: credit.name)
            return
        }
        Task {
            if let res = try? await YouTube.searchAll(credit.name),
               let col = ArtistParser.bestArtistMatch(named: credit.name, top: res.top, artists: res.artists) {
                openArtist(id: col.id, name: col.title)
                return
            }
        }
    }
}

// MARK: - Reusable Rows & Cards

struct OfflineDownloadButton: View {
    let track: Track
    var compact: Bool = true
    var circleSize: CGFloat = 34

    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var offline: OfflineStore
    @EnvironmentObject private var player: PlayerEngine

    @State private var confirmDelete = false

    var body: some View {
        let p = theme.palette
        let isDownloaded = offline.isDownloaded(track.id)
        let progress = offline.progress(for: track.id)

        Button {
            if isDownloaded {
                confirmDelete = true
            } else if progress != nil {
                offline.cancelDownload(track.id)
                player.showToast("Téléchargement annulé")
            } else {
                offline.download(track, quality: library.downloadQuality) { msg in
                    player.showToast(msg)
                }
            }
        } label: {
            ZStack {
                if let progress {
                    Circle()
                        .stroke(Color.white.opacity(0.16), lineWidth: 2.2)
                        .frame(width: compact ? 22 : 26, height: compact ? 22 : 26)
                    Circle()
                        .trim(from: 0, to: CGFloat(min(1, max(0.04, progress))))
                        .stroke(p.accentLight, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: compact ? 22 : 26, height: compact ? 22 : 26)
                        .animation(.linear(duration: 0.14), value: progress)
                    Text("\(Int((progress * 100).rounded()))")
                        .font(.system(size: compact ? 7.5 : 8.5, weight: .bold).monospacedDigit())
                        .foregroundColor(p.accentLight)
                } else if isDownloaded {
                    Image(systemName: "checkmark")
                        .font(.system(size: compact ? 13 : 15, weight: .bold))
                        .foregroundColor(p.accentLight)
                        .frame(width: compact ? 22 : 26, height: compact ? 22 : 26)
                        .overlay(Circle().strokeBorder(p.accentLight.opacity(0.45), lineWidth: 1.2))
                } else {
                    Image(systemName: "arrow.down")
                        .font(.system(size: compact ? 14 : 17, weight: .medium))
                        .foregroundColor(p.textMuted)
                }
            }
            .frame(width: circleSize, height: circleSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(scale: 0.88))
        .accessibilityLabel(isDownloaded ? "Supprimer le téléchargement" : "Télécharger hors-ligne")
        .alert("Supprimer du mode hors-ligne ?", isPresented: $confirmDelete) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer", role: .destructive) {
                offline.delete(track.id)
                player.showToast("Titre supprimé du stockage hors-ligne")
            }
        } message: {
            Text("\(track.title) sera supprimé de cet appareil.")
        }
    }
}

struct BatchOfflineDownloadButton: View {
    let tracks: [Track]

    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var offline: OfflineStore
    @EnvironmentObject private var player: PlayerEngine

    var body: some View {
        let p = theme.palette
        let stats = offline.batchProgress(for: tracks)
        let allDone = stats.total > 0 && stats.downloaded >= stats.total

        Button {
            if allDone {
                player.showToast("Tous les titres sont déjà téléchargés")
            } else if stats.isDownloading {
                for t in tracks { offline.cancelDownload(t.id) }
                player.showToast("Téléchargements annulés")
            } else {
                offline.downloadBatch(tracks, quality: library.downloadQuality) { msg in
                    player.showToast(msg)
                }
            }
        } label: {
            ZStack {
                Circle()
                    .fill(allDone ? p.accent.opacity(0.24) : p.cardFill)
                    .frame(width: 44, height: 44)
                    .overlay(
                        Circle().strokeBorder(allDone ? p.accentLight.opacity(0.55) : p.edge, lineWidth: 1)
                    )

                if stats.isDownloading {
                    Circle()
                        .trim(from: 0, to: CGFloat(max(0.05, stats.progress)))
                        .stroke(p.accentLight, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 34, height: 34)
                    Text("\(Int((stats.progress * 100).rounded()))%")
                        .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                        .foregroundColor(p.accentLight)
                } else {
                    Image(systemName: allDone ? "checkmark" : "arrow.down")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(allDone ? p.accentLight : p.textPrimary)
                }
            }
        }
        .disabled(tracks.isEmpty)
        .buttonStyle(PressScaleStyle(scale: 0.90))
        .accessibilityLabel(allDone ? "Disponible hors-ligne" : "Tout télécharger hors-ligne")
    }
}

struct TrackRowView: View {
    let track: Track
    let index: Int?
    var showNumber: Bool = false
    var playlistId: String? = nil
    let onPlay: () -> Void

    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var offline: OfflineStore
    @EnvironmentObject private var nav: NavigationCoordinator

    private var isCurrent: Bool { player.current?.id == track.id }

    var body: some View {
        let p = theme.palette
        let isOffline = offline.isDownloaded(track.id)
        HStack(spacing: 2) {
            TrackRowContent(
                track: track,
                index: index,
                showNumber: showNumber,
                isCurrent: isCurrent,
                isPlaying: player.isPlaying,
                isLiked: library.isLiked(track.id),
                isDownloaded: isOffline,
                palette: p,
                onPrewarm: { player.prewarmTouchDown(track) },
                onPlay: onPlay
            )
            .equatable()

            OfflineDownloadButton(track: track, compact: true, circleSize: 34)

            Button {
                nav.openTrackMenu(track, playlistId: playlistId)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(p.textMuted)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Options pour \(track.title)")
        }
        .padding(.trailing, 10)
        .contextMenu {
            Button {
                let liked = library.toggleLike(track)
                player.showToast(liked ? "Ajouté aux titres likés" : "Retiré des titres likés")
            } label: {
                Label(library.isLiked(track.id) ? "Retirer des titres likés" : "Aimer", systemImage: library.isLiked(track.id) ? "heart.slash" : "heart")
            }
            if isOffline {
                Button(role: .destructive) {
                    offline.delete(track.id)
                    player.showToast("Supprimé du stockage hors-ligne")
                } label: {
                    Label("Supprimer le téléchargement", systemImage: "trash")
                }
            } else {
                Button {
                    offline.download(track, quality: library.downloadQuality) { msg in
                        player.showToast(msg)
                    }
                } label: {
                    Label("Télécharger hors-ligne", systemImage: "arrow.down.circle")
                }
            }
            Button { player.playNext(track) } label: {
                Label("Lire ensuite", systemImage: "text.insert")
            }
            Button { player.addToQueue(track) } label: {
                Label("Ajouter à la file", systemImage: "text.badge.plus")
            }
            Button { nav.activeSheet = .playlistPicker(track) } label: {
                Label("Ajouter à une playlist", systemImage: "plus.rectangle.on.rectangle")
            }
            Button {
                Task { await player.startRadio(for: track) }
            } label: {
                Label("Radio du titre", systemImage: "dot.radiowaves.left.and.right")
            }
            if track.resolvedArtists.count == 1, let artistId = track.resolvedArtists.first?.browseId, !artistId.isEmpty {
                Button { nav.openArtist(id: artistId, name: track.resolvedArtists[0].name) } label: {
                    Label("Voir l'artiste", systemImage: "person.circle")
                }
            }
            if let albumId = track.albumId, !albumId.isEmpty {
                Button { nav.openAlbum(id: albumId, title: track.album) } label: {
                    Label("Voir l'album", systemImage: "opticaldisc")
                }
            }
        }
    }
}

private struct PrewarmPressStyle: ButtonStyle {
    var scale: CGFloat = 0.985
    let onPressDown: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { pressed in
                if pressed { onPressDown() }
            }
    }
}

private struct TrackRowContent: View, Equatable {
    let track: Track
    let index: Int?
    let showNumber: Bool
    let isCurrent: Bool
    let isPlaying: Bool
    let isLiked: Bool
    let isDownloaded: Bool
    let palette: ZSPalette
    let onPrewarm: () -> Void
    let onPlay: () -> Void

    static func == (lhs: TrackRowContent, rhs: TrackRowContent) -> Bool {
        lhs.track == rhs.track
            && lhs.index == rhs.index
            && lhs.showNumber == rhs.showNumber
            && lhs.isCurrent == rhs.isCurrent
            && lhs.isPlaying == rhs.isPlaying
            && lhs.isLiked == rhs.isLiked
            && lhs.isDownloaded == rhs.isDownloaded
            && lhs.palette == rhs.palette
    }

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 12) {
                if showNumber, let index {
                    Group {
                        if isCurrent {
                            AnimatedEqualizer(isPlaying: isPlaying)
                        } else {
                            Text("\(index + 1)")
                                .font(.system(size: 14, weight: .medium).monospacedDigit())
                                .foregroundColor(palette.textMuted)
                        }
                    }
                    .frame(width: 26, alignment: .center)
                } else {
                    ZStack {
                        CachedAsyncImage(urlString: sizedThumb(track.thumbnail, px: 120), cornerRadius: 7)
                            .frame(width: 48, height: 48)
                        if isCurrent {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.black.opacity(0.45))
                                .frame(width: 48, height: 48)
                            AnimatedEqualizer(isPlaying: isPlaying)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(track.title)
                        .font(.system(size: 15.5, weight: isCurrent ? .semibold : .medium))
                        .foregroundColor(isCurrent ? palette.accentLight : palette.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if isDownloaded {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(palette.accentLight)
                        }
                        if isLiked {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 10))
                                .foregroundColor(palette.accentLight)
                        }
                        Text(track.artist + (showNumber && track.seconds > 0 ? " · \(formatTime(Double(track.seconds)))" : ""))
                            .font(.system(size: 13))
                            .foregroundColor(palette.textMuted)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PrewarmPressStyle(scale: 0.985, onPressDown: onPrewarm))
        .padding(.leading, 16)
        .padding(.vertical, 6)
    }
}

struct TrackCardView: View {
    let track: Track
    let onTap: () -> Void

    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var player: PlayerEngine

    private var isCurrent: Bool { player.current?.id == track.id }

    var body: some View {
        let p = theme.palette
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    CachedAsyncImage(urlString: sizedThumb(track.thumbnail, px: 300), cornerRadius: 12)
                        .frame(width: 148, height: 148)
                        .shadow(color: .black.opacity(0.28), radius: 6, y: 3)
                    if isCurrent {
                        ZStack {
                            Circle().fill(p.accent).frame(width: 30, height: 30)
                            AnimatedEqualizer(isPlaying: player.isPlaying)
                        }
                        .padding(8)
                    }
                }
                Text(track.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(isCurrent ? p.accentLight : p.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(track.artist)
                    .font(.system(size: 12.5))
                    .foregroundColor(p.textMuted)
                    .lineLimit(1)
            }
            .frame(width: 148, alignment: .leading)
        }
        .buttonStyle(PressScaleStyle())
    }
}

struct CollectionCardView: View {
    let item: CollectionItem
    let onTap: () -> Void

    @EnvironmentObject private var theme: ThemeManager

    var body: some View {
        let p = theme.palette
        let isArtist = item.kind == .artist
        Button(action: onTap) {
            VStack(alignment: isArtist ? .center : .leading, spacing: 8) {
                if item.isEditorialZS {
                    ZStack(alignment: .topLeading) {
                        CachedAsyncImage(
                            urlString: sizedThumb(item.thumbnail, px: 300),
                            cornerRadius: 12,
                            isCircle: false
                        )
                        .scaleEffect(1.07)
                        .frame(width: 148, height: 148)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        RadialGradient(
                            colors: [Color.black.opacity(0.62), .clear],
                            center: .topLeading,
                            startRadius: 4,
                            endRadius: 52
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        ZsoundLogoMark(size: 26)
                            .padding(8)
                    }
                    .frame(width: 148, height: 148)
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 3)
                } else {
                    CachedAsyncImage(
                        urlString: sizedThumb(item.thumbnail, px: 300),
                        cornerRadius: 12,
                        isCircle: isArtist
                    )
                    .frame(width: 148, height: 148)
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 3)
                }

                Text(item.zsDisplayTitle)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(p.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(isArtist ? .center : .leading)
                Text(isArtist ? "Artiste" : item.displaySubtitle)
                    .font(.system(size: 12.5))
                    .foregroundColor(p.textMuted)
                    .lineLimit(1)
            }
            .frame(width: 148, alignment: isArtist ? .center : .leading)
        }
        .buttonStyle(PressScaleStyle())
    }
}

struct ShelfView: View {
    let shelf: Shelf
    let onOpenCollection: (CollectionItem) -> Void
    let onPlayTrack: (Int) -> Void

    @EnvironmentObject private var theme: ThemeManager

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ZSEditorial.brandShelfTitle(shelf.title))
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(theme.palette.textPrimary)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(Array(shelf.tracks.enumerated()), id: \.offset) { idx, track in
                        TrackCardView(track: track) {
                            onPlayTrack(idx)
                        }
                    }
                    ForEach(shelf.collections) { col in
                        CollectionCardView(item: col) {
                            onOpenCollection(col)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

// MARK: - Collection Detail View (Album / Online Playlist)

struct CollectionDetailView: View {
    let item: CollectionItem

    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var radar: ReleaseRadarStore
    @EnvironmentObject private var nav: NavigationCoordinator

    @State private var page: CollectionPage?
    @State private var isLoading = true
    @State private var error: String?
    @State private var ambientColor: Color?

    var body: some View {
        let p = theme.palette
        ScrollView {
            if isLoading {
                VStack(spacing: 16) {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(p.cardFill)
                        .frame(width: 220, height: 220)
                        .padding(.top, 24)
                    ForEach(0..<7, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 10)
                            .fill(p.cardFill)
                            .frame(height: 54)
                            .padding(.horizontal, 16)
                    }
                }
            } else if let error {
                VStack(spacing: 14) {
                    Text(error).foregroundColor(p.textMuted).multilineTextAlignment(.center)
                    Button("Réessayer") { Task { await load() } }
                        .padding(.horizontal, 20).padding(.vertical, 10)
                        .background(p.accent).foregroundColor(.white).clipShape(Capsule())
                }
                .padding(.top, 80)
                .frame(maxWidth: .infinity)
            } else if let page {
                let displayCol = CollectionItem(
                    id: page.id,
                    kind: page.kind,
                    title: page.title.isEmpty ? item.title : page.title,
                    subtitle: page.subtitle.isEmpty ? item.subtitle : page.subtitle,
                    thumbnail: page.thumbnail.isEmpty ? item.thumbnail : page.thumbnail
                )
                let credits = page.resolvedArtists
                let radarMatch = radar.item(forCollectionId: page.id)
                let isToday = DiscographyHelper.isReleasedToday(date: radarMatch?.releaseDate, subtitle: page.subtitle)
                let cleanType = DiscographyHelper.releaseTypeLabel(for: displayCol, trackCount: page.tracks.count)
                let yearText = radarMatch?.releaseYear.map(String.init)
                    ?? DiscographyHelper.extractYear(from: "\(page.subtitle) \(item.subtitle)").map(String.init)
                let headerGlow = ambientColor ?? p.accent

                LazyVStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Spacer()
                            ZStack(alignment: .topLeading) {
                                CachedAsyncImage(urlString: sizedThumb(displayCol.thumbnail, px: 544), cornerRadius: 12)
                                    .frame(width: 222, height: 222)
                                if displayCol.isEditorialZS {
                                    LinearGradient(
                                        colors: [.clear, Color(hex: displayCol.zsAccentHex).opacity(0.55)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                    .frame(width: 222, height: 222)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    ZsoundLogoMark(size: 30)
                                        .padding(12)
                                }
                            }
                            .shadow(color: .black.opacity(0.55), radius: 24, y: 12)
                            Spacer()
                        }
                        .padding(.bottom, 6)

                        Text(displayCol.zsDisplayTitle)
                            .font(.system(size: 24, weight: .heavy))
                            .foregroundColor(p.textPrimary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if !credits.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    // Stacked circular mini-avatars (strictly deduplicated)
                                    let avatarEntries: [(credit: TrackArtist, thumb: String?)] = {
                                        var usedKeys = Set<String>()
                                        let coverKey = ArtistParser.canonicalThumbKey(displayCol.thumbnail)
                                        if !coverKey.isEmpty { usedKeys.insert(coverKey) }
                                        return Array(credits.prefix(4)).map { credit in
                                            let savedThumb = library.saved.first {
                                                $0.kind == .artist && (
                                                    (!((credit.browseId ?? "").isEmpty) && $0.id == credit.browseId)
                                                    || ArtistParser.namesMatch($0.title, credit.name)
                                                )
                                            }?.thumbnail
                                            guard let savedThumb, !savedThumb.isEmpty else {
                                                return (credit, nil)
                                            }
                                            let key = ArtistParser.canonicalThumbKey(savedThumb)
                                            guard !key.isEmpty, usedKeys.insert(key).inserted else {
                                                return (credit, nil)
                                            }
                                            return (credit, savedThumb)
                                        }
                                    }()
                                    HStack(spacing: -7) {
                                        ForEach(Array(avatarEntries.enumerated()), id: \.element.credit.id) { idx, entry in
                                            let credit = entry.credit
                                            let savedThumb = entry.thumb
                                            Group {
                                                if let savedThumb, !savedThumb.isEmpty {
                                                    CachedAsyncImage(urlString: sizedThumb(savedThumb, px: 96), isCircle: true)
                                                        .id("\(credit.id)-\(savedThumb)")
                                                } else {
                                                    Circle()
                                                        .fill(Color(hex: "18181D"))
                                                        .overlay(
                                                            Text(ArtistParser.initials(for: credit.name))
                                                                .font(.system(size: 9.5, weight: .bold))
                                                                .foregroundColor(.white)
                                                        )
                                                }
                                            }
                                            .frame(width: 24, height: 24)
                                            .clipShape(Circle())
                                            .overlay(Circle().strokeBorder(p.bg, lineWidth: 1.8))
                                            .zIndex(Double(10 - idx))
                                        }
                                    }

                                    HStack(spacing: 0) {
                                        ForEach(Array(credits.enumerated()), id: \.element.id) { idx, credit in
                                            if idx > 0 {
                                                Text(" • ")
                                                    .font(.system(size: 14, weight: .medium))
                                                    .foregroundColor(p.textMuted)
                                            }
                                            Button {
                                                Haptics.light()
                                                nav.openArtistCredit(credit)
                                            } label: {
                                                Text(credit.name)
                                                    .font(.system(size: 14.5, weight: .semibold))
                                                    .foregroundColor(p.textPrimary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } else if !page.artist.isEmpty {
                            Text(page.artist)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundColor(p.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        // Spotify-style left-aligned metadata line
                        HStack(spacing: 5) {
                            if isToday {
                                Text("Aujourd'hui · Dernière sortie")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundColor(p.accentLight)
                                Text("·")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                            let restParts: [String] = isToday
                                ? [cleanType, pluralFR(page.tracks.count, "titre"), formatTotalDuration(page.tracks)]
                                : [cleanType, yearText ?? "", pluralFR(page.tracks.count, "titre"), formatTotalDuration(page.tracks)]
                            Text(restParts.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 12.5))
                                .foregroundColor(p.textMuted)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 12) {
                            Button {
                                let saved = library.toggleSave(displayCol)
                                player.showToast(saved ? "Ajouté à ta bibliothèque" : "Retiré de ta bibliothèque")
                            } label: {
                                Image(systemName: library.isSaved(displayCol.id) ? "heart.fill" : "heart")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(library.isSaved(displayCol.id) ? p.accentLight : p.textPrimary)
                                    .frame(width: 44, height: 44)
                                    .background(p.cardFill)
                                    .clipShape(Circle())
                                    .overlay(Circle().strokeBorder(p.edge, lineWidth: 1))
                            }

                            BatchOfflineDownloadButton(tracks: page.tracks)

                            Spacer()

                            Button {
                                let rand = Int.random(in: 0..<max(1, page.tracks.count))
                                player.playList(
                                    page.tracks,
                                    startAt: rand,
                                    source: PlaySource(title: displayCol.title, kind: displayCol.kind, id: displayCol.id),
                                    shuffle: true
                                )
                                library.rememberCollection(displayCol)
                            } label: {
                                Image(systemName: "shuffle")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(p.textPrimary)
                                    .frame(width: 44, height: 44)
                                    .background(p.cardFill)
                                    .clipShape(Circle())
                                    .overlay(Circle().strokeBorder(p.edge, lineWidth: 1))
                            }

                            Button {
                                player.playList(
                                    page.tracks,
                                    startAt: 0,
                                    source: PlaySource(title: displayCol.title, kind: displayCol.kind, id: displayCol.id),
                                    shuffle: false
                                )
                                library.rememberCollection(displayCol)
                            } label: {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 22))
                                    .foregroundColor(.white)
                                    .frame(width: 56, height: 56)
                                    .background(p.accent)
                                    .clipShape(Circle())
                                    .shadow(color: p.accent.opacity(0.45), radius: 14, y: 6)
                            }
                            .buttonStyle(PressScaleStyle())
                        }
                        .padding(.top, 8)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .top) {
                        LinearGradient(
                            stops: [
                                .init(color: headerGlow.opacity(p.isOLED ? 0.56 : 0.62), location: 0.0),
                                .init(color: headerGlow.opacity(p.isOLED ? 0.22 : 0.28), location: 0.48),
                                .init(color: p.bg, location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 430)
                        .ignoresSafeArea(edges: .top)
                        .animation(.easeOut(duration: 0.35), value: ambientColor)
                    }

                    ForEach(Array(page.tracks.enumerated()), id: \.offset) { idx, track in
                        TrackRowView(
                            track: track,
                            index: idx,
                            showNumber: page.kind == .album
                        ) {
                            player.playList(
                                page.tracks,
                                startAt: idx,
                                source: PlaySource(title: displayCol.title, kind: displayCol.kind, id: displayCol.id)
                            )
                            library.rememberCollection(displayCol)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, player.current != nil ? 142 : 84)
            }
        }
        .scrollIndicators(.hidden)
        .background(ZSBackgroundView())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task(id: item.id) {
            await load()
        }
    }

    private func load() async {
        isLoading = true
        error = nil
        if !item.thumbnail.isEmpty {
            Task { @MainActor in
                if let c = await DominantColorCache.extract(from: item.thumbnail) {
                    ambientColor = c
                }
            }
        }
        do {
            let fetched = try await YouTube.collection(id: item.id)
            page = fetched
            player.prewarm(tracks: fetched.tracks, limit: 3)
            let thumb = fetched.thumbnail.isEmpty ? item.thumbnail : fetched.thumbnail
            if !thumb.isEmpty, let c = await DominantColorCache.extract(from: thumb) {
                ambientColor = c
            }
        } catch {
            self.error = "Impossible de charger. Vérifie ta connexion."
        }
        isLoading = false
    }
}

// MARK: - Local Collection View (Likes, Recents, Local Playlist, ZS Mix)

struct LocalCollectionView: View {
    enum Mode {
        case liked
        case recents
        case onRepeat
        case momentMix
        case forgotten
        case discoverWeekly
        case downloads
        case playlist(id: String)
        case zsMix(ZSMix)
    }

    let mode: Mode

    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var offline: OfflineStore
    @Environment(\.dismiss) private var dismiss

    @State private var showRenameAlert = false
    @State private var renameText = ""
    @State private var showDeleteConfirm = false
    @State private var showClearDownloadsConfirm = false
    @State private var computedMixTracks: [Track]? = nil
    @State private var mixLoading = false

    private var playlist: LocalPlaylist? {
        if case .playlist(let id) = mode {
            return library.playlists.first { $0.id == id }
        }
        return nil
    }

    private var title: String {
        switch mode {
        case .liked: return "Titres likés"
        case .recents: return "Écoutés récemment"
        case .onRepeat: return "En boucle"
        case .momentMix: return DayMoment.current().titleFR
        case .forgotten: return "Favoris oubliés"
        case .discoverWeekly: return "Découvertes de la semaine"
        case .downloads: return "Téléchargements"
        case .playlist: return playlist?.title ?? "Playlist"
        case .zsMix(let mix): return mix.title
        }
    }

    private var tracks: [Track] {
        switch mode {
        case .liked: return library.likes
        case .recents: return library.recents
        case .onRepeat: return library.onRepeatTracks()
        case .momentMix: return library.momentMixTracks()
        case .forgotten: return library.forgottenTracks()
        case .discoverWeekly: return computedMixTracks ?? library.discoverWeeklyTracks
        case .downloads: return offline.tracks
        case .playlist: return playlist?.tracks ?? []
        case .zsMix(let mix): return computedMixTracks ?? mix.tracks
        }
    }

    private var source: PlaySource {
        switch mode {
        case .liked: return PlaySource(title: "Titres likés", kind: .liked, id: "liked")
        case .recents: return PlaySource(title: "Écoutés récemment", kind: .recent, id: "recent")
        case .onRepeat: return PlaySource(title: "En boucle", kind: .mix, id: "on-repeat")
        case .momentMix: return PlaySource(title: DayMoment.current().titleFR, kind: .mix, id: "moment")
        case .forgotten: return PlaySource(title: "Favoris oubliés", kind: .mix, id: "forgotten")
        case .discoverWeekly: return PlaySource(title: "Découvertes de la semaine", kind: .mix, id: "discover-weekly")
        case .downloads: return PlaySource(title: "Téléchargements", kind: .downloads, id: "downloads")
        case .playlist(let id): return PlaySource(title: title, kind: .local, id: id)
        case .zsMix(let mix): return PlaySource(title: mix.title, kind: .mix, id: mix.id)
        }
    }

    var body: some View {
        let p = theme.palette
        ScrollView {
            LazyVStack(spacing: 0) {
                VStack(spacing: 12) {
                    coverArt(p)
                        .frame(width: 204, height: 204)
                        .shadow(color: .black.opacity(0.48), radius: 22, y: 12)

                    Text(title)
                        .font(.system(size: 26, weight: .heavy))
                        .foregroundColor(p.textPrimary)
                        .multilineTextAlignment(.center)

                    if case .zsMix(let mix) = mode {
                        Text(mix.subtitle + " · Algorithme ZS")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(p.accentLight)
                            .multilineTextAlignment(.center)
                    } else if case .discoverWeekly = mode {
                        Text("Nouveautés choisies selon ton profil d'écoute · Renouvelé chaque lundi")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(p.accentLight)
                            .multilineTextAlignment(.center)
                    }

                    if case .downloads = mode {
                        Text("\(pluralFR(tracks.count, "titre")) · \(formatStorageBytes(offline.totalBytes))")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(p.accentLight)
                        if !library.pendingRedownloadTracks.isEmpty {
                            Button {
                                Haptics.light()
                                let pending = library.pendingRedownloadTracks
                                offline.downloadBatch(pending, quality: library.downloadQuality) { msg in
                                    player.showToast(msg)
                                }
                                library.clearPendingRedownloads()
                            } label: {
                                Label(
                                    "Retélécharger mes \(pluralFR(library.pendingRedownloadTracks.count, "titre")) hors-ligne",
                                    systemImage: "arrow.down.circle.fill"
                                )
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 16)
                                .frame(height: 38)
                                .background(p.accent)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(PressScaleStyle())
                            .padding(.top, 6)
                        }
                    } else if !tracks.isEmpty {
                        Text("\(pluralFR(tracks.count, "titre")) · \(formatTotalDuration(tracks))")
                            .font(.system(size: 13))
                            .foregroundColor(p.textMuted)
                    }

                    if !tracks.isEmpty {
                        HStack(spacing: 12) {
                            if case .downloads = mode {
                                EmptyView()
                            } else {
                                BatchOfflineDownloadButton(tracks: tracks)
                            }
                            Spacer()
                            Button {
                                let idx = Int.random(in: 0..<tracks.count)
                                player.playList(tracks, startAt: idx, source: source, shuffle: true)
                            } label: {
                                Image(systemName: "shuffle")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(p.textPrimary)
                                    .frame(width: 44, height: 44)
                                    .background(p.cardFill)
                                    .clipShape(Circle())
                            }

                            Button {
                                player.playList(tracks, startAt: 0, source: source, shuffle: false)
                            } label: {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 22))
                                    .foregroundColor(.white)
                                    .frame(width: 56, height: 56)
                                    .background(p.accent)
                                    .clipShape(Circle())
                                    .shadow(color: p.accent.opacity(0.45), radius: 14, y: 6)
                            }
                            .buttonStyle(PressScaleStyle())
                        }
                        .padding(.top, 6)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 16)

                if mixLoading && tracks.count <= 1 {
                    VStack(spacing: 10) {
                        ForEach(0..<6, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 10)
                                .fill(p.cardFill)
                                .frame(height: 54)
                                .padding(.horizontal, 16)
                        }
                    }
                    .padding(.top, 8)
                } else if tracks.isEmpty {
                    Text(emptyText)
                        .font(.system(size: 14.5))
                        .foregroundColor(p.textMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.top, 28)
                } else {
                    let plId: String? = {
                        if case .playlist(let id) = mode { return id }
                        return nil
                    }()
                    ForEach(Array(tracks.enumerated()), id: \.offset) { idx, track in
                        TrackRowView(track: track, index: idx, playlistId: plId) {
                            player.playList(tracks, startAt: idx, source: source)
                        }
                    }
                }
            }
            .padding(.bottom, player.current != nil ? 142 : 84)
        }
        .scrollIndicators(.hidden)
        .background(ZSBackgroundView())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            if case .zsMix(let mix) = mode, computedMixTracks == nil {
                mixLoading = true
                let generated = await YouTube.buildMix(
                    seed: mix.seed,
                    profile: library.listenerProfile(),
                    liked: library.likes,
                    recent: library.recents,
                    mode: library.algoMode,
                    limit: 35
                )
                let combined = [mix.seed] + generated.filter { $0.id != mix.seed.id }
                computedMixTracks = combined
                mixLoading = false
            } else if case .discoverWeekly = mode, computedMixTracks == nil {
                await loadDiscoverWeekly(force: false)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if case .discoverWeekly = mode {
                    Button {
                        Task { await loadDiscoverWeekly(force: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(p.accentLight)
                    }
                    .disabled(mixLoading)
                    .accessibilityLabel("Actualiser les découvertes")
                } else if case .playlist(let id) = mode, let pl = playlist {
                    Menu {
                        Button {
                            renameText = pl.title
                            showRenameAlert = true
                        } label: {
                            Label("Renommer", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("Supprimer la playlist", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .alert("Renommer la playlist", isPresented: $showRenameAlert) {
                        TextField("Nom de la playlist", text: $renameText)
                        Button("Annuler", role: .cancel) {}
                        Button("Enregistrer") { library.renamePlaylist(id: id, to: renameText) }
                    }
                    .alert("Supprimer « \(pl.title) » ?", isPresented: $showDeleteConfirm) {
                        Button("Annuler", role: .cancel) {}
                        Button("Supprimer", role: .destructive) {
                            library.deletePlaylist(id: id)
                            dismiss()
                        }
                    }
                } else if case .recents = mode, !tracks.isEmpty {
                    Button("Effacer") {
                        library.clearHistory()
                        player.showToast("Historique effacé")
                    }
                    .foregroundColor(p.accentLight)
                } else if case .downloads = mode, !tracks.isEmpty {
                    Button("Tout vider", role: .destructive) {
                        showClearDownloadsConfirm = true
                    }
                    .foregroundColor(Color.red.opacity(0.9))
                    .alert("Supprimer tous les téléchargements ?", isPresented: $showClearDownloadsConfirm) {
                        Button("Annuler", role: .cancel) {}
                        Button("Tout supprimer", role: .destructive) {
                            offline.deleteAll()
                            player.showToast("Téléchargements supprimés")
                        }
                    } message: {
                        Text("\(pluralFR(offline.entries.count, "titre")) (\(formatStorageBytes(offline.totalBytes))) seront supprimés de l'appareil.")
                    }
                }
            }
        }
    }

    private func loadDiscoverWeekly(force: Bool) async {
        let week = ZSAlgorithm.localWeek()
        if !force && library.isDiscoverWeeklyFresh() {
            computedMixTracks = library.discoverWeeklyTracks
            return
        }
        let seeds = library.discoverWeeklySeeds()
        guard !seeds.isEmpty else { return }
        mixLoading = true
        let excluded = Set((library.likes + library.recents).map(\.id))
        let salt = force ? Int(Date().timeIntervalSince1970) : week
        let generated = await YouTube.buildDiscoverWeekly(
            seeds: seeds,
            profile: library.listenerProfile(),
            excludedIds: excluded,
            limit: 25,
            weekSeed: salt
        )
        if !generated.isEmpty {
            computedMixTracks = generated
            library.saveDiscoverWeekly(generated, week: week)
        }
        mixLoading = false
    }

    private var emptyText: String {
        switch mode {
        case .liked: return "Appuie sur le cœur dans le lecteur pour garder tes titres favoris ici."
        case .recents: return "Rien écouté pour l'instant."
        case .onRepeat: return "Écoute un titre au moins 3 fois pour le voir apparaître ici."
        case .momentMix: return "Ton historique à cette heure de la journée apparaîtra ici."
        case .forgotten: return "Tes anciens coups de cœur mis de côté reviendront ici."
        case .discoverWeekly: return "Écoute ou like quelques titres pour débloquer tes Découvertes de la semaine."
        case .downloads: return "Télécharge des titres, albums ou playlists avec la flèche ↓ pour les écouter sans connexion."
        case .playlist: return "Ajoute des titres avec ⋯ puis « Ajouter à une playlist »."
        case .zsMix: return "Écoute quelques titres pour générer ton mix personnalisé."
        }
    }

    @ViewBuilder
    private func coverArt(_ p: ZSPalette) -> some View {
        switch mode {
        case .liked:
            ZSCategoryTile(icon: "heart.fill", accentTint: .white, size: 170, cornerRadius: 20, iconSize: 54)
        case .recents:
            ZSCategoryTile(icon: "clock", accentTint: .white, size: 170, cornerRadius: 20, iconSize: 54)
        case .onRepeat:
            ZSCategoryTile(icon: "repeat", accentTint: .white, size: 170, cornerRadius: 20, iconSize: 54)
        case .momentMix:
            ZSCategoryTile(icon: "waveform", accentTint: .white, size: 170, cornerRadius: 20, iconSize: 54)
        case .forgotten:
            ZSCategoryTile(icon: "clock.arrow.circlepath", accentTint: .white, size: 170, cornerRadius: 20, iconSize: 54)
        case .downloads:
            ZSCategoryTile(icon: "arrow.down", accentTint: .white, size: 170, cornerRadius: 20, iconSize: 54)
        case .discoverWeekly:
            ZSCategoryTile(icon: "sparkles", accentTint: .white, size: 170, cornerRadius: 20, iconSize: 54)
        case .zsMix(let mix):
            ZStack(alignment: .bottomLeading) {
                CachedAsyncImage(urlString: sizedThumb(mix.thumbnail, px: 544), cornerRadius: 14)
                LinearGradient(colors: [.clear, Color(hex: mix.accentHex).opacity(0.92)], startPoint: .top, endPoint: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading) {
                    ZLogoGlyph()
                        .stroke(.white, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                        .frame(width: 22, height: 22)
                    Spacer()
                    Text(mix.title).font(.system(size: 24, weight: .heavy)).foregroundColor(.white)
                    Text(mix.subtitle).font(.system(size: 13)).foregroundColor(.white.opacity(0.88))
                }
                .padding(16)
            }
        case .playlist:
            if tracks.count >= 4 {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        CachedAsyncImage(urlString: sizedThumb(tracks[0].thumbnail, px: 240), cornerRadius: 0)
                        CachedAsyncImage(urlString: sizedThumb(tracks[1].thumbnail, px: 240), cornerRadius: 0)
                    }
                    HStack(spacing: 0) {
                        CachedAsyncImage(urlString: sizedThumb(tracks[2].thumbnail, px: 240), cornerRadius: 0)
                        CachedAsyncImage(urlString: sizedThumb(tracks[3].thumbnail, px: 240), cornerRadius: 0)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if let first = tracks.first {
                CachedAsyncImage(urlString: sizedThumb(first.thumbnail, px: 544), cornerRadius: 14)
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(p.cardFill)
                    .overlay(Image(systemName: "music.note.list").font(.system(size: 56)).foregroundColor(p.accentLight))
            }
        }
    }
}

// MARK: - Artist Detail View

struct ArtistDetailView: View {
    let id: String
    let name: String

    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var nav: NavigationCoordinator

    @State private var artist: ArtistPage?
    @State private var isLoading = true
    @State private var error: String?
    @State private var category: ArtistDiscographyCategory = .all
    @State private var groupByYear: Bool = false

    var body: some View {
        let p = theme.palette
        let resolvedNavTitle: String = {
            let fetched = artist?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !fetched.isEmpty && fetched.caseInsensitiveCompare("Artiste") != .orderedSame {
                return fetched
            }
            let passed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return passed.isEmpty ? "Artiste" : passed
        }()
        ScrollView {
            if isLoading {
                VStack(spacing: 16) {
                    ShimmerBox(cornerRadius: 0).frame(height: 300)
                    ForEach(0..<5, id: \.self) { _ in
                        ShimmerBox(cornerRadius: 12).frame(height: 54).padding(.horizontal, 16)
                    }
                }
            } else if let error {
                VStack(spacing: 14) {
                    Text(error).foregroundColor(p.textMuted)
                    Button("Réessayer") { Task { await load() } }
                        .padding(.horizontal, 20).padding(.vertical, 10)
                        .background(p.accent).foregroundColor(.white).clipShape(Capsule())
                }
                .padding(.top, 90)
                .frame(maxWidth: .infinity)
            } else if let artist {
                let col = CollectionItem(id: artist.id, kind: .artist, title: artist.name, thumbnail: artist.thumbnail)
                let discog = DiscographyHelper.categorize(
                    artist: artist,
                    extraTracks: library.likes + library.recents
                )
                let listenCount = library.listenCount(forArtistName: artist.name, artistId: artist.id)
                let followed = library.isSaved(artist.id)

                LazyVStack(alignment: .leading, spacing: 20) {
                    // Hero Banner with fluid fade into pure OLED black
                    ZStack(alignment: .bottomLeading) {
                        CachedAsyncImage(urlString: artist.thumbnail, cornerRadius: 0)
                            .frame(maxWidth: .infinity)
                            .frame(height: 320)
                            .clipped()
                        LinearGradient(
                            colors: [.clear, p.bg.opacity(0.68), p.bg],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        VStack(alignment: .leading, spacing: 6) {
                            Text(artist.name)
                                .font(.system(size: 34, weight: .black))
                                .foregroundColor(.white)
                                .lineLimit(2)
                                .shadow(color: .black.opacity(0.45), radius: 12)
                            HStack(spacing: 8) {
                                if !artist.subtitle.isEmpty {
                                    Text(artist.subtitle)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(p.textSecondary)
                                }
                                if listenCount > 0 {
                                    if !artist.subtitle.isEmpty {
                                        Text("·").foregroundColor(p.textMuted)
                                    }
                                    Text("\(pluralFR(listenCount, "titre")) écouté\(listenCount > 1 ? "s" : "") chez cet artiste")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundColor(p.accentLight)
                                }
                            }
                        }
                        .padding(16)
                    }

                    // Action Bar: Lire, Aléatoire, Suivre, Mix Artiste
                    HStack(spacing: 10) {
                        if !artist.topSongs.isEmpty {
                            Button {
                                Haptics.medium()
                                player.playList(
                                    artist.topSongs,
                                    startAt: 0,
                                    source: PlaySource(title: artist.name, kind: .artist, id: artist.id),
                                    shuffle: false
                                )
                                library.rememberCollection(col)
                            } label: {
                                Label("Lire", systemImage: "play.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 18)
                                    .frame(height: 40)
                                    .background(p.accent)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(PressScaleStyle())

                            Button {
                                Haptics.light()
                                player.playList(
                                    artist.topSongs,
                                    startAt: 0,
                                    source: PlaySource(title: artist.name, kind: .artist, id: artist.id),
                                    shuffle: true
                                )
                                library.rememberCollection(col)
                            } label: {
                                Image(systemName: "shuffle")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(p.textPrimary)
                                    .frame(width: 40, height: 40)
                                    .background(p.cardFillStrong)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(PressScaleStyle())
                            .accessibilityLabel("Lecture aléatoire")
                        }

                        Button {
                            let saved = library.toggleSave(col)
                            player.showToast(saved ? "Artiste suivi" : "Artiste retiré")
                        } label: {
                            Text(followed ? "Suivi" : "Suivre")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(followed ? p.accentLight : p.textPrimary)
                                .padding(.horizontal, 16)
                                .frame(height: 40)
                                .background(followed ? p.accent.opacity(0.20) : p.cardFill)
                                .clipShape(Capsule())
                                .overlay(Capsule().strokeBorder(followed ? p.accentLight : p.edge, lineWidth: 1))
                        }
                        .buttonStyle(PressScaleStyle())

                        Spacer(minLength: 4)

                        if let mixSeed = artist.topSongs.first ?? discog.featTracks.first {
                            Button {
                                Haptics.light()
                                let combined = (artist.topSongs + discog.featTracks).reduce(into: [Track]()) { acc, tr in
                                    if !acc.contains(where: { $0.id == tr.id }) { acc.append(tr) }
                                }
                                if combined.count >= 6 {
                                    player.playList(combined, startAt: 0, source: PlaySource(title: "Mix \(artist.name)", kind: .mix, id: artist.id), shuffle: true)
                                } else {
                                    player.playMix(from: mixSeed, title: "Mix \(artist.name)")
                                }
                            } label: {
                                Label("Mix", systemImage: "sparkles")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundColor(p.accentLight)
                                    .padding(.horizontal, 14)
                                    .frame(height: 40)
                                    .background(p.accent.opacity(0.16))
                                    .clipShape(Capsule())
                                    .overlay(Capsule().strokeBorder(p.accentLight.opacity(0.35), lineWidth: 0.9))
                            }
                            .buttonStyle(PressScaleStyle())
                        }
                    }
                    .padding(.horizontal, 16)

                    // Dernière sortie Spotlight
                    if let latest = discog.latestRelease {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Dernière sortie")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(p.textPrimary)
                                .padding(.horizontal, 16)

                            Button {
                                Haptics.light()
                                nav.push(.collection(latest))
                            } label: {
                                HStack(spacing: 12) {
                                    CachedAsyncImage(urlString: sizedThumb(latest.thumbnail, px: 220), cornerRadius: 10)
                                        .frame(width: 68, height: 68)
                                    VStack(alignment: .leading, spacing: 4) {
                                        if let badgeText = discog.latestBadge.label {
                                            Text(badgeText)
                                                .font(.system(size: 9.5, weight: .black))
                                                .foregroundColor(.white)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(discog.latestBadge == .today ? p.accent : p.cardFillStrong)
                                                .clipShape(Capsule())
                                        }
                                        Text(latest.zsDisplayTitle)
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundColor(p.textPrimary)
                                            .lineLimit(1)
                                        Text(latest.displaySubtitle)
                                            .font(.system(size: 12.5))
                                            .foregroundColor(p.textMuted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundColor(p.textMuted)
                                }
                                .padding(12)
                                .background(p.cardFill)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.edge, lineWidth: 1))
                            }
                            .buttonStyle(PressScaleStyle(scale: 0.985))
                            .padding(.horizontal, 16)
                        }
                    }

                    // Titres populaires (avec crédits cliquables sur les feats)
                    if !artist.topSongs.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Titres populaires")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(p.textPrimary)
                                .padding(.horizontal, 16)

                            ForEach(Array(artist.topSongs.enumerated()), id: \.offset) { idx, track in
                                VStack(alignment: .leading, spacing: 2) {
                                    TrackRowView(track: track, index: idx) {
                                        player.playList(
                                            artist.topSongs,
                                            startAt: idx,
                                            source: PlaySource(title: artist.name, kind: .artist, id: artist.id)
                                        )
                                        library.rememberCollection(col)
                                    }
                                    if track.resolvedArtists.count > 1 {
                                        clickableCreditsStrip(for: track, currentArtistName: artist.name, p: p)
                                    }
                                }
                            }
                        }
                    }

                    // Discographie filters + Chronological Par année toggle
                    let hasDiscog = !discog.albumsAndEPs.isEmpty || !discog.singles.isEmpty || !discog.appearsOnCollections.isEmpty || !discog.featTracks.isEmpty
                    if hasDiscog {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Discographie")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(p.textPrimary)
                                Spacer()
                                Button {
                                    Haptics.selection()
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                        groupByYear.toggle()
                                    }
                                } label: {
                                    Label("Par année", systemImage: groupByYear ? "calendar.badge.checkmark" : "calendar")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundColor(groupByYear ? .white : p.textSecondary)
                                        .padding(.horizontal, 12)
                                        .frame(height: 30)
                                        .background(groupByYear ? p.accent : p.cardFill)
                                        .clipShape(Capsule())
                                }
                            }
                            .padding(.horizontal, 16)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(ArtistDiscographyCategory.allCases) { cat in
                                        let on = category == cat
                                        Button {
                                            Haptics.selection()
                                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                                category = cat
                                            }
                                        } label: {
                                            Text(cat.rawValue)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(on ? .black : p.textMuted)
                                                .padding(.horizontal, 14)
                                                .frame(height: 32)
                                                .background(on ? Color.white : Color(hex: "141418"))
                                                .clipShape(Capsule())
                                                .overlay(Capsule().strokeBorder(on ? Color.clear : Color.white.opacity(0.07), lineWidth: 0.8))
                                        }
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }

                        if groupByYear {
                            let combinedItems: [CollectionItem] = {
                                switch category {
                                case .all: return discog.albumsAndEPs + discog.singles + discog.appearsOnCollections
                                case .albums: return discog.albumsAndEPs
                                case .singles: return discog.singles
                                case .feats: return discog.appearsOnCollections
                                }
                            }()
                            let groups = DiscographyHelper.byYear(combinedItems)
                            ForEach(groups, id: \.yearLabel) { grp in
                                ShelfView(
                                    shelf: Shelf(id: "yr-\(grp.yearLabel)", title: grp.yearLabel, collections: grp.items),
                                    onOpenCollection: { nav.push(.collection($0)) },
                                    onPlayTrack: { _ in }
                                )
                            }
                        } else {
                            if (category == .all || category == .albums) && !discog.albumsAndEPs.isEmpty {
                                ShelfView(
                                    shelf: Shelf(id: "artist-albums", title: "Albums & EP", collections: discog.albumsAndEPs),
                                    onOpenCollection: { nav.push(.collection($0)) },
                                    onPlayTrack: { _ in }
                                )
                            }
                            if (category == .all || category == .singles) && !discog.singles.isEmpty {
                                ShelfView(
                                    shelf: Shelf(id: "artist-singles", title: "Singles", collections: discog.singles),
                                    onOpenCollection: { nav.push(.collection($0)) },
                                    onPlayTrack: { _ in }
                                )
                            }
                            if (category == .all || category == .feats) && !discog.appearsOnCollections.isEmpty {
                                ShelfView(
                                    shelf: Shelf(id: "artist-appears", title: "Apparaît sur (Feats)", collections: discog.appearsOnCollections),
                                    onOpenCollection: { nav.push(.collection($0)) },
                                    onPlayTrack: { _ in }
                                )
                            }
                        }

                        if (category == .all || category == .feats) && !discog.featTracks.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Titres en featuring")
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundColor(p.textPrimary)
                                    .padding(.horizontal, 16)
                                ForEach(Array(discog.featTracks.enumerated()), id: \.offset) { idx, tr in
                                    VStack(alignment: .leading, spacing: 2) {
                                        TrackRowView(track: tr, index: idx) {
                                            player.playList(
                                                discog.featTracks,
                                                startAt: idx,
                                                source: PlaySource(title: "Feats · \(artist.name)", kind: .artist, id: artist.id)
                                            )
                                        }
                                        clickableCreditsStrip(for: tr, currentArtistName: artist.name, p: p)
                                    }
                                }
                            }
                        }
                    }

                    ForEach(discog.otherShelves) { shelf in
                        ShelfView(
                            shelf: shelf,
                            onOpenCollection: { nav.push(.collection($0)) },
                            onPlayTrack: { idx in
                                player.playMix(from: shelf.tracks[idx], title: shelf.title)
                            }
                        )
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, player.current != nil ? 142 : 84)
            }
        }
        .scrollIndicators(.hidden)
        .background(ZSBackgroundView())
        .navigationTitle(resolvedNavTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task(id: id) { await load() }
    }

    @ViewBuilder
    private func clickableCreditsStrip(for track: Track, currentArtistName: String, p: ZSPalette) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(track.resolvedArtists) { credit in
                    let isSelf = credit.name.caseInsensitiveCompare(currentArtistName) == .orderedSame
                    Button {
                        if !isSelf {
                            Haptics.light()
                            nav.openArtistCredit(credit)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "person.fill")
                                .font(.system(size: 9))
                            Text(credit.name)
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundColor(isSelf ? p.textMuted : p.accentLight)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(isSelf ? p.cardFill : p.accent.opacity(0.14))
                        .clipShape(Capsule())
                    }
                    .disabled(isSelf)
                    .buttonStyle(PressScaleStyle(scale: 0.94))
                }
            }
            .padding(.leading, 76)
            .padding(.trailing, 16)
            .padding(.bottom, 4)
        }
    }

    private func load() async {
        artist = nil
        isLoading = true
        error = nil
        do {
            let loadedArtist = try await YouTube.artist(id: id)
            artist = loadedArtist
            player.prewarm(tracks: loadedArtist.topSongs, limit: 3)
        } catch {
            self.error = "Impossible de charger l'artiste."
        }
        isLoading = false
    }
}

// MARK: - Mood / Genre Detail View

struct MoodDetailView: View {
    let mood: MoodItem

    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var nav: NavigationCoordinator

    @State private var shelves: [Shelf] = []
    @State private var isLoading = true
    @State private var error: String?

    var body: some View {
        let p = theme.palette
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(
                        colors: [Color(hex: mood.colorHex).opacity(0.6), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 110)
                    Text(mood.title)
                        .font(.system(size: 32, weight: .black))
                        .foregroundColor(p.textPrimary)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }

                if isLoading {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 12)
                            .fill(p.cardFill)
                            .frame(height: 170)
                            .padding(.horizontal, 16)
                    }
                } else if let error {
                    Text(error).foregroundColor(p.textMuted).padding(.horizontal, 16)
                } else {
                    ForEach(shelves) { shelf in
                        ShelfView(
                            shelf: shelf,
                            onOpenCollection: { nav.push(.collection($0)) },
                            onPlayTrack: { idx in
                                player.playMix(from: shelf.tracks[idx], title: shelf.title)
                            }
                        )
                    }
                }
            }
            .padding(.bottom, player.current != nil ? 142 : 84)
        }
        .scrollIndicators(.hidden)
        .background(ZSBackgroundView())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task(id: mood.params) { await load() }
    }

    private func load() async {
        isLoading = true
        error = nil
        do {
            shelves = try await YouTube.mood(params: mood.params)
        } catch {
            self.error = "Impossible de charger ce genre."
        }
        isLoading = false
    }
}

// MARK: - Sheets (Track Action Menu, Playlist Picker, ZS Wrapped)

struct TrackActionSheet: View {
    let track: Track
    let playlistId: String?

    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var offline: OfflineStore
    @EnvironmentObject private var nav: NavigationCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let p = theme.palette
        ZStack {
            p.surface.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 12) {
                        CachedAsyncImage(urlString: sizedThumb(track.thumbnail, px: 160), cornerRadius: 8)
                            .frame(width: 54, height: 54)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(p.textPrimary)
                                .lineLimit(1)
                            Text(track.artist)
                                .font(.system(size: 13.5))
                                .foregroundColor(p.textMuted)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(18)

                    Divider().background(p.edge)

                    VStack(spacing: 2) {
                        sheetAction(
                            icon: library.isLiked(track.id) ? "heart.fill" : "heart",
                            tint: library.isLiked(track.id) ? p.accentLight : p.textMuted,
                            label: library.isLiked(track.id) ? "Retirer des titres likés" : "Ajouter aux titres likés"
                        ) {
                            let liked = library.toggleLike(track)
                            if liked { player.notifyLiked(track) }
                            player.showToast(liked ? "Ajouté aux titres likés" : "Retiré des titres likés")
                            dismiss()
                        }

                        sheetAction(
                            icon: library.isDisliked(track.id) ? "hand.thumbsup" : "hand.thumbsdown",
                            tint: library.isDisliked(track.id) ? p.accentLight : .red.opacity(0.85),
                            label: library.isDisliked(track.id) ? "Autoriser à nouveau" : "Ne plus recommander"
                        ) {
                            player.dislikeAndSkip(track)
                            dismiss()
                        }

                        if offline.isDownloaded(track.id) {
                            sheetAction(
                                icon: "trash",
                                tint: .red.opacity(0.85),
                                label: "Supprimer du stockage hors-ligne",
                                isDanger: true
                            ) {
                                offline.delete(track.id)
                                player.showToast("Téléchargement supprimé")
                                dismiss()
                            }
                        } else if offline.isDownloading(track.id) {
                            sheetAction(
                                icon: "xmark.circle",
                                tint: p.accentLight,
                                label: "Annuler le téléchargement"
                            ) {
                                offline.cancelDownload(track.id)
                                player.showToast("Téléchargement annulé")
                                dismiss()
                            }
                        } else {
                            sheetAction(
                                icon: "arrow.down.circle",
                                tint: p.accentLight,
                                label: "Télécharger hors-ligne"
                            ) {
                                offline.download(track, quality: library.downloadQuality) { msg in
                                    player.showToast(msg)
                                }
                                dismiss()
                            }
                        }

                        sheetAction(icon: "text.insert", tint: p.textMuted, label: "Lire ensuite") {
                            player.playNext(track)
                            dismiss()
                        }

                        sheetAction(icon: "text.badge.plus", tint: p.textMuted, label: "Ajouter à la file d'attente") {
                            player.addToQueue(track)
                            dismiss()
                        }

                        sheetAction(icon: "plus.rectangle.on.rectangle", tint: p.textMuted, label: "Ajouter à une playlist") {
                            nav.activeSheet = .playlistPicker(track)
                        }

                        if let playlistId {
                            sheetAction(icon: "trash", tint: .red.opacity(0.85), label: "Retirer de cette playlist", isDanger: true) {
                                library.removeTrack(track.id, from: playlistId)
                                player.showToast("Titre retiré")
                                dismiss()
                            }
                        }

                        sheetAction(icon: "dot.radiowaves.left.and.right", tint: p.textMuted, label: "Lancer la radio du titre") {
                            dismiss()
                            Task { await player.startRadio(for: track) }
                        }

                        if nav.fullPlayerPresented, !track.resolvedArtists.isEmpty {
                            let multi = track.resolvedArtists.count > 1
                            sheetAction(
                                icon: multi ? "person.2.circle" : "person.circle",
                                tint: p.textMuted,
                                label: multi ? "Voir les artistes" : "Voir l'artiste"
                            ) {
                                nav.openArtists(for: track)
                            }
                        } else if track.resolvedArtists.count == 1, let aid = track.resolvedArtists.first?.browseId, !aid.isEmpty {
                            sheetAction(icon: "person.circle", tint: p.textMuted, label: "Voir l'artiste") {
                                nav.openArtist(id: aid, name: track.resolvedArtists[0].name)
                            }
                        }

                        if let albumId = track.albumId, !albumId.isEmpty {
                            sheetAction(icon: "opticaldisc", tint: p.textMuted, label: "Voir l'album") {
                                nav.openAlbum(id: albumId, title: track.album)
                            }
                        }

                        if let shareURL = URL(string: "https://music.youtube.com/watch?v=\(track.id)") {
                            ShareLink(
                                item: shareURL,
                                subject: Text(track.title),
                                message: Text("\(track.title) — \(track.artist)")
                            ) {
                                HStack(spacing: 16) {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: 19))
                                        .foregroundColor(p.textMuted)
                                        .frame(width: 26)
                                    Text("Partager le titre")
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Spacer()
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 13)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressScaleStyle(scale: 0.985))
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func sheetAction(icon: String, tint: Color, label: String, isDanger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 19))
                    .foregroundColor(tint)
                    .frame(width: 26)
                Text(label)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(isDanger ? Color.red.opacity(0.9) : theme.palette.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(scale: 0.985))
    }
}

struct ArtistPickerSheet: View {
    let track: Track

    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var nav: NavigationCoordinator

    @State private var resolvedThumbs: [String: String] = [:]
    @State private var resolvedBrowseIds: [String: String] = [:]
    @State private var resolvingKey: String? = nil

    private var artists: [TrackArtist] { track.resolvedArtists }
    private var albumIdValue: String? {
        if let aid = track.albumId, !aid.isEmpty { return aid }
        return nil
    }

    var body: some View {
        let p = theme.palette
        ZStack {
            p.surface.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 12) {
                        CachedAsyncImage(urlString: sizedThumb(track.thumbnail, px: 160), cornerRadius: 8)
                            .frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(p.textPrimary)
                                .lineLimit(1)
                            Text(artists.count > 1 ? "Artistes (\(artists.count))" : "Artiste")
                                .font(.system(size: 13))
                                .foregroundColor(p.accentLight)
                        }
                        Spacer()
                    }
                    .padding(18)

                    Divider().background(p.edge)

                    VStack(spacing: 4) {
                        ForEach(artists) { artist in
                            let key = artist.id
                            let bid = (artist.browseId?.isEmpty == false ? artist.browseId : nil) ?? resolvedBrowseIds[key]
                            let thumb = resolvedThumbs[key] ?? ""

                            HStack(spacing: 12) {
                                Button {
                                    Task { await openArtistRow(artist: artist, existingId: bid) }
                                } label: {
                                    HStack(spacing: 12) {
                                        Group {
                                            if !thumb.isEmpty {
                                                CachedAsyncImage(urlString: sizedThumb(thumb, px: 160), cornerRadius: 24, isCircle: true)
                                                    .id("\(key)-\(thumb)")
                                            } else {
                                                Circle()
                                                    .fill(Color(hex: "18181D"))
                                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
                                                    .overlay(
                                                        Text(ArtistParser.initials(for: artist.name))
                                                            .font(.system(size: 15, weight: .bold))
                                                            .foregroundColor(.white)
                                                    )
                                            }
                                        }
                                        .frame(width: 48, height: 48)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(artist.name)
                                                .font(.system(size: 16, weight: .semibold))
                                                .foregroundColor(p.textPrimary)
                                                .lineLimit(1)
                                            Text("Artiste")
                                                .font(.system(size: 13))
                                                .foregroundColor(p.textMuted)
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(PressScaleStyle(scale: 0.985))

                                if resolvingKey == key {
                                    ProgressView()
                                        .tint(p.accentLight)
                                        .frame(width: 36)
                                } else if let bid {
                                    let followed = library.isSaved(bid)
                                    Button {
                                        let item = CollectionItem(id: bid, kind: .artist, title: artist.name, subtitle: "Artiste", thumbnail: thumb)
                                        let saved = library.toggleSave(item)
                                        player.showToast(saved ? "Abonné à \(artist.name)" : "Désabonné de \(artist.name)")
                                    } label: {
                                        Text(followed ? "Suivi" : "Suivre")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundColor(followed ? p.accentLight : p.textPrimary)
                                            .padding(.horizontal, 12)
                                            .frame(height: 30)
                                            .background(followed ? p.accent.opacity(0.22) : p.cardFillStrong)
                                            .clipShape(Capsule())
                                            .overlay(Capsule().strokeBorder(followed ? p.accentLight.opacity(0.45) : p.edge, lineWidth: 0.8))
                                    }
                                    .buttonStyle(PressScaleStyle(scale: 0.94))
                                } else {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(p.textMuted)
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                        }
                    }
                    .padding(.vertical, 8)

                    if albumIdValue != nil || !track.album.isEmpty {
                        Divider().background(p.edge)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Single / Album")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(p.textMuted)
                                .textCase(.uppercase)
                                .padding(.horizontal, 18)
                                .padding(.top, 12)

                            Button {
                                if let aid = albumIdValue {
                                    Haptics.light()
                                    nav.openAlbum(id: aid, title: track.album.isEmpty ? track.title : track.album)
                                } else {
                                    player.showToast("Album indisponible pour ce titre")
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    CachedAsyncImage(urlString: sizedThumb(track.thumbnail, px: 160), cornerRadius: 8)
                                        .frame(width: 48, height: 48)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.album.isEmpty ? track.title : track.album)
                                            .font(.system(size: 15.5, weight: .semibold))
                                            .foregroundColor(p.textPrimary)
                                            .lineLimit(1)
                                        Text(track.album.isEmpty ? "Single" : "Album")
                                            .font(.system(size: 13))
                                            .foregroundColor(p.textMuted)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(p.textMuted)
                                }
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressScaleStyle(scale: 0.985))
                        }
                        .padding(.bottom, 12)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task(id: track.id) {
            await preloadArtistMetadata()
        }
    }

    private func preloadArtistMetadata() async {
        resolvedThumbs = [:]
        resolvedBrowseIds = [:]
        let trackCoverKey = ArtistParser.canonicalThumbKey(track.thumbnail)
        let results = await withTaskGroup(of: (Int, String, String?, String?).self) { group in
            for (idx, artist) in artists.enumerated() {
                let key = artist.id
                let knownId = (artist.browseId?.isEmpty == false) ? artist.browseId : nil
                group.addTask {
                    if let bid = knownId, let page = try? await YouTube.artist(id: bid) {
                        if page.name.isEmpty || ArtistParser.namesMatch(page.name, artist.name) {
                            return (idx, key, bid, page.thumbnail)
                        }
                    }
                    if let res = try? await YouTube.searchAll(artist.name),
                       let col = ArtistParser.bestArtistMatch(named: artist.name, top: res.top, artists: res.artists) {
                        var thumb = col.thumbnail
                        if thumb.isEmpty, let page = try? await YouTube.artist(id: col.id) {
                            thumb = page.thumbnail
                        }
                        return (idx, key, col.id, thumb)
                    }
                    return (idx, key, nil, nil)
                }
            }
            var collected: [(Int, String, String?, String?)] = []
            for await item in group {
                collected.append(item)
            }
            return collected.sorted { $0.0 < $1.0 }
        }

        var usedBrowseIds = Set<String>()
        var usedThumbKeys = Set<String>()
        if !trackCoverKey.isEmpty {
            usedThumbKeys.insert(trackCoverKey)
        }
        var nextBrowseIds: [String: String] = [:]
        var nextThumbs: [String: String] = [:]
        for (_, key, bid, thumb) in results {
            if let bid, !bid.isEmpty, usedBrowseIds.insert(bid).inserted {
                nextBrowseIds[key] = bid
            }
            if let thumb, !thumb.isEmpty {
                let tKey = ArtistParser.canonicalThumbKey(thumb)
                if !tKey.isEmpty, usedThumbKeys.insert(tKey).inserted {
                    nextThumbs[key] = thumb
                }
            }
        }
        resolvedBrowseIds = nextBrowseIds
        resolvedThumbs = nextThumbs
    }

    private func openArtistRow(artist: TrackArtist, existingId: String?) async {
        if let bid = existingId, !bid.isEmpty {
            Haptics.light()
            nav.openArtist(id: bid, name: artist.name)
            return
        }
        let key = artist.id
        resolvingKey = key
        defer { if resolvingKey == key { resolvingKey = nil } }
        if let res = try? await YouTube.searchAll(artist.name),
           let col = ArtistParser.bestArtistMatch(named: artist.name, top: res.top, artists: res.artists) {
            Haptics.light()
            nav.openArtist(id: col.id, name: col.title)
            return
        }
        player.showToast("Page artiste indisponible")
    }
}

struct PlaylistPickerSheet: View {
    let track: Track

    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    @State private var showCreate = false
    @State private var newName = ""

    var body: some View {
        let p = theme.palette
        ZStack {
            p.surface.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Ajouter à une playlist")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(p.textPrimary)
                        .padding(.horizontal, 20)
                        .padding(.top, 20)

                    Button {
                        newName = "Ma playlist n° \(library.playlists.count + 1)"
                        showCreate = true
                    } label: {
                        HStack(spacing: 14) {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(p.accent.opacity(0.22))
                                .frame(width: 44, height: 44)
                                .overlay(Image(systemName: "plus").font(.system(size: 18, weight: .bold)).foregroundColor(p.accentLight))
                            Text("Nouvelle playlist")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(p.accentLight)
                            Spacer()
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                    }

                    ForEach(library.playlists) { pl in
                        Button {
                            let added = library.addTrack(track, to: pl.id)
                            player.showToast(added ? "Ajouté à « \(pl.title) »" : "Déjà dans « \(pl.title) »")
                            dismiss()
                        } label: {
                            HStack(spacing: 14) {
                                CachedAsyncImage(urlString: sizedThumb(pl.tracks.first?.thumbnail ?? "", px: 100), cornerRadius: 8)
                                    .frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pl.title)
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundColor(p.textPrimary)
                                    Text(pluralFR(pl.tracks.count, "titre"))
                                        .font(.system(size: 12.5))
                                        .foregroundColor(p.textMuted)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 8)
                        }
                    }
                }
            }
        }
        .alert("Nouvelle playlist", isPresented: $showCreate) {
            TextField("Nom de la playlist", text: $newName)
            Button("Annuler", role: .cancel) {}
            Button("Créer") {
                let pl = library.createPlaylist(title: newName, initialTrack: track)
                player.showToast("Ajouté à « \(pl.title) »")
                dismiss()
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

struct ZSWrappedSheet: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    @State private var selectedDays: Int? = 30

    var body: some View {
        let p = theme.palette
        let summary = library.wrappedSummary(days: selectedDays)

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    ZsoundLogoMark(size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ZS Wrapped")
                            .font(.system(size: 24, weight: .black))
                            .foregroundColor(p.textPrimary)
                        Text("Statistiques d'écoute locales")
                            .font(.system(size: 13))
                            .foregroundColor(p.textMuted)
                    }
                    Spacer()
                }
                .padding(.top, 12)

                HStack(spacing: 8) {
                    periodChip("7 jours", days: 7, p: p)
                    periodChip("30 jours", days: 30, p: p)
                    periodChip("Tout", days: nil, p: p)
                }

                HStack(spacing: 10) {
                    statCard(value: "\(summary.minutes)", label: "minutes", p: p)
                    statCard(value: "\(summary.plays)", label: "écoutes", p: p)
                    statCard(value: "\(summary.distinctArtists)", label: "artistes", p: p)
                }

                if let hour = summary.topHour {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.fill").foregroundColor(p.accentLight)
                        Text("Heure préférée : \(hour) h – \((hour + 1) % 24) h")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(p.textSecondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(p.cardFill)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if !summary.artists.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Top artistes")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(p.textPrimary)
                        ForEach(Array(summary.artists.prefix(5).enumerated()), id: \.offset) { i, entry in
                            HStack {
                                Text("#\(i + 1)")
                                    .font(.system(size: 15, weight: .heavy).monospacedDigit())
                                    .foregroundColor(p.accentLight)
                                    .frame(width: 30, alignment: .leading)
                                Text(entry.name)
                                    .font(.system(size: 15.5, weight: .semibold))
                                    .foregroundColor(p.textPrimary)
                                Spacer()
                                Text(entry.minutes > 0 ? "\(entry.minutes) min · \(entry.plays)×" : "\(entry.plays) écoutes")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                            .padding(12)
                            .background(p.cardFill)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }

                if !summary.tracks.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Titres les plus écoutés")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(p.textPrimary)
                        ForEach(Array(summary.tracks.prefix(8).enumerated()), id: \.offset) { i, entry in
                            Button {
                                player.playList([entry.track], startAt: 0, source: PlaySource(title: "ZS Wrapped", kind: .shelf))
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Text("#\(i + 1)")
                                        .font(.system(size: 14, weight: .heavy).monospacedDigit())
                                        .foregroundColor(p.accentLight)
                                        .frame(width: 26, alignment: .leading)
                                    CachedAsyncImage(urlString: sizedThumb(entry.track.thumbnail, px: 120), cornerRadius: 6)
                                        .frame(width: 42, height: 42)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.track.title)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(p.textPrimary)
                                            .lineLimit(1)
                                        Text(entry.track.artist)
                                            .font(.system(size: 12.5))
                                            .foregroundColor(p.textMuted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text("\(entry.plays)×")
                                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                                        .foregroundColor(p.accentLight)
                                }
                                .padding(10)
                                .background(p.cardFill)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                } else {
                    Text("Écoute quelques morceaux pour voir apparaître tes statistiques ZS Wrapped.")
                        .font(.system(size: 14))
                        .foregroundColor(p.textMuted)
                        .padding(.top, 12)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .background(ZSBackgroundView())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func periodChip(_ label: String, days: Int?, p: ZSPalette) -> some View {
        let on = selectedDays == days
        return Button {
            Haptics.selection()
            selectedDays = days
        } label: {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(on ? .black : p.textMuted)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(on ? Color.white : Color(hex: "141418"))
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(on ? Color.clear : Color.white.opacity(0.07), lineWidth: 0.8))
        }
    }

    private func statCard(value: String, label: String, p: ZSPalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.system(size: 24, weight: .black).monospacedDigit())
                .foregroundColor(p.accentLight)
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(p.textMuted)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(p.cardFill)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.edge, lineWidth: 1))
    }
}
