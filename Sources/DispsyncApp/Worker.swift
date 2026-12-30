import CoreGraphics
import DisplayAccess
import Foundation
import NitsCore

/// Runs the engine on its own serial queue, because talking to a monitor takes time.
/// The timer only runs while there is something to do.
final class Worker {
    private let queue = DispatchQueue(label: "dispsync", qos: .userInitiated)
    private let engine: SyncEngine
    private let builtIn = BuiltInReader()
    private let onStatus: (SyncStatus) -> Void
    private var scheduled: DispatchWorkItem?
    private var activity: NSObjectProtocol?
    private let slid = LatestValues<SliderTarget, Double>()
    private let demanded = LatestValues<Int, SetupDemand?>()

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

    func perform(_ action: @escaping (SyncEngine) -> Void) {
        queue.async { [self] in
            action(engine)
            tick()
        }
    }

    /// Returns once a guided setup has put everything back. For when the app or the Mac is about to stop.
    func endSetupAtOnce() { queue.sync { engine.endSetupAtOnce() } }

    /// A slider was moved. Values that come in while the queue is busy replace each other.
    func setBrightness(_ value: Double, of target: SliderTarget) {
        guard slid.put(value, for: target) else { return }
        perform { [slid] engine in
            for (target, value) in slid.take() { engine.setBrightness(value, of: target) }
        }
    }

    /// What the guided setup wants, or nil to end it. Replaced in the same way while its slider is dragged.
    func setSetup(_ demand: SetupDemand?) {
        guard demanded.put(demand, for: 0) else { return }
        perform { [demanded] engine in
            for (_, demand) in demanded.take() { engine.setSetup(demand) }
        }
    }

    func displaysChanged() {
        perform { [builtIn] in
            builtIn.reset()
            $0.displaysChanged()
            $0.lookBriefly()  // It may be a new monitor.
        }
    }

    private func tick() {
        scheduled?.cancel()
        scheduled = nil
        engine.tick()
        let status = engine.status
        DispatchQueue.main.async { [onStatus] in onStatus(status) }
        keepAwake(status.syncOn || status.setup != nil)
        guard let delay = engine.nextTick else { return }
        let next = DispatchWorkItem { [weak self] in self?.tick() }
        scheduled = next
        queue.asyncAfter(deadline: .now() + delay, execute: next)
    }

    /// Without this, macOS slows down the timers of an app that shows no window (App Nap).
    /// The Mac itself may still sleep.
    private func keepAwake(_ on: Bool) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "following the built-in brightness")
        } else if !on, let running = activity {
            ProcessInfo.processInfo.endActivity(running)
            activity = nil
        }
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
