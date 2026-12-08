import AppKit
import Carbon

/// Installs a local NSEvent keyDown monitor strictly while the popover is visible,
/// delivering instant 1–9 activation/assignment, arrow navigation, Enter, Esc,
/// and type-to-search without any background overhead.
@MainActor
public final class PopoverKeyMonitor {
    private var monitor: Any?
    private weak var viewModel: PopoverViewModel?

    public init(viewModel: PopoverViewModel) {
        self.viewModel = viewModel
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    public func start() {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handle(event: event)
        }
    }

    public func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func handle(event: NSEvent) -> NSEvent? {
        guard let viewModel else { return event }

        let keyCode = UInt32(event.keyCode)
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Esc always closes the popover.
        if keyCode == UInt32(kVK_Escape) {
            viewModel.closePopover()
            return nil
        }

        // Arrow keys navigate the running apps list.
        if keyCode == UInt32(kVK_DownArrow) {
            viewModel.moveSelection(delta: 1)
            return nil
        }
        if keyCode == UInt32(kVK_UpArrow) {
            viewModel.moveSelection(delta: -1)
            return nil
        }

        // Enter / Return focuses the selected (or top filtered) running app.
        if keyCode == UInt32(kVK_Return) || keyCode == UInt32(kVK_ANSI_KeypadEnter) {
            if viewModel.selectedRunningApp != nil || !viewModel.searchQuery.isEmpty {
                viewModel.confirmSelection()
                return nil
            }
            return event
        }

        // Digits 1–9: Cmd+1–9 assigns selected app; plain 1–9 activates slot or assigns selected app.
        if let digit = KeyCodes.digitByKeyCode[keyCode] {
            if mods == .command {
                viewModel.handleDigit(digit, isCommandHeld: true)
                return nil
            }
            if mods.isEmpty && viewModel.shouldInterceptPlainDigit {
                viewModel.handleDigit(digit, isCommandHeld: false)
                return nil
            }
        }

        // If user starts typing printable characters while search TextField isn't focused yet,
        // capture and forward directly to the fuzzy search query.
        let isEditingText = (NSApp.keyWindow?.firstResponder is NSTextView)
        if !isEditingText,
           mods.subtracting([.shift, .capsLock]).isEmpty,
           let chars = event.characters,
           !chars.isEmpty,
           chars.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F }) {
            viewModel.appendSearchCharacter(chars)
            return nil
        }

        return event
    }
}
