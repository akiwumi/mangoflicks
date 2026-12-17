import SwiftUI
import AppKit

/// The flat look: system colours, hairline borders and one orange accent.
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

    // Flat, system-like colours.
    static let ground = Color(nsColor: .windowBackgroundColor)
    static let sidebar = Color(nsColor: .underPageBackgroundColor)
    static let well = dynamic(0xEDEDF0, 0x2A2A2D)
    static let field = Color(nsColor: .textBackgroundColor)
    static let raisedTop = dynamic(0xFFFFFF, 0x252528)
    static let raisedBottom = raisedTop
    static let knobTop = dynamic(0xFFFFFF, 0x3A3A3D)
    static let knobBottom = knobTop
    static let ink = Color(nsColor: .labelColor)
    static let inkMuted = Color(nsColor: .secondaryLabelColor)
    static let mango = dynamic(0xC45A00, 0xFF9F0A)
    static let mangoText = dynamic(0xB25000, 0xFFA733)
    static let mangoTop = mango
    static let mangoBottom = mango
    static let domeTop = dynamic(0x1D1D1F, 0xF2F2F7)
    static let domeBottom = domeTop
    static let onDome = dynamic(0xFFFFFF, 0x1D1D1F)
    static let onMango = dynamic(0xFFFFFF, 0x1D1D1F)
    static let success = dynamic(0x1E7A38, 0x32D74B)
    static let separator = Color(nsColor: .separatorColor)

    static let rim = Color.clear
    static let shadowNear = Color(nsColor: .separatorColor)
    static let shadowFar = Color.clear
    static let innerShadow = Color.clear
    static let wellRim = Color.clear

    static let raised = LinearGradient(colors: [raisedTop], startPoint: .top, endPoint: .bottom)
    static let knob = LinearGradient(colors: [knobTop], startPoint: .top, endPoint: .bottom)
    static let mangoFill = LinearGradient(colors: [mango], startPoint: .top, endPoint: .bottom)
    static let dome = LinearGradient(colors: [domeTop], startPoint: .top, endPoint: .bottom)

    /// The one heavy, wide headline per screen.
    static func headline(_ size: CGFloat = 34) -> Font {
        .system(size: min(size, 26), weight: .bold)
    }
}

// MARK: - Surfaces (flat)

extension View {
    /// A flat card: a plain fill and a hairline border.
    func raised(cornerRadius: CGFloat = 12, depth: CGFloat = 1) -> some View {
        background {
            RoundedRectangle(cornerRadius: min(cornerRadius, 12), style: .continuous)
                .fill(Theme.raisedTop)
                .overlay(RoundedRectangle(cornerRadius: min(cornerRadius, 12), style: .continuous)
                    .strokeBorder(Theme.separator, lineWidth: 1))
        }
    }

    /// A quiet filled area, for tracks, fields and chips.
    func recessed<S: Shape>(_ shape: S, fill: Color = Theme.well) -> some View {
        background { shape.fill(fill) }
    }

    func recessed(cornerRadius: CGFloat = 8, fill: Color = Theme.well) -> some View {
        recessed(RoundedRectangle(cornerRadius: min(cornerRadius, 10), style: .continuous), fill: fill)
    }

    /// A plain bordered shape, like a selected segment.
    func knob<S: Shape>(_ shape: S) -> some View {
        background { shape.fill(Theme.knobTop).overlay(shape.stroke(Theme.separator, lineWidth: 1)) }
    }

    /// The accent fill used for the main action.
    func mangoDome<S: Shape>(_ shape: S) -> some View {
        background { shape.fill(Theme.mango) }
    }
}

// MARK: - Buttons

/// Flat buttons: bordered, accent-filled or dark. Size follows the control size.
struct TactileButtonStyle: ButtonStyle {
    enum Kind { case raised, mango, ink }
    var kind: Kind = .raised
    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let large = controlSize == .large || controlSize == .extraLarge
        let small = controlSize == .small || controlSize == .mini
        let shape = RoundedRectangle(cornerRadius: small ? 5 : 7, style: .continuous)
        return configuration.label
            .font(.system(size: small ? 11 : 13, weight: kind == .raised ? .regular : .semibold))
            .lineLimit(1)
            .padding(.horizontal, large ? 16 : (small ? 8 : 12))
            .frame(minHeight: large ? 32 : (small ? 22 : 26))
            .foregroundStyle(kind == .raised ? Theme.ink : (kind == .mango ? Theme.onMango : Theme.onDome))
            .background {
                switch kind {
                case .raised: shape.fill(Theme.knobTop).overlay(shape.strokeBorder(Theme.separator, lineWidth: 1))
                case .mango: shape.fill(Theme.mango)
                case .ink: shape.fill(Theme.domeTop)
                }
            }
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.75 : (isEnabled ? 1 : 0.4))
    }
}

// MARK: - Progress

/// A thin flat progress bar.
struct TactileProgress: View {
    var value: Double?
    var height: CGFloat = 4

    var body: some View {
        Group {
            if let value {
                ProgressView(value: min(max(value, 0), 1))
            } else {
                ProgressView()
            }
        }
        .progressViewStyle(.linear)
        .tint(Theme.mango)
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
            .font(.caption.weight(.medium))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .foregroundStyle(attention ? Theme.onMango : Theme.inkMuted)
            .modifier(ChipBackground(attention: attention))
    }
}

private struct ChipBackground: ViewModifier {
    let attention: Bool
    func body(content: Content) -> some View {
        if attention { content.mangoDome(Capsule()) } else { content.recessed(Capsule()) }
    }
}
