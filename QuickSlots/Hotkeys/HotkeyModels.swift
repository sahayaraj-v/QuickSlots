import Carbon
import Foundation

/// Global modifier choices supported by QuickSlots.
public enum ModifierOption: String, CaseIterable, Codable, Identifiable, Sendable {
    case option
    case control
    case rightCommand
    case hyper

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .option: return "Option (⌥)"
        case .control: return "Control (⌃)"
        case .rightCommand: return "Right Command (Right ⌘)"
        case .hyper: return "Hyper (⌃⌥⇧⌘)"
        }
    }

    public var symbol: String {
        switch self {
        case .option: return "⌥"
        case .control: return "⌃"
        case .rightCommand: return "R⌘"
        case .hyper: return "⌃⌥⇧⌘"
        }
    }

    /// Carbon modifier bitmask used by `RegisterEventHotKey` (nil when CGEventTap is required).
    public var carbonModifiers: UInt32? {
        switch self {
        case .option:
            return UInt32(optionKey)
        case .control:
            return UInt32(controlKey)
        case .rightCommand:
            // Carbon RegisterEventHotKey cannot distinguish Right Command from Left Command;
            // handled via CGEventTap inspecting NX_DEVICERCMDKEYMASK.
            return nil
        case .hyper:
            return UInt32(controlKey | optionKey | shiftKey | cmdKey)
        }
    }

    /// Whether this modifier requires an active Accessibility CGEventTap.
    public var requiresEventTap: Bool {
        self == .rightCommand
    }

    /// Device-independent CGEventFlags required for this modifier.
    public var cgEventFlags: CGEventFlags {
        switch self {
        case .option:
            return .maskAlternate
        case .control:
            return .maskControl
        case .rightCommand:
            return .maskCommand
        case .hyper:
            return [.maskControl, .maskAlternate, .maskShift, .maskCommand]
        }
    }

    /// NSEvent.ModifierFlags equivalent for UI/event monitoring.
    public var nsModifierMask: UInt {
        switch self {
        case .option:
            return 1 << 19 // NSEvent.ModifierFlags.option
        case .control:
            return 1 << 18 // NSEvent.ModifierFlags.control
        case .rightCommand:
            return 1 << 20 // NSEvent.ModifierFlags.command
        case .hyper:
            return (1 << 18) | (1 << 19) | (1 << 17) | (1 << 20)
        }
    }

    /// Checks whether raw CGEventFlags match this modifier (ignoring caps lock, numeric pad, fn, and optional shift).
    public func matches(rawFlags: UInt64, allowShift: Bool = false) -> Bool {
        // NX_DEVICERCMDKEYMASK = 0x00000010, NX_DEVICELCMDKEYMASK = 0x00000008
        let rightCmdDeviceMask: UInt64 = 0x0000_0010
        let flags = CGEventFlags(rawValue: rawFlags)

        var relevantMask: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        if allowShift && self != .hyper {
            relevantMask.remove(.maskShift)
        }
        let filtered = flags.intersection(relevantMask)

        switch self {
        case .option:
            return filtered == .maskAlternate
        case .control:
            return filtered == .maskControl
        case .rightCommand:
            return filtered == .maskCommand && (rawFlags & rightCmdDeviceMask) != 0
        case .hyper:
            return filtered == [.maskControl, .maskAlternate, .maskShift, .maskCommand]
        }
    }

    /// Checks whether the modifier key(s) are currently still held down (used for HUD release detection).
    public func isHeld(rawFlags: UInt64) -> Bool {
        let rightCmdDeviceMask: UInt64 = 0x0000_0010
        let flags = CGEventFlags(rawValue: rawFlags)

        switch self {
        case .option:
            return flags.contains(.maskAlternate)
        case .control:
            return flags.contains(.maskControl)
        case .rightCommand:
            return flags.contains(.maskCommand) && (rawFlags & rightCmdDeviceMask) != 0
        case .hyper:
            return flags.contains([.maskControl, .maskAlternate, .maskShift, .maskCommand])
        }
    }
}

/// Configurable trigger key for opening the popover (combined with the active ModifierOption).
public enum PopoverKeyOption: String, CaseIterable, Codable, Identifiable, Sendable {
    case space
    case keyQ
    case keyP
    case keyK
    case keyS
    case keyGrave

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .space: return "Space"
        case .keyQ: return "Q"
        case .keyP: return "P"
        case .keyK: return "K"
        case .keyS: return "S"
        case .keyGrave: return "`"
        }
    }

    public var symbol: String {
        switch self {
        case .space: return "Space"
        case .keyQ: return "Q"
        case .keyP: return "P"
        case .keyK: return "K"
        case .keyS: return "S"
        case .keyGrave: return "`"
        }
    }

    public var keyCode: UInt32 {
        switch self {
        case .space: return UInt32(kVK_Space)
        case .keyQ: return UInt32(kVK_ANSI_Q)
        case .keyP: return UInt32(kVK_ANSI_P)
        case .keyK: return UInt32(kVK_ANSI_K)
        case .keyS: return UInt32(kVK_ANSI_S)
        case .keyGrave: return UInt32(kVK_ANSI_Grave)
        }
    }
}

/// Virtual key codes for digits 1-9 and Tab.
public enum KeyCodes {
    public static let digits: [Int: UInt32] = [
        1: UInt32(kVK_ANSI_1),
        2: UInt32(kVK_ANSI_2),
        3: UInt32(kVK_ANSI_3),
        4: UInt32(kVK_ANSI_4),
        5: UInt32(kVK_ANSI_5),
        6: UInt32(kVK_ANSI_6),
        7: UInt32(kVK_ANSI_7),
        8: UInt32(kVK_ANSI_8),
        9: UInt32(kVK_ANSI_9),
    ]

    public static let digitByKeyCode: [UInt32: Int] = Dictionary(
        uniqueKeysWithValues: digits.map { ($1, $0) }
    )

    public static let tab: UInt32 = UInt32(kVK_Tab)
    public static let escape: UInt32 = UInt32(kVK_Escape)
}

/// High-level semantic action triggered by a global hotkey.
public enum HotkeyAction: Equatable, Sendable {
    case activateSlot(Int)        // 1...9
    case togglePopover
    case miniSwitcherStep(reverse: Bool)
}
