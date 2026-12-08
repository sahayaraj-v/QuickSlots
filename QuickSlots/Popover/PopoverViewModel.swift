import AppKit
import Combine
import Foundation

/// Encodes drag-and-drop payloads exchanged between running apps and slots.
public enum DragPayload {
    case runningApp(bundleIdentifier: String)
    case slot(number: Int, bundleIdentifier: String)

    public var encodedString: String {
        switch self {
        case .runningApp(let bundleID):
            return "quickslots-app:\(bundleID)"
        case .slot(let number, let bundleID):
            return "quickslots-slot:\(number):\(bundleID)"
        }
    }

    public static func decode(_ raw: String) -> DragPayload? {
        if raw.hasPrefix("quickslots-slot:") {
            let remainder = raw.dropFirst("quickslots-slot:".count)
            let parts = remainder.split(separator: ":", maxSplits: 1)
            guard parts.count == 2,
                  let slotNumber = Int(parts[0]),
                  SlotStore.slotRange.contains(slotNumber) else {
                return nil
            }
            return .slot(number: slotNumber, bundleIdentifier: String(parts[1]))
        }

        if raw.hasPrefix("quickslots-app:") {
            let bundleID = String(raw.dropFirst("quickslots-app:".count))
            guard !bundleID.isEmpty else { return nil }
            return .runningApp(bundleIdentifier: bundleID)
        }

        return nil
    }
}

/// Drives the ~280px QuickSlots popover UI, fuzzy filtering, keyboard navigation,
/// slot assignment, and drag-and-drop.
@MainActor
public final class PopoverViewModel: ObservableObject {
    public let slotStore: SlotStore
    public let appCatalog: AppCatalog
    public let settingsStore: SettingsStore
    public let accessibilityManager: AccessibilityManager

