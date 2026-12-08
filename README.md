# QuickSlots

A fast, lightweight, native macOS 13+ menu bar app written in Swift (SwiftUI + AppKit) for instant 1–9 app and window switching—without cycling through `⌘Tab`.

- **Zero network access, zero telemetry, zero third-party dependencies.**
- **Sub-50 ms switching** using direct `NSRunningApplication` lookups and Carbon / `CGEventTap` global hotkeys.
- **Near-zero idle CPU**: purely event-driven via `NSWorkspace` notifications; monitors only run while the popover, HUD, or settings/onboarding window is open.

---

## Screenshots

| Menu Bar Popover (`⌥Space`) | Mini Cmd+Tab HUD (`⌥Tab`) |
| :---: | :---: |
| <img src="docs/screenshots/popover.jpg" alt="QuickSlots Menu Bar Popover" width="320" /> | <img src="docs/screenshots/mini-hud.png" alt="QuickSlots Mini Cmd+Tab HUD" width="440" /> |

---

## How to Use

### 1. Launch QuickSlots
Run `./run.sh` (or open `QuickSlots.app`). QuickSlots lives in your **menu bar** (no Dock icon).
- **Left-click** the menu bar icon (or press **`⌥Space`**) to open the popover.
- **Right-click** (or `Control`-click) the menu bar icon for quick access to **Slot Mode**, **Settings**, **Accessibility**, and **Quit**.

### 2. Assign Apps to Slots (1–9)
In **Pinned** mode (the default), assign your favorite apps to slots `1` through `9` in any of three ways:
- **Drag and drop**: Drag any app from the **Running Apps** list onto a slot `1`–`9`.
- **Keyboard assignment**: Open the popover, use **`↑` / `↓`** (or click) to highlight a running app, then press **`1`–`9`** to assign it to that slot. (While typing a search query, press **`⌘1`–`⌘9`** to assign the highlighted match.)
- **Reorder or swap slots**: Drag one slot onto another to swap or move it.
- **Clear a slot**: Hover over any occupied slot and click the **`×`** button (or clear all pinned slots from Settings).

> **Tip:** Pinned slots are saved by app bundle ID (`UserDefaults`) and survive restarts. If a pinned app isn't currently running, it stays in its slot (labeled `closed`) and pressing its hotkey launches it automatically.

### 3. Switch Apps & Cycle Windows Instantly
- **From anywhere on macOS**: Press **`⌥1` … `⌥9`** to jump straight to that slot's app.
  - Hidden apps are automatically unhidden; minimized windows are automatically restored.
  - Works across full-screen apps, multiple Spaces, and multiple monitors.
- **Cycle an app's windows**: Press the **same slot hotkey again** while that app is already frontmost to cycle through all of its open windows (requires Accessibility permission).
- **From inside the popover**:
  - Press **`1`–`9`** immediately upon opening to jump straight to that slot and dismiss the popover.
  - Start **typing** anywhere in the popover to fuzzy-filter running apps (e.g., `vsc` → Visual Studio Code), then press **`Enter`** to focus the top match.
  - Use **`↑` / `↓`** + **`Enter`** to focus any listed app, or double-click a row.
  - Press **`Esc`** to close the popover.

### 4. Use the Mini Cmd+Tab HUD (`⌥Tab`)
- Press and hold **`⌥`**, then tap **`Tab`** to open the floating Mini HUD showing **only your slotted apps**.
- Keep tapping **`Tab`** (or **`→`**) to step forward, **`Shift+Tab`** (or **`←`**) to step backward.
- **Release `⌥`** (or click an icon / press `Enter`) to focus the highlighted app.
- Press **`Esc`** to cancel without switching.

### 5. Switch Between Pinned and Auto (MRU) Modes
Click the **`Pinned` / `Auto (MRU)`** pill in the popover header (or change it in Settings):
- **Pinned**: Slots stay fixed to the apps you assign.
- **Auto (MRU)**: Slots `1`–`9` automatically track your most recently used running apps. Switching to Auto never erases your saved Pinned slots.

