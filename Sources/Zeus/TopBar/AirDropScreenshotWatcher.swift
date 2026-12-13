import CoreServices
import Foundation
import ZeusCore

/// Event-driven directory watcher (using macOS FSEvents with file events; no polling)
/// for AirDrop arrivals in `~/Downloads` and screenshots in the screenshot destination directory.
private final class IntakeWatcherBox: @unchecked Sendable {
    private let lock = NSLock()
    private weak var target: AirDropScreenshotWatcher?

    init(_ target: AirDropScreenshotWatcher) { self.target = target }
    func get() -> AirDropScreenshotWatcher? { lock.withLock { target } }
    func clear() { lock.withLock { target = nil } }
}

final class AirDropScreenshotWatcher: @unchecked Sendable {
    private var stream: FSEventStreamRef?
    private var callbackBox: IntakeWatcherBox?
    private let queue = DispatchQueue(label: "zeus.intake.watcher", qos: .utility)
    private let queueKey = DispatchSpecificKey<UInt8>()
    private let lock = NSLock()
    private var knownDownloads: Set<String> = []
    private var knownScreenshots: Set<String> = []
    private var isInitialized = false
    private var stopped = false

    private let onAirDrop: @MainActor (URL) -> Void
    private let onScreenshot: @MainActor (URL) -> Void

    init?(
        watchDownloads: Bool,
        watchScreenshots: Bool,
        onAirDrop: @escaping @MainActor (URL) -> Void,
        onScreenshot: @escaping @MainActor (URL) -> Void
    ) {
        self.onAirDrop = onAirDrop
        self.onScreenshot = onScreenshot
        queue.setSpecific(key: queueKey, value: 1)

        var paths: [String] = []
        let downloadsURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        let screenshotURL = ScreenshotDetector.location()

        let downloadsPath = (watchDownloads && FileManager.default.fileExists(atPath: downloadsURL.path)) ? downloadsURL.path : nil
        let screenshotPath = (watchScreenshots && FileManager.default.fileExists(atPath: screenshotURL.path)) ? screenshotURL.path : nil

        if let downloadsPath {
            paths.append(downloadsPath)
        }
        if let screenshotPath, !paths.contains(screenshotPath) {
            paths.append(screenshotPath)
        }

        guard !paths.isEmpty else { return nil }

        let box = IntakeWatcherBox(self)
        self.callbackBox = box
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(box).toOpaque(),
            retain: { ptr in
                guard let ptr else { return nil }
                return UnsafeRawPointer(Unmanaged<IntakeWatcherBox>.fromOpaque(ptr).retain().toOpaque())
            },
            release: { ptr in
                guard let ptr else { return }
                Unmanaged<IntakeWatcherBox>.fromOpaque(ptr).release()
            },
            copyDescription: nil
        )

        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        let callback: FSEventStreamCallback = { _, info, count, paths, eventFlags, _ in
            guard let info else { return }
            let box = Unmanaged<IntakeWatcherBox>.fromOpaque(info).takeUnretainedValue()
            guard let watcher = box.get() else { return }
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            var changedPaths: [(path: String, flags: UInt32)] = []
            for i in 0..<count {
                if i < list.count {
                    changedPaths.append((list[i], eventFlags[i]))
                }
            }
            watcher.handleEvents(changedPaths)
        }

        guard let stream = FSEventStreamCreate(
            nil,
            callback,
            &context,
            paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.15,
            flags
        ) else {
            self.callbackBox = nil
            return nil
        }

        self.stream = stream
        isInitialized = true
        FSEventStreamSetDispatchQueue(stream, queue)
        queue.async { [weak self] in
            guard let self else { return }
            let alreadyStopped: Bool = self.lock.withLock { self.stopped }
            guard !alreadyStopped else { return }
            let initialDownloads: Set<String>? = downloadsPath.flatMap {
                (try? FileManager.default.contentsOfDirectory(atPath: $0)).map(Set.init)
            }
            let initialScreenshots: Set<String>? = screenshotPath.flatMap {
                (try? FileManager.default.contentsOfDirectory(atPath: $0)).map(Set.init)
            }
            self.lock.withLock {
                guard !self.stopped else { return }
                if let initialDownloads { self.knownDownloads = initialDownloads }
                if let initialScreenshots { self.knownScreenshots = initialScreenshots }
                if let activeStream = self.stream {
                    FSEventStreamStart(activeStream)
                }
            }
        }
    }

    func stop() {
        let (activeStream, box): (FSEventStreamRef?, IntakeWatcherBox?) = lock.withLock {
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

    /// Dot files, and anything Fling wrote into its own folder, are never an AirDrop or a screenshot.
    static func isIgnored(_ url: URL) -> Bool {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        let roots = [downloads.appendingPathComponent("Fling"), FlingService.supportDirectory.appendingPathComponent("Fling/Inbox")]
        return url.lastPathComponent.hasPrefix(".") || FlingSaveRules.isInsideFlingFolder(url, roots: roots)
    }

    private func handleEvents(_ events: [(path: String, flags: UInt32)]) {
        lock.lock()
        defer { lock.unlock() }
        guard !stopped else { return }

        for (path, flags) in events {
            let url = URL(fileURLWithPath: path)
            let fileName = url.lastPathComponent
            guard !Self.isIgnored(url) else { continue }

            // Ensure the item exists
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else { continue }

            let isCreatedOrModified = (flags & UInt32(kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemModified | kFSEventStreamEventFlagItemRenamed)) != 0
            guard isCreatedOrModified else { continue }

            // Check if AirDrop in Downloads
            let downloadsURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
            if url.deletingLastPathComponent().path == downloadsURL.path {
                if !knownDownloads.contains(fileName) {
                    knownDownloads.insert(fileName)
                    if QuarantineParser.isAirDropFile(at: url) {
                        DispatchQueue.main.async { [onAirDrop] in
                            onAirDrop(url)
                        }
                    }
                }
            }

            // Check if Screenshot
            let screenshotDir = ScreenshotDetector.location().path
            if url.deletingLastPathComponent().path == screenshotDir {
                if !knownScreenshots.contains(fileName) {
                    knownScreenshots.insert(fileName)
                    if ScreenshotDetector.isScreenshot(url: url) {
                        DispatchQueue.main.async { [onScreenshot] in
                            onScreenshot(url)
                        }
                    }
                }
            }
        }
    }
}
