import NitsCore
import SwiftUI

struct PanelView: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            displays
            if let message = model.message { MessageBox(text: message, isWarning: model.isWarning) }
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
            let builtIn = status.mode == .percent
                ? status.builtInPercent.map { tr("\($0)%") }
                : status.nits.map { tr("\(Int($0.rounded())) nits") }
            row(tr("Built-in Display"), builtIn ?? tr("Off"), dim: builtIn == nil)
            if let name = status.displayName, let value = monitorValue {
                row(name, value)
            } else if status.problem == .noAnswer {
                row(status.displayName ?? tr("External Monitor"), tr("No Response"), dim: true)
            } else if status.problem == .unsupported {
                row(tr("External Monitor"), tr("Not Supported"), dim: true)
            } else {
                row(tr("External Monitor"), tr("Not Connected"), dim: true)
            }
            if model.noWrite {
                Text(tr("No-write mode")).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var monitorValue: String? {
        let status = model.status
        guard let current = status.currentPercent else { return nil }
        if status.mode == .percent { return tr("\(current)%") }
        guard let nits = status.currentNits else { return nil }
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
