import Foundation

/// Quiet Murmur wash and the gray Music note selection.
///
/// The wash sits behind Murmur whether or not capture is on. The recording mark is a separate
/// red dot, so a quiet surface never reads as capture. A selected `music.note` uses the gray
/// pair. Any other symbol keeps the caller's own selection colors.
public enum SurfaceTone: Sendable {
    /// Dark gray wash. Not the recording red and not the pink accent.
    public static let quietMurmurWash: UInt32 = 0x202226
    public static let quietMurmurWashName = "Quiet Murmur wash"
    /// The small mark drawn only while Murmur is capturing. The wash stays put.
    public static let recordingMark: UInt32 = 0xFF4D5E
    /// Selected music note: dark gray fill, light gray glyph.
    public static let musicNoteSelection: UInt32 = 0x353537
    public static let musicNoteGlyph: UInt32 = 0xB0B2B6
    public static let grayMusicNoteSelectionName = "Gray Music note selection"
    public static let musicNoteSymbol = "music.note"

    public struct RGB: Equatable, Sendable {
        public var red: UInt8
        public var green: UInt8
        public var blue: UInt8

        public init(red: UInt8, green: UInt8, blue: UInt8) {
            self.red = red
            self.green = green
            self.blue = blue
        }
    }

    public static func rgb(_ token: UInt32) -> RGB {
        RGB(red: UInt8((token >> 16) & 0xFF), green: UInt8((token >> 8) & 0xFF), blue: UInt8(token & 0xFF))
    }

    /// The wash never changes with capture. The mark appears only while capturing.
    public static func murmurPaint(capturing: Bool) -> (wash: UInt32, mark: UInt32?) {
        (quietMurmurWash, capturing ? recordingMark : nil)
    }

    /// True only for the selected music note.
    public static func grayMusicNoteSelection(symbol: String, selected: Bool) -> Bool {
        selected && symbol == musicNoteSymbol
    }
}
