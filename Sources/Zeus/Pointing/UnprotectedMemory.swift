/// Heap storage Swift's exclusivity runtime does not track.
///
/// A stored property of a class is checked with `swift_beginAccess`. A main-queue job that
/// resumes after `await`, or one the run loop runs while a borrow is still open, traps if it
/// touches that same property. `UnsafeMutablePointer.pointee` is ordinary memory: reads and
/// writes do not open an exclusive access. The pointer is fixed for the life of the box.
final class UnprotectedMemory<Value> {
    let pointer: UnsafeMutablePointer<Value>
    init(_ value: Value) {
        pointer = .allocate(capacity: 1)
        pointer.initialize(to: value)
    }
    deinit {
        pointer.deinitialize(count: 1)
        pointer.deallocate()
    }
}
