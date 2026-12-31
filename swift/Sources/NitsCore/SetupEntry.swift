/// What the panel's row for the guided setup does.
public enum SetupEntry: Equatable {
    /// There is no monitor to set up.
    case hidden
    /// Starts the setup of the only monitor.
    case start(String)
    /// Opens this monitor's page in the settings, where each monitor has its own button.
    case choose(String)
    /// A monitor is there, but the setup cannot run now. With the reason to show.
    case blocked(String)

    /// `obstacle` says why the setup cannot run for a monitor now, or nil if it can.
    public init(monitors: [MonitorStatus], obstacle: (MonitorStatus) -> String?) {
        var reason: String?
        for monitor in monitors {
            guard let found = obstacle(monitor) else {
                self = monitors.count == 1 ? .start(monitor.id) : .choose(monitor.id)
                return
            }
            reason = reason ?? found
        }
        self = reason.map(SetupEntry.blocked) ?? .hidden
    }
}
