import Foundation

/// When the floating chat may leave after a finished task.
///
/// Three seconds after the reply is done, and only while nobody is typing.
/// A draft, or a reply still being written, keeps the window. Opening chat
/// to read it does not start this clock; a finished exchange does.
public enum ChatDismiss {
    public static let seconds = 3.0

    public static func arms(showing: Bool, draft: String, sending: Bool) -> Bool {
        showing && !sending && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
