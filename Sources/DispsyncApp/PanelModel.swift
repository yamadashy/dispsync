import Foundation
import NitsCore
import ServiceManagement

/// What the panel shows and what its controls do.
final class PanelModel: ObservableObject {
    @Published var status = SyncStatus()
    /// Settings changed here. They count over the status, which may still be on its way.
    @Published private(set) var edited: [String: MonitorSettings] = [:]
    @Published var opensAtLogin = false
    @Published var loginNeedsApproval = false
    @Published var loginFailed = false
    @Published private(set) var language = LanguageChoice.system
    let noWrite: Bool
    /// The app's own domain, also in no-write mode: macOS reads the language from nowhere else.
    private let languagePreference = LanguagePreference(
        defaults: .standard, domain: Bundle.main.bundleIdentifier ?? "dispsync")

    var syncChanged: (Bool) -> Void = { _ in }
    var settingsChanged: (String, MonitorSettings) -> Void = { _, _ in }
    var openSettings: () -> Void = {}
    var languageChanged: () -> Void = {}
    var quit: () -> Void = {}

    init(noWrite: Bool) {
        self.noWrite = noWrite
        refreshLanguage()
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

    var loginNote: String? {
        if loginNeedsApproval { return tr("Allow dispsync in System Settings under Login Items.") }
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

    /// The connected monitor's settings.
    var monitorSettings: MonitorSettings {
        get { status.settingsKey.flatMap { edited[$0] } ?? status.settings }
        set {
            guard let key = status.settingsKey else { return }
            edited[key] = newValue
            settingsChanged(key, newValue)
        }
    }

    private var usesPercent: Bool { status.maxNitsUnknown || monitorSettings.mode == .percent }

    /// Match by Eye has its own values for each mode; this is the one in use.
    var activeCalibration: Calibration {
        get { usesPercent ? monitorSettings.percent : monitorSettings.nits }
        set { if usesPercent { monitorSettings.percent = newValue } else { monitorSettings.nits = newValue } }
    }

    /// Why the saved choice is not the mode in use.
    var matchNote: String? {
        guard monitorSettings.mode == .nits, status.maxNitsUnknown, let name = status.displayName else { return nil }
        return tr("Using percentage: \(name)’s maximum nits is unknown.")
    }

    /// False for states that are not a fault.
    var isWarning: Bool { ![.notConnected, .builtInOff, .unsupported].contains(status.problem) }

    var message: String? {
        let name = status.displayName ?? tr("External Monitor")
        switch status.problem {
        case nil: return nil
        case .builtInOff:
            return tr("The built-in display is off, so the external monitor is left as it is.")
        case .notConnected:
            return status.syncOn ? tr("Sync will resume when you connect the monitor.") : nil
        case .unsupported:
            return tr("This display can’t be controlled over DDC/CI, so it isn’t synced.")
        case .noAnswer:
            return tr("\(name) isn’t answering over DDC/CI. Turn DDC/CI on in its menu; some TVs and adapters don’t support it. Retrying automatically.")
        case .notTaken:
            return tr("\(name) isn’t accepting the brightness change. A display mode such as HDR, or another app, may be the cause. Retrying automatically.")
        case .conflict:
            return tr("Sync was turned off because another app is also changing the brightness of \(name). Turn off brightness sync in BetterDisplay, then turn this on again.")
        }
    }
}
