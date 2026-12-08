import AppKit
import Combine
import Foundation

/// Lightweight snapshot of an application shown in slots, the popover, or the mini HUD.
public struct AppEntry: Identifiable, Equatable, Hashable {
    public let bundleIdentifier: String
    public let name: String
    public let pid: pid_t?
    public let isRunning: Bool
    public let isActive: Bool
    public let isHidden: Bool
    public let bundleURL: URL?

    public var id: String { bundleIdentifier }

    public init(
        bundleIdentifier: String,
        name: String,
        pid: pid_t? = nil,
        isRunning: Bool = true,
        isActive: Bool = false,
        isHidden: Bool = false,
        bundleURL: URL? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.pid = pid
        self.isRunning = isRunning
        self.isActive = isActive
        self.isHidden = isHidden
        self.bundleURL = bundleURL
    }
}

/// Fast, zero-dependency fuzzy matcher for filtering applications in the popover.
public enum FuzzyMatcher {
    /// Scores how well `query` matches `candidate`. Returns `nil` if not a subsequence match.
    /// Higher score means a stronger match.
    public static func score(query: String, candidate: String) -> Int? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return 0 }

        let qChars = Array(trimmed.lowercased())
        let cChars = Array(candidate.lowercased())
        let originalChars = Array(candidate)

        guard qChars.count <= cChars.count else { return nil }

        var qIdx = 0
        var score = 0
        var consecutiveBonus = 0
        var lastMatchIndex = -2

        for cIdx in 0..<cChars.count {
            if qChars[qIdx] == cChars[cIdx] {
                var points = 10

                // Strong prefix match bonus.
                if cIdx == 0 {
                    points += 30
                }

                // Word boundary bonus (after space, hyphen, underscore, dot, or camelCase transition).
                if cIdx > 0 {
                    let prev = originalChars[cIdx - 1]
                    let curr = originalChars[cIdx]
                    if prev == " " || prev == "-" || prev == "_" || prev == "." {
                        points += 20
                    } else if prev.isLowercase && curr.isUppercase {
                        points += 15
                    }
                }

                // Consecutive match bonus.
                if cIdx == lastMatchIndex + 1 {
                    consecutiveBonus += 12
                    points += consecutiveBonus
                } else {
                    consecutiveBonus = 0
                }

                // Prefer earlier matches slightly.
                points -= min(cIdx, 10)

                score += points
                lastMatchIndex = cIdx
                qIdx += 1

                if qIdx == qChars.count {
                    // Slight preference for shorter names when scores tie.
                    score -= (cChars.count - qChars.count)
                    return score
                }
            }
        }

        return nil
    }

    /// Filters and sorts items by fuzzy match score (preserving original order when query is empty).
    public static func filter<T>(_ items: [T], query: String, keyPath: KeyPath<T, String>) -> [T] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }

        let scored: [(item: T, score: Int, index: Int)] = items.enumerated().compactMap { index, item in
            guard let s = score(query: trimmed, candidate: item[keyPath: keyPath]) else {
                return nil
            }
            return (item, s, index)
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.index < rhs.index
            }
            .map(\.item)
    }
}

/// Observes NSWorkspace notifications to maintain a live list of running regular apps
/// and an in-memory icon/metadata cache for sub-millisecond lookups.
@MainActor
public final class AppCatalog: ObservableObject {
    @Published public private(set) var runningApps: [AppEntry] = []
    @Published public private(set) var frontmostBundleIdentifier: String?

    private var runningByBundleID: [String: AppEntry] = [:]
    private var iconCache: [String: NSImage] = [:]
    private var displayNameCache: [String: String] = [:]

    private let workspace: NSWorkspace
    private let ownBundleIdentifier: String?
    private var observers: [NSObjectProtocol] = []

    /// Callbacks for SlotStore MRU updates.
    public var onRunningAppsChanged: (([String], String?) -> Void)?
    public var onAppActivated: ((String) -> Void)?
    public var onAppLaunched: ((String) -> Void)?
    public var onAppTerminated: ((String) -> Void)?

    public init(workspace: NSWorkspace = .shared, ownBundleIdentifier: String? = Bundle.main.bundleIdentifier) {
        self.workspace = workspace
        self.ownBundleIdentifier = ownBundleIdentifier
        refreshRunningApps()
        startObservingWorkspace()
    }

    deinit {
        for observer in observers {
            workspace.notificationCenter.removeObserver(observer)
        }
    }

    // MARK: - Live Snapshot & Lookup

