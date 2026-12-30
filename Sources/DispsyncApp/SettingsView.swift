import NitsCore
import SwiftUI

/// The settings window: a sidebar, and the page chosen there.
struct SettingsView: View {
    /// Holds a monitor's page with all its notes, so the window keeps its size on every page.
    static let size = CGSize(width: 720, height: 520)

    @ObservedObject var model: PanelModel

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(model: model).frame(width: 196)
            Divider()
            page.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .frame(width: Self.size.width, height: min(Self.size.height, model.settingsMaxHeight))
    }

    @ViewBuilder private var page: some View {
        if let monitor = model.current {
            MonitorPage(model: model, monitor: monitor).id(monitor.id)
        } else if model.selection.page == .about {
            AboutPage()
        } else {
            GeneralPage(model: model)
        }
    }
}

extension NSWindow {
    /// Merges the title bar into the settings.
    func styleForSettings() {
        styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        standardWindowButton(.zoomButton)?.isHidden = true
        title = tr("Settings")
    }
}