### 6. Customize in Settings
Click the **gear icon** in the popover (or right-click the menu bar icon → **Settings…**) to configure:
- **Global Modifier**: `Option (⌥)`, `Control (⌃)`, `Right Command (Right ⌘)`, or `Hyper (⌃⌥⇧⌘)`.
- **Popover Toggle Key**: `Space` (default), `Q`, `P`, `K`, `S`, or `` ` ``.
- **Mini Cmd+Tab HUD**: Enable or disable `<modifier>+Tab`.
- **Menu Bar Badge**: Show or hide the active slot number next to the menu bar icon.
- **Launch at Login**: Automatically start QuickSlots when you log in (`SMAppService`).

### Default Keyboard Shortcuts Reference

| Context | Shortcut | Action |
|---|---|---|
| Global (anywhere) | `⌥1` – `⌥9` | Focus (or launch) app in slot 1–9; press again to cycle its windows |
| Global (anywhere) | `⌥Space` | Toggle QuickSlots popover |
| Global (anywhere) | `⌥Tab` / `⌥⇧Tab` | Open & cycle Mini Cmd+Tab HUD (release `⌥` to switch) |
| Popover (idle) | `1` – `9` | Activate slot 1–9 and close popover |
| Popover (app selected) | `1` – `9` | Assign selected running app to slot 1–9 (Pinned mode) |
| Popover (filtering) | `⌘1` – `⌘9` | Assign highlighted search match to slot 1–9 (Pinned mode) |
| Popover | Type any text | Fuzzy-filter running apps |
| Popover | `↑` / `↓` + `Enter` | Select and focus any running app |
| Popover / Mini HUD | `Esc` | Dismiss without switching |

---

## Features

1. **Menu Bar Presence (`LSUIElement = true`)**
   - Lives solely in the macOS menu bar with no Dock icon.
   - Toggleable active-slot number badge next to the menu bar icon.
   - Left-click opens the ~284 px popover; right-click opens a quick context menu.

2. **Popover UI**
   - **Slots 1–9** at the top showing each app's icon, name, running/active status, hover clear button, and hotkey badge (e.g., `⌥1`).
   - **Drag-and-drop** any running app onto a slot or drag between slots to swap/reorder.
   - **Keyboard-first navigation**: `1`–`9` activation/assignment, `↑`/`↓` + `Enter`, instant fuzzy search, and `Esc` to close.
   - **Live running apps list**: observes `NSWorkspace` notifications (`didLaunch`, `didTerminate`, `didActivate`, `didHide`, `didUnhide`) with zero polling.

3. **Global Hotkeys**
   - **`⌥1` … `⌥9`** (default) focus or launch apps from anywhere in <50 ms.
   - **Stateful window cycling**: pressing the same slot hotkey while already frontmost cycles cleanly through all windows (`AXUIElement` / `kAXWindowsAttribute` / `kAXRaiseAction`), including restoring minimized windows and unhiding hidden apps.
   - **Configurable popover shortcut** (`⌥Space` default) and four modifier presets (**Option**, **Control**, **Right Command**, **Hyper**).
   - **Hybrid engine**: Carbon `RegisterEventHotKey` (works without Accessibility for Option, Control, Hyper) + `CGEventTap` for Right Command (`NX_DEVICERCMDKEYMASK`).

4. **Mini Cmd+Tab HUD (`⌥Tab`)**
   - Floating non-activating glass overlay (`NSPanel`) centered on the active screen that appears over full-screen apps and across Spaces, cycling **only** through occupied slots.
   - Releasing the modifier immediately focuses the highlighted app.

5. **Slot Modes & Persistence**
   - **Pinned (default)**: fixed by bundle identifier in `UserDefaults`, persisted across restarts.
   - **Auto (MRU)**: dynamically filled by most recently used running apps.

6. **Settings & First-Run Onboarding**
   - Native SwiftUI Settings window for modifier, slot mode, popover key, Mini HUD toggle, Launch at Login (`SMAppService`), menu bar badge, and live Accessibility status.
   - Clear first-run Accessibility explanation screen with graceful degradation to app-level switching if declined.

---

## Project Structure

```
QuickSlots/
├── build.sh                        # Swift-only build + signed QuickSlots.app packager
├── run.sh                          # Build (if needed) and launch QuickSlots.app
├── test.sh                         # Run Swift Testing unit tests via Command Line Tools
├── Package.swift                   # SwiftPM manifest for CLI builds & tests
├── QuickSlots.xcodeproj/           # Complete Xcode project + shared scheme
├── QuickSlots/
│   ├── App/                        # Entry point, AppDelegate, AppCoordinator
│   ├── MenuBar/                    # NSStatusItem, slot badge, NSPopover host
│   ├── Popover/                    # SwiftUI popover, slot rows, drag-and-drop, key monitor
│   ├── Hotkeys/                    # Carbon RegisterEventHotKey + CGEventTap (Right ⌘)
│   ├── Accessibility/              # AX trust check, WindowSwitcher, first-run onboarding
│   ├── HUD/                        # Floating Mini Cmd+Tab NSPanel & state machine
│   ├── Settings/                   # Settings window, LaunchAtLoginManager (SMAppService)
│   ├── Persistence/                # UserDefaults SettingsStore, SlotStore, AppCatalog & FuzzyMatcher
│   └── Resources/                  # Info.plist (LSUIElement=true), entitlements, Assets.xcassets
└── QuickSlotsTests/                # Unit tests for slots, persistence, fuzzy search, and HUD
```

---

## Building & Running

### Option 1: Swift CLI Only (No Xcode Required)

Use the included shell scripts—they compile with `swift` (Command Line Tools), assemble a signed `build/QuickSlots.app` bundle with `LSUIElement = true`, launch it, and run unit tests:

```bash
# Build release .app bundle (outputs build/QuickSlots.app)
./build.sh

