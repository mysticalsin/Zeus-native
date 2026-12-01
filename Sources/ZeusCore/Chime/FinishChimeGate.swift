import Foundation

/// Ensures one voice reply plays at most one finish chime. A second finish event
/// for the same reply (or a stale finish event after cancellation or a new reply)
/// stays silent.
public struct FinishChimeGate: Equatable, Sendable {
    public private(set) var activeReplyID: UUID?
    public private(set) var playedForActiveReply: Bool = false

    public init() {}

    /// Opens a reply turn so its first finish event may play one finish chime.
    public mutating func beginReply(_ id: UUID) {
        activeReplyID = id
        playedForActiveReply = false
    }

    /// Cancels the active reply (or a matching reply) so no late finish chime plays.
    public mutating func cancelReply(_ id: UUID? = nil) {
        if let id, activeReplyID != id { return }
        activeReplyID = nil
        playedForActiveReply = true
    }

    /// Returns true once for the first finish event of the active reply, then false
    /// for any second finish event or any mismatched/cancelled reply.
    public mutating func consumeFinish(for id: UUID) -> Bool {
        guard activeReplyID == id, !playedForActiveReply else { return false }
        playedForActiveReply = true
        return true
    }
}
