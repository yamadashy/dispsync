import NitsCore
import SwiftUI

/// The groups of a page, one below the other. Scrolls if the window is too low for them.
struct SettingsPageLayout<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) { content }
                .padding(EdgeInsets(top: 30, leading: 20, bottom: 20, trailing: 20))
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// Rows on a soft grey card, with a small grey name above that has the group's own Reset on the right.
struct SettingsGroup<Content: View>: View {
    var title: String?
    var reset: Reset?
    var footer: String?
    @ViewBuilder let content: Content
    @Environment(\.colorSchemeContrast) private var contrast

    struct Reset {
        /// Says which Reset this is, for VoiceOver.
        let label: String
        let isEnabled: Bool
        let action: () -> Void
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        VStack(alignment: .leading, spacing: 7) {
            if let title { header(title) }
            VStack(spacing: 0) { content }
                .padding(.horizontal, 12)
                .background(.primary.opacity(0.045), in: shape)
                .overlay { if contrast == .increased { shape.strokeBorder(.secondary) } }
            if let footer {
                Text(footer).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
            }
        }
    }

    private func header(_ title: String) -> some View {
        HStack {
            Text(title).fontWeight(.semibold).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
            Spacer()
            if let reset {
                Button(tr("Reset"), action: reset.action)
                    .buttonStyle(.borderless)
                    .foregroundStyle(reset.isEnabled ? .secondary : .tertiary)
                    .disabled(!reset.isEnabled)
                    .accessibilityLabel(reset.label)
            }
        }
        .padding(.horizontal, 12)
    }
}

/// The name of a row, with an explanation under it.
struct SettingsLabel: View {
    let title: String
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let note {
                Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A row with its name on the left and a control on the right.
struct SettingsRow<Content: View>: View {
    let title: String
    var note: String?
    var isFirst = false
    @ViewBuilder let content: Content

    var body: some View {
        HStack {
            SettingsLabel(title: title, note: note)
            Spacer()
            content
        }
        .settingsRow(isFirst: isFirst)
    }
}

extension View {
    /// The height of a row, and the line that parts it from the one above.
    func settingsRow(isFirst: Bool = false) -> some View {
        padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 42)
            .overlay(alignment: .top) { if !isFirst { Divider() } }
    }
}

/// A row whose slider has 0 in the middle.
struct CentredSliderRow: View {
    let title: String
    /// What the right end means, if the title names only the left one.
    var end: String?
    /// The guided setup can find one outside the range. The knob then stays at the end.
    let value: Double
    let range: ClosedRange<Double>
    let set: (Double) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(title).lineLimit(1).frame(width: 78, alignment: .leading)
            slider
                .labelsHidden()
                .controlSize(.small)
                .background { Capsule().fill(.tertiary).frame(width: 2, height: 14) }
                .accessibilityLabel(end.map { "\(title) – \($0)" } ?? title)
                .accessibilityValue(number)
            if let end { Text(end).lineLimit(1).fixedSize().frame(width: 44, alignment: .leading) }
            Text(number)
                .monospacedDigit().foregroundStyle(.secondary).lineLimit(1).fixedSize()
                .frame(width: 34, alignment: .trailing)
        }
        .settingsRow()
    }

    /// Rounded first, so that a little below 0 is not "-0".
    private var number: String {
        let whole = Int(value.rounded())
        return whole == 0 ? "0" : String(format: "%+d", whole)
    }

    @ViewBuilder private var slider: some View {
        let position = Binding(
            get: { min(max(value, range.lowerBound), range.upperBound) }, set: { set(wholeStepSnappingToZero($0)) })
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
