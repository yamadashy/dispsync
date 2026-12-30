import Foundation
import IOKit
import NitsCore

/// An external display reached over DDC/CI. The I2C calls and timings follow m1ddc
/// (MIT, see THIRD_PARTY_LICENSES).
public struct ExternalDisplay: AdjustableDisplay {
    private typealias CreateService = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    /// EDID UUID and serial number, so two monitors of the same model differ.
    public let id: String
    public let name: String
    public let settingsKey: String
    public let port: String
    private let framebuffer: RegistryEntry
    private let service: CFTypeRef
    private let readI2C: Transfer
    private let writeI2C: Transfer

    /// Pairs each external framebuffer (which knows the name) with its DDC service.
    /// Both registry paths contain the same "dispextN".
    public static func all() throws -> [ExternalDisplay] {
        let ioKit = "/System/Library/Frameworks/IOKit.framework/IOKit"
        let create = try privateSymbol("IOAVServiceCreateWithService", in: ioKit, as: CreateService.self)
        let read = try privateSymbol("IOAVServiceReadI2C", in: ioKit, as: Transfer.self)
        let write = try privateSymbol("IOAVServiceWriteI2C", in: ioKit, as: Transfer.self)

        var found: [String: (id: String, name: String, framebuffer: RegistryEntry)] = [:]
        for framebuffer in RegistryEntry.all(ofClass: "IOMobileFramebufferShim") {
            if let port = port(in: framebuffer.path), let (id, name) = identity(of: framebuffer) {
                found[port] = (id, name, framebuffer)
            }
        }
        return RegistryEntry.all(ofClass: "DCPAVServiceProxy").compactMap { proxy in
            guard proxy["Location"] as? String == "External",
                  let port = port(in: proxy.path), let display = found[port],
                  let service = create(kCFAllocatorDefault, proxy.id)?.takeRetainedValue()
            else { return nil }
            return ExternalDisplay(
                id: display.id, name: display.name, settingsKey: settingsKey(of: display.framebuffer, name: display.name),
                port: port, framebuffer: display.framebuffer, service: service, readI2C: read, writeI2C: write)
        }
    }

    private static func identity(of framebuffer: RegistryEntry) -> (id: String, name: String)? {
        let attributes = framebuffer["DisplayAttributes"] as? [String: Any]
        guard let product = attributes?["ProductAttributes"] as? [String: Any],
              let name = product["ProductName"] as? String else { return nil }
        let parts = [framebuffer["EDID UUID"], product["AlphanumericSerialNumber"], product["SerialNumber"]]
        return (([name] + parts.compactMap { $0.map { "\($0)" } }).joined(separator: "/"), name)
    }

    private static func settingsKey(of framebuffer: RegistryEntry, name: String) -> String {
        let attributes = framebuffer["DisplayAttributes"] as? [String: Any]
        let product = attributes?["ProductAttributes"] as? [String: Any]
        // The model's name rather than its product code, which may differ between a monitor's inputs.
        return monitorKey(
            vendor: product?["ManufacturerID"] as? String ?? "", model: name,
            serialText: product?["AlphanumericSerialNumber"] as? String,
            serialNumber: (product?["SerialNumber"] as? NSNumber)?.intValue)
    }

    /// Whether this very monitor is still on the port it was found on.
    public var isConnected: Bool { Self.identity(of: framebuffer)?.id == id }

    /// Picks the display whose name contains `query`, or the only one connected.
    public static func find(matching query: String?) throws -> ExternalDisplay {
        let displays = try all()
        guard !displays.isEmpty else { throw Failure("no external display with a DDC connection was found") }
        let names = displays.map(\.name).joined(separator: ", ")
        let matches = displays.filter { query == nil || $0.name.localizedCaseInsensitiveContains(query!) }
        guard let match = matches.first else { throw Failure("no external display matches \"\(query!)\"; found: \(names)") }
        guard matches.count == 1 else {
            throw Failure("more than one external display matches; choose one with --display. Found: \(names)")
        }
        return match
    }

    private static func port(in path: String) -> String? {
        path.range(of: "dispext[0-9]+", options: .regularExpression).map { String(path[$0]) }
    }

    /// Asks the monitor for its brightness. Changes nothing.
    public func readBrightness() throws -> (current: UInt16, max: UInt16) {
        for _ in 0..<4 {
            var reply = [UInt8](repeating: 0, count: 12)
            if send(DDCPacket.read(DDCPacket.luminance)) {
                usleep(50_000)
                if readI2C(service, DDCPacket.chipAddress, UInt32(DDCPacket.dataAddress), &reply, UInt32(reply.count)) == 0 {
                    switch DDCPacket.parseReply(reply, code: DDCPacket.luminance) {
                    case .value(let current, let max) where max > 0: return (current, max)
                    case .unsupported: throw Failure("\(name) does not support brightness over DDC")
                    default: break
                    }
                }
            }
            usleep(50_000)
        }
        throw Failure("\(name) did not answer over DDC (check that DDC/CI is on in the monitor's menu)")
    }

    /// CHANGES the monitor's brightness. Call it through BrightnessChanger, which saves the old value first.
    public func sendBrightness(_ value: UInt16) throws {
        guard send(DDCPacket.write(DDCPacket.luminance, value: value)) else {
            throw Failure("\(name) rejected the DDC write")
        }
    }

    /// Sends the packet twice, as m1ddc does, because monitors sometimes miss the first one.
    private func send(_ packet: [UInt8]) -> Bool {
        var packet = packet
        for _ in 0..<2 {
            usleep(10_000)
            guard writeI2C(service, DDCPacket.chipAddress, UInt32(DDCPacket.dataAddress), &packet, UInt32(packet.count)) == 0
            else { return false }
        }
        return true
    }
}
