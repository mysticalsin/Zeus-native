import Foundation

/// Safety bounds for software dimming overlays and pure DDC/CI VCP 0x10 brightness packet encoding.
public enum DisplayDeskHardwarePolicy {
    public static let cursorKeysSettingID = "display.cursorKeys"
    public static let halfStepBrightnessSettingID = "display.halfStepBrightness"
    public static let brightnessStepSettingID = "display.brightnessStep"
    public static let xdrHeadroomSettingID = "display.xdrHeadroom"
    public static let xdrBoostLevelSettingID = "display.xdrBoostLevel"

    public static let brightnessStepChoices: [String] = [
        "Full (1/16)",
        "Half (1/32)",
        "Quarter (1/64)",
    ]
    public static let defaultBrightnessStepChoice = "Full (1/16)"

    public static let xdrBoostLevelChoices: [String] = [
        "Standard (1.5x)",
        "High (1.75x)",
        "Maximum (2.0x)",
    ]
    public static let defaultXDRBoostChoice = "High (1.75x)"

    /// Brightness step delta per key press. Honors the explicit step choice and falls back
    /// to true half-step (1/32) when the legacy `display.halfStepBrightness` toggle is enabled.
    public static func brightnessStepDelta(choice: String, legacyHalfStep: Bool) -> Float {
        switch choice {
        case "Quarter (1/64)": return 1.0 / 64.0
        case "Half (1/32)": return 1.0 / 32.0
        default: return legacyHalfStep ? (1.0 / 32.0) : (1.0 / 16.0)
        }
    }

    public static func xdrBoostFactor(forChoice choice: String) -> Double {
        switch choice {
        case "Standard (1.5x)": return 1.5
        case "Maximum (2.0x)": return 2.0
        default: return 1.75
        }
    }

    /// Maximum software shade alpha (85%) so a display never becomes completely unreadable.
    public static let maxShadeAlpha: Double = 0.85

    /// DDC/CI 7-bit chip address for monitor control.
    public static let ddcChipAddress: UInt32 = 0x37
    /// DDC/CI data address (host write subaddress).
    public static let ddcDataAddress: UInt32 = 0x51
    /// VCP code for display luminance / brightness.
    public static let vcpBrightness: UInt8 = 0x10
    /// VCP code for external monitor audio speaker volume (0...100).
    public static let vcpAudioVolume: UInt8 = 0x62
    /// VCP code for external monitor audio mute (1 = muted, 2 = unmuted).
    public static let vcpAudioMute: UInt8 = 0x8D

    public struct DDCVCPReading: Equatable, Sendable {
        public var vcp: UInt8
        public var currentValue: UInt16
        public var maxValue: UInt16

        public init(vcp: UInt8, currentValue: UInt16, maxValue: UInt16) {
            self.vcp = vcp
            self.currentValue = currentValue
            self.maxValue = maxValue
        }

        public var normalizedUnit: Double {
            guard maxValue > 0 else { return 0 }
            return min(1.0, max(0.0, Double(currentValue) / Double(maxValue)))
        }
    }

    public static func clampedShade(_ requested: Double) -> Double {
        guard requested.isFinite else { return 0 }
        return min(maxShadeAlpha, max(0, requested))
    }

    /// Encodes a generic DDC/CI Set VCP Feature payload (length, opcode 0x03, VCP, hi, lo, XOR checksum).
    public static func ddcSetVCPPacket(vcp: UInt8, value: UInt16) -> [UInt8] {
        let hi = UInt8((value >> 8) & 0xFF)
        let lo = UInt8(value & 0xFF)
        let body: [UInt8] = [0x84, 0x03, vcp, hi, lo]
        // DDC/CI checksum XORs destination write address (0x6E = 0x37 << 1), source address (0x51), and payload bytes.
        var checksum: UInt8 = 0x6E ^ 0x51
        for byte in body { checksum ^= byte }
        return body + [checksum]
    }

    /// Encodes a DDC/CI Get VCP Feature request payload (length 0x82, opcode 0x01, VCP, XOR checksum).
    public static func ddcGetVCPPacket(vcp: UInt8) -> [UInt8] {
        let body: [UInt8] = [0x82, 0x01, vcp]
        var checksum: UInt8 = 0x6E ^ 0x51
        for byte in body { checksum ^= byte }
        return body + [checksum]
    }

