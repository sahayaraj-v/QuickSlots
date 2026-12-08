import Foundation
import Testing
@testable import QuickSlots

@Suite("SlotStore")
@MainActor
struct SlotStoreTests {
    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suiteName = "com.quickslots.tests.slotstore.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    // MARK: - Pinned Slot Assignment & Validation

    @Test("Assign and retrieve pinned slots")
    func assignAndRetrievePinnedSlot() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SlotStore(defaults: defaults, mode: .pinned)

        #expect(store.assign(bundleIdentifier: "com.apple.Safari", toSlot: 1))
        #expect(store.assign(bundleIdentifier: "com.apple.Terminal", toSlot: 9))

        #expect(store.bundleIdentifier(forSlot: 1) == "com.apple.Safari")
        #expect(store.bundleIdentifier(forSlot: 9) == "com.apple.Terminal")
        #expect(store.bundleIdentifier(forSlot: 2) == nil)
        #expect(store.slotNumber(for: "com.apple.Safari") == 1)
        #expect(store.slotNumber(for: "com.apple.Terminal") == 9)
        #expect(store.occupiedSlots.map(\.slotNumber) == [1, 9])
    }

    @Test("Rejects out-of-range slots and empty bundle identifiers")
    func rejectsOutOfRangeSlotsAndEmptyBundleID() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SlotStore(defaults: defaults, mode: .pinned)

        #expect(!store.assign(bundleIdentifier: "com.apple.Safari", toSlot: 0))
        #expect(!store.assign(bundleIdentifier: "com.apple.Safari", toSlot: 10))
        #expect(!store.assign(bundleIdentifier: "", toSlot: 1))
        #expect(store.pinnedSlots.isEmpty)
    }

    @Test("Reassigning the same app moves it without creating duplicates")
    func reassigningSameAppMovesWithoutDuplicates() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SlotStore(defaults: defaults, mode: .pinned)

        store.assign(bundleIdentifier: "com.apple.Safari", toSlot: 1)
        store.assign(bundleIdentifier: "com.apple.Safari", toSlot: 4)

        #expect(store.bundleIdentifier(forSlot: 1) == nil)
        #expect(store.bundleIdentifier(forSlot: 4) == "com.apple.Safari")
        #expect(store.pinnedSlots.count == 1)
    }

    @Test("Swapping slots exchanges occupied and empty slots")
    func swapSlotsExchangesOccupiedAndEmptySlots() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SlotStore(defaults: defaults, mode: .pinned)

        store.assign(bundleIdentifier: "com.apple.Safari", toSlot: 1)
        store.assign(bundleIdentifier: "com.apple.Notes", toSlot: 3)

        #expect(store.swapSlots(1, 3))
        #expect(store.bundleIdentifier(forSlot: 1) == "com.apple.Notes")
        #expect(store.bundleIdentifier(forSlot: 3) == "com.apple.Safari")

        #expect(store.swapSlots(1, 5))
        #expect(store.bundleIdentifier(forSlot: 1) == nil)
        #expect(store.bundleIdentifier(forSlot: 5) == "com.apple.Notes")

        #expect(!store.swapSlots(5, 5))
        #expect(!store.swapSlots(0, 2))
    }

    @Test("Clearing a single slot and clearing all pinned slots")
    func clearSingleAndAllPinnedSlots() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SlotStore(defaults: defaults, mode: .pinned)

        store.assign(bundleIdentifier: "com.apple.Safari", toSlot: 1)
        store.assign(bundleIdentifier: "com.apple.Notes", toSlot: 2)
        store.clearSlot(1)

        #expect(store.bundleIdentifier(forSlot: 1) == nil)
        #expect(store.bundleIdentifier(forSlot: 2) == "com.apple.Notes")

        store.clearAllPinnedSlots()
        #expect(store.pinnedSlots.isEmpty)
        #expect(store.occupiedSlots.isEmpty)
    }

    // MARK: - Persistence Across Restarts

    @Test("Pinned slots persist by bundle identifier across restarts")
    func pinnedSlotsPersistAcrossReloads() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store1 = SlotStore(defaults: defaults, mode: .pinned)
        store1.assign(bundleIdentifier: "com.apple.Safari", toSlot: 1)
        store1.assign(bundleIdentifier: "com.microsoft.VSCode", toSlot: 2)
        store1.assign(bundleIdentifier: "com.apple.Terminal", toSlot: 7)

        let store2 = SlotStore(defaults: defaults, mode: .pinned)
        #expect(store2.bundleIdentifier(forSlot: 1) == "com.apple.Safari")
        #expect(store2.bundleIdentifier(forSlot: 2) == "com.microsoft.VSCode")
        #expect(store2.bundleIdentifier(forSlot: 7) == "com.apple.Terminal")
        #expect(store2.bundleIdentifier(forSlot: 3) == nil)
        #expect(store2.pinnedSlots.count == 3)
    }

    @Test("Loading ignores corrupted, empty, duplicate, or out-of-range entries")
    func loadIgnoresCorruptedOrOutOfRangeEntries() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(
            [
                "0": "com.invalid.zero",
                "1": "com.apple.Safari",
                "2": "",
                "3": "com.apple.Safari",
                "99": "com.invalid.high",
                "abc": "com.invalid.key",
            ],
            forKey: SettingsStore.Keys.pinnedSlots
        )

        let store = SlotStore(defaults: defaults, mode: .pinned)
        #expect(store.pinnedSlots == [1: "com.apple.Safari"])
    }

    // MARK: - Auto (MRU) Mode

    @Test("Auto mode orders slots by most recently used")
    func autoModeOrdersByMostRecentlyUsed() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SlotStore(defaults: defaults, mode: .auto)

        store.syncRunningApps(
            ["com.apple.Safari", "com.apple.Notes", "com.apple.Terminal"],
            activeBundleIdentifier: "com.apple.Notes"
        )

        #expect(store.bundleIdentifier(forSlot: 1) == "com.apple.Notes")
        #expect(store.bundleIdentifier(forSlot: 2) == "com.apple.Safari")
        #expect(store.bundleIdentifier(forSlot: 3) == "com.apple.Terminal")

        store.recordActivation(of: "com.apple.Terminal")
        #expect(store.bundleIdentifier(forSlot: 1) == "com.apple.Terminal")
        #expect(store.bundleIdentifier(forSlot: 2) == "com.apple.Notes")
        #expect(store.bundleIdentifier(forSlot: 3) == "com.apple.Safari")

        store.recordLaunch(of: "com.apple.Mail")
        #expect(store.bundleIdentifier(forSlot: 4) == "com.apple.Mail")

        store.recordTermination(of: "com.apple.Notes")
        #expect(store.bundleIdentifier(forSlot: 1) == "com.apple.Terminal")
        #expect(store.bundleIdentifier(forSlot: 2) == "com.apple.Safari")
        #expect(store.bundleIdentifier(forSlot: 3) == "com.apple.Mail")
        #expect(store.bundleIdentifier(forSlot: 4) == nil)
    }

    @Test("Switching between Auto and Pinned preserves pinned assignments")
    func switchingModesPreservesPinnedSlots() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SlotStore(defaults: defaults, mode: .pinned)
        store.assign(bundleIdentifier: "com.apple.Safari", toSlot: 1)

        store.mode = .auto
        store.syncRunningApps(["com.apple.Terminal"], activeBundleIdentifier: "com.apple.Terminal")
        #expect(store.bundleIdentifier(forSlot: 1) == "com.apple.Terminal")

        store.recordTermination(of: "com.apple.Safari")
        store.mode = .pinned
        #expect(store.bundleIdentifier(forSlot: 1) == "com.apple.Safari")
    }

    // MARK: - DragPayload Encoding/Decoding

    @Test("DragPayload encodes and decodes running apps and slots")
    func dragPayloadRoundTrip() {
        let appPayload = DragPayload.runningApp(bundleIdentifier: "com.apple.Safari")
        if case .runningApp(let id) = DragPayload.decode(appPayload.encodedString) {
            #expect(id == "com.apple.Safari")
        } else {
            Issue.record("Failed to decode runningApp payload")
        }

        let slotPayload = DragPayload.slot(number: 5, bundleIdentifier: "com.apple.Terminal")
        if case .slot(let num, let id) = DragPayload.decode(slotPayload.encodedString) {
            #expect(num == 5)
            #expect(id == "com.apple.Terminal")
        } else {
            Issue.record("Failed to decode slot payload")
        }

        #expect(DragPayload.decode("invalid-payload") == nil)
        #expect(DragPayload.decode("quickslots-slot:0:com.apple.Safari") == nil)
    }
}
