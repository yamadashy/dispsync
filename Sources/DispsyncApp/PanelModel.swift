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
        loginNote = state == .requiresApproval ? "システム設定の「ログイン項目」で許可してください。" : nil
    }

    func setOpensAtLogin(_ on: Bool) {
        guard !noWrite else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            refreshLogin()
        } catch {
            refreshLogin()
            if loginNote == nil { loginNote = "設定を変えられませんでした。" }
        }
    }

    /// False for states that only need waiting.
    var isWarning: Bool { status.problem != .notConnected && status.problem != .builtInOff }

    var message: String? {
        let name = status.displayName ?? "DELL"
        switch status.problem {
        case nil: return nil
        case .builtInOff:
            return "内蔵ディスプレイがオフのため、外部モニターはそのままにしています。"
        case .notConnected:
            return status.syncOn ? "モニターをつなぐと、自動で同期を再開します。" : nil
        case .otherDisplay(let saved):
            return "元の明るさの記録は、別のモニター（\(saved)）のものです。そのモニターをつないで「元の明るさに戻す」を押すまで、ほかのモニターは変更しません。"
        case .unknownModel(let model):
            return "\(model) の最大輝度がわからないため、同期できません。"
        case .noAnswer:
            return "モニターが応答しません。モニターのメニューで DDC/CI がオンか確認してください。自動で再試行します。"
        case .notTaken:
            return "\(name) が明るさの変更を受け付けません。HDR などの表示モードか、ほかのアプリの影響かもしれません。自動で再試行します。"
        case .saveFailed:
            return "元の明るさを保存できないため、\(name) は変更していません。自動で再試行します。"
        case .conflict:
            return "ほかのアプリも \(name) の明るさを変えているため、同期を止めました。BetterDisplay の輝度の同期をオフにしてから、もう一度オンにしてください。"
        case .restoreFailed:
            return "元の明るさに戻せませんでした。BetterDisplay の輝度の同期がオンなら、オフにしてからもう一度お試しください。"
        }
    }
}
