import AppKit
import Foundation

/// Manages the menu bar NSStatusItem, dynamic active-slot badge, right-click context menu,
/// and the ~280px NSPopover.
@MainActor
public final class StatusBarController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var clickOutsideMonitor: Any?

    public var onPopoverWillOpen: (() -> Void)?
    public var onPopoverDidClose: (() -> Void)?
    public var onOpenSettings: (() -> Void)?
    public var onOpenOnboarding: (() -> Void)?
    public var onSetSlotMode: ((SlotMode) -> Void)?
    public var onQuit: (() -> Void)?

    public var currentSlotMode: SlotMode = .pinned
    public var isAccessibilityTrusted: Bool = false

    public var isPopoverShown: Bool {
        popover.isShown
    }

    public init(contentViewController: NSViewController) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        popover.contentViewController = contentViewController
        popover.contentSize = NSSize(width: 284, height: 510)
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        configureStatusButton()
        updateBadge(activeSlot: nil, showBadge: false)
    }

    deinit {
        if let monitor = clickOutsideMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "QuickSlots — Instant 1–9 App Switcher"
    }

    /// Updates the menu bar icon and optional active slot badge (e.g., "3").
    public func updateBadge(activeSlot: Int?, showBadge: Bool) {
        guard let button = statusItem.button else { return }

        let iconConfig = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
        let image = NSImage(
            systemSymbolName: "square.grid.3x3.topleft.filled",
            accessibilityDescription: "QuickSlots"
        )?.withSymbolConfiguration(iconConfig)
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading

        if showBadge, let activeSlot {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            ]
            button.attributedTitle = NSAttributedString(string: " \(activeSlot)", attributes: attributes)
        } else {
            button.attributedTitle = NSAttributedString(string: "")
        }
    }

    // MARK: - Popover Control

    public func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            openPopover()
        }
    }

    public func openPopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.contentViewController?.view.window?.makeKey()
            return
        }

        onPopoverWillOpen?()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        installClickOutsideMonitor()
    }

    public func closePopover() {
        guard popover.isShown else { return }
        popover.performClose(nil)
        removeClickOutsideMonitor()
    }

    // MARK: - Actions & Context Menu

    @objc private func handleStatusButtonClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }

        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            closePopover()
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showContextMenu() {
        guard let button = statusItem.button else { return }
        let menu = NSMenu()

        let openItem = NSMenuItem(title: "Open QuickSlots", action: #selector(menuOpenPopover), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        menu.addItem(.separator())

        let modeMenu = NSMenu()
        for mode in SlotMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(menuSelectMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (mode == currentSlotMode) ? .on : .off
            modeMenu.addItem(item)
        }
        let modeParent = NSMenuItem(title: "Slot Mode", action: nil, keyEquivalent: "")
        modeParent.submenu = modeMenu
        menu.addItem(modeParent)

        if !isAccessibilityTrusted {
            let axItem = NSMenuItem(title: "Grant Accessibility Access…", action: #selector(menuOpenOnboarding), keyEquivalent: "")
            axItem.target = self
            menu.addItem(axItem)
        }

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit QuickSlots", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuOpenPopover() {
        openPopover()
    }

    @objc private func menuSelectMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = SlotMode(rawValue: raw) else { return }
        onSetSlotMode?(mode)
    }

    @objc private func menuOpenSettings() {
        onOpenSettings?()
    }

    @objc private func menuOpenOnboarding() {
        onOpenOnboarding?()
    }

    @objc private func menuQuit() {
        onQuit?()
    }

    // MARK: - NSPopoverDelegate & Outside Click Dismiss

    public func popoverDidClose(_ notification: Notification) {
        removeClickOutsideMonitor()
        onPopoverDidClose?()
    }

    private func installClickOutsideMonitor() {
        removeClickOutsideMonitor()
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopover()
            }
        }
    }

    private func removeClickOutsideMonitor() {
        if let monitor = clickOutsideMonitor {
            NSEvent.removeMonitor(monitor)
            clickOutsideMonitor = nil
        }
    }
}
