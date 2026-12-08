import AppKit

/// Application delegate configuring QuickSlots as a pure menu-bar (`LSUIElement`) app.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: AppCoordinator?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure no Dock icon even when launched directly outside a bundled Info.plist.
        NSApp.setActivationPolicy(.accessory)
        coordinator = AppCoordinator()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        coordinator?.stop()
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
