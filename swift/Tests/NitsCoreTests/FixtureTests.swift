import XCTest
@testable import NitsCore

/// The tables in fixtures/, which the tests of the Lyren version read too.
/// Their README says where the expected answers come from.
final class FixtureTests: XCTestCase {
    private func rows(_ name: String, columns: String) throws -> [[String]] {
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../fixtures/\(name)").standardized
        var lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            .map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
        XCTAssertEqual(lines.removeFirst().joined(separator: " "), columns)
        XCTAssertFalse(lines.isEmpty)
        return lines
    }

    private func bytes(_ text: String) -> [UInt8] {
        let digits = Array(text)
        return stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...$0 + 1]), radix: 16)! }
    }

    /// As in ExternalDisplay.readBrightness, a maximum of 0 is no answer.
    private func range(_ reply: String) -> (current: UInt16, max: UInt16)? {
        guard case .value(let current, let max) = DDCPacket.parseReply(bytes(reply), code: DDCPacket.luminance), max > 0
        else { return nil }
        return (current, max)
    }

    func testMapping() throws {
        for row in try rows("mapping.tsv", columns: "level headroom bright dark percent nits differs note") {
            let number = row[0..<4].map { Double($0)! }
            // As in BuiltInDisplay: the level over 65536, and a headroom of at least 1.
            let nits = number[0] / 65536 / max(number[1] / 8_388_608, 1)
            let line = Mapping(ratedMaxNits: 400, calibration: Calibration(bright: number[2], dark: number[3]))!
            var (percent, shown) = (row[4], row[5])
            // The known differences. Any other one, or one that is gone, fails.
            if row[6].hasPrefix("swift percent ") { percent = String(row[6].dropFirst(14)) }
            if row[6].hasPrefix("swift nits ") { shown = String(row[6].dropFirst(11)) }
            XCTAssertEqual(line.vcpValue(forNits: nits, monitorMax: 100).map(String.init), percent, "\(row)")
            XCTAssertEqual(String(format: "%.1f", nits), shown, "\(row)")
        }
    }

    func testDDCReplies() throws {
        for row in try rows("ddc-replies.tsv", columns: "reply answer note") {
            let answer = range(row[0]).map { "\($0.current) \($0.max)" }
                ?? (DDCPacket.parseReply(bytes(row[0]), code: DDCPacket.luminance) == .unsupported ? "unsupported" : "invalid")
            XCTAssertEqual(answer, row[1], "\(row)")
        }
    }

    func testDDCRequests() throws {
        for row in try rows("ddc-requests.tsv", columns: "reply value request note") {
            guard let value = UInt16(row[1]) else {
                XCTAssertEqual(DDCPacket.read(DDCPacket.luminance), bytes(row[2]), "\(row)")
                continue
            }
            // The encoder knows no maximum. Its callers stay within the one of the reply, and change
            // nothing if the monitor itself does not.
            guard let (current, max) = range(row[0]), current <= max, value <= max else {
                XCTAssertEqual(row[2], "none", "\(row)")
                continue
            }
            XCTAssertEqual(DDCPacket.write(DDCPacket.luminance, value: value), bytes(row[2]), "\(row)")
        }
    }
}
