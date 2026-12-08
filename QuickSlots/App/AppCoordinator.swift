import AppKit
import Combine
import SwiftUI

/// Central coordinator connecting Persistence, AppCatalog, Accessibility, Hotkeys,
/// MenuBar/Popover, MiniSwitcher HUD, and Settings.
@MainActor
public final class AppCoordinator {
    public let settingsStore: SettingsStore
    public let slotStore: SlotStore
    public let appCatalog: AppCatalog
    public let accessibilityManager: AccessibilityManager
    public let windowSwitcher: WindowSwitcher
    public let hotkeyManager: GlobalHotkeyManager
    public let launchAtLoginManager: LaunchAtLoginManager

    private let popoverViewModel: PopoverViewModel
    private let popoverKeyMonitor: PopoverKeyMonitor
    private let statusBarController: StatusBarController
    private let miniSwitcherController: MiniSwitcherController
    private let settingsWindowController: SettingsWindowController
    private var onboardingWindowController: OnboardingWindowController?

    private var cancellables: Set<AnyCancellable> = []

    public init(defaults: UserDefaults = .standard) {
        self.settingsStore = SettingsStore(defaults: defaults)
        self.slotStore = SlotStore(defaults: defaults, mode: settingsStore.slotMode)
        self.appCatalog = AppCatalog()
        self.accessibilityManager = AccessibilityManager()
        self.windowSwitcher = WindowSwitcher(accessibilityManager: accessibilityManager)
        self.hotkeyManager = GlobalHotkeyManager()
        self.launchAtLoginManager = LaunchAtLoginManager()

        self.popoverViewModel = PopoverViewModel(
            slotStore: slotStore,
            appCatalog: appCatalog,
            settingsStore: settingsStore,
            accessibilityManager: accessibilityManager
        )
        self.popoverKeyMonitor = PopoverKeyMonitor(viewModel: popoverViewModel)

        let popoverHosting = NSHostingController(rootView: PopoverContentView(viewModel: popoverViewModel))
        self.statusBarController = StatusBarController(contentViewController: popoverHosting)

        self.miniSwitcherController = MiniSwitcherController(
            slotStore: slotStore,
            appCatalog: appCatalog,
            settingsStore: settingsStore
        )

        self.settingsWindowController = SettingsWindowController(
            settingsStore: settingsStore,
            slotStore: slotStore,
            accessibilityManager: accessibilityManager,
            hotkeyManager: hotkeyManager,
            launchAtLoginManager: launchAtLoginManager
        )

        wireCallbacks()
        bindState()
        start()
    }

    // MARK: - Wiring

    private func wireCallbacks() {
        // AppCatalog -> SlotStore MRU updates
        appCatalog.onRunningAppsChanged = { [weak self] runningIDs, activeID in
            self?.slotStore.syncRunningApps(runningIDs, activeBundleIdentifier: activeID)
            self?.refreshMenuBarBadge()
        }
        appCatalog.onAppActivated = { [weak self] bundleID in
            self?.slotStore.recordActivation(of: bundleID)
            self?.refreshMenuBarBadge()
        }
        appCatalog.onAppLaunched = { [weak self] bundleID in
            self?.slotStore.recordLaunch(of: bundleID)
            self?.refreshMenuBarBadge()
        }
        appCatalog.onAppTerminated = { [weak self] bundleID in
            self?.slotStore.recordTermination(of: bundleID)
            self?.refreshMenuBarBadge()
        }

        // Global hotkeys -> Switcher / Popover / Mini HUD
        hotkeyManager.onAction = { [weak self] action in
            self?.handleHotkeyAction(action)
        }

        // Mini HUD commit -> Switcher
        miniSwitcherController.onCommitBundleID = { [weak self] bundleID in
            self?.windowSwitcher.switchToApp(bundleIdentifier: bundleID, cycleIfFrontmost: false)
        }

        // Popover actions
        popoverViewModel.onActivateBundleID = { [weak self] bundleID, cycleIfFrontmost in
            self?.windowSwitcher.switchToApp(bundleIdentifier: bundleID, cycleIfFrontmost: cycleIfFrontmost)
        }
        popoverViewModel.onClosePopover = { [weak self] in
            self?.statusBarController.closePopover()
        }
        popoverViewModel.onOpenSettings = { [weak self] in
            self?.settingsWindowController.show()
        }
        popoverViewModel.onOpenOnboarding = { [weak self] in
            self?.showOnboarding()
        }

        // StatusBar lifecycle & context menu actions
        statusBarController.onPopoverWillOpen = { [weak self] in
            self?.miniSwitcherController.cancel()
            self?.popoverViewModel.resetForOpen()
            self?.popoverKeyMonitor.start()
        }
        statusBarController.onPopoverDidClose = { [weak self] in
            self?.popoverKeyMonitor.stop()
        }
        statusBarController.onOpenSettings = { [weak self] in
            self?.settingsWindowController.show()
        }
        statusBarController.onOpenOnboarding = { [weak self] in
            self?.showOnboarding()
        }
        statusBarController.onSetSlotMode = { [weak self] mode in
            self?.settingsStore.slotMode = mode
        }
        statusBarController.onQuit = {
            NSApp.terminate(nil)
        }

        // Re-configure hotkeys immediately if Accessibility permission is granted (e.g. for Right Command).
        accessibilityManager.onPermissionGranted = { [weak self] in
            self?.configureHotkeys()
            self?.statusBarController.isAccessibilityTrusted = true
        }
    }

