import AppKit
import NitsCore
import SwiftUI

/// Draws the panel with made-up values into PNG files. Touches no display.
func renderPanel(into folder: URL) throws {
    func status(_ change: (inout SyncStatus) -> Void) -> SyncStatus {
        var status = SyncStatus()
        status.nits = 312
        status.displayName = "DELL U2723QX"
        status.currentPercent = 93
        change(&status)
        return status
    }
    let states: [(String, SyncStatus)] = [
        ("sync-off", status { _ in }),
        ("sync-on", status { ($0.syncOn, $0.currentPercent, $0.savedValue) = (true, 77, 93) }),
        ("not-connected", status {
            ($0.syncOn, $0.savedValue, $0.problem) = (true, 93, .notConnected)
            ($0.displayName, $0.currentPercent) = (nil, nil)
        }),
        ("conflict", status { ($0.savedValue, $0.currentPercent, $0.problem) = (93, 52, .conflict) }),
    ]
    // Each state with the details closed, and one with them open.
    let pictures = states.map { ($0.0, $0.1, false) } + [("details-open", states[1].1, true)]
    for (name, status, showsDetails) in pictures {
        for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let model = PanelModel(noWrite: false)
            model.showsDetails = showsDetails
            if status.syncOn { model.calibration = Calibration(bright: 0, dark: -6) }
            var status = status
            status.currentNits = status.currentPercent.flatMap {
                Mapping(ratedMaxNits: 400, calibration: model.calibration)?.nits(forPercent: Double($0))
            }
            model.status = status
            let view = NSHostingView(rootView: PanelView(model: model)
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.controlActiveState, .key))
            let window = KeyLookingWindow(
                contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: .borderless,
                backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: appearance)
            window.contentView = view
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            guard let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { throw Failure("no bitmap") }
            bitmap.size = view.bounds.size
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!
                .write(to: folder.appending(path: "panel-\(name)-\(look).png"))
        }
    }
}

/// Never shown, but its controls draw as in the active window.
private final class KeyLookingWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    @objc(_hasActiveAppearance) var hasActiveAppearance: Bool { true }
    @objc(_hasKeyAppearance) var hasKeyAppearance: Bool { true }
}
