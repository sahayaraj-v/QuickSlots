import Combine
import Foundation

/// Unified global hotkey coordinator choosing between Carbon `RegisterEventHotKey`
/// (Option, Control, Hyper) and `CGEventTap` (Right Command).
@MainActor
public final class GlobalHotkeyManager: ObservableObject {
    @Published public private(set) var registrationWarning: String?

    private let carbonEngine = CarbonHotkeyEngine()
    private let eventTapEngine = EventTapHotkeyEngine()

    public var onAction: ((HotkeyAction) -> Void)? {
        didSet {
            carbonEngine.onAction = onAction
            eventTapEngine.onAction = onAction
        }
    }

    public init() {}

    /// Re-registers all hotkeys for the given configuration.
    public func configure(
        modifier: ModifierOption,
        popoverKey: PopoverKeyOption,
        miniSwitcherEnabled: Bool
    ) {
        carbonEngine.unregisterAll()
        eventTapEngine.stop()
        registrationWarning = nil

        if modifier.requiresEventTap {
            let started = eventTapEngine.start(
                modifier: modifier,
                popoverKey: popoverKey,
                miniSwitcherEnabled: miniSwitcherEnabled
            )
            if !started {
                registrationWarning = "Right Command requires Accessibility permission. Grant permission in System Settings or choose another modifier."
            }
        } else {
            let allRegistered = carbonEngine.register(
                modifier: modifier,
                popoverKey: popoverKey,
                miniSwitcherEnabled: miniSwitcherEnabled
            )
            if !allRegistered {
                registrationWarning = "Some shortcuts may conflict with another app or macOS system shortcut."
            }
        }
    }

    public func unregisterAll() {
        carbonEngine.unregisterAll()
        eventTapEngine.stop()
    }
}
