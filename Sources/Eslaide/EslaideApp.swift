import AppKit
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
    func applicationDidFinishLaunching(_ notification: Notification) {
        Snapshot.runIfRequested()
        DebugLog.write("launch \(Updater.currentVersion) from \(Bundle.main.bundlePath) trusted=\(MediaKeys.trusted)")
        NSApp.setActivationPolicy(.accessory)
        AppState.shared.refresh()
        TouchEngine.shared.start()
        setUpAccessibility()
        Dimmer.reapplyAll()
        Updater.shared.start()

        // A monitor was plugged in or out: work out each display's brightness method again.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in
            Displays.reset()
            Dimmer.reapplyAll()
        }

        // The trackpad stops reporting after sleep; pick it back up on wake.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                TouchEngine.shared.restart()
                Dimmer.reapplyAll()
            }
        }
    }

    /// Ask once for Accessibility, then keep checking until it is granted so the
    /// system HUD and pointer blocking switch on without a relaunch.
    private func setUpAccessibility() {
        if MediaKeys.trusted {
            PointerBlocker.installIfPossible()
            return
        }
        MediaKeys.requestPermission()
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { timer in
            guard MediaKeys.trusted else { return }
            timer.invalidate()
            AppState.shared.accessibilityGranted = true
            PointerBlocker.installIfPossible()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        TouchEngine.shared.stop()
        Dimmer.restoreAll()
    }
}
