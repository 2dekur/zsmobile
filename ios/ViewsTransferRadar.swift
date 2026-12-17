// Zsound iOS: Friday Release Radar UI, Playlist Import/Export Sheet & Native ShareSheet.
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Home Release Radar Section

struct ReleaseRadarSection: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var radar: ReleaseRadarStore
    @EnvironmentObject private var nav: NavigationCoordinator

    @State private var loadingDropId: String? = nil

    private var isFriday: Bool {
        Calendar.current.component(.weekday, from: Date()) == 6
    }

    var body: some View {
        let p = theme.palette
        if !library.offlineMode && (!radar.items.isEmpty || radar.isLoading) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(isFriday ? "Sorties du vendredi" : "Radar des sorties")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(p.textPrimary)
                            if isFriday {
                                Text("NOUVEAU")
                                    .font(.system(size: 9.5, weight: .black))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(p.accent)
                                    .clipShape(Capsule())
                            }
                        }
                        Text("Singles, albums et feats de tes artistes suivis")
                            .font(.system(size: 12.5))
                            .foregroundColor(p.textMuted)
                    }
                    Spacer()
                    if !radar.items.isEmpty {
                        Button {
                            Haptics.light()
                            nav.push(.releaseRadar)
                        } label: {
                            Text("Tout voir")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(p.accentLight)
                        }
                    }
                }
                .padding(.horizontal, 16)

                if radar.isLoading && radar.items.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(0..<4, id: \.self) { _ in
                                ShimmerBox(cornerRadius: 12)
                                    .frame(width: 148, height: 184)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(radar.items.prefix(12)) { drop in
                                Button {
                                    Haptics.light()
                                    nav.push(.collection(drop.collection))
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        ZStack(alignment: .topLeading) {
                                            CachedAsyncImage(urlString: sizedThumb(drop.collection.thumbnail, px: 340), cornerRadius: 12)
                                                .frame(width: 148, height: 148)
                                                .shadow(color: .black.opacity(0.28), radius: 6, y: 3)

                                            if let badgeLabel = drop.badge.label {
                                                Text(badgeLabel)
                                                    .font(.system(size: 9, weight: .black))
                                                    .foregroundColor(.white)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 4)
                                                    .background(drop.badge == .today ? p.accent : Color.black.opacity(0.75))
                                                    .clipShape(Capsule())
                                                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7))
                                                    .padding(8)
                                            }
                                        }

                                        Text(drop.collection.zsDisplayTitle)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundColor(p.textPrimary)
                                            .lineLimit(1)

                                        let relDate = DiscographyHelper.relativeDateLabel(from: drop.releaseDate, year: drop.releaseYear)
                                        Text(relDate.isEmpty ? drop.artistName : "\(drop.artistName) · \(relDate)")
                                            .font(.system(size: 12))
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
        }
    }
}

// MARK: - Release Radar Detail Screen

