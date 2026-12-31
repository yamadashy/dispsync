/// A page of the settings window.
public enum SettingsPage: Hashable {
    case general
    case monitor(String)
    case about
}

/// Which page the settings show while monitors come and go.
public struct SettingsSelection: Equatable {
    public private(set) var page = SettingsPage.general
    /// General is shown only until there is a monitor.
    private var awaitsMonitor = true

    public init() {}

    public mutating func choose(_ page: SettingsPage) {
        self.page = page
        awaitsMonitor = false
    }

    public mutating func update(monitors: [String]) {
        switch page {
        case .monitor(let id) where !monitors.contains(id): break
        case .general where awaitsMonitor: break
        default: return
        }
        page = monitors.first.map(SettingsPage.monitor) ?? .general
        awaitsMonitor = monitors.isEmpty
    }
}
