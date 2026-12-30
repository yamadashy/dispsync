import NitsCore
import SwiftUI

struct PanelView: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            displays
            ForEach(model.messages) { MessageBox(text: $0.text, isWarning: $0.isWarning) }
            Divider()
            Toggle(isOn: Binding(get: { model.status.syncOn }, set: { model.syncChanged($0) })) {
                Text(tr("Sync Brightness")).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
        // Keeps the top still while the popover catches up with a new height.
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var displays: some View {
        let status = model.status
        return VStack(spacing: 8) {
            VStack(spacing: 2) {
                row(tr("Built-in Display"), builtInValue ?? tr("Off"), dim: builtInValue == nil)
                if let percent = model.held[.builtIn] ?? status.builtInPercent.map(Double.init) {
                    slider(.builtIn, tr("Built-in Display"), percent, max: 100)
                }
            }
            ForEach(status.monitors) { monitor in
                VStack(spacing: 2) {
                    if let value = value(of: monitor) {
                        row(monitor.name, value)
                    } else {
                        row(monitor.name, tr("No Response"), dim: true)
                    }
                    // With sync on, sync would undo what a monitor's slider does.
                    if !status.syncOn, let current = monitor.value, let max = monitor.maxValue {
                        let target = SliderTarget.monitor(monitor.id)
                        slider(target, monitor.name, model.held[target] ?? Double(current), max: Double(max))
                    }
                }
            }
            if status.monitors.isEmpty {
                row(tr("External Monitor"), tr(status.problem == .unsupported ? "Not Supported" : "Not Connected"), dim: true)
            }
            if model.noWrite {
                Text(tr("No-write mode")).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func slider(_ target: SliderTarget, _ name: String, _ value: Double, max: Double) -> some View {
        let percent = Int((value / max * 100).rounded())
        return BrightnessSlider(
            value: value, max: max, label: tr("\(name) brightness"), valueText: tr("\(percent)%"),
            changed: { model.slide(target, to: $0) }, released: { model.release(target) })
    }

    /// In the unit of the monitors' modes, in both if they differ.
    private var builtInValue: String? {
        let status = model.status
        let nits = status.nits.map { tr("\(Int($0.rounded())) nits") }
        let percent = status.builtInPercent.map { tr("\($0)%") }
        let modes = Set(status.monitors.map(\.mode))
        if modes == [.percent] { return percent }
        guard modes.count > 1, let nits, let percent else { return nits }
        return "\(nits) · \(percent)"
    }

    private func value(of monitor: MonitorStatus) -> String? {
        guard let current = monitor.currentPercent else { return nil }
        if monitor.mode == .percent { return tr("\(current)%") }
        guard let nits = monitor.currentNits else { return nil }
        // A monitor at 0% still shines, so there is no number to give.
        return current == 0 || nits < 0.5 ? tr("Minimum") : tr("~\(Int(nits.rounded())) nits")
    }

    private func row(_ name: String, _ value: String, dim: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name)
            Spacer()
            Text(value).fontWeight(dim ? .regular : .semibold).foregroundStyle(dim ? .secondary : .primary)
        }
        .monospacedDigit()
        .lineLimit(1)
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button(action: model.openSettings) { Image(systemName: "gearshape") }
                .accessibilityLabel(tr("Settings"))
                .help(tr("Settings"))
            Button(tr("Quit"), action: model.quit)
        }
    }
}

private struct MessageBox: View {
    let text: String
    let isWarning: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "info.circle")
                .foregroundStyle(isWarning ? .orange : .secondary)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(isWarning ? Color.orange.opacity(0.12) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }
}
