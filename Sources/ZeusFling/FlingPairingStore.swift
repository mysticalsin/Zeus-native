import Foundation
import ZeusCore

public struct FlingPairedPeer: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var model: String
    public var pairedAt: Date
    public var lastSeen: Date
    public init(id: String, name: String, model: String, pairedAt: Date, lastSeen: Date) {
        self.id = id; self.name = name; self.model = model; self.pairedAt = pairedAt; self.lastSeen = lastSeen
    }
}

/// Paired Macs. The key lives only in the Keychain under `fling.peer.<id>`; `peers.json` holds names and dates,
/// owner-only, and never any key material.
public final class FlingPairingStore: @unchecked Sendable {
    public static func account(for id: String) -> String { "fling.peer.\(id)" }

    private let keychain: KeychainStore
    private let file: URL
    private let lock = NSLock()
    private var records: [FlingPairedPeer]
    private var pskCache: [String: Data]?

    public init(keychain: KeychainStore, directory: URL) {
        self.keychain = keychain
        self.file = directory.appendingPathComponent("peers.json")
        if let data = try? Data(contentsOf: file), let loaded = try? Self.decoder().decode([FlingPairedPeer].self, from: data) {
            records = loaded
        } else {
            records = []
        }
    }

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .prettyPrinted]; e.dateEncodingStrategy = .secondsSince1970; return e
    }
    private static func decoder() -> JSONDecoder {
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970; return d
    }

    private func saveLocked() {
        guard let data = try? Self.encoder().encode(records) else { return }
        FlingFiles.writePrivately(data, to: file)
    }

    private func loadPSKTableLocked() -> [String: Data] {
        if let cached = pskCache { return cached }
        var table: [String: Data] = [:]
        for peer in records {
            if let text = keychain.get(Self.account(for: peer.id)), let decoded = Data(base64Encoded: text) {
                table[peer.id] = decoded
            }
        }
        pskCache = table
        return table
    }

    public var peers: [FlingPairedPeer] { lock.lock(); defer { lock.unlock() }; return records }

    /// The key as 32 bytes, only when both the record and the Keychain item exist.
    public func psk(for id: String) -> Data? {
        lock.lock(); defer { lock.unlock() }
        return loadPSKTableLocked()[id]
    }

    /// Every paired id with its key, for the transfer listener.
    public func pskTable() -> [String: Data] {
        lock.lock(); defer { lock.unlock() }
        return loadPSKTableLocked()
    }

    public func pairedNames() -> [String: String] {
        lock.lock(); defer { lock.unlock() }
        let table = loadPSKTableLocked()
        return Dictionary(uniqueKeysWithValues: records.filter { table[$0.id] != nil }.map { ($0.id, $0.name) })
    }

    public func isPaired(_ id: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return loadPSKTableLocked()[id] != nil
    }

    private static func capped(_ name: String) -> String {
        var text = name
        while text.utf8.count > FlingSaveRules.maxPeerNameBytes { text.removeLast() }
        return text
    }

    /// Stores a new key. An id that is already paired keeps its key unless `replace` is asked for explicitly.
    @discardableResult
    public func add(id: String, name: String, model: String, psk: Data, now: Date, replace: Bool = false) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if !replace, loadPSKTableLocked()[id] != nil { return false }
        guard keychain.set(psk.base64EncodedString(), for: Self.account(for: id)) else { return false }
        records.removeAll { $0.id == id }
        records.append(FlingPairedPeer(id: id, name: Self.capped(name), model: model, pairedAt: now, lastSeen: now))
        pskCache?[id] = psk
        saveLocked()
        return true
    }

    /// Deletes the Keychain item first; if that fails the record stays, so the Mac still shows as paired.
    @discardableResult
    public func remove(id: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard keychain.remove(Self.account(for: id)) else { return false }
        records.removeAll { $0.id == id }
        pskCache?.removeValue(forKey: id)
        saveLocked()
        return true
    }

    public func touch(id: String, now: Date) {
        lock.lock(); defer { lock.unlock() }
        guard let i = records.firstIndex(where: { $0.id == id }) else { return }
        records[i].lastSeen = now
        saveLocked()
    }
}

enum FlingFiles {
    /// Writes through a hidden temp file created with mode 0600, then renames over the target.
    @discardableResult
    static func writePrivately(_ data: Data, to url: URL) -> Bool {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        let temp = dir.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard fm.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return false }
            if fm.fileExists(atPath: url.path) { _ = try fm.replaceItemAt(url, withItemAt: temp) } else { try fm.moveItem(at: temp, to: url) }
            return true
        } catch {
            try? fm.removeItem(at: temp)
            return false
        }
    }
}
