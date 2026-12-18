// Zsound iOS: visual design system (Zsound Bleu & Noir pur OLED), Liquid Glass surfaces, image cache, haptics.
import SwiftUI
import UIKit

struct ZSPalette: Equatable {
    static func == (lhs: ZSPalette, rhs: ZSPalette) -> Bool { lhs.theme == rhs.theme }
    let theme: AppTheme
    let bg: Color
    let surface: Color
    let cardFill: Color
    let cardFillStrong: Color
    let accent: Color
    let accentLight: Color
    let violet: Color
    let textPrimary: Color
    let textSecondary: Color
    let textMuted: Color
    let edge: Color
    let glassTint: Color
    let glowTopLeft: Color
    let glowTopRight: Color

    var isOLED: Bool { theme == .oled }

    static func forTheme(_ theme: AppTheme) -> ZSPalette {
        switch theme {
        case .zsound:
            return ZSPalette(
                theme: .zsound,
                bg: Color(red: 0.024, green: 0.043, blue: 0.098),          // #060B19
                surface: Color(red: 0.051, green: 0.078, blue: 0.149),     // #0D1426
                cardFill: Color.white.opacity(0.065),
                cardFillStrong: Color.white.opacity(0.11),
                accent: Color(red: 0.165, green: 0.357, blue: 0.941),      // #2A5BF0
                accentLight: Color(red: 0.561, green: 0.690, blue: 1.000), // #8FB0FF
                violet: Color(red: 0.478, green: 0.361, blue: 1.000),      // #7A5CFF
                textPrimary: Color(hex: "F5F5F7"),
                textSecondary: Color(red: 0.843, green: 0.871, blue: 0.925),
                textMuted: Color(hex: "A1A1AA"),
                edge: Color.white.opacity(0.08),
                glassTint: Color(red: 0.040, green: 0.068, blue: 0.160).opacity(0.84),
                glowTopLeft: Color(red: 0.165, green: 0.357, blue: 0.941).opacity(0.22),
                glowTopRight: Color(red: 0.478, green: 0.361, blue: 1.000).opacity(0.12)
            )
        case .oled:
            return ZSPalette(
                theme: .oled,
                bg: .black,                                                // #000000 pure pixels off
                surface: Color(hex: "0D0D10"),                             // #0D0D10
                cardFill: Color(hex: "121215"),                            // #121215
                cardFillStrong: Color(hex: "18181D"),                      // #18181D
                accent: Color(red: 0.165, green: 0.357, blue: 0.941),      // #2A5BF0
                accentLight: Color(red: 0.561, green: 0.690, blue: 1.000), // #8FB0FF
                violet: Color(red: 0.478, green: 0.361, blue: 1.000),
                textPrimary: Color(hex: "F5F5F7"),
                textSecondary: Color(hex: "D4D4D8"),
                textMuted: Color(hex: "8E8E93"),
                edge: Color.white.opacity(0.065),
                glassTint: Color.black.opacity(0.86),
                glowTopLeft: .clear,
                glowTopRight: .clear
            )
        }
    }
}

private struct ThemePrefsSnapshot: Codable {
    var theme: String
    var dynamicGlow: Bool
    var hapticsEnabled: Bool
}

@MainActor
final class ThemeManager: ObservableObject {
    private static let themeSnapshotKey = "zs.theme.v1"

    @Published var theme: AppTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "zs.theme"); persistThemeSnapshot() }
    }
    @Published var dynamicGlow: Bool {
        didSet { UserDefaults.standard.set(dynamicGlow, forKey: "zs.dynamicGlow"); persistThemeSnapshot() }
    }
    @Published var hapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(hapticsEnabled, forKey: "zs.haptics"); persistThemeSnapshot() }
    }

    private var isBootstrapping = true

    var palette: ZSPalette { ZSPalette.forTheme(theme) }

    init() {
        let snap: ThemePrefsSnapshot? = {
            guard let data = UserDefaults.standard.data(forKey: Self.themeSnapshotKey) else { return nil }
            return try? JSONDecoder().decode(ThemePrefsSnapshot.self, from: data)
        }()
        let raw = UserDefaults.standard.string(forKey: "zs.theme") ?? snap?.theme ?? AppTheme.zsound.rawValue
        self.theme = AppTheme(rawValue: raw) ?? .zsound
        self.dynamicGlow = UserDefaults.standard.object(forKey: "zs.dynamicGlow") as? Bool ?? snap?.dynamicGlow ?? true
        self.hapticsEnabled = UserDefaults.standard.object(forKey: "zs.haptics") as? Bool ?? snap?.hapticsEnabled ?? true
        self.isBootstrapping = false
        persistThemeSnapshot()
    }

    private func persistThemeSnapshot() {
        guard !isBootstrapping else { return }
        let snap = ThemePrefsSnapshot(theme: theme.rawValue, dynamicGlow: dynamicGlow, hapticsEnabled: hapticsEnabled)
        if let data = try? JSONEncoder().encode(snap) {
            UserDefaults.standard.set(data, forKey: Self.themeSnapshotKey)
        }
    }
}

