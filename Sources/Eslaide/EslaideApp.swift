import AppKit
import Combine
import SwiftUI

@main
struct EslaideApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuView()
        } label: {
            Image(nsImage: StatusIcon.image)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var displayRefresh: DispatchWorkItem?
    private var pauseWatch: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if ESLAIDE_DEV
        Snapshot.runIfRequested()
        openPanelIfRequested()
        #endif
        DebugLog.write("launch \(Updater.currentVersion) from \(Bundle.main.bundlePath) trusted=\(Accessibility.trusted)")
        NSApp.setActivationPolicy(.accessory)
        AppState.shared.refresh()
        // Starts now if enabled, and stops listening altogether while paused.
        pauseWatch = Settings.shared.$enabled.removeDuplicates().sink { enabled in
            if enabled { TouchEngine.shared.start() } else { TouchEngine.shared.stop() }
        }
        setUpAccessibility()
        Displays.refresh()
        Updater.shared.start()
        Onboarding.shared.showIfNeeded()

        // A monitor was plugged in or out: work out each display's brightness
        // method again. One change sends several of these in a row.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Dimmer.reapplyAll()
            self?.displayRefresh?.cancel()
            let work = DispatchWorkItem { Displays.refresh() }
            self?.displayRefresh = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
        }

        // The trackpad stops reporting after sleep; pick it back up on wake.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                TouchEngine.shared.restart()
                Displays.refresh()
            }
        }
    }

    /// Ask for Accessibility (through the welcome window on first launch), then
    /// keep checking until it is granted so the panel shows it without a relaunch.
    private func setUpAccessibility() {
        if Accessibility.trusted { return }
        // On first launch the welcome window explains it and asks instead.
        if Settings.shared.onboarded { Accessibility.requestPermission() }
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { timer in
            guard Accessibility.trusted else { return }
            timer.invalidate()
            AppState.shared.accessibilityGranted = true
        }
    }

    #if ESLAIDE_DEV
    /// Debug aid: `Eslaide --open-panel` opens the menu bar panel after launch,
    /// switches tabs a few times and logs the panel's frame after each switch.
    private func openPanelIfRequested() {
        guard CommandLine.arguments.contains("--open-panel") else { return }
        // Asking our own app's accessibility from the main thread would wait on
        // itself, so this runs on a background queue.
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
            let app = AXUIElementCreateApplication(getpid())
            var extras: CFTypeRef?
            AXUIElementCopyAttributeValue(app, "AXExtrasMenuBar" as CFString, &extras)
            var children: CFTypeRef?
            if let extras { AXUIElementCopyAttributeValue(extras as! AXUIElement, kAXChildrenAttribute as CFString, &children) }
            guard let item = (children as? [AXUIElement])?.first else {
                DebugLog.write("debug: menu bar item not found")
                return
            }
            // Pressing it through accessibility is refused, so click its centre.
            var posValue: CFTypeRef?, sizeValue: CFTypeRef?
            AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &posValue)
            AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &sizeValue)
            var pos = CGPoint.zero, size = CGSize.zero
            if let posValue { AXValueGetValue(posValue as! AXValue, .cgPoint, &pos) }
            if let sizeValue { AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) }
            let center = CGPoint(x: pos.x + size.width / 2, y: pos.y + size.height / 2)
            for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: center, mouseButton: .left)?.post(tap: .cghidEventTap)
                usleep(60_000)
            }
            DispatchQueue.main.async { Self.cycleTabs() }
        }
    }

    private static func cycleTabs() {
        do {
            let steps: [MenuView.Tab] = [.home, .settings, .home, .settings, .home]
            for (n, tab) in steps.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2 * Double(n + 1)) {
                    NotificationCenter.default.post(name: MenuView.debugTab, object: tab)
                    // Sample right after the switch to catch any in-between size.
                    for ms in [0, 16, 33, 50, 100, 200, 400] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(ms)) {
                            Self.logPanelFrame(tab, at: ms)
                        }
                    }
                }
            }
        }
    }

    private static func logPanelFrame(_ tab: MenuView.Tab, at ms: Int = 0) {
        let panels = NSApp.windows.filter { $0.isVisible && $0.frame.width > 200 }
        let screenTop = NSScreen.main?.frame.maxY ?? 0
        for w in panels {
            let f = w.frame
            DebugLog.write(String(format: "debug: %@ +%dms panel top=%.0f h=%.0f", tab.rawValue, ms,
                                  screenTop - f.maxY, f.height))
        }
    }
    #endif

    func applicationWillTerminate(_ notification: Notification) {
        TouchEngine.shared.stop()
        PointerBlocker.remove()
        Dimmer.restoreAll()
    }
}
