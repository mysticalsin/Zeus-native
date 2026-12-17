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
    /// HOOK for the Desktop Copilot tool loop. `DesktopCopilotAgent.sendChatCompletion` posts chat messages (tool
    /// results, screen text, memory) straight to a model gateway, not through a `BrainProvider`, and that file belongs
    /// to other lanes. Its owner should pass `messages` through this call before building the HTTP body.
    static func cleanChatMessages(_ messages: [[String: Any]], engine: String) -> [[String: Any]] {
        let (value, hidden) = EgressScrubber.scrubJSON(messages)
        EgressLedger.shared.record(hidden: hidden)
        if hidden > 0 { VoiceLog.log("egress", "engine=\(engine) hidden=\(hidden)") }
        return value as? [[String: Any]] ?? messages
    }
}
