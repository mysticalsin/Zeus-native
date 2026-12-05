import ApplicationServices
import AppKit
import ZeusCore

/// Writes dictated words into a focused field, including one that already holds text.
/// Does not touch the clipboard. A secure field is left alone.
@MainActor
enum WarmFieldWriter {
    /// `captured` is the field this turn started in. The live focus is tried first.
    /// When that element cannot take another insert, the captured field is tried.
    static func write(_ text: String, captured: AXUIElement?) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        guard let focused = AXFinder.focusedElement() else { return false }
        let changed = captured.map { !CFEqual($0, focused) } ?? false
        let decision = AssistantDictation.decide(
            destination: .init(
                verified: true,
                secure: AXFinder.isSecure(focused),
                changed: changed,
                editable: AXFinder.isSettable(focused, kAXValueAttribute) || AXFinder.isSettable(focused, kAXSelectedTextAttribute)),
            method: .accessibility)
        guard decision.inserts else { return false }
        return write(text, into: focused)
    }

    private static func write(_ text: String, into element: AXUIElement) -> Bool {
        let current = AXFinder.string(element, kAXValueAttribute) ?? ""
        let steps = WarmFieldInsert.steps(
            text: text,
            current: current,
            valueSettable: AXFinder.isSettable(element, kAXValueAttribute),
            selectedTextSettable: AXFinder.isSettable(element, kAXSelectedTextAttribute),
            secure: AXFinder.isSecure(element))
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for step in steps {
            let wrote: Bool
            switch step {
            case .setValue(let next):
                wrote = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, next as CFString) == .success
            case .setSelectedText(let insert):
                wrote = AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, insert as CFString) == .success
            }
            guard wrote else { continue }
            if WarmFieldInsert.landed(fieldValue: AXFinder.string(element, kAXValueAttribute),
                                     selectedText: AXFinder.string(element, kAXSelectedTextAttribute),
                                     expected: trimmed) {
                return true
            }
        }
        return false
    }
}
