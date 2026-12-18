// Zsound iOS: HomeView (Quick Grid, ZS Mix, Ton mix ZS via ZS Algorithm, Instant Cached Shelves) & SearchView.
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var offline: OfflineStore
    @EnvironmentObject private var radar: ReleaseRadarStore
    @EnvironmentObject private var nav: NavigationCoordinator

    @State private var shelves: [Shelf] = []
    @State private var tonMixTracks: [Track] = []
    @State private var tonMixKey: String = ""
    @State private var becauseYouListenTitle: String = ""
    @State private var becauseYouListenTracks: [Track] = []
    @State private var becauseKey: String = ""
    @State private var isLoading = false
    @State private var loadError: String?

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        if h < 5 { return "Bonne nuit" }
        if h < 12 { return "Bonjour" }
        if h < 18 { return "Bon après-midi" }
        return "Bonsoir"
    }

    private enum QuickEntry: Identifiable {
        case liked
        case collection(CollectionItem)
        case track(Track)

        var id: String {
            switch self {
            case .liked: return "q-liked"
            case .collection(let c): return "q-col-\(c.id)"
            case .track(let t): return "q-trk-\(t.id)"
            }
        }
    }

    private var quickEntries: [QuickEntry] {
        var out: [QuickEntry] = []
        if !library.likes.isEmpty {
            out.append(.liked)
        }
        for col in library.recentCols {
            if out.count >= 6 { break }
            out.append(.collection(col))
        }
        for t in library.recents {
            if out.count >= 6 { break }
            out.append(.track(t))
        }
        return out
    }

    var body: some View {
        let p = theme.palette
        let mixes = library.zsMixes()
        let activeShelves = shelves.isEmpty ? library.cachedHomeShelves : shelves

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                // Header: Zsound mark + Greeting + Wrapped shortcut
                HStack(spacing: 12) {
                    ZsoundLogoMark(size: 30)
                    Text(greeting)
                        .font(.system(size: 29, weight: .heavy))
                        .foregroundColor(p.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer()
                    Button {
                        Haptics.light()
                        nav.activeSheet = .wrapped
                    } label: {
                        Image(systemName: "chart.bar.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(p.accentLight)
                            .frame(width: 38, height: 38)
                            .background(p.cardFill)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(p.edge, lineWidth: 1))
                    }
                    .accessibilityLabel("ZS Wrapped")
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)

                // First-run welcome card
                if !library.offlineMode && library.likes.isEmpty && library.recents.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Bienvenue sur Zsound")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(p.textPrimary)
                        Text("Recherche tes morceaux préférés, explore les genres et laisse l'algorithme ZS composer tes mix.")
                            .font(.system(size: 14))
                            .foregroundColor(p.textSecondary)
                        Button {
                            nav.selectTab(.search)
                        } label: {
                            Label("Rechercher un titre", systemImage: "magnifyingglass")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 18)
                                .frame(height: 38)
                                .background(p.accent)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(PressScaleStyle())
                        .padding(.top, 4)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(LinearGradient(colors: [p.accent.opacity(0.35), p.violet.opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    )
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(p.edge, lineWidth: 1))
                    .padding(.horizontal, 16)
                }

                if library.offlineMode {
                    if offline.tracks.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "arrow.down.circle")
                                .font(.system(size: 40))
                                .foregroundColor(p.accentLight)
                            Text("Aucun titre téléchargé")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(p.textPrimary)
                            Text("Désactive le mode hors-ligne ou télécharge tes morceaux préférés pour les écouter sans connexion.")
                                .font(.system(size: 14))
                                .foregroundColor(p.textMuted)
                                .multilineTextAlignment(.center)
                            Button("Désactiver le mode hors-ligne") {
                                library.offlineMode = false
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .frame(height: 38)
                            .background(p.accent)
                            .clipShape(Capsule())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                    } else {
                        ShelfView(
                            shelf: Shelf(id: "home-offline-tracks", title: "Disponibles hors-ligne", tracks: Array(offline.tracks.prefix(20))),
                            onOpenCollection: { _ in nav.push(.downloads) },
                            onPlayTrack: { idx in
                                player.playList(offline.tracks, startAt: idx, source: PlaySource(title: "Téléchargements", kind: .downloads, id: "downloads"))
                            }
                        )

                        let offlinePlaylists = library.playlists.filter { pl in
                            pl.tracks.contains { offline.isDownloaded($0.id) }
                        }
                        if !offlinePlaylists.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Playlists hors-ligne")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(p.textPrimary)
                                    .padding(.horizontal, 16)
                                ForEach(offlinePlaylists) { pl in
                                    Button {
                                        nav.push(.localPlaylist(id: pl.id))
                                    } label: {
                                        HStack(spacing: 12) {
                                            CachedAsyncImage(urlString: sizedThumb(pl.tracks.first?.thumbnail ?? "", px: 140), cornerRadius: 8)
                                                .frame(width: 50, height: 50)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(pl.title)
                                                    .font(.system(size: 15.5, weight: .semibold))
                                                    .foregroundColor(p.textPrimary)
                                                let count = pl.tracks.filter { offline.isDownloaded($0.id) }.count
                                                Text("\(pluralFR(count, "titre")) disponible\(count > 1 ? "s" : "") hors-ligne")
                                                    .font(.system(size: 13))
                                                    .foregroundColor(p.accentLight)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right").foregroundColor(p.textMuted)
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 6)
                                    }
                                    .buttonStyle(PressScaleStyle(scale: 0.985))
                                }
                            }
                        }
                    }
                } else {
                // 2-column Quick Grid (up to 6 tiles)
                if !quickEntries.isEmpty {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 8),
                            GridItem(.flexible(), spacing: 8),
                        ],
                        spacing: 8
                    ) {
                        ForEach(quickEntries) { entry in
                            quickTile(entry, p: p)
                        }
                    }
                    .padding(.horizontal, 16)
                }

                // Conçu pour toi (Découvertes de la semaine, Mix du moment, En boucle, Favoris oubliés)
                if !library.likes.isEmpty || !library.recents.isEmpty {
                    forYouSection(p: p)
                }

                // Radar des sorties (vendredi / nouveautés artistes suivis)
                ReleaseRadarSection()

                // Mix artistes (ZS Mix + affinités artistes)
                if !mixes.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Mix artistes")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(p.textPrimary)
                            .padding(.horizontal, 16)

                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 12) {
                                ForEach(mixes) { mix in
                                    Button {
                                        Haptics.light()
                                        nav.push(.zsMix(mix))
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            ZStack(alignment: .bottomLeading) {
                                                CachedAsyncImage(urlString: sizedThumb(mix.thumbnail, px: 340), cornerRadius: 12)
                                                    .frame(width: 148, height: 148)

                                                LinearGradient(
                                                    colors: [.clear, Color(hex: mix.accentHex).opacity(0.92)],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                )
                                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                                VStack(alignment: .leading) {
                                                    ZLogoGlyph()
                                                        .stroke(.white.opacity(0.95), style: StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round))
                                                        .frame(width: 16, height: 16)
                                                    Spacer()
                                                    Text(mix.title)
                                                        .font(.system(size: 18, weight: .heavy))
                                                        .foregroundColor(.white)
                                                }
                                                .padding(11)
                                            }
                                            .frame(width: 148, height: 148)
                                            .shadow(color: .black.opacity(0.28), radius: 6, y: 3)

                                            Text(mix.subtitle)
                                                .font(.system(size: 12.5))
                                                .foregroundColor(p.textMuted)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 148, alignment: .leading)
                                    }
                                    .buttonStyle(PressScaleStyle())
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }

                // "Basé sur tes écoutes" powered by RecommendationEngine (60% familiar / 40% discovery)
                if !tonMixTracks.isEmpty {
                    ShelfView(
                        shelf: Shelf(id: "home-tonmix", title: "Basé sur tes écoutes", tracks: tonMixTracks),
                        onOpenCollection: { nav.push(.collection($0)) },
                        onPlayTrack: { idx in
                            player.playList(tonMixTracks, startAt: idx, source: PlaySource(title: "Basé sur tes écoutes", kind: .mix))
                        }
                    )
                }

                // "Parce que tu écoutes [Artiste]"
                if !becauseYouListenTracks.isEmpty, !becauseYouListenTitle.isEmpty {
                    ShelfView(
                        shelf: Shelf(id: "home-because", title: "Parce que tu écoutes \(becauseYouListenTitle)", tracks: becauseYouListenTracks),
                        onOpenCollection: { nav.push(.collection($0)) },
                        onPlayTrack: { idx in
                            player.playList(becauseYouListenTracks, startAt: idx, source: PlaySource(title: "Parce que tu écoutes \(becauseYouListenTitle)", kind: .mix))
                        }
                    )
                }

                // "Reprendre" (resume recent tracks)
                let resumeList = library.resumeTracks(limit: 16)
                if !resumeList.isEmpty {
                    ShelfView(
                        shelf: Shelf(id: "home-recents", title: "Reprendre", tracks: resumeList),
                        onOpenCollection: { nav.push(.collection($0)) },
                        onPlayTrack: { idx in
                            let chosen = resumeList[idx]
                            player.playMix(from: chosen, title: "Radio · \(chosen.title)")
                        }
                    )
                }

                // Home editorial shelves
                if isLoading && activeShelves.isEmpty {
                    ForEach(0..<2, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 10) {
                            ShimmerBox(cornerRadius: 6).frame(width: 160, height: 20).padding(.horizontal, 16)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(0..<4, id: \.self) { _ in
                                        ShimmerBox(cornerRadius: 12).frame(width: 148, height: 184)
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                } else if let loadError, activeShelves.isEmpty {
                    VStack(spacing: 12) {
                        Text(loadError)
                            .font(.system(size: 14))
                            .foregroundColor(p.textMuted)
                        Button("Réessayer") {
                            Task { await loadHome(force: true) }
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .frame(height: 38)
                        .background(p.accent)
                        .clipShape(Capsule())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else {
                    ForEach(activeShelves) { shelf in
                        ShelfView(
                            shelf: shelf,
                            onOpenCollection: { col in
                                if col.kind == .artist {
                                    nav.push(.artist(id: col.id, name: col.title))
                                } else {
                                    nav.push(.collection(col))
                                }
                            },
                            onPlayTrack: { idx in
                                player.playMix(from: shelf.tracks[idx], title: shelf.title)
                            }
                        )
                    }
                }
                } // end !library.offlineMode
            }
            .padding(.bottom, player.current != nil ? 142 : 84)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ZSBackgroundView())
        .toolbar(.hidden, for: .navigationBar)
        .refreshable {
            guard !library.offlineMode else { return }
            radar.refresh(library: library, force: true)
            await loadHome(force: true)
            await loadTonMix(force: true)
        }
        .task {
            guard !library.offlineMode else { return }
            radar.refreshIfStale(library: library)
            if !library.isHomeCacheFresh() || shelves.isEmpty {
                await loadHome(force: false)
            }
            await loadTonMix(force: false)
        }
        .onChange(of: library.offlineMode) { isOff in
            if !isOff {
                Task {
                    await loadHome(force: false)
                    await loadTonMix(force: false)
                }
            }
        }
        .onChange(of: library.algoMode) { _ in
            Task { await loadTonMix(force: true) }
        }
    }

    @ViewBuilder
    private func quickTile(_ entry: QuickEntry, p: ZSPalette) -> some View {
        Button {
            Haptics.light()
            switch entry {
            case .liked:
                nav.push(.liked)
            case .collection(let col):
                if col.kind == .artist { nav.push(.artist(id: col.id, name: col.title)) }
                else { nav.push(.collection(col)) }
            case .track(let t):
                player.playMix(from: t)
            }
        } label: {
            HStack(spacing: 10) {
                switch entry {
                case .liked:
                    ZSCategoryTile(icon: "heart.fill", accentTint: .white, size: 54, cornerRadius: 0, iconSize: 19)
                case .collection(let col):
                    CachedAsyncImage(
                        urlString: sizedThumb(col.thumbnail, px: 140),
                        cornerRadius: 0,
                        isCircle: col.kind == .artist
                    )
                    .frame(width: col.kind == .artist ? 42 : 54, height: col.kind == .artist ? 42 : 54)
                    .padding(.leading, col.kind == .artist ? 6 : 0)
                case .track(let t):
                    CachedAsyncImage(urlString: sizedThumb(t.thumbnail, px: 140), cornerRadius: 0)
                        .frame(width: 54, height: 54)
                }

                Text({
                    switch entry {
                    case .liked: return "Titres likés"
                    case .collection(let col): return col.zsDisplayTitle
                    case .track(let t): return t.title
                    }
                }())
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(p.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

                Spacer(minLength: 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 54)
            .zsDarkLiquidGlass(cornerRadius: 9, tint: p.isOLED ? Color(hex: "121215") : p.surface, borderOpacity: 0.12)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(PressScaleStyle(scale: 0.97))
    }

    private func loadHome(force: Bool) async {
        guard !library.offlineMode else {
            isLoading = false
            return
        }
        if force || (shelves.isEmpty && library.cachedHomeShelves.isEmpty) {
            isLoading = true
        }
        loadError = nil
        do {
            let fresh = try await YouTube.home(forceRefresh: force)
            shelves = fresh
            library.saveHomeCache(fresh)
            let firstHomeTracks = fresh.flatMap(\.tracks)
            if !firstHomeTracks.isEmpty {
                player.prewarm(tracks: firstHomeTracks, limit: 2)
            }
        } catch {
            if shelves.isEmpty && library.cachedHomeShelves.isEmpty {
                loadError = "Impossible de charger l'accueil. Vérifie ta connexion."
            }
        }
        isLoading = false
    }

    @ViewBuilder
    private func forYouSection(p: ZSPalette) -> some View {
        let repeatTracks = library.onRepeatTracks()
        let forgottenTracks = library.forgottenTracks()
        VStack(alignment: .leading, spacing: 12) {
            Text("Conçu pour toi")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(p.textPrimary)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    forYouCard(
                        title: "Découvertes de la semaine",
                        subtitle: "Pépites personnalisées",
                        icon: "sparkles",
                        colors: [Color(hex: "16B8A6"), p.accent]
                    ) {
                        nav.push(.discoverWeekly)
                    }

                    forYouCard(
                        title: DayMoment.current().titleFR,
                        subtitle: "Adapté à cette heure",
                        icon: "sun.max.fill",
                        colors: [Color(red: 0.28, green: 0.45, blue: 1.0), p.violet]
                    ) {
                        nav.push(.momentMix)
                    }

                    if !repeatTracks.isEmpty {
                        forYouCard(
                            title: "En boucle",
                            subtitle: pluralFR(repeatTracks.count, "titre"),
                            icon: "repeat",
                            colors: [p.accent, Color(red: 0.09, green: 0.20, blue: 0.56)]
                        ) {
                            nav.push(.onRepeat)
                        }
                    }

                    if !forgottenTracks.isEmpty {
                        forYouCard(
                            title: "Favoris oubliés",
                            subtitle: pluralFR(forgottenTracks.count, "titre"),
                            icon: "clock.arrow.circlepath",
                            colors: [p.violet.opacity(0.9), Color(red: 0.08, green: 0.12, blue: 0.25)]
                        ) {
                            nav.push(.forgotten)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func forYouCard(
        title: String,
        subtitle: String,
        icon: String,
        colors: [Color],
        action: @escaping () -> Void
    ) -> some View {
        let p = theme.palette
        return Button {
            Haptics.light()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                    ZStack(alignment: .bottomLeading) {
                        if !p.isOLED {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                        }
                        VStack(alignment: .leading) {
                            HStack {
                                ZLogoGlyph()
                                    .stroke(.white.opacity(0.95), style: StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round))
                                    .frame(width: 15, height: 15)
                                Spacer()
                                Image(systemName: icon)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.white.opacity(0.9))
                            }
                            Spacer()
                            Text(title)
                                .font(.system(size: 15.5, weight: .heavy))
                                .foregroundColor(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(11)
                    }
                .frame(width: 148, height: 148)
                .modifier(ConditionalDarkGlass(enabled: p.isOLED, cornerRadius: 12))
                .shadow(color: .black.opacity(0.28), radius: 6, y: 3)

                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundColor(p.textMuted)
                    .lineLimit(1)
            }
            .frame(width: 148, alignment: .leading)
        }
        .buttonStyle(PressScaleStyle())
    }

    private func loadTonMix(force: Bool) async {
        guard !library.offlineMode else { return }
        let profile = library.listenerProfile()
        if let seed = library.recents.first ?? library.likes.first {
            let key = "\(seed.id):\(library.algoMode.rawValue)"
            if force || tonMixKey != key || tonMixTracks.isEmpty {
                let mix = await YouTube.buildMix(
                    seed: seed,
                    profile: profile,
                    recommendationState: library.recommendationState,
                    liked: library.likes,
                    recent: library.recents,
                    mode: library.algoMode,
                    limit: 16
                )
                if !mix.isEmpty {
                    tonMixKey = key
                    tonMixTracks = mix
                }
            }
        }
        if (library.playLog.count >= 3 || library.likes.count >= 2), let top = library.topTasteSeed() {
            let bKey = "\(top.seed.id):\(top.artistName)"
            if force || becauseKey != bKey || becauseYouListenTracks.isEmpty {
                let mix = await YouTube.buildMix(
                    seed: top.seed,
                    profile: profile,
                    recommendationState: library.recommendationState,
                    liked: library.likes,
                    recent: library.recents,
                    mode: .balanced,
                    limit: 14
                )
                if !mix.isEmpty {
                    becauseKey = bKey
                    becauseYouListenTitle = top.artistName
                    becauseYouListenTracks = mix
                }
            }
        }
    }
}

// MARK: - Search View (Liquid Glass Search Bar + Spotify-style Tilted Genre Tiles)

private struct ConditionalDarkGlass: ViewModifier {
    let enabled: Bool
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if enabled {
            content.zsDarkLiquidGlass(cornerRadius: cornerRadius, tint: Color(hex: "121215"), borderOpacity: 0.12)
        } else {
            content
        }
    }
}

private enum SearchFilter: String, CaseIterable, Identifiable {
    case all = "Tout"
    case songs = "Titres"
    case artists = "Artistes"
    case albums = "Albums"
    case feats = "Feats"
    case playlists = "Playlists"
    var id: String { rawValue }
}

private enum SearchPhase: Equatable {
    case idle
    case focusedEmpty
    case suggestions
    case loading
    case error
    case results
}

struct SearchView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var offline: OfflineStore
    @EnvironmentObject private var radar: ReleaseRadarStore
    @EnvironmentObject private var nav: NavigationCoordinator

    @Namespace private var searchAnimNS
    @State private var query = ""
    @State private var suggestions: [String] = []
    @State private var results: SearchResults?
    @State private var filter: SearchFilter = .all
    @State private var moodGroups: [MoodGroup] = []
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var suggestTask: Task<Void, Never>?
    @State private var searchTask: Task<Void, Never>?
    @State private var searchEntered = false
    @FocusState private var isFocused: Bool

    private var searchPhase: SearchPhase {
        if isSearching { return .loading }
        if searchError != nil { return .error }
        if results != nil { return .results }
        if !suggestions.isEmpty && !query.trimmingCharacters(in: .whitespaces).isEmpty { return .suggestions }
        if isFocused && query.trimmingCharacters(in: .whitespaces).isEmpty { return .focusedEmpty }
        return .idle
    }

    var body: some View {
        let p = theme.palette
        let showHeader = !isFocused && results == nil && query.isEmpty
        let barShape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        VStack(spacing: 0) {
            if showHeader {
                HStack {
                    Text("Recherche")
                        .font(.system(size: 31, weight: .heavy))
                        .foregroundColor(p.textPrimary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Liquid Glass Search Field
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        searchFieldContent(p: p)
                            .padding(.horizontal, 16)
                            .frame(height: 48)
                            .glassEffect(
                                isFocused
                                    ? .regular.tint(p.accent.opacity(0.16)).interactive()
                                    : .regular.interactive(),
                                in: Capsule(style: .continuous)
                            )
                            .glassEffectID("zsSearchBar", in: searchAnimNS)

                        if isFocused || !query.isEmpty || results != nil {
                            Button("Annuler") {
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
                                    query = ""
                                    suggestions = []
                                    results = nil
                                    searchError = nil
                                    isFocused = false
                                }
                            }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(p.textPrimary)
                            .padding(.horizontal, 16)
                            .frame(height: 48)
                            .glassEffect(.regular.interactive(), in: Capsule(style: .continuous))
                            .glassEffectID("zsSearchCancel", in: searchAnimNS)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .animation(.spring(response: 0.34, dampingFraction: 0.85), value: isFocused)
                .animation(.spring(response: 0.30, dampingFraction: 0.85), value: query.isEmpty)
            } else {
                legacySearchBar(p: p, barShape: barShape)
            }
            #else
            legacySearchBar(p: p, barShape: barShape)
            #endif

            ScrollView {
                Group {
                    switch searchPhase {
                    case .loading:
                        VStack(spacing: 12) {
                            ForEach(0..<8, id: \.self) { _ in
                                ShimmerBox(cornerRadius: 12)
                                    .frame(height: 56)
                                    .padding(.horizontal, 16)
                            }
                        }
                        .padding(.top, 12)
                    case .error:
                        VStack(spacing: 12) {
                            Text(searchError ?? "Erreur")
                                .foregroundColor(p.textMuted)
                            Button("Réessayer") { Task { await executeSearch(query) } }
                                .padding(.horizontal, 18).padding(.vertical, 9)
                                .background(p.accent).foregroundColor(.white).clipShape(Capsule())
                        }
                        .padding(.top, 48)
                        .frame(maxWidth: .infinity)
                    case .results:
                        if let results {
                            resultsView(results, p: p)
                        }
                    case .suggestions:
                        suggestionsView(p: p)
                    case .focusedEmpty:
                        focusedRecentsView(p: p)
                    case .idle:
                        idleGenresView(p: p)
                    }
                }
                .id(searchPhase)
                .transition(.opacity.combined(with: .offset(y: 8)))
                .animation(.spring(response: 0.34, dampingFraction: 0.86), value: searchPhase)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(searchEntered ? 1 : 0.96)
            .offset(y: searchEntered ? 0 : 8)
            .animation(.spring(response: 0.36, dampingFraction: 0.86), value: searchEntered)
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.85), value: showHeader)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ZSBackgroundView())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            searchEntered = true
            if moodGroups.isEmpty, !library.offlineMode {
                moodGroups = (try? await YouTube.moods()) ?? []
            }
        }
        .onChange(of: nav.tab) { newTab in
            if newTab == .search {
                searchEntered = false
                withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                    searchEntered = true
                }
            }
        }
        .onChange(of: nav.searchFocusPulse) { _ in
            suggestTask?.cancel()
            searchTask?.cancel()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
                query = ""
                suggestions = []
                results = nil
                searchError = nil
                isSearching = false
                isFocused = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                if nav.tab == .search && !isFocused {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
                        isFocused = true
                    }
                }
            }
        }
        .onChange(of: nav.pendingSearchQuery) { pending in
            guard let pending, !pending.isEmpty else { return }
            nav.pendingSearchQuery = nil
            Task { await executeSearch(pending) }
        }
    }

    @ViewBuilder
    private func searchFieldContent(p: ZSPalette) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(isFocused ? p.accentLight : p.textSecondary)
                .scaleEffect(isFocused ? 1.07 : 1.0)

            TextField("Que souhaitez-vous écouter ?", text: $query)
                .focused($isFocused)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(p.textPrimary)
                .tint(p.accentLight)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .onSubmit {
                    Task { await executeSearch(query) }
                }
                .onChange(of: query) { newVal in
                    handleQueryChange(newVal)
                }

            if !query.isEmpty {
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                        query = ""
                        suggestions = []
                        results = nil
                        searchError = nil
                        isFocused = true
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundColor(p.textMuted)
                }
                .transition(.scale.combined(with: .opacity))
            }
        }
    }

    @ViewBuilder
    private func legacySearchBar(p: ZSPalette, barShape: RoundedRectangle) -> some View {
        HStack(spacing: 10) {
            searchFieldContent(p: p)
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(
                    barShape
                        .fill(.ultraThinMaterial)
                        .overlay(barShape.fill(p.accent.opacity(isFocused ? 0.14 : 0.06)))
                        .overlay(
                            LinearGradient(
                                colors: [Color.white.opacity(isFocused ? 0.18 : 0.11), .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .clipShape(barShape)
                        )
                        .overlay(
                            barShape.strokeBorder(
                                LinearGradient(
                                    colors: isFocused
                                        ? [p.accentLight.opacity(0.85), p.violet.opacity(0.65)]
                                        : [Color.white.opacity(0.28), p.edge],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: isFocused ? 1.35 : 0.9
                            )
                        )
                )
                .shadow(
                    color: isFocused ? p.accent.opacity(0.26) : Color.black.opacity(0.18),
                    radius: isFocused ? 14 : 6,
                    y: 4
                )

            if isFocused || !query.isEmpty || results != nil {
                Button("Annuler") {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
                        query = ""
                        suggestions = []
                        results = nil
                        searchError = nil
                        isFocused = false
                    }
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(p.textPrimary)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .animation(.spring(response: 0.34, dampingFraction: 0.85), value: isFocused)
        .animation(.spring(response: 0.30, dampingFraction: 0.85), value: query.isEmpty)
    }

    private func handleQueryChange(_ val: String) {
        suggestTask?.cancel()
        searchTask?.cancel()
        let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            suggestions = []
            results = nil
            searchError = nil
            isSearching = false
            return
        }
        if library.offlineMode {
            let localHits = offline.searchOffline(trimmed)
            results = SearchResults(top: nil, songs: localHits, artists: [], albums: [], playlists: [])
            suggestions = []
            searchError = nil
            isSearching = false
            return
        }
        // Instant Spotify-grade search (~150ms debounce + local cache, keeps keyboard active)
        if trimmed.count >= 2 {
            searchError = nil
            if results == nil {
                isSearching = true
            }
            let instantTask = Task {
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard !Task.isCancelled else { return }
                do {
                    let res = try await YouTube.searchAll(trimmed)
                    guard !Task.isCancelled else { return }
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        results = res
                        suggestions = []
                        isSearching = false
                        searchError = nil
                    }
                    if !res.songs.isEmpty {
                        player.prewarm(tracks: res.songs, limit: 2)
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    isSearching = false
                    if results == nil {
                        searchError = "Recherche impossible. Vérifie ta connexion."
                    }
                }
            }
            searchTask = instantTask
        } else {
            results = nil
            isSearching = false
            suggestTask = Task {
                try? await Task.sleep(nanoseconds: 140_000_000)
                guard !Task.isCancelled else { return }
                if let list = try? await YouTube.suggestions(trimmed) {
                    var merged = [trimmed]
                    for item in list where item.caseInsensitiveCompare(trimmed) != .orderedSame {
                        merged.append(item)
                    }
                    suggestions = Array(merged.prefix(7))
                }
            }
        }
    }

    private func executeSearch(_ raw: String) async {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        suggestTask?.cancel()
        searchTask?.cancel()
        query = q
        filter = .all
        isFocused = false
        searchError = nil
        library.addSearch(q)
        if library.offlineMode {
            let localHits = offline.searchOffline(q)
            results = SearchResults(top: nil, songs: localHits, artists: [], albums: [], playlists: [])
            isSearching = false
            return
        }
        isSearching = true
        let task = Task {
            do {
                let res = try await YouTube.searchAll(q)
                guard !Task.isCancelled else { return }
                results = res
                if !res.songs.isEmpty {
                    player.prewarm(tracks: res.songs, limit: 2)
                }
            } catch {
                guard !Task.isCancelled else { return }
                searchError = "Recherche impossible. Vérifie ta connexion."
            }
            if !Task.isCancelled {
                isSearching = false
            }
        }
        searchTask = task
        await task.value
    }

    @ViewBuilder
    private func suggestionsView(p: ZSPalette) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(suggestions, id: \.self) { s in
                Button {
                    Task { await executeSearch(s) }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 16))
                            .foregroundColor(p.textMuted)
                        Text(s)
                            .font(.system(size: 16))
                            .foregroundColor(p.textPrimary)
                        Spacer()
                        Image(systemName: "arrow.up.left")
                            .font(.system(size: 13))
                            .foregroundColor(p.textMuted)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
                }
            }
        }
        .padding(.bottom, player.current != nil ? 142 : 84)
    }

    @ViewBuilder
    private func focusedRecentsView(p: ZSPalette) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if !library.recentSearchItems.isEmpty || !library.recents.isEmpty {
                recentSearchSection(p: p, maxItems: 14)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundColor(p.accentLight.opacity(0.85))
                    Text("Tape un titre, un artiste ou un album")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(p.textPrimary)
                    Text("Tes derniers morceaux et recherches apparaîtront ici.")
                        .font(.system(size: 13.5))
                        .foregroundColor(p.textMuted)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 44)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, player.current != nil ? 142 : 84)
    }

    @ViewBuilder
    private func recentSearchSection(p: ZSPalette, maxItems: Int) -> some View {
        if !library.recentSearchItems.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Recherches récentes")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(p.textPrimary)
                    Spacer()
                    Button("Effacer tout") {
                        Haptics.selection()
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                            library.clearSearches()
                        }
                    }
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(p.accentLight)
                }
                .padding(.horizontal, 16)

                LazyVStack(spacing: 2) {
                    ForEach(Array(library.recentSearchItems.prefix(maxItems))) { item in
                        recentSearchRow(item, p: p)
                    }
                }
            }
        } else if !library.recents.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Derniers sons écoutés")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(p.textPrimary)
                    .padding(.horizontal, 16)

                LazyVStack(spacing: 2) {
                    ForEach(Array(library.recents.prefix(maxItems))) { track in
                        recentTrackRow(track, removableId: nil, p: p)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func recentSearchRow(_ item: RecentSearchItem, p: ZSPalette) -> some View {
        switch item.kind {
        case .track:
            if let track = item.track {
                SwipeDeleteRow(enabled: true, onDelete: {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        library.removeRecentSearchItem(id: item.id)
                    }
                }) {
                    recentTrackRow(track, removableId: item.id, p: p)
                }
            }
        case .collection:
            if let col = item.collection {
                SwipeDeleteRow(enabled: true, onDelete: {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        library.removeRecentSearchItem(id: item.id)
                    }
                }) {
                    HStack(spacing: 12) {
                        Button {
                            Haptics.light()
                            library.recordSearchCollection(col)
                            isFocused = false
                            if col.kind == .artist {
                                nav.push(.artist(id: col.id, name: col.title))
                            } else {
                                nav.push(.collection(col))
                            }
                        } label: {
                            HStack(spacing: 12) {
                                CachedAsyncImage(
                                    urlString: sizedThumb(col.thumbnail, px: 140),
                                    cornerRadius: 8,
                                    isCircle: col.kind == .artist
                                )
                                .frame(width: 48, height: 48)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(col.zsDisplayTitle)
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundColor(p.textPrimary)
                                        .lineLimit(1)
                                    Text(col.displaySubtitle)
                                        .font(.system(size: 13))
                                        .foregroundColor(p.textMuted)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressScaleStyle(scale: 0.985))

                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                library.removeRecentSearchItem(id: item.id)
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(p.textMuted)
                                .frame(width: 36, height: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 5)
                    .background(p.bg)
                }
            }
        case .query:
            if let q = item.query, !q.isEmpty {
                SwipeDeleteRow(enabled: true, onDelete: {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        library.removeRecentSearchItem(id: item.id)
                    }
                }) {
                    HStack(spacing: 12) {
                        Button {
                            Task { await executeSearch(q) }
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(p.cardFillStrong)
                                        .overlay(Circle().strokeBorder(p.edge, lineWidth: 0.8))
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundColor(p.textSecondary)
                                }
                                .frame(width: 48, height: 48)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(q)
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundColor(p.textPrimary)
                                        .lineLimit(1)
                                    Text("Recherche")
                                        .font(.system(size: 13))
                                        .foregroundColor(p.textMuted)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressScaleStyle(scale: 0.985))

                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                library.removeRecentSearchItem(id: item.id)
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(p.textMuted)
                                .frame(width: 36, height: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 5)
                    .background(p.bg)
                }
            }
        }
    }

    private func recentTrackRow(_ track: Track, removableId: String?, p: ZSPalette) -> some View {
        HStack(spacing: 12) {
            Button {
                Haptics.light()
                library.recordSearchTrack(track)
                isFocused = false
                player.playMix(from: track, title: "Radio · \(track.title)")
            } label: {
                HStack(spacing: 12) {
                    CachedAsyncImage(urlString: sizedThumb(track.thumbnail, px: 140), cornerRadius: 7)
                        .frame(width: 48, height: 48)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundColor(p.textPrimary)
                            .lineLimit(1)
                        Text("Titre · \(track.artist)")
                            .font(.system(size: 13))
                            .foregroundColor(p.textMuted)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.985))

            if let removableId {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        library.removeRecentSearchItem(id: removableId)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(p.textMuted)
                        .frame(width: 36, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
    }

    @ViewBuilder
    private func idleGenresView(p: ZSPalette) -> some View {
        LazyVStack(alignment: .leading, spacing: 22) {
            recentSearchSection(p: p, maxItems: 6)

            if moodGroups.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(0..<8, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 12).fill(p.cardFill).frame(height: 92)
                    }
                }
                .padding(.horizontal, 16)
            } else {
                ForEach(moodGroups) { group in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(group.title)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(p.textPrimary)
                            .padding(.horizontal, 16)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(group.items) { mood in
                                MoodTileCard(mood: mood) {
                                    Haptics.light()
                                    nav.push(.mood(mood))
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
        }
        .padding(.top, 8)
        .padding(.bottom, player.current != nil ? 142 : 84)
    }

    @ViewBuilder
    private func resultsView(_ res: SearchResults, p: ZSPalette) -> some View {
        let featSongs = res.songs.filter(DiscographyHelper.isFeatTrack)
        let availableFilters = SearchFilter.allCases.filter { f in
            switch f {
            case .all: return true
            case .songs: return !res.songs.isEmpty
            case .artists: return !res.artists.isEmpty
            case .albums: return !res.albums.isEmpty
            case .feats: return !featSongs.isEmpty
            case .playlists: return !res.playlists.isEmpty
            }
        }

        LazyVStack(alignment: .leading, spacing: 18) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(availableFilters) { f in
                        Button {
                            Haptics.selection()
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                                filter = f
                            }
                        } label: {
                            Text(f.rawValue)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(filter == f ? .black : p.textMuted)
                                .padding(.horizontal, 15)
                                .frame(height: 34)
                                .background(
                                    ZStack {
                                        if filter == f {
                                            Capsule()
                                                .fill(Color.white)
                                                .matchedGeometryEffect(id: "searchFilterPill", in: searchAnimNS)
                                        } else {
                                            Capsule()
                                                .fill(Color(hex: "141418"))
                                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.07), lineWidth: 0.8))
                                        }
                                    }
                                )
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.top, 4)

            if filter == .all {
                if let top = res.top ?? res.artists.first {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Meilleur résultat")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(p.textPrimary)
                            .padding(.horizontal, 16)
                        HStack(spacing: 12) {
                            Button {
                                library.recordSearchCollection(top)
                                isFocused = false
                                if top.kind == .artist { nav.push(.artist(id: top.id, name: top.title)) }
                                else { nav.push(.collection(top)) }
                            } label: {
                                HStack(spacing: 14) {
                                    CachedAsyncImage(
                                        urlString: sizedThumb(top.thumbnail, px: 240),
                                        cornerRadius: 10,
                                        isCircle: top.kind == .artist
                                    )
                                    .frame(width: 68, height: 68)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(top.zsDisplayTitle)
                                            .font(.system(size: 18, weight: .heavy))
                                            .foregroundColor(p.textPrimary)
                                            .lineLimit(1)
                                        Text(top.kind.labelFR)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(p.accentLight)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 3)
                                            .background(p.accent.opacity(0.20))
                                            .clipShape(Capsule())
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressScaleStyle(scale: 0.985))

                            Button {
                                Haptics.medium()
                                isFocused = false
                                library.recordSearchCollection(top)
                                if let firstSong = res.songs.first {
                                    player.playList(res.songs, startAt: 0, source: PlaySource(title: top.zsDisplayTitle, kind: top.kind, id: top.id))
                                } else {
                                    Task {
                                        if top.kind == .artist, let page = try? await YouTube.artist(id: top.id), !page.topSongs.isEmpty {
                                            player.playList(page.topSongs, startAt: 0, source: PlaySource(title: page.name, kind: .artist, id: page.id))
                                        } else if let page = try? await YouTube.collection(id: top.id), !page.tracks.isEmpty {
                                            player.playList(page.tracks, startAt: 0, source: PlaySource(title: page.title, kind: page.kind, id: page.id))
                                        }
                                    }
                                }
                            } label: {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 48, height: 48)
                                    .background(p.accent)
                                    .clipShape(Circle())
                                    .shadow(color: p.accent.opacity(0.35), radius: 8, y: 3)
                            }
                            .buttonStyle(PressScaleStyle(scale: 0.90))
                            .accessibilityLabel("Lire le meilleur résultat")
                        }
                        .padding(12)
                        .background(p.cardFill)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(p.edge, lineWidth: 1))
                        .padding(.horizontal, 16)
                    }
                }

                if !res.songs.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Titres")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundColor(p.textPrimary)
                            Spacer()
                            if res.songs.count > 5 {
                                Button("Tout voir") {
                                    withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                                        filter = .songs
                                    }
                                }
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(p.accentLight)
                            }
                        }
                        .padding(.horizontal, 16)
                        ForEach(Array(res.songs.prefix(5).enumerated()), id: \.offset) { idx, track in
                            TrackRowView(track: track, index: idx) {
                                library.recordSearchTrack(track)
                                isFocused = false
                                player.playMix(from: track, title: "Radio · \(track.title)")
                            }
                        }
                    }
                }

                if !res.artists.isEmpty {
                    ShelfView(
                        shelf: Shelf(id: "s-artists", title: "Artistes", collections: res.artists),
                        onOpenCollection: { col in
                            library.recordSearchCollection(col)
                            nav.push(.artist(id: col.id, name: col.title))
                        },
                        onPlayTrack: { _ in }
                    )
                }
                if !res.albums.isEmpty {
                    ShelfView(
                        shelf: Shelf(id: "s-albums", title: "Albums", collections: res.albums),
                        onOpenCollection: { col in
                            library.recordSearchCollection(col)
                            nav.push(.collection(col))
                        },
                        onPlayTrack: { _ in }
                    )
                }
                if !res.playlists.isEmpty {
                    ShelfView(
                        shelf: Shelf(id: "s-playlists", title: "Playlists", collections: res.playlists),
                        onOpenCollection: { col in
                            library.recordSearchCollection(col)
                            nav.push(.collection(col))
                        },
                        onPlayTrack: { _ in }
                    )
                }
            } else if filter == .songs || filter == .feats {
                let shownTracks = (filter == .feats) ? featSongs : res.songs
                ForEach(Array(shownTracks.enumerated()), id: \.offset) { idx, track in
                    TrackRowView(track: track, index: idx) {
                        library.recordSearchTrack(track)
                        isFocused = false
                        player.playMix(from: track, title: "Radio · \(track.title)")
                    }
                }
            } else {
                let items: [CollectionItem] = {
                    switch filter {
                    case .artists: return res.artists
                    case .albums: return res.albums
                    case .playlists: return res.playlists
                    default: return []
                    }
                }()
                ForEach(items) { col in
                    Button {
                        library.recordSearchCollection(col)
                        if col.kind == .artist { nav.push(.artist(id: col.id, name: col.title)) }
                        else { nav.push(.collection(col)) }
                    } label: {
                        HStack(spacing: 12) {
                            CachedAsyncImage(
                                urlString: sizedThumb(col.thumbnail, px: 140),
                                cornerRadius: 8,
                                isCircle: col.kind == .artist
                            )
                            .frame(width: 50, height: 50)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(col.zsDisplayTitle)
                                    .font(.system(size: 15.5, weight: .semibold))
                                    .foregroundColor(p.textPrimary)
                                    .lineLimit(1)
                                Text(col.displaySubtitle)
                                    .font(.system(size: 13))
                                    .foregroundColor(p.textMuted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(p.textMuted)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                    }
                }
            }
        }
        .padding(.bottom, player.current != nil ? 142 : 84)
    }
}

