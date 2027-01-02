import AppKit
import NitsCore
import SwiftUI

/// Draws the panel, the settings window, the color picker and the guided setup with made-up values into PNG files, in the language the app runs in. Touches no display.
/// Run it from the built bundle, which holds the translations.
func renderPanel(into folder: URL) throws {
    guard Bundle.main.url(forResource: "Localizable", withExtension: "strings") != nil else {
        throw Failure("no translations here: run this from dist/Dispsync.app")
    }
    SetupLook.isStill = true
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
                Mapping(ratedMaxNits: 400, calibration: calibration)?.nits(forPercent: min(Double($0), 100))
            }
        }
        return monitor
    }
    func status(
        _ monitors: [MonitorStatus], on: Bool = true, nits: Double? = 312, percent: Int = 75, problem: SyncStatus.Problem? = nil
    ) -> SyncStatus {
        var status = SyncStatus()
        (status.syncOn, status.nits, status.monitors, status.problem) = (on, nits, monitors, problem)
        status.builtInPercent = nits == nil ? nil : percent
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
        ("minimum", status([monitor(0, calibration: calibrated)], nits: 4, percent: 0)),
        ("built-in-off", status([synced()], nits: nil, problem: .builtInOff)),
        ("not-connected", status([], problem: .notConnected)),
        ("unsupported", status([], problem: .unsupported)),
        ("no-answer", status([monitor(nil, problem: .noAnswer)])),
        ("not-taken", status([synced(.notTaken)])),
        ("conflict", status([monitor(52, problem: .conflict)], on: false)),
        ("above-maximum", status([monitor(101, problem: .aboveMaximum)], on: false)),
        ("percent", status([monitor(75, mode: .percent)])),
        ("auto-percent", status([lg])),
        ("two-displays", status([synced(), lg])),
        ("two-displays-off", status([monitor(93), lg], on: false)),
        ("one-stopped", status([synced(), monitor(52, "LG ULTRAFINE", unknown: true, problem: .conflict)])),
        // The no-write label.
        ("notes", status([monitor(93)], on: false)),
        ("lyren", status([synced()])),
        ("lyren-off", status([monitor(93)], on: false)),
        ("lyren-percent", status([monitor(nil, mode: .percent, problem: .notYet)])),
        ("lyren-two", status([synced(), monitor(nil, "DELL U2723QE", problem: .notYet), monitor(nil, "LG ULTRAFINE", unknown: true, problem: .notYet)])),
        ("lyren-stopped", status([], nits: nil, problem: .engineStopped)),
    ]
    for (name, status) in states {
        for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let model = PanelModel(noWrite: name == "notes", usesLyren: name.hasPrefix("lyren"))
            model.startGuidedSetup = { _ in }
            if name == "built-in-off" { model.whitePickerProblem = { _ in .builtInOff } }
            model.status = status
            if model.usesLyren { model.status.builtInPercent = nil }  // It does not read the slider yet.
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
    // What the guided setup may find for a monitor much dimmer than expected, outside the sliders.
    let outside = monitor(77, calibration: Calibration(bright: 63.4, dark: -108.6))
    // The settings window; "notes" has the longest note about the login item, and a macOS without the sensor choice.
    let windows: [(String, SyncStatus)] = [
        ("nits", status([synced()])),
        ("percent", status([monitor(75, mode: .percent)])),
        ("auto-percent", status([lg])),
        ("two-displays", status([synced(), lg])),
        ("lid-closed", status([synced()], nits: nil, problem: .builtInOff)),
        ("outside", status([outside])),
        ("no-display", status([], problem: .notConnected)),
        ("general", status([synced()])),
        ("notes", status([synced()])),
        ("about", status([synced()])),
        ("lyren", status([synced()])),
        ("lyren-percent", status([monitor(nil, mode: .percent, problem: .notYet)])),
        ("lyren-general", status([synced()])),
    ]
    for (name, status) in windows {
        for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let model = PanelModel(noWrite: name == "notes", usesLyren: name.hasPrefix("lyren"))
            model.loginNeedsApproval = name == "notes"
            model.canTellUserChanges = name != "notes"
            model.status = status
            model.startGuidedSetup = { _ in }
            if name == "lid-closed" { model.whitePickerProblem = { _ in .builtInOff } }
            if ["general", "notes", "lyren-general"].contains(name) { model.selection.choose(.general) }
            if name == "about" { model.selection.choose(.about) }
            let content = NSHostingView(rootView: SettingsView(model: model).environment(\.controlActiveState, .key))
            content.safeAreaRegions = []
            let window = KeyLookingWindow(
                contentRect: NSRect(origin: .zero, size: SettingsView.size), styleMask: .titled,
                backing: .buffered, defer: false)
            window.styleForSettings()
            window.contentView = content
            // With the title bar.
            let frame = content.superview!
            try draw(frame, in: window, appearance, to: folder.appending(path: "settings-\(name)-\(language)-\(look).png"))
        }
    }
    try renderWhitePicker(into: folder, language)
    try renderSetup(into: folder, language)
}

/// The first round on each screen, and the result with the built-in display on the left.
private func renderWhitePicker(into folder: URL, _ language: String) throws {
    let (builtIn, external) = (NSSize(width: 1512, height: 982), NSSize(width: 1920, height: 1080))
    func render(_ picker: WhitePicker) -> (reference: WhiteReferenceView, monitor: WhitePatchesView) {
        let (reference, monitor) = (WhiteReferenceView(monitorName: "DELL U2723QX"), WhitePatchesView())
        reference.frame.size = builtIn
        monitor.frame.size = external
        reference.show(picker.stage, colorSpace: .deviceRGB)
        monitor.show(picker, preview: .straight, colorSpace: .deviceRGB, animated: false)
        return (reference, monitor)
    }
    func save(_ view: NSView, _ name: String) throws {
        let window = KeyLookingWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        try draw(view, in: window, .aqua, scale: 1, to: folder.appending(path: "picker-\(name)-\(language).png"))
    }
    let picker = WhitePicker(start: WhiteTint()) { _ in }
    let first = render(picker)
    try save(first.monitor, "grid")
    try save(first.reference, "reference")
    for column in [-1, 1, 1] { picker.choose(WhitePicker.Place(column: column, row: 0)) }
    let result = render(picker)
    let both = PlainView(.black)
    both.frame.size = NSSize(width: builtIn.width + 40 + external.width, height: external.height)
    result.monitor.frame.origin.x = builtIn.width + 40
    both.addSubview(result.reference)
    both.addSubview(result.monitor)
    try save(both, "result")
}

func draw(
    _ view: NSView, in window: NSWindow, _ appearance: NSAppearance.Name, scale: CGFloat = 2, to file: URL
) throws {
    window.appearance = NSAppearance(named: appearance)
    view.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale), pixelsHigh: Int(view.bounds.height * scale),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { throw Failure("no bitmap") }
    bitmap.size = view.bounds.size
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: file)
}

/// Never shown, but its controls draw as in the active window.
final class KeyLookingWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    @objc(_hasActiveAppearance) var hasActiveAppearance: Bool { true }
    @objc(_hasKeyAppearance) var hasKeyAppearance: Bool { true }
}
