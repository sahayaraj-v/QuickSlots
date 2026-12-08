import Combine
import Foundation

/// Slot behavior mode.
public enum SlotMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case pinned
    case auto

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pinned: return "Pinned"
        case .auto: return "Auto (MRU)"
        }
    }

    public var descriptionText: String {
        switch self {
        case .pinned:
            return "Slots are fixed by app bundle ID and persist across restarts."
        case .auto:
            return "Slots automatically fill with running apps ordered by most recently used."
        }
    }
}

/// Persists all QuickSlots user preferences in UserDefaults.
@MainActor
public final class SettingsStore: ObservableObject {
    public enum Keys {
        public static let slotMode = "quickslots.settings.slotMode"
        public static let modifier = "quickslots.settings.modifier"
        public static let popoverKey = "quickslots.settings.popoverKey"
        public static let miniSwitcherEnabled = "quickslots.settings.miniSwitcherEnabled"
        public static let showMenuBarBadge = "quickslots.settings.showMenuBarBadge"
        public static let hasCompletedOnboarding = "quickslots.settings.hasCompletedOnboarding"
        public static let pinnedSlots = "quickslots.persistence.pinnedSlots"
    }

    private let defaults: UserDefaults

    @Published public var slotMode: SlotMode {
        didSet {
            defaults.set(slotMode.rawValue, forKey: Keys.slotMode)
        }
    }

    @Published public var modifier: ModifierOption {
        didSet {
            defaults.set(modifier.rawValue, forKey: Keys.modifier)
        }
    }

    @Published public var popoverKey: PopoverKeyOption {
        didSet {
            defaults.set(popoverKey.rawValue, forKey: Keys.popoverKey)
        }
    }

    @Published public var miniSwitcherEnabled: Bool {
        didSet {
            defaults.set(miniSwitcherEnabled, forKey: Keys.miniSwitcherEnabled)
        }
    }

    @Published public var showMenuBarBadge: Bool {
        didSet {
            defaults.set(showMenuBarBadge, forKey: Keys.showMenuBarBadge)
        }
    }

    @Published public var hasCompletedOnboarding: Bool {
        didSet {
            defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding)
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let rawMode = defaults.string(forKey: Keys.slotMode),
           let parsedMode = SlotMode(rawValue: rawMode) {
            self.slotMode = parsedMode
        } else {
            self.slotMode = .pinned
        }

        if let rawModifier = defaults.string(forKey: Keys.modifier),
           let parsedModifier = ModifierOption(rawValue: rawModifier) {
            self.modifier = parsedModifier
        } else {
            self.modifier = .option
        }

        if let rawKey = defaults.string(forKey: Keys.popoverKey),
           let parsedKey = PopoverKeyOption(rawValue: rawKey) {
            self.popoverKey = parsedKey
        } else {
            self.popoverKey = .space
        }

        if defaults.object(forKey: Keys.miniSwitcherEnabled) != nil {
            self.miniSwitcherEnabled = defaults.bool(forKey: Keys.miniSwitcherEnabled)
        } else {
            self.miniSwitcherEnabled = true
        }

        if defaults.object(forKey: Keys.showMenuBarBadge) != nil {
            self.showMenuBarBadge = defaults.bool(forKey: Keys.showMenuBarBadge)
        } else {
            self.showMenuBarBadge = true
        }

        self.hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)
    }

    /// Formats the hotkey display label for a given slot (e.g., "⌥1").
    public func shortcutLabel(forSlot slot: Int) -> String {
        "\(modifier.symbol)\(slot)"
    }

    /// Formats the popover toggle shortcut label (e.g., "⌥Space").
    public var popoverShortcutLabel: String {
        "\(modifier.symbol)\(popoverKey.symbol)"
    }

    /// Formats the mini switcher shortcut label (e.g., "⌥Tab").
    public var miniSwitcherShortcutLabel: String {
        "\(modifier.symbol)Tab"
    }
}
