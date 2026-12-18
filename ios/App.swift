// Zsound iOS: application entry point, 4 persistent NavigationStacks, floating Liquid Glass chrome & toast banner.
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var offline: OfflineStore
    @EnvironmentObject private var nav: NavigationCoordinator

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                TabStacksHost()
                TopStatusBarScrim(topInset: max(geo.safeAreaInsets.top, 44), bgColor: theme.palette.bg)
                    .frame(maxHeight: .infinity, alignment: .top)
                FloatingDockOverlay()
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if library.offlineMode {
                    OfflineModeTopBanner(
                        count: offline.entries.count,
                        onOpenDownloads: {
                            nav.tab = .library
                            nav.libraryPath = NavigationPath()
                            nav.libraryPath.append(NavigationRoute.downloads)
                        },
                        onDisable: {
                            Haptics.light()
                            library.offlineMode = false
                        }
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.30, dampingFraction: 0.85), value: library.offlineMode)
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .modifier(ModalHostsModifier())
        }
    }
}

private struct TopStatusBarScrim: View {
    let topInset: CGFloat
    let bgColor: Color

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: bgColor, location: 0.0),
                .init(color: bgColor.opacity(0.95), location: 0.62),
                .init(color: bgColor.opacity(0.0), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: topInset + 14)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
    }
}

private struct OfflineModeTopBanner: View {
    let count: Int
    let onOpenDownloads: () -> Void
    let onDisable: () -> Void

    @EnvironmentObject private var theme: ThemeManager

    var body: some View {
        let p = theme.palette
        HStack(spacing: 10) {
            Button(action: onOpenDownloads) {
                HStack(spacing: 8) {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(p.accentLight)
                    Text("Mode hors-ligne actif · \(pluralFR(count, "titre"))")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(p.textPrimary)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button("Désactiver", action: onDisable)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(p.accentLight)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .zsGlassSurface(cornerRadius: 16, isCapsule: true, interactive: true, tint: p.accent.opacity(0.22), isElevated: true)
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }
}

private struct ModalHostsModifier: ViewModifier {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var offline: OfflineStore
    @EnvironmentObject private var radar: ReleaseRadarStore
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var nav: NavigationCoordinator

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $nav.fullPlayerPresented) {
                FullPlayerView()
                    .environmentObject(theme)
                    .environmentObject(library)
                    .environmentObject(offline)
                    .environmentObject(radar)
                    .environmentObject(player)
                    .environmentObject(player.clock)
                    .environmentObject(nav)
            }
            .sheet(item: Binding(
                get: { nav.fullPlayerPresented ? nil : nav.activeSheet },
                set: { if !nav.fullPlayerPresented { nav.activeSheet = $0 } }
            )) { sheet in
                SheetPresenter(sheet: sheet)
                    .environmentObject(theme)
                    .environmentObject(library)
                    .environmentObject(offline)
                    .environmentObject(radar)
                    .environmentObject(player)
                    .environmentObject(player.clock)
                    .environmentObject(nav)
            }
    }
}

private struct FloatingDockOverlay: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var player: PlayerEngine

    var body: some View {
        Group {
            // Soft bottom feather so scrolling artwork & content pass visibly behind the floating Liquid Glass dock
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: theme.palette.bg.opacity(0.18), location: 0.55),
                    .init(color: theme.palette.bg.opacity(0.48), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: player.current != nil ? 128 : 84)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)

