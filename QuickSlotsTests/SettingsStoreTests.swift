import ApplicationServices
import Foundation
import Testing
@testable import QuickSlots

@Suite("SettingsStore")
@MainActor
struct SettingsStoreTests {
    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suiteName = "com.quickslots.tests.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    @Test("Default settings match specification")
    func defaultSettingsValues() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = SettingsStore(defaults: defaults)

        #expect(settings.slotMode == .pinned)
        #expect(settings.modifier == .option)
        #expect(settings.popoverKey == .space)
        #expect(settings.miniSwitcherEnabled == true)
        #expect(settings.showMenuBarBadge == true)
        #expect(settings.hasCompletedOnboarding == false)

        #expect(settings.shortcutLabel(forSlot: 3) == "⌥3")
        #expect(settings.popoverShortcutLabel == "⌥Space")
        #expect(settings.miniSwitcherShortcutLabel == "⌥Tab")
    }

    @Test("All settings persist across SettingsStore reloads")
    func settingsPersistAcrossInstances() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings1 = SettingsStore(defaults: defaults)
        settings1.slotMode = .auto
        settings1.modifier = .hyper
        settings1.popoverKey = .keyK
        settings1.miniSwitcherEnabled = false
        settings1.showMenuBarBadge = false
        settings1.hasCompletedOnboarding = true

        let settings2 = SettingsStore(defaults: defaults)
        #expect(settings2.slotMode == .auto)
        #expect(settings2.modifier == .hyper)
        #expect(settings2.popoverKey == .keyK)
        #expect(settings2.miniSwitcherEnabled == false)
        #expect(settings2.showMenuBarBadge == false)
        #expect(settings2.hasCompletedOnboarding == true)

        #expect(settings2.shortcutLabel(forSlot: 9) == "⌃⌥⇧⌘9")
        #expect(settings2.popoverShortcutLabel == "⌃⌥⇧⌘K")
    }

    @Test("Modifier matching distinguishes Right Command from Left Command")
    func modifierFlagMatching() {
        let rightCmdFlags = CGEventFlags.maskCommand.rawValue | 0x0000_0010 // NX_DEVICERCMDKEYMASK
        let leftCmdFlags = CGEventFlags.maskCommand.rawValue | 0x0000_0008  // NX_DEVICELCMDKEYMASK

        #expect(ModifierOption.rightCommand.matches(rawFlags: rightCmdFlags))
        #expect(!ModifierOption.rightCommand.matches(rawFlags: leftCmdFlags))
        #expect(ModifierOption.rightCommand.isHeld(rawFlags: rightCmdFlags))
        #expect(!ModifierOption.rightCommand.isHeld(rawFlags: leftCmdFlags))

        let optFlags = CGEventFlags.maskAlternate.rawValue
        let optShiftFlags = CGEventFlags([.maskAlternate, .maskShift]).rawValue
        #expect(ModifierOption.option.matches(rawFlags: optFlags))
        #expect(!ModifierOption.option.matches(rawFlags: optShiftFlags, allowShift: false))
        #expect(ModifierOption.option.matches(rawFlags: optShiftFlags, allowShift: true))

        let hyperFlags = CGEventFlags([.maskControl, .maskAlternate, .maskShift, .maskCommand]).rawValue
        #expect(ModifierOption.hyper.matches(rawFlags: hyperFlags))
        #expect(!ModifierOption.hyper.matches(rawFlags: optFlags))
    }
}
