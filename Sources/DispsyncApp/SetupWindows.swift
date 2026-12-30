import AppKit
import NitsCore

/// Runs a GuidedSetup: a full-screen window on each of the two screens, and in the end a small bar on the monitor.
final class SetupWindows {
    /// Longer than one missed answer or one failed write.
    private static let patience = 6.0

    private let screens: WhitePickerScreens
    private let monitorID: String
    private let monitorName: String
    private let turnsSyncOn: Bool
    private let preview: () -> TintPreview
    private let apply: (SetupDemand?, WhiteTint?) -> Void
    private let finished: (GuidedSetup.End) -> Void
    private let failed: () -> Void
    private var setup: GuidedSetup!
    private let builtIn: PickerPanel
    private let monitor: PickerPanel
    private var builtInView: SetupScreenView?
    private var monitorView: SetupScreenView?
    private var patchesView: WhitePatchesView?
    private var bar: SetupBarPanel?
    private var shownStep: GuidedSetup.Step?
    private var shownStage: WhitePicker.Stage?
    private var asked: (demand: SetupDemand?, tint: WhiteTint?)
    private var troubleSince: Date?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    /// `apply` gets what the displays are to show, and nil for both when they are to go back. `finished` is called
    /// once, after that and when the windows are gone. `failed` follows if the monitor made going on impossible.
    init(
        screens: WhitePickerScreens, monitor status: MonitorStatus, settings: MonitorSettings, syncIsOn: Bool,
        preview: @escaping () -> TintPreview, apply: @escaping (SetupDemand?, WhiteTint?) -> Void,
        finished: @escaping (GuidedSetup.End) -> Void, failed: @escaping () -> Void
    ) {
        self.screens = screens
        (monitorID, monitorName, turnsSyncOn) = (status.id, status.name, !syncIsOn)
        (self.preview, self.apply, self.finished, self.failed) = (preview, apply, finished, failed)
        builtIn = PickerPanel(on: screens.builtIn, showing: PlainView(SetupLook.background))
        monitor = PickerPanel(on: screens.monitor, showing: PlainView(SetupLook.background))
        setup = GuidedSetup(for: status, settings: settings) { [weak self] in self?.end($0) }
        for panel in [builtIn, monitor] {
            panel.title = tr("Match Color & Brightness…")
            panel.key = { [weak self] in self?.press($0) ?? false }
        }
    }

    private var actions: SetupActions {
        SetupActions(
            next: { [weak self] in self?.perform { $0.next() } }, back: { [weak self] in self?.perform { $0.back() } },
            leave: { [weak self] in self?.setup.leave() },
            again: { [weak self] in self?.perform { $0.startOver() } }, nudge: { [weak self] in self?.nudge($0) },
            move: { [weak self] percent in self?.perform { $0.move(to: percent) } })
    }

    func show() {
        watchSystem()
        NSApp.activate(ignoringOtherApps: true)
        update()
        reveal([builtIn, monitor])
        focusWindow()
    }

    /// For the button in the settings, when the setup is still running.
    func bringToFront() { focusWindow() }

    /// Esc, or something that makes going on impossible.
    func leave() { setup.leave() }

    /// The newest from the engine.
    func receive(_ status: SyncStatus) {
        guard !setup.isFinished else { return }
        setup.update(status.setup)
        for view in [builtInView, monitorView] { view?.show(setup) }
        guard asked.demand != nil else { return troubleSince = nil }
        let problem = status.monitors.first { $0.id == monitorID }?.problem
        // Another app keeps changing the monitor, so there is nothing to match.
        if status.setup != nil, problem == .conflict { return fail() }
        guard status.setup == nil || problem != nil else { return troubleSince = nil }
        let since = troubleSince ?? Date()
        troubleSince = since
        if Date().timeIntervalSince(since) > Self.patience { fail() }
    }

    private func fail() {
        setup.leave()
        failed()
    }

    private func perform(_ action: (GuidedSetup) -> Void) {
        guard !setup.isFinished else { return }
        action(setup)
        update()
    }

    private func nudge(_ direction: Int) { perform { $0.nudge(direction) } }

    // MARK: Showing a step

    private func update() {
        guard !setup.isFinished else { return }
        // First, because the picker's colours depend on the tint in place.
        if setup.demand != asked.demand || setup.tint != asked.tint {
            asked = (setup.demand, setup.tint)
            apply(setup.demand, setup.tint)
        }
        let isNewStep = setup.step != shownStep
        if isNewStep { change(to: setup.step) }
        for view in [builtInView, monitorView] { view?.show(setup) }
        paint(animated: isNewStep || setup.picker.stage != shownStage)
        shownStage = setup.picker.stage
    }

