import AppKit
import SwiftUI

/// Main ~280px menu bar popover showing the 9 slots at the top, a fuzzy search filter,
/// and all currently running regular applications below.
struct PopoverContentView: View {
    @ObservedObject var viewModel: PopoverViewModel
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()

            // Slots 1–9
            VStack(spacing: 2) {
                ForEach(viewModel.slotStore.activeSlots) { slot in
                    let entry = slot.bundleIdentifier.map { viewModel.appCatalog.entry(for: $0) }
                    let icon = slot.bundleIdentifier.map { viewModel.appCatalog.icon(for: $0) }

                    SlotRowView(
                        slotNumber: slot.slotNumber,
                        appEntry: entry,
                        icon: icon,
                        shortcutLabel: viewModel.settingsStore.shortcutLabel(forSlot: slot.slotNumber),
                        isPinnedMode: viewModel.settingsStore.slotMode == .pinned,
                        isRecentlyAssigned: viewModel.recentlyAssignedSlot == slot.slotNumber,
                        onActivate: { viewModel.activateSlot(slot.slotNumber) },
                        onClear: { viewModel.clearSlot(slot.slotNumber) },
                        onDropPayload: { payload in
                            viewModel.handleDrop(payloadString: payload, ontoSlot: slot.slotNumber)
                        }
                    )
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            Divider()

            // Fuzzy search bar
            searchBar
                .padding(.horizontal, 10)
                .padding(.vertical, 7)

            // Running apps list
            runningAppsSection

            Divider()

            // Contextual footer bar
            footerBar
        }
        .frame(width: 284)
        .onChange(of: viewModel.searchFocusToken) { _ in
            isSearchFocused = true
        }
    }

    // MARK: - Subviews

    private var headerBar: some View {
        HStack(spacing: 6) {
            Text("QuickSlots")
                .font(.system(size: 12.5, weight: .semibold))

            // Mode badge (click to toggle Pinned / Auto)
            Button {
                viewModel.settingsStore.slotMode =
                    viewModel.settingsStore.slotMode == .pinned ? .auto : .pinned
            } label: {
                Text(viewModel.settingsStore.slotMode.displayName)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(Color.primary.opacity(0.07))
                    )
            }
            .buttonStyle(.plain)
            .help("Click to switch between Pinned and Auto (MRU) mode")

            Spacer()

            if !viewModel.accessibilityManager.isTrusted {
                Button {
                    viewModel.onClosePopover?()
                    viewModel.onOpenOnboarding?()
                } label: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .help("Accessibility permission not granted — click to enable window cycling")
            }

            Button {
                viewModel.onClosePopover?()
                viewModel.onOpenSettings?()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Settings")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            TextField("Filter running apps…", text: $viewModel.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($isSearchFocused)

            if !viewModel.searchQuery.isEmpty {
                Button {
                    viewModel.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }

    private var runningAppsSection: some View {
        let apps = viewModel.filteredRunningApps
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    if apps.isEmpty {
                        Text(viewModel.searchQuery.isEmpty ? "No running apps" : "No matching apps")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                    } else {
                        ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                            RunningAppRowView(
                                app: app,
                                icon: viewModel.appCatalog.icon(for: app.bundleIdentifier),
                                assignedSlot: viewModel.slotStore.slotNumber(for: app.bundleIdentifier),
                                isSelected: viewModel.selectedAppIndex == index,
                                isDraggable: viewModel.settingsStore.slotMode == .pinned,
                                onSelect: {
                                    viewModel.selectRunningApp(at: index)
                                },
                                onDoubleClick: {
                                    viewModel.activateRunningApp(app)
                                }
                            )
                            .id(app.id)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
            .frame(minHeight: 110, maxHeight: 185)
            .onChange(of: viewModel.selectedAppIndex) { newIndex in
                if let newIndex, apps.indices.contains(newIndex) {
                    withAnimation(.easeOut(duration: 0.08)) {
                        proxy.scrollTo(apps[newIndex].id, anchor: .center)
                    }
                }
            }
        }
    }

    private var footerBar: some View {
        HStack {
            Text(viewModel.footerHintText)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .lineLimit(1)

            Spacer()

            Text(viewModel.settingsStore.popoverShortcutLabel)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

/// Individual row in the Running Apps section of the popover.
private struct RunningAppRowView: View {
    let app: AppEntry
    let icon: NSImage
    let assignedSlot: Int?
    let isSelected: Bool
    let isDraggable: Bool
    let onSelect: () -> Void
    let onDoubleClick: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 17, height: 17)
                .opacity(app.isHidden ? 0.55 : 1.0)

            Text(app.name)
                .font(.system(size: 12))
                .foregroundStyle(isSelected ? .white : .primary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            if let assignedSlot {
                Text("#\(assignedSlot)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.9) : .secondary)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.06))
                    )
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(height: 25)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(backgroundColor)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture(count: 2) {
            onDoubleClick()
        }
        .onTapGesture(count: 1) {
            onSelect()
        }
        .onDrag {
            guard isDraggable else { return NSItemProvider() }
            let payload = DragPayload.runningApp(bundleIdentifier: app.bundleIdentifier)
            return NSItemProvider(object: payload.encodedString as NSString)
        }
    }

    private var backgroundColor: Color {
        if isSelected {
            return Color.accentColor
        }
        if isHovered {
            return Color.primary.opacity(0.06)
        }
        return Color.clear
    }
}
