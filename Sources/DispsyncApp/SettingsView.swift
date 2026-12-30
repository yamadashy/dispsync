import NitsCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        Form {
            general
            displays
            if model.current != nil {
                brightness
                WhiteSection(model: model)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        // As tall as its content, but it scrolls rather than leave the screen.
        .frame(maxHeight: model.settingsMaxHeight)
    }

    private var general: some View {
        Section(tr("General")) {
            Picker(selection: Binding(get: { model.language }, set: { model.setLanguage($0) })) {
                Text(tr("System Default")).tag(LanguageChoice.system)
                // Each language is named in itself.
                Text(verbatim: "English").tag(LanguageChoice.english)
                Text(verbatim: "日本語").tag(LanguageChoice.japanese)
            } label: {
                SettingsLabel(tr("Language"), symbol: "globe")
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: Binding(get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) })) {
                    SettingsLabel(tr("Open at Login"), symbol: "power")
                }
                .toggleStyle(.switch)
                .disabled(model.noWrite)
                if let note = model.loginNote { SettingsNote(note) }
            }
        }
    }

    private var displays: some View {
        Section(tr("Displays")) {
            if let current = model.current {
                if model.status.monitors.count > 1 {
                    Picker(selection: Binding(get: { current.id }, set: { model.selected = $0 })) {
                        ForEach(model.status.monitors) { Text($0.name).tag($0.id) }
                    } label: {
                        SettingsLabel(tr("Display"), symbol: "display")
                    }
                } else {
                    SettingsLabel(current.name, symbol: "display")
                }
                match
            } else {
                SettingsLabel(tr("No external display is connected."), symbol: "display").foregroundStyle(.secondary)
            }
        }
    }

    private var match: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Without a known maximum only the percentage works. The saved choice stays as it is.
            Picker(selection: Binding(
                get: { model.modeInUse }, set: { model.monitorSettings.mode = $0 })
            ) {
                Text(tr("Brightness (nits)")).tag(MatchMode.nits)
                Text(tr("Percentage")).tag(MatchMode.percent)
            } label: {
                SettingsLabel(tr("Match"), symbol: "equal.circle")
            }
            .disabled(model.current?.maxNitsUnknown == true)
            if let note = model.matchNote { SettingsNote(note) }
        }
    }

    private var brightness: some View {
        Section {
            CentredSliderRow(
                title: tr("Bright"), symbol: "sun.max", value: model.activeCalibration.bright,
                range: Calibration.brightRange
            ) {
                model.activeCalibration = Calibration(bright: $0, dark: model.activeCalibration.dark)
            }
            CentredSliderRow(
                title: tr("Dark"), symbol: "sun.min", value: model.activeCalibration.dark, range: Calibration.darkRange
            ) {
                model.activeCalibration = Calibration(bright: model.activeCalibration.bright, dark: $0)
            }
            SettingsResetRow(
                hint: tr("Drag right to make the external monitor brighter."), label: tr("Reset Brightness"),
                isEnabled: model.activeCalibration != Calibration()
            ) {
                model.monitorSettings.resetBrightness(for: model.modeInUse)
            }
        } header: {
            MonitorSectionHeader(title: tr("Brightness"), model: model)
        }
    }
}

/// Names the monitor too when there are several.
struct MonitorSectionHeader: View {
    let title: String
    @ObservedObject var model: PanelModel

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            if model.status.monitors.count > 1, let current = model.current {
                Text(current.name).fontWeight(.regular).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

/// A small explanation inside a row, in line with the row's name.
private struct SettingsNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 30)
    }
}
