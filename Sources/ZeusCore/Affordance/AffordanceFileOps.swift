import Foundation

/// What a file operation did and how to take it back.
public struct AffordanceFileReceipt: Equatable, Sendable {
    public enum Inverse: Equatable, Sendable {
        /// Move the item at `from` back to `to`.
        case move(from: URL, to: URL)
        /// Remove a folder this operation created. Only while it is still empty; otherwise it is trashed.
        case removeFolderIfEmpty(URL)
    }

    public let originalURL: URL
    /// For Trash: where the item is now, so it can be restored. `nil` for operations that never trash.
    public let restoreURL: URL?
    public let inverse: Inverse?

    public init(originalURL: URL, restoreURL: URL?, inverse: Inverse?) {
        self.originalURL = originalURL
        self.restoreURL = restoreURL
        self.inverse = inverse
    }

    public var hasInverse: Bool { inverse != nil }
}

/// Validates that a file path is an absolute POSIX path without `..` segments, root `/`, or hidden control/bidi
/// characters. Shared by the resolver and the file-operations layer.
public enum AffordancePathValidator {
    public static func isSafePath(_ path: String) -> Bool {
        guard path.hasPrefix("/"), path != "/" else { return false }
        guard !path.unicodeScalars.contains(where: { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: return true
            default: return false
            }
        }) else { return false }
        let components = path.split(separator: "/")
        return !components.isEmpty && !components.contains("..")
    }
}

#if canImport(Darwin)
import Darwin

/// File operations with an inverse. Trash goes through `FileManager.trashItem(at:resultingItemURL:)`, which
/// reports where the item landed, so Undo is a move back and never a guess. Moves and folder undos use atomic
/// POSIX primitives (`renamex_np(..., RENAME_EXCL)` and `rmdir`) plus `lstat` so dangling symlinks cannot be
/// overwritten and newly populated directories are never recursively deleted.
public enum AffordanceFileOps {
    public enum Failure: Error, Equatable {
        case destinationExists
        case noInverse
        case invalidPath
        case openFailed
    }

    private static func existsWithoutFollowingSymlink(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0
    }

    private static func atomicMoveExclusive(from source: URL, to destination: URL, fileManager: FileManager) throws {
        guard AffordancePathValidator.isSafePath(source.path), AffordancePathValidator.isSafePath(destination.path) else {
            throw Failure.invalidPath
        }
        if renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0 {
            return
        }
        let code = errno
        if code == EEXIST { throw Failure.destinationExists }
        if code == EXDEV {
            guard !existsWithoutFollowingSymlink(destination.path) else { throw Failure.destinationExists }
            try fileManager.moveItem(at: source, to: destination)
            return
        }
        if existsWithoutFollowingSymlink(destination.path) { throw Failure.destinationExists }
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    public static func trash(_ url: URL, fileManager: FileManager = .default) throws -> AffordanceFileReceipt {
        guard AffordancePathValidator.isSafePath(url.path) else { throw Failure.invalidPath }
        var resulting: NSURL?
        try fileManager.trashItem(at: url, resultingItemURL: &resulting)
        let restoreURL = resulting as URL?
        return AffordanceFileReceipt(
            originalURL: url, restoreURL: restoreURL,
            inverse: restoreURL.map { .move(from: $0, to: url) }
        )
    }

    public static func move(from source: URL, to destination: URL, fileManager: FileManager = .default) throws -> AffordanceFileReceipt {
        try atomicMoveExclusive(from: source, to: destination, fileManager: fileManager)
        return AffordanceFileReceipt(originalURL: source, restoreURL: nil, inverse: .move(from: destination, to: source))
    }

    public static func createFolder(_ url: URL, fileManager: FileManager = .default) throws -> AffordanceFileReceipt {
        guard AffordancePathValidator.isSafePath(url.path) else { throw Failure.invalidPath }
        try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        return AffordanceFileReceipt(originalURL: url, restoreURL: nil, inverse: .removeFolderIfEmpty(url))
    }

    /// Runs the inverse. Refuses to overwrite anything (including a dangling symlink) that has taken the original
    /// place, and removes a created folder only via atomic `rmdir`, trashing it instead if non-empty.
    public static func undo(_ receipt: AffordanceFileReceipt, fileManager: FileManager = .default) throws {
        guard let inverse = receipt.inverse else { throw Failure.noInverse }
        switch inverse {
        case .move(let from, let to):
            try atomicMoveExclusive(from: from, to: to, fileManager: fileManager)
        case .removeFolderIfEmpty(let folder):
            guard AffordancePathValidator.isSafePath(folder.path) else { throw Failure.invalidPath }
            var st = stat()
            guard lstat(folder.path, &st) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .ENOENT)
            }
            // Refuse to delete or follow a symlink that replaced the folder.
            guard (st.st_mode & S_IFMT) == S_IFDIR else { throw Failure.destinationExists }
            if Darwin.rmdir(folder.path) == 0 { return }
            let code = errno
            if code == ENOTEMPTY || code == EEXIST {
                // The user put something in it since: never delete that, send the whole folder to the Trash.
                _ = try trash(folder, fileManager: fileManager)
                return
            }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }
}
#endif