    public func refreshRunningApps() {
        let apps = workspace.runningApplications
            .filter { app in
                app.activationPolicy == .regular
                    && app.bundleIdentifier != nil
                    && app.bundleIdentifier != ownBundleIdentifier
            }

        var entries: [AppEntry] = []
        entries.reserveCapacity(apps.count)
        var byID: [String: AppEntry] = [:]
        byID.reserveCapacity(apps.count)

        var activeID: String?

        for app in apps {
            guard let bundleID = app.bundleIdentifier else { continue }
            let name = app.localizedName ?? displayNameCache[bundleID] ?? bundleID
            let entry = AppEntry(
                bundleIdentifier: bundleID,
                name: name,
                pid: app.processIdentifier,
                isRunning: true,
                isActive: app.isActive,
                isHidden: app.isHidden,
                bundleURL: app.bundleURL
            )

            if byID[bundleID] == nil {
                byID[bundleID] = entry
                entries.append(entry)
            }
            displayNameCache[bundleID] = name

            if let icon = app.icon {
                iconCache[bundleID] = icon
            }
            if app.isActive {
                activeID = bundleID
            }
        }

        // Sort alphabetically for stable display in the Running Apps section.
        entries.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        runningApps = entries
        runningByBundleID = byID
        frontmostBundleIdentifier = activeID ?? workspace.frontmostApplication?.bundleIdentifier

        onRunningAppsChanged?(entries.map(\.bundleIdentifier), frontmostBundleIdentifier)
    }

    /// Resolves metadata for a bundle identifier whether the app is currently running or closed.
    public func entry(for bundleIdentifier: String) -> AppEntry {
        if let running = runningByBundleID[bundleIdentifier] {
            return running
        }

        let name = resolvedDisplayName(for: bundleIdentifier)
        let url = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier)
        return AppEntry(
            bundleIdentifier: bundleIdentifier,
            name: name,
            pid: nil,
            isRunning: false,
            isActive: false,
            isHidden: false,
            bundleURL: url
        )
    }

    /// Returns a cached app icon for any running or installed bundle identifier.
    public func icon(for bundleIdentifier: String) -> NSImage {
        if let cached = iconCache[bundleIdentifier] {
            return cached
        }

        if let url = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            let icon = workspace.icon(forFile: url.path)
            iconCache[bundleIdentifier] = icon
            return icon
        }

        let fallback = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
            ?? NSImage(size: NSSize(width: 32, height: 32))
        return fallback
    }

    /// Fast lookup of a running `NSRunningApplication` by bundle identifier.
    public func runningApplication(for bundleIdentifier: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .first { !$0.isTerminated }
    }

    private func resolvedDisplayName(for bundleIdentifier: String) -> String {
        if let cached = displayNameCache[bundleIdentifier] {
            return cached
        }

        if let url = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            if let bundle = Bundle(url: url),
               let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String),
               !name.isEmpty {
                displayNameCache[bundleIdentifier] = name
                return name
            }
            let derived = url.deletingPathExtension().lastPathComponent
            displayNameCache[bundleIdentifier] = derived
            return derived
        }

        // Graceful fallback to last reverse-DNS component.
        let lastComponent = bundleIdentifier.split(separator: ".").last.map(String.init) ?? bundleIdentifier
        return lastComponent
    }

    // MARK: - NSWorkspace Notifications

    private func startObservingWorkspace() {
        let nc = workspace.notificationCenter

        let launchObs = nc.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            let isRegular = app?.activationPolicy == .regular
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshRunningApps()
                if isRegular, let bundleID, bundleID != self.ownBundleIdentifier {
                    self.onAppLaunched?(bundleID)
                }
            }
        }

        let terminateObs = nc.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshRunningApps()
                if let bundleID {
                    self.onAppTerminated?(bundleID)
                }
            }
        }

        let activateObs = nc.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            let isRegular = app?.activationPolicy == .regular
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.frontmostBundleIdentifier = bundleID
                self.refreshRunningApps()
                if isRegular, let bundleID, bundleID != self.ownBundleIdentifier {
                    self.onAppActivated?(bundleID)
                }
            }
        }

        let hideObs = nc.addObserver(
            forName: NSWorkspace.didHideApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshRunningApps()
            }
        }

        let unhideObs = nc.addObserver(
            forName: NSWorkspace.didUnhideApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshRunningApps()
            }
        }

        observers = [launchObs, terminateObs, activateObs, hideObs, unhideObs]
    }
}
