import AppKit
import NitsCore
import SwiftUI

/// Draws the panel and the settings window with made-up values into PNG files, in the language the app runs in. Touches no display.
/// Run it from the built bundle, which holds the translations.
func renderPanel(into folder: URL) throws {
    guard Bundle.main.url(forResource: "Localizable", withExtension: "strings") != nil else {
        throw Failure("no translations here: run this from dist/dispsync.app")
    }
    let language = Bundle.main.preferredLocalizations.first ?? "en"

    /// A monitor that shows `percent`, or does not answer.
    func monitor(
        _ percent: Int?, _ name: String = "DELL U2723QX", mode: MatchMode = .nits, unknown: Bool = false,
        problem: SyncStatus.Problem? = nil, calibration: Calibration = Calibration()
    ) -> MonitorStatus {
        var monitor = MonitorStatus(id: name, settingsKey: name, name: name)
        monitor.settings = MonitorSettings(mode: mode, nits: calibration, percent: calibration)
        monitor.mode = unknown ? .percent : mode
        monitor.maxNitsUnknown = unknown
        monitor.currentPercent = percent
        (monitor.value, monitor.maxValue) = (percent, percent == nil ? nil : 100)
        monitor.problem = problem
        if monitor.mode == .nits {
            monitor.currentNits = percent.flatMap {
                Mapping(ratedMaxNits: 400, calibration: calibration)?.nits(forPercent: Double($0))
            }
        }
        return monitor
    }
    func status(
        _ monitors: [MonitorStatus], on: Bool = true, nits: Double? = 312, problem: SyncStatus.Problem? = nil
    ) -> SyncStatus {
        var status = SyncStatus()
        (status.syncOn, status.nits, status.monitors, status.problem) = (on, nits, monitors, problem)
        status.builtInPercent = nits == nil ? nil : 75
        return status
    }
    let calibrated = Calibration(bright: 0, dark: -6)
    func synced(_ problem: SyncStatus.Problem? = nil) -> MonitorStatus {
        var monitor = monitor(77, problem: problem, calibration: calibrated)
        monitor.settings.white = WhiteTint(cool: -6, pink: 2)
        return monitor
    }
    let lg = monitor(75, "LG ULTRAFINE", unknown: true)

    let states: [(String, SyncStatus)] = [
        ("sync-off", status([monitor(93)], on: false)),
        ("sync-on", status([synced()])),
        ("minimum", status([monitor(0, calibration: calibrated)], nits: 4)),
        ("built-in-off", status([synced()], nits: nil, problem: .builtInOff)),
        ("not-connected", status([], problem: .notConnected)),
        ("unsupported", status([], problem: .unsupported)),
        ("no-answer", status([monitor(nil, problem: .noAnswer)])),
        ("not-taken", status([synced(.notTaken)])),
        ("conflict", status([monitor(52, problem: .conflict)], on: false)),
        ("percent", status([monitor(75, mode: .percent)])),
        ("auto-percent", status([lg])),
        ("two-displays", status([synced(), lg])),
        ("two-displays-off", status([monitor(93), lg], on: false)),
        ("one-stopped", status([synced(), monitor(52, "LG ULTRAFINE", unknown: true, problem: .conflict)])),
        // The no-write label.
        ("notes", status([monitor(93)], on: false)),
    ]
    for (name, status) in states {
        for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let model = PanelModel(noWrite: name == "notes")
            model.status = status
            let view = NSHostingView(rootView: PanelView(model: model)
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.controlActiveState, .key))
            let window = KeyLookingWindow(
                contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: .borderless,
                backing: .buffered, defer: false)
            window.contentView = view
            try draw(view, in: window, appearance, to: folder.appending(path: "panel-\(name)-\(language)-\(look).png"))
        }
    }
    // The settings window; "notes" has the longest note about the login item.
    let windows: [(String, SyncStatus)] = [
        ("nits", status([synced()])),
        ("percent", status([monitor(75, mode: .percent)])),
        ("auto-percent", status([lg])),
        ("two-displays", status([synced(), lg])),
        ("no-display", status([], problem: .notConnected)),
        ("notes", status([synced()])),
    ]
    for (name, status) in windows {
        for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let model = PanelModel(noWrite: name == "notes")
            model.loginNeedsApproval = name == "notes"
            model.status = status
            let content = NSHostingView(rootView: SettingsView(model: model).environment(\.controlActiveState, .key))
            let window = KeyLookingWindow(
                contentRect: NSRect(origin: .zero, size: content.fittingSize), styleMask: [.titled, .closable],
                backing: .buffered, defer: false)
            window.title = tr("Settings")
            window.contentView = content
            // With the title bar.
            let frame = content.superview!
            try draw(frame, in: window, appearance, to: folder.appending(path: "settings-\(name)-\(language)-\(look).png"))
        }
    }
}

private func draw(_ view: NSView, in window: NSWindow, _ appearance: NSAppearance.Name, to file: URL) throws {
    window.appearance = NSAppearance(named: appearance)
    view.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { throw Failure("no bitmap") }
    bitmap.size = view.bounds.size
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: file)
}

/// Never shown, but its controls draw as in the active window.
private final class KeyLookingWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    @objc(_hasActiveAppearance) var hasActiveAppearance: Bool { true }
    @objc(_hasKeyAppearance) var hasKeyAppearance: Bool { true }
}
