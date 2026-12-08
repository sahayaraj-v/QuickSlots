import Combine
import Foundation

/// Represents a single QuickSlots slot (1 through 9).
public struct SlotAssignment: Identifiable, Equatable, Sendable {
    public let slotNumber: Int
    public let bundleIdentifier: String?

    public var id: Int { slotNumber }
    public var isEmpty: Bool { bundleIdentifier == nil }

    public init(slotNumber: Int, bundleIdentifier: String?) {
        self.slotNumber = slotNumber
        self.bundleIdentifier = bundleIdentifier
    }
}

/// Manages the 9 QuickSlots in both Pinned (UserDefaults-persisted bundle IDs) and Auto (MRU) modes.
@MainActor
public final class SlotStore: ObservableObject {
    public nonisolated static let slotRange = 1...9
    public nonisolated static let slotCount = 9

    private let defaults: UserDefaults
    private let persistenceKey: String

    /// Pinned bundle identifiers mapped by slot number (1...9).
    @Published public private(set) var pinnedSlots: [Int: String]

    /// Bundle identifiers of currently running regular apps ordered most-recently-used first.
    @Published public private(set) var mruBundleIdentifiers: [String] = []

    /// Active mode mirrored from SettingsStore.
    @Published public var mode: SlotMode

    public init(
        defaults: UserDefaults = .standard,
        persistenceKey: String = SettingsStore.Keys.pinnedSlots,
        mode: SlotMode = .pinned
    ) {
        self.defaults = defaults
        self.persistenceKey = persistenceKey
        self.mode = mode
        self.pinnedSlots = Self.loadPinnedSlots(from: defaults, key: persistenceKey)
    }

    // MARK: - Querying Effective Slots

    /// Returns all 9 slots resolved according to the current `mode`.
    public var activeSlots: [SlotAssignment] {
        Self.slotRange.map { slot in
            SlotAssignment(slotNumber: slot, bundleIdentifier: bundleIdentifier(forSlot: slot))
        }
    }

    /// Returns only occupied slots in ascending slot order (1...9).
    public var occupiedSlots: [SlotAssignment] {
        activeSlots.filter { !$0.isEmpty }
    }

    /// Returns the bundle identifier assigned to `slot` (1...9) under the current `mode`.
    public func bundleIdentifier(forSlot slot: Int) -> String? {
        guard Self.slotRange.contains(slot) else { return nil }
        switch mode {
        case .pinned:
            return pinnedSlots[slot]
        case .auto:
            let index = slot - 1
            guard mruBundleIdentifiers.indices.contains(index) else { return nil }
            return mruBundleIdentifiers[index]
        }
    }

    /// Returns the slot number (1...9) currently holding `bundleIdentifier`, if any.
    public func slotNumber(for bundleIdentifier: String) -> Int? {
        switch mode {
        case .pinned:
            return Self.slotRange.first { pinnedSlots[$0] == bundleIdentifier }
        case .auto:
            guard let index = mruBundleIdentifiers.firstIndex(of: bundleIdentifier),
                  index < Self.slotCount else {
                return nil
            }
            return index + 1
        }
    }

    // MARK: - Pinned Slot Mutations

    /// Assigns `bundleIdentifier` to `slot` (1...9).
    /// If the same app is already pinned to another slot, it moves to the new slot (no duplicates).
    @discardableResult
    public func assign(bundleIdentifier: String, toSlot slot: Int) -> Bool {
        guard Self.slotRange.contains(slot), !bundleIdentifier.isEmpty else { return false }

        // Remove from any existing slot to keep a clean 1:1 mapping.
        for existingSlot in Self.slotRange where pinnedSlots[existingSlot] == bundleIdentifier {
            pinnedSlots.removeValue(forKey: existingSlot)
        }

        pinnedSlots[slot] = bundleIdentifier
        savePinnedSlots()
        return true
    }