struct ReleaseRadarDetailView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var radar: ReleaseRadarStore
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var nav: NavigationCoordinator

    @State private var loadingDropId: String? = nil

    private var isFriday: Bool {
        Calendar.current.component(.weekday, from: Date()) == 6
    }

    var body: some View {
        let p = theme.palette
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(p.accentLight)
                        Text(isFriday ? "Sorties du vendredi" : "Radar des sorties")
                            .font(.system(size: 26, weight: .black))
                            .foregroundColor(p.textPrimary)
                    }
                    Text("Les dernières sorties de tes artistes suivis et favoris, classées du plus récent au plus ancien.")
                        .font(.system(size: 13.5))
                        .foregroundColor(p.textMuted)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                if radar.isLoading && radar.items.isEmpty {
                    ForEach(0..<6, id: \.self) { _ in
                        ShimmerBox(cornerRadius: 12)
                            .frame(height: 76)
                            .padding(.horizontal, 16)
                    }
                } else if radar.items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 38))
                            .foregroundColor(p.accentLight)
                        Text("Aucune sortie récente détectée")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(p.textPrimary)
                        Text("Suis des artistes ou écoute quelques titres pour alimenter ton Radar des sorties.")
                            .font(.system(size: 13.5))
                            .foregroundColor(p.textMuted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(32)
                } else {
                    ForEach(radar.items) { drop in
                        HStack(spacing: 12) {
                            Button {
                                Haptics.light()
                                nav.push(.collection(drop.collection))
                            } label: {
                                HStack(spacing: 12) {
                                    CachedAsyncImage(urlString: sizedThumb(drop.collection.thumbnail, px: 200), cornerRadius: 10)
                                        .frame(width: 60, height: 60)

                                    VStack(alignment: .leading, spacing: 4) {
                                        if let badgeLabel = drop.badge.label {
                                            Text(badgeLabel)
                                                .font(.system(size: 9.5, weight: .black))
                                                .foregroundColor(.white)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(drop.badge == .today ? p.accent : p.cardFillStrong)
                                                .clipShape(Capsule())
                                        }
                                        Text(drop.collection.zsDisplayTitle)
                                            .font(.system(size: 15.5, weight: .bold))
                                            .foregroundColor(p.textPrimary)
                                            .lineLimit(1)
                                        let relDate = DiscographyHelper.relativeDateLabel(from: drop.releaseDate, year: drop.releaseYear)
                                        let metaLine = [drop.artistName, drop.releaseType, relDate]
                                            .filter { !$0.isEmpty }
                                            .joined(separator: " · ")
                                        Text(metaLine)
                                            .font(.system(size: 12.5))
                                            .foregroundColor(p.textMuted)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressScaleStyle(scale: 0.985))

                            HStack(spacing: 4) {
                                Button {
                                    Task { await playDrop(drop) }
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(p.accent.opacity(0.18))
                                            .frame(width: 36, height: 36)
                                        if loadingDropId == drop.id {
                                            ProgressView()
                                                .scaleEffect(0.72)
                                                .tint(p.accentLight)
                                        } else {
                                            Image(systemName: "play.fill")
                                                .font(.system(size: 13.5, weight: .bold))
                                                .foregroundColor(p.accentLight)
                                                .offset(x: 1)
                                        }
                                    }
                                    .frame(width: 40, height: 44)
                                }
                                .buttonStyle(PressScaleStyle(scale: 0.88))

                                Menu {
                                    Button {
                                        nav.push(.collection(drop.collection))
                                    } label: {
                                        Label("Ouvrir \(drop.releaseType)", systemImage: "opticaldisc")
                                    }
                                    if !drop.artistId.isEmpty {
                                        Button {
                                            nav.push(.artist(id: drop.artistId, name: drop.artistName))
                                        } label: {
                                            Label("Voir l'artiste", systemImage: "person")
                                        }
                                    }
                                    let isSaved = library.isSaved(drop.collection.id)
                                    Button {
                                        let nowSaved = library.toggleSave(drop.collection)
                                        player.showToast(nowSaved ? "Ajouté à ta bibliothèque" : "Retiré de ta bibliothèque")
                                    } label: {
                                        Label(
                                            isSaved ? "Retirer de la bibliothèque" : "Sauvegarder",
                                            systemImage: isSaved ? "heart.fill" : "heart"
                                        )
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundColor(p.textMuted)
                                        .frame(width: 32, height: 44)
                                        .contentShape(Rectangle())
                                }
                            }
                        }
                        .padding(10)
                        .background(p.cardFill)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.edge, lineWidth: 0.8))
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.bottom, player.current != nil ? 142 : 84)
        }
        .scrollIndicators(.hidden)
        .background(ZSBackgroundView())
        .navigationTitle("Radar des sorties")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .refreshable {
            await radar.refreshAsync(library: library, force: true)
        }
        .task {
            radar.refreshIfStale(library: library)
        }
    }

    private func playDrop(_ drop: ReleaseRadarItem) async {
        loadingDropId = drop.id
        defer { loadingDropId = nil }
        guard let page = try? await YouTube.collection(id: drop.collection.id), !page.tracks.isEmpty else {
            player.showToast("Impossible de lancer cette sortie.")
            return
        }
        player.playList(
            page.tracks,
            startAt: 0,
            source: PlaySource(title: drop.collection.zsDisplayTitle, kind: drop.collection.kind, id: drop.collection.id),
            shuffle: false
        )
        library.rememberCollection(drop.collection)
    }
}

// MARK: - Playlist Import & Export Sheet

