import Foundation

/// One pen command. Coordinates are in whatever space the path was written in.
public enum InkCommand: Equatable, Sendable {
    case move(BoardPoint)
    case line(BoardPoint)
    case quad(control: BoardPoint, to: BoardPoint)
    case cubic(control1: BoardPoint, control2: BoardPoint, to: BoardPoint)
    case close
}

/// The strict reader for a model's `path` ink: M, L, C, Q and Z only (uppercase, absolute), every
/// number inside a 0 to 100 box, at most 60 commands, each command written with its own letter.
/// Anything else rejects the whole path.
public enum InkPathParser {
    public static let maxCommands = 60
    public static let box: ClosedRange<Double> = 0...100
    /// Longest number text accepted, so a huge digit run is rejected early.
    private static let maxNumberLength = 12

    public static func parse(_ text: String) -> [InkCommand]? {
        guard text.utf8.count <= ShowLimits.path,
              let commands = read(text, limit: maxCommands, range: box) else { return nil }
        let draws = commands.contains { command in
            switch command {
            case .move, .close: false
            default: true
            }
        }
        return draws ? commands : nil
    }

    /// The same grammar with other bounds, for the built-in glyphs.
    static func read(_ text: String, limit: Int, range: ClosedRange<Double>) -> [InkCommand]? {
        let bytes = Array(text.utf8)
        var index = 0
        var commands: [InkCommand] = []
        var hasStart = false

        func skipSeparators() {
            while index < bytes.count, bytes[index] == 32 || bytes[index] == 44 || bytes[index] == 10
                    || bytes[index] == 13 || bytes[index] == 9 {
                index += 1
            }
        }
        func number() -> Double? {
            skipSeparators()
            let start = index
            if index < bytes.count, bytes[index] == UInt8(ascii: "-") { index += 1 }
            var dots = 0
            var digits = 0
            while index < bytes.count {
                let byte = bytes[index]
                if byte >= 48, byte <= 57 {
                    digits += 1
                } else if byte == 46, dots == 0 {
                    dots = 1
                } else {
                    break
                }
                index += 1
                if index - start > maxNumberLength { return nil }
            }
            guard digits > 0, let value = Double(String(decoding: bytes[start..<index], as: UTF8.self)),
                  value.isFinite, range.contains(value) else { return nil }
            return value
        }
        func point() -> BoardPoint? {
            guard let x = number(), let y = number() else { return nil }
            return BoardPoint(x: x, y: y)
        }

        while true {
            skipSeparators()
            if index >= bytes.count { break }
            guard commands.count < limit else { return nil }
            let letter = bytes[index]
            index += 1
            if letter == UInt8(ascii: "M") {
                guard let to = point() else { return nil }
                commands.append(.move(to))
                hasStart = true
                continue
            }
            guard hasStart else { return nil }
            switch letter {
            case UInt8(ascii: "L"):
                guard let to = point() else { return nil }
                commands.append(.line(to))
            case UInt8(ascii: "Q"):
                guard let c = point(), let to = point() else { return nil }
                commands.append(.quad(control: c, to: to))
            case UInt8(ascii: "C"):
                guard let c1 = point(), let c2 = point(), let to = point() else { return nil }
                commands.append(.cubic(control1: c1, control2: c2, to: to))
            case UInt8(ascii: "Z"):
                commands.append(.close)
            default:
                return nil
            }
        }
        return commands.isEmpty ? nil : commands
    }
}
