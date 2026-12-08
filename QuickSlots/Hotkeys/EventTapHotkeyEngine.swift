import ApplicationServices
import Foundation

/// Low-latency CGEventTap hotkey engine used for modifiers that Carbon cannot distinguish
/// (specifically Right Command via `NX_DEVICERCMDKEYMASK`).
@MainActor
public final class EventTapHotkeyEngine {
    private final class TapState: @unchecked Sendable {
        var modifier: ModifierOption = .rightCommand
        var popoverKeyCode: UInt32 = PopoverKeyOption.space.keyCode
        var miniSwitcherEnabled: Bool = true
        var tapPort: CFMachPort?
        var onAction: ((HotkeyAction) -> Void)?
    }

    private let state = TapState()
    private var runLoopSource: CFRunLoopSource?

    public var onAction: ((HotkeyAction) -> Void)? {
        didSet { state.onAction = onAction }
    }

    public init() {}

    deinit {
        if let port = state.tapPort {
            CGEvent.tapEnable(tap: port, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    /// Starts or updates the CGEventTap. Returns `false` if Accessibility permission is unavailable.
    @discardableResult
    public func start(
        modifier: ModifierOption,
        popoverKey: PopoverKeyOption,
        miniSwitcherEnabled: Bool
    ) -> Bool {
        stop()

        state.modifier = modifier
        state.popoverKeyCode = popoverKey.keyCode
        state.miniSwitcherEnabled = miniSwitcherEnabled

        let eventMask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let userInfo = Unmanaged.passUnretained(state).toOpaque()

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else {
                return Unmanaged.passUnretained(event)
            }
            let tapState = Unmanaged<TapState>.fromOpaque(userInfo).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let port = tapState.tapPort {
                    CGEvent.tapEnable(tap: port, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }

            guard type == .keyDown else {
                return Unmanaged.passUnretained(event)
            }

            let rawFlags = event.flags.rawValue
            let keyCode = UInt32(event.getIntegerValueField(.keyboardEventKeycode))

            // 1. Check Tab for mini switcher (allow Shift for reverse cycling).
            if tapState.miniSwitcherEnabled,
               keyCode == KeyCodes.tab,
               tapState.modifier.matches(rawFlags: rawFlags, allowShift: true) {
                let reverse = tapState.modifier != .hyper && event.flags.contains(.maskShift)
                let handler = tapState.onAction
                DispatchQueue.main.async {
                    handler?(.miniSwitcherStep(reverse: reverse))
                }
                return nil
            }

            // 2. Exact modifier match for slots 1...9 and popover toggle.
            guard tapState.modifier.matches(rawFlags: rawFlags, allowShift: false) else {
                return Unmanaged.passUnretained(event)
            }

            if let slot = KeyCodes.digitByKeyCode[keyCode] {
                let handler = tapState.onAction
                DispatchQueue.main.async {
                    handler?(.activateSlot(slot))
                }
                return nil
            }

            if keyCode == tapState.popoverKeyCode {
                let handler = tapState.onAction
                DispatchQueue.main.async {
                    handler?(.togglePopover)
                }
                return nil
            }

            return Unmanaged.passUnretained(event)
        }

        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: callback,
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        state.tapPort = port
        runLoopSource = source
        return true
    }

    public func stop() {
        if let port = state.tapPort {
            CGEvent.tapEnable(tap: port, enable: false)
            state.tapPort = nil
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
    }
}
