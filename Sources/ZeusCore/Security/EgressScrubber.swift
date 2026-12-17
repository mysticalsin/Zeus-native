import Foundation

// Stub: the real scrubber lands in the next commit. It hides nothing yet.
public enum EgressScrubber {
    public static let marker = "[hidden secret]"
    public static func scrub(_ text: String) -> (text: String, hiddenCount: Int) { (text, 0) }
}
