import AppKit
import DisplayAccess
import NitsCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private let noWrite: Bool
    private let opensPanel: Bool
    private let model: PanelModel
    /// Test runs keep their own settings.
    private let settings: UserDefaults
    private let popover = NSPopover()
    private var statusItem: NSStatusItem!
    private var worker: MonitorSync!
    private var whiteTint: WhiteTintKeeper!
    private var settingsWindow: NSWindow?
    private var whitePicker: WhitePickerWindows?
    private var guidedSetup: SetupWindows?
    private var offers: SetupOffers!
    /// The newest from the engine, also while no window shows it.
    private var latest = SyncStatus()
    /// Runs while a monitor waits for a better moment to be offered the setup.
    private var offerTimer: Timer?

    init(noWrite: Bool, opensPanel: Bool) {
        self.noWrite = noWrite
        self.opensPanel = opensPanel
        settings = noWrite ? UserDefaults(suiteName: "io.github.yamadashy.dispsync.no-write")! : .standard
        // The engine in Lyren is only tried out yet, so no setting shows this. lyren/README.md says how to use it.
        model = PanelModel(noWrite: noWrite, usesLyren: settings.bool(forKey: "usesLyren"))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        showIcon(SyncStatus())

        popover.behavior = .transient
        popover.delegate = self
        let content = NSHostingController(rootView: PanelView(model: model))
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content

        offers = SetupOffers(defaults: settings)  // before anything saves settings
        let store = MonitorSettingsStore(defaults: settings)
        // One engine for as long as the app runs.
        if model.usesLyren {
            worker = SyncProgram(
                program: Bundle.main.bundleURL.appending(path: "Contents/MacOS/dispsync-sync"),
                arguments: noWrite ? ["no-write"] : [], loadSettings: store.load,
                watch: { UserBrightnessWatcher(onEvent: $0) }) { [weak self] in self?.show($0) }
        } else {
            worker = Worker(writesAllowed: !noWrite, store: store, records: SetupRecordStore(defaults: settings)) { [weak self] in self?.show($0) }
        }
        whiteTint = WhiteTintKeeper(writesAllowed: !noWrite, store: store)
        model.settingsChanged = { [worker, whiteTint] key, new in
            store.save(new, for: key)
            worker?.setSettings(new, for: key)
            whiteTint?.settingsChanged(for: key)
        }
        model.syncChanged = { [weak self] on in self?.setSync(on) }
        model.followsSensorChanged = { [worker, settings] on in
            settings.set(on, forKey: "followsSensor")
            worker?.setFollowsSensor(on)
        }
        model.slid = { [worker] target, value in worker?.setBrightness(value, of: target) }
        model.quit = { NSApp.terminate(nil) }
        model.openSettings = { [weak self] in self?.openSettings() }
        model.whitePickerProblem = { WhitePickerScreens.find(for: $0).problem }
        model.matchWhite = { [weak self] in self?.matchWhite($0) }
        model.startGuidedSetup = { [weak self] in self?.matchDisplays($0) }
        model.languageChanged = { [weak self] in self?.settingsWindow?.title = tr("Settings") }
        NSApp.mainMenu = Self.menu()

        model.canTellUserChanges = UserBrightnessWatcher.isAvailable
        model.followsSensor = settings.object(forKey: "followsSensor") as? Bool ?? true
        if !model.followsSensor && model.canTellUserChanges { worker.setFollowsSensor(false) }
        if settings.bool(forKey: "syncOn") { worker.setSync(true) }
        worker.lookBriefly()  // for the first launch
        watchSystem()
        if opensPanel { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.openPanel() } }
    }

    /// Opening the app again shows the panel, also when the icon is hidden behind the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openPanel()
        return false
    }

    // MARK: Panel

    @objc private func togglePanel() {
        if popover.isShown { popover.performClose(nil) } else { openPanel() }
    }

    private func openPanel() {
        guard !popover.isShown, let button = statusItem.button else { return }
        model.refreshLanguage()
        model.refreshSetupEntry()
        worker.setPanelOpen(true)
        if !opensPanel { NSApp.activate(ignoringOtherApps: true) }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        let settingsOpen = isSettingsOpen
        worker.setPanelOpen(settingsOpen)
    }

    // MARK: Settings

    private var isSettingsOpen: Bool { settingsWindow?.isVisible == true }

    private func openSettings() {
        popover.performClose(nil)
        model.refreshLanguage()
        model.refreshLogin()
        let window = settingsWindow ?? makeSettingsWindow()
        settingsWindow = window
        fitSettingsToScreen()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()  // macOS may refuse to activate an app without windows
        worker.setPanelOpen(true)  // it shows what the monitor allows
    }

    private func matchWhite(_ monitor: MonitorStatus) {
        guard whitePicker == nil, guidedSetup == nil, case .success(let screens) = WhitePickerScreens.find(for: monitor) else { return }
        whitePicker = WhitePickerWindows(
            screens: screens, monitorName: monitor.name, start: model.settings(of: monitor).white,
            preview: { [whiteTint] in whiteTint?.preview(on: screens.gamma) ?? .straight }
        ) { [weak self] tint in
            guard let self else { return }
            whitePicker = nil
            if let tint { model.setWhite(tint, of: monitor) }
            if isSettingsOpen { settingsWindow?.makeKeyAndOrderFront(nil) }
        }
        whitePicker?.show()
    }

    // MARK: Guided setup

    private func matchDisplays(_ monitor: MonitorStatus) {
        if let guidedSetup { return guidedSetup.bringToFront() }
        guard whitePicker == nil, case .success(let screens) = WhitePickerScreens.find(for: monitor) else { return }
        offers.settle(monitor.settingsKey)
        popover.performClose(nil)
        let key = monitor.settingsKey
        let windows = SetupWindows(
            screens: screens, monitor: monitor, settings: model.settings(of: monitor), syncIsOn: latest.syncOn,
            preview: { [whiteTint] in whiteTint?.preview(on: screens.gamma) ?? .straight },
            apply: { [worker, whiteTint] demand, tint in
                worker?.setSetup(demand)
                whiteTint?.show(tint, for: key)
            },
            finished: { [weak self] in self?.setupEnded($0, monitor) },
            failed: { [weak self] in self?.openPanel() })  // It says what is wrong with the monitor.
        guidedSetup = windows
        windows.show()
    }

    private func setupEnded(_ end: GuidedSetup.End, _ monitor: MonitorStatus) {
        guidedSetup = nil
        switch end {
        case .use(let result):
            model.change(monitor) { GuidedSetup.merge(result, of: monitor, into: &$0) }
            whiteTint.show(nil, for: monitor.settingsKey)  // the saved one is the same now
            worker.keepSetup()
            if !latest.syncOn { setSync(true) }
        case .later:
            // Not the next monitor's turn right after a no.
            latest.monitors.forEach { offers.settle($0.settingsKey) }
        case .cancelled:
            break
        }
        if isSettingsOpen { settingsWindow?.makeKeyAndOrderFront(nil) }
    }

    /// Opens the setup by itself for a new monitor, once nothing is in the way.
    private func offerSetup() {
        guard guidedSetup == nil, !opensPanel, !model.usesLyren else { return }
        guard let monitor = offers.next(among: latest.monitors) else {
            offerTimer?.invalidate()
            offerTimer = nil
            return
        }
        guard offerTimer == nil else { return }  // It is waiting already.
        if !openOffered(monitor) {
            offerTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] timer in
                guard let self, guidedSetup == nil else { return }
                guard let monitor = offers.next(among: latest.monitors), !openOffered(monitor) else {
                    timer.invalidate()
                    offerTimer = nil
                    return
                }
            }
        }
    }

    private func openOffered(_ monitor: MonitorStatus) -> Bool {
        let isInFullScreen = !NSApp.currentSystemPresentationOptions.isDisjoint(with: [.fullScreen, .hideMenuBar])
        guard whitePicker == nil, !popover.isShown, !isSettingsOpen, !isInFullScreen, !ScreenUse.hasFullScreenWindow,
              !ScreenUse.isShared, WhitePickerScreens.find(for: monitor).problem == nil else { return false }
        matchDisplays(monitor)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        worker.stop()
        guidedSetup?.leave()
    }

    func windowWillClose(_ notification: Notification) { settingsHidden() }

    func windowDidMiniaturize(_ notification: Notification) { settingsHidden() }

    func windowDidDeminiaturize(_ notification: Notification) { worker.setPanelOpen(true) }

    private func settingsHidden() {
        let panelShown = popover.isShown
        worker.setPanelOpen(panelShown)
    }

    private func makeSettingsWindow() -> NSWindow {
        let content = NSHostingController(rootView: SettingsView(model: model))
        content.sizingOptions = .preferredContentSize
        content.safeAreaRegions = []  // The title bar is part of the content.
        let window = NSWindow(contentViewController: content)
        window.styleForSettings()
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.delegate = self
        window.setContentSize(content.view.fittingSize)
        window.center()
        NotificationCenter.default.addObserver(
            self, selector: #selector(fitSettingsToScreen),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        return window
    }

    func windowDidChangeScreen(_ notification: Notification) { fitSettingsToScreen() }

    @objc private func fitSettingsToScreen() {
        guard let window = settingsWindow, let screen = window.screen ?? .main else { return }
        let height = window.contentRect(forFrameRect: screen.visibleFrame).height
        if model.settingsMaxHeight != height { model.settingsMaxHeight = height }
    }

    /// The language or the login item may have changed in System Settings meanwhile.
    func windowDidBecomeKey(_ notification: Notification) {
        model.refreshLanguage()
        model.refreshLogin()
    }

    /// Never shown, because the app is only in the menu bar, but it gives windows Command-W and Command-M.
    private static func menu() -> NSMenu {
        let file = NSMenu()
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        file.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        let main = NSMenu()
        main.addItem(NSMenuItem())  // The first menu is the app's own.
        let item = NSMenuItem()
        item.submenu = file
        main.addItem(item)
        return main
    }

    private func setSync(_ on: Bool) {
        model.status.syncOn = on
        settings.set(on, forKey: "syncOn")
        worker.setSync(on)
    }

    private func show(_ status: SyncStatus) {
        latest = status
        guidedSetup?.receive(status)
        offerSetup()
        let old = model.status
        // Redraw the hidden panel only for changes that matter outside it.
        guard status != old,
              popover.isShown || isSettingsOpen || status.syncOn != old.syncOn || status.problem != old.problem
                || status.monitors.map(\.problem) != old.monitors.map(\.problem) else { return }
        model.status = status
        // The engine turned the switch off itself.
        if !status.syncOn && !conflicting(status).isSubset(of: conflicting(old)) { settings.set(false, forKey: "syncOn") }
        showIcon(status)
    }

    private func conflicting(_ status: SyncStatus) -> Set<String> {
        Set(status.monitors.filter { $0.problem == .conflict }.map(\.id))
    }

    private func showIcon(_ status: SyncStatus) {
        let image = !conflicting(status).isEmpty
            ? NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "Dispsync")
            : Self.mark
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    /// The app's own mark, the same with sync on or off. A vector image, so it is sharp at any scale.
    private static let mark: NSImage? = {
        let image = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
        image?.size = NSSize(width: 18, height: 18)
        image?.accessibilityDescription = "Dispsync"
        return image
    }()

    // MARK: System events

    private func watchSystem() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self, worker] _ in
                worker?.willSleep()
                // The Mac waits for this, so the displays are back before it sleeps.
                if self?.guidedSetup != nil { worker?.endSetupAtOnce() }
            }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [worker] _ in
                worker?.didWake()
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [model] _ in model.refreshSetupEntry() }
        // NSApplication's screen notification also fires whenever HDR comes and goes, so use this one.
        CGDisplayRegisterReconfigurationCallback({ _, flags, context in
            guard let context, !flags.isDisjoint(with: [.addFlag, .removeFlag, .enabledFlag, .disabledFlag]) else { return }
            Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue().worker.displaysChanged()
        }, Unmanaged.passUnretained(self).toOpaque())
    }
}