    /// Also when only a colour profile has changed.
    private func paint(animated: Bool = false) {
        builtInView?.paint(in: builtIn.matchScreen())
        let space = monitor.matchScreen()
        monitorView?.paint(in: space)
        if let patchesView, setup.step == .white {
            patchesView.say(setup.picker)
            patchesView.show(setup.picker, preview: preview(), colorSpace: space, animated: animated)
        }
    }

    private func change(to step: GuidedSetup.Step) {
        let old = shownStep
        shownStep = step
        (builtInView, monitorView, patchesView) = (nil, nil, nil)
        guard step != .done else {
            hide([builtIn, monitor])
            return showBar()
        }
        let (left, right) = (screens.builtIn.frame.size, screens.monitor.frame.size)
        let builtInView = SetupScreenView(builtInFor: step, monitorName: monitorName, size: left, actions: actions)
        self.builtInView = builtInView
        put(builtInView, in: builtIn)
        if step == .white {
            let view = WhitePatchesView()
            view.choose = { [weak self] place in self?.perform { $0.choose(place) } }
            patchesView = view
            put(view, in: monitor)
        } else {
            let view = SetupScreenView(monitorFor: step, monitorName: monitorName, size: right, actions: actions)
            monitorView = view
            put(view, in: monitor)
        }
        if old == .done {
            bar?.orderOut(nil)
            bar = nil
            reveal([builtIn, monitor])
        }
        if old != nil { focusWindow() }
        if let text = builtInView.announcement { SetupLook.announce(text) }
    }

    private func put(_ view: NSView, in panel: PickerPanel) {
        guard let root = panel.contentView else { return }
        // A grey is there at once, because only the light behind it is to change. The patches come in by themselves.
        let isGrey = (view as? SetupScreenView)?.isGrey == true
        if !SetupLook.reducesMotion, !isGrey, !(view is WhitePatchesView) {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = SetupLook.fade
            root.layer?.add(fade, forKey: "step")
        }
        root.subviews.forEach { $0.removeFromSuperview() }
        view.frame = root.bounds
        view.autoresizingMask = [.width, .height]
        root.addSubview(view)
        if isGrey, !SetupLook.reducesMotion {
            for part in view.subviews {
                part.wantsLayer = true
                part.layer?.fade(from: 0, to: 1, SetupLook.fade)
            }
        }
    }

    private func reveal(_ panels: [NSPanel]) {
        for panel in panels {
            panel.alphaValue = SetupLook.reducesMotion ? 1 : 0
            panel.orderFrontRegardless()
        }
        fade(panels, to: 1) {}
    }

    private func hide(_ panels: [NSPanel]) {
        fade(panels, to: 0) { [weak self] in
            // Going back at once may have brought them up again.
            guard let self, setup.isFinished || setup.step == .done else { return }
            panels.forEach { $0.orderOut(nil) }
        }
    }

