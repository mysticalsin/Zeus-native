import Foundation

/// Safety bounds for software dimming overlays and pure DDC/CI VCP 0x10 brightness packet encoding.
public enum DisplayDeskHardwarePolicy {
    public static let cursorKeysSettingID = "display.cursorKeys"
    public static let halfStepBrightnessSettingID = "display.halfStepBrightness"
    public static let xdrHeadroomSettingID = "display.xdrHeadroom"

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

    /// Computes safe XDR EDR headroom boost factor (`1.0` = off, up to `min(maxPotential, 2.0)`).
    /// Immediately drops to `1.0` when disabled, display is not XDR-capable, or thermal state is serious/critical.
    public static func safeXDRHeadroom(
        enabled: Bool,
        maxPotentialEDR: Double,
        thermalSeriousOrCritical: Bool
    ) -> Double {
        guard enabled, !thermalSeriousOrCritical, maxPotentialEDR.isFinite, maxPotentialEDR > 1.05 else {
            return 1.0
        }
        return min(maxPotentialEDR, 2.0)
    }
}
