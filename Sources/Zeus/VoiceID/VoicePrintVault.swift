import Foundation
import ZeusCore

/// The owner's voiceprint on this Mac: one small file, `voice-id.json`, in Zeus's support folder, readable by this
/// account only (mode 0600 in a 0700 folder). It holds 256 numbers and nothing else: no audio, no name, no date.
/// It is never sent anywhere and never logged. `forget` deletes it.
///
/// The write is the face vault's: a private temp file renamed over the target, so the file is never half written
/// and never readable by others, even for a moment.
struct VoicePrintVault: Sendable {
    static let fileName = "voice-id.json"

    enum LoadResult: Equatable {
        /// No file: nobody is enrolled.
        case empty
        case print(VoicePrint)
        /// A file that is damaged, the wrong size or from a newer build. Never read as a print.
        case unreadable
    }

    let url: URL

    /// `directory` is Zeus's support folder by default; tests pass a temp folder.
    init(directory: URL = ZeusPaths.supportDirectory) {
        url = directory.appendingPathComponent(Self.fileName)
    }

    func load() -> LoadResult {
        guard FileManager.default.fileExists(atPath: url.path) else { return .empty }
        guard let bytes = try? Data(contentsOf: url), let print = try? JSONDecoder().decode(VoicePrint.self, from: bytes) else {
            return .unreadable
        }
        return .print(print)
    }

    @discardableResult
    func save(_ print: VoicePrint) -> Bool {
        guard let data = try? JSONEncoder().encode(print) else { return false }
        let manager = FileManager.default
        let directory = url.deletingLastPathComponent()
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        } catch { return false }
        let temp = directory.appendingPathComponent(".voice-id-\(UUID().uuidString).tmp")
        guard manager.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return false }
        guard rename(temp.path, url.path) == 0 else {
            try? manager.removeItem(at: temp)
            return false
        }
        try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return true
    }

    /// Deletes the voiceprint, a damaged one included. True when no file remains afterwards.
    @discardableResult
    func forget() -> Bool {
        let manager = FileManager.default
        if manager.fileExists(atPath: url.path) { try? manager.removeItem(at: url) }
        return !manager.fileExists(atPath: url.path)
    }
}
