import CoreGraphics
import DisplayAccess
import Foundation
import NitsCore

/// Runs the engine in Swift on its own serial queue, because talking to a monitor takes time.
/// The timer only runs while there is something to do.
final class Worker: MonitorSync {
    private let queue = DispatchQueue(label: "dispsync", qos: .userInitiated)
    private let engine: SyncEngine
    private let builtIn = BuiltInReader()
    private let onStatus: (SyncStatus) -> Void
    private var scheduled: DispatchWorkItem?
    private let awake = KeepAwake()
    private let slid = LatestValues<SliderTarget, Double>()
    private let demanded = LatestValues<Int, SetupDemand?>()
    /// Only while the engine has to know who changes the brightness.
    private var watcher: UserBrightnessWatcher?
    private var needsWatcher = false
    private let userChanges = LatestValues<Int, Bool>()
    private let reports = LatestValues<Int, Void>()

    /// `onStatus` is called on the main queue.
    init(
        writesAllowed: Bool, store: MonitorSettingsStore, records: SetupRecordStore, onStatus: @escaping (SyncStatus) -> Void
    ) {
        self.onStatus = onStatus
        engine = SyncEngine(
            writesAllowed: writesAllowed,
            readNits: builtIn.read,
            readSlider: builtIn.readSlider,
            writeSlider: writesAllowed ? builtIn.writeSlider : { _ in },
            findDisplays: {
                let displays = try ExternalDisplay.all()
                return writesAllowed ? displays : displays.map { NoWriteDisplay($0) }
            },
            hasOtherScreen: {
                var ids = [CGDirectDisplayID](repeating: 0, count: 16)
                var count: UInt32 = 0
                CGGetOnlineDisplayList(16, &ids, &count)
                return ids.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
            },
            loadSettings: store.load,
            unrestored: writesAllowed ? records.load() : [], saveUnrestored: writesAllowed ? records.save : { _ in })
    }

    private func perform(_ action: @escaping (SyncEngine) -> Void) {
        queue.async { [self] in
            action(engine)
            tick()
        }
    }

    func setSync(_ on: Bool) { perform { $0.setSync(on) } }

    func setSettings(_ new: MonitorSettings, for key: String) { perform { $0.setSettings(new, for: key) } }

    func setPanelOpen(_ open: Bool) { perform { $0.setPanelOpen(open) } }

    func lookBriefly() { perform { $0.lookBriefly() } }

    func willSleep() { perform { $0.willSleep() } }

    func keepSetup() { perform { $0.keepSetup() } }

    func endSetupAtOnce() { queue.sync { engine.endSetupAtOnce() } }

    func stop() { endSetupAtOnce() }

    func setBrightness(_ value: Double, of target: SliderTarget) {
        guard slid.put(value, for: target) else { return }
        perform { [slid] engine in
            for (target, value) in slid.take() { engine.setBrightness(value, of: target) }
        }
    }

    /// Replaced in the same way while its slider is dragged.
    func setSetup(_ demand: SetupDemand?) {
        guard demanded.put(demand, for: 0) else { return }
        perform { [demanded] engine in
            for (_, demand) in demanded.take() { engine.setSetup(demand) }
        }
    }

    func displaysChanged() {
        perform { [self] in
            builtIn.reset()
            watcher = nil  // The built-in display may have been gone.
            $0.displaysChanged()
            $0.lookBriefly()  // It may be a new monitor.
        }
    }

    func didWake() {
        perform { [self] in
            watcher = nil
            $0.didWake()
        }
    }

    func setFollowsSensor(_ on: Bool) {
        perform { [self] in
            needsWatcher = !on
            watcher = nil
            $0.setFollowsSensor(on)
        }
    }

    /// Called on any thread, up to 120 times a second while the brightness moves.
    private func heard(_ event: UserBrightnessWatcher.Event) {
        guard event != .changed else {
            if reports.put((), for: 0) {
                queue.async { [self] in if !reports.take().isEmpty { engine.brightnessWasReported() } }
            }
            return
        }
        guard userChanges.put(event == .userFinished, for: 0) else { return }
        perform { [userChanges] engine in
            for (_, isFinished) in userChanges.take() { engine.userChangedBrightness(isFinished: isFinished) }
        }
    }

    private func tick() {
        scheduled?.cancel()
        scheduled = nil
        if needsWatcher, watcher == nil { watcher = UserBrightnessWatcher { [weak self] in self?.heard($0) } }
        engine.tick()
        let status = engine.status
        DispatchQueue.main.async { [onStatus] in onStatus(status) }
        awake.set(status.syncOn || status.setup != nil)
        guard let delay = engine.nextTick else { return }
        let next = DispatchWorkItem { [weak self] in self?.tick() }
        scheduled = next
        queue.asyncAfter(deadline: .now() + delay, execute: next)
    }
}

/// The built-in display, found again after the lid was closed.
private final class BuiltInReader {
    private var display: BuiltInDisplay?

    func reset() { display = nil }

    func readSlider() -> Double? { try? display?.readSlider() }

    /// A failure shows as the slider going back.
    func writeSlider(_ value: Double) { try? display?.writeSlider(value) }

    func read() -> Double? {
        if display == nil { display = try? BuiltInDisplay() }
        guard let display, display.isOnline else {
            reset()
            return nil
        }
        return try? display.readSDRWhite()
    }
}
