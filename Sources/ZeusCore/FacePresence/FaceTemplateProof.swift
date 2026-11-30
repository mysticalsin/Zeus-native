import Foundation

/// A confirmation that the person at this Mac approved one face-vault operation.
/// A save proof does not open the vault for reading, and a read proof does not allow a save.
public struct FaceTemplateProof: Equatable, Sendable {
    public enum Operation: Equatable, Sendable {
        case read
        case save
    }

    public let operation: Operation
    public let userPresent: Bool

    public init(operation: Operation, userPresent: Bool) {
        self.operation = operation
        self.userPresent = userPresent
    }

    /// A proof a test builds on its own. It does not ask macOS and it does not open a camera.
    public static func synthetic(_ operation: Operation, userPresent: Bool) -> FaceTemplateProof {
        FaceTemplateProof(operation: operation, userPresent: userPresent)
    }

    public func allows(_ operation: Operation) -> Bool {
        userPresent && self.operation == operation
    }

    /// Removing the vault is a save. A read proof, or an absent person, leaves the file and the key alone.
    public var allowsErase: Bool { allows(.save) }

    /// Words for this proof. An absent person stays quiet, the same gate `allows` uses.
    /// The note is not a vault name, and this call does not open a camera or a vault.
    public func proofReadout(note: String = "") -> String {
        FaceProofReadout.title(present: userPresent, operation: operation, note: note)
    }
}

/// Words for a face proof the vault already classified.
///
/// An absent person stays quiet. A read speaks Read. A save speaks Save.
/// The note is not a vault name. A note is trimmed to space, tab, newline,
/// carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum FaceProofReadout {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    /// Empty when the person is absent. Otherwise the short word, then the trimmed note when it is not empty.
    public static func title(present: Bool, operation: FaceTemplateProof.Operation, note: String) -> String {
        guard present else { return "" }
        let head = operation == .read ? "Read" : "Save"
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
