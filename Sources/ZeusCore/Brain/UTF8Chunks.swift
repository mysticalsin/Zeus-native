import Foundation

/// Text from a byte stream that arrives in arbitrary pieces, such as a command line tool's output. A character cut
/// in two by a read is held until the rest arrives. Bytes that are not UTF-8 show as the replacement character.
public final class UTF8Chunks: @unchecked Sendable {
    private let lock = NSLock()
    private var held: [UInt8] = []

    public init() {}

    /// The whole characters received so far and not yet returned.
    public func feed(_ data: Data) -> String {
        lock.withLock {
            held.append(contentsOf: data)
            let ready = held.count - Self.unfinished(held)
            let text = String(decoding: held[..<ready], as: UTF8.self)
            held.removeFirst(ready)
            return text
        }
    }

    /// Whatever is left when the stream has ended.
    public func flush() -> String {
        lock.withLock {
            let text = String(decoding: held, as: UTF8.self)
            held = []
            return text
        }
    }

    /// How many bytes at the end start a character that is not complete yet (at most 3).
    private static func unfinished(_ bytes: [UInt8]) -> Int {
        for back in 1...3 where back <= bytes.count {
            let byte = bytes[bytes.count - back]
            if byte & 0xC0 == 0x80 { continue }
            let length = byte >= 0xF0 ? 4 : byte >= 0xE0 ? 3 : byte >= 0xC0 ? 2 : 1
            return length > back ? back : 0
        }
        return 0
    }
}
