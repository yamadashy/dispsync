import CoreGraphics
import Foundation
import NitsCore

/// The gamma table of a monitor that has a DDC/CI connection. Without one, the settings do not list the monitor.
public struct GammaScreen: GammaDisplay {
    private typealias CreateInfo = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?

    public let display: CGDirectDisplayID
    /// As in MonitorStatus.
    public let monitorID: String
    public let settingsKey: String
    public var id: String { "\(display)/\(settingsKey)" }
    public var isBuiltIn: Bool { CGDisplayIsBuiltin(display) != 0 }

    /// Pairs CoreGraphics' displays with the DDC/CI ones by the "dispextN" in their registry paths.
    public static func all() -> [GammaScreen] {
        guard let monitors = try? ExternalDisplay.all(), !monitors.isEmpty,
              let createInfo = try? privateSymbol(
                "CoreDisplay_DisplayCreateInfoDictionary",
                in: "/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", as: CreateInfo.self)
        else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        return ids.prefix(Int(count)).compactMap { id in
            guard CGDisplayIsBuiltin(id) == 0,
                  let info = createInfo(id)?.takeRetainedValue() as? [String: Any],
                  let path = info["IODisplayLocation"] as? String,
                  let monitor = monitors.first(where: { path.contains("/\($0.port)@") }) else { return nil }
            return GammaScreen(display: id, monitorID: monitor.monitorID, settingsKey: monitor.settingsKey)
        }
    }

    public func readTable() throws -> GammaTable {
        let size = CGDisplayGammaTableCapacity(display)
        let empty = [Float](repeating: 0, count: Int(size))
        var (red, green, blue) = (empty, empty, empty)
        var count: UInt32 = 0
        guard size > 1, CGGetDisplayTransferByTable(display, size, &red, &green, &blue, &count) == .success, count > 1
        else { throw Failure("the gamma table could not be read") }
        let used = Int(min(count, size))
        return GammaTable(red: Array(red.prefix(used)), green: Array(green.prefix(used)), blue: Array(blue.prefix(used)))
    }

    /// CHANGES the picture until this process ends. Call it through WhiteTinter, which keeps the old table.
    public func writeTable(_ table: GammaTable) throws {
        guard !isBuiltIn, table.red.count == table.green.count, table.red.count == table.blue.count,
              CGSetDisplayTransferByTable(
                display, UInt32(table.red.count), table.red, table.green, table.blue) == .success
        else { throw Failure("the gamma table was not set") }
    }
}