    private func fade(_ panels: [NSPanel], to alpha: CGFloat, then: @escaping () -> Void) {
        guard !SetupLook.reducesMotion else {
            panels.forEach { $0.alphaValue = alpha }
            return then()
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = SetupLook.fade
            panels.forEach { $0.animator().alphaValue = alpha }
        }, completionHandler: then)
    }

    private func showBar() {
        let view = SetupBarView(
            turnsSyncOn: turnsSyncOn, actions: actions,
            startOver: { [weak self] in self?.perform { $0.startOver() } },
            showBefore: { [weak self] on in self?.perform { $0.showBefore(on) } })
        let bar = SetupBarPanel(showing: view, on: screens.monitor)
        bar.key = { [weak self] in self?.press($0) ?? false }
        self.bar = bar
        slideIn(bar)
        bar.makeKey()
        bar.makeFirstResponder(view.buttons.first)
        SetupLook.announce([
            tr("Done. Compare your own windows on both displays."),
            turnsSyncOn ? tr("“Use These Settings” also turns on Sync Brightness.") : nil,
        ].compactMap { $0 }.joined(separator: " "))
    }

    private func slideIn(_ bar: NSPanel) {
        guard !SetupLook.reducesMotion else { return reveal([bar]) }
        let place = bar.frame
        bar.setFrame(place.offsetBy(dx: 0, dy: -36), display: false)
        bar.alphaValue = 0
        bar.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            bar.animator().setFrame(place, display: true)
            bar.animator().alphaValue = 1
        }
    }

    private func end(_ end: GuidedSetup.End) {
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
        bar?.orderOut(nil)
        hide([builtIn, monitor])
        if case .use = end {} else if asked.demand != nil || asked.tint != nil { apply(nil, nil) }
        finished(end)
        // The click or key that ended it may still be on its way through a window, and the fade goes on.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { withExtendedLifetime(self) {} }
    }

    // MARK: Keyboard

    /// The keys go to the screen with the controls.
    private func focusWindow() {
        switch setup.step {
        case .welcome:
            builtIn.makeKeyAndOrderFront(nil)
            builtIn.makeFirstResponder(builtInView?.buttons.first)
        case .white, .check, .bright, .dark:
            monitor.makeKeyAndOrderFront(nil)
            if setup.step != .white { monitor.makeFirstResponder(monitorView?.buttons.last) }
        case .done:
            bar?.orderFrontRegardless()
            bar?.makeKey()
        }
    }

    /// Whether the key was for the setup. It is the same on both screens.
    private func press(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        if event.keyCode == 53 {  // Esc
            setup.leave()
            return true
        }
        if event.specialKey == .tab || event.specialKey == .backTab {
            moveFocus(event.specialKey == .tab && !event.modifierFlags.contains(.shift) ? 1 : -1)
            return true
        }
        if event.specialKey == .delete || event.specialKey == .backspace {
            if !event.isARepeat { perform { $0.back() } }
            return true
        }
        let isReturn = event.specialKey == .carriageReturn || event.specialKey == .enter
        if isReturn {
            // One that is held down would run through all the steps.
            guard !event.isARepeat else { return true }
            if setup.step == .white { patchesView?.chooseFocused() } else { perform { $0.next() } }
            return true
        }
        switch setup.step {
        case .white:
            func move(_ columns: Int, _ rows: Int) {
                monitor.makeKey()
                patchesView?.moveFocus { setup.picker.place(from: $0, columns: columns, rows: rows) }
            }
            switch event.specialKey {
            case .leftArrow: move(-1, 0)
            case .rightArrow: move(1, 0)
            case .upArrow: move(0, -1)
            case .downArrow: move(0, 1)
            default: return false
            }
        case .bright, .dark:
            switch event.specialKey {
            case .leftArrow: nudge(-1)
            case .rightArrow: nudge(1)
            default: return false
            }
        case .welcome, .check, .done:
            return false
        }
        return true
    }

    /// Through the buttons of both screens, which the system's Tab does not do.
    private func moveFocus(_ direction: Int) {
        let buttons = setup.step == .done
            ? (bar?.view.buttons ?? [])
            : ((monitorView?.buttons ?? []) + (builtInView?.buttons ?? [])).filter(\.isEnabled)
        guard !buttons.isEmpty else { return }
        let current = buttons.firstIndex { $0.window?.isKeyWindow == true && $0.window?.firstResponder === $0 }
        let next: Int
        if let current, buttons[current].showsFocus {
            next = (current + direction + buttons.count) % buttons.count
        } else {
            next = current ?? (direction > 0 ? 0 : buttons.count - 1)  // The first Tab only shows where it is.
        }
        buttons[next].window?.makeKey()
        buttons[next].window?.makeFirstResponder(buttons[next])
        buttons[next].showsFocus = true
    }

    // MARK: System events

    private func watchSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ] {
            watch(workspace, name) { $0.leave() }
        }
        // This also comes when only HDR or a profile changes. Then the colours are worked out again.
        watch(.default, NSApplication.didChangeScreenParametersNotification) {
            if $0.screensAreTheSame { $0.paint() } else { $0.leave() }
        }
        watch(.default, NSWindow.didChangeScreenProfileNotification) { $0.paint() }
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping (SetupWindows) -> Void) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            if let self, !setup.isFinished { action(self) }
        }
        observers.append((center, observer))
    }

    private var screensAreTheSame: Bool {
        [(screens.builtIn, builtIn), (screens.monitor, monitor)].allSatisfy { screen, panel in
            guard let id = screen.displayID, CGDisplayIsInMirrorSet(id) == 0 else { return false }
            return NSScreen.with(id)?.frame == panel.frame
        }
    }
}

/// Floats over the owner's windows and can be moved out of the way.
private final class SetupBarPanel: NSPanel {
    var key: (NSEvent) -> Bool = { _ in false }
    let view: SetupBarView

    init(showing view: SetupBarView, on screen: NSScreen) {
        self.view = view
        let area = screen.visibleFrame
        super.init(
            contentRect: NSRect(
                x: area.midX - view.frame.width / 2, y: area.minY + 40, width: view.frame.width, height: view.frame.height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        title = tr("Match Color & Brightness…")
        contentView = view
    }

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        view.release()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, key(event) { return }
        super.sendEvent(event)
    }
}
