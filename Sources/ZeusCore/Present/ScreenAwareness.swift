import Foundation

/// L7 / O7: text-first screen reads; pixels only when the ask needs them.
public enum ScreenAwareness {
    public struct Plan: Equatable, Sendable {
        public var needsCapture: Bool
        public var preferPixels: Bool
        public var axTokenEstimate: Int
        public var promptPrefix: String

        public init(needsCapture: Bool, preferPixels: Bool, axTokenEstimate: Int, promptPrefix: String) {
            self.needsCapture = needsCapture
            self.preferPixels = preferPixels
            self.axTokenEstimate = axTokenEstimate
            self.promptPrefix = promptPrefix
        }
    }

    private static let screenPhrases = [
        "what's on my screen", "whats on my screen", "what is on my screen",
        "what am i looking at", "what am i looking", "look at my screen",
        "explain this", "what is this", "describe my screen", "read my screen",
        "what do you see", "what can you see on my screen", "can you see my screen",
        "on my screen", "on the screen", "this screen",
        "what's wrong", "whats wrong", "what is wrong",
        "fix this", "debug this", "check this", "look at this",
        "this error", "this bug", "this warning", "this window", "this page",
        "this code", "this app", "this chart", "this button",
        "where do i", "how do i", "walk me through",
        "mon écran", "sur l'écran", "mon ecran", "sur l'ecran",
        "na tela", "minha tela",
    ]

    /// The pointer (AppKit global point, bottom-left origin) as screenshot pixels (top-left origin), clamped
    /// to the image. `frame` is the display's AppKit frame, `width`/`height` the screenshot's pixel size.
    public static func cursorPixel(_ mouse: CGPoint, frame: CGRect, width: Int, height: Int) -> CGPoint {
        guard frame.width > 0, frame.height > 0 else { return .zero }
        let x = (mouse.x - frame.minX) * CGFloat(width) / frame.width
        let y = (frame.maxY - mouse.y) * CGFloat(height) / frame.height
        return CGPoint(x: min(max(x, 0), CGFloat(width)), y: min(max(y, 0), CGFloat(height)))
    }

    public static func isScreenQuestion(_ transcript: String) -> Bool {
        let t = ScreenAwarenessQuestionBox.trimmedQuestion(transcript)
        guard !t.isEmpty else { return false }
        return screenPhrases.contains(where: { t.contains($0) })
    }

    /// True when the user's question actually depends on seeing the screen, so missing Screen Recording
    /// permission is worth telling them once instead of burning the notice on general knowledge.
    public static func needsVisualSightNotice(transcript: String) -> Bool {
        if isScreenQuestion(transcript) { return true }
        let t = ScreenAwarenessQuestionBox.trimmedQuestion(transcript)
        guard !t.isEmpty else { return false }
        let cues = ["where is", "show me", "point at", "point to", "highlight", "click ", "summarize this", "read this"]
        return cues.contains(where: { t.contains($0) })
    }

    public static func estimateTokens(_ text: String) -> Int {
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        return max(1, Int((Double(words) * 1.3).rounded()))
    }

    public static func plan(
        transcript: String,
        axSummary: String?,
        tab: TabContext?
    ) -> Plan {
        let question = isScreenQuestion(transcript)
        var chunks: [String] = []
        if let tab, let page = tab.text, !page.isEmpty {
            chunks.append(page)
        }
        if let ax = axSummary.map(ScreenAwarenessBox.trimmedSummary), !ax.isEmpty {
            chunks.append(ax)
        }
        let text = chunks.joined(separator: "\n")
        let tokens = estimateTokens(text)
        let visualCue = transcript.lowercased().contains("this")
            || transcript.lowercased().contains("that button")
            || transcript.lowercased().contains("highlighted")
        let sparse = text.count < 400
        let preferPixels = question && (visualCue || sparse || tab == nil && text.isEmpty)
        let prefix: String
        if question {
            prefix = "Screen question. axTokens=\(tokens). preferPixels=\(preferPixels). Answer from text when it is enough."
        } else if !text.isEmpty {
            prefix = "Front context. axTokens=\(tokens)."
        } else {
            prefix = ""
        }
        return Plan(
            needsCapture: question || preferPixels,
            preferPixels: preferPixels,
            axTokenEstimate: tokens,
            promptPrefix: prefix
        )
    }
}
