import Foundation

/// Text from a byte stream that arrives in arbitrary pieces.
public final class UTF8Chunks: @unchecked Sendable {
    public init() {}
    public func feed(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }
    public func flush() -> String { "" }
}
