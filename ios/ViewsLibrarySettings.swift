// Zsound iOS: LibraryView & Spotify-grade SettingsView (Theme Zsound Bleu / Noir pur OLED, Audio Quality, Sleep Timer, Cache, Version).
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum LibraryFilter: String, CaseIterable, Identifiable {
    case all = "Tout"
    case downloads = "Téléchargements"
    case playlists = "Playlists"
    case albums = "Albums"
    case artists = "Artistes"
    var id: String { rawValue }
}

struct LibraryView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var offline: OfflineStore
    @EnvironmentObject private var nav: NavigationCoordinator

    @Namespace private var libAnimNS
    @State private var filter: LibraryFilter = .all
    @State private var showNewPlaylist = false
    @State private var newPlaylistName = ""

    private var filteredSaved: [CollectionItem] {
        library.saved.filter { col in
            switch filter {
            case .all: return true
            case .downloads: return false
            case .playlists: return col.kind == .playlist
            case .albums: return col.kind == .album
            case .artists: return col.kind == .artist
            }
        }
    }

    var body: some View {
        let p = theme.palette
        let repeatTracks = library.onRepeatTracks()
        let momentTracks = library.momentMixTracks()
        let forgottenTracks = library.forgottenTracks()

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Text("Bibliothèque")
                        .font(.system(size: 31, weight: .heavy))
                        .foregroundColor(p.textPrimary)
                    Spacer()
                    Button {
                        Haptics.light()
                        nav.activeSheet = .playlistImport
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(p.accentLight)
                            .frame(width: 40, height: 40)
                            .background(p.cardFill)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(p.edge, lineWidth: 1))
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityLabel("Importer une playlist")

                    Button {
                        newPlaylistName = "Ma playlist n° \(library.playlists.count + 1)"
                        showNewPlaylist = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(p.textPrimary)
                            .frame(width: 40, height: 40)
                            .background(p.cardFill)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(p.edge, lineWidth: 1))
                    }
                    .accessibilityLabel("Nouvelle playlist")
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(LibraryFilter.allCases) { f in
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
                                                    .matchedGeometryEffect(id: "libraryFilterPill", in: libAnimNS)
                                            } else {
                                                Capsule(style: .continuous)
                                                    .fill(Color.clear)
                                                    .zsDarkLiquidGlass(isCapsule: true, tint: Color(hex: "121215"), borderOpacity: 0.12)
                                            }
                                        }
                                    )
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                LazyVStack(spacing: 2) {
                    if filter == .all || filter == .downloads {
                        LibraryDownloadsRow {
                            nav.push(.downloads)
                        }
                    }

                    if filter == .downloads {
                        if offline.entries.isEmpty {
                            Text("Télécharge des titres ou playlists avec ↓ pour les retrouver ici hors connexion.")
                                .font(.system(size: 14))
                                .foregroundColor(p.textMuted)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 32)
                                .padding(.top, 28)
                        } else {
                            let dlTracks = offline.tracks
                            ForEach(Array(dlTracks.enumerated()), id: \.element.id) { idx, track in
                                TrackRowView(track: track, index: idx) {
                                    player.playList(dlTracks, startAt: idx, source: PlaySource(title: "Téléchargements", kind: .downloads, id: "downloads"))
                                }
                            }
                        }
                    }

                    if filter == .all || filter == .playlists {
                        smartRow(title: "Titres likés", sub: "Playlist · \(pluralFR(library.likes.count, "titre"))", icon: "heart.fill", tint: .white) {
                            nav.push(.liked)
                        }
                    }

                    if filter == .all {
                        smartRow(title: "Écoutés récemment", sub: pluralFR(library.recents.count, "titre"), icon: "clock", tint: .white) {
                            nav.push(.recents)
                        }
                        smartRow(title: "ZS Wrapped", sub: "Tes statistiques et tops d'écoute", icon: "chart.bar", tint: .white) {
                            nav.activeSheet = .wrapped
                        }
                    }

                    if filter == .all || filter == .playlists {
                        if !library.likes.isEmpty || !library.recents.isEmpty {
                            smartRow(title: "Découvertes de la semaine", sub: "Nouveautés choisies pour toi", icon: "sparkles", tint: .white) {
                                nav.push(.discoverWeekly)
                            }
                        }
                        if !repeatTracks.isEmpty {
                            smartRow(title: "En boucle", sub: "Tes titres du moment · \(pluralFR(repeatTracks.count, "titre"))", icon: "repeat", tint: .white) {
                                nav.push(.onRepeat)
                            }
                        }
                        if !momentTracks.isEmpty {
                            smartRow(title: DayMoment.current().titleFR, sub: "Adapté à cette heure · \(pluralFR(momentTracks.count, "titre"))", icon: "waveform", tint: .white) {
                                nav.push(.momentMix)
                            }
                        }
                        if !forgottenTracks.isEmpty {
                            smartRow(title: "Favoris oubliés", sub: "À redécouvrir · \(pluralFR(forgottenTracks.count, "titre"))", icon: "clock.arrow.circlepath", tint: .white) {
                                nav.push(.forgotten)
                            }
                        }

                        ForEach(library.playlists) { pl in
                            Button {
                                nav.push(.localPlaylist(id: pl.id))
                            } label: {
                                HStack(spacing: 12) {
                                    playlistThumb(pl, p: p)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(pl.title)
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundColor(p.textPrimary)
                                            .lineLimit(1)
                                        Text("Ta playlist · \(pluralFR(pl.tracks.count, "titre"))")
                                            .font(.system(size: 13))
                                            .foregroundColor(p.textMuted)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(p.textMuted)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressScaleStyle(scale: 0.985))
                        }
                    }

                    ForEach(filteredSaved) { col in
                        Button {
                            if col.kind == .artist { nav.push(.artist(id: col.id, name: col.title)) }
                            else { nav.push(.collection(col)) }
                        } label: {
                            HStack(spacing: 12) {
                                CachedAsyncImage(
                                    urlString: sizedThumb(col.thumbnail, px: 140),
                                    cornerRadius: 8,
                                    isCircle: col.kind == .artist
                                )
                                .frame(width: 52, height: 52)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(col.title)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundColor(p.textPrimary)
                                        .lineLimit(1)
                                    Text(col.displaySubtitle)
                                        .font(.system(size: 13))
                                        .foregroundColor(p.textMuted)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(p.textMuted)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressScaleStyle(scale: 0.985))
                    }
                }

                if library.playlists.isEmpty && library.saved.isEmpty {
                    Text("Crée une playlist avec + ou suis des artistes et albums pour les retrouver ici.")
                        .font(.system(size: 14))
                        .foregroundColor(p.textMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 32)
                        .padding(.top, 24)
                }
            }
            .padding(.bottom, player.current != nil ? 142 : 84)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ZSBackgroundView())
        .toolbar(.hidden, for: .navigationBar)
        .alert("Nouvelle playlist", isPresented: $showNewPlaylist) {
            TextField("Nom de la playlist", text: $newPlaylistName)
            Button("Annuler", role: .cancel) {}
            Button("Créer") {
                let pl = library.createPlaylist(title: newPlaylistName)
                player.showToast("Playlist « \(pl.title) » créée")
                nav.push(.localPlaylist(id: pl.id))
            }
        }
    }

    private func smartRow(title: String, sub: String, icon: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        let p = theme.palette
        return Button(action: action) {
            HStack(spacing: 12) {
                ZSCategoryTile(icon: icon, accentTint: tint, size: 52, cornerRadius: 10, iconSize: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(p.textPrimary)
                    Text(sub)
                        .font(.system(size: 13))
                        .foregroundColor(p.textMuted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(p.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(scale: 0.985))
    }

    @ViewBuilder
    private func playlistThumb(_ pl: LocalPlaylist, p: ZSPalette) -> some View {
        if pl.tracks.count >= 4 {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    CachedAsyncImage(urlString: sizedThumb(pl.tracks[0].thumbnail, px: 100), cornerRadius: 0)
                    CachedAsyncImage(urlString: sizedThumb(pl.tracks[1].thumbnail, px: 100), cornerRadius: 0)
                }
                HStack(spacing: 0) {
                    CachedAsyncImage(urlString: sizedThumb(pl.tracks[2].thumbnail, px: 100), cornerRadius: 0)
                    CachedAsyncImage(urlString: sizedThumb(pl.tracks[3].thumbnail, px: 100), cornerRadius: 0)
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else if let first = pl.tracks.first {
            CachedAsyncImage(urlString: sizedThumb(first.thumbnail, px: 140), cornerRadius: 8)
                .frame(width: 52, height: 52)
        } else {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(p.cardFill)
                .frame(width: 52, height: 52)
                .overlay(Image(systemName: "music.note.list").foregroundColor(p.accentLight))
        }
    }
}

// MARK: - Settings View (Theme Switcher + Audio Quality + Playback + Storage + Version)

private struct ShareURLItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct SettingsView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var offline: OfflineStore
    @EnvironmentObject private var nav: NavigationCoordinator

    @State private var cacheBytes: Int = 0
    @State private var audioCacheBytes: Int64 = 0
    @State private var audioCacheCapMB: Int = ZsoundAudioDiskCache.currentMaxSizeMB()
    @State private var confirmClearHistory = false
    @State private var confirmClearSearches = false
    @State private var confirmRestoreBackup = false
    @State private var confirmDeleteAllOffline = false
    @State private var exportShareItem: ShareURLItem? = nil
    @State private var showBackupImporter = false
#if !TESTFLIGHT
    @State private var updateStatus: String = "Vérification…"
    @State private var latestRemoteVersion: String? = nil
    @State private var latestRemoteBuild: String? = nil
    @State private var latestDownloadURL: String? = nil
    @State private var otaManifestURL: String? = nil
    @State private var isCheckingUpdate = false
    @State private var updateAvailable = false

    private let sourceURLString = "https://raw.githubusercontent.com/2dekur/zsmobile/main/source.json"
#endif

    private var appVersion: String {
        if let display = Bundle.main.infoDictionary?["ZsoundDisplayVersion"] as? String, !display.isEmpty {
            return display
        }
        return (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.1"
    }

    private var appBuild: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }

    private var cacheFormatted: String {
        let mb = Double(cacheBytes) / (1024.0 * 1024.0)
        return String(format: "%.1f Mo", mb)
    }

    var body: some View {
        let p = theme.palette
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Réglages")
                    .font(.system(size: 31, weight: .heavy))
                    .foregroundColor(p.textPrimary)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                    // 1. Apparence (Zsound Bleu vs Noir pur OLED)
                    settingsGroup(title: "Apparence", p: p) {
                        HStack(spacing: 12) {
                            themePreviewCard(.zsound, p: p)
                            themePreviewCard(.oled, p: p)
                        }
                        .padding(14)

                        Divider().background(p.edge)

                        Toggle(isOn: $theme.dynamicGlow) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Lueur dynamique")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Text("Reflet subtil de la pochette dans le lecteur")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                        }
                        .tint(p.accent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        Toggle(isOn: $theme.hapticsEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Retours haptiques")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Text("Vibrations légères sur les contrôles")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                        }
                        .tint(p.accent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }

                    // 2. Qualité audio (Spotify-style)
                    settingsGroup(title: "Qualité audio", p: p) {
                        qualitySelector(
                            title: "Streaming en Wi-Fi",
                            selection: $library.wifiQuality,
                            p: p
                        )

                        Divider().background(p.edge)

                        qualitySelector(
                            title: "Streaming sur données mobiles",
                            selection: $library.cellularQuality,
                            p: p
                        )

                        Divider().background(p.edge)

                        Toggle(isOn: $library.normalizeVolume) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Normaliser le volume")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Text("Équilibre le niveau sonore (désactivé automatiquement en ZS Quality)")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                        }
                        .tint(p.accent)
                        .onChange(of: library.normalizeVolume) { _ in
                            player.applyLoudnessNormalization()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        Button {
                            Haptics.light()
                            nav.activeSheet = .equalizer
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Égaliseur 6 bandes & Bass Boost")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Text(library.eqEnabled
                                         ? "\(library.eqPreset.title)\(library.bassBoostDb > 0 ? String(format: " · Bass +%.1f dB", library.bassBoostDb) : "")"
                                         : "Désactivé")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(library.eqEnabled ? p.accentLight : p.textMuted)
                                }
                                Spacer()
                                Image(systemName: "slider.vertical.3")
                                    .foregroundColor(library.eqEnabled ? p.accentLight : p.textMuted)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }

                        Divider().background(p.edge)

                        Toggle(isOn: $library.monoAudio) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Audio Mono")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Text("Combine les canaux gauche et droite")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                        }
                        .tint(p.accent)
                        .onChange(of: library.monoAudio) { _ in player.syncDSP() }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        Toggle(isOn: $library.dataSaver) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Économiseur de données")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Text("Qualité éco en 4G/5G et pas de préchargement cellulaire")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                        }
                        .tint(p.accent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        // Live Stream Telemetry
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(p.accentLight)
                                Text("Flux en cours")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(p.textSecondary)
                                Spacer()
                                Text(player.networkLabel)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(p.accentLight)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(p.accent.opacity(0.20))
                                    .clipShape(Capsule())
                            }
                            if let meta = player.streamMeta {
                                Text(meta.summaryLine)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(p.accentLight)
                                HStack(spacing: 12) {
                                    Text("itag \(meta.itag)")
                                    if let db = meta.loudnessDb {
                                        Text(String(format: "Loudness %.1f dB", db))
                                    }
                                }
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundColor(p.textMuted)
                            } else {
                                Text("Aucune lecture en cours")
                                    .font(.system(size: 13))
                                    .foregroundColor(p.textMuted)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }

                    // 3. Algorithme ZS (porté de Zsound PC)
                    settingsGroup(title: "Algorithme ZS", p: p) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Style de recommandations")
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundColor(p.textPrimary)
                            ForEach(AlgoMode.allCases) { m in
                                let isOn = library.algoMode == m
                                Button {
                                    Haptics.selection()
                                    library.algoMode = m
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: isOn ? "largecircle.fill.circle" : "circle")
                                            .font(.system(size: 16))
                                            .foregroundColor(isOn ? p.accentLight : p.textMuted)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(m.title)
                                                .font(.system(size: 14.5, weight: isOn ? .bold : .medium))
                                                .foregroundColor(isOn ? p.textPrimary : p.textSecondary)
                                            Text(m.description)
                                                .font(.system(size: 11.5))
                                                .foregroundColor(p.textMuted)
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(isOn ? p.accent.opacity(0.18) : Color.white.opacity(0.03))
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                }
                                .buttonStyle(PressScaleStyle(scale: 0.98))
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        Toggle(isOn: $library.smartShuffle) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Smart Shuffle")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Text("Intercale 1 découverte ZS tous les 4 titres en lecture aléatoire")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                        }
                        .tint(p.accent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if !library.skippedTracks.isEmpty {
                            Divider().background(p.edge)
                            Button {
                                library.resetSkips()
                                player.showToast("Préférences de skip réinitialisées")
                            } label: {
                                HStack {
                                    Text("Réinitialiser les skips appris (\(library.skippedTracks.count))")
                                        .font(.system(size: 14.5, weight: .medium))
                                        .foregroundColor(p.accentLight)
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                            }
                        }

                        if !library.dislikedTrackIds.isEmpty {
                            Divider().background(p.edge)
                            Button {
                                library.clearDisliked()
                                player.showToast("Titres masqués réautorisés")
                            } label: {
                                HStack {
                                    Text("Réautoriser les titres masqués (\(library.dislikedTrackIds.count))")
                                        .font(.system(size: 14.5, weight: .medium))
                                        .foregroundColor(p.accentLight)
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                            }
                        }

                        tasteAffinityBlock(p: p)
                    }

                    // 4. Lecture & Minuteur
                    settingsGroup(title: "Lecture", p: p) {
                        Toggle(isOn: $library.autoplay) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Lecture automatique")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Text("Enchaîne avec une radio de titres proches en fin de file")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                        }
                        .tint(p.accent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        Toggle(isOn: $library.preloadNext) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Préchargement intelligent")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Text("Prépare le titre suivant à 70 % pour zéro coupure écran verrouillé")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                        }
                        .tint(p.accent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Lecture en fondu (Crossfade)")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Spacer()
                                Text(library.crossfadeSeconds > 0 ? "\(Int(library.crossfadeSeconds)) s" : "Désactivé")
                                    .font(.system(size: 13, weight: .bold).monospacedDigit())
                                    .foregroundColor(library.crossfadeSeconds > 0 ? p.accentLight : p.textMuted)
                            }
                            Slider(value: $library.crossfadeSeconds, in: 0...12, step: 1)
                                .tint(p.accent)
                                .onChange(of: library.crossfadeSeconds) { _ in
                                    player.onCrossfadeSettingChanged()
                                }
                            Text("Enchaîne les morceaux sans blanc avec une transition fluide à puissance égale")
                                .font(.system(size: 12))
                                .foregroundColor(p.textMuted)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Vitesse de lecture")
                                .font(.system(size: 15.5, weight: .medium))
                                .foregroundColor(p.textPrimary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach([0.75, 0.85, 1.0, 1.15, 1.25, 1.5], id: \.self) { spd in
                                        let on = abs(library.playbackSpeed - spd) < 0.01
                                        Button {
                                            Haptics.selection()
                                            library.playbackSpeed = spd
                                            player.applyPlaybackSpeed()
                                        } label: {
                                            Text(spd == 1.0 ? "1×" : String(format: "%.2g×", spd))
                                                .font(.system(size: 13, weight: .bold).monospacedDigit())
                                                .foregroundColor(on ? .white : p.textSecondary)
                                                .padding(.horizontal, 12)
                                                .frame(height: 30)
                                                .background(on ? p.accent : Color.white.opacity(0.06))
                                                .clipShape(Capsule())
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        Toggle(isOn: $library.keepScreenAwakeLyrics) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Garder l'écran allumé (Paroles)")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Text("Empêche l'écran de se verrouiller quand les paroles sont affichées")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                        }
                        .tint(p.accent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        Button {
                            Haptics.light()
                            nav.activeSheet = .sleepTimer
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Minuteur de veille")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Text(player.sleepAtEndOfTrack ? "Arrêt à la fin du titre" : (player.sleepRemainingText ?? "Désactivé"))
                                        .font(.system(size: 12.5))
                                        .foregroundColor(player.sleepTimerEnd != nil || player.sleepAtEndOfTrack ? p.accentLight : p.textMuted)
                                }
                                Spacer()
                                Image(systemName: "moon.zzz.fill")
                                    .foregroundColor(p.accentLight)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                    }

                    // 5. Stockage / Hors-ligne
                    settingsGroup(title: "Stockage / Hors-ligne", p: p) {
                        Toggle(isOn: $library.offlineMode) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Mode hors-ligne")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Text("Bloque le streaming réseau et n'affiche que les titres téléchargés")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                        }
                        .tint(p.accent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        offlineQualitySelector(p: p)

                        Divider().background(p.edge)

                        Button {
                            nav.tab = .library
                            nav.libraryPath = NavigationPath()
                            nav.libraryPath.append(NavigationRoute.downloads)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Espace hors-ligne utilisé")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Text("\(formatStorageBytes(offline.totalBytes)) · \(pluralFR(offline.entries.count, "titre"))")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundColor(p.accentLight)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(p.textMuted)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }

                        if !offline.entries.isEmpty {
                            Divider().background(p.edge)
                            Button {
                                confirmDeleteAllOffline = true
                            } label: {
                                HStack {
                                    Text("Supprimer tous les téléchargements")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(Color.red.opacity(0.9))
                                    Spacer()
                                    Image(systemName: "trash.fill")
                                        .foregroundColor(Color.red.opacity(0.8))
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                        }
                    }

                    // 6. Stockage & Données
                    settingsGroup(title: "Stockage & Données", p: p) {
                        Button {
                            nav.activeSheet = .playlistImport
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Importer une playlist")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Text("Lien public Spotify, Apple Music, Deezer ou fichier CSV/M3U/JSON")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(p.textMuted)
                                }
                                Spacer()
                                Image(systemName: "square.and.arrow.down")
                                    .foregroundColor(p.accentLight)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }

                        Divider().background(p.edge)

                        Button {
                            if let url = try? PlaylistExporter.exportJSON(playlists: library.playlists, likes: library.likes) {
                                Haptics.success()
                                exportShareItem = ShareURLItem(url: url)
                            } else {
                                player.showToast("Erreur lors de l'export JSON")
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Exporter mes playlists (.json)")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Text("Compatible Windows, iOS et Android")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(p.textMuted)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.doc")
                                    .foregroundColor(p.accentLight)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }

                        Divider().background(p.edge)

                        Button {
                            if let url = try? PlaylistExporter.exportM3U(playlists: library.playlists, likes: library.likes) {
                                Haptics.success()
                                exportShareItem = ShareURLItem(url: url)
                            } else {
                                player.showToast("Erreur lors de l'export M3U")
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Exporter mes playlists (.m3u)")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Text("Format universel M3U / M3U8")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(p.textMuted)
                                }
                                Spacer()
                                Image(systemName: "music.note.list")
                                    .foregroundColor(p.accentLight)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }

                        Divider().background(p.edge)

                        Toggle(isOn: $library.fridayRadarNotifications) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Radar du vendredi (notification locale)")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(p.textPrimary)
                                Text("Rappel chaque vendredi à 09h00 pour les sorties de tes artistes suivis")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(p.textMuted)
                            }
                        }
                        .tint(p.accent)
                        .onChange(of: library.fridayRadarNotifications) { enabled in
                            Task {
                                let ok = await FridayRadarNotifications.sync(enabled: enabled)
                                if enabled && !ok {
                                    library.fridayRadarNotifications = false
                                    player.showToast("Autorise les notifications dans Réglages iOS")
                                } else {
                                    player.showToast(enabled ? "Notification du vendredi activée" : "Notification désactivée")
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        // Cloud / Keychain automatic sync status
                        HStack(spacing: 10) {
                            Image(systemName: "icloud.and.arrow.up")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(p.accentLight)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sauvegarde automatique (Keychain / iCloud)")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(p.textPrimary)
                                if let dt = library.lastCloudBackupAt {
                                    Text("Dernière sync : \(dt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.system(size: 12))
                                        .foregroundColor(p.accentLight)
                                } else {
                                    Text("Active · survit à la réinstallation (hors fichiers audio)")
                                        .font(.system(size: 12))
                                        .foregroundColor(p.textMuted)
                                }
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if !library.pendingRedownloadTracks.isEmpty {
                            Divider().background(p.edge)
                            Button {
                                Haptics.light()
                                let pending = library.pendingRedownloadTracks
                                offline.downloadBatch(pending, quality: library.downloadQuality) { msg in
                                    player.showToast(msg)
                                }
                                library.clearPendingRedownloads()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Retélécharger mes \(pluralFR(library.pendingRedownloadTracks.count, "titre")) hors-ligne")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(p.accentLight)
                                        Text("Restaurés depuis ta dernière sauvegarde")
                                            .font(.system(size: 12))
                                            .foregroundColor(p.textMuted)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.down.circle.fill")
                                        .foregroundColor(p.accentLight)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                        }

                        Divider().background(p.edge)

                        Button {
                            do {
                                let url = try CloudBackupStore.exportBackupFile(library.buildPortableBackup(manifestOverride: offline.tracks))
                                Haptics.success()
                                exportShareItem = ShareURLItem(url: url)
                            } catch {
                                player.showToast("Erreur lors de l'export .zsound")
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Exporter une sauvegarde (.zsound)")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Text("Likes, playlists, EQ, réglages & liste hors-ligne (iOS ↔ Android)")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(p.textMuted)
                                }
                                Spacer()
                                Image(systemName: "externaldrive.badge.plus")
                                    .foregroundColor(p.accentLight)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }

                        Divider().background(p.edge)

                        Button {
                            showBackupImporter = true
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Importer une sauvegarde (.zsound / .json)")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Text("Restaure depuis un fichier exporté (iOS ou Android)")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(p.textMuted)
                                }
                                Spacer()
                                Image(systemName: "externaldrive.badge.checkmark")
                                    .foregroundColor(p.accentLight)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }

                        Divider().background(p.edge)

                        Button {
                            if let json = library.exportBackupJSON() {
                                UIPasteboard.general.string = json
                                Haptics.success()
                                player.showToast("Sauvegarde copiée dans le presse-papiers")
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Sauvegarder ma bibliothèque (JSON)")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Text("Copie tes likes, playlists et historique avant une réinstall")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(p.textMuted)
                                }
                                Spacer()
                                Image(systemName: "square.and.arrow.up.on.square")
                                    .foregroundColor(p.accentLight)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }

                        Divider().background(p.edge)

                        Button {
                            confirmRestoreBackup = true
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Restaurer une sauvegarde")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Text("Fusionne le JSON copié dans le presse-papiers")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(p.textMuted)
                                }
                                Spacer()
                                Image(systemName: "arrow.down.doc")
                                    .foregroundColor(p.accentLight)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }

                        Divider().background(p.edge)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Cache audio instantané")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Text("Utilisé : \(formatStorageBytes(audioCacheBytes)) · Lectures instantanées")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(p.textMuted)
                                }
                                Spacer()
                            }
                            Picker("Taille max du cache audio", selection: $audioCacheCapMB) {
                                Text("250 Mo").tag(250)
                                Text("500 Mo").tag(500)
                                Text("1 Go").tag(1024)
                            }
                            .pickerStyle(.segmented)
                            .onChange(of: audioCacheCapMB) { newCap in
                                Task {
                                    await ZsoundAudioDiskCache.shared.setMaxSizeMB(newCap)
                                    audioCacheBytes = await ZsoundAudioDiskCache.shared.totalUsageBytes()
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().background(p.edge)

                        Button {
                            Task {
                                await ImageLoader.shared.clear()
                                await YouTube.clearCache()
                                player.clearStreamCache()
                                await ZsoundAudioDiskCache.shared.clearAll()
                                cacheBytes = await ImageLoader.shared.diskUsageBytes()
                                audioCacheBytes = await ZsoundAudioDiskCache.shared.totalUsageBytes()
                                player.showToast("Cache vidé")
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Vider le cache (pochettes & flux)")
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(p.textPrimary)
                                    Text("Espace utilisé : \(cacheFormatted)")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(p.textMuted)
                                }
                                Spacer()
                                Image(systemName: "trash")
                                    .foregroundColor(p.textMuted)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }

                        Divider().background(p.edge)

                        Button {
                            confirmClearHistory = true
                        } label: {
                            HStack {
                                Text("Effacer l'historique d'écoute")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(Color.red.opacity(0.9))
                                Spacer()
                                Image(systemName: "clock.arrow.circlepath")
                                    .foregroundColor(Color.red.opacity(0.8))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }

                        Divider().background(p.edge)

                        Button {
                            confirmClearSearches = true
                        } label: {
                            HStack {
                                Text("Effacer les recherches récentes")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundColor(Color.red.opacity(0.9))
                                Spacer()
                                Image(systemName: "magnifyingglass")
                                    .foregroundColor(Color.red.opacity(0.8))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                    }

#if !TESTFLIGHT
                    // 5. Mises à jour automatiques (AltStore)
                    updatesGroup(p: p)
#endif

                    // 6. À propos & Version
                    settingsGroup(title: "À propos", p: p) {
                        HStack(spacing: 14) {
                            ZsoundLogoMark(size: 46)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Zsound iOS")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundColor(p.textPrimary)
#if TESTFLIGHT
                                Text("Version \(appVersion) (build \(appBuild))")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(p.accentLight)
                                Text("Audio & Paroles ZS")
                                    .font(.system(size: 12))
                                    .foregroundColor(p.textMuted)
#else
                                Text("Version \(appVersion) (build \(appBuild))")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(p.accentLight)
                                Text("Audio & Paroles ZS")
                                    .font(.system(size: 12))
                                    .foregroundColor(p.textMuted)
#endif
                            }
                            Spacer()
                        }
                        .padding(16)
                    }
                }
                .padding(.bottom, player.current != nil ? 142 : 84)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ZSBackgroundView())
            .toolbar(.hidden, for: .navigationBar)
        .task {
            cacheBytes = await ImageLoader.shared.diskUsageBytes()
            audioCacheBytes = await ZsoundAudioDiskCache.shared.totalUsageBytes()
            audioCacheCapMB = ZsoundAudioDiskCache.currentMaxSizeMB()
#if !TESTFLIGHT
            await checkForUpdates()
#endif
        }
        .alert("Effacer l'historique d'écoute ?", isPresented: $confirmClearHistory) {
            Button("Annuler", role: .cancel) {}
            Button("Effacer", role: .destructive) {
                library.clearHistory()
                player.showToast("Historique effacé")
            }
        }
        .alert("Effacer les recherches récentes ?", isPresented: $confirmClearSearches) {
            Button("Annuler", role: .cancel) {}
            Button("Effacer", role: .destructive) {
                library.clearSearches()
                player.showToast("Recherches effacées")
            }
        }
        .alert("Restaurer depuis le presse-papiers ?", isPresented: $confirmRestoreBackup) {
            Button("Annuler", role: .cancel) {}
            Button("Restaurer") {
                if let text = UIPasteboard.general.string,
                   let res = library.importBackupJSON(text) {
                    Haptics.success()
                    player.showToast("Restauré : +\(res.likes) likes, +\(res.playlists) playlists")
                } else {
                    player.showToast("Aucune sauvegarde Zsound valide dans le presse-papiers")
                }
            }
        }
        .alert("Tout supprimer ?", isPresented: $confirmDeleteAllOffline) {
            Button("Annuler", role: .cancel) {}
            Button("Tout supprimer", role: .destructive) {
                offline.deleteAll()
                player.showToast("Tous les téléchargements ont été supprimés")
            }
        } message: {
            Text("\(pluralFR(offline.entries.count, "titre")) hors-ligne (\(formatStorageBytes(offline.totalBytes))) seront supprimés de l'appareil.")
        }
        .sheet(item: $exportShareItem) { item in
            ShareFileSheet(url: item.url)
        }
        .fileImporter(
            isPresented: $showBackupImporter,
            allowedContentTypes: [.json, .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url),
                      let res = library.importPortableBackup(data, existingOfflineIds: Set(offline.entries.map(\.id)))
                else {
                    player.showToast("Fichier de sauvegarde invalide")
                    return
                }
                player.syncDSP()
                Haptics.success()
                let extra = res.pendingDownloads > 0 ? " · \(res.pendingDownloads) à retélécharger" : ""
                player.showToast("Données restaurées (+\(res.likes) likes, +\(res.playlists) playlists\(extra))")
            case .failure:
                player.showToast("Import annulé")
            }
        }
    }

    private func settingsGroup<Content: View>(title: String, p: ZSPalette, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(p.textMuted)
                .padding(.horizontal, 20)
            VStack(spacing: 0) {
                content()
            }
            .background(p.cardFill)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(p.edge, lineWidth: 0.8))
            .padding(.horizontal, 16)
        }
    }

    private func themePreviewCard(_ candidate: AppTheme, p: ZSPalette) -> some View {
        let selected = theme.theme == candidate
        let previewPalette = ZSPalette.forTheme(candidate)
        return Button {
            Haptics.selection()
            withAnimation(.easeInOut(duration: 0.25)) {
                theme.theme = candidate
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(previewPalette.bg)
                        .frame(height: 62)
                        .overlay(
                            Group {
                                if !previewPalette.isOLED {
                                    RadialGradient(colors: [previewPalette.accent.opacity(0.35), .clear], center: .topLeading, startRadius: 2, endRadius: 70)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(selected ? p.accentLight : Color.white.opacity(0.12), lineWidth: selected ? 1.8 : 0.8)
                        )

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Circle().fill(previewPalette.accent).frame(width: 10, height: 10)
                            RoundedRectangle(cornerRadius: 2).fill(previewPalette.textPrimary.opacity(0.8)).frame(width: 36, height: 5)
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundColor(p.accentLight)
                            }
                        }
                        RoundedRectangle(cornerRadius: 4).fill(previewPalette.cardFillStrong).frame(height: 18)
                    }
                    .padding(10)
                }

                Text(candidate.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(p.textPrimary)
                Text(candidate.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundColor(p.textMuted)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PressScaleStyle())
    }

    private func offlineQualitySelector(p: ZSPalette) -> some View {
        let choices: [AudioQuality] = [.low, .normal, .zs]
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Qualité des téléchargements")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundColor(p.textPrimary)
                Spacer()
                Text(library.downloadQuality.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(p.accentLight)
            }
            VStack(spacing: 6) {
                ForEach(choices) { q in
                    let isOn = library.downloadQuality == q
                    Button {
                        Haptics.selection()
                        library.downloadQuality = q
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: q == .zs ? "sparkles" : (isOn ? "largecircle.fill.circle" : "circle"))
                                .font(.system(size: 16))
                                .foregroundColor(isOn ? p.accentLight : p.textMuted)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(q.title)
                                    .font(.system(size: 14.5, weight: isOn ? .bold : .medium))
                                    .foregroundColor(isOn ? p.textPrimary : p.textSecondary)
                                Text(q.spec)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(p.textMuted)
                            }
                            Spacer()
                            if isOn {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(p.accentLight)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(isOn ? p.accent.opacity(0.18) : Color.white.opacity(0.03))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(isOn ? p.accentLight.opacity(0.45) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(PressScaleStyle(scale: 0.98))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func qualitySelector(title: String, selection: Binding<AudioQuality>, p: ZSPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundColor(p.textPrimary)
                Spacer()
                Text(selection.wrappedValue.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(p.accentLight)
            }

            VStack(spacing: 6) {
                ForEach(AudioQuality.allCases) { q in
                    let isOn = selection.wrappedValue == q
                    Button {
                        Haptics.selection()
                        selection.wrappedValue = q
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: q == .zs ? "sparkles" : (isOn ? "largecircle.fill.circle" : "circle"))
                                .font(.system(size: 16))
                                .foregroundColor(isOn ? p.accentLight : p.textMuted)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(q.title)
                                    .font(.system(size: 14.5, weight: isOn ? .bold : .medium))
                                    .foregroundColor(isOn ? p.textPrimary : p.textSecondary)
                                Text(q.spec)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(p.textMuted)
                            }
                            Spacer()
                            if isOn {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(p.accentLight)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(isOn ? p.accent.opacity(0.18) : Color.white.opacity(0.03))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(isOn ? p.accentLight.opacity(0.45) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(PressScaleStyle(scale: 0.98))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func tasteAffinityBlock(p: ZSPalette) -> some View {
        let top = library.topArtistAffinities(limit: 4)
        if !top.isEmpty {
            Divider().background(p.edge)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Ton profil d'affinités")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(p.textSecondary)
                    Spacer()
                    Text("\(library.playLog.count) écoutes")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(p.textMuted)
                }
                ForEach(top) { stat in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(stat.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(p.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text("\(stat.scorePercent)%")
                                .font(.system(size: 12, weight: .bold).monospacedDigit())
                                .foregroundColor(p.accentLight)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.08))
                                Capsule()
                                    .fill(LinearGradient(colors: [p.accent, p.accentLight], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(6, geo.size.width * CGFloat(stat.scorePercent) / 100.0))
                            }
                        }
                        .frame(height: 5)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

#if !TESTFLIGHT
    private func updatesGroup(p: ZSPalette) -> some View {
        settingsGroup(title: "Mises à jour", p: p) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: updateAvailable ? "arrow.down.circle.fill" : "checkmark.seal.fill")
                        .font(.system(size: 20))
                        .foregroundColor(updateAvailable ? p.accentLight : .green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(updateAvailable ? "Mise à jour v\(latestRemoteVersion ?? "") disponible !" : "Statut des mises à jour")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundColor(p.textPrimary)
                        Text(updateStatus)
                            .font(.system(size: 12.5))
                            .foregroundColor(updateAvailable ? p.accentLight : p.textMuted)
                    }
                    Spacer()
                    Button {
                        Task { await checkForUpdates() }
                    } label: {
                        if isCheckingUpdate {
                            ProgressView().tint(p.accentLight)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(p.accentLight)
                                .frame(width: 34, height: 34)
                                .background(p.accent.opacity(0.16))
                                .clipShape(Circle())
                        }
                    }
                    .disabled(isCheckingUpdate)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if let ota = otaManifestURL, !ota.isEmpty {
                Divider().background(p.edge)
                Button {
                    installViaOTA(manifestURL: ota)
                } label: {
                    HStack {
                        Label(
                            updateAvailable ? "Installer v\(latestRemoteVersion ?? "") (Sans PC)" : "Réinstaller via OTA (Sans PC)",
                            systemImage: "icloud.and.arrow.down.fill"
                        )
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(updateAvailable ? .green : p.accentLight)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(p.textMuted)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
            }

            Divider().background(p.edge)

            Button {
                openSourceURL(scheme: "altstore://source?url=")
            } label: {
                HStack {
                    Label("Ajouter la source dans AltStore", systemImage: "square.and.arrow.down")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(p.textPrimary)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(p.textMuted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }

            Divider().background(p.edge)

            Button {
                UIPasteboard.general.string = sourceURLString
                Haptics.light()
                player.showToast("Lien source.json copié")
            } label: {
                HStack {
                    Label("Copier le lien source.json", systemImage: "doc.on.doc")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(p.textPrimary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }

            if updateAvailable, let dl = latestDownloadURL, let url = URL(string: dl) {
                Divider().background(p.edge)
                Link(destination: url) {
                    HStack {
                        Label("Télécharger Zsound.ipa v\(latestRemoteVersion ?? "")", systemImage: "arrow.down.doc.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.green)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(p.textMuted)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
        }
    }

    private func openSourceURL(scheme: String) {
        let encoded = sourceURLString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? sourceURLString
        if let url = URL(string: scheme + encoded) {
            UIApplication.shared.open(url)
        }
    }

    private func installViaOTA(manifestURL: String) {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let encoded = manifestURL.addingPercentEncoding(withAllowedCharacters: allowed) ?? manifestURL
        if let url = URL(string: "itms-services://?action=download-manifest&url=\(encoded)") {
            Haptics.medium()
            UIApplication.shared.open(url)
        }
    }

    private func checkForUpdates() async {
        guard let url = URL(string: sourceURLString) else { return }
        isCheckingUpdate = true
        defer { isCheckingUpdate = false }
        do {
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let apps = json["apps"] as? [[String: Any]],
                  let firstApp = apps.first,
                  let versions = firstApp["versions"] as? [[String: Any]],
                  let latest = versions.first,
                  let remoteVer = latest["version"] as? String
            else {
                updateStatus = "Format source.json invalide"
                return
            }
            let remoteBuild = latest["buildVersion"] as? String
            latestRemoteVersion = remoteVer
            latestRemoteBuild = remoteBuild
            latestDownloadURL = latest["downloadURL"] as? String
            otaManifestURL = (latest["otaManifestURL"] as? String) ?? (firstApp["otaManifestURL"] as? String)

            let newer = isVersion(remoteVer, remoteBuild: remoteBuild, newerThan: appVersion, localBuild: appBuild)
            updateAvailable = newer
            if newer {
                if otaManifestURL != nil {
                    updateStatus = "Mise à jour v\(remoteVer) prête à installer en 1 clic (Sans PC)"
                } else {
                    updateStatus = "Ouvre AltStore pour installer la v\(remoteVer) (actuelle : v\(appVersion))"
                }
            } else {
                updateStatus = "À jour · v\(appVersion) (build \(appBuild))"
            }
        } catch {
            updateStatus = "Impossible de vérifier (hors ligne ?)"
        }
    }

    private func isVersion(_ rVer: String, remoteBuild rBuild: String?, newerThan lVer: String, localBuild lBuild: String) -> Bool {
        let rParts = rVer.split(separator: ".").compactMap { Int($0) }
        let lParts = lVer.split(separator: ".").compactMap { Int($0) }
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let rv = i < rParts.count ? rParts[i] : 0
            let lv = i < lParts.count ? lParts[i] : 0
            if rv != lv { return rv > lv }
        }
        if let rb = Int(rBuild ?? ""), let lb = Int(lBuild) {
            return rb > lb
        }
        return false
    }
#endif
}

private struct LibraryDownloadsRow: View {
    let onTap: () -> Void
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var offline: OfflineStore

    var body: some View {
        let p = theme.palette
        Button(action: onTap) {
            HStack(spacing: 12) {
                ZSCategoryTile(icon: "arrow.down", accentTint: .white, size: 52, cornerRadius: 10, iconSize: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Téléchargements")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(p.textPrimary)
                    Text("\(pluralFR(offline.entries.count, "titre")) · \(formatStorageBytes(offline.totalBytes))")
                        .font(.system(size: 13))
                        .foregroundColor(p.textMuted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(p.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(scale: 0.985))
    }
}
