import SwiftUI

// The tactile look (see Theme.swift). These names are kept from the earlier glass design so every
// screen picks up the new surfaces.

extension View {
    /// A raised panel, like the inspector sections and queue cards.
    func glassPanel(cornerRadius: CGFloat = 18) -> some View {
        raised(cornerRadius: cornerRadius)
    }

    /// A small badge or pill: recessed, or a soft tinted capsule.
    @ViewBuilder
    func glassCapsule(tint: Color? = nil) -> some View {
        if let tint {
            self.background {
                ZStack {
                    Capsule().fill(Theme.raisedTop)
                    Capsule().fill(tint.opacity(0.2))
                }
                .shadow(color: Theme.shadowNear, radius: 1.5, y: 1)
            }
        } else {
            self.recessed(Capsule())
        }
    }

    /// Raised buttons, or mango for the main action.
    func glassButton(prominent: Bool = false) -> some View {
        buttonStyle(TactileButtonStyle(kind: prominent ? .mango : .raised))
    }

    /// Kept for older call sites; the tactile surfaces need no grouping.
    func glassGroup(spacing: CGFloat = 12) -> some View { self }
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

    @AppStorage private var collapsed: Bool
    /// Long, rarely used sections start closed.
    private static var startsClosed: Set<String> { ["Sorting", "Advanced"] }

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
        _collapsed = AppStorage(wrappedValue: Self.startsClosed.contains(title), "sectionCollapsed." + title)
    }

    init(_ title: String, @ViewBuilder trailing: () -> some View, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = AnyView(trailing())
        self.content = content()
        _collapsed = AppStorage(wrappedValue: Self.startsClosed.contains(title), "sectionCollapsed." + title)
    }

    @Environment(\.flatSections) private var flat

    var body: some View {
        if flat {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { collapsed.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .rotationEffect(.degrees(collapsed ? 0 : 90))
                                .frame(width: 10)
                            Text(title.uppercased())
                                .font(.system(size: 11, weight: .medium))
                                .tracking(0.8)
                        }
                        .foregroundStyle(Theme.inkMuted)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(collapsed ? "Show \(title)" : "Hide \(title)")
                    Spacer()
                    if !collapsed { trailing }
                }
                if !collapsed { content }
            }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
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
}

/// A label + control row in an inspector section.
struct FieldRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    @Environment(\.flatSections) private var flat

    var body: some View {
        if flat {
            VStack(alignment: .leading, spacing: 6) {
                Text(label)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.inkMuted)
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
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
}

/// The flat ground behind the whole window.
struct AmbientBackground: View {
    let url: URL?

    var body: some View {
        Theme.ground.ignoresSafeArea()
    }
}

extension View {
    /// A full-height tool drawer at the edge of the window, like the inspectors in Pages and Pixelmator Pro.
    /// It floats a little in from the window edge as a single glass sheet.
    func drawerPanel() -> some View {
        self
            .frame(maxHeight: .infinity, alignment: .top)
            .raised(cornerRadius: 22)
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
