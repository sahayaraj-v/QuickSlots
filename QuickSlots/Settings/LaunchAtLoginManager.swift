import Combine
import Foundation
import ServiceManagement

/// Wraps `SMAppService.mainApp` (macOS 13+) for Launch at Login with graceful error reporting.
@MainActor
public final class LaunchAtLoginManager: ObservableObject {
    @Published public private(set) var isEnabled: Bool = false
    @Published public private(set) var lastErrorMessage: String?

    public init() {
        refresh()
    }

    public func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = (status == .enabled)
    }

    public func setEnabled(_ enabled: Bool) {
        lastErrorMessage = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refresh()
        } catch {
            refresh()
            lastErrorMessage = "Unable to update Launch at Login: \(error.localizedDescription)"
        }
    }
}
