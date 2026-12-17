import SwiftUI
import AppKit

/// The splash panel: Eugene's mango artwork with the title, version and credits in the dark half.
/// At launch it stays up for 5 seconds and fades out; from About MangoFlicks it stays until clicked or Esc.
@MainActor
enum SplashController {
    static let width: CGFloat = 720
    static let launchDuration: TimeInterval = 5
    private static var panel: SplashPanel?

    static var image: NSImage? {
        Bundle.main.url(forResource: "Splash", withExtension: "png").flatMap { NSImage(contentsOf: $0) }
    }

    /// At launch: shown on top of the main window while the queue restores underneath.
    static func showAtLaunch() {
        guard UserDefaults.standard.bool(forKey: AppSettings.Key.showSplash), image != nil else { return }
        let panel = present(dismissOnClick: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + launchDuration) { [weak panel] in
            guard let panel, panel === self.panel else { return }
            close(animated: true)
        }
    }

    /// About MangoFlicks: the same panel, until a click or Esc.
    static func showAbout() {
        close(animated: false)
        present(dismissOnClick: true)
    }

    @discardableResult
    private static func present(dismissOnClick: Bool) -> SplashPanel {
        let size = NSSize(width: width, height: (width * aspect).rounded())
        let panel = SplashPanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.borderless], backing: .buffered, defer: false)
        panel.dismissOnClick = dismissOnClick
        panel.onDismiss = { close(animated: false) }
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        let host = NSHostingView(rootView: SplashView(loading: !dismissOnClick))
        host.frame = NSRect(origin: .zero, size: size)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = host
        panel.center()
        self.panel = panel
        // The shadow follows the artwork's outline, so it has to be worked out once the content is drawn.
        DispatchQueue.main.async { [weak panel] in panel?.invalidateShadow() }
        if dismissOnClick {
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
        return panel
    }

    private static var aspect: CGFloat {
        guard let img = image, img.size.width > 0 else { return 894.0 / 1667.0 }
        return img.size.height / img.size.width
    }

    static func close(animated: Bool) {
        guard let panel else { return }
        self.panel = nil
        let finish = {
            panel.orderOut(nil)
            // Hand focus back to the main window.
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first { $0.canBecomeMain && $0.isVisible }?.makeKeyAndOrderFront(nil)
        }
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.4
                panel.animator().alphaValue = 0
            }, completionHandler: { MainActor.assumeIsolated { finish() } })
        } else {
            finish()
        }
    }
}

/// A borderless panel that can take Esc and clicks for the About version.
final class SplashPanel: NSPanel {
    var dismissOnClick = false
    var onDismiss: (() -> Void)?

    override var canBecomeKey: Bool { dismissOnClick }

    override func cancelOperation(_ sender: Any?) {
        if dismissOnClick { onDismiss?() }
    }

    override func keyDown(with event: NSEvent) {
        if dismissOnClick, event.keyCode == 53 { onDismiss?() } else { super.keyDown(with: event) }
    }

    override func mouseDown(with event: NSEvent) {
        if dismissOnClick { onDismiss?() } else { super.mouseDown(with: event) }
    }
}

struct SplashView: View {
    let loading: Bool

    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info["CFBundleVersion"] as? String ?? "0"
        return "Version \(short) (build \(build))"
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // No backdrop: the artwork's transparent areas stay see-through.
                if let image = SplashController.image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
                HStack(spacing: 0) {
                    Spacer().frame(width: geo.size.width * 0.595)
                    VStack(alignment: .leading, spacing: 0) {
                        Spacer()
                        Text("MangoFlicks")
                            .font(.system(size: 40, weight: .bold))
                            .foregroundStyle(.white)
                        Text("Films and TV shows, ready for every Apple screen")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.75))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 6)
                        Text(version)
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.top, 14)
                        Text("Created by Eugene Akiwumi")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.top, 22)
                        Text("© 2026 Eugene Akiwumi. Personal use.")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.55))
                            .padding(.top, 3)
                        Spacer()
                        HStack(alignment: .center) {
                            Text("Metadata from TMDb and TheTVDB · Uses FFmpeg")
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.45))
                            Spacer(minLength: 8)
                            if loading {
                                ProgressView().controlSize(.small).tint(.white)
                            }
                        }
                    }
                    .padding(.trailing, 24)
                    .padding(.vertical, 26)
                }
            }
        }
        .background(Color.clear)
        .environment(\.colorScheme, .dark)
    }
}
