import Foundation

@objc private protocol BrightnessClient {
    @objc(registerDisplayNotificationCallbackBlock:)
    func registerCallback(_ block: @escaping @convention(block) (NSString?, UInt64, AnyObject?) -> Void)
    @objc(registerNotificationForKeys:andDisplay:)
    func register(forKeys keys: NSArray, andDisplay display: UInt64)
}

/// Hears from macOS when the built-in brightness changes, and whether the owner changed it:
/// with the keys, in Control Center or in System Settings. Needs no permission. Changes nothing.
public final class UserBrightnessWatcher {
    public enum Event {
        /// Any change, also by the light sensor.
        case changed
        case changedByUser
        /// About a second after the last change by the owner.
        case userFinished
    }

    private static let events: [String: Event] = [
        "DisplayServicesBrightness": .changed,
        "DisplayServicesUserBrightness": .changedByUser,
        "DisplayServicesUserBrightnessCommit": .userFinished,
    ]

    /// Looked up first, so that a missing class or method is no crash.
    private static let clientClass: NSObject.Type? = {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW) != nil,
              let found = NSClassFromString("BrightnessSystemClient") as? NSObject.Type,
              [#selector(BrightnessClient.registerCallback), #selector(BrightnessClient.register)]
                .allSatisfy(found.instancesRespond) else { return nil }
        return found
    }()

    /// Whether this version of macOS has what it takes.
    public static var isAvailable: Bool { clientClass != nil }

    /// Listens for as long as it exists.
    private let client: NSObject

    /// Nil if the built-in display is off or this is not available. `onEvent` is called on any thread.
    public init?(onEvent: @escaping (Event) -> Void) {
        guard let type = Self.clientClass, let display = BuiltInDisplay.onlineID else { return nil }
        client = type.init()
        let calls = unsafeBitCast(client, to: BrightnessClient.self)
        calls.registerCallback { key, _, _ in
            if let event = key.flatMap({ Self.events[$0 as String] }) { onEvent(event) }
        }
        calls.register(forKeys: Array(Self.events.keys) as NSArray, andDisplay: UInt64(display))
    }
}
