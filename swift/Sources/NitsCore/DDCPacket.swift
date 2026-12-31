// DDC/CI packet layout, following m1ddc (MIT, see THIRD_PARTY_LICENSES).

public enum DDCReply: Equatable {
    case value(current: UInt16, max: UInt16)
    case unsupported
    case invalid
}

public enum DDCPacket {
    public static let chipAddress: UInt32 = 0x37
    public static let dataAddress: UInt8 = 0x51
    public static let luminance: UInt8 = 0x10
    public static let replyLength = 11

    /// "Get VCP Feature": asks for a value and changes nothing.
    public static func read(_ code: UInt8) -> [UInt8] {
        withChecksum([0x82, 0x01, code])
    }

    /// "Set VCP Feature": changes a monitor setting.
    public static func write(_ code: UInt8, value: UInt16) -> [UInt8] {
        withChecksum([0x84, 0x03, code, UInt8(value >> 8), UInt8(value & 0xFF)])
    }

    public static func parseReply(_ data: [UInt8], code: UInt8) -> DDCReply {
        // Some displays return the data address in place of the length byte; the
        // checksum still covers the real length, 0x88.
        guard data.count >= replyLength,
              data[0] == 0x6E, data[1] == 0x88 || data[1] == dataAddress,
              data[2] == 0x02, data[4] == code,
              data[2..<10].reduce(0x50 ^ 0x6E ^ 0x88, ^) == data[10]
        else { return .invalid }
        switch data[3] {
        case 0: return .value(current: UInt16(data[8]) << 8 | UInt16(data[9]),
                              max: UInt16(data[6]) << 8 | UInt16(data[7]))
        case 1: return .unsupported
        default: return .invalid
        }
    }

    private static func withChecksum(_ bytes: [UInt8]) -> [UInt8] {
        bytes + [bytes.reduce(0x6E ^ dataAddress, ^)]
    }
}
