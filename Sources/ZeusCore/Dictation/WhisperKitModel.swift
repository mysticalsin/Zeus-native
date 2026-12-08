import Foundation

/// Where the WhisperKit CoreML model lives and whether it is complete. The model downloads only
/// when the person clicks Download in Settings, into ~/Library/Application Support/Zeus/models/whisperkit.
public struct WhisperKitModelStore: Sendable {
    /// The compressed large-v3 turbo build in argmaxinc/whisperkit-coreml (about 632 MB).
    public static let variant = WhisperKitCLI.model
    public static let repo = "argmaxinc/whisperkit-coreml"
    public static let requiredFolders = ["AudioEncoder.mlmodelc", "TextDecoder.mlmodelc", "MelSpectrogram.mlmodelc"]
    static let marker = ".zeus-complete"

    /// The folder handed to the downloader as its base.
    public let root: URL

    public init(root: URL = WhisperKitModelStore.defaultRoot) { self.root = root }

    public static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Zeus/models/whisperkit", isDirectory: true)
    }

    /// Where the Hugging Face client puts the variant under `root`.
    public var modelFolder: URL {
        root.appendingPathComponent("models/\(Self.repo)/openai_whisper-\(Self.variant)", isDirectory: true)
    }

    /// True when the three compiled CoreML bundles exist as directories in `modelFolder`.
    public var hasRequiredFolders: Bool {
        Self.folderHasRequiredModels(modelFolder)
    }

    public static func folderHasRequiredModels(_ folder: URL) -> Bool {
        let fm = FileManager.default
        return requiredFolders.allSatisfy { name in
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: folder.appendingPathComponent(name).path, isDirectory: &isDir) && isDir.boolValue
        }
    }

    /// Atomically stages a freshly downloaded model folder into `store.modelFolder` when HubApi
    /// resolves a distinct canonical directory name, protecting against symlinks, overlapping paths,
    /// dangling symlinks, and stale partial folders.
    public static func syncDownloadedFolder(_ downloadedFolder: URL, into store: WhisperKitModelStore) throws {
        guard !store.isDownloaded else { return }
        let src = downloadedFolder.resolvingSymlinksInPath().standardizedFileURL
        let dst = store.modelFolder.resolvingSymlinksInPath().standardizedFileURL
        if src == dst { return }
        let srcPrefix = src.path.hasSuffix("/") ? src.path : src.path + "/"
        let dstPrefix = dst.path.hasSuffix("/") ? dst.path : dst.path + "/"
        if srcPrefix.hasPrefix(dstPrefix) || dstPrefix.hasPrefix(srcPrefix) {
            throw NSError(
                domain: "WhisperKitModelStore",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Downloaded WhisperKit folder overlaps target model folder."]
            )
        }
        guard folderHasRequiredModels(src) else { return }

        let fm = FileManager.default
        let parent = store.modelFolder.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appendingPathComponent(".whisperkit-stage-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        try fm.copyItem(at: src, to: staging)

        // attributesOfItem uses lstat so dangling symlinks are detected alongside real files/dirs.
        if let attrs = try? fm.attributesOfItem(atPath: store.modelFolder.path) {
            let fileType = attrs[.type] as? FileAttributeType
            if fileType == .typeDirectory {
                _ = try fm.replaceItemAt(store.modelFolder, withItemAt: staging)
            } else {
                try fm.removeItem(at: store.modelFolder)
                try fm.moveItem(at: staging, to: store.modelFolder)
            }
        } else {
            try fm.moveItem(at: staging, to: store.modelFolder)
        }
    }

    /// Complete means the three CoreML models are there and a finished download left its marker
    /// (a cancelled or failed one has no marker, so it is never mistaken for ready).
    public var isDownloaded: Bool {
        FileManager.default.fileExists(atPath: modelFolder.appendingPathComponent(Self.marker).path)
            && hasRequiredFolders
    }

    public func markComplete() throws {
        try FileManager.default.createDirectory(at: modelFolder, withIntermediateDirectories: true)
        try Data().write(to: modelFolder.appendingPathComponent(Self.marker))
    }
}

/// Fetches the model. The real one wraps WhisperKit.download; tests pass a fake.
public protocol WhisperKitModelDownloader: Sendable {
    func download(into store: WhisperKitModelStore, progress: @escaping @Sendable (Double) -> Void) async throws
}

/// Idle, downloading with progress, failed with a message. Cancel returns to idle.
public final class WhisperKitDownloadMachine: @unchecked Sendable {
    public enum State: Equatable, Sendable {
        case idle
        case downloading(Double)
        case failed(String)
    }

    private let lock = NSLock()
    private var current = State.idle
    private var task: Task<State, Never>?
    private let store: WhisperKitModelStore
    private let downloader: any WhisperKitModelDownloader

    public init(store: WhisperKitModelStore, downloader: any WhisperKitModelDownloader) {
        self.store = store
        self.downloader = downloader
    }

    public var state: State { lock.withLock { current } }

    /// Starts the download; a second call while one runs joins it. Returns when it ends.
    @discardableResult
    public func start(progress report: (@Sendable (Double) -> Void)? = nil) async -> State {
        let running: Task<State, Never> = lock.withLock {
            if let task { return task }
            current = .downloading(0)
            let task = Task<State, Never> { [self] in
                let finalState: State
                do {
                    try await downloader.download(into: store) { fraction in
                        let clamped = min(max(fraction, 0), 1)
                        self.lock.withLock {
                            if case .downloading = self.current { self.current = .downloading(clamped) }
                        }
                        report?(clamped)
                    }
                    try Task.checkCancellation()
                    if store.hasRequiredFolders {
                        try store.markComplete()
                        finalState = .idle
                    } else {
                        finalState = .failed("WhisperKit model files were incomplete after download.")
                    }
                } catch {
                    finalState = Task.isCancelled || error is CancellationError ? .idle : .failed(error.localizedDescription)
                }
                lock.withLock {
                    current = finalState
                    self.task = nil
                }
                return finalState
            }
            self.task = task
            return task
        }
        return await running.value
    }

    public func cancel() {
        let running = lock.withLock { task }
        running?.cancel()
    }
}
