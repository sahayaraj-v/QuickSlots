import Carbon
import Foundation

/// Registers global hotkeys via Carbon `RegisterEventHotKey`.
/// Works without requiring Accessibility permission and incurs zero polling overhead.
@MainActor
public final class CarbonHotkeyEngine {
    private static let signature: OSType = 0x5153_4C54 // "QSLT"

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var actionByID: [UInt32: HotkeyAction] = [:]

    public var onAction: ((HotkeyAction) -> Void)?

    public init() {}

    deinit {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    public func register(
        modifier: ModifierOption,
        popoverKey: PopoverKeyOption,
        miniSwitcherEnabled: Bool
    ) -> Bool {
        unregisterAll()

        guard let carbonMods = modifier.carbonModifiers else {
            return false
        }

        installHandlerIfNeeded()

        var allSucceeded = true

        // Slots 1...9
        for slot in 1...9 {
            guard let keyCode = KeyCodes.digits[slot] else { continue }
            let ok = registerHotKey(
                id: UInt32(slot),
                keyCode: keyCode,
                modifiers: carbonMods,
                action: .activateSlot(slot)
            )
            if !ok { allSucceeded = false }
        }

        // Popover toggle (default Option+Space)
        if !registerHotKey(
            id: 100,
            keyCode: popoverKey.keyCode,
            modifiers: carbonMods,
            action: .togglePopover
        ) {
            allSucceeded = false
        }

        // Mini Cmd+Tab HUD trigger (default Option+Tab / Option+Shift+Tab)
        if miniSwitcherEnabled {
            if !registerHotKey(
                id: 200,
                keyCode: KeyCodes.tab,
                modifiers: carbonMods,
                action: .miniSwitcherStep(reverse: false)
            ) {
                allSucceeded = false
            }

            // Hyper already includes Shift, so only register separate Shift+Tab reverse for non-Hyper modifiers.
            if modifier != .hyper {
                _ = registerHotKey(
                    id: 201,
                    keyCode: KeyCodes.tab,
                    modifiers: carbonMods | UInt32(shiftKey),
                    action: .miniSwitcherStep(reverse: true)
                )
            }
        }

        return allSucceeded
    }

    public func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        actionByID.removeAll()
    }

    private func registerHotKey(
        id: UInt32,
        keyCode: UInt32,
        modifiers: UInt32,
        action: HotkeyAction
    ) -> Bool {
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetEventDispatcherTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else {
            return false
        }
        hotKeyRefs.append(ref)
        actionByID[id] = action
        return true
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, eventRef, userData in
            guard let eventRef, let userData else { return OSStatus(eventNotHandledErr) }

            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, hotKeyID.signature == CarbonHotkeyEngine.signature else {
                return OSStatus(eventNotHandledErr)
            }

            let engine = Unmanaged<CarbonHotkeyEngine>.fromOpaque(userData).takeUnretainedValue()
            let id = hotKeyID.id
            MainActor.assumeIsolated {
                engine.handleHotKey(id: id)
            }
            return noErr
        }

        InstallEventHandler(
            GetEventDispatcherTarget(),
            callback,
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )
    }

    private func handleHotKey(id: UInt32) {
        guard let action = actionByID[id] else { return }
        onAction?(action)
    }
}
