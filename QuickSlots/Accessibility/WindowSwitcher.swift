import AppKit
import ApplicationServices
import Foundation

/// High-speed (<50 ms) app activator and Accessibility-backed window cycler.
/// Handles launching closed apps, unhiding hidden apps, unminimizing windows,
/// full-screen Spaces, multi-monitor setups, and graceful degradation without Accessibility.
@MainActor
public final class WindowSwitcher {
    private let workspace: NSWorkspace
    private let accessibilityManager: AccessibilityManager

    // Tracks multi-window cycling order so 3+ window apps cycle A -> B -> C -> A
    // instead of ping-ponging between the top two z-ordered windows.
    private var lastCycledPID: pid_t?
    private var lastCycleTime: Date = .distantPast
    private var cycleSnapshot: [AXUIElement] = []
    private var cycleIndex: Int = 0
    private let cycleResetInterval: TimeInterval = 5.0

    public init(
        workspace: NSWorkspace = .shared,
        accessibilityManager: AccessibilityManager
    ) {
        self.workspace = workspace
        self.accessibilityManager = accessibilityManager
    }

    /// Activates the app for `bundleIdentifier`.
    /// - If not running: launches it via `NSWorkspace.openApplication`.
    /// - If running and already frontmost (and `cycleIfFrontmost == true`): cycles its windows via AX API.
    /// - If running and in background / hidden / minimized: unhides, activates, and restores minimized windows if needed.
    public func switchToApp(bundleIdentifier: String, cycleIfFrontmost: Bool = true) {
        guard !bundleIdentifier.isEmpty else { return }

        let runningApp = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleIdentifier)
            .first { !$0.isTerminated }

        guard let app = runningApp else {
            resetCycleState()
            launchApplication(bundleIdentifier: bundleIdentifier)
            return
        }

        let frontmost = workspace.frontmostApplication
        let isAlreadyFrontmost = (frontmost?.processIdentifier == app.processIdentifier) && !app.isHidden

