import AppKit
import Foundation
import ZeusCore

/// File operations on the real disk. Trash and move keep their receipts so the executor can offer Undo.
@MainActor
final class SystemAffordanceFileOperator: AffordanceFileOperating {
    /// Receipts of committed operations, newest last, for the undo strip.
    private(set) var receipts: [AffordanceFileReceipt] = []

    func perform(_ operation: AffordanceFileOperation) async throws -> AffordanceFileReceipt {
        let receipt: AffordanceFileReceipt
        switch operation {
        case .reveal(let path):
            guard AffordancePathValidator.isSafePath(path) else { throw AffordanceFileOps.Failure.invalidPath }
            let url = URL(fileURLWithPath: path)
            NSWorkspace.shared.activateFileViewerSelecting([url])
            receipt = AffordanceFileReceipt(originalURL: url, restoreURL: nil, inverse: nil)
        case .open(let path):
            guard AffordancePathValidator.isSafePath(path) else { throw AffordanceFileOps.Failure.invalidPath }
            let url = URL(fileURLWithPath: path)
            guard NSWorkspace.shared.open(url) else { throw AffordanceFileOps.Failure.openFailed }
            receipt = AffordanceFileReceipt(originalURL: url, restoreURL: nil, inverse: nil)
        case .trash(let path):
            guard AffordancePathValidator.isSafePath(path) else { throw AffordanceFileOps.Failure.invalidPath }
            receipt = try AffordanceFileOps.trash(URL(fileURLWithPath: path))
        case .move(let from, let to):
            guard AffordancePathValidator.isSafePath(from), AffordancePathValidator.isSafePath(to) else {
                throw AffordanceFileOps.Failure.invalidPath
            }
            receipt = try AffordanceFileOps.move(from: URL(fileURLWithPath: from), to: URL(fileURLWithPath: to))
        case .createFolder(let path):
            guard AffordancePathValidator.isSafePath(path) else { throw AffordanceFileOps.Failure.invalidPath }
            receipt = try AffordanceFileOps.createFolder(URL(fileURLWithPath: path))
        }
        if receipt.hasInverse { receipts.append(receipt) }
        return receipt
    }

    /// Runs the newest inverse. Returns false when there is nothing to undo.
    func undoLast() throws -> Bool {
        guard let receipt = receipts.popLast() else { return false }
        try AffordanceFileOps.undo(receipt)
        return true
    }
}

@MainActor
final class SystemAffordanceURLOpener: AffordanceURLOpener {
    func open(_ url: URL) async -> Bool { NSWorkspace.shared.open(url) }
}
