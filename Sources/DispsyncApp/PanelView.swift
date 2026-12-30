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
                Text("明るさを同期").fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            Divider()
            details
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
            row("内蔵ディスプレイ", status.nits.map { "\(Int($0.rounded())) nits" } ?? "オフ", dim: status.nits == nil)
            if let name = status.displayName, let current = status.currentPercent, let nits = status.currentNits {
                // A monitor at 0% still shines, so there is no number to give.
                row(name, current == 0 || nits < 0.5 ? "最小" : "約 \(Int(nits.rounded())) nits")
            } else if status.problem == .noAnswer {
                row("外部モニター", "応答なし", dim: true)
            } else {
                row("DELL", "接続されていません", dim: true)
            }
            if model.noWrite {
                Text("書き込みなしモード").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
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

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                model.showsDetails.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(model.showsDetails ? 90 : 0))
                        .frame(width: 10)
                    Text("詳細設定")
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(model.showsDetails ? "開いています" : "閉じています")
            if model.showsDetails { calibration }
        }
    }

    private var calibration: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("見た目を合わせる")
                Spacer()
                Button("リセット") { model.calibration = Calibration() }
                    .controlSize(.small)
                    .disabled(model.calibration == Calibration())
            }
            slider("明るいとき", model.calibration.bright, Calibration.brightRange) {
                model.calibration = Calibration(bright: $0, dark: model.calibration.dark)
            }
            slider("暗いとき", model.calibration.dark, Calibration.darkRange) {
                model.calibration = Calibration(bright: model.calibration.bright, dark: $0)
            }
            Text("右に動かすと外部モニターが明るくなります。")
                .font(.caption).foregroundStyle(.secondary)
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

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("元の明るさに戻す", action: model.restore)
                    .disabled(model.status.savedValue == nil)
                Spacer()
                if model.status.savedValue != nil {
                    Text("同期も止まります").font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Toggle("ログイン時に開く", isOn: Binding(
                    get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) }))
                    .toggleStyle(.checkbox)
                    .disabled(model.noWrite)
                Spacer()
                Button("終了", action: model.quit)
            }
            if let note = model.loginNote { Text(note).font(.caption).foregroundStyle(.secondary) }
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
