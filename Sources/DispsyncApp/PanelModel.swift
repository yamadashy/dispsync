import Foundation
import NitsCore
import ServiceManagement

/// What the panel shows and what its controls do.
final class PanelModel: ObservableObject {
    @Published var status = SyncStatus()
    @Published var calibration = Calibration() { didSet { calibrationChanged(calibration) } }
    @Published var showsDetails = false
    @Published var opensAtLogin = false
    @Published var loginNote: String?
    let noWrite: Bool

    var syncChanged: (Bool) -> Void = { _ in }
    var calibrationChanged: (Calibration) -> Void = { _ in }
    var restore: () -> Void = {}
    var quit: () -> Void = {}

    init(noWrite: Bool) { self.noWrite = noWrite }

    func refreshLogin() {
        let state = SMAppService.mainApp.status
        opensAtLogin = state == .enabled || state == .requiresApproval
        loginNote = state == .requiresApproval ? String(localized: "Allow dispsync in System Settings under Login Items.") : nil
    }

    func setOpensAtLogin(_ on: Bool) {
        guard !noWrite else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            refreshLogin()
        } catch {
            refreshLogin()
            if loginNote == nil { loginNote = String(localized: "Couldn’t change the setting.") }
        }
    }

    /// False for states that only need waiting.
    var isWarning: Bool { status.problem != .notConnected && status.problem != .builtInOff }

    var message: String? {
        let name = status.displayName ?? "DELL"
        switch status.problem {
        case nil: return nil
        case .builtInOff:
            return String(localized: "The built-in display is off, so the external monitor is left as it is.")
        case .notConnected:
            return status.syncOn ? String(localized: "Sync will resume when you connect the monitor.") : nil
        case .otherDisplay(let saved):
            return String(localized: "The saved original brightness belongs to another monitor (\(saved)). No other monitor is changed until you connect that one and click “Restore Original Brightness”.")
        case .unknownModel(let model):
            return String(localized: "Can’t sync because the maximum brightness of \(model) is unknown.")
        case .noAnswer:
            return String(localized: "The monitor isn’t responding. Check that DDC/CI is on in the monitor’s menu. Retrying automatically.")
        case .notTaken:
            return String(localized: "\(name) isn’t accepting the brightness change. A display mode such as HDR, or another app, may be the cause. Retrying automatically.")
        case .saveFailed:
            return String(localized: "The original brightness can’t be saved, so \(name) hasn’t been changed. Retrying automatically.")
        case .conflict:
            return String(localized: "Sync was turned off because another app is also changing the brightness of \(name). Turn off brightness sync in BetterDisplay, then turn this on again.")
        case .restoreFailed:
            return String(localized: "Couldn’t restore the original brightness. If brightness sync is on in BetterDisplay, turn it off and try again.")
        }
    }
}
