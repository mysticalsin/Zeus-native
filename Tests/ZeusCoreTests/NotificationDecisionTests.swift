import Testing
@testable import ZeusCore

@Suite("Notification accept and dismiss")
struct NotificationDecisionTests {
    private let both = NotificationDecision.Surfaces(notch: ["7", "8"], page: ["7", "9"])

    @Test func acceptRemovesTheNotificationFromBothSurfacesAndOpensTheSource() {
        let result = NotificationDecision.apply(.accept, id: "7", settled: [:], surfaces: both)
        let effect = result.effect
        #expect(effect?.kind == .accept)
        #expect(effect?.id == "7")
        #expect(effect?.openSource == true)
        #expect(effect?.notch == Set(["8"]))
        #expect(effect?.page == Set(["9"]))
        #expect(result.settled["7"] == .accept)
        #expect(result.settled["8"] == nil)
    }

    @Test func dismissRemovesItFromBothAndDoesNotOpenTheSource() {
        let result = NotificationDecision.apply(.dismiss, id: "7", settled: [:], surfaces: both)
        #expect(result.effect?.kind == .dismiss)
        #expect(result.effect?.openSource == false)
        #expect(result.effect?.notch == Set(["8"]))
        #expect(result.effect?.page == Set(["9"]))
        #expect(result.settled["7"] == .dismiss)
    }

    @Test func aLaterActionDoesNotReopenOrRestoreASettledNotification() {
        let accepted = NotificationDecision.apply(.accept, id: "7", settled: [:], surfaces: both)
        let dismissedAfter = NotificationDecision.apply(.dismiss, id: "7", settled: accepted.settled, surfaces: both)
        #expect(dismissedAfter.effect == nil)
        #expect(dismissedAfter.settled["7"] == .accept)

        let dismissed = NotificationDecision.apply(.dismiss, id: "9", settled: [:], surfaces: both)
        let acceptedAfter = NotificationDecision.apply(.accept, id: "9", settled: dismissed.settled, surfaces: both)
        #expect(acceptedAfter.effect == nil)
        #expect(acceptedAfter.settled["9"] == .dismiss)
        #expect(acceptedAfter.settled.count == 1)
    }

    @Test func aPageOnlyOrNotchOnlyNotificationStillSettlesOnce() {
        let pageOnly = NotificationDecision.Surfaces(page: ["4"])
        let opened = NotificationDecision.apply(.accept, id: "4", settled: [:], surfaces: pageOnly)
        #expect(opened.effect?.openSource == true)
        #expect(opened.effect?.page.isEmpty == true)
        #expect(opened.effect?.notch.isEmpty == true)

        let notchOnly = NotificationDecision.Surfaces(notch: ["4"])
        let cleared = NotificationDecision.apply(.dismiss, id: "4", settled: [:], surfaces: notchOnly)
        #expect(cleared.effect?.openSource == false)
        #expect(cleared.effect?.notch.isEmpty == true)
        let again = NotificationDecision.apply(.accept, id: "4", settled: cleared.settled, surfaces: notchOnly)
        #expect(again.effect == nil)
        #expect(again.settled["4"] == .dismiss)
    }

    @Test func aBlankOrAbsentNotificationIsUnchanged() {
        let blank = NotificationDecision.apply(.accept, id: "  ", settled: [:], surfaces: both)
        #expect(blank.effect == nil)
        #expect(blank.settled.isEmpty)

        let absent = NotificationDecision.apply(.dismiss, id: "missing", settled: ["7": .accept], surfaces: both)
        #expect(absent.effect == nil)
        #expect(absent.settled == ["7": .accept])
    }

    @Test func differentNotificationsSettleIndependently() {
        let first = NotificationDecision.apply(.accept, id: "7", settled: [:], surfaces: both)
        guard let afterAccept = first.effect else {
            Issue.record("accept did not settle")
            return
        }
        let second = NotificationDecision.apply(
            .dismiss,
            id: "8",
            settled: first.settled,
            surfaces: .init(notch: afterAccept.notch, page: afterAccept.page)
        )
        #expect(second.effect?.id == "8")
        #expect(second.effect?.openSource == false)
        #expect(second.effect?.notch.isEmpty == true)
        #expect(second.effect?.page == Set(["9"]))
        #expect(second.settled["7"] == .accept)
        #expect(second.settled["8"] == .dismiss)
    }

    @Test func applySatisfiesSetAlgebraAndSingleSettlementProperties() {
        let universe = ["1", "2", "3"]
        func subsets(of items: [String]) -> [Set<String>] {
            var out: [Set<String>] = [[]]
            for item in items {
                out.append(contentsOf: out.map { $0.union([item]) })
            }
            return out
        }

        let allSubsets = subsets(of: universe)
        let candidateIDs = ["", "  \t\n", "1", " 2 ", "3", "missing"]
        let kinds: [NotificationDecision.Kind] = [.accept, .dismiss]
        let existingLedgers: [[String: NotificationDecision.Kind]] = [
            [:],
            ["1": .accept],
            ["2": .dismiss],
            ["1": .accept, "3": .dismiss],
        ]

        for notch in allSubsets {
            for page in allSubsets {
                let surfaces = NotificationDecision.Surfaces(notch: notch, page: page)
                for settled in existingLedgers {
                    for rawID in candidateIDs {
                        let trimmed = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
                        for kind in kinds {
                            let res = NotificationDecision.apply(kind, id: rawID, settled: settled, surfaces: surfaces)
                            // Monotonicity: prior settled entries are never removed or mutated.
                            for (k, v) in settled {
                                #expect(res.settled[k] == v)
                            }
                            let shouldSettle = !trimmed.isEmpty && settled[trimmed] == nil
                                && (notch.contains(trimmed) || page.contains(trimmed))
                            if shouldSettle {
                                guard let effect = res.effect else {
                                    Issue.record("expected settlement effect for \(trimmed)")
                                    continue
                                }
                                #expect(effect.kind == kind)
                                #expect(effect.id == trimmed)
                                #expect(effect.openSource == (kind == .accept))
                                #expect(effect.notch == notch.subtracting([trimmed]))
                                #expect(effect.page == page.subtracting([trimmed]))
                                #expect(res.settled[trimmed] == kind)
                                #expect(res.settled.count == settled.count + 1)

                                // Single-settlement idempotence: neither kind can re-trigger once settled.
                                for againKind in kinds {
                                    let replay = NotificationDecision.apply(againKind, id: rawID, settled: res.settled, surfaces: surfaces)
                                    #expect(replay.effect == nil)
                                    #expect(replay.settled == res.settled)
                                }
                            } else {
                                #expect(res.effect == nil)
                                #expect(res.settled == settled)
                            }
                        }
                    }
                }
            }
        }
    }
}
