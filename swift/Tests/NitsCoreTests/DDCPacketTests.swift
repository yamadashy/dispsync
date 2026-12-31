import XCTest
@testable import NitsCore

final class DDCPacketTests: XCTestCase {
    // 75 of 100. Checksum = 0x50 ^ every byte before it.
    private let reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x4B, 0x8B]

    func testRequestBytes() {
        XCTAssertEqual(DDCPacket.read(0x10), [0x82, 0x01, 0x10, 0xAC])
        XCTAssertEqual(DDCPacket.write(0x10, value: 50), [0x84, 0x03, 0x10, 0x00, 0x32, 0x9A])
        XCTAssertEqual(DDCPacket.write(0x10, value: 0x0102), [0x84, 0x03, 0x10, 0x01, 0x02, 0xAB])
    }

    func testParsesReply() {
        XCTAssertEqual(DDCPacket.parseReply(reply, code: 0x10), .value(current: 75, max: 100))
    }

    func testRejectsBadReplies() {
        var corrupt = reply
        corrupt[9] = 0x4C
        XCTAssertEqual(DDCPacket.parseReply(corrupt, code: 0x10), .invalid)
        XCTAssertEqual(DDCPacket.parseReply(reply, code: 0x12), .invalid)
        XCTAssertEqual(DDCPacket.parseReply([UInt8](repeating: 0, count: 11), code: 0x10), .invalid)
        XCTAssertEqual(DDCPacket.parseReply([0x6E], code: 0x10), .invalid)
    }

    func testReportsUnsupportedCode() {
        var unsupported = reply
        unsupported[3] = 0x01
        unsupported[10] ^= 0x01
        XCTAssertEqual(DDCPacket.parseReply(unsupported, code: 0x10), .unsupported)
    }
}
