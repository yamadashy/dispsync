import NitsCore
import SwiftUI

/// The pages to choose from. Up and Down move through them, as in any sidebar.
struct SettingsSidebar: View {
    @ObservedObject var model: PanelModel
    @State private var hovered: SettingsPage?
    @FocusState private var isFocused: Bool
    /// A click needs no focus ring, the keyboard does.
    @State private var clicked = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
                Text(verbatim: "dispsync").font(.system(size: 18, weight: .semibold))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "dispsync"))
            .padding(.leading, 4)
            .padding(.top, 42)
            .padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    row(.general, tr("General"), symbol: "gearshape")
                    Text(tr("Displays")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                        .padding(EdgeInsets(top: 12, leading: 6, bottom: 3, trailing: 6))
                    ForEach(model.status.monitors) { row(.monitor($0.id), $0.name, symbol: "display") }
                    if model.status.monitors.isEmpty { noMonitor }
                    row(.about, tr("About dispsync"), symbol: "info.circle").padding(.top, 14)
                }
                // Room for the focus ring.
                .padding(2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onMoveCommand(perform: move)
            .onChange(of: isFocused) { if !isFocused { clicked = false } }
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.primary.opacity(0.035))
    }

    private var noMonitor: some View {
        let isUnsupported = model.status.problem == .unsupported
        return SidebarRow(title: tr(isUnsupported ? "Not Supported" : "Not Connected"), symbol: "display")
            .opacity(0.5)
            .help(tr(isUnsupported
                ? "This display can’t be controlled over DDC/CI, so it isn’t synced." : "No external display is connected."))
            .accessibilityElement(children: .combine)
    }

    private func row(_ page: SettingsPage, _ title: String, symbol: String) -> some View {
        let isSelected = model.selection.page == page
        return Button {
            clicked = true
            isFocused = true
            model.selection.choose(page)
        } label: {
            SidebarRow(
                title: title, symbol: symbol, isSelected: isSelected, isHovered: hovered == page,
                hasRing: isSelected && isFocused && !clicked)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(title)
        .onHover { if $0 { hovered = page } else if hovered == page { hovered = nil } }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func move(_ direction: MoveCommandDirection) {
        let pages = [.general] + model.status.monitors.map { SettingsPage.monitor($0.id) } + [.about]
        guard direction == .up || direction == .down, let index = pages.firstIndex(of: model.selection.page) else { return }
        clicked = false
        model.selection.choose(pages[min(max(index + (direction == .up ? -1 : 1), 0), pages.count - 1)])
    }
}

private struct SidebarRow: View {
    let title: String
    let symbol: String
    var isSelected = false
    var isHovered = false
    var hasRing = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        HStack(spacing: 9) {
            Image(systemName: symbol).symbolRenderingMode(.monochrome).font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(tile, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityHidden(true)
            // The end of a long name often tells two monitors apart.
            Text(title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(.primary.opacity(fill), in: shape)
        .overlay { if isSelected && contrast == .increased { shape.strokeBorder(.primary) } }
        .overlay { if hasRing { shape.strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3) } }
        .contentShape(shape)
    }

    private var tile: Color {
        let grey = Color(nsColor: .systemGray)
        return contrast == .increased ? grey : grey.opacity(colorScheme == .dark ? 0.6 : 0.85)
    }

    private var fill: Double {
        if isSelected { return contrast == .increased ? 0.18 : 0.09 }
        return isHovered ? 0.04 : 0
    }
}
