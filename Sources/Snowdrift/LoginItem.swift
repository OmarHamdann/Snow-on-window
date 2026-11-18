import ServiceManagement

/// Whether macOS opens the app when the user logs in.
///
/// macOS keeps this itself (System Settings › General › Login Items), so the app asks the system
/// each time rather than remembering its own copy, which could fall out of step.
///
/// Nothing here runs until the user switches "Open at Login" on or off. Switching it on does not
/// ask for a permission, but macOS shows its own notice that a login item was added.
@MainActor
struct LoginItem {
    enum State: Equatable {
        case off
        case on
        /// Switched on, but waiting for the user to allow it in System Settings.
        case needsApproval
    }

    var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return .off
        }
    }

    func set(_ opensAtLogin: Bool) throws {
        if opensAtLogin {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    /// Shows the Login Items pane of System Settings, where an item waiting for approval can be allowed.
    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
