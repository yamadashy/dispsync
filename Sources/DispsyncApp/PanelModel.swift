import Foundation
import NitsCore
import ServiceManagement

/// What the panel shows and what its controls do.
final class PanelModel: ObservableObject {
    @Published var status = SyncStatus()
    @Published var calibration = Calibration() { didSet { calibrationChanged(calibration) } }
    @Published var opensAtLogin = false
    @Published var loginNeedsApproval = false
    @Published var loginFailed = false
    @Published private(set) var language = LanguageChoice.system
    let noWrite: Bool
    /// The app's own domain, also in no-write mode: macOS reads the language from nowhere else.
    private let languagePreference = LanguagePreference(
        defaults: .standard, domain: Bundle.main.bundleIdentifier ?? "dispsync")

    var syncChanged: (Bool) -> Void = { _ in }
    var calibrationChanged: (Calibration) -> Void = { _ in }
    var restore: () -> Void = {}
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

    /// False for states that only need waiting.
    var isWarning: Bool { status.problem != .notConnected && status.problem != .builtInOff }

    var message: String? {
        let name = status.displayName ?? "DELL"
        switch status.problem {
        case nil: return nil
        case .builtInOff:
            return tr("The built-in display is off, so the external monitor is left as it is.")
        case .notConnected:
            return status.syncOn ? tr("Sync will resume when you connect the monitor.") : nil
        case .otherDisplay(let saved):
            return tr("The saved original brightness belongs to another monitor (\(saved)). No other monitor is changed until you connect that one and click “Restore Original Brightness”.")
        case .unknownModel(let model):
            return tr("Can’t sync because the maximum brightness of \(model) is unknown.")
        case .noAnswer:
            return tr("The monitor isn’t responding. Check that DDC/CI is on in the monitor’s menu. Retrying automatically.")
        case .notTaken:
            return tr("\(name) isn’t accepting the brightness change. A display mode such as HDR, or another app, may be the cause. Retrying automatically.")
        case .saveFailed:
            return tr("The original brightness can’t be saved, so \(name) hasn’t been changed. Retrying automatically.")
        case .conflict:
            return tr("Sync was turned off because another app is also changing the brightness of \(name). Turn off brightness sync in BetterDisplay, then turn this on again.")
        case .restoreFailed:
            return tr("Couldn’t restore the original brightness. If brightness sync is on in BetterDisplay, turn it off and try again.")
        }
    }
}
