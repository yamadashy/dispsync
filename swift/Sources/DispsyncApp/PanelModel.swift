import Foundation
import NitsCore
import ServiceManagement

/// What the panel shows and what its controls do.
final class PanelModel: ObservableObject {
    @Published var status = SyncStatus() {
        didSet {
            selection.update(monitors: status.monitors.map(\.id))
            // Looking for the screens on every reading would be too much.
            func known(_ status: SyncStatus) -> [String] {
                ["\(status.nits != nil)"] + status.monitors.map { "\($0.id) \($0.currentPercent != nil)" }
            }
            if known(status) != known(oldValue) { refreshSetupEntry() }
        }
    }
    /// Settings changed here. They count over the status, which may still be on its way.
    @Published private(set) var edited: [String: MonitorSettings] = [:]
    /// Where a slider was just put. It counts over the status until that has caught up.
    @Published private(set) var held: [SliderTarget: Double] = [:]
    private var releases: [SliderTarget: DispatchWorkItem] = [:]
    @Published var opensAtLogin = false
    @Published var loginNeedsApproval = false
    @Published var loginFailed = false
    @Published var followsSensor = true
    /// Whether macOS tells the owner's changes of the brightness from the sensor's.
    var canTellUserChanges = true
    @Published private(set) var language = LanguageChoice.system
    let noWrite: Bool
    /// The engine in Lyren runs. It cannot do all yet.
    let usesLyren: Bool
    /// The app's own domain, also in no-write mode: macOS reads the language from nowhere else.
    private let languagePreference = LanguagePreference(
        defaults: .standard, domain: Bundle.main.bundleIdentifier ?? "dispsync")

    var syncChanged: (Bool) -> Void = { _ in }
    var followsSensorChanged: (Bool) -> Void = { _ in }
    var settingsChanged: (String, MonitorSettings) -> Void = { _, _ in }
    var slid: (SliderTarget, Double) -> Void = { _, _ in }
    var openSettings: () -> Void = {}
    /// Opens the picker for a monitor.
    var matchWhite: (MonitorStatus) -> Void = { _ in }
    /// Starts the guided setup of a monitor. The settings offer it only if this is set.
    var startGuidedSetup: ((MonitorStatus) -> Void)?
    /// The panel's row for it.
    @Published private(set) var setupEntry = SetupEntry.hidden
    var whitePickerProblem: (MonitorStatus) -> WhitePickerProblem? = { _ in nil }
    var languageChanged: () -> Void = {}
    var quit: () -> Void = {}

    init(noWrite: Bool, usesLyren: Bool = false) {
        (self.noWrite, self.usesLyren) = (noWrite, usesLyren)
        refreshLanguage()
    }

    /// Also needed when only the screens have changed.
    func refreshSetupEntry() {
        guard startGuidedSetup != nil else { return }
        let entry = SetupEntry(monitors: status.monitors) { setupObstacle($0) }
        if entry != setupEntry { setupEntry = entry }
    }

    /// For what only the engine in Swift can do.
    var lyrenLimit: String? { usesLyren ? tr("Not available with the Lyren engine yet.") : nil }

    func setupObstacle(_ monitor: MonitorStatus) -> String? {
        lyrenLimit ?? whitePickerProblem(monitor)?.text ?? (monitor.currentPercent == nil ? tr("This monitor isn’t answering.") : nil)
    }

    func openSetupEntry() {
        switch setupEntry {
        case .start(let id):
            if let monitor = status.monitors.first(where: { $0.id == id }) { startGuidedSetup?(monitor) }
        case .choose(let id):
            selection.choose(.monitor(id))
            openSettings()
        case .hidden, .blocked: break
        }
    }

    /// Reads the choice again, because System Settings can change it too.
    func refreshLanguage() {
        // `-AppleLanguages '(ja)'` on the command line wins until another choice is made here.
        let argument = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["AppleLanguages"]
        let override = argument as? [String] ?? languagePreference.override
        let system = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"]
        Localization.use(LanguageChoice.localization(override: override, system: system as? [String] ?? []))
        let choice = LanguageChoice(override: override)
        guard choice != language else { return }
        language = choice
        languageChanged()
    }

    func setLanguage(_ choice: LanguageChoice) {
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["AppleLanguages"] = nil
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        languagePreference.save(choice)
        refreshLanguage()
    }

    /// Without that, the monitors follow every change.
    var canChooseSensor: Bool { canTellUserChanges && status.canTellUserChanges }

    func setFollowsSensor(_ on: Bool) {
        followsSensor = on
        followsSensorChanged(on)
    }

    var loginNote: String? {
        if loginNeedsApproval { return tr("Allow Dispsync in System Settings under Login Items.") }
        return loginFailed ? tr("Couldn’t change the setting.") : nil
    }

    func refreshLogin() {
        let state = SMAppService.mainApp.status
        opensAtLogin = state == .enabled || state == .requiresApproval
        loginNeedsApproval = state == .requiresApproval
        loginFailed = false
    }

