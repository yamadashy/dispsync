import AppKit
import NitsCore

/// Every step of the guided setup, with the built-in display on the left. The greys are as drawn: on real
/// screens the dark step looks darker, because the light behind them is turned down.
func renderSetup(into folder: URL, _ language: String) throws {
    let (left, right) = (NSSize(width: 1512, height: 982), NSSize(width: 1920, height: 1080))
    var monitor = MonitorStatus(id: "A", settingsKey: "A", name: "DELL U2723QX")
    monitor.currentPercent = 93
    let setup = GuidedSetup(for: monitor, settings: MonitorSettings()) { _ in }

    /// As if the built-in display had reached the step's level.
    func settle() {
        let level = setup.demand?.builtInNits
        setup.update(SetupStatus(share: level.map { $0 / 400 }, builtInNits: level, percent: level.map { $0 / 4 }, isSettled: true))
    }
    func save(_ builtIn: NSView, _ external: NSView, _ state: String = "") throws {
        let both = PlainView(.black)
        both.frame.size = NSSize(width: left.width + 40 + right.width, height: right.height)
        builtIn.frame = NSRect(origin: .zero, size: left)
        external.frame = NSRect(origin: NSPoint(x: left.width + 40, y: 0), size: right)
        both.addSubview(builtIn)
        both.addSubview(external)
        let window = KeyLookingWindow(contentRect: both.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = both
        let name = "setup-\(setup.step.part + 1)\(state)-\(language).png"
        try draw(both, in: window, .aqua, scale: 1, to: folder.appending(path: name))
    }
    func saveStep(preparing: Bool = false) throws {
        if !preparing { settle() }
        let builtIn = SetupScreenView(builtInFor: setup.step, monitorName: monitor.name, size: left, actions: SetupActions())
        builtIn.paint(in: .deviceRGB)
        builtIn.show(setup)
        if setup.step == .white {
            let patches = WhitePatchesView()
            patches.frame.size = right
            patches.say(setup.picker)
            patches.show(setup.picker, preview: .straight, colorSpace: .deviceRGB, animated: false)
            return try save(builtIn, patches)
        }
        let external = SetupScreenView(monitorFor: setup.step, monitorName: monitor.name, size: right, actions: SetupActions())
        external.paint(in: .deviceRGB)
        external.show(setup)
        try save(builtIn, external, preparing ? "-preparing" : setup.step == .check ? "-check" : "")
    }

    try saveStep()
    setup.next()
    try saveStep()
    for column in [-1, 1, 0] { setup.choose(WhitePicker.Place(column: column, row: 0)) }
    try saveStep()
    setup.next()
    try saveStep(preparing: true)
    settle()
    for _ in 0..<6 { setup.nudge(1) }
    try saveStep()
    setup.next()
    settle()
    for _ in 0..<5 { setup.nudge(-1) }
    try saveStep()
    setup.next()

    /// Stands in for the owner's own windows.
    func desktop(_ size: NSSize) -> NSView {
        let desktop = PlainView(NSColor(white: 0.42, alpha: 1))
        desktop.frame.size = size
        let window = PlainView(NSColor(white: 0.96, alpha: 1))
        window.frame = NSRect(x: size.width * 0.18, y: size.height * 0.24, width: size.width * 0.64, height: size.height * 0.62)
        desktop.addSubview(window)
        return desktop
    }
    let external = desktop(right)
    let bar = SetupBarView(turnsSyncOn: true, actions: SetupActions(), startOver: {}, showBefore: { _ in })
    bar.setFrameOrigin(NSPoint(x: right.width / 2 - bar.frame.width / 2, y: 40))
    external.addSubview(bar)
    try save(desktop(left), external)
}
