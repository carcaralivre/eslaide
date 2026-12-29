#if ESLAIDE_DEV
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Image generators, only in development builds (`ESLAIDE_DEV=1 Scripts/build.sh`).
/// Run from the built app and exit right after:
///
///   Eslaide --snapshot <dir>   quick PNGs of the panel (no native controls)
///   Eslaide --readme <dir>     README images: panel tabs, welcome window and
///                              an animated GIF of the gesture
enum Snapshot {
    @MainActor static func runIfRequested() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            quickSnapshots(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        if let i = args.firstIndex(of: "--readme"), i + 1 < args.count {
            readmeAssets(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
    }

    // MARK: Quick snapshots

    @MainActor private static func quickSnapshots(to dir: URL) {
        AppState.shared.refresh()
        for dark in [false, true] {
            let scheme: ColorScheme = dark ? .dark : .light
            let suffix = dark ? "dark" : "light"
            let bg = dark ? Color(white: 0.16) : Color(white: 0.95)
            writePNG(render(MenuView().background(bg).environment(\.colorScheme, scheme)),
                     to: dir.appendingPathComponent("panel-\(suffix).png"))
            writePNG(render(MenuView(initialTab: .settings).background(bg).environment(\.colorScheme, scheme)),
                     to: dir.appendingPathComponent("settings-\(suffix).png"))
        }
    }

    @MainActor private static func render<V: View>(_ view: V, scale: CGFloat = 2) -> CGImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.cgImage
    }

    // MARK: README assets

    @MainActor private static func readmeAssets(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let state = AppState.shared
        state.trackpadCount = 1
        state.accessibilityGranted = true
        state.volume = 0.625
        state.muted = false
        state.brightness = 0.8125
        state.keyboard = 0.5
        state.frozen = true
        HUDReplacementApps.ignoreRunning = true
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)

        let dark = NSAppearance(named: .darkAqua)!
        writePNG(windowImage(PanelFrame { MenuView() }, appearance: dark),
                 to: dir.appendingPathComponent("panel.png"))
        writePNG(windowImage(PanelFrame { MenuView(initialTab: .settings) }, appearance: dark),
                 to: dir.appendingPathComponent("settings.png"))
        state.accessibilityGranted = false
        writePNG(windowImage(PanelFrame(radius: 26) { OnboardingView(onDone: {}) }, appearance: dark),
                 to: dir.appendingPathComponent("welcome.png"))
        writeGestureGIF(to: dir.appendingPathComponent("gesture.gif"))
    }

    /// Renders a view in a real (off-screen) window, so native controls —
    /// switches, sliders, menus — draw exactly like they do in the app.
    @MainActor private static func windowImage<V: View>(_ view: V, appearance: NSAppearance) -> CGImage? {
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = appearance
        let size = hosting.fittingSize
        let window = KeyWindow(contentRect: NSRect(origin: NSPoint(x: -10_000, y: -10_000), size: size),
                               styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = appearance
        window.contentView = hosting
        hosting.frame = NSRect(origin: .zero, size: size)
        // Key and active, so switches and menus draw in their active colours.
        window.makeKeyAndOrderFront(nil)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        defer { window.orderOut(nil) }

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        return rep.cgImage
    }

    /// The gesture loop from the welcome window as an animated GIF.
    @MainActor private static func writeGestureGIF(to url: URL) {
        let settings = Settings.shared
        let fps = 15.0
        let frames = Int(GestureDemo.loopDuration(settings) * fps)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames, nil) else { return }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary

        for i in 0..<frames {
            let f = GestureDemo.frame(at: Double(i) / fps, settings: settings)
            let view = TrackpadDiagram(settings: settings, active: f.edge, finger: f.finger,
                                       fingerOpacity: f.opacity, smoothsFinger: false)
                .frame(width: 360, height: 170)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color(white: 0.13)))
                .environment(\.colorScheme, .dark)
            if let image = render(view, scale: 1.25) {
                CGImageDestinationAddImage(dest, image, frameProps)
            }
        }
        CGImageDestinationFinalize(dest)
    }

    private static func writePNG(_ image: CGImage?, to url: URL) {
        guard let image else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// A borderless window that may become key (for drawing controls as active).
private final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Draws a view on a panel-like rounded background, the way it looks in the menu bar.
private struct PanelFrame<Content: View>: View {
    var radius: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.white.opacity(0.1), lineWidth: 1)
            )
    }
}
#endif