    func setOpensAtLogin(_ on: Bool) {
        guard !noWrite else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            refreshLogin()
        } catch {
            refreshLogin()
            loginFailed = true
        }
    }

    /// Whether a monitor's brightness can be set here. With sync on, sync would undo it. The engine in Lyren sets none that is above
    /// its own maximum, since it could not put that back.
    func hasSlider(_ monitor: MonitorStatus) -> Bool {
        !status.syncOn && !(usesLyren && (monitor.value ?? 0) > (monitor.maxValue ?? 0))
    }

    func slide(_ target: SliderTarget, to value: Double) {
        releases[target]?.cancel()
        held[target] = value
        slid(target, value)
    }

    /// The slider was let go, so it follows the display again shortly. Until then the status may
    /// be older than the drag, and the knob may still be settling.
    func release(_ target: SliderTarget) {
        releases[target]?.cancel()
        let release = DispatchWorkItem { [weak self] in self?.held[target] = nil }
        releases[target] = release
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: release)
    }

    /// The page shown in the settings window.
    @Published var selection = SettingsSelection()
    /// How tall the settings can be on their screen.
    @Published var settingsMaxHeight = CGFloat.infinity

    /// The monitor whose page is shown.
    var current: MonitorStatus? { status.monitors.first { selection.page == .monitor($0.id) } }

    func settings(of monitor: MonitorStatus) -> MonitorSettings { edited[monitor.settingsKey] ?? monitor.settings }

    /// The settings of the monitor being set up.
    var monitorSettings: MonitorSettings {
        get { current.map(settings(of:)) ?? MonitorSettings() }
        set {
            guard let key = current?.settingsKey else { return }
            edited[key] = newValue
            settingsChanged(key, newValue)
        }
    }

    /// For a monitor that need not be the one being set up any more.
    func setWhite(_ white: WhiteTint, of monitor: MonitorStatus) {
        change(monitor) { $0.white = white }
    }

    func change(_ monitor: MonitorStatus, _ change: (inout MonitorSettings) -> Void) {
        var settings = settings(of: status.monitors.first { $0.id == monitor.id } ?? monitor)
        change(&settings)
        edited[monitor.settingsKey] = settings
        settingsChanged(monitor.settingsKey, settings)
    }

    var modeInUse: MatchMode { current?.maxNitsUnknown == true ? .percent : monitorSettings.mode }

    /// Each mode has its own values; these are the ones in use.
    var activeCalibration: Calibration {
        get { monitorSettings[modeInUse] }
        set { monitorSettings[modeInUse] = newValue }
    }

    struct Message: Identifiable {
        let id: String
        let text: String
        /// False for states that are not a fault.
        var isWarning = true
    }

    /// What concerns all monitors, then each monitor's own trouble.
    var messages: [Message] {
        var messages: [Message] = []
        if usesLyren {
            messages.append(Message(
                id: "lyren", text: tr("The Lyren engine is on. It syncs and adjusts only one monitor, by brightness in nits. Syncing by percentage and Match Color & Brightness are not available with it yet."),
                isWarning: false))
        }
        switch status.problem {
        case .builtInOff:
            messages.append(Message(
                id: "all", text: tr("The built-in display is off, so the external monitor is left as it is."),
                isWarning: false))
        case .notConnected where status.syncOn:
            messages.append(Message(id: "all", text: tr("Sync will resume when you connect the monitor."), isWarning: false))
        case .unsupported:
            messages.append(Message(
                id: "all", text: tr("This display can’t be controlled over DDC/CI, so it isn’t synced."),
                isWarning: false))
        case .engineStopped:
            messages.append(Message(id: "all", text: tr("The Lyren engine keeps stopping, so the monitors stay as they are. Retrying automatically.")))
        default: break
        }
        for monitor in status.monitors {
            if let text = text(for: monitor) {
                messages.append(Message(id: monitor.id, text: text, isWarning: monitor.problem != .notYet))
            }
        }
        return messages
    }

    func text(for monitor: MonitorStatus) -> String? {
        let name = monitor.name
        switch monitor.problem {
        case .noAnswer:
            return tr("\(name) isn’t answering over DDC/CI. Turn DDC/CI on in its menu; some TVs and adapters don’t support it. Retrying automatically.")
        case .notTaken:
            return tr("\(name) isn’t accepting the brightness change. A display mode such as HDR, or another app, may be the cause. Retrying automatically.")
        case .conflict where status.syncOn:
            return tr("Stopped syncing \(name) because another app is also changing its brightness. Turn off brightness sync in BetterDisplay, then turn Sync Brightness off and on.")
        case .conflict:
            return tr("Sync was turned off because another app is also changing the brightness of \(name). Turn off brightness sync in BetterDisplay, then turn this on again.")
        case .aboveMaximum where usesLyren:
            return tr("\(name) reports a brightness above its own maximum, so it isn’t synced. Lower it a little in its menu.")
        case .aboveMaximum:
            return tr("\(name) reports a brightness above its own maximum, which couldn’t be put back. Lower it a little before you use Match Color & Brightness.")
        case .notYet where monitor.mode == .percent:
            return tr("\(name) isn’t synced. The Lyren engine can’t sync by percentage yet.")
        case .notYet:
            return tr("\(name) isn’t synced. The Lyren engine can only sync one monitor for now.")
        default:
            return nil
        }
    }
}