// MARK: - Haptics

enum Haptics {
    private static var enabled: Bool {
        UserDefaults.standard.object(forKey: "zs.haptics") as? Bool ?? true
    }

    @MainActor private static let lightGen: UIImpactFeedbackGenerator = {
        let g = UIImpactFeedbackGenerator(style: .light)
        g.prepare()
        return g
    }()
    @MainActor private static let mediumGen: UIImpactFeedbackGenerator = {
        let g = UIImpactFeedbackGenerator(style: .medium)
        g.prepare()
        return g
    }()
    @MainActor private static let selectionGen: UISelectionFeedbackGenerator = {
        let g = UISelectionFeedbackGenerator()
        g.prepare()
        return g
    }()
    @MainActor private static let notifGen: UINotificationFeedbackGenerator = {
        let g = UINotificationFeedbackGenerator()
        g.prepare()
        return g
    }()

    @MainActor static func light() {
        guard enabled else { return }
        lightGen.impactOccurred()
        lightGen.prepare()
    }

    @MainActor static func medium() {
        guard enabled else { return }
        mediumGen.impactOccurred()
        mediumGen.prepare()
    }

    @MainActor static func selection() {
        guard enabled else { return }
        selectionGen.selectionChanged()
        selectionGen.prepare()
    }

    @MainActor static func success() {
        guard enabled else { return }
        notifGen.notificationOccurred(.success)
        notifGen.prepare()
    }
}

// MARK: - Colors

extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let r, g, b: UInt64
        switch clean.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xff, (int >> 8) & 0xff, int & 0xff)
        default:
            (r, g, b) = (42, 91, 240)
        }
        self.init(red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0)
    }
}

// MARK: - Background & Liquid Glass

struct ZSBackgroundView: View {
    @EnvironmentObject private var theme: ThemeManager

