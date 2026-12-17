import SwiftUI
import AppKit

/// The tactile look: soft raised panels, recessed wells, domed knobs and one mango accent.
/// Every colour has a light and a dark value and follows the Mac's appearance as it changes.
enum Theme {
    static func dynamic(_ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return rgb(isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }

    private static func rgb(_ hex: UInt32, alpha: CGFloat) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha)
    }

    static let ground = dynamic(0xECEBE6, 0x141416)
    static let sidebar = dynamic(0xE4E2DC, 0x19191C)
    static let well = dynamic(0xE0DED7, 0x0D0D0F)
    static let field = dynamic(0xECEBE6, 0x121215)
    static let raisedTop = dynamic(0xFFFFFF, 0x26262B)
    static let raisedBottom = dynamic(0xF5F4F0, 0x1C1C20)
    static let knobTop = dynamic(0xFFFFFF, 0x3C3C43)
    static let knobBottom = dynamic(0xF1F0EC, 0x2C2C32)
    static let ink = dynamic(0x121212, 0xF4F3EF)
    static let inkMuted = dynamic(0x5F5D58, 0xA3A19B)
    static let mango = dynamic(0xFF8A1F, 0xFF9A33)
    static let mangoText = dynamic(0xA84E00, 0xFF9A33)
    static let mangoTop = dynamic(0xFFA54A, 0xFFB062)
    static let mangoBottom = dynamic(0xF27C10, 0xF2861C)
    /// The ink dome (Pause, a finished step): dark in light mode, light in dark mode.
    static let domeTop = dynamic(0x3A3A3E, 0xFFFFFF)
    static let domeBottom = dynamic(0x121212, 0xDCDAD4)
    static let onDome = dynamic(0xF4F3EF, 0x121214)

    static let rim = dynamic(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.95, darkAlpha: 0.08)
    static let shadowNear = dynamic(0x28241C, 0x000000, lightAlpha: 0.08, darkAlpha: 0.45)
    static let shadowFar = dynamic(0x28241C, 0x000000, lightAlpha: 0.20, darkAlpha: 0.65)
    static let innerShadow = dynamic(0x28241C, 0x000000, lightAlpha: 0.20, darkAlpha: 0.75)
    static let wellRim = dynamic(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.85, darkAlpha: 0.06)

    static let raised = LinearGradient(colors: [raisedTop, raisedBottom], startPoint: .top, endPoint: .bottom)
    static let knob = LinearGradient(colors: [knobTop, knobBottom], startPoint: .top, endPoint: .bottom)
    static let mangoFill = LinearGradient(colors: [mangoTop, mango, mangoBottom], startPoint: .top, endPoint: .bottom)
    static let dome = LinearGradient(colors: [domeTop, domeBottom], startPoint: .top, endPoint: .bottom)

    /// The one heavy, wide headline per screen.
    static func headline(_ size: CGFloat = 34) -> Font {
        .system(size: size, weight: .black).width(.expanded)
    }
}

// MARK: - Surfaces

extension View {
    /// A soft raised panel that sits above the ground.
    func raised(cornerRadius: CGFloat = 22, depth: CGFloat = 1) -> some View {
        background {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Theme.raised)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [Theme.rim, .clear], startPoint: .top, endPoint: .center),
                                      lineWidth: 1)
                )
                .shadow(color: Theme.shadowNear, radius: 2 * depth, y: 1.5 * depth)
                .shadow(color: Theme.shadowFar, radius: 18 * depth, y: 12 * depth)
        }
    }

    /// A recessed well pressed into the surface, for tracks, fields and quiet chips.
    func recessed<S: Shape>(_ shape: S, fill: Color = Theme.well) -> some View {
        background {
            shape
                .fill(fill.shadow(.inner(color: Theme.innerShadow, radius: 2.5, y: 2)))
                .overlay(shape.stroke(LinearGradient(colors: [.clear, Theme.wellRim], startPoint: .center, endPoint: .bottom),
                                      lineWidth: 1))
        }
    }

    func recessed(cornerRadius: CGFloat = 12, fill: Color = Theme.well) -> some View {
        recessed(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), fill: fill)
    }

    /// A small domed knob, like a selected segment or a slider thumb.
    func knob<S: Shape>(_ shape: S) -> some View {
        background {
            shape
                .fill(Theme.knob)
                .overlay(shape.stroke(LinearGradient(colors: [Theme.rim, .clear], startPoint: .top, endPoint: .center),
                                      lineWidth: 1))
                .shadow(color: Theme.shadowNear, radius: 1.5, y: 1)
                .shadow(color: Theme.shadowFar.opacity(0.7), radius: 6, y: 4)
        }
    }

    /// The mango dome used for the main action.
    func mangoDome<S: Shape>(_ shape: S) -> some View {
        background {
            shape
                .fill(Theme.mangoFill)
                .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.55), .clear], startPoint: .top, endPoint: .center),
                                      lineWidth: 1))
                .shadow(color: Theme.mangoBottom.opacity(0.35), radius: 2, y: 1.5)
                .shadow(color: Theme.mango.opacity(0.45), radius: 12, y: 7)
        }
    }
}

