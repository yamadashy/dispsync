import NitsCore
import SwiftUI

/// The part of the settings that adjusts the monitor's white.
struct WhiteSection: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        let white = model.monitorSettings.white
        Section {
            if let current = model.current { MatchWhiteRow(model: model, monitor: current) }
            CentredSliderRow(
                title: tr("Warm"), symbol: "thermometer.medium", end: tr("Cool"), value: white.cool, range: WhiteTint.range
            ) {
                model.monitorSettings.white = WhiteTint(cool: $0, pink: white.pink)
            }
            CentredSliderRow(
                title: tr("Green"), symbol: "drop.halffull", end: tr("Pink"), value: white.pink, range: WhiteTint.range
            ) {
                model.monitorSettings.white = WhiteTint(cool: white.cool, pink: $0)
            }
            SettingsResetRow(
                hint: tr("Use the sliders for fine adjustment."), label: tr("Reset Color"), isEnabled: !white.isNeutral
            ) {
                model.monitorSettings.resetWhite()
            }
        } header: {
            MonitorSectionHeader(title: tr("Color"), model: model)
        }
    }
}

/// Opens the picker, or says why it cannot be used now.
private struct MatchWhiteRow: View {
    let model: PanelModel
    let monitor: MonitorStatus
    @State private var problem: WhitePickerProblem?

    var body: some View {
        HStack(spacing: 10) {
            SettingsLabel(
                problem?.text ?? tr("Click the closest color, three times."), symbol: "square.grid.3x3.middle.filled")
                .foregroundStyle(problem == nil ? .primary : .secondary)
            Spacer()
            Button(tr("Match Color…")) {
                check()
                if problem == nil { model.matchWhite(monitor) }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(problem != nil)
        }
        .onAppear(perform: check)
        .onChange(of: monitor.id) { check() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            check()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in check() }
    }

    private func check() { problem = model.whitePickerProblem(monitor) }
}
