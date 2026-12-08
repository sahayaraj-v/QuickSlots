import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Single row representing one of the 9 QuickSlots in the popover.
/// Supports clicking to focus, drag-and-drop assignment/swapping, and clearing in Pinned mode.
struct SlotRowView: View {
    let slotNumber: Int
    let appEntry: AppEntry?
    let icon: NSImage?
    let shortcutLabel: String
    let isPinnedMode: Bool
    let isRecentlyAssigned: Bool
    let onActivate: () -> Void
    let onClear: () -> Void
    let onDropPayload: (String) -> Bool

    @State private var isHovered = false
    @State private var isTargeted = false

    var body: some View {
        HStack(spacing: 8) {
            // App icon or subtle placeholder
            if let icon, appEntry != nil {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 18, height: 18)
                    .opacity(appEntry?.isRunning == true ? 1.0 : 0.45)
            } else {
                Image(systemName: "square.dashed")
                    .font(.system(size: 13))
                    .foregroundStyle(.quaternary)
                    .frame(width: 18, height: 18)
            }

            // App name or empty slot label
            if let appEntry {
                HStack(spacing: 5) {
                    Text(appEntry.name)
                        .font(.system(size: 12.5, weight: appEntry.isActive ? .semibold : .regular))
                        .foregroundStyle(appEntry.isRunning ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if appEntry.isActive {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 5, height: 5)
                    } else if !appEntry.isRunning {
                        Text("closed")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                }
            } else {
                Text(isPinnedMode ? "Drop app or press \(slotNumber)" : "Empty")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            // Clear button on hover in Pinned mode
            if isPinnedMode && appEntry != nil && isHovered {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear slot \(slotNumber)")
            }

            // Hotkey badge (e.g., ⌥1)
            Text(shortcutLabel)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(appEntry != nil ? .secondary : .tertiary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(height: 27)
        .background(rowBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(borderColor, lineWidth: isTargeted || isRecentlyAssigned ? 1.5 : 0)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture {
            if appEntry != nil {
                onActivate()
            }
        }
        .onDrag {
            if isPinnedMode, let appEntry {
                let payload = DragPayload.slot(number: slotNumber, bundleIdentifier: appEntry.bundleIdentifier)
                return NSItemProvider(object: payload.encodedString as NSString)
            }
            return NSItemProvider()
        }
        .onDrop(of: [UTType.plainText], isTargeted: $isTargeted) { providers in
            guard isPinnedMode, let provider = providers.first else { return false }
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                let stringValue: String?
                if let data = item as? Data {
                    stringValue = String(data: data, encoding: .utf8)
                } else if let str = item as? String {
                    stringValue = str
                } else if let nsStr = item as? NSString {
                    stringValue = nsStr as String
                } else {
                    stringValue = nil
                }

                guard let payload = stringValue else { return }
                Task { @MainActor in
                    _ = onDropPayload(payload)
                }
            }
            return true
        }
    }

    private var rowBackground: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(backgroundColor)
    }

    private var backgroundColor: Color {
        if isTargeted {
            return Color.accentColor.opacity(0.18)
        }
        if isRecentlyAssigned {
            return Color.green.opacity(0.16)
        }
        if isHovered && appEntry != nil {
            return Color.primary.opacity(0.07)
        }
        return Color.clear
    }

    private var borderColor: Color {
        if isTargeted { return Color.accentColor }
        if isRecentlyAssigned { return Color.green }
        return Color.clear
    }
}
