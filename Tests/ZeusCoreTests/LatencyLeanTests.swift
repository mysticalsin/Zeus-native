import Foundation
import Testing
@testable import ZeusCore

/// The previous partial key: compile a whitespace pattern on every call.
private func regexPartialKey(_ text: String) -> String {
    text.lowercased()
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func elapsedNanos(_ work: () -> Void) -> Double {
    let start = ContinuousClock.now
    work()
    let duration = ContinuousClock.now - start
    return Double(duration.components.seconds) * 1e9 + Double(duration.components.attoseconds) / 1e9
}

@Suite("Latency lean path")
struct LatencyLeanTests {
    private static let shownKeys = [
        "", "   ", "Open   Slack", "open\nslack", "open\tslack", "  OPEN slack  ",
        "café", "Hello\r\nWorld", "  Why   IS\nthe  Sky  ", "a\u{00A0}b",
        "a\u{2003}b", "a\u{200E}b", "a\u{0085}b", "Open\u{2028}Slack",
    ]
    /// Not used to shape the scanner. A mismatch here is a real behavior change.
    private static let heldOutKeys = [
        "\u{3000}ideographic", "Open\u{2029}Slack", "İstanbul", "  ", "a\u{000B}b",
        "end. ", String(repeating: "Word  ", count: 40),
    ]

    @Test func partialKeyMatchesTheRegexTwinAndBeatsIt() {
        for text in Self.shownKeys + Self.heldOutKeys {
            #expect(PartialActionGate.key(text) == regexPartialKey(text), "key diverged for \(text.debugDescription)")
        }
        let sample = String(repeating: "Open   the   Slack   window\n", count: 12)
        _ = PartialActionGate.key(sample)
        _ = regexPartialKey(sample)
        let lean = elapsedNanos { for _ in 0..<2_000 { _ = PartialActionGate.key(sample) } }
        let old = elapsedNanos { for _ in 0..<2_000 { _ = regexPartialKey(sample) } }
        #expect(lean * 2 < old, "lean \(lean) ns was not twice as fast as the regex \(old) ns")
    }

    @Test func armAndFireReuseOneKeyAndARevisionStillBlocks() {
        var gate = PartialActionGate()
        gate.observePartial("Open   Slack")
        let armed = gate.mayActOnPartial("Open   Slack")
        gate.observePartial("Open   Slack")
        let sameWords = gate.mayActOnPartial("open slack")
        gate.observePartial("open calculator")
        let revised = gate.mayActOnPartial("open slack")
        gate.finalize("open calculator")
        let cleared = gate.committedPartialKey
        let afterFinalize = gate.mayActOnPartial("open calculator")
        #expect(armed)
        #expect(sameWords)
        #expect(!revised)
        #expect(cleared == nil)
        #expect(afterFinalize)
        #expect(PartialActionGate.key("Open   Slack") == PartialActionGate.key("open slack"))
    }

    @Test func aRepeatedPhraseDoesNotBuyAnotherPause() {
        #expect(PartialPause.pauseMs == 700)
        #expect(PartialActionGate.key("Why   is the sky") == PartialActionGate.key("why is the sky"))
        var clock = PartialPause.Clock()
        let empty = clock.note("")
        let first = clock.note("why is the sky")
        let again = clock.note("why is the sky")
        let revised = clock.note("why is the sky blue")
        let cleared = clock.note("")
        let stillClear = clock.note("")
        #expect(empty == .idle)
        #expect(first == .restart)
        #expect(again == .keep)
        #expect(revised == .restart)
        #expect(clock.restarts == 2)
        #expect(cleared == .cancel)
        #expect(stillClear == .idle)
    }

    @Test func anUnchangedCaptionDoesNotPublish() {
        var hud = LiveWordsHUD()
        let first = hud.applyPartial("hey")
        let same = hud.applyPartial("hey")
        let padded = hud.applyPartial("  hey  ")
        let newline = hud.applyPartial("hey\n")
        let grew = hud.applyPartial("hey zeus")
        let blank = hud.applyPartial("   ")
        #expect(first)
        #expect(!same)
        #expect(!padded)
        #expect(!newline)
        #expect(grew)
        #expect(hud.visible == "")
        #expect(blank)
        #expect(hud.updates == 3)
    }

    @Test func staleLevelsCollapseToTheLatest() {
        let slot = LatestValueSlot<Double>()
        #expect(slot.offer(0.1))
        #expect(!slot.offer(0.4))
        #expect(!slot.offer(0.9))
        #expect(slot.take() == 0.9)
        #expect(slot.take() == nil)
        #expect(slot.offer(0.2))
        #expect(slot.take() == 0.2)
        #expect(slot.take() == nil)
    }
}