struct PlaylistImportSheet: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var nav: NavigationCoordinator
    @Environment(\.dismiss) private var dismiss

    enum ImportTab: String, CaseIterable, Identifiable {
        case link = "Lien public"
        case file = "Fichier"
        var id: String { rawValue }
    }

    @State private var selectedTab: ImportTab = .link
    @State private var linkText: String = ""
    @State private var showFileImporter = false
    @State private var isWorking = false
    @State private var statusText: String = ""
    @State private var progress: PlaylistImportProgress?
    @State private var report: PlaylistImportReport?
    @State private var errorText: String?
    @State private var importTask: Task<Void, Never>?

    var body: some View {
        let p = theme.palette
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Picker("Méthode", selection: $selectedTab) {
                        ForEach(ImportTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(isWorking)

                    if let report {
                        reportView(report, p: p)
                    } else if isWorking {
                        progressView(p: p)
                    } else {
                        if selectedTab == .link {
                            linkInputSection(p: p)
                        } else {
                            fileInputSection(p: p)
                        }

                        if let errorText {
                            HStack(spacing: 10) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(.orange)
                                Text(errorText)
                                    .font(.system(size: 13.5))
                                    .foregroundColor(p.textPrimary)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
                .padding(18)
            }
            .background(ZSBackgroundView())
            .navigationTitle("Importer une playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isWorking ? "Annuler" : "Fermer") {
                        importTask?.cancel()
                        dismiss()
                    }
                    .foregroundColor(p.accentLight)
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [
                    .commaSeparatedText,
                    .json,
                    .plainText,
                    UTType(filenameExtension: "m3u") ?? .plainText,
                    UTType(filenameExtension: "m3u8") ?? .plainText,
                ],
                allowsMultipleSelection: false
            ) { result in
                handlePickedFile(result)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onDisappear {
            importTask?.cancel()
        }
    }

    @ViewBuilder
    private func linkInputSection(p: ZSPalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Spotify, Apple Music ou Deezer (playlist publique)")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(p.textPrimary)
            Text("100 % local, aucun compte requis. Colle le lien de partage d'une playlist publique.")
                .font(.system(size: 13))
                .foregroundColor(p.textMuted)

            TextField("https://open.spotify.com/playlist/...", text: $linkText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)
                .font(.system(size: 14.5))
                .foregroundColor(p.textPrimary)
                .padding(14)
                .background(p.cardFill)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(p.edge, lineWidth: 1))

            HStack(spacing: 10) {
                Button {
                    if let paste = UIPasteboard.general.string {
                        linkText = paste
                    }
                } label: {
                    Label("Coller", systemImage: "doc.on.clipboard")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(p.textPrimary)
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background(p.cardFillStrong)
                        .clipShape(Capsule())
                }
                .buttonStyle(PressScaleStyle())

                Button {
                    startLinkImport()
                } label: {
                    Label("Importer", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(p.accent)
                        .clipShape(Capsule())
                }
                .disabled(linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .buttonStyle(PressScaleStyle())
            }
        }
    }

    @ViewBuilder
    private func fileInputSection(p: ZSPalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fichiers supportés : .csv, .m3u, .m3u8, .json")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(p.textPrimary)
            Text("Compatible avec les exports Exportify (Spotify), TuneMyMusic, Apple Music, Deezer et Zsound.")
                .font(.system(size: 13))
                .foregroundColor(p.textMuted)

            Button {
                showFileImporter = true
            } label: {
                VStack(spacing: 10) {
                    Image(systemName: "doc.badge.plus")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundColor(p.accentLight)
                    Text("Choisir un fichier sur l'appareil")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(p.textPrimary)
                    Text("CSV · M3U / M3U8 · JSON")
                        .font(.system(size: 12.5))
                        .foregroundColor(p.textMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .background(p.cardFill)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(p.accentLight.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(PressScaleStyle())
        }
    }

    @ViewBuilder
    private func progressView(p: ZSPalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                ProgressView().tint(p.accentLight)
                Text(statusText.isEmpty ? "Importation en cours…" : statusText)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(p.textPrimary)
            }

            if let prog = progress, prog.total > 0 {
                let frac = Double(prog.current) / Double(prog.total)
                ProgressView(value: frac)
                    .tint(p.accent)

                HStack {
                    Text("\(prog.current) / \(prog.total) titres")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundColor(p.textPrimary)
                    Spacer()
                    Text("\(prog.matchedCount) trouvés · \(prog.unmatchedCount) introuvables")
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundColor(p.textMuted)
                }

                Text("Recherche : \(prog.currentTitle)")
                    .font(.system(size: 12.5))
                    .foregroundColor(p.accentLight)
                    .lineLimit(1)
            }

            Button("Annuler l'import") {
                importTask?.cancel()
                isWorking = false
                statusText = ""
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.red.opacity(0.9))
            .padding(.top, 4)
        }
        .padding(16)
        .background(p.cardFill)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func reportView(_ rep: PlaylistImportReport, p: ZSPalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 28))
                    .foregroundColor(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(rep.playlistName)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(p.textPrimary)
                    Text("\(pluralFR(rep.matched.count, "titre")) ajouté\(rep.matched.count > 1 ? "s" : "") (\(rep.sourceLabel))")
                        .font(.system(size: 13))
                        .foregroundColor(p.accentLight)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(p.cardFill)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            if let plId = rep.playlistId {
                Button {
                    dismiss()
                    nav.tab = .library
                    nav.libraryPath = NavigationPath()
                    nav.libraryPath.append(NavigationRoute.localPlaylist(id: plId))
                } label: {
                    Text("Ouvrir la playlist")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(p.accent)
                        .clipShape(Capsule())
                }
                .buttonStyle(PressScaleStyle())
            }

            if !rep.unmatched.isEmpty {
                Text("Titres introuvables (\(rep.unmatched.count))")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(p.textPrimary)
                    .padding(.top, 4)

                Text("Appuie sur Rechercher pour retrouver un titre manuellement et l'ajouter à ta playlist.")
                    .font(.system(size: 12.5))
                    .foregroundColor(p.textMuted)

                ForEach(rep.unmatched) { spec in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(spec.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(p.textPrimary)
                                .lineLimit(1)
                            if !spec.artist.isEmpty {
                                Text(spec.artist)
                                    .font(.system(size: 12))
                                    .foregroundColor(p.textMuted)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        Button("Rechercher") {
                            let q = spec.artist.isEmpty ? spec.title : "\(spec.title) \(spec.artist)"
                            nav.searchPrefilled(q)
                            dismiss()
                        }
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(p.accentLight)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(p.accent.opacity(0.18))
                        .clipShape(Capsule())
                    }
                    .padding(10)
                    .background(p.cardFill)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            Button("Importer une autre playlist") {
                self.report = nil
                self.progress = nil
                self.errorText = nil
                self.linkText = ""
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(p.accentLight)
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
        }
    }

    private func startLinkImport() {
        errorText = nil
        isWorking = true
        statusText = "Extraction de la playlist…"
        let raw = linkText
        importTask = Task {
            do {
                let draft = try await PlaylistLinkImporter.importFromURL(raw)
                await runMatching(drafts: [draft])
            } catch {
                if !Task.isCancelled {
                    errorText = error.localizedDescription
                }
                isWorking = false
            }
        }
    }

    private func handlePickedFile(_ result: Result<[URL], Error>) {
        errorText = nil
        switch result {
        case .failure:
            errorText = PlaylistTransferError.fileUnreadable.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            isWorking = true
            statusText = "Lecture du fichier…"
            importTask = Task {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    let drafts = try PlaylistTransferParser.parseFile(url: url)
                    await runMatching(drafts: drafts)
                } catch {
                    if !Task.isCancelled {
                        errorText = error.localizedDescription
                    }
                    isWorking = false
                }
            }
        }
    }

    private func runMatching(drafts: [ImportedPlaylistDraft]) async {
        guard let first = drafts.first else {
            errorText = PlaylistTransferError.noTracksFound.localizedDescription
            isWorking = false
            return
        }
        statusText = "Correspondance sur Zsound…"
        var allMatched: [Track] = []
        var allUnmatched: [ImportedTrackSpec] = []
        var createdId: String?

        for draft in drafts {
            if Task.isCancelled { break }
            let rep = await PlaylistMatcher.matchTracks(draft: draft) { prog in
                self.progress = prog
            }
            if !Task.isCancelled && !rep.matched.isEmpty {
                let created = library.importPlaylist(name: rep.playlistName, tracks: rep.matched)
                if createdId == nil { createdId = created.id }
            }
            allMatched.append(contentsOf: rep.matched)
            allUnmatched.append(contentsOf: rep.unmatched)
        }

        if Task.isCancelled {
            isWorking = false
            return
        }

        Haptics.success()
        report = PlaylistImportReport(
            playlistId: createdId,
            playlistName: drafts.count > 1 ? "\(drafts.count) playlists importées" : first.name,
            sourceLabel: first.sourceLabel,
            matched: allMatched,
            unmatched: allUnmatched
        )
        player.showToast("\(pluralFR(allMatched.count, "titre")) importé\(allMatched.count > 1 ? "s" : "")")
        isWorking = false
    }
}

struct ShareFileSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
