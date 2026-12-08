import AppKit
import SwiftUI

/// Pure, unit-testable state machine for the Mini Cmd+Tab HUD.
public struct MiniSwitcherState: Equatable, Sendable {
    public private(set) var slots: [SlotAssignment] = []
    public private(set) var selectedIndex: Int = 0
    public private(set) var isVisible: Bool = false

    public init() {}

    public var selectedSlot: SlotAssignment? {
        guard isVisible, slots.indices.contains(selectedIndex) else { return nil }
        return slots[selectedIndex]
    }

    /// Opens the HUD with occupied slots and selects the initial target (preferring the next slot
    /// after `currentFrontmostBundleID` so a quick `⌥Tab` jumps straight to the next app).
    @discardableResult
    public mutating func begin(
        occupiedSlots: [SlotAssignment],
        currentFrontmostBundleID: String?,
        reverse: Bool = false
    ) -> Bool {
        let nonEmpty = occupiedSlots.filter { !$0.isEmpty }
        guard !nonEmpty.isEmpty else {
            reset()
            return false
        }

        slots = nonEmpty
        isVisible = true

        if nonEmpty.count == 1 {
            selectedIndex = 0
            return true
        }

        if let currentID = currentFrontmostBundleID,
           let currentIndex = nonEmpty.firstIndex(where: { $0.bundleIdentifier == currentID }) {
            let delta = reverse ? -1 : 1
            selectedIndex = (currentIndex + delta + nonEmpty.count) % nonEmpty.count
        } else {
            selectedIndex = reverse ? nonEmpty.count - 1 : 0
        }
        return true
    }

    /// Steps the highlight forward or backward with wrap-around.
    public mutating func step(reverse: Bool = false) {
        guard isVisible, !slots.isEmpty else { return }
        let delta = reverse ? -1 : 1
        selectedIndex = (selectedIndex + delta + slots.count) % slots.count
    }

    /// Commits the highlighted slot and closes the HUD, returning its bundle identifier.
    @discardableResult
    public mutating func commit() -> String? {
        let target = selectedSlot?.bundleIdentifier
        reset()
        return target
    }

    /// Cancels and closes the HUD without switching.
    public mutating func reset() {
        isVisible = false
        slots = []
        selectedIndex = 0
    }
}

/// Visual SwiftUI view rendered inside the floating Mini Cmd+Tab NSPanel.
struct MiniSwitcherHUDView: View {
    let items: [MiniSwitcherHUDItem]
    let selectedIndex: Int
    let modifierSymbol: String
    let onSelectIndex: (Int) -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                ForEach(Array(items.enumerated()), id: \.element.slotNumber) { index, item in
                    let isSelected = (index == selectedIndex)

                    VStack(spacing: 6) {
                        ZStack(alignment: .topTrailing) {
                            Image(nsImage: item.icon)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: 48, height: 48)
                                .opacity(item.isRunning ? 1.0 : 0.5)

                            Text("\(item.slotNumber)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    Capsule()
                                        .fill(isSelected ? Color.accentColor : Color.black.opacity(0.65))
                                )
                                .offset(x: 4, y: -4)
                        }
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.28) : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                        )

                        Text(item.name)
                            .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .lineLimit(1)
                            .frame(width: 72)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onSelectIndex(index)
                    }
                }
            }

            Text("Release \(modifierSymbol) to switch • Esc to cancel")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(
            VisualEffectBackdrop(material: .hudWindow, blendingMode: .behindWindow)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.32), radius: 18, x: 0, y: 8)
    }
}

struct MiniSwitcherHUDItem {
    let slotNumber: Int
    let bundleIdentifier: String
    let name: String
    let icon: NSImage
    let isRunning: Bool
}

/// Bridges NSVisualEffectView for native macOS HUD translucency.
private struct VisualEffectBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
