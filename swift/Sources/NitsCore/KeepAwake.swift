import Foundation

/// Without this, macOS slows down the timers of an app that shows no window (App Nap). The Mac itself may still sleep.
public final class KeepAwake {
    private var activity: NSObjectProtocol?

    public init() {}

    public func set(_ on: Bool) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "following the built-in brightness")
        } else if !on, let running = activity {
            ProcessInfo.processInfo.endActivity(running)
            activity = nil
        }
    }
}