    var body: some View {
        let p = theme.palette
        ZStack {
            p.bg
            if !p.isOLED {
                RadialGradient(
                    colors: [p.glowTopLeft, .clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 380
                )
                RadialGradient(
                    colors: [p.glowTopRight, .clear],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: 320
                )
            }
        }
        .drawingGroup()
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct LiquidGlassSurface: View {
    @EnvironmentObject private var theme: ThemeManager
    var cornerRadius: CGFloat = 28
    var isElevated: Bool = true
    var accentTint: Color? = nil

    var body: some View {
        let p = theme.palette
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let tintOverlay = accentTint ?? (p.isOLED ? Color.white.opacity(0.08) : p.accent.opacity(0.18))
        shape
            .fill(.ultraThinMaterial)
            .overlay(shape.fill(tintOverlay))
            .overlay(
                LinearGradient(
                    colors: [
                        p.isOLED ? Color.white.opacity(0.24) : p.accentLight.opacity(0.28),
                        Color.white.opacity(0.06),
                        .clear,
                        p.accentLight.opacity(p.isOLED ? 0.10 : 0.14),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(shape)
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: p.isOLED
                            ? [Color.white.opacity(0.42), Color.white.opacity(0.10), p.accentLight.opacity(0.24)]
                            : [Color.white.opacity(0.48), p.accentLight.opacity(0.32), Color.white.opacity(0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.95
                )
            )
            .shadow(
                color: Color.black.opacity(isElevated ? (p.isOLED ? 0.50 : 0.38) : 0),
                radius: isElevated ? 18 : 0,
                x: 0,
                y: isElevated ? 8 : 0
            )
    }
}

struct ZSGlassSurfaceModifier: ViewModifier {
    @EnvironmentObject private var theme: ThemeManager
    var cornerRadius: CGFloat = 28
    var isCapsule: Bool = false
    var interactive: Bool = false
    var tint: Color? = nil
    var isElevated: Bool = true

    func body(content: Content) -> some View {
        let p = theme.palette
        let effectiveTint = tint ?? (p.isOLED ? Color.white.opacity(0.06) : p.accent.opacity(0.18))
        let sheenColors = [
            Color.white.opacity(p.isOLED ? 0.18 : 0.22),
            Color.white.opacity(0.04),
            .clear,
            p.accentLight.opacity(p.isOLED ? 0.08 : 0.12),
        ]
        let rimColors = p.isOLED
            ? [Color.white.opacity(0.42), Color.white.opacity(0.09), p.accentLight.opacity(0.26)]
            : [Color.white.opacity(0.48), p.accentLight.opacity(0.32), Color.white.opacity(0.14)]

        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let base: Glass = interactive ? .regular.tint(effectiveTint).interactive() : .regular.tint(effectiveTint)
            if isCapsule {
                let shape = Capsule(style: .continuous)
                content
                    .glassEffect(base, in: shape)
                    .overlay(
                        LinearGradient(colors: sheenColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                            .clipShape(shape)
                            .allowsHitTesting(false)
                    )
                    .overlay(
                        shape.strokeBorder(LinearGradient(colors: rimColors, startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.85)
                            .allowsHitTesting(false)
                    )
            } else {
                let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                content
                    .glassEffect(base, in: shape)
                    .overlay(
                        LinearGradient(colors: sheenColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                            .clipShape(shape)
                            .allowsHitTesting(false)
                    )
                    .overlay(
                        shape.strokeBorder(LinearGradient(colors: rimColors, startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.85)
                            .allowsHitTesting(false)
                    )
            }
        } else {
            content.background(LiquidGlassSurface(cornerRadius: cornerRadius, isElevated: isElevated, accentTint: tint))
        }
        #else
        content.background(LiquidGlassSurface(cornerRadius: cornerRadius, isElevated: isElevated, accentTint: tint))
        #endif
    }
}

extension View {
    func zsGlassSurface(
        cornerRadius: CGFloat = 28,
        isCapsule: Bool = false,
        interactive: Bool = false,
        tint: Color? = nil,
        isElevated: Bool = true
    ) -> some View {
        modifier(
            ZSGlassSurfaceModifier(
                cornerRadius: cornerRadius,
                isCapsule: isCapsule,
                interactive: interactive,
                tint: tint,
                isElevated: isElevated
            )
        )
    }
}

/// Theme-adaptive translucent Liquid Glass modifier tuned for both Pure OLED Dark and Zsound Blue.
struct ZSDarkGlassModifier: ViewModifier {
    @EnvironmentObject private var theme: ThemeManager
    var cornerRadius: CGFloat = 12
    var isCapsule: Bool = false
    var tint: Color? = nil
    var borderOpacity: Double = 0.16

    func body(content: Content) -> some View {
        let p = theme.palette
        let nativeTint = tint ?? (p.isOLED ? Color.white.opacity(0.09) : p.accent.opacity(0.20))
        let fallbackTint = tint.map { $0.opacity(0.22) } ?? (p.isOLED ? Color.white.opacity(0.08) : p.accent.opacity(0.18))
        let specular = LinearGradient(
            colors: p.isOLED
                ? [Color.white.opacity(0.22), Color.white.opacity(0.06), .clear, p.accentLight.opacity(0.09)]
                : [p.accentLight.opacity(0.26), Color.white.opacity(0.06), .clear, p.accentLight.opacity(0.14)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        let rim = LinearGradient(
            colors: p.isOLED
                ? [Color.white.opacity(max(0.38, borderOpacity + 0.22)), Color.white.opacity(0.09), p.accentLight.opacity(0.24)]
                : [Color.white.opacity(max(0.44, borderOpacity + 0.26)), p.accentLight.opacity(0.32), Color.white.opacity(0.14)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if isCapsule {
                let shape = Capsule(style: .continuous)
                content
                    .glassEffect(.regular.tint(nativeTint), in: shape)
                    .overlay(specular.clipShape(shape).allowsHitTesting(false))
                    .overlay(shape.strokeBorder(rim, lineWidth: 0.85).allowsHitTesting(false))
            } else {
                let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                content
                    .glassEffect(.regular.tint(nativeTint), in: shape)
                    .overlay(specular.clipShape(shape).allowsHitTesting(false))
                    .overlay(shape.strokeBorder(rim, lineWidth: 0.85).allowsHitTesting(false))
            }
        } else {
            fallbackGlass(content: content, tintOverlay: fallbackTint, specular: specular, rim: rim)
        }
        #else
        fallbackGlass(content: content, tintOverlay: fallbackTint, specular: specular, rim: rim)
        #endif
    }

    @ViewBuilder
    private func fallbackGlass(
        content: Content,
        tintOverlay: Color,
        specular: LinearGradient,
        rim: LinearGradient
    ) -> some View {
        if isCapsule {
            let shape = Capsule(style: .continuous)
            content
                .background(
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay(shape.fill(tintOverlay))
                        .overlay(specular.clipShape(shape))
                )
                .overlay(shape.strokeBorder(rim, lineWidth: 0.85).allowsHitTesting(false))
        } else {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .background(
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay(shape.fill(tintOverlay))
                        .overlay(specular.clipShape(shape))
                )
                .overlay(shape.strokeBorder(rim, lineWidth: 0.85).allowsHitTesting(false))
        }
    }
}

extension View {
    func zsDarkLiquidGlass(
        cornerRadius: CGFloat = 12,
        isCapsule: Bool = false,
        tint: Color? = nil,
        borderOpacity: Double = 0.16
    ) -> some View {
        modifier(
            ZSDarkGlassModifier(
                cornerRadius: cornerRadius,
                isCapsule: isCapsule,
                tint: tint,
                borderOpacity: borderOpacity
            )
        )
    }
}

/// Theme-adaptive translucent Liquid Glass category artwork tile used across Library, Downloads and smart playlists.
struct ZSCategoryTile: View {
    let icon: String
    var accentTint: Color = .white
    var size: CGFloat = 52
    var cornerRadius: CGFloat = 10
    var iconSize: CGFloat = 21

    var body: some View {
        ZStack {
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundColor(accentTint)
        }
        .frame(width: size, height: size)
        .zsDarkLiquidGlass(cornerRadius: cornerRadius)
    }
}

struct PressScaleStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.68), value: configuration.isPressed)
    }
}

// MARK: - Brand Logo & Animated Equalizer

struct ZLogoGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let sx = rect.width / 520.0
        let sy = rect.height / 520.0
        let pt = { (x: CGFloat, y: CGFloat) in CGPoint(x: rect.minX + (x - 252) * sx, y: rect.minY + (y - 252) * sy) }
        path.move(to: pt(318, 318))
        path.addLine(to: pt(706, 318))
        path.addLine(to: pt(318, 706))
        path.addLine(to: pt(706, 706))
        return path
    }
}

struct ZsoundLogoMark: View {
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.24, green: 0.48, blue: 1.0),
                            Color(red: 0.14, green: 0.32, blue: 0.88),
                            Color(red: 0.08, green: 0.18, blue: 0.56),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.7)
                )
            ZLogoGlyph()
                .stroke(.white, style: StrokeStyle(lineWidth: size * 0.16, lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.54, height: size * 0.54)
        }
        .frame(width: size, height: size)
        .shadow(color: Color(red: 0.165, green: 0.357, blue: 0.941).opacity(0.35), radius: 8, y: 3)
    }
}

struct AnimatedEqualizer: View {
    let isPlaying: Bool
    @EnvironmentObject private var theme: ThemeManager
    @State private var phase = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            bar(min: 0.25, max: 0.95, delay: 0.0)
            bar(min: 0.35, max: 1.0, delay: 0.18)
            bar(min: 0.20, max: 0.80, delay: 0.34)
        }
        .frame(width: 14, height: 14, alignment: .bottom)
        .onAppear { phase = isPlaying }
        .onChange(of: isPlaying) { playing in
            phase = playing
        }
    }

