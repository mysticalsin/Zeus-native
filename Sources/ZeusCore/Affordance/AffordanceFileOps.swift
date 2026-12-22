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

#if canImport(Darwin)
/// File operations with an inverse. Trash goes through `FileManager.trashItem(at:resultingItemURL:)`, which
/// reports where the item landed, so Undo is a move back and never a guess.
public enum AffordanceFileOps {
    public enum Failure: Error, Equatable {
        case destinationExists
        case noInverse
    }

    public static func trash(_ url: URL, fileManager: FileManager = .default) throws -> AffordanceFileReceipt {
        var resulting: NSURL?
        try fileManager.trashItem(at: url, resultingItemURL: &resulting)
        let restoreURL = resulting as URL?
        return AffordanceFileReceipt(
            originalURL: url, restoreURL: restoreURL,
            inverse: restoreURL.map { .move(from: $0, to: url) }
        )
    }

    public static func move(from source: URL, to destination: URL, fileManager: FileManager = .default) throws -> AffordanceFileReceipt {
        guard !fileManager.fileExists(atPath: destination.path) else { throw Failure.destinationExists }
        try fileManager.moveItem(at: source, to: destination)
        return AffordanceFileReceipt(originalURL: source, restoreURL: nil, inverse: .move(from: destination, to: source))
    }

    public static func createFolder(_ url: URL, fileManager: FileManager = .default) throws -> AffordanceFileReceipt {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        return AffordanceFileReceipt(originalURL: url, restoreURL: nil, inverse: .removeFolderIfEmpty(url))
    }

    /// Runs the inverse. Refuses to overwrite anything that has taken the original place.
    public static func undo(_ receipt: AffordanceFileReceipt, fileManager: FileManager = .default) throws {
        guard let inverse = receipt.inverse else { throw Failure.noInverse }
        switch inverse {
        case .move(let from, let to):
            guard !fileManager.fileExists(atPath: to.path) else { throw Failure.destinationExists }
            try fileManager.moveItem(at: from, to: to)
        case .removeFolderIfEmpty(let folder):
            let contents = try fileManager.contentsOfDirectory(atPath: folder.path)
            if contents.isEmpty {
                try fileManager.removeItem(at: folder)
            } else {
                // The user put something in it since: never delete that, send the whole folder to the Trash.
                _ = try trash(folder, fileManager: fileManager)
            }
        }
    }
}
#endif
