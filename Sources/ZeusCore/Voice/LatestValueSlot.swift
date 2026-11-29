import Foundation

/// Keeps the newest sample and tells the caller to start at most one drain.
/// Later samples replace the pending one instead of each scheduling their own update.
public final class LatestValueSlot<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: Value?
    private var busy = false

    public init() {}

    /// Stores `value`. True only for the drain that should start. Further offers stay in the slot.
    public func offer(_ value: Value) -> Bool {
        lock.lock()
        pending = value
        let start = !busy
        busy = true
        lock.unlock()
        return start
    }

    /// The newest stored value, or nil when the slot is idle again.
    public func take() -> Value? {
        lock.lock()
        defer { lock.unlock() }
        guard let value = pending else {
            busy = false
            return nil
        }
        pending = nil
        return value
    }
}
