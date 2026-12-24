import Testing
@testable import ZeusCore

/// A spoken "yes" answers a card only when the whole thing said is a yes.
@Suite("Spoken approval safety")
struct ApprovalPhraseSafetyTests {
    private func verdict(_ text: String, approve: [String] = [], deny: [String] = [], open: [String] = []) -> HookDecision.Verdict? {
        ApprovalPhrases.verdict(for: text, approve: approve, deny: deny, open: open)
    }

    @Test func aQuestionOrARefusalThatContainsAYesWordDoesNotApprove() {
        for phrase in ["is this ok", "not ok", "never approve", "is it okay", "what did you allow", "dont do it",
                       "I am not sure", "was that approved"] {
            #expect(verdict(phrase) != .allow, "\(phrase)")
            #expect(ApprovalPhrases.verdict(for: phrase) != .allow, "\(phrase)")
        }
    }

    @Test func theCurlyApostropheStillDenies() {
        #expect(verdict("don\u{2019}t do it") == .deny)
        #expect(ApprovalPhrases.verdict(for: "don\u{2019}t do it") == .deny)
        #expect(verdict("don\u{02BC}t") == .deny)
    }

    @Test func wholeApprovalsStillPass() {
        for phrase in ["yeah go ahead", "OK.", "ok", "yes please", "yes, do it", "oui vas-y",
                       "d\u{2019}accord", "ok thank you", "go ahead then"] {
            #expect(verdict(phrase) == .allow, "\(phrase)")
        }
        #expect(verdict("ship it", approve: ["ship it"]) == .allow)
        #expect(verdict("please ship it", approve: ["ship it"]) == .allow)
        #expect(verdict("yes", approve: ["ship it"]) == nil)
    }

    @Test func everydayWholeYesesApproveAndATakenBackYesDoesNot() {
        for phrase in ["yes I approve", "approve that", "yes approve this", "go ahead and do it", "oui c\u{2019}est bon",
                       "oui approuve", "oui allez-y", "oui fais-le", "oui bien s\u{FB}r", "vas y"] {
            #expect(verdict(phrase) == .allow, "\(phrase)")
        }
        for phrase in ["yes but not that one", "oui mais pas \u{E7}a"] {
            #expect(verdict(phrase) != .allow, "\(phrase)")
        }
    }

    @Test func denyAndOpenStayLoose() {
        #expect(verdict("open it", approve: ["ok"], open: ["open"]) == .ask)
        #expect(verdict("no ship it", approve: ["ship it"]) == .deny)
        #expect(verdict("okay no wait") == .deny)
        #expect(verdict("hold on", approve: ["ok"], deny: ["hold on"]) == .deny)
    }

    @Test func aHighRiskCardIsNeverApprovedByVoice() {
        #expect(!ApprovalPhrases.voiceMayApply(.allow, risk: .high))
        #expect(ApprovalPhrases.voiceMayApply(.deny, risk: .high))
        #expect(ApprovalPhrases.voiceMayApply(.ask, risk: .high))
        #expect(ApprovalPhrases.voiceMayApply(.allow, risk: .medium))
        #expect(ApprovalPhrases.voiceMayApply(.allow, risk: .low))
    }
}
