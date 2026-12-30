import AppKit
import NitsCore

/// Runs a WhitePicker in a full-screen window on each of the two screens.
final class WhitePickerWindows {
    private let screens: WhitePickerScreens
    private let preview: () -> TintPreview
    private var picker: WhitePicker!
    private let reference: PickerPanel
    private let monitor: PickerPanel
    private let referenceView: WhiteReferenceView
    private let patchesView: WhitePatchesView
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    /// `preview` is asked again for every picture, in case the monitor's table has changed.
    /// `finished` gets the tint to use, or nil. By then the windows are gone.
    init(
        screens: WhitePickerScreens, monitorName: String, start: WhiteTint, preview: @escaping () -> TintPreview,
        finished: @escaping (WhiteTint?) -> Void
    ) {
        self.screens = screens
        self.preview = preview
        referenceView = WhiteReferenceView(monitorName: monitorName)
        patchesView = WhitePatchesView()
        reference = PickerPanel(on: screens.builtIn, showing: referenceView)
        monitor = PickerPanel(on: screens.monitor, showing: patchesView)
        picker = WhitePicker(start: start) { [weak self] tint in
            self?.close()
            finished(tint)
        }
        referenceView.use = { [weak self] in self?.picker.use() }
        referenceView.startOver = { [weak self] in
            self?.picker.startOver()
            self?.update(pause: true)
        }
        referenceView.cancel = { [weak self] in self?.picker.cancel() }
        patchesView.choose = { [weak self] in self?.choose($0) }
        for panel in [reference, monitor] { panel.key = { [weak self] in self?.press($0) ?? false } }
    }

    func show() {
        watchSystem()
        NSApp.activate(ignoringOtherApps: true)
        for panel in [reference, monitor] { panel.orderFrontRegardless() }
        update(pause: false)
    }

    private func close() {
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
        for panel in [reference, monitor] { panel.orderOut(nil) }
        // The click or key that ended it may still be on its way through a window.
        DispatchQueue.main.async { withExtendedLifetime(self) {} }
    }

    private func choose(_ place: WhitePicker.Place) {
        picker.choose(place)
        update(pause: true)
    }

    /// `pause` leaves the grid empty for a moment. It shows that a new round has begun, whose
    /// patches may look much like the last, and keeps a double click from choosing twice.
    private func update(pause: Bool) {
        guard picker.stage != .finished else { return }
        referenceView.show(picker.stage, colorSpace: reference.matchScreen())
        patchesView.show(picker, preview: preview(), colorSpace: monitor.matchScreen(), pause: pause)
        if picker.stage == .result { reference.makeKeyAndOrderFront(nil) } else { monitor.makeKeyAndOrderFront(nil) }
    }

    /// Whether the key was for the picker. It is the same on both screens.
    private func press(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        if event.keyCode == 53 {  // Esc
            picker.cancel()
            return true
        }
        let isReturn = event.specialKey == .carriageReturn || event.specialKey == .enter
        // A Return that is held down would run through all the rounds.
        if isReturn && event.isARepeat { return true }
        switch picker.stage {
        case .round:
            func move(_ columns: Int, _ rows: Int) {
                monitor.makeKey()
                patchesView.moveFocus { picker.place(from: $0, columns: columns, rows: rows) }
            }
            switch event.specialKey {
            case .leftArrow: move(-1, 0)
            case .rightArrow: move(1, 0)
            case .upArrow: move(0, -1)
            case .downArrow: move(0, 1)
            case _ where isReturn: patchesView.chooseFocused()
            default: return false
            }
            return true
        case .result where isReturn:
            picker.use()
            return true
        default:
            return false
        }
    }

    // MARK: System events

    private func watchSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ] {
            watch(workspace, name) { $0.picker.cancel() }
        }
        // This also comes when only HDR or a profile changes. Then the colours are worked out again.
        watch(.default, NSApplication.didChangeScreenParametersNotification) {
            if $0.screensAreTheSame { $0.update(pause: false) } else { $0.picker.cancel() }
        }
        watch(.default, NSWindow.didChangeScreenProfileNotification) { $0.update(pause: false) }
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping (WhitePickerWindows) -> Void) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            if let self { action(self) }
        }
        observers.append((center, observer))
    }

    private var screensAreTheSame: Bool {
        [(screens.builtIn, reference), (screens.monitor, monitor)].allSatisfy { screen, panel in
            guard let id = screen.displayID, CGDisplayIsInMirrorSet(id) == 0 else { return false }
            return NSScreen.with(id)?.frame == panel.frame
        }
    }
}

/// Covers one screen, above the menu bar, the Dock and other apps' full-screen spaces.
private final class PickerPanel: NSPanel {
    var key: (NSEvent) -> Bool = { _ in false }

    private let displayID: CGDirectDisplayID?

    init(on screen: NSScreen, showing view: NSView) {
        displayID = screen.displayID
        // Nonactivating, so that it gets the keys even if macOS does not let the app come to the front.
        super.init(
            contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        hasShadow = false
        appearance = NSAppearance(named: .aqua)
        // The last round's steps are only one or two levels of 8 bits.
        depthLimit = .sixtyfourBitRGB
        title = tr("Match White…")
        contentView = view
        setFrame(screen.frame, display: false)
    }

    /// Takes over the screen's colour space, so that nothing converts the colours. The profile can change meanwhile.
    func matchScreen() -> NSColorSpace {
        let space = displayID.flatMap(NSScreen.with)?.colorSpace ?? .deviceRGB
        if colorSpace != space { colorSpace = space }
        return space
    }

    override var canBecomeKey: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, key(event) { return }
        super.sendEvent(event)
    }
}
