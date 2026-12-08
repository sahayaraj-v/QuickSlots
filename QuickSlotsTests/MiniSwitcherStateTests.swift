import Testing
@testable import QuickSlots

@Suite("MiniSwitcherState")
struct MiniSwitcherStateTests {
    private let sampleSlots: [SlotAssignment] = [
        SlotAssignment(slotNumber: 1, bundleIdentifier: "com.apple.Safari"),
        SlotAssignment(slotNumber: 4, bundleIdentifier: "com.microsoft.VSCode"),
        SlotAssignment(slotNumber: 8, bundleIdentifier: "com.apple.Terminal"),
    ]

    @Test("Begin with no occupied slots stays hidden")
    func beginWithNoOccupiedSlotsDoesNotOpen() {
        var state = MiniSwitcherState()
        let opened = state.begin(
            occupiedSlots: [SlotAssignment(slotNumber: 1, bundleIdentifier: nil)],
            currentFrontmostBundleID: nil
        )
        #expect(!opened)
        #expect(!state.isVisible)
        #expect(state.selectedSlot == nil)
    }

    @Test("Begin selects the next slot after the currently frontmost app")
    func beginSelectsNextSlotAfterFrontmostApp() {
        var state = MiniSwitcherState()
        let opened = state.begin(
            occupiedSlots: sampleSlots,
            currentFrontmostBundleID: "com.apple.Safari",
            reverse: false
        )

        #expect(opened)
        #expect(state.isVisible)
        #expect(state.selectedSlot?.slotNumber == 4)
        #expect(state.selectedSlot?.bundleIdentifier == "com.microsoft.VSCode")
    }

    @Test("Forward and backward stepping wraps around sparse occupied slots")
    func forwardAndBackwardWrapAround() {
        var state = MiniSwitcherState()
        state.begin(occupiedSlots: sampleSlots, currentFrontmostBundleID: nil)
        #expect(state.selectedSlot?.slotNumber == 1)

        state.step(reverse: false)
        #expect(state.selectedSlot?.slotNumber == 4)

        state.step(reverse: false)
        #expect(state.selectedSlot?.slotNumber == 8)

        state.step(reverse: false)
        #expect(state.selectedSlot?.slotNumber == 1)

        state.step(reverse: true)
        #expect(state.selectedSlot?.slotNumber == 8)
    }

    @Test("Commit returns selected bundle identifier and resets HUD state")
    func commitReturnsSelectedBundleIDAndResets() {
        var state = MiniSwitcherState()
        state.begin(occupiedSlots: sampleSlots, currentFrontmostBundleID: "com.apple.Safari")

        let chosen = state.commit()
        #expect(chosen == "com.microsoft.VSCode")
        #expect(!state.isVisible)
        #expect(state.selectedSlot == nil)
    }

    @Test("Reset cancels HUD without selecting")
    func resetCancelsWithoutSelection() {
        var state = MiniSwitcherState()
        state.begin(occupiedSlots: sampleSlots, currentFrontmostBundleID: nil)
        state.reset()

        #expect(!state.isVisible)
        #expect(state.selectedSlot == nil)
    }
}