    @Published public var searchQuery: String = "" {
        didSet {
            if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                // Auto-highlight top fuzzy match so Enter immediately focuses it.
                selectedAppIndex = filteredRunningApps.isEmpty ? nil : 0
            } else if let idx = selectedAppIndex, idx >= filteredRunningApps.count {
                selectedAppIndex = filteredRunningApps.isEmpty ? nil : filteredRunningApps.count - 1
            }
        }
    }

    /// Currently selected row index in `filteredRunningApps` (nil on fresh open).
    @Published public var selectedAppIndex: Int?

    /// Briefly highlights a slot number right after assignment for visual confirmation.
    @Published public var recentlyAssignedSlot: Int?

    /// Requests the SwiftUI search field to take focus when typing starts.
    @Published public var searchFocusToken: UUID = UUID()

    private var cancellables: Set<AnyCancellable> = []
    private var flashTask: Task<Void, Never>?

    public var onActivateBundleID: ((String, Bool) -> Void)?
    public var onClosePopover: (() -> Void)?
    public var onOpenSettings: (() -> Void)?
    public var onOpenOnboarding: (() -> Void)?

    public init(
        slotStore: SlotStore,
        appCatalog: AppCatalog,
        settingsStore: SettingsStore,
        accessibilityManager: AccessibilityManager
    ) {
        self.slotStore = slotStore
        self.appCatalog = appCatalog
        self.settingsStore = settingsStore
        self.accessibilityManager = accessibilityManager

        // Forward nested ObservableObject updates so SwiftUI views refresh immediately.
        slotStore.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        appCatalog.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        settingsStore.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        accessibilityManager.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    public var filteredRunningApps: [AppEntry] {
        FuzzyMatcher.filter(appCatalog.runningApps, query: searchQuery, keyPath: \.name)
    }

    public var selectedRunningApp: AppEntry? {
        guard let idx = selectedAppIndex, filteredRunningApps.indices.contains(idx) else {
            return nil
        }
        return filteredRunningApps[idx]
    }

    /// Resets transient selection and search state each time the popover opens.
    public func resetForOpen() {
        searchQuery = ""
        selectedAppIndex = nil
        appCatalog.refreshRunningApps()
        accessibilityManager.refreshStatus()
    }

    // MARK: - Slot & App Actions

    public func activateSlot(_ slot: Int) {
        guard let bundleID = slotStore.bundleIdentifier(forSlot: slot) else { return }
        onClosePopover?()
        onActivateBundleID?(bundleID, true)
    }

    public func activateRunningApp(_ app: AppEntry) {
        onClosePopover?()
        onActivateBundleID?(app.bundleIdentifier, true)
    }

    public func selectRunningApp(at index: Int) {
        guard filteredRunningApps.indices.contains(index) else { return }
        selectedAppIndex = index
    }

    public func clearSlot(_ slot: Int) {
        guard settingsStore.slotMode == .pinned else { return }
        slotStore.clearSlot(slot)
    }

    public func assignSelectedApp(toSlot slot: Int) {
        guard settingsStore.slotMode == .pinned, let app = selectedRunningApp else { return }
        if slotStore.assign(bundleIdentifier: app.bundleIdentifier, toSlot: slot) {
            flashSlot(slot)
        }
    }

    @discardableResult
    public func handleDrop(payloadString: String, ontoSlot targetSlot: Int) -> Bool {
        guard settingsStore.slotMode == .pinned,
              let payload = DragPayload.decode(payloadString) else {
            return false
        }

        switch payload {
        case .runningApp(let bundleID):
            let ok = slotStore.assign(bundleIdentifier: bundleID, toSlot: targetSlot)
            if ok { flashSlot(targetSlot) }
            return ok
        case .slot(let sourceSlot, _):
            let ok = slotStore.swapSlots(sourceSlot, targetSlot)
            if ok { flashSlot(targetSlot) }
            return ok
        }
    }

    private func flashSlot(_ slot: Int) {
        recentlyAssignedSlot = slot
        flashTask?.cancel()
        flashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard !Task.isCancelled else { return }
            self?.recentlyAssignedSlot = nil
        }
    }

    // MARK: - Keyboard Navigation

    /// Whether a plain (unmodified) digit 1–9 should be intercepted by QuickSlots
    /// instead of typed into the search field.
    public var shouldInterceptPlainDigit: Bool {
        searchQuery.isEmpty
    }

    public func handleDigit(_ slot: Int, isCommandHeld: Bool) {
        if isCommandHeld {
            // Cmd+1...9 always assigns the highlighted app (even while filtering).
            assignSelectedApp(toSlot: slot)
            return
        }

        if selectedRunningApp != nil && settingsStore.slotMode == .pinned {
            // User selected an app in the list and pressed 1–9 -> assign it to that slot!
            assignSelectedApp(toSlot: slot)
        } else {
            // Default fast path: pressing 1–9 activates that slot and closes the popover.
            activateSlot(slot)
        }
    }

    public func moveSelection(delta: Int) {
        let count = filteredRunningApps.count
        guard count > 0 else {
            selectedAppIndex = nil
            return
        }

        guard let current = selectedAppIndex else {
            selectedAppIndex = delta > 0 ? 0 : count - 1
            return
        }

        let next = (current + delta + count) % count
        selectedAppIndex = next
    }

    public func confirmSelection() {
        if let app = selectedRunningApp {
            activateRunningApp(app)
        } else if !searchQuery.isEmpty, let first = filteredRunningApps.first {
            activateRunningApp(first)
        }
    }

    public func closePopover() {
        onClosePopover?()
    }

    public func appendSearchCharacter(_ characters: String) {
        searchQuery.append(characters)
        searchFocusToken = UUID()
    }

    public var footerHintText: String {
        if selectedRunningApp != nil && settingsStore.slotMode == .pinned {
            return "1–9 assign slot • ↩ focus • esc close"
        }
        return "1–9 open slot • ↑↓ select • ↩ focus"
    }
}