# Build (if needed) and launch QuickSlots in the menu bar
./run.sh

# Force rebuild and launch in foreground to see console logs
./run.sh --rebuild --foreground

# Build and install to /Applications/QuickSlots.app
./build.sh --install

# Run unit tests (Swift Testing)
./test.sh
```

> **Note:** `SMAppService.mainApp` (Launch at Login) works best when `QuickSlots.app` is installed in `/Applications` (`./build.sh --install`).

### Option 2: Xcode

1. Open `QuickSlots.xcodeproj` in Xcode 16 or newer (macOS 13+ deployment target).
2. Select the **QuickSlots** scheme and your development signing team under *Signing & Capabilities* (or use *Sign to Run Locally*).
3. Press **⌘R** to build and run, or **⌘U** to run the unit test suite (`QuickSlotsTests`, written with Swift Testing).
4. To install permanently, archive (`Product → Archive`) or build a Release build and drag `QuickSlots.app` into `/Applications`.

---

## Granting Accessibility Permission

On first launch, QuickSlots displays an explanation screen if Accessibility permission has not been granted yet.

1. Click **Grant Accessibility Access** (which invokes `AXIsProcessTrustedWithOptions`), or open **System Settings → Privacy & Security → Accessibility**.
2. Click `+` (if QuickSlots isn't listed) or toggle **QuickSlots** ON.
3. QuickSlots detects the change automatically—no restart required.

**Graceful Degradation:** If Accessibility permission is *not* granted, QuickSlots still provides instant app-level switching (`⌥1`–`⌥9`), launching closed apps, popover navigation, and the Mini HUD via Carbon `RegisterEventHotKey`. Accessibility is only required for:
- Cycling between multiple windows of an already-frontmost app.
- Restoring minimized windows automatically.
- Using the **Right Command (`Right ⌘`)** modifier (which requires a `CGEventTap`).

> **Development Tip:** When rebuilding locally, macOS occasionally invalidates the ad-hoc code signature for Accessibility. If window cycling stops working after a rebuild, remove QuickSlots from **System Settings → Privacy & Security → Accessibility** and re-add it (or run `tccutil reset Accessibility com.quickslots.app`).

---

## Known Limitations

- **Window cycling across macOS Spaces / Stage Manager:** macOS's public Accessibility API (`kAXWindowsAttribute`) primarily exposes windows on the active Space for some apps (especially Electron apps or apps with windows parked on inactive Spaces). QuickSlots activates the app first so WindowServer brings its active Space forward, and cycles all windows reported by Accessibility.
- **Right Command (`Right ⌘`) modifier:** Carbon's `RegisterEventHotKey` does not differentiate Left vs. Right Command, so selecting **Right Command** uses a `CGEventTap` which requires Accessibility permission. Option, Control, and Hyper work without Accessibility permission.
- **Secure Input Fields:** When macOS Secure Event Input is active (e.g., password fields or Terminal's Secure Keyboard Entry), `CGEventTap` and global `NSEvent` monitors are suspended by macOS for security. Carbon hotkeys (`Option`, `Control`, `Hyper`) continue to work; the Mini HUD uses a lightweight release check while visible so it never gets stuck.
- **System Shortcut Conflicts:** macOS or third-party tools may already bind shortcuts like `⌃1`–`⌃9` (Mission Control Spaces) or `⌥Space` (input sources / launchers). If a shortcut conflicts, change the modifier or popover key in QuickSlots Settings.
- **App Sandbox Disabled:** QuickSlots sets `com.apple.security.app-sandbox = false` because macOS App Sandbox blocks Accessibility window control (`AXUIElement`) and global `CGEventTap` monitoring.
