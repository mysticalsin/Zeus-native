import Foundation

/// Safety bounds for software dimming overlays and pure DDC/CI VCP 0x10 brightness packet encoding.
public enum DisplayDeskHardwarePolicy {
    public static let cursorKeysSettingID = "display.cursorKeys"
    public static let xdrHeadroomSettingID = "display.xdrHeadroom"

    /// Maximum software shade alpha (85%) so a display never becomes completely unreadable.
    public static let maxShadeAlpha: Double = 0.85

    /// DDC/CI 7-bit chip address for monitor control.
    public static let ddcChipAddress: UInt32 = 0x37
    /// DDC/CI data address (host write subaddress).
    public static let ddcDataAddress: UInt32 = 0x51
    /// VCP code for display luminance / brightness.
    public static let vcpBrightness: UInt8 = 0x10

    public static func clampedShade(_ requested: Double) -> Double {
        guard requested.isFinite else { return 0 }
        return min(maxShadeAlpha, max(0, requested))
    }

    /// Encodes a DDC/CI Set VCP Feature payload (length byte, opcode 0x03, VCP code, hi, lo, XOR checksum)
    /// for a normalized 0...1 brightness level mapped onto `0...maxValue` (typically 100).
    public static func ddcSetBrightnessPacket(unit: Double, maxValue: UInt16 = 100) -> [UInt8] {
        let clamped = unit.isFinite ? min(1, max(0, unit)) : 0
        let raw = UInt16((clamped * Double(maxValue)).rounded())
        let hi = UInt8((raw >> 8) & 0xFF)
        let lo = UInt8(raw & 0xFF)
        let body: [UInt8] = [0x84, 0x03, vcpBrightness, hi, lo]
        // DDC/CI checksum XORs destination write address (0x6E = 0x37 << 1), source address (0x51), and payload bytes.
        var checksum: UInt8 = 0x6E ^ 0x51
        for byte in body { checksum ^= byte }
        return body + [checksum]
    }
}