    private func bar(min: CGFloat, max: CGFloat, delay: Double) -> some View {
        let h = isPlaying ? (phase ? max : min) : 0.35
        return Capsule()
            .fill(theme.palette.accentLight)
            .frame(width: 3, height: 14 * h)
            .animation(
                isPlaying
                    ? .easeInOut(duration: 0.48).repeatForever(autoreverses: true).delay(delay)
                    : .easeOut(duration: 0.2),
                value: phase
            )
    }
}

// MARK: - Image Cache & CachedAsyncImage

actor ImageLoader {
    static let shared = ImageLoader()
    nonisolated static let memoryCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 140
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()

    private let session: URLSession
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    init() {
        let cache = URLCache(memoryCapacity: 24 * 1024 * 1024, diskCapacity: 180 * 1024 * 1024, diskPath: "zs_img_cache")
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = cache
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        self.session = URLSession(configuration: cfg)
    }

    nonisolated static func cachedSync(_ url: String) -> UIImage? {
        guard !url.isEmpty else { return nil }
        return memoryCache.object(forKey: url as NSString)
    }

    func cached(_ url: String) -> UIImage? {
        Self.cachedSync(url)
    }

    func load(_ urlString: String) async -> UIImage? {
        guard !urlString.isEmpty else { return nil }
        if let hit = Self.memoryCache.object(forKey: urlString as NSString) { return hit }
        if let localData = OfflineStore.localCoverData(for: urlString),
           let raw = UIImage(data: localData) {
            let decoded = await raw.byPreparingForDisplay() ?? raw
            Self.memoryCache.setObject(decoded, forKey: urlString as NSString, cost: localData.count)
            return decoded
        }
        guard let url = URL(string: urlString) else { return nil }
        if let running = inFlight[urlString] { return await running.value }

        let session = self.session
        let task = Task<UIImage?, Never> {
            var req = URLRequest(url: url)
            req.cachePolicy = .returnCacheDataElseLoad
            guard let (data, _) = try? await session.data(for: req),
                  let raw = UIImage(data: data)
            else { return nil }
            let decoded = await raw.byPreparingForDisplay() ?? raw
            Self.memoryCache.setObject(decoded, forKey: urlString as NSString, cost: data.count)
            return decoded
        }
        inFlight[urlString] = task
        let img = await task.value
        inFlight.removeValue(forKey: urlString)
        return img
    }

    func clear() {
        Self.memoryCache.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
    }

    func diskUsageBytes() -> Int {
        session.configuration.urlCache?.currentDiskUsage ?? 0
    }
}

