import AppKit

/// Entry point for QuickSlots. Uses pure AppKit bootstrap so there is no unwanted default
/// SwiftUI window on launch while keeping SwiftUI views inside the popover, HUD, and Settings window.
@main
enum QuickSlotsMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
