import AppKit
import Carbon
import SwiftUI

/// Controls the floating, non-activating Mini Cmd+Tab HUD (`⌥Tab` by default).
/// Cycles ONLY through occupied slots; releasing the active modifier focuses the highlighted app.
@MainActor
public final class MiniSwitcherController {
    private let slotStore: SlotStore
    private let appCatalog: AppCatalog
    private let settingsStore: SettingsStore

    private var state = MiniSwitcherState()
    private var panel: NSPanel?
    private var hostingController: NSHostingController<MiniSwitcherHUDView>?

    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var releaseWatchdogTimer: Timer?

    public var onCommitBundleID: ((String) -> Void)?

    public init(
        slotStore: SlotStore,
        appCatalog: AppCatalog,
        settingsStore: SettingsStore
    ) {
        self.slotStore = slotStore
        self.appCatalog = appCatalog
        self.settingsStore = settingsStore
    }

    deinit {
        if let m = globalFlagsMonitor { NSEvent.removeMonitor(m) }
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m) }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m) }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m) }
        releaseWatchdogTimer?.invalidate()
    }

    public var isVisible: Bool { state.isVisible }

    /// Called on each `<modifier>+Tab` (or `<modifier>+Shift+Tab`) press.
    public func handleStep(reverse: Bool) {
        if !state.isVisible {
            let started = state.begin(
                occupiedSlots: slotStore.occupiedSlots,
                currentFrontmostBundleID: appCatalog.frontmostBundleIdentifier,
                reverse: reverse
            )
            guard started else { return }
            showPanel()
            installActiveMonitors()
        } else {
            state.step(reverse: reverse)
            renderHUD()
        }
    }

    public func cancel() {
        guard state.isVisible else { return }
        state.reset()
        hidePanel()
    }

    private func commitSelection() {
        guard state.isVisible else { return }
        let targetBundleID = state.commit()
        hidePanel()
        if let targetBundleID {
            onCommitBundleID?(targetBundleID)
        }
    }

    private func commitSlot(at index: Int) {
        guard state.isVisible, state.slots.indices.contains(index) else { return }
        let targetBundleID = state.slots[index].bundleIdentifier
        state.reset()
        hidePanel()
        if let targetBundleID {
            onCommitBundleID?(targetBundleID)
        }
    }

    // MARK: - Panel Rendering

    private func showPanel() {
        let view = buildHUDView()
        let hosting = NSHostingController(rootView: view)
        hostingController = hosting

        let hudPanel: NSPanel
        if let existing = panel {
            hudPanel = existing
            hudPanel.contentViewController = hosting
        } else {
            hudPanel = NSPanel(
                contentRect: .zero,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            hudPanel.isFloatingPanel = true
            hudPanel.level = .statusBar
            hudPanel.backgroundColor = .clear
            hudPanel.isOpaque = false
            hudPanel.hasShadow = false
            hudPanel.hidesOnDeactivate = false
            hudPanel.collectionBehavior = [
                .canJoinAllSpaces,
                .fullScreenAuxiliary,
                .transient,
                .ignoresCycle,
            ]
            hudPanel.contentViewController = hosting
            panel = hudPanel
        }

        hosting.view.layoutSubtreeIfNeeded()
        let fittingSize = hosting.view.fittingSize
        hudPanel.setContentSize(fittingSize)
        centerPanelOnActiveScreen(hudPanel, size: fittingSize)
        hudPanel.orderFrontRegardless()
    }

    private func renderHUD() {
        hostingController?.rootView = buildHUDView()
        if let panel, let view = hostingController?.view {
            view.layoutSubtreeIfNeeded()
            let fittingSize = view.fittingSize
            panel.setContentSize(fittingSize)
            centerPanelOnActiveScreen(panel, size: fittingSize)
        }
    }

    private func hidePanel() {
        removeActiveMonitors()
        panel?.orderOut(nil)
    }

    private func buildHUDView() -> MiniSwitcherHUDView {
        let items: [MiniSwitcherHUDItem] = state.slots.compactMap { slot in
            guard let bundleID = slot.bundleIdentifier else { return nil }
            let entry = appCatalog.entry(for: bundleID)
            return MiniSwitcherHUDItem(
                slotNumber: slot.slotNumber,
                bundleIdentifier: bundleID,
                name: entry.name,
                icon: appCatalog.icon(for: bundleID),
                isRunning: entry.isRunning
            )
        }

        return MiniSwitcherHUDView(
            items: items,
            selectedIndex: state.selectedIndex,
            modifierSymbol: settingsStore.modifier.symbol,
            onSelectIndex: { [weak self] index in
                self?.commitSlot(at: index)
            }
        )
    }

    private func centerPanelOnActiveScreen(_ panel: NSPanel, size: NSSize) {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let visibleFrame = screen?.visibleFrame else { return }

        let origin = NSPoint(
            x: visibleFrame.midX - size.width / 2,
            y: visibleFrame.midY - size.height / 2
        )
        panel.setFrameOrigin(origin)
    }

    // MARK: - Modifier Release & Cancel Monitors (Active ONLY while HUD is open)

    private func installActiveMonitors() {
        removeActiveMonitors()
        let activeModifier = settingsStore.modifier

        let checkModifierRelease: () -> Void = { [weak self] in
            guard let self, self.state.isVisible else { return }
            let rawFlags = CGEventSource.flagsState(.combinedSessionState).rawValue
            if !activeModifier.isHeld(rawFlags: rawFlags) {
                self.commitSelection()
            }
        }

        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { _ in
            Task { @MainActor in checkModifierRelease() }
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            Task { @MainActor in checkModifierRelease() }
            return event
        }

        let handleKey: (UInt16) -> Bool = { [weak self] keyCode in
            guard let self, self.state.isVisible else { return false }
            switch UInt32(keyCode) {
            case UInt32(kVK_Escape):
                self.cancel()
                return true
            case UInt32(kVK_RightArrow), UInt32(kVK_DownArrow):
                self.state.step(reverse: false)
                self.renderHUD()
                return true
            case UInt32(kVK_LeftArrow), UInt32(kVK_UpArrow):
                self.state.step(reverse: true)
                self.renderHUD()
                return true
            case UInt32(kVK_Return), UInt32(kVK_ANSI_KeypadEnter):
                self.commitSelection()
                return true
            default:
                return false
            }
        }

        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            let code = event.keyCode
            Task { @MainActor in _ = handleKey(code) }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handleKey(event.keyCode) ? nil : event
        }

        // Lightweight safety watchdog strictly while HUD is visible so releasing the modifier
        // inside a secure-input field never leaves the HUD stuck on screen.
        releaseWatchdogTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { _ in
            Task { @MainActor in checkModifierRelease() }
        }
    }

    private func removeActiveMonitors() {
        if let m = globalFlagsMonitor { NSEvent.removeMonitor(m); globalFlagsMonitor = nil }
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m); localFlagsMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
        releaseWatchdogTimer?.invalidate()
        releaseWatchdogTimer = nil
    }
}
