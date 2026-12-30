import AppKit
import NitsCore
import SwiftUI

/// Draws the panel with made-up values into PNG files, in the language the app runs in. Touches no display.
/// Run it from the built bundle, which holds the translations.
func renderPanel(into folder: URL) throws {
    guard Bundle.main.url(forResource: "Localizable", withExtension: "strings") != nil else {
        throw Failure("no translations here: run this from dist/dispsync.app")
    }
    let language = Bundle.main.preferredLocalizations.first ?? "en"

    func status(_ change: (inout SyncStatus) -> Void) -> SyncStatus {
        var status = SyncStatus()
        status.nits = 312
        status.displayName = "DELL U2723QX"
        status.currentPercent = 93
        change(&status)
        return status
    }
    func synced(_ problem: SyncStatus.Problem? = nil) -> SyncStatus {
        status { ($0.syncOn, $0.currentPercent, $0.savedValue, $0.problem) = (true, 77, 93, problem) }
    }
    /// No monitor is attached in these states.
    func unattached(_ problem: SyncStatus.Problem) -> SyncStatus {
        status {
            ($0.syncOn, $0.savedValue, $0.problem) = (true, 93, problem)
            ($0.displayName, $0.currentPercent) = (nil, nil)
        }
    }
    let states: [(String, SyncStatus)] = [
        ("sync-off", status { _ in }),
        ("sync-on", synced()),
        ("details-open", synced()),
        ("minimum", status { ($0.syncOn, $0.nits, $0.currentPercent, $0.savedValue) = (true, 4, 0, 93) }),
        ("built-in-off", status {
            ($0.syncOn, $0.nits, $0.currentPercent, $0.savedValue, $0.problem) = (true, nil, 77, 93, .builtInOff)
        }),
        ("not-connected", unattached(.notConnected)),
        ("other-display", unattached(.otherDisplay(savedName: "DELL U2723QE"))),
        ("unknown-model", unattached(.unknownModel(name: "DELL U3223QE"))),
        ("no-answer", unattached(.noAnswer)),
        ("not-taken", synced(.notTaken)),
        ("save-failed", synced(.saveFailed)),
        ("conflict", status { ($0.savedValue, $0.currentPercent, $0.problem) = (93, 52, .conflict) }),
        ("restore-failed", status { ($0.savedValue, $0.currentPercent, $0.problem) = (93, 77, .restoreFailed) }),
        // The no-write label and the longest note about the login item.
        ("notes", status { _ in }),
    ]
    for (name, status) in states {
        for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let model = PanelModel(noWrite: name == "notes")
            model.showsDetails = name == "details-open"
            if name == "notes" {
                model.loginNote = String(localized: "Allow dispsync in System Settings under Login Items.")
            }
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
                .write(to: folder.appending(path: "panel-\(name)-\(language)-\(look).png"))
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
