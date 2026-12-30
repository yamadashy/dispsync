import AppKit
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
    private var worker: Worker!
    private var settingsWindow: NSWindow?

    init(noWrite: Bool, opensPanel: Bool) {
        self.noWrite = noWrite
        self.opensPanel = opensPanel
        model = PanelModel(noWrite: noWrite)
        settings = noWrite ? UserDefaults(suiteName: "io.github.yamadashy.dispsync.no-write")! : .standard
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

        worker = Worker(writesAllowed: !noWrite) { [weak self] in self?.show($0) }
        model.calibration = Calibration(
            bright: settings.double(forKey: "calibrationBright"), dark: settings.double(forKey: "calibrationDark"))
        model.calibrationChanged = { [weak self] in self?.setCalibration($0) }
        model.percentCalibration = Calibration(
            bright: settings.double(forKey: "percentCalibrationBright"),
            dark: settings.double(forKey: "percentCalibrationDark"))
        model.percentCalibrationChanged = { [weak self] in self?.setPercentCalibration($0) }
        model.matchMode = settings.string(forKey: "matchMode").flatMap(MatchMode.init(rawValue:)) ?? .nits
        model.matchModeChanged = { [weak self] in self?.setMatchMode($0) }
        model.syncChanged = { [weak self] on in self?.setSync(on) }
        model.quit = { NSApp.terminate(nil) }
        model.openSettings = { [weak self] in self?.openSettings() }
        model.languageChanged = { [weak self] in self?.settingsWindow?.title = tr("Settings") }
        NSApp.mainMenu = Self.menu()

        let calibration = model.calibration
        let percentCalibration = model.percentCalibration
        let matchMode = model.matchMode
        let syncOn = settings.bool(forKey: "syncOn")
        worker.perform {
            $0.setCalibration(calibration)
            $0.setPercentCalibration(percentCalibration)
            $0.setMatchMode(matchMode)
            if syncOn { $0.setSync(true) }
        }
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
        worker.perform { $0.setPanelOpen(true) }
        if !opensPanel { NSApp.activate(ignoringOtherApps: true) }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        let settingsOpen = isSettingsOpen
        worker.perform { $0.setPanelOpen(settingsOpen) }
    }

    // MARK: Settings

    private var isSettingsOpen: Bool { settingsWindow?.isVisible == true }

    private func openSettings() {
        popover.performClose(nil)
        model.refreshLanguage()
        model.refreshLogin()
        let window = settingsWindow ?? makeSettingsWindow()
        settingsWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()  // macOS may refuse to activate an app without windows
        worker.perform { $0.setPanelOpen(true) }  // it shows what the monitor allows
    }

    func windowWillClose(_ notification: Notification) {
        let panelShown = popover.isShown
        worker.perform { $0.setPanelOpen(panelShown) }
    }

    private func makeSettingsWindow() -> NSWindow {
        let content = NSHostingController(rootView: SettingsView(model: model))
        content.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: content)
        window.styleMask = [.titled, .closable]
        window.title = tr("Settings")
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.delegate = self
        window.setContentSize(content.sizeThatFits(in: NSSize(width: 360, height: 1000)))
        window.center()
        return window
    }

    /// The language or the login item may have changed in System Settings meanwhile.
    func windowDidBecomeKey(_ notification: Notification) {
        model.refreshLanguage()
        model.refreshLogin()
    }

    /// Never shown, because the app is only in the menu bar, but it gives windows Command-W.
    private static func menu() -> NSMenu {
        let file = NSMenu()
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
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
        worker.perform { $0.setSync(on) }
    }

    private func setCalibration(_ calibration: Calibration) {
        settings.set(calibration.bright, forKey: "calibrationBright")
        settings.set(calibration.dark, forKey: "calibrationDark")
        worker.perform { $0.setCalibration(calibration) }
    }

    private func setPercentCalibration(_ calibration: Calibration) {
        settings.set(calibration.bright, forKey: "percentCalibrationBright")
        settings.set(calibration.dark, forKey: "percentCalibrationDark")
        worker.perform { $0.setPercentCalibration(calibration) }
    }

    private func setMatchMode(_ mode: MatchMode) {
        settings.set(mode.rawValue, forKey: "matchMode")
        worker.perform { $0.setMatchMode(mode) }
    }

    private func show(_ status: SyncStatus) {
        let old = model.status
        // Redraw the hidden panel only for changes that matter outside it.
        guard status != old,
              popover.isShown || isSettingsOpen || status.syncOn != old.syncOn || status.problem != old.problem else { return }
        model.status = status
        if status.problem == .conflict && old.problem != .conflict { settings.set(false, forKey: "syncOn") }
        showIcon(status)
    }

    private func showIcon(_ status: SyncStatus) {
        let image = status.problem == .conflict
            ? NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "dispsync")
            : Self.mark
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    /// The app's own mark, the same with sync on or off. A vector image, so it is sharp at any scale.
    private static let mark: NSImage? = {
        let image = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
        image?.size = NSSize(width: 18, height: 18)
        image?.accessibilityDescription = "dispsync"
        return image
    }()

    // MARK: System events

    private func watchSystem() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [worker] _ in
                worker?.perform { $0.willSleep() }
            }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [worker] _ in
                worker?.perform { $0.didWake() }
            }
        }
        // NSApplication's screen notification also fires whenever HDR comes and goes, so use this one.
        CGDisplayRegisterReconfigurationCallback({ _, flags, context in
            guard let context, !flags.isDisjoint(with: [.addFlag, .removeFlag, .enabledFlag, .disabledFlag]) else { return }
            Unmanaged<Worker>.fromOpaque(context).takeUnretainedValue().displaysChanged()
        }, Unmanaged.passUnretained(worker).toOpaque())
    }
}