private struct MoodTileCard: View {
    let mood: MoodItem
    let onTap: () -> Void

    private static let icons = [
        "music.note", "flame.fill", "headphones", "sparkles",
        "guitars.fill", "waveform", "bolt.fill", "moon.stars.fill"
    ]

    private var tileIcon: String {
        let sum = mood.title.utf8.reduce(0) { $0 &+ Int($1) }
        return Self.icons[abs(sum) % Self.icons.count]
    }

    var body: some View {
        let baseColor = Color(hex: mood.colorHex)
        Button(action: onTap) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [baseColor.opacity(0.92), baseColor.opacity(0.55)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                HStack {
                    Spacer()
                    VStack {
                        Spacer()
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.white.opacity(0.16))
                            .frame(width: 56, height: 56)
                            .overlay(
                                Image(systemName: tileIcon)
                                    .font(.system(size: 22, weight: .bold))
                                    .foregroundColor(.white.opacity(0.9))
                            )
                            .rotationEffect(.degrees(18))
                            .offset(x: 8, y: 10)
                    }
                }

                Text(mood.title)
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .padding(.top, 11)
                    .padding(.leading, 12)
                    .padding(.trailing, 52)
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 92)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
            )
        }
        .buttonStyle(PressScaleStyle())
    }
}

private struct SwipeDeleteRow<Content: View>: View {
    let enabled: Bool
    let onDelete: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var offsetX: CGFloat = 0

    var body: some View {
        ZStack(alignment: .trailing) {
            if offsetX < -4 {
                Button {
                    Haptics.medium()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        offsetX = 0
                        onDelete()
                    }
                } label: {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 72)
                        .frame(maxHeight: .infinity)
                        .background(Color.red.opacity(0.90))
                }
            }

            content()
                .offset(x: offsetX)
                .gesture(
                    DragGesture(minimumDistance: 18)
                        .onChanged { value in
                            guard enabled, abs(value.translation.width) > abs(value.translation.height) else { return }
                            if value.translation.width < 0 {
                                offsetX = max(-96, value.translation.width)
                            } else if offsetX < 0 {
                                offsetX = min(0, offsetX + value.translation.width)
                            }
                        }
                        .onEnded { value in
                            guard enabled else { return }
                            if value.translation.width < -78 {
                                Haptics.medium()
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    offsetX = 0
                                    onDelete()
                                }
                            } else {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    offsetX = 0
                                }
                            }
                        }
                )
        }
        .clipped()
    }
}