    private func bindState() {
        // Keep SlotStore mode synchronized with SettingsStore.
        settingsStore.$slotMode
            .sink { [weak self] mode in
                guard let self else { return }
                self.slotStore.mode = mode
                self.statusBarController.currentSlotMode = mode
                self.refreshMenuBarBadge()
            }
            .store(in: &cancellables)

        // Re-register global hotkeys whenever modifier, popoverKey, or miniSwitcher toggle changes.
        Publishers.CombineLatest3(
            settingsStore.$modifier,
            settingsStore.$popoverKey,
            settingsStore.$miniSwitcherEnabled
        )
        .dropFirst()
        .sink { [weak self] _, _, _ in
            self?.configureHotkeys()
        }
        .store(in: &cancellables)

        // Keep menu bar badge synced with settings, slot changes, and active app changes.
        settingsStore.$showMenuBarBadge
            .sink { [weak self] _ in
                self?.refreshMenuBarBadge()
            }
            .store(in: &cancellables)

        slotStore.$pinnedSlots
            .sink { [weak self] _ in
                self?.refreshMenuBarBadge()
            }
            .store(in: &cancellables)

        slotStore.$mruBundleIdentifiers
            .sink { [weak self] _ in
                self?.refreshMenuBarBadge()
            }
            .store(in: &cancellables)

        accessibilityManager.$isTrusted
            .sink { [weak self] trusted in
                self?.statusBarController.isAccessibilityTrusted = trusted
            }
            .store(in: &cancellables)
    }

    private func start() {
        // Initial MRU sync from running apps
        slotStore.syncRunningApps(
            appCatalog.runningApps.map(\.bundleIdentifier),
            activeBundleIdentifier: appCatalog.frontmostBundleIdentifier
        )

        configureHotkeys()
        refreshMenuBarBadge()

        // First-run Accessibility explanation screen (only when not yet granted and not previously shown).
        if !settingsStore.hasCompletedOnboarding && !accessibilityManager.isTrusted {
            showOnboarding()
        } else if accessibilityManager.isTrusted && !settingsStore.hasCompletedOnboarding {
            settingsStore.hasCompletedOnboarding = true
        }
    }

    public func stop() {
        popoverKeyMonitor.stop()
        miniSwitcherController.cancel()
        hotkeyManager.unregisterAll()
    }

    // MARK: - Actions

    private func configureHotkeys() {
        hotkeyManager.configure(
            modifier: settingsStore.modifier,
            popoverKey: settingsStore.popoverKey,
            miniSwitcherEnabled: settingsStore.miniSwitcherEnabled
        )
    }

    private func handleHotkeyAction(_ action: HotkeyAction) {
        switch action {
        case .activateSlot(let slot):
            miniSwitcherController.cancel()
            if statusBarController.isPopoverShown {
                statusBarController.closePopover()
            }
            guard let bundleID = slotStore.bundleIdentifier(forSlot: slot) else { return }
            windowSwitcher.switchToApp(bundleIdentifier: bundleID, cycleIfFrontmost: true)

        case .togglePopover:
            miniSwitcherController.cancel()
            statusBarController.togglePopover()

        case .miniSwitcherStep(let reverse):
            if statusBarController.isPopoverShown {
                statusBarController.closePopover()
            }
            miniSwitcherController.handleStep(reverse: reverse)
        }
    }

    private func refreshMenuBarBadge() {
        let activeSlot: Int?
        if let frontmostID = appCatalog.frontmostBundleIdentifier {
            activeSlot = slotStore.slotNumber(for: frontmostID)
        } else {
            activeSlot = nil
        }

        statusBarController.updateBadge(
            activeSlot: activeSlot,
            showBadge: settingsStore.showMenuBarBadge
        )
    }

    private func showOnboarding() {
        if onboardingWindowController == nil {
            onboardingWindowController = OnboardingWindowController(
                accessibilityManager: accessibilityManager,
                onComplete: { [weak self] in
                    self?.settingsStore.hasCompletedOnboarding = true
                    self?.onboardingWindowController = nil
                }
            )
        }
        onboardingWindowController?.show()
    }
}
