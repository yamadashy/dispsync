import NitsCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker(tr("Language"), selection: Binding(get: { model.language }, set: { model.setLanguage($0) })) {
                Text(tr("System Default")).tag(LanguageChoice.system)
                // Each language is named in itself.
                Text(verbatim: "English").tag(LanguageChoice.english)
                Text(verbatim: "日本語").tag(LanguageChoice.japanese)
            }
            .fixedSize()
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Toggle(tr("Open at Login"), isOn: Binding(
                    get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) }))
                    .toggleStyle(.checkbox)
                    .disabled(model.noWrite)
                if let note = model.loginNote {
                    Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            displays
        }
        .padding(20)
        .frame(width: 360, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var displays: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Displays")).font(.headline)
            if let current = model.current {
                if model.status.monitors.count > 1 {
                    Picker(tr("Display"), selection: Binding(get: { current.id }, set: { model.selected = $0 })) {
                        ForEach(model.status.monitors) { Text($0.name).tag($0.id) }
                    }
                    .fixedSize()
                } else {
                    Text(current.name)
                }
                match
                calibration
            } else {
                Text(tr("No external display is connected.")).foregroundStyle(.secondary)
            }
        }
    }

    private var match: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Without a known maximum only the percentage works. The saved choice stays as it is.
            Picker(tr("Match"), selection: Binding(
                get: { model.usesPercent ? .percent : .nits }, set: { model.monitorSettings.mode = $0 })
            ) {
                Text(tr("Brightness (nits)")).tag(MatchMode.nits)
                Text(tr("Percentage")).tag(MatchMode.percent)
            }
            .fixedSize()
            .disabled(model.current?.maxNitsUnknown == true)
            if let note = model.matchNote {
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var calibration: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("Match by Eye"))
                Spacer()
                Button(tr("Reset")) { model.resetMatchByEye() }
                    .controlSize(.small)
                    .disabled(!model.isMatchedByEye)
            }
            slider(tr("Bright"), model.activeCalibration.bright, Calibration.brightRange) {
                model.activeCalibration = Calibration(bright: $0, dark: model.activeCalibration.dark)
            }
            slider(tr("Dark"), model.activeCalibration.dark, Calibration.darkRange) {
                model.activeCalibration = Calibration(bright: model.activeCalibration.bright, dark: $0)
            }
            Text(tr("Drag right to make the external monitor brighter."))
                .font(.caption).foregroundStyle(.secondary)
            WhiteTintSliders(model: model)
        }
    }

    private func slider(
        _ label: String, _ value: Double, _ range: ClosedRange<Double>, set: @escaping (Double) -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.callout).frame(width: 68, alignment: .leading)
            Slider(value: Binding(get: { value }, set: { set($0.rounded()) }), in: range)
                .controlSize(.small)
                .accessibilityLabel(label)
            Text(value == 0 ? "0" : String(format: "%+.0f", value))
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 28, alignment: .trailing)
        }
    }
}
