import AppKit
import SwiftUI

/// First-run window clearly explaining why Accessibility permission is requested
/// and letting the user grant it or continue with app-level switching.
@MainActor
public final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let accessibilityManager: AccessibilityManager
    private let onComplete: () -> Void

    public init(accessibilityManager: AccessibilityManager, onComplete: @escaping () -> Void) {
        self.accessibilityManager = accessibilityManager
        self.onComplete = onComplete
        super.init()
    }

    public func show() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = OnboardingView(
            accessibilityManager: accessibilityManager,
            onDismiss: { [weak self] in
                self?.closeAndFinish()
            }
        )

        let hosting = NSHostingController(rootView: contentView)
        let win = NSWindow(contentViewController: hosting)
        win.title = "Welcome to QuickSlots"
        win.styleMask = [.titled, .closable]
        win.isReleasedWhenClosed = false
        win.center()
        win.delegate = self

        self.window = win
        accessibilityManager.beginObservingWhileWindowVisible()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func closeAndFinish() {
        window?.close()
        onComplete()
    }

    public func windowWillClose(_ notification: Notification) {
        accessibilityManager.endObservingWhileWindowVisible()
        window = nil
    }
}

private struct OnboardingView: View {
    @ObservedObject var accessibilityManager: AccessibilityManager
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to QuickSlots")
                        .font(.title2.bold())
                    Text("Instant 1–9 app & window switching from your menu bar.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("Accessibility Permission (Recommended)")
                    .font(.headline)

                Text("QuickSlots runs 100% locally with zero network access or telemetry. Granting Accessibility permission unlocks:")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    Label("Cycle between multiple windows of the active app (press same hotkey again)", systemImage: "macwindow.on.rectangle")
                    Label("Automatically restore minimized windows when switching", systemImage: "arrow.up.left.and.arrow.down.right")
                    Label("Optional Right Command (Right ⌘) modifier key support", systemImage: "command")
                }
                .font(.callout)

                Text("Without Accessibility permission, QuickSlots still switches between apps and launches closed apps cleanly.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }

            HStack(spacing: 8) {
                Circle()
                    .fill(accessibilityManager.isTrusted ? Color.green : Color.orange)
                    .frame(width: 9, height: 9)
                Text(accessibilityManager.isTrusted ? "Accessibility permission granted!" : "Accessibility permission not yet granted")
                    .font(.callout.weight(.medium))
            }
            .padding(.vertical, 4)

            HStack {
                if !accessibilityManager.isTrusted {
                    Button("Grant Accessibility Access") {
                        accessibilityManager.requestPermissionPrompt()
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Open System Settings") {
                        accessibilityManager.openAccessibilitySettings()
                    }
                }

                Spacer()

                Button(accessibilityManager.isTrusted ? "Get Started" : "Continue Without It") {
                    onDismiss()
                }
                .buttonStyle(.bordered)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 480)
    }
}
