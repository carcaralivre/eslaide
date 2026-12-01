import AppKit
import SwiftUI

/// Debug aid: `Eslaide --snapshot <dir>` renders the panel to PNGs and exits.
enum Snapshot {
    @MainActor static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let dir = URL(fileURLWithPath: args[i + 1])
        AppState.shared.refresh()

        for dark in [false, true] {
            let scheme: ColorScheme = dark ? .dark : .light
            let suffix = dark ? "dark" : "light"
            let bg = dark ? Color(white: 0.16) : Color(white: 0.95)
            write(MenuView().background(bg).environment(\.colorScheme, scheme), to: dir.appendingPathComponent("panel-\(suffix).png"))
            write(MenuView(initialTab: .settings).background(bg).environment(\.colorScheme, scheme), to: dir.appendingPathComponent("settings-\(suffix).png"))

        }
        exit(0)
    }

    @MainActor
    private static func write<V: View>(_ view: V, to url: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
