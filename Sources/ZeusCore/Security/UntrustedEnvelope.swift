import Foundation

// Stub: the real envelope lands in the next commit. It wraps nothing yet.
public enum UntrustedEnvelope {
    public static func wrap(_ text: String, source: String) -> (text: String, hiddenCount: Int) { (text, 0) }
}
