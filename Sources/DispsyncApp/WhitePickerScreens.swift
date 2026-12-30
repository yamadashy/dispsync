import AppKit
import DisplayAccess
import NitsCore

/// Why the white picker cannot be used now.
enum WhitePickerProblem: Error {
    case builtInOff, mirrored, notFound

    var text: String {
        switch self {
        case .builtInOff: tr("Open the built-in display to use this.")
        case .mirrored: tr("Turn off mirroring to use this.")
        case .notFound: tr("The screen of this monitor wasn’t found.")
        }
    }
}

/// The two screens to compare.
struct WhitePickerScreens {
    let builtIn: NSScreen
    let monitor: NSScreen
    let gamma: GammaScreen

    static func find(for monitor: MonitorStatus) -> Result<WhitePickerScreens, WhitePickerProblem> {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        guard let builtInID = ids.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 })
        else { return .failure(.builtInOff) }
        guard CGDisplayIsInMirrorSet(builtInID) == 0 else { return .failure(.mirrored) }
        guard let builtIn = NSScreen.with(builtInID) else { return .failure(.builtInOff) }
        guard let gamma = GammaScreen.all().first(where: { $0.monitorID == monitor.id }) else { return .failure(.notFound) }
        guard CGDisplayIsInMirrorSet(gamma.display) == 0 else { return .failure(.mirrored) }
        guard let screen = NSScreen.with(gamma.display) else { return .failure(.notFound) }
        return .success(WhitePickerScreens(builtIn: builtIn, monitor: screen, gamma: gamma))
    }
}

extension Result where Failure == WhitePickerProblem {
    var problem: WhitePickerProblem? {
        if case .failure(let problem) = self { problem } else { nil }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static func with(_ id: CGDirectDisplayID) -> NSScreen? { screens.first { $0.displayID == id } }
}
