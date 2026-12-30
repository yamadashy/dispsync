import CoreGraphics
import Foundation

/// Whether this is a bad moment to cover the screens. Only looks; needs no permission.
public enum ScreenUse {
    private typealias HasWatcher = @convention(c) () -> Bool

    /// Whether something records or shares the screen. False if macOS does not tell.
    public static var isShared: Bool {
        guard let hasWatcher = try? privateSymbol(
            "CGSIsScreenWatcherPresent", in: "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
            as: HasWatcher.self) else { return false }
        return hasWatcher()
    }

    /// Whether an ordinary window covers a whole display, menu bar included. On a display with a notch,
    /// full-screen windows stay below it, so this misses them.
    public static var hasFullScreenWindow: Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        let screens = ids.prefix(Int(count)).map(CGDisplayBounds)
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return (windows as? [[String: Any]] ?? []).contains { window in
            guard window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return false }
            return screens.contains(frame)
        }
    }
}
