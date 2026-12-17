import SwiftUI

// Liquid Glass on macOS 26 (Tahoe) and later, frosted material on earlier systems.

extension View {
    /// A rounded glass panel, like the inspector sections and queue cards.
    @ViewBuilder
    func glassPanel(cornerRadius: CGFloat = 18) -> some View {
        if #available(macOS 26, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(.white.opacity(0.14), lineWidth: 1)
                )
        }
    }

    /// A glass capsule for small badges and pills.
    @ViewBuilder
    func glassCapsule(tint: Color? = nil) -> some View {
        if #available(macOS 26, *) {
            self.glassEffect(tint.map { Glass.regular.tint($0.opacity(0.35)) } ?? .regular, in: Capsule())
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
        }
    }

    /// Glass buttons on macOS 26; bordered buttons before that.
    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if prominent { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.glass) }
        } else {
            if prominent { self.buttonStyle(.borderedProminent) } else { self.buttonStyle(.bordered) }
        }
    }

    /// Groups nearby glass shapes so they blend together on macOS 26.
    @ViewBuilder
    func glassGroup(spacing: CGFloat = 12) -> some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { self }
        } else {
            self
        }
    }
}

/// Small uppercase label used at the top of each glass section.
struct SectionLabel: View {
    let text: String
    var trailing: AnyView? = nil

    init(_ text: String) { self.text = text }
    init(_ text: String, @ViewBuilder trailing: () -> some View) {
        self.text = text
        self.trailing = AnyView(trailing())
    }

    var body: some View {
        HStack {
            Text(text.uppercased())
                .font(.caption.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(.secondary)
            Spacer()
            trailing
        }
    }
}

/// A titled glass section for the inspector.
struct GlassSection<Content: View>: View {
    let title: String
    var trailing: AnyView? = nil
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    init(_ title: String, @ViewBuilder trailing: () -> some View, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = AnyView(trailing())
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title.uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(1.4)
                    .foregroundStyle(.secondary)
                Spacer()
                trailing
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }
}

/// A label + control row in an inspector section.
struct FieldRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: 92, alignment: .trailing)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The rich, blurred backdrop behind the whole window: the selected video's artwork.
struct AmbientBackground: View {
    let url: URL?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            LinearGradient(colors: scheme == .dark
                           ? [Color(red: 0.10, green: 0.08, blue: 0.14), Color(red: 0.16, green: 0.09, blue: 0.08)]
                           : [Color(red: 0.98, green: 0.93, blue: 0.86), Color(red: 0.93, green: 0.90, blue: 0.98)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if let url {
                RemoteImage(url: url)
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 50, opaque: true)
                    .saturation(1.2)
                    .opacity(scheme == .dark ? 0.75 : 0.55)
                    .transition(.opacity)
                    .id(url)
            }
            (scheme == .dark ? Color.black.opacity(0.35) : Color.white.opacity(0.35))
        }
        .animation(.easeInOut(duration: 0.6), value: url)
        .ignoresSafeArea()
    }
}

extension View {
    /// A full-height tool drawer at the edge of the window, like the inspectors in Pages and Pixelmator Pro.
    /// It floats a little in from the window edge as a single glass sheet.
    func drawerPanel() -> some View {
        self
            .frame(maxHeight: .infinity, alignment: .top)
            .glassPanel(cornerRadius: 22)
            .padding(.vertical, 10)
            .padding(.horizontal, 8)
    }
}

extension AppAppearance {
    /// Applies Light, Dark or the system appearance to the whole app.
    @MainActor
    static func apply(_ raw: String) {
        switch AppAppearance(rawValue: raw) ?? .system {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