            // Floating Mini Player + Instagram-style Liquid Glass Tab Bar
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 8) {
                    floatingDockStack
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 2)
                .animation(.spring(response: 0.34, dampingFraction: 0.84), value: player.current != nil)
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: player.toastMessage)
            } else {
                floatingDockStack
                    .padding(.horizontal, 16)
                    .padding(.bottom, 2)
                    .animation(.spring(response: 0.34, dampingFraction: 0.84), value: player.current != nil)
                    .animation(.spring(response: 0.28, dampingFraction: 0.84), value: player.toastMessage)
            }
            #else
            floatingDockStack
                .padding(.horizontal, 16)
                .padding(.bottom, 2)
                .animation(.spring(response: 0.34, dampingFraction: 0.84), value: player.current != nil)
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: player.toastMessage)
            #endif
        }
    }

    @ViewBuilder
    private var floatingDockStack: some View {
        VStack(spacing: 8) {
            if let toast = player.toastMessage {
                ToastBanner(text: toast)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let cur = player.current {
                MiniPlayerBar(track: cur)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            FloatingLiquidTabBar()
        }
    }
}

private struct TabStacksHost: View {
    @EnvironmentObject private var nav: NavigationCoordinator

    var body: some View {
        // 4 persistent tab stacks so scroll position and sub-pages stay alive across tab switches.
        ZStack {
            tabStack(path: $nav.homePath, tab: .home) { HomeView() }
            tabStack(path: $nav.searchPath, tab: .search) { SearchView() }
            tabStack(path: $nav.libraryPath, tab: .library) { LibraryView() }
            tabStack(path: $nav.settingsPath, tab: .settings) { SettingsView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tabStack<Content: View>(
        path: Binding<NavigationPath>,
        tab: AppTab,
        @ViewBuilder root: () -> Content
    ) -> some View {
        let isActive = nav.tab == tab
        return NavigationStack(path: path) {
            root()
                .navigationDestination(for: NavigationRoute.self) { route in
                    routeDestination(route)
                }
        }
        .opacity(isActive ? 1 : 0)
        .allowsHitTesting(isActive)
        .accessibilityHidden(!isActive)
        .zIndex(isActive ? 1 : 0)
    }

    @ViewBuilder
    private func routeDestination(_ route: NavigationRoute) -> some View {
        switch route {
        case .collection(let col):
            CollectionDetailView(item: col)
        case .artist(let id, let name):
            ArtistDetailView(id: id, name: name)
        case .mood(let mood):
            MoodDetailView(mood: mood)
        case .localPlaylist(let id):
            LocalCollectionView(mode: .playlist(id: id))
        case .liked:
            LocalCollectionView(mode: .liked)
        case .recents:
            LocalCollectionView(mode: .recents)
        case .onRepeat:
            LocalCollectionView(mode: .onRepeat)
        case .momentMix:
            LocalCollectionView(mode: .momentMix)
        case .forgotten:
            LocalCollectionView(mode: .forgotten)
        case .discoverWeekly:
            LocalCollectionView(mode: .discoverWeekly)
        case .zsMix(let mix):
            LocalCollectionView(mode: .zsMix(mix))
        case .downloads:
            LocalCollectionView(mode: .downloads)
        case .releaseRadar:
            ReleaseRadarDetailView()
        }
    }
}

private struct ToastBanner: View {
    let text: String
    @EnvironmentObject private var theme: ThemeManager

    var body: some View {
        Text(text)
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundColor(theme.palette.textPrimary)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .zsGlassSurface(cornerRadius: 16, isCapsule: true, interactive: false, isElevated: true)
    }
}

@main
struct ZsoundApp: App {
    @StateObject private var theme: ThemeManager
    @StateObject private var library: LibraryStore
    @StateObject private var offline: OfflineStore
    @StateObject private var radar: ReleaseRadarStore
    @StateObject private var player: PlayerEngine
    @StateObject private var nav: NavigationCoordinator

    init() {
        let tm = ThemeManager()
        let lib = LibraryStore()
        let off = OfflineStore()
        lib.attachManifestProvider { [weak off] in off?.tracks ?? [] }
        let rad = ReleaseRadarStore()
        let eng = PlayerEngine(library: lib, offline: off)
        let coord = NavigationCoordinator()
        _theme = StateObject(wrappedValue: tm)
        _library = StateObject(wrappedValue: lib)
        _offline = StateObject(wrappedValue: off)
        _radar = StateObject(wrappedValue: rad)
        _player = StateObject(wrappedValue: eng)
        _nav = StateObject(wrappedValue: coord)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(theme)
                .environmentObject(library)
                .environmentObject(offline)
                .environmentObject(radar)
                .environmentObject(player)
                .environmentObject(player.clock)
                .environmentObject(nav)
                .tint(theme.palette.accentLight)
                .preferredColorScheme(.dark)
                .onAppear {
                    if library.restoredToastPending {
                        library.restoredToastPending = false
                        if let raw = UserDefaults.standard.string(forKey: "zs.theme"),
                           let t = AppTheme(rawValue: raw) {
                            theme.theme = t
                        }
                        player.syncDSP()
                        player.showToast("Données restaurées")
                    }
                }
                .onChange(of: offline.entries.count) { _ in
                    library.syncDownloadedManifest(offline.tracks)
                }
        }
    }
}
