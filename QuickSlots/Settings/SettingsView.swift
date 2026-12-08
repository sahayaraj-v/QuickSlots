import SwiftUI

/// Native macOS Settings view configuring QuickSlots modifiers, slot mode,
/// popover shortcut, mini HUD, menu bar badge, launch at login, and Accessibility permission.
struct SettingsView: View {
    @ObservedObject var settingsStore: SettingsStore
    @ObservedObject var slotStore: SlotStore
    @ObservedObject var accessibilityManager: AccessibilityManager
    @ObservedObject var hotkeyManager: GlobalHotkeyManager
    @ObservedObject var launchAtLoginManager: LaunchAtLoginManager

    @State private var showingClearConfirmation = false

    var body: some View {
        Form {
            // MARK: - Slot Mode
            Section {
                Picker("Slot Mode", selection: $settingsStore.slotMode) {
                    ForEach(SlotMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(settingsStore.slotMode.descriptionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if settingsStore.slotMode == .pinned {
                    HStack {
                        Text("\(slotStore.pinnedSlots.count) of 9 slots assigned")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Clear All Pinned Slots", role: .destructive) {
                            showingClearConfirmation = true
                        }
                        .disabled(slotStore.pinnedSlots.isEmpty)
                    }
                }
            } header: {
                Text("Slots")
            }

            // MARK: - Global Hotkeys
            Section {
                Picker("Global Modifier", selection: $settingsStore.modifier) {
                    ForEach(ModifierOption.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }

                Picker("Open Popover Key", selection: $settingsStore.popoverKey) {
                    ForEach(PopoverKeyOption.allCases) { key in
                        Text("\(settingsStore.modifier.symbol)\(key.displayName)").tag(key)
                    }
                }

                Toggle(
                    "Enable Mini Cmd+Tab HUD (\(settingsStore.miniSwitcherShortcutLabel))",
                    isOn: $settingsStore.miniSwitcherEnabled
                )

                Text("Slot shortcuts: \(settingsStore.shortcutLabel(forSlot: 1)) … \(settingsStore.shortcutLabel(forSlot: 9)). Press the same shortcut again while focused to cycle windows.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let warning = hotkeyManager.registrationWarning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Global Hotkeys")
            }

            // MARK: - Menu Bar & Startup
            Section {
                Toggle("Show active slot number badge in menu bar", isOn: $settingsStore.showMenuBarBadge)

                Toggle(
                    "Launch QuickSlots at login",
                    isOn: Binding(
                        get: { launchAtLoginManager.isEnabled },
                        set: { launchAtLoginManager.setEnabled($0) }
                    )
                )

                if let error = launchAtLoginManager.lastErrorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("General")
            }

            // MARK: - Accessibility Permission
            Section {
                HStack(spacing: 8) {
                    Circle()
                        .fill(accessibilityManager.isTrusted ? Color.green : Color.orange)
                        .frame(width: 9, height: 9)

                    Text(accessibilityManager.isTrusted
                         ? "Granted — window cycling, unminimize, and Right ⌘ enabled"
                         : "Not granted — app switching works, window cycling disabled")
                        .font(.callout)

                    Spacer()

                    if !accessibilityManager.isTrusted {
                        Button("Grant Access") {
                            accessibilityManager.requestPermissionPrompt()
                        }
                        Button("Open Settings") {
                            accessibilityManager.openAccessibilitySettings()
                        }
                    }
                }
            } header: {
                Text("Accessibility")
            }
        }
        .formStyle(.grouped)
        .frame(width: 470, height: 470)
        .confirmationDialog(
            "Clear all pinned slots?",
            isPresented: $showingClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear All Slots", role: .destructive) {
                slotStore.clearAllPinnedSlots()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes all saved app assignments from slots 1 through 9.")
        }
        .onAppear {
            accessibilityManager.refreshStatus()
            launchAtLoginManager.refresh()
        }
    }
}
