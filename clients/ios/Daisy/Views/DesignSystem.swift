import SwiftUI
import UIKit

/// Design tokens mirrored 1:1 from the web UI:
/// - brand palette: `webui/public/brand/daisy_mark.svg`
///   (petals #1A5FAF -> #2B82D4 -> #57B3EE, core #FFE27C -> #F5C22F -> #DFA015)
/// - theme surfaces: `webui/src/styles/theme-styles.css`
///   (accent #1A5FAF light / #57B3EE dark, message surface #f8ede0 / #39332f)
/// - radii & type scale: `webui/src/styles/tokens.css`, `webui/tailwind.config.js`
enum DaisyDS {
    // MARK: Brand palette (daisy_mark.svg)
    static let brandDeep = Color(red: 0x1A / 255, green: 0x5F / 255, blue: 0xAF / 255) // #1A5FAF
    static let brand = Color(red: 0x2B / 255, green: 0x82 / 255, blue: 0xD4 / 255)     // #2B82D4
    static let brandSky = Color(red: 0x57 / 255, green: 0xB3 / 255, blue: 0xEE / 255)  // #57B3EE
    static let coreLight = Color(red: 0xFF / 255, green: 0xE2 / 255, blue: 0x7C / 255) // #FFE27C
    static let core = Color(red: 0xF5 / 255, green: 0xC2 / 255, blue: 0x2F / 255)      // #F5C22F
    static let coreDeep = Color(red: 0xDF / 255, green: 0xA0 / 255, blue: 0x15 / 255)  // #DFA015

    static let petalGradient = RadialGradient(
        colors: [brandDeep, brand, brandSky], center: .center, startRadius: 0, endRadius: 60)
    static let coreGradient = RadialGradient(
        colors: [coreLight, core, coreDeep], center: UnitPoint(x: 0.45, y: 0.44),
        startRadius: 0, endRadius: 40)

    // MARK: Theme surfaces (theme-styles.css, light / dark)
    /// --style-accent
    static let accent = dynamic(light: 0x1A5FAF, dark: 0x57B3EE)
    /// --background: hsl(36 33% 98%) / hsl(0 0% 12.16%)
    static let background = dynamic(light: 0xFBFAF8, dark: 0x1F1F1F)
    /// --foreground: hsl(26 9% 15%) / hsl(34 10% 88%)
    static let foreground = dynamic(light: 0x2A2623, dark: 0xE4E1DD)
    /// --card: white / hsl(0 0% 15.69%)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x282828)
    /// --style-message (user message surface)
    static let messageSurface = dynamic(light: 0xF8EDE0, dark: 0x39332F)
    /// --muted-foreground equivalent
    static let mutedForeground = Color(UIColor.secondaryLabel)
    static var border: Color { Color.primary.opacity(0.08) }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { trait in
            UIColor(rgb: trait.userInterfaceStyle == .dark ? dark : light)
        })
    }

    // MARK: Radii (tokens.css)
    enum Radius {
        static let control: CGFloat = 12   // --radius-control 0.75rem
        static let floating: CGFloat = 18  // --radius-floating 1.125rem
        static let panel: CGFloat = 22     // --radius-panel 1.375rem
        static let modal: CGFloat = 32     // --radius-modal 2rem
        static let logoCard: CGFloat = 20  // MobileWelcome rounded-[1.25rem]
        static let pill: CGFloat = 999
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255,
                  green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

/// Type scale from tailwind.config.js, scaled with Dynamic Type.
enum DaisyType {
    static let greeting = Font.system(size: 22, weight: .semibold, design: .default) // 1.375rem/1.75rem
    static let title = Font.system(size: 20, weight: .semibold, design: .default)    // text-title
    static let uiBody = Font.system(size: 14, weight: .regular, design: .default)    // text-ui-body
    static let controlLabel = Font.system(size: 14, weight: .medium, design: .default)
    static let ui = Font.system(size: 13, weight: .regular, design: .default)         // text-ui
    static let uiMedium = Font.system(size: 13, weight: .medium, design: .default)
    static let uiLabel = Font.system(size: 12, weight: .medium, design: .default)    // text-ui-label
    static let uiMicro = Font.system(size: 11, weight: .medium, design: .default)    // text-ui-micro
    static let workspaceName = Font.system(size: 15, weight: .medium, design: .default)
}

/// Liquid Glass on iOS 26+, system-material fallback below, solid surface
/// when Reduce Transparency is on. Mirrors the web GlassCard/GlassLayer:
/// frosted material, hairline rim, soft two-layer shadow.
struct DaisyGlassModifier: ViewModifier {
    var cornerRadius: CGFloat
    var interactive = false
    var tint: Color? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *), !reduceTransparency {
            if let tint {
                content.glassEffect(
                    interactive ? .regular.tint(tint).interactive() : .regular.tint(tint),
                    in: shape)
            } else {
                content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            }
        } else if reduceTransparency {
            content
                .background(DaisyDS.card, in: shape)
                .overlay(shape.stroke(DaisyDS.border, lineWidth: 0.5))
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(
                    scheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.06),
                    lineWidth: 0.5))
                .shadow(color: .black.opacity(0.08), radius: 18, y: 8)
                .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
        }
    }
}

extension View {
    /// Web GlassCard/GlassLayer equivalent for this surface.
    func daisyGlass(cornerRadius: CGFloat, interactive: Bool = false, tint: Color? = nil) -> some View {
        modifier(DaisyGlassModifier(cornerRadius: cornerRadius, interactive: interactive, tint: tint))
    }
}

