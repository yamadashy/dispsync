import NitsCore
import SwiftUI

/// The start of a row in the settings: a symbol, then the name.
struct SettingsLabel: View {
    let title: String
    let symbol: String

    init(_ title: String, symbol: String) { (self.title, self.symbol) = (title, symbol) }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15)).frame(width: 20).accessibilityHidden(true)
            Text(title)
        }
    }
}

/// A row whose slider has 0 in the middle.
struct CentredSliderRow: View {
    let title: String
    let symbol: String
    /// What the right end means, if the title names only the left one.
    var end: String?
    let value: Double
    let range: ClosedRange<Double>
    let set: (Double) -> Void

    var body: some View {
        HStack(spacing: 10) {
            SettingsLabel(title, symbol: symbol).frame(width: 122, alignment: .leading)
            slider
                .labelsHidden()
                .controlSize(.small)
                .background { Capsule().fill(.tertiary).frame(width: 2, height: 14) }
                .accessibilityLabel(end.map { "\(title) – \($0)" } ?? title)
            if let end { Text(end).frame(width: 48, alignment: .leading) }
            Text(value == 0 ? "0" : String(format: "%+.0f", value))
                .monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 30, alignment: .trailing)
        }
    }

    @ViewBuilder private var slider: some View {
        let position = Binding(get: { value }, set: { set(wholeStepSnappingToZero($0)) })
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            // Without a neutral value the track fills from the left end.
            Slider(value: position, in: range, neutralValue: 0) { Text(title) }
        } else {
            Slider(value: position, in: range) { Text(title) }
        }
        #else
        Slider(value: position, in: range) { Text(title) }
        #endif
    }
}

/// The last row of a group of sliders: what they do, and their own Reset.
struct SettingsResetRow: View {
    let hint: String
    /// Says which Reset this is, for VoiceOver.
    let label: String
    let isEnabled: Bool
    let reset: () -> Void

    var body: some View {
        HStack {
            Text(hint).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(tr("Reset"), action: reset).disabled(!isEnabled).accessibilityLabel(label)
        }
    }
}
