import NitsCore
import SwiftUI

/// The part of Match by Eye that adjusts the monitor's white.
struct WhiteTintSliders: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        let white = model.monitorSettings.white
        VStack(alignment: .leading, spacing: 8) {
            slider(tr("Warm"), tr("Cool"), white.cool) {
                model.monitorSettings.white = WhiteTint(cool: $0, pink: white.pink)
            }
            slider(tr("Green"), tr("Pink"), white.pink) {
                model.monitorSettings.white = WhiteTint(cool: white.cool, pink: $0)
            }
            if let current = model.current { MatchWhiteButton(model: model, monitor: current) }
        }
    }

    private func slider(
        _ low: String, _ high: String, _ value: Double, set: @escaping (Double) -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Text(low).font(.callout).frame(width: 68, alignment: .leading)
            Slider(value: Binding(get: { value }, set: { set($0.rounded()) }), in: WhiteTint.range)
                .controlSize(.small)
                .accessibilityLabel("\(low) – \(high)")
            Text(high).font(.callout).frame(width: 44, alignment: .leading)
            Text(value == 0 ? "0" : String(format: "%+.0f", value))
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 28, alignment: .trailing)
        }
    }
}

/// Opens the picker, or says why it cannot be used now.
private struct MatchWhiteButton: View {
    let model: PanelModel
    let monitor: MonitorStatus
    @State private var problem: WhitePickerProblem?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(tr("Match White…")) {
                check()
                if problem == nil { model.matchWhite(monitor) }
            }
            .controlSize(.small)
            .disabled(problem != nil)
            if let problem {
                Text(problem.text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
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

extension PanelModel {
    var isMatchedByEye: Bool { activeCalibration != Calibration() || !monitorSettings.white.isNeutral }

    /// Resets the values of the mode in use, and the white, which both modes share.
    func resetMatchByEye() {
        activeCalibration = Calibration()
        monitorSettings.white = WhiteTint()
    }
}