struct CachedAsyncImage: View {
    let urlString: String
    var cornerRadius: CGFloat = 8
    var isCircle: Bool = false
    var fallbackURLString: String? = nil
    var keepPreviousImage: Bool = false

    @EnvironmentObject private var theme: ThemeManager
    @State private var image: UIImage?
    @State private var loadedURL: String = ""

    var body: some View {
        let resolved = (loadedURL == urlString ? image : nil)
            ?? ImageLoader.cachedSync(urlString)
            ?? fallbackURLString.flatMap(ImageLoader.cachedSync)
            ?? (keepPreviousImage ? image : nil)
        Color.clear
            .overlay(
                ZStack {
                    theme.palette.cardFill
                    if let resolved {
                        Image(uiImage: resolved)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: isCircle ? "person.fill" : "music.note")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(theme.palette.textMuted.opacity(0.6))
                    }
                }
            )
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: isCircle ? 9999 : cornerRadius, style: .continuous))
            .task(id: urlString) {
                if let hit = ImageLoader.cachedSync(urlString) {
                    image = hit
                    loadedURL = urlString
                    return
                }
                if !keepPreviousImage {
                    image = fallbackURLString.flatMap(ImageLoader.cachedSync)
                    loadedURL = ""
                }
                let loaded = await ImageLoader.shared.load(urlString)
                if !Task.isCancelled {
                    if let loaded {
                        image = loaded
                        loadedURL = urlString
                    } else if !keepPreviousImage {
                        loadedURL = urlString
                    }
                }
            }
    }
}

struct ShimmerBox: View {
    var cornerRadius: CGFloat = 10
    @EnvironmentObject private var theme: ThemeManager
    @State private var sweep: CGFloat = -1.2

    var body: some View {
        GeometryReader { geo in
            let w = max(60, geo.size.width)
            ZStack {
                theme.palette.cardFill
                LinearGradient(
                    colors: [
                        Color.clear,
                        Color.white.opacity(0.11),
                        Color.clear,
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: w * 0.75)
                .offset(x: sweep * w)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onAppear {
                sweep = -1.2
                withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) {
                    sweep = 1.4
                }
            }
            .onDisappear {
                sweep = -1.2
            }
        }
    }
}

enum DominantColorCache {
    private static let cache: NSCache<NSString, UIColor> = {
        let c = NSCache<NSString, UIColor>()
        c.countLimit = 80
        return c
    }()

    static func clear() {
        cache.removeAllObjects()
    }

