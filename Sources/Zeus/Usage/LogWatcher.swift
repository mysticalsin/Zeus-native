import CoreServices
import Foundation

/// FSEvents on the agents' log folders: collects the .jsonl files that changed so the usage
/// refresh stats only those instead of walking 1,000+ files every minute. Coalesced by the
/// kernel (5 s latency), delivered on a utility queue, never on the main thread.
private final class LogWatcherBox: @unchecked Sendable {
    private let lock = NSLock()
    private weak var target: LogWatcher?

    init(_ target: LogWatcher) { self.target = target }
    func get() -> LogWatcher? { lock.withLock { target } }
    func clear() { lock.withLock { target = nil } }
}

final class LogWatcher: @unchecked Sendable {
    private var stream: FSEventStreamRef?
    private var callbackBox: LogWatcherBox?
    private let queue = DispatchQueue(label: "zeus.usage.watch", qos: .utility)
    private let queueKey = DispatchSpecificKey<UInt8>()
    private let lock = NSLock()
    private var pending: Set<URL> = []
    /// Set when FSEvents dropped events or a root was replaced: the next scan must walk.
    private var mustWalk = false
    private var stopped = false

    init?(roots: [URL], latency: TimeInterval = 5) {
        let paths = roots.map(\.path).filter { FileManager.default.fileExists(atPath: $0) }
        guard !paths.isEmpty else { return nil }
        queue.setSpecific(key: queueKey, value: 1)
        let box = LogWatcherBox(self)
        self.callbackBox = box
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(box).toOpaque(),
            retain: { ptr in
                guard let ptr else { return nil }
                return UnsafeRawPointer(Unmanaged<LogWatcherBox>.fromOpaque(ptr).retain().toOpaque())
            },
            release: { ptr in
                guard let ptr else { return }
                Unmanaged<LogWatcherBox>.fromOpaque(ptr).release()
            },
            copyDescription: nil
        )
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        let callback: FSEventStreamCallback = { _, info, count, paths, eventFlags, _ in
            guard let info else { return }
            let box = Unmanaged<LogWatcherBox>.fromOpaque(info).takeUnretainedValue()
            guard let watcher = box.get() else { return }
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            var urls: [URL] = []
            var walk = false
            for i in 0..<count {
                let f = eventFlags[i]
                if f & UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged
                              | kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped) != 0 { walk = true }
                if i < list.count {
                    let p = list[i]
                    if p.hasSuffix(".jsonl") || p.hasSuffix(".log") || p.hasSuffix(".json") {
                        urls.append(URL(fileURLWithPath: p))
                    }
                }
            }
            watcher.note(urls, walk: walk)
        }
        guard let stream = FSEventStreamCreate(nil, callback, &context, paths as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags) else {
            self.callbackBox = nil
            return nil
        }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    func stop() {
        let (activeStream, box): (FSEventStreamRef?, LogWatcherBox?) = lock.withLock {
            stopped = true
            let s = stream
            stream = nil
            let b = callbackBox
            callbackBox = nil
            return (s, b)
        }
        box?.clear()
        if let activeStream {
            FSEventStreamStop(activeStream)
            FSEventStreamInvalidate(activeStream)
            FSEventStreamRelease(activeStream)
        }
        if DispatchQueue.getSpecific(key: queueKey) == nil {
            queue.sync {}
        }
    }

    deinit {
        stop()
    }

    private func note(_ urls: [URL], walk: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard !stopped else { return }
        pending.formUnion(urls)
        if walk { mustWalk = true }
    }

    /// What changed since the last call; `walk` is true when events were lost.
    func drain() -> (changed: Set<URL>, walk: Bool) {
        lock.lock(); defer { lock.unlock() }
        let out = (pending, mustWalk)
        pending = []
        mustWalk = false
        return out
    }
}
