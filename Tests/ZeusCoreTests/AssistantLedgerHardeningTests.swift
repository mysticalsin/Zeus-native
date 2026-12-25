import Foundation
import Testing
@testable import ZeusCore

@Suite("Assistant job ledger hardening: path traversal, bidi/controls, idempotency, generation bounds, and 500-seed fuzz")
struct AssistantLedgerHardeningTests {

    private struct SplitMix64 {
        private var state: UInt64
        init(seed: UInt64) { self.state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func nextInt(in range: ClosedRange<Int>) -> Int {
            let span = UInt64(range.upperBound - range.lowerBound + 1)
            return range.lowerBound + Int(next() % span)
        }
    }

    @Test func resultCardBlocksTraversalBackslashesBidiAndControlCharacters() {
        let unsafeDestinations = [
            "/tmp/../etc/passwd",
            "../secret.txt",
            "/Users/tony/docs/..",
            "/tmp/%2e%2e/etc/hosts",
            "/tmp/sub\\..\\secret.txt",
            "/tmp/evil\u{202E}gpj.app",
            "/tmp/line\u{2028}break.txt",
            "/tmp/para\u{2029}break.txt",
            "/tmp/c1\u{0085}control.txt",
            "/tmp/bom\u{FEFF}hide.txt",
        ]
        for path in unsafeDestinations {
            let card = AssistantJobLedger.ResultCard(kind: .file, title: "Out", detail: "Saved", destination: path)
            #expect(card.openedDestination() == nil, "expected rejected destination: \(path.debugDescription)")
        }

        // Normal absolute local file path (including double-dot inside a filename) stays allowed.
        let safe = AssistantJobLedger.ResultCard(kind: .file, title: "Out", detail: "Saved", destination: "/tmp/report..final.pdf")
        #expect(safe.openedDestination() == "/tmp/report..final.pdf")
    }

    @Test func jobLedgerRejectsEmptyIdempotencyKeyAndInvalidGenerations() throws {
        var blankKeyJob = AssistantJobLedger.Job(goal: "Send email", scope: "mail", idempotencyKey: "   ")
        blankKeyJob = AssistantJobLedger.reduce(blankKeyJob, .queue).job
        blankKeyJob = AssistantJobLedger.reduce(blankKeyJob, .start).job
        let attempt = AssistantJobLedger.reduce(blankKeyJob, .commitIrreversible)
        #expect(!attempt.job.irreversibleCommitted)
        #expect(attempt.effects.contains { if case .blocked = $0 { return true } else { return false } })
        #expect(!attempt.effects.contains { if case .sideEffect = $0 { return true } else { return false } })

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-job-gen-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(AssistantJobLedger.save([blankKeyJob], to: url, expecting: -1) == .failure(.failedToWrite))
        #expect(AssistantJobLedger.save([blankKeyJob], to: url, expecting: Int.max) == .failure(.failedToWrite))

        // Negative generation written to disk is rejected as unreadable on load.
        try Data(#"{"generation":-5,"jobs":[]}"#.utf8).write(to: url)
        #expect(AssistantJobLedger.load(from: url) == .failure(.unreadable))
    }

    @Test func splitMix64Fuzz500SeedsAssistantJobLedgerPreservesSingleIrreversibleCommit() {
        let card = AssistantJobLedger.ResultCard(kind: .confirmedChange, title: "Done", detail: "Completed", destination: "/tmp/out.txt")

        for seed in UInt64(1)...500 {
            var rng = SplitMix64(seed: seed ^ 0xA5A5_1234_5678_9ABC)
            var job = AssistantJobLedger.Job(goal: "Task \(seed)", scope: "local", idempotencyKey: "key-\(seed)")
            var sideEffectsIssued = 0
            var reachedTerminal = false

            for _ in 0..<40 {
                let event: AssistantJobLedger.Event
                switch rng.nextInt(in: 0...9) {
                case 0: event = .queue
                case 1: event = .start
                case 2: event = .wait(rng.nextInt(in: 0...1) == 0 ? "Confirm" : "   ")
                case 3: event = .resume
                case 4: event = .complete(card)
                case 5: event = .fail("err")
                case 6: event = .cancel
                case 7: event = .interrupt
                case 8: event = .commitIrreversible
                default: event = .recover
                }

                let prevPhase = job.phase
                let step = AssistantJobLedger.reduce(job, event)
                job = step.job

                for effect in step.effects {
                    if case .sideEffect(let key) = effect {
                        #expect(key == "key-\(seed)")
                        sideEffectsIssued += 1
                    }
                }
                #expect(sideEffectsIssued <= 1, "seed \(seed): irreversible sideEffect issued \(sideEffectsIssued) times")

                // Waiting jobs never jump directly to completed.
                if prevPhase == .waitingForUser {
                    #expect(job.phase != .completed, "seed \(seed): waitingForUser completed directly")
                }
                // Terminal phases never revive back to active phases.
                if reachedTerminal {
                    #expect(job.phase == prevPhase, "seed \(seed): terminal phase \(prevPhase) mutated to \(job.phase)")
                }
                if job.phase == .completed || job.phase == .failed || job.phase == .canceled {
                    reachedTerminal = true
                }
            }
        }
    }
}
