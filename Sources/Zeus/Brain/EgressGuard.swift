import Foundation
import ZeusCore

/// The one gate between a built request and a cloud engine. Every provider's `send` runs its request through
/// here first; the hidden count goes to the privacy ledger and to the log as a number, never as a value.
enum EgressGuard {
    static func clean(_ request: BrainRequest, engine: String) -> BrainRequest {
        let (scrubbed, hidden) = request.egressScrubbed()
        EgressLedger.shared.record(hidden: hidden)
        if hidden > 0 { VoiceLog.log("egress", "engine=\(engine) hidden=\(hidden)") }
        return scrubbed
    }
}

extension EgressGuard {
    /// The Desktop Copilot tool loop posts chat messages (tool results, screen text, memory) straight to a model
    /// gateway, not through a `BrainProvider`; `DesktopCopilotAgent.sendChatCompletion` passes them through here
    /// before it builds the HTTP body. A message that cannot be scrubbed is replaced, never sent as it was.
    static func cleanChatMessages(_ messages: [[String: Any]], engine: String) -> [[String: Any]] {
        let (cleaned, hidden) = EgressScrubber.scrubChatMessages(messages)
        EgressLedger.shared.record(hidden: hidden)
        if hidden > 0 { VoiceLog.log("egress", "engine=\(engine) hidden=\(hidden)") }
        return cleaned
    }
}

extension EgressGuard {
    /// Scrubs one outgoing text (a CLI's stdin, an explanation prompt). The count goes to the ledger and the log, never a value.
    static func cleanText(_ text: String, engine: String) -> String {
        let (scrubbed, hidden) = EgressScrubber.scrub(text)
        EgressLedger.shared.record(hidden: hidden)
        if hidden > 0 { VoiceLog.log("egress", "engine=\(engine) hidden=\(hidden)") }
        return scrubbed
    }
}