/// The three plain colour discs behind MobileWelcome (sky / yellow / blue),
/// same sizes, offsets and opacities as the web stage.
struct DaisyWelcomeBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Circle() // -left-4 top-10, 112pt
                    .fill((scheme == .dark ? Color(red: 0x1F / 255, green: 0x6F / 255, blue: 0xC7 / 255)
                                           : DaisyDS.brandSky).opacity(scheme == .dark ? 0.5 : 0.7))
                    .frame(width: 112, height: 112)
                    .position(x: 40, y: 96)
                Circle() // -right-6 top-32, 144pt
                    .fill((scheme == .dark ? Color(red: 0xB5 / 255, green: 0x8F / 255, blue: 0x1F / 255)
                                           : DaisyDS.core).opacity(scheme == .dark ? 0.45 : 0.7))
                    .frame(width: 144, height: 144)
                    .position(x: w - 48, y: 200)
                Circle() // left-10 -bottom-2, 96pt
                    .fill((scheme == .dark ? DaisyDS.brandDeep : DaisyDS.brand)
                        .opacity(0.55))
                    .frame(width: 96, height: 96)
                    .position(x: 88, y: h - 40)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Bottom-navigation icons drawn to match `webui/src/icons/nav.tsx`
/// (24 grid, filled duotone, yellow core/spark). Colour comes from
/// `foregroundStyle` at the call site, like web `currentColor`.
enum DaisyNavIconKind { case groups, tools, settings }

struct DaisyNavIcon: View {
    var kind: DaisyNavIconKind
    var size: CGFloat = 28
    private var s: CGFloat { size / 24 }

    var body: some View {
        ZStack {
            switch kind {
            case .groups: groups
            case .tools: tools
            case .settings: settings
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    // Two overlapping speech bubbles with three white dots.
    private var groups: some View {
        ZStack {
            bubble(x: 16.6, y: 8.25, w: 11.2, h: 9.5, tail: [(17.4, 16.2), (13.5, 13), (17.4, 13)])
                .opacity(0.45)
            bubble(x: 8.9, y: 12.25, w: 13.8, h: 9.5, tail: [(4, 22), (4, 17.8), (8.1, 17)])
            ForEach(Array([(6.2, 1.0), (10.0, 1.0), (13.8, 0.85)].enumerated()), id: \.offset) { _, dot in
                Circle().fill(Color.white.opacity(dot.1))
                    .frame(width: 2.7 * s, height: 2.7 * s)
                    .position(x: dot.0 * s, y: 13.5 * s)
            }
        }
    }

    private func bubble(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat,
                        tail: [(CGFloat, CGFloat)]) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3.4 * s, style: .continuous)
                .frame(width: w * s, height: h * s)
                .position(x: x * s, y: y * s)
            Path { path in
                path.move(to: CGPoint(x: tail[0].0 * s, y: tail[0].1 * s))
                path.addLine(to: CGPoint(x: tail[1].0 * s, y: tail[1].1 * s))
                path.addLine(to: CGPoint(x: tail[2].0 * s, y: tail[2].1 * s))
                path.closeSubpath()
            }
        }
    }

    // Bold wrench (jaw ring + handle) with a yellow spark.
    private var tools: some View {
        ZStack {
            Capsule()
                .frame(width: 4.6 * s, height: 12.5 * s)
                .rotationEffect(.degrees(45))
                .position(x: 8.6 * s, y: 15.4 * s)
            Circle()
                .trim(from: 0.08, to: 0.92)
                .stroke(style: StrokeStyle(lineWidth: 3.8 * s, lineCap: .round))
                .frame(width: 9.6 * s, height: 9.6 * s)
                .rotationEffect(.degrees(-38))
                .position(x: 15.6 * s, y: 8.4 * s)
            Path { path in // spark, web path scaled from the 24 grid
                let pts: [(CGFloat, CGFloat)] = [(19.6, 14.2), (20.5, 16.5), (22.8, 17.4),
                                                 (20.5, 18.3), (19.6, 20.6), (18.7, 18.3),
                                                 (16.4, 17.4), (18.7, 16.5)]
                path.move(to: CGPoint(x: pts[0].0 * s, y: pts[0].1 * s))
                for p in pts.dropFirst() { path.addLine(to: CGPoint(x: p.0 * s, y: p.1 * s)) }
                path.closeSubpath()
            }
            .fill(DaisyDS.core)
        }
    }

    // Filled gear: 8 teeth, hub ring, centre dot.
    private var settings: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.3 * s, style: .continuous)
                    .frame(width: 2.6 * s, height: 5 * s)
                    .offset(y: -7.7 * s)
                    .rotationEffect(.degrees(Double(i) * 45))
            }
            Circle().frame(width: 12.8 * s, height: 12.8 * s)
            Circle().fill(Color.white).frame(width: 5.8 * s, height: 5.8 * s)
            Circle().opacity(0.55).frame(width: 3 * s, height: 3 * s)
        }
    }
}

/// Primary button: web `Button` default (h-10 -> 44pt hit target,
/// rounded-control, accent fill, press scale 0.975, disabled 50%).
struct DaisyPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DaisyType.controlLabel)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(DaisyDS.accent, in: RoundedRectangle(
                cornerRadius: DaisyDS.Radius.control, style: .continuous))
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