// MARK: - Buttons

/// Raised, mango or ink buttons. Size follows the control size.
struct TactileButtonStyle: ButtonStyle {
    enum Kind { case raised, mango, ink }
    var kind: Kind = .raised
    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let large = controlSize == .large || controlSize == .extraLarge
        let small = controlSize == .small || controlSize == .mini
        let label = configuration.label
            .font(.system(size: large ? 14 : (small ? 11 : 13), weight: kind == .raised ? .semibold : .bold))
            .lineLimit(1)
            .padding(.horizontal, large ? 18 : (small ? 9 : 13))
            .frame(minHeight: large ? 36 : (small ? 22 : 28))
            .foregroundStyle(foreground)
            .contentShape(Capsule())
        return Group {
            switch kind {
            case .raised: label.knob(Capsule())
            case .mango: label.mangoDome(Capsule())
            case .ink:
                label.background {
                    Capsule().fill(Theme.dome)
                        .shadow(color: Theme.shadowNear, radius: 1.5, y: 1)
                        .shadow(color: Theme.shadowFar.opacity(0.8), radius: 6, y: 4)
                }
            }
        }
        .scaleEffect(configuration.isPressed ? 0.97 : 1)
        .brightness(configuration.isPressed ? -0.04 : 0)
        .opacity(isEnabled ? 1 : 0.45)
        .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .raised: return Theme.ink
        case .mango: return Color(red: 0.07, green: 0.07, blue: 0.07)
        case .ink: return Theme.onDome
        }
    }
}

// MARK: - Progress

/// A recessed track with a mango fill and a domed knob riding on it.
struct TactileProgress: View {
    var value: Double?
    var height: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let v = min(max(value ?? 0, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.clear).recessed(Capsule())
                if value != nil {
                    Capsule()
                        .fill(Theme.mangoFill)
                        .frame(width: max(height - 4, (w - 4) * v), height: height - 4)
                        .padding(.leading, 2)
                    Circle()
                        .fill(.clear)
                        .knob(Circle())
                        .frame(width: height + 12, height: height + 12)
                        .offset(x: min(max(0, w * v - (height + 12) / 2), w - height - 12))
                } else {
                    ProgressView().progressViewStyle(.linear).tint(Theme.mango).padding(.horizontal, 6)
                }
            }
            .frame(height: height)
            .frame(maxHeight: .infinity)
        }
        .frame(height: height + 12)
        .animation(.linear(duration: 0.3), value: value)
    }
}

/// Plain or mango chip.
struct Chip: View {
    let text: String
    var attention = false

    init(_ text: String, attention: Bool = false) {
        self.text = text
        self.attention = attention
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.bold))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .foregroundStyle(attention ? Color(red: 0.07, green: 0.07, blue: 0.07) : Theme.ink)
            .modifier(ChipBackground(attention: attention))
    }
}

private struct ChipBackground: ViewModifier {
    let attention: Bool
    func body(content: Content) -> some View {
        if attention { content.mangoDome(Capsule()) } else { content.recessed(Capsule()) }
    }
}
