import AppKit
import ApplicationServices
import Combine
import Foundation

/// Manages macOS Accessibility permission checking, prompting, and status updates
/// with zero background polling when no permission UI is visible.
@MainActor
public final class AccessibilityManager: ObservableObject {
    @Published public private(set) var isTrusted: Bool

    private var activeWatchersCount = 0
    private var pollTimer: Timer?

    /// Invoked whenever trust transitions from false -> true.
    public var onPermissionGranted: (() -> Void)?

    public init() {
        self.isTrusted = AXIsProcessTrusted()
    }

    deinit {
        pollTimer?.invalidate()
    }

    /// Re-checks `AXIsProcessTrusted()` immediately.
    @discardableResult
    public func refreshStatus() -> Bool {
        let nowTrusted = AXIsProcessTrusted()
        let wasTrusted = isTrusted
        if nowTrusted != isTrusted {
            isTrusted = nowTrusted
        }
        if !wasTrusted && nowTrusted {
            onPermissionGranted?()
        }
        return nowTrusted
    }

    /// Triggers the native macOS Accessibility prompt via `AXIsProcessTrustedWithOptions`.
    @discardableResult
    public func requestPermissionPrompt() -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": kCFBooleanTrue as Any] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        let wasTrusted = isTrusted
        isTrusted = trusted
        if !wasTrusted && trusted {
            onPermissionGranted?()
        }
        return trusted
    }

    /// Opens System Settings directly to Privacy & Security -> Accessibility.
    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Starts lightweight polling (1s) *only* while an Onboarding or Settings window is visible,
    /// so idle CPU stays near 0% during normal use.
    public func beginObservingWhileWindowVisible() {
        activeWatchersCount += 1
        refreshStatus()
        guard !isTrusted, pollTimer == nil else { return }

        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.refreshStatus() {
                    self.stopTimer()
                }
            }
        }
    }

    /// Stops polling once Onboarding/Settings windows close.
    public func endObservingWhileWindowVisible() {
        activeWatchersCount = max(0, activeWatchersCount - 1)
        if activeWatchersCount == 0 {
            stopTimer()
        }
    }

    private func stopTimer() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}
