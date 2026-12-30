import NitsCore
import SwiftUI

/// The part of a monitor's page that adjusts its white.
struct ColorSection: View {
    @ObservedObject var model: PanelModel
    let monitor: MonitorStatus

    var body: some View {
        let white = model.monitorSettings.white
        SettingsGroup(title: tr("Color"), reset: .init(label: tr("Reset Color"), isEnabled: !white.isNeutral) {
            model.monitorSettings.resetWhite()
        }) {
            MatchColorRow(model: model, monitor: monitor)
            CentredSliderRow(title: tr("Warm"), end: tr("Cool"), value: white.cool, range: WhiteTint.range) {
                model.monitorSettings.white = WhiteTint(cool: $0, pink: white.pink)
            }
            CentredSliderRow(title: tr("Green"), end: tr("Pink"), value: white.pink, range: WhiteTint.range) {
                model.monitorSettings.white = WhiteTint(cool: white.cool, pink: $0)
            }
        }
    }
}

/// Opens the picker, or says why it cannot be used now.
private struct MatchColorRow: View {
    let model: PanelModel
    let monitor: MonitorStatus
    @State private var problem: WhitePickerProblem?

    var body: some View {
        SettingsRow(title: tr("Pick the closest colors"), note: problem?.text, isFirst: true) {
            Button(tr("Match Color…")) {
                check()
                if problem == nil { model.matchWhite(monitor) }
            }
            .disabled(problem != nil)
        }
        .onAppear(perform: check)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            check()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in check() }
    }

    private func check() { problem = model.whitePickerProblem(monitor) }
}
