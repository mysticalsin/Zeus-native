import Foundation

extension BrowserAgentPrompt {
    /// The prompt as a CLI or a cloud endpoint may see it: secrets hidden in the system text and the page text.
    /// The count goes to the privacy ledger; no value is kept.
    public func egressScrubbed() -> BrowserAgentPrompt {
        BrowserAgentPrompt(system: EgressScrubber.outbound(system), user: EgressScrubber.outbound(user))
    }
}
