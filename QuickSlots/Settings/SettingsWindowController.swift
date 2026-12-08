import AppKit
import SwiftUI

/// Hosts the SwiftUI SettingsView in a reusable native macOS NSWindow.
@MainActor
public final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    private let settingsStore: SettingsStore
    private let slotStore: SlotStore
    private let accessibilityManager: AccessibilityManager
    private let hotkeyManager: GlobalHotkeyManager
    private let launchAtLoginManager: LaunchAtLoginManager

    public init(
        settingsStore: SettingsStore,
        slotStore: SlotStore,
        accessibilityManager: AccessibilityManager,
        hotkeyManager: GlobalHotkeyManager,
        launchAtLoginManager: LaunchAtLoginManager
    ) {
        self.settingsStore = settingsStore
        self.slotStore = slotStore
        self.accessibilityManager = accessibilityManager
        self.hotkeyManager = hotkeyManager
        self.launchAtLoginManager = launchAtLoginManager
        super.init()
    }

    public func show() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = SettingsView(
            settingsStore: settingsStore,
            slotStore: slotStore,
            accessibilityManager: accessibilityManager,
            hotkeyManager: hotkeyManager,
            launchAtLoginManager: launchAtLoginManager
        )

        let hosting = NSHostingController(rootView: rootView)
        let win = NSWindow(contentViewController: hosting)
        win.title = "QuickSlots Settings"
        win.styleMask = [.titled, .closable]
        win.isReleasedWhenClosed = false
        win.center()
        win.delegate = self

        self.window = win
        accessibilityManager.beginObservingWhileWindowVisible()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func windowWillClose(_ notification: Notification) {
        accessibilityManager.endObservingWhileWindowVisible()
        window = nil
    }
}
