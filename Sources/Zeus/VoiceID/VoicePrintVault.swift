import Foundation
import ZeusCore

/// The owner's voiceprint on this Mac: one small file, `voice-id.enc`, in Zeus's support folder, readable by this
/// account only (mode 0600 in a 0700 folder) and left out of backups. It holds 256 numbers and, once enrolled, the
/// owner's threshold: no audio, no name, no date. It is sealed with AES-GCM (the face vault's sealing) under a key
/// kept in the Keychain, so an edited or copied file does not open. It is never sent anywhere and never logged.
/// `forget` deletes the file and the key.
///
/// The write is the face vault's: a private temp file renamed over the target, so the file is never half written
/// and never readable by others, even for a moment.
struct VoicePrintVault: Sendable {
    static let fileName = "voice-id.enc"
    /// The plain JSON file an earlier build wrote. Never read; any touch of the vault removes it.
    static let legacyFileName = "voice-id.json"
    static let keyAccount = "voice.id.vaultKey"

    enum LoadResult: Equatable {
        /// No file: nobody is enrolled.
        case empty
        case print(VoicePrint)
        /// A file that is damaged, changed, plain, keyless or from a newer build. Never read as a print.
        case unreadable
    }

    let url: URL
    private let keychain: KeychainStore

    /// `directory` is Zeus's support folder by default; tests pass a temp folder and an in-memory Keychain.
    init(directory: URL = ZeusPaths.supportDirectory, keychain: KeychainStore = Keychain.store) {
        url = directory.appendingPathComponent(Self.fileName)
        self.keychain = keychain
    }

    func load() -> LoadResult {
        removeLegacy()
        guard FileManager.default.fileExists(atPath: url.path) else { return .empty }
        guard let bytes = try? Data(contentsOf: url),
              let key = keychain.get(Self.keyAccount).flatMap({ FaceVault.key(fromBase64: $0) }),
              let print = try? VoicePrintSeal.open(bytes, key: key)
        else { return .unreadable }
        return .print(print)
    }

    @discardableResult
    func save(_ print: VoicePrint) -> Bool {
        removeLegacy()
        let key: Data
        if let stored = keychain.get(Self.keyAccount).flatMap({ FaceVault.key(fromBase64: $0) }) {
            key = stored
        } else {
            // The key goes in first, so a file never exists without it.
            key = FaceVault.makeKey()
            guard keychain.set(key.base64EncodedString(), for: Self.keyAccount) else { return false }
        }
        guard let sealed = try? VoicePrintSeal.seal(print, key: key) else { return false }
        let manager = FileManager.default
        let directory = url.deletingLastPathComponent()
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        } catch { return false }
        let temp = directory.appendingPathComponent(".voice-id-\(UUID().uuidString).tmp")
        guard manager.createFile(atPath: temp.path, contents: sealed, attributes: [.posixPermissions: 0o600]) else { return false }
        guard rename(temp.path, url.path) == 0 else {
            try? manager.removeItem(at: temp)
            return false
        }
        try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        // A biometric template does not belong in Time Machine or an iCloud backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var target = url
        try? target.setResourceValues(values)
        return true
    }

    /// The plain file an earlier build wrote holds the template unsealed; it goes the first time the vault is touched.
    private func removeLegacy() {
        let legacy = url.deletingLastPathComponent().appendingPathComponent(Self.legacyFileName)
        if FileManager.default.fileExists(atPath: legacy.path) { try? FileManager.default.removeItem(at: legacy) }
    }

    /// Deletes the voiceprint (a damaged one and an older plain one included) and its key. True when no file remains.
    @discardableResult
    func forget() -> Bool {
        let manager = FileManager.default
        let legacy = url.deletingLastPathComponent().appendingPathComponent(Self.legacyFileName)
        for file in [url, legacy] where manager.fileExists(atPath: file.path) { try? manager.removeItem(at: file) }
        _ = keychain.remove(Self.keyAccount)
        return !manager.fileExists(atPath: url.path) && !manager.fileExists(atPath: legacy.path)
    }
}