    /// Moves or swaps the contents of `sourceSlot` and `destinationSlot` in Pinned mode.
    @discardableResult
    public func swapSlots(_ sourceSlot: Int, _ destinationSlot: Int) -> Bool {
        guard Self.slotRange.contains(sourceSlot),
              Self.slotRange.contains(destinationSlot),
              sourceSlot != destinationSlot else {
            return false
        }

        let sourceValue = pinnedSlots[sourceSlot]
        let destinationValue = pinnedSlots[destinationSlot]

        if let destinationValue {
            pinnedSlots[sourceSlot] = destinationValue
        } else {
            pinnedSlots.removeValue(forKey: sourceSlot)
        }

        if let sourceValue {
            pinnedSlots[destinationSlot] = sourceValue
        } else {
            pinnedSlots.removeValue(forKey: destinationSlot)
        }

        savePinnedSlots()
        return true
    }

    /// Clears a single pinned slot.
    public func clearSlot(_ slot: Int) {
        guard Self.slotRange.contains(slot) else { return }
        guard pinnedSlots.removeValue(forKey: slot) != nil else { return }
        savePinnedSlots()
    }

    /// Clears all pinned slots.
    public func clearAllPinnedSlots() {
        guard !pinnedSlots.isEmpty else { return }
        pinnedSlots.removeAll()
        savePinnedSlots()
    }

    // MARK: - Auto (MRU) Mode Tracking

    /// Synchronizes the MRU list with the full set of currently running regular apps.
    /// Existing MRU order is preserved; terminated apps are pruned; newly discovered apps are appended.
    public func syncRunningApps(_ runningBundleIdentifiers: [String], activeBundleIdentifier: String? = nil) {
        let runningSet = Set(runningBundleIdentifiers)

        // Keep existing order for still-running apps.
        var updated = mruBundleIdentifiers.filter { runningSet.contains($0) }

        // Append newly discovered apps in deterministic order without duplicates.
        var seen = Set(updated)
        for bundleID in runningBundleIdentifiers where !seen.contains(bundleID) {
            updated.append(bundleID)
            seen.insert(bundleID)
        }

        // Promote active app to the front if it is a regular running app.
        if let activeBundleIdentifier, runningSet.contains(activeBundleIdentifier) {
            updated.removeAll { $0 == activeBundleIdentifier }
            updated.insert(activeBundleIdentifier, at: 0)
        }

        if updated != mruBundleIdentifiers {
            mruBundleIdentifiers = updated
        }
    }

    /// Records that `bundleIdentifier` was just activated, moving it to slot 1 in Auto mode.
    public func recordActivation(of bundleIdentifier: String) {
        guard !bundleIdentifier.isEmpty else { return }
        var updated = mruBundleIdentifiers
        updated.removeAll { $0 == bundleIdentifier }
        updated.insert(bundleIdentifier, at: 0)
        if updated != mruBundleIdentifiers {
            mruBundleIdentifiers = updated
        }
    }

    /// Records that `bundleIdentifier` launched (appends to MRU if not already tracked).
    public func recordLaunch(of bundleIdentifier: String) {
        guard !bundleIdentifier.isEmpty else { return }
        guard !mruBundleIdentifiers.contains(bundleIdentifier) else { return }
        mruBundleIdentifiers.append(bundleIdentifier)
    }

    /// Removes a terminated app from the MRU list (pinned slots remain intact).
    public func recordTermination(of bundleIdentifier: String) {
        guard mruBundleIdentifiers.contains(bundleIdentifier) else { return }
        mruBundleIdentifiers.removeAll { $0 == bundleIdentifier }
    }

    // MARK: - Persistence

    private func savePinnedSlots() {
        var encoded: [String: String] = [:]
        encoded.reserveCapacity(pinnedSlots.count)
        for (slot, bundleID) in pinnedSlots where Self.slotRange.contains(slot) && !bundleID.isEmpty {
            encoded[String(slot)] = bundleID
        }
        defaults.set(encoded, forKey: persistenceKey)
    }

    private static func loadPinnedSlots(from defaults: UserDefaults, key: String) -> [Int: String] {
        guard let stored = defaults.dictionary(forKey: key) as? [String: String] else {
            return [:]
        }

        var result: [Int: String] = [:]
        var seenBundleIDs = Set<String>()

        for slot in slotRange {
            guard let bundleID = stored[String(slot)],
                  !bundleID.isEmpty,
                  !seenBundleIDs.contains(bundleID) else {
                continue
            }
            result[slot] = bundleID
            seenBundleIDs.insert(bundleID)
        }
        return result
    }
}
