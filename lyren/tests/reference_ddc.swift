// The Swift side of lyren-compare.sh, built with the unchanged DDCPacket of NitsCore.
//   request-rows, reply-rows     prints the inputs
//   requests < rows              the bytes of the Swift encoder for REPLY VALUE, and the maximum
//   replies < rows               what the Swift parser makes of a reply
import Foundation

@main struct Reference {
    static func main() {
        switch CommandLine.arguments.dropFirst().first {
        case "request-rows": requestRows()
        case "reply-rows": replyRows()
        case "requests": requests()
        default: replies()
        }
    }

    static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    static func bytes(_ text: some StringProtocol) -> [UInt8] {
        let digits = Array(text)
        return stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...$0 + 1]), radix: 16)! }
    }

    static func requests() {
        print(hex(DDCPacket.read(DDCPacket.luminance)))
        while let row = readLine() {
            let field = row.split(separator: " ")
            let value = UInt16(field[1])!
            // The Swift encoder knows no maximum. Its callers stay within it, and change nothing if the monitor does not.
            guard case .value(let current, let max) = DDCPacket.parseReply(bytes(field[0]), code: DDCPacket.luminance),
                  max > 0, current <= max, value <= max
            else { print("none"); continue }
            print(hex(DDCPacket.write(DDCPacket.luminance, value: value)), String(format: "%04x", max))
        }
    }

    static func replies() {
        while let row = readLine() {
            let data = bytes(row)
            // As in ExternalDisplay.readBrightness: a maximum of 0 is no answer.
            switch DDCPacket.parseReply(data, code: DDCPacket.luminance) {
            case .value(let current, let max) where max > 0: print(current, max)
            case .unsupported: print("unsupported")
            default: print("invalid")
            }
        }
    }

    static func requestRows() {
        func print(_ max: Int, _ value: Int) { Swift.print(hex(reply(min(75, max), max)), value) }
        for value in 0...65535 { print(65535, value) }
        for max in [0, 1, 99, 100, 101, 255, 256, 65534] { for value in [0, max - 1, max, max + 1] where value >= 0 { print(max, value) } }
        for (current, max) in [(1, 0), (2, 1), (101, 100), (256, 255), (256, 100), (65535, 65534)] {
            for value in [0, max, current] { Swift.print(hex(reply(current, max)), value) }
        }
    }

    static func reply(_ current: Int, _ max: Int, length: UInt8 = 0x88) -> [UInt8] {
        summed([0x6E, length, 2, 0, 0x10, 0, UInt8(max >> 8), UInt8(max & 255), UInt8(current >> 8), UInt8(current & 255), 0, 0])
    }

    static func summed(_ data: [UInt8]) -> [UInt8] {
        var data = data
        data[10] = data[2..<10].reduce(0x50 ^ 0x6E ^ 0x88, ^)
        return data
    }

    static func replyRows() {
        for max in [0, 1, 100, 255, 256, 65535] { for current in [0, 1, 75, 100, 255, 256, 65535] {
            print(hex(reply(current, max)), hex(reply(current, max, length: 0x51)), separator: "\n")
        } }
        // Every byte with every value, with the old checksum and with the right one.
        let good = reply(75, 100)
        for place in good.indices { for value in 0...255 {
            var data = good
            data[place] = UInt8(value)
            print(hex(data), hex(summed(data)), separator: "\n")
        } }
        // Every opcode, result and code at once would be 16 million, so the low values of each.
        for opcode in 0...3 { for result in 0...3 { for code in 0x0E...0x12 {
            var data = good
            (data[2], data[3], data[4]) = (UInt8(opcode), UInt8(result), UInt8(code))
            print(hex(summed(data)))
        } } }
        for length in 1...12 { print(hex(Array(good.prefix(length)))) }
        print(hex(good + good))
        // Anything at all, from a fixed seed, half of it with a right start.
        var seed: UInt64 = 1
        func next() -> UInt8 {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return UInt8(seed >> 56)
        }
        for round in 0..<20000 {
            var data = (0..<12).map { _ in next() }
            if round % 2 == 0 { data = summed([0x6E, round % 4 == 0 ? 0x88 : 0x51, 2, next() % 3, 0x10] + data[5...]) }
            print(hex(data))
        }
    }
}