    static func extract(from urlString: String) async -> Color? {
        guard !urlString.isEmpty else { return nil }
        let thumbURL = sizedThumb(urlString, px: 64)
        let key = thumbURL as NSString
        if let hit = cache.object(forKey: key) {
            return Color(uiColor: hit)
        }
        guard let img = await ImageLoader.shared.load(thumbURL),
              let uiColor = await Task.detached(priority: .utility, operation: {
                  sampleDominant(in: img)
              }).value
        else { return nil }
        cache.setObject(uiColor, forKey: key)
        return Color(uiColor: uiColor)
    }

    private static func sampleDominant(in image: UIImage) -> UIColor? {
        guard let cgImage = image.cgImage else { return nil }
        let size = 16
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var weightedR = 0.0
        var weightedG = 0.0
        var weightedB = 0.0
        var totalWeight = 0.0

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255.0
            let g = Double(pixels[i + 1]) / 255.0
            let b = Double(pixels[i + 2]) / 255.0
            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let sat = maxC > 0 ? (maxC - minC) / maxC : 0
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            if lum < 0.07 || lum > 0.93 { continue }
            let weight = (0.25 + sat * 2.2) * (1.15 - abs(lum - 0.5))
            weightedR += r * weight
            weightedG += g * weight
            weightedB += b * weight
            totalWeight += weight
        }

        guard totalWeight > 0 else { return nil }
        let avgColor = UIColor(
            red: weightedR / totalWeight,
            green: weightedG / totalWeight,
            blue: weightedB / totalWeight,
            alpha: 1.0
        )
        var h: CGFloat = 0
        var s: CGFloat = 0
        var v: CGFloat = 0
        var a: CGFloat = 1
        guard avgColor.getHue(&h, saturation: &s, brightness: &v, alpha: &a) else {
            return avgColor
        }
        let tunedS = max(0.32, min(0.88, s * 1.15))
        let tunedV = max(0.38, min(0.58, v))
        return UIColor(hue: h, saturation: tunedS, brightness: tunedV, alpha: 1.0)
    }
}

private struct MarqueeWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Smooth Spotify-style horizontal marquee when `text` exceeds container width; never expands parent layout bounds.
struct MarqueeText: View {
    let text: String
    let font: Font
    let color: Color

    @Environment(\.scenePhase) private var scenePhase
    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var offsetX: CGFloat = 0
    @State private var animTask: Task<Void, Never>?

    private let gap: CGFloat = 44

    private var overflows: Bool {
        textWidth > containerWidth + 2 && containerWidth > 10
    }

    var body: some View {
        GeometryReader { geo in
            let availableW = max(1, geo.size.width)
            HStack(spacing: gap) {
                Text(text)
                    .font(font)
                    .foregroundColor(color)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .background(
                        GeometryReader { textGeo in
                            Color.clear.preference(key: MarqueeWidthKey.self, value: textGeo.size.width)
                        }
                    )

                if overflows {
                    Text(text)
                        .font(font)
                        .foregroundColor(color)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .offset(x: offsetX)
            .frame(width: availableW, height: geo.size.height, alignment: .leading)
            .clipped()
            .mask(
                Group {
                    if overflows {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.03),
                                .init(color: .black, location: 0.92),
                                .init(color: .clear, location: 1.0),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    } else {
                        Color.black
                    }
                }
            )
            .onAppear {
                containerWidth = availableW
                restartLoop()
            }
            .onChange(of: availableW) { w in
                containerWidth = w
                restartLoop()
            }
            .onPreferenceChange(MarqueeWidthKey.self) { w in
                if abs(textWidth - w) > 0.5 {
                    textWidth = w
                    restartLoop()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 28)
        .clipped()
        .onChange(of: text) { _ in
            offsetX = 0
            restartLoop()
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                restartLoop()
            } else {
                animTask?.cancel()
                animTask = nil
                offsetX = 0
            }
        }
        .onDisappear {
            animTask?.cancel()
            animTask = nil
        }
    }

    private func restartLoop() {
        animTask?.cancel()
        offsetX = 0
        guard overflows, scenePhase == .active else { return }
        let dist = textWidth + gap
        let duration = max(3.5, Double(dist) / 34.0)
        animTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                if Task.isCancelled { break }
                withAnimation(.linear(duration: duration)) {
                    offsetX = -dist
                }
                try? await Task.sleep(nanoseconds: UInt64((duration + 0.35) * 1_000_000_000))
                if Task.isCancelled { break }
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) {
                    offsetX = 0
                }
            }
        }
    }
}