        if isAlreadyFrontmost && cycleIfFrontmost {
            cycleWindows(of: app)
        } else {
            resetCycleState()
            activateRunningApp(app)
        }
    }

    /// Launches a closed app by bundle identifier.
    private func launchApplication(bundleIdentifier: String) {
        guard let appURL = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.hidesOthers = false
        workspace.openApplication(at: appURL, configuration: configuration) { _, _ in }
    }

    /// Activates a running app, unhiding if hidden and unminimizing if all windows are minimized.
    private func activateRunningApp(_ app: NSRunningApplication) {
        if app.isHidden {
            app.unhide()
        }

        let hasAX = accessibilityManager.refreshStatus()
        var restoredMinimizedWindow: AXUIElement?

        if hasAX {
            let windows = standardWindows(for: app.processIdentifier)
            let visibleWindows = windows.filter { !isWindowMinimized($0) }
            if visibleWindows.isEmpty, let firstMinimized = windows.first {
                unminimizeAndRaise(firstMinimized)
                restoredMinimizedWindow = firstMinimized
            }
        }

        // Activate across Spaces / full-screen windows.
        forceActivate(app)

        if let restored = restoredMinimizedWindow {
            // Ensure keyboard focus lands on the newly restored window.
            raiseWindow(restored)
        }
    }

    /// Cycles through all standard windows of an already-frontmost application.
    /// Degrades gracefully to app-level re-activation when Accessibility permission is not granted.
    private func cycleWindows(of app: NSRunningApplication) {
        guard accessibilityManager.refreshStatus() else {
            forceActivate(app)
            return
        }

        let pid = app.processIdentifier
        let currentWindows = standardWindows(for: pid)
        guard !currentWindows.isEmpty else {
            forceActivate(app)
            return
        }

        // Single window: if minimized, unminimize and raise it; otherwise just ensure focus.
        if currentWindows.count == 1 {
            let onlyWindow = currentWindows[0]
            if isWindowMinimized(onlyWindow) {
                unminimizeAndRaise(onlyWindow)
            } else {
                raiseWindow(onlyWindow)
            }
            forceActivate(app)
            return
        }

        let now = Date()
        let isContinuingCycle =
            lastCycledPID == pid
            && now.timeIntervalSince(lastCycleTime) <= cycleResetInterval
            && cycleSnapshot.count == currentWindows.count

        if !isContinuingCycle {
            cycleSnapshot = currentWindows
            cycleIndex = 0
            lastCycledPID = pid
        }

        // Advance to the next window in the snapshot (wrapping around).
        cycleIndex = (cycleIndex + 1) % cycleSnapshot.count
        lastCycleTime = now

        let candidate = cycleSnapshot[cycleIndex]
        // Match against live AX elements in case references shifted; fall back to currentWindows[1].
        let targetWindow = currentWindows.first(where: { CFEqual($0, candidate) })
            ?? currentWindows[min(1, currentWindows.count - 1)]

        if isWindowMinimized(targetWindow) {
            unminimizeAndRaise(targetWindow)
        } else {
            raiseWindow(targetWindow)
        }

        // Re-activating ensures macOS switches Spaces/displays when the target window lives on another Space.
        forceActivate(app)
    }

    private func forceActivate(_ app: NSRunningApplication) {
        if #available(macOS 14.0, *) {
            // Try modern activation first, plus ignoringOtherApps fallback so background LSUIElement triggers reliably focus.
            if !app.activate(options: [.activateIgnoringOtherApps]) {
                app.activate()
            }
        } else {
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    private func resetCycleState() {
        lastCycledPID = nil
        cycleSnapshot.removeAll(keepingCapacity: false)
        cycleIndex = 0
    }

    // MARK: - Accessibility Window Helpers

    private func standardWindows(for pid: pid_t) -> [AXUIElement] {
        let appElement = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value)
        guard result == .success, let rawWindows = value as? [AXUIElement] else {
            return []
        }

        return rawWindows.filter { window in
            isEligibleWindow(window)
        }
    }

    private func isEligibleWindow(_ window: AXUIElement) -> Bool {
        // Confirm AXWindow role.
        if let role = stringAttribute(kAXRoleAttribute, of: window),
           role != (kAXWindowRole as String) {
            return false
        }

        // Filter out non-standard helper/overlay/desktop windows when subrole is available.
        if let subrole = stringAttribute(kAXSubroleAttribute, of: window) {
            let allowedSubroles: Set<String> = [
                kAXStandardWindowSubrole as String,
                kAXDialogSubrole as String,
                kAXFloatingWindowSubrole as String,
            ]
            if !allowedSubroles.contains(subrole) {
                return false
            }
        }

        // Minimized windows may report zero or offscreen size, so always keep minimized standard windows.
        if isWindowMinimized(window) {
            return true
        }

        // Skip tiny invisible utility windows (e.g., 0x0 or 1x1 Space transition helpers).
        if let size = sizeAttribute(of: window), (size.width < 40 || size.height < 40) {
            return false
        }

        return true
    }

    private func isWindowMinimized(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &value)
        guard status == .success, let number = value as? NSNumber else {
            return false
        }
        return number.boolValue
    }

    private func unminimizeAndRaise(_ window: AXUIElement) {
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        raiseWindow(window)
    }

    private func raiseWindow(_ window: AXUIElement) {
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    }

    private func stringAttribute(_ attribute: String, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success else { return nil }
        return value as? String
    }

    private func sizeAttribute(of element: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &value)
        guard status == .success, let cfVal = value, CFGetTypeID(cfVal) == AXValueGetTypeID() else {
            return nil
        }
        // Safe cast verified by CFGetTypeID above.
        let axValue = unsafeBitCast(cfVal, to: AXValue.self)
        var size = CGSize.zero
        guard AXValueGetValue(axValue, .cgSize, &size) else { return nil }
        return size
    }
}
