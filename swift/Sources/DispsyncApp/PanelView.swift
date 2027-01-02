import NitsCore
import SwiftUI

struct PanelView: View {
    @ObservedObject var model: PanelModel
    /// The title of the menu row under the pointer.
    @State private var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 12) {
                displays
                ForEach(model.messages) { MessageBox(text: $0.text, isWarning: $0.isWarning) }
            }
            .padding(.horizontal, MenuRow.inset)
            .padding(.bottom, 6)
            divider
            Toggle(isOn: Binding(get: { model.status.syncOn }, set: { model.syncChanged($0) })) {
                HStack(spacing: RowIcon.spacing) {
                    RowIcon(symbol: "arrow.triangle.2.circlepath")
                    Text(tr("Sync Brightness"))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .padding(.horizontal, MenuRow.inset)
            .padding(.vertical, 4)
            divider
            VStack(spacing: 0) {
                switch model.setupEntry {
                case .hidden: EmptyView()
                case .blocked(let reason): matchRow(obstacle: reason)
                case .start, .choose: matchRow()
                }
                MenuRow(title: tr("Settings…"), symbol: "gearshape", key: ",", hovered: $hovered, action: model.openSettings)
            }
            divider
            MenuRow(title: tr("Quit Dispsync"), key: "q", hovered: $hovered, action: model.quit)
        }
        .padding([.horizontal, .bottom], 8)
        .padding(.top, 14)
        .frame(width: 280)
        .fixedSize(horizontal: false, vertical: true)
        // Keeps the top still while the popover catches up with a new height.
        .frame(maxHeight: .infinity, alignment: .top)
        // The panel can close under the pointer, which then never leaves the row.
        .onReceive(NotificationCenter.default.publisher(for: NSPopover.didCloseNotification)) { _ in hovered = nil }
    }

    private func matchRow(obstacle: String? = nil) -> some View {
        MenuRow(
            title: tr("Match Color & Brightness…"), symbol: "display.2", obstacle: obstacle, hovered: $hovered,
            action: model.openSetupEntry)
    }

    private var divider: some View { Divider().padding(.horizontal, MenuRow.inset) }

    private var displays: some View {
        let status = model.status
        return VStack(spacing: 14) {
            VStack(spacing: 9) {
                row("laptopcomputer", tr("Built-in Display"), builtInValue ?? tr(isUnknown ? "Unknown" : "Off"), dim: builtInValue == nil)
                if let percent = model.held[.builtIn] ?? status.builtInPercent.map(Double.init) {
                    slider(.builtIn, tr("Built-in Display"), percent, max: 100)
                }
            }
            ForEach(status.monitors) { monitor in
                VStack(spacing: 9) {
                    if let value = value(of: monitor) {
                        row("display", monitor.name, value)
                    } else {
                        row("display", monitor.name, tr(monitor.problem == .notYet ? "Not Synced" : "No Response"), dim: true)
                    }
                    // With sync on, sync would undo what a monitor's slider does.
                    if !status.syncOn, !model.usesLyren, let current = monitor.value, let max = monitor.maxValue {
                        let target = SliderTarget.monitor(monitor.id)
                        slider(target, monitor.name, model.held[target] ?? Double(current), max: Double(max))
                    }
                }
            }
            if status.monitors.isEmpty {
                row("display", tr("External Monitor"), tr(isUnknown ? "Unknown" : status.problem == .unsupported ? "Not Supported" : "Not Connected"), dim: true)
            }
            if model.noWrite {
                Text(tr("No-write mode")).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Nothing tells what the displays show.
    private var isUnknown: Bool { model.status.problem == .engineStopped }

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
        // The engine in Lyren does not read the percentage yet.
        if modes == [.percent], !model.usesLyren { return percent }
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

    private func row(_ symbol: String, _ name: String, _ value: String, dim: Bool = false) -> some View {
        HStack(spacing: RowIcon.spacing) {
            RowIcon(symbol: symbol)
            // The end of a long name often tells two monitors apart.
            Text(name).truncationMode(.middle)
            Spacer(minLength: 0)
            Text(value).fontWeight(dim ? .regular : .semibold).foregroundStyle(dim ? .secondary : .primary)
                .layoutPriority(1)
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// The symbol a row starts with. All take the same width, so the texts line up.
private struct RowIcon: View {
    static let spacing: CGFloat = 10
    let symbol: String

    var body: some View {
        Image(systemName: symbol).symbolRenderingMode(.monochrome).font(.system(size: 15))
            .frame(width: 20, height: 18).accessibilityHidden(true)
    }
}

/// A row that works like a menu item: highlighted under the pointer, with its shortcut on the right.
private struct MenuRow: View {
    /// From the edge of the highlight to the content.
    static let inset: CGFloat = 8
    let title: String
    var symbol: String?
    /// With Command.
    var key: Character?
    /// Why the row does not work now.
    var obstacle: String?
    @Binding var hovered: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: RowIcon.spacing) {
                if let symbol { RowIcon(symbol: symbol) }
                Text(title)
                Spacer(minLength: 0)
                if let key { Text(verbatim: "⌘\(key.uppercased())").foregroundStyle(.secondary) }
            }
            .opacity(obstacle == nil ? 1 : 0.4)
        }
        .buttonStyle(Style(isHovered: hovered == title && obstacle == nil))
        .keyboardShortcut(key.map { KeyboardShortcut(KeyEquivalent($0), modifiers: .command) })
        .disabled(obstacle != nil)
        .accessibilityLabel(title)
        .accessibilityHint(obstacle ?? "")
        .help(obstacle ?? "")
        .onContinuousHover {
            if case .active = $0 { hovered = title } else if hovered == title { hovered = nil }
        }
    }

    private struct Style: ButtonStyle {
        let isHovered: Bool

        func makeBody(configuration: Configuration) -> some View {
            let shape = RoundedRectangle(cornerRadius: 8)
            configuration.label
                .padding(.horizontal, MenuRow.inset)
                .padding(.vertical, 6)
                .background(.primary.opacity(configuration.isPressed ? 0.16 : isHovered ? 0.08 : 0), in: shape)
                .contentShape([.interaction, .focusEffect], shape)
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
