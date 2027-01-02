/// What the app asks of the engine that keeps the monitors in step. The engine tells its status by itself.
public protocol MonitorSync: AnyObject {
    /// Turning sync on again also resumes monitors that were left alone.
    func setSync(_ on: Bool)
    /// The settings of the monitors with this key have changed.
    func setSettings(_ new: MonitorSettings, for key: String)
    /// Whether the panel or the settings window is on screen.
    func setPanelOpen(_ open: Bool)
    func setFollowsSensor(_ on: Bool)
    /// A slider was moved. Values that come in too fast replace each other.
    func setBrightness(_ value: Double, of target: SliderTarget)
    /// Follows the displays for a few seconds, also without sync.
    func lookBriefly()
    func displaysChanged()
    func willSleep()
    func didWake()
    /// What the guided setup wants, or nil to end it.
    func setSetup(_ demand: SetupDemand?)
    /// Ends the setup and leaves the monitor as it is.
    func keepSetup()
    /// Returns once a guided setup has put everything back. For when the Mac is about to sleep.
    func endSetupAtOnce()
    /// Returns once nothing more is sent to a monitor. For when the app is about to end.
    func stop()
}
