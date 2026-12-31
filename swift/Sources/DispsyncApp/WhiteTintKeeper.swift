import AppKit
import ColorSync
import DisplayAccess
import NitsCore

/// Runs the WhiteTinter on the main thread: at launch, when something may have reset the tables, and at the end.
final class WhiteTintKeeper {
    /// Tints to show instead of the saved ones, while a guided setup runs. By settings key.
    private final class Shown { var tints: [String: WhiteTint] = [:] }

    private let tinter: WhiteTinter
    private let shown = Shown()
    private var checks: [DispatchWorkItem] = []
    private var terminated: DispatchSourceSignal?

    init(writesAllowed: Bool, store: MonitorSettingsStore) {
        tinter = WhiteTinter(
            writesAllowed: writesAllowed, findDisplays: GammaScreen.all,
            loadTint: { [shown] in shown.tints[$0] ?? store.load($0, knownModel: false).white })
        watchSystem()
        checkSoon()
    }

    func settingsChanged(for key: String) { tinter.settingsChanged(for: key) }

    /// Shows a tint without saving it. Nil goes back to the saved one.
    func show(_ tint: WhiteTint?, for key: String) {
        shown.tints[key] = tint
        tinter.settingsChanged(for: key)
    }

    func preview(on display: GammaDisplay) -> TintPreview { tinter.preview(on: display) }

    /// macOS may reset a table a while after it announces a change, and a monitor may take time to show up.
    private func checkSoon() {
        tinter.displaysChanged()
        checks.forEach { $0.cancel() }
        checks = [0.5, 2, 5, 10].map { delay in
            let check = DispatchWorkItem { [tinter] in tinter.check() }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: check)
            return check
        }
    }

    private func watchSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.checkSoon() }
        }
        let profileChanged = Notification.Name(kColorSyncDisplayDeviceProfilesNotification.takeUnretainedValue() as String)
        DistributedNotificationCenter.default().addObserver(forName: profileChanged, object: nil, queue: .main) {
            [weak self] _ in self?.checkSoon()
        }
        // Resolution changes too, unlike the Worker's callback.
        CGDisplayRegisterReconfigurationCallback({ _, flags, context in
            guard let context, !flags.contains(.beginConfigurationFlag) else { return }
            let keeper = Unmanaged<WhiteTintKeeper>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { keeper.checkSoon() }
        }, Unmanaged.passUnretained(self).toOpaque())

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { [tinter] _ in tinter.stop() }
        // SIGTERM would end the app without that notification.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        terminated = source
    }
}