    /// Parses a 12-byte DDC/CI VCP Feature Reply packet returned by `IOAVServiceReadI2C`.
    /// Expected layout: `[0x6E, 0x88, 0x02, resultCode, vcpCode, vcpType, mh, ml, sh, sl, checksum]`.
    public static func parseDDCGetVCPReply(_ bytes: [UInt8], expectedVCP: UInt8) -> DDCVCPReading? {
        guard bytes.count >= 11 else { return nil }
        // Locate reply header (0x6E, 0x88, 0x02) allowing optional leading padding byte from I2C controller.
        let startIndex: Int
        if bytes[0] == 0x6E && bytes[1] == 0x88 && bytes[2] == 0x02 {
            startIndex = 0
        } else if bytes.count >= 12 && bytes[1] == 0x6E && bytes[2] == 0x88 && bytes[3] == 0x02 {
            startIndex = 1
        } else {
            return nil
        }
        guard bytes.count >= startIndex + 11 else { return nil }
        let slice = Array(bytes[startIndex..<(startIndex + 11)])
        // Checksum XORs host address 0x50 with bytes 0..<10 (source 0x6E through sl).
        var expectedChecksum: UInt8 = 0x50
        for i in 0..<10 { expectedChecksum ^= slice[i] }
        guard slice[10] == expectedChecksum else { return nil }
        // Result code 0x00 = no error, VCP matches requested code.
        guard slice[3] == 0x00, slice[4] == expectedVCP else { return nil }
        let maxVal = (UInt16(slice[6]) << 8) | UInt16(slice[7])
        let curVal = (UInt16(slice[8]) << 8) | UInt16(slice[9])
        guard maxVal > 0 else { return nil }
        return DDCVCPReading(vcp: expectedVCP, currentValue: min(curVal, maxVal), maxValue: maxVal)
    }

    /// Encodes a DDC/CI Set VCP Feature payload for a normalized 0...1 brightness level mapped onto `0...maxValue`.
    public static func ddcSetBrightnessPacket(unit: Double, maxValue: UInt16 = 100) -> [UInt8] {
        let clamped = unit.isFinite ? min(1, max(0, unit)) : 0
        let raw = UInt16((clamped * Double(maxValue)).rounded())
        return ddcSetVCPPacket(vcp: vcpBrightness, value: raw)
    }

    /// Encodes a DDC/CI VCP 0x62 speaker volume packet (0...1 -> 0...100).
    public static func ddcSetAudioVolumePacket(unit: Double, maxValue: UInt16 = 100) -> [UInt8] {
        let clamped = unit.isFinite ? min(1, max(0, unit)) : 0
        let raw = UInt16((clamped * Double(maxValue)).rounded())
        return ddcSetVCPPacket(vcp: vcpAudioVolume, value: raw)
    }

    /// Encodes a DDC/CI VCP 0x8D audio mute packet (`muted ? 1 : 2` per MCCS 2.2a).
    public static func ddcSetAudioMutePacket(muted: Bool) -> [UInt8] {
        ddcSetVCPPacket(vcp: vcpAudioMute, value: muted ? 1 : 2)
    }

    /// Stable persistent display identifier built from EDID vendor, model, and serial numbers.
    public static func edidKey(vendor: UInt32, model: UInt32, serial: UInt32, fallbackID: String) -> String {
        if vendor == 0 && model == 0 && serial == 0 {
            return "display:\(fallbackID)"
        }
        return String(format: "%04x:%04x:%08x", vendor, model, serial)
    }

    /// Computes safe XDR EDR headroom boost factor (`1.0` = off, up to `min(maxPotential, requestedBoost, 2.0)`).
    /// Immediately drops to `1.0` when disabled, display is not XDR-capable, or thermal state is serious/critical.
    public static func safeXDRHeadroom(
        enabled: Bool,
        maxPotentialEDR: Double,
        thermalSeriousOrCritical: Bool,
        requestedBoost: Double = 2.0
    ) -> Double {
        guard enabled, !thermalSeriousOrCritical, maxPotentialEDR.isFinite, maxPotentialEDR > 1.05 else {
            return 1.0
        }
        let target = requestedBoost.isFinite ? min(2.0, max(1.05, requestedBoost)) : 2.0
        return min(maxPotentialEDR, target)
    }
}
