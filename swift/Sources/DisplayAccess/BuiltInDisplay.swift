import CoreGraphics
import Foundation
import NitsCore

public struct BuiltInReading: Equatable {
    /// Backlight level in nits. Rises above SDR white while HDR content is on screen.
    public var backlight: Double
    /// How far above SDR white the display can currently go; 1 when no HDR is shown.
    public var headroom: Double
    /// DisplayServices' linear brightness, 0-1, as an independent cross-check.
    public var linear: Double
    /// The two numbers that look like nits but are factory constants. Shown, never used.
    public var registryValue: Double
    public var registryUncal: Double

    public var sdrWhite: Double { backlight / headroom }
}

/// Reads the built-in display, and sets its brightness slider when asked to.
public struct BuiltInDisplay {
    private typealias GetLinear = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetLinear = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias GetHeadroom = @convention(c) (CGDirectDisplayID) -> Float

    private let id: CGDirectDisplayID
    private let framebuffer: RegistryEntry
    private let backlight: RegistryEntry?
    private let getLinear: GetLinear
    private let getHeadroom: GetHeadroom
    /// Only percent mode needs it, so nits mode works without it.
    private let getSlider: GetLinear?
    private let setSlider: SetLinear?
    /// The SDR maximum in nits, from the display's own table; nil if macOS does not publish it.
    public let sdrMax: Double?

    /// Nil with the lid closed.
    static var onlineID: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    public init() throws {
        guard let id = Self.onlineID else {
            throw Failure("no built-in display is online (is the lid closed?)")
        }
        guard let framebuffer = RegistryEntry.all(ofClass: "IOMobileFramebufferShim")
            .first(where: { $0.path.contains("/disp0@") }) else {
            throw Failure("the built-in display was not found in the I/O Registry")
        }
        self.id = id
        self.framebuffer = framebuffer
        backlight = RegistryEntry.all(ofClass: "AppleARMBacklight").first
        getLinear = try privateSymbol(
            "DisplayServicesGetLinearBrightness",
            in: "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", as: GetLinear.self)
        getHeadroom = try privateSymbol(
            "CoreDisplay_Display_GetCurrentHeadroom",
            in: "/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", as: GetHeadroom.self)
        getSlider = try? privateSymbol(
            "DisplayServicesGetBrightness",
            in: "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", as: GetLinear.self)
        setSlider = try? privateSymbol(
            "DisplayServicesSetBrightness",
            in: "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", as: SetLinear.self)
        sdrMax = RegistryEntry.all(named: "backlight")
            .compactMap { $0["backlight-marketing-table"] as? Data }.first
            .flatMap { table in
                guard table.count >= 4 else { return nil }
                let top = table.suffix(4).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
                return Double(top) / 65536
            }
    }

    /// False once the lid is closed or the display is otherwise gone.
    public var isOnline: Bool { CGDisplayIsOnline(id) != 0 }

    /// Only the luminance of ordinary white in nits, without the values that are just for show.
    public func readSDRWhite() throws -> Double { try readBacklight() / readHeadroom() }

    /// The system's brightness slider, 0-1. HDR content does not move it.
    public func readSlider() throws -> Double {
        var value: Float = 0
        guard let getSlider, getSlider(id, &value) == 0 else { throw Failure("could not read the built-in brightness") }
        return Double(value)
    }

    /// CHANGES the system's brightness slider, 0-1.
    public func writeSlider(_ value: Double) throws {
        guard let setSlider, setSlider(id, Float(value)) == 0 else { throw Failure("could not set the built-in brightness") }
    }

    private func readBacklight() throws -> Double {
        guard let raw = framebuffer["IOMFBBrightnessLevel"] as? NSNumber else {
            throw Failure("IOMFBBrightnessLevel is missing from the I/O Registry")
        }
        return raw.doubleValue / 65536  // 16.16 fixed point
    }

    private func readHeadroom() -> Double { max(Double(getHeadroom(id)), 1) }

    public func read() throws -> BuiltInReading {
        let backlightNits = try readBacklight()
        var linear: Float = 0
        guard getLinear(id, &linear) == 0 else { throw Failure("could not read the built-in linear brightness") }
        let constants = (backlight?["IODisplayParameters"] as? [String: Any])?["BrightnessMilliNits"] as? [String: Any]
        func nits(_ key: String) -> Double { ((constants?[key] as? NSNumber)?.doubleValue ?? .nan) / 1000 }
        return BuiltInReading(
            backlight: backlightNits,
            headroom: readHeadroom(),
            linear: Double(linear),
            registryValue: nits("value"),
            registryUncal: nits("uncalMilliNits"))
    }
}
