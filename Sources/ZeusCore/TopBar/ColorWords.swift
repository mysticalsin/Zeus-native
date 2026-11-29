import Foundation

/// Words for one picked color. The caller supplies the channels. This file does not read the screen.
public enum ColorWords {
    public struct Channels: Equatable, Sendable {
        public var red: Int
        public var green: Int
        public var blue: Int

        public init(red: Int, green: Int, blue: Int) {
            self.red = red
            self.green = green
            self.blue = blue
        }
    }

    public struct Reading: Equatable, Sendable {
        public var hex: String
        public var rgb: String
        public var hsl: String
        public var swiftUI: String

        public init(hex: String, rgb: String, hsl: String, swiftUI: String) {
            self.hex = hex
            self.rgb = rgb
            self.hsl = hsl
            self.swiftUI = swiftUI
        }
    }

    /// Nil when a channel is outside 0...255.
    public static func reading(_ channels: Channels) -> Reading? {
        guard inRange(channels.red), inRange(channels.green), inRange(channels.blue) else { return nil }
        let hex = String(format: "#%02X%02X%02X", channels.red, channels.green, channels.blue)
        let rgb = "rgb(\(channels.red), \(channels.green), \(channels.blue))"
        let hsl = hslWords(channels)
        let swiftUI = String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)",
                             unit(channels.red), unit(channels.green), unit(channels.blue))
        return Reading(hex: hex, rgb: rgb, hsl: hsl, swiftUI: swiftUI)
    }

    private static func inRange(_ value: Int) -> Bool { (0...255).contains(value) }

    private static func unit(_ value: Int) -> Double { Double(value) / 255 }

    private static func hslWords(_ channels: Channels) -> String {
        let r = unit(channels.red)
        let g = unit(channels.green)
        let b = unit(channels.blue)
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let light = (maxC + minC) / 2
        let delta = maxC - minC
        let saturation: Double
        let hue: Double
        if delta == 0 {
            saturation = 0
            hue = 0
        } else {
            saturation = light > 0.5 ? delta / (2 - maxC - minC) : delta / (maxC + minC)
            if maxC == r {
                hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxC == g {
                hue = ((b - r) / delta) + 2
            } else {
                hue = ((r - g) / delta) + 4
            }
        }
        let hueDegrees = Int((positive(hue) / 6 * 360).rounded()) % 360
        let satPercent = Int((saturation * 100).rounded())
        let lightPercent = Int((light * 100).rounded())
        return "hsl(\(hueDegrees), \(satPercent)%, \(lightPercent)%)"
    }

    private static func positive(_ hue: Double) -> Double {
        var value = hue
        while value < 0 { value += 6 }
        return value
    }
}
