import NitsCore
import SwiftUI

struct GeneralPage: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        SettingsPageLayout {
            SettingsGroup(title: tr("General")) {
                SettingsRow(title: tr("Language"), isFirst: true) {
                    Picker(tr("Language"), selection: Binding(get: { model.language }, set: { model.setLanguage($0) })) {
                        Text(tr("System Default")).tag(LanguageChoice.system)
                        // Each language is named in itself.
                        Text(verbatim: "English").tag(LanguageChoice.english)
                        Text(verbatim: "日本語").tag(LanguageChoice.japanese)
                    }
                    .settingsMenu()
                }
                SettingsRow(title: tr("Open at Login"), note: model.loginNote) {
                    Toggle(tr("Open at Login"), isOn: Binding(
                        get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) }))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .disabled(model.noWrite)
                }
                SettingsRow(
                    title: tr("Follow Automatic Brightness"),
                    note: model.lyrenLimit ?? (model.canChooseSensor
                        ? tr("When off, monitors change only when you adjust your Mac’s brightness.")
                        : tr("Not available on this version of macOS."))
                ) {
                    Toggle(tr("Follow Automatic Brightness"), isOn: Binding(
                        get: { model.followsSensor || !model.canChooseSensor }, set: { model.setFollowsSensor($0) }))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .disabled(!model.canChooseSensor)
                }
            }
        }
    }
}

struct MonitorPage: View {
    @ObservedObject var model: PanelModel
    let monitor: MonitorStatus

    var body: some View {
        SettingsPageLayout {
            // Only once the app has a guided setup to start.
            if let start = model.startGuidedSetup {
                SettingsGroup { GuidedSetupRow(model: model, monitor: monitor, start: start) }
            }
            brightness
            ColorSection(model: model, monitor: monitor)
        }
    }

    private var brightness: some View {
        // Why the engine in Lyren does not sync this one.
        let limit = monitor.problem == .notYet ? model.text(for: monitor) : nil
        return SettingsGroup(
            title: tr("Brightness"),
            reset: .init(label: tr("Reset Brightness"), isEnabled: model.activeCalibration != Calibration()) {
                model.monitorSettings.resetBrightness(for: model.modeInUse)
            },
            footer: tr("Corrections for when your Mac’s screen is bright or dark. Right is brighter.")
        ) {
            if monitor.maxNitsUnknown {
                // Only the percentage works. The saved choice stays as it is.
                SettingsRow(
                    title: tr("Sync Based On"),
                    note: limit ?? tr("This display’s maximum brightness is unknown, so percentage is used."), isFirst: true
                ) {
                    Text(tr("Percentage (%)")).foregroundStyle(.secondary)
                }
            } else if model.usesLyren && model.modeInUse == .nits {
                SettingsRow(
                    title: tr("Sync Based On"), note: limit ?? tr("The Lyren engine can’t sync by percentage yet."), isFirst: true
                ) {
                    Text(tr("Brightness (nits)")).foregroundStyle(.secondary)
                }
            } else {
                SettingsRow(title: tr("Sync Based On"), note: limit, isFirst: true) {
                    Picker(tr("Sync Based On"), selection: Binding(
                        get: { model.modeInUse }, set: { model.monitorSettings.mode = $0 })
                    ) {
                        Text(tr("Brightness (nits)")).tag(MatchMode.nits)
                        Text(tr("Percentage (%)")).tag(MatchMode.percent)
                    }
                    .settingsMenu()
                }
            }
            CentredSliderRow(
                title: tr("Bright"), value: model.activeCalibration.bright, range: Calibration.brightRange
            ) {
                model.activeCalibration = Calibration(bright: $0, dark: model.activeCalibration.dark)
            }
            CentredSliderRow(title: tr("Dark"), value: model.activeCalibration.dark, range: Calibration.darkRange) {
                model.activeCalibration = Calibration(bright: model.activeCalibration.bright, dark: $0)
            }
        }
    }
}

/// Starts the guided setup, or says why it cannot run now.
private struct GuidedSetupRow: View {
    let model: PanelModel
    let monitor: MonitorStatus
    let start: (MonitorStatus) -> Void
    @State private var problem: WhitePickerProblem?

    var body: some View {
        let reason = model.lyrenLimit ?? problem?.text ?? (monitor.currentPercent == nil ? tr("This monitor isn’t answering.") : nil)
        SettingsRow(
            title: tr("Match Color & Brightness"), note: reason ?? tr("Step by step, in about a minute"),
            isFirst: true
        ) {
            Button {
                check()
                if problem == nil { start(monitor) }
            } label: {
                // Drawn off screen, as for the pictures in docs, it would be black on the blue.
                Text(tr("Start…")).foregroundStyle(reason == nil ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(reason != nil)
        }
        .onAppear(perform: check)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            check()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in check() }
    }

    private func check() { problem = model.whitePickerProblem(monitor) }
}

private extension View {
    /// A menu without a frame. The row shows its name.
    func settingsMenu() -> some View { pickerStyle(.menu).buttonStyle(.borderless).labelsHidden().fixedSize() }
}

struct AboutPage: View {
    private static let repository = "https://github.com/yamadashy/dispsync"
    fileprivate static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    var body: some View {
        SettingsPageLayout {
            VStack(spacing: 2) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80)
                    .accessibilityHidden(true)
                Text(verbatim: "Dispsync").font(.system(size: 20, weight: .semibold))
                if let version = Self.version {
                    Text(tr("Version \(version)")).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 12)
            SettingsGroup { UpdateRow() }
            SettingsGroup {
                link("GitHub", note: "yamadashy/dispsync", to: Self.repository, isFirst: true)
                link(tr("Report a Problem"), to: Self.repository + "/issues")
                link(tr("License"), value: "MIT", to: Self.repository + "/blob/main/LICENSE")
            }
        }
    }

    private func link(
        _ title: String, note: String? = nil, value: String = "", to address: String, isFirst: Bool = false
    ) -> some View {
        Link(destination: URL(string: address)!) {
            SettingsRow(title: title, note: note, isFirst: isFirst) {
                Text(value).foregroundStyle(.secondary)
                Image(systemName: "arrow.up.right").foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Looks for an update only when asked to, and answers in the same row.
private struct UpdateRow: View {
    var check = UpdateCheck()
    @State private var isChecking = false
    @State private var outcome: UpdateCheck.Outcome?
    @Environment(\.openURL) private var openURL

    var body: some View {
        SettingsRow(title: tr("Updates"), note: answer, isFirst: true) {
            if case .available(_, let page) = outcome {
                Button(tr("Download…")) { openURL(page) }
            } else {
                Button(tr("Check for Updates…"), action: run).disabled(isChecking)
            }
        }
    }

    private var answer: String? {
        if isChecking { return tr("Checking…") }
        return switch outcome {
        case .latest: tr("You have the latest version.")
        case .available(let version, _): tr("Version \(version) is available.")
        case .noRelease: tr("No release has been published yet.")
        case .failed: tr("Could not check. Try again later.")
        case nil: nil
        }
    }

    private func run() {
        isChecking = true
        Task { @MainActor in
            outcome = await check.run(current: AboutPage.version ?? "")
            isChecking = false
            if let answer { AccessibilityNotification.Announcement(answer).post() }
        }
    }
}
