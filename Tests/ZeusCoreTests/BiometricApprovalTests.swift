import Foundation
import Testing
@testable import ZeusCore

@Suite("Biometric approval")
struct BiometricApprovalTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func anOffSwitchApprovesWithoutAPrompt() {
        var gate = BiometricApprovalGate()
        let step = gate.userChose(.allow, approvalID: "card", enabled: false, sensor: .touchID, now: now)
        #expect(step == .clearBoth(.allow))
        #expect(gate.askingID == nil)
        #expect(gate.audit.last?.result == "allowed")
        #expect(gate.audit.last?.method == BiometricMethod.none)
    }

    @Test func aMatchClearsTheCardAndTheTerminalChoice() {
        var gate = BiometricApprovalGate()
        let asked = gate.userChose(.allow, approvalID: "card", enabled: true, sensor: .touchID, now: now)
        #expect(asked == .prompt("Confirm with Touch ID or Apple Watch."))
        let step = gate.receive(.matched(.touchID), approvalID: "card", now: now)
        #expect(step == .clearBoth(.allow))
        #expect(gate.spent.contains("card"))
        #expect(gate.audit.last?.method == .localAuthentication)
        #expect(gate.audit.last?.result == "allowed")
    }

    @Test func anAppleWatchMatchClearsWithoutBuiltInTouchID() {
        var gate = BiometricApprovalGate()
        let asked = gate.userChose(.allow, approvalID: "watch-card", enabled: true, sensor: .appleWatch, now: now)
        #expect(asked == .prompt("Confirm with Apple Watch."))
        let step = gate.receive(.matched(.appleWatch), approvalID: "watch-card", now: now)
        #expect(step == .clearBoth(.allow))
        #expect(gate.spent.contains("watch-card"))
        #expect(gate.audit.last?.method == .localAuthentication)
        #expect(gate.audit.last?.result == "allowed")
    }

    @Test func aMissLeavesTheCardAndTheTerminalChoice() {
        var gate = BiometricApprovalGate()
        _ = gate.userChose(.allow, approvalID: "card", enabled: true, sensor: .touchID, now: now)
        let missed = gate.receive(.failed(.touchID), approvalID: "card", now: now)
        #expect(missed == .hold(BiometricApprovalCopy.refused))
        let cancelled = begin(&gate, "card")
        let backedOut = gate.receive(.cancelled(.touchID), approvalID: "card", now: now)
        #expect(cancelled)
        #expect(backedOut == .hold(BiometricApprovalCopy.cancelled))
        #expect(gate.failures == 1)
        #expect(gate.locked == false)
    }

    @Test func fiveFailuresLockTheSession() {
        var gate = BiometricApprovalGate()
        for index in 1...4 {
            #expect(begin(&gate, "card"))
            let step = gate.receive(.failed(.touchID), approvalID: "card", now: now)
            #expect(step == .hold(BiometricApprovalCopy.refused))
            #expect(gate.failures == index)
            #expect(gate.locked == false)
        }
        #expect(begin(&gate, "card"))
        let locked = gate.receive(.failed(.opticID), approvalID: "card", now: now)
        #expect(locked == .hold(BiometricApprovalCopy.locked))
        #expect(gate.locked)
        let later = gate.userChose(.allow, approvalID: "next", enabled: true, sensor: .touchID, now: now)
        #expect(later == .hold(BiometricApprovalCopy.locked))
        let matched = gate.receive(.matched(.touchID), approvalID: "next", now: now)
        #expect(matched == .hold(BiometricApprovalCopy.locked))
        #expect(gate.audit.allSatisfy { $0.result != "allowed" || $0.approvalID == "never" })
    }

    @Test func theSwitchDoesNotClearTheLock() {
        var gate = BiometricApprovalGate()
        _ = gate.userChose(.allow, approvalID: "card", enabled: true, sensor: .touchID, now: now)
        _ = gate.receive(.systemLockout(.touchID), approvalID: "card", now: now)
        #expect(gate.locked)
        #expect(gate.failures == 0)
        gate.setEnabled(false)
        gate.setEnabled(true)
        #expect(gate.locked)
        let again = gate.userChose(.allow, approvalID: "card", enabled: true, sensor: .touchID, now: now)
        #expect(again == .hold(BiometricApprovalCopy.locked))
        let denied = gate.userChose(.deny, approvalID: "card", enabled: true, sensor: .touchID, now: now)
        #expect(denied == .clearBoth(.deny))
    }

    @Test func aTimeoutAllowIsNotAMatch() {
        var gate = BiometricApprovalGate()
        _ = gate.userChose(.allow, approvalID: "card", enabled: true, sensor: .touchID, now: now)
        let timed = gate.deadline(.allow, approvalID: "card", enabled: true, now: now)
        #expect(timed == .clearBoth(.deny))
        #expect(gate.askingID == nil)
        #expect(gate.audit.last?.result == "refused")
        var open = BiometricApprovalGate()
        let plain = open.deadline(.allow, approvalID: "card", enabled: false, now: now)
        #expect(plain == .clearBoth(.allow))
        let denied = open.deadline(.deny, approvalID: "other", enabled: true, now: now)
        #expect(denied == .clearBoth(.deny))
    }

    @Test func aCameraOrReportedFaceIDCannotApprove() {
        var gate = BiometricApprovalGate()
        let reported = gate.userChose(.allow, approvalID: "card", enabled: true, sensor: .faceIDReported, now: now)
        #expect(reported == .hold(BiometricApprovalCopy.cameraRefused))
        #expect(gate.askingID == nil)
        #expect(begin(&gate, "card"))
        let camera = gate.receive(.camera, approvalID: "card", now: now)
        #expect(camera == .hold(BiometricApprovalCopy.cameraRefused))
        #expect(begin(&gate, "card"))
        let matchedFace = gate.receive(.matched(.faceIDReported), approvalID: "card", now: now)
        #expect(matchedFace == .hold(BiometricApprovalCopy.cameraRefused))
        #expect(gate.audit.allSatisfy { $0.result != "allowed" })
        let card = BiometricApprovalCard.make(isOn: true, sensor: .faceIDReported, locked: false, asking: false)
        #expect(card.statusWord == "Unavailable")
        #expect(card.statusWord != "Face ID")
        #expect(card.explanation == "macOS has no Face ID. Zeus cannot unlock the login screen.")
        #expect(card.detail.contains("Face ID") == false)
    }

    @Test func theAuditLineKeepsNoSecret() {
        var gate = BiometricApprovalGate()
        _ = gate.userChose(.allow, approvalID: "card", enabled: true, sensor: .opticID, now: now)
        _ = gate.receive(.matched(.opticID), approvalID: "card", now: now)
        let line = gate.audit.last
        #expect(line?.text == "1700000000 card allowed localAuthentication")
        let text = gate.audit.map(\.text).joined(separator: "\n")
        #expect(text.contains("password") == false)
        #expect(text.contains("template") == false)
        #expect(text.contains("embedding") == false)
        #expect(text.contains("image") == false)
        #expect(BiometricApproval.importMayEnable == false)
    }

    @Test func aSecondMatchCannotApproveAgain() {
        var gate = BiometricApprovalGate()
        #expect(begin(&gate, "card"))
        #expect(gate.receive(.matched(.touchID), approvalID: "card", now: now) == .clearBoth(.allow))
        let replay = gate.receive(.matched(.touchID), approvalID: "card", now: now)
        #expect(replay == .hold(BiometricApprovalCopy.refused))
        let again = gate.userChose(.allow, approvalID: "card", enabled: true, sensor: .touchID, now: now)
        #expect(again == .hold(BiometricApprovalCopy.alreadyUsed))
        #expect(begin(&gate, "other"))
        #expect(gate.receive(.matched(.touchID), approvalID: "other", now: now) == .clearBoth(.allow))
    }

    @Test func theStatusWordStaysInPlace() {
        let off = BiometricApprovalCard.make(isOn: false, sensor: .touchID, locked: false, asking: false)
        let ready = BiometricApprovalCard.make(isOn: true, sensor: .touchID, locked: false, asking: false)
        let asking = BiometricApprovalCard.make(isOn: true, sensor: .touchID, locked: false, asking: true)
        let locked = BiometricApprovalCard.make(isOn: true, sensor: .touchID, locked: true, asking: true)
        let optic = BiometricApprovalCard.make(isOn: true, sensor: .opticID, locked: false, asking: false)
        let watch = BiometricApprovalCard.make(isOn: true, sensor: .appleWatch, locked: false, asking: false)
        let missing = BiometricApprovalCard.make(isOn: true, sensor: .none, locked: false, asking: false)
        #expect(off.statusWord == "Off")
        #expect(ready.statusWord == "Touch ID")
        #expect(asking.statusWord == "Asking")
        #expect(locked.statusWord == "Locked")
        #expect(optic.statusWord == "Optic ID")
        #expect(watch.statusWord == "Apple Watch")
        #expect(missing.statusWord == "Unavailable")
        #expect(off.statusStaysPut && ready.statusStaysPut && asking.statusStaysPut)
        #expect(locked.statusStaysPut && optic.statusStaysPut && watch.statusStaysPut && missing.statusStaysPut)
    }

    @Test func anImportedFileCannotTurnTheSwitchOn() {
        #expect(BiometricApproval.settingID == "privacy.biometricApproval")
        #expect(BiometricApproval.importMayEnable == false)
        #expect(BiometricApproval.failureLimit == 5)
        var gate = BiometricApprovalGate()
        let missing = gate.userChose(.allow, approvalID: "card", enabled: true, sensor: .none, now: now)
        #expect(missing == .hold(BiometricApprovalCopy.unavailable))
        let peer = gate.userChose(.ask, approvalID: "card", enabled: true, sensor: .touchID, now: now)
        #expect(peer == .clearBoth(.ask))
    }

    private func begin(_ gate: inout BiometricApprovalGate, _ id: String) -> Bool {
        gate.userChose(.allow, approvalID: id, enabled: true, sensor: .touchID, now: now) == .prompt("Confirm with Touch ID or Apple Watch.")
    }

    @Test func exhaustiveStateSpaceMaintainsAllSecurityInvariantsAcrossTwoCards() {
        struct StateKey: Hashable {
            let failures: Int
            let locked: Bool
            let askingID: String?
            let spentA: Bool
            let spentB: Bool
        }
        func key(of gate: BiometricApprovalGate) -> StateKey {
            StateKey(
                failures: gate.failures,
                locked: gate.locked,
                askingID: gate.askingID,
                spentA: gate.spent.contains("a"),
                spentB: gate.spent.contains("b")
            )
        }

        let ids = ["a", "b"]
        let verdicts: [BiometricVerdict] = [.allow, .deny, .ask]
        let sensors: [BiometricSensor] = [.touchID, .none, .faceIDReported]
        let readings: [BiometricReading] = [
            .matched(.touchID),
            .matched(.faceIDReported),
            .matched(.none),
            .failed(.touchID),
            .cancelled(.touchID),
            .unavailable(.touchID),
            .systemLockout(.touchID),
            .camera,
        ]

        var queue: [BiometricApprovalGate] = [BiometricApprovalGate()]
        var visited: Set<StateKey> = [key(of: queue[0])]
        var transitions = 0

        var head = 0
        while head < queue.count {
            let current = queue[head]
            head += 1

            #expect(current.failures < BiometricApproval.failureLimit || current.locked)

            func enqueue(_ next: BiometricApprovalGate) {
                if current.locked { #expect(next.locked, "lockout must be irreversible") }
                #expect(current.spent.isSubset(of: next.spent), "spent set must never shrink")
                let nextKey = key(of: next)
                if visited.insert(nextKey).inserted {
                    queue.append(next)
                }
            }

            for id in ids {
                for verdict in verdicts {
                    for enabled in [false, true] {
                        for sensor in sensors {
                            var next = current
                            let step = next.userChose(verdict, approvalID: id, enabled: enabled, sensor: sensor, now: now)
                            transitions += 1
                            if enabled, verdict == .allow {
                                if current.locked || current.spent.contains(id) || !sensor.isSupported {
                                    #expect(step != .clearBoth(.allow))
                                    if case .prompt = step { Issue.record("unexpected prompt for locked/spent/unsupported") }
                                }
                            }
                            if verdict != .allow, let asking = current.askingID, asking != id {
                                #expect(next.askingID == asking, "other card \(verdict) must not clear active askingID")
                            }
                            enqueue(next)
                        }
                        var nextDeadline = current
                        let dStep = nextDeadline.deadline(verdict, approvalID: id, enabled: enabled, now: now)
                        transitions += 1
                        if enabled, verdict == .allow {
                            #expect(dStep == .clearBoth(.deny), "deadline allow with biometric enabled must deny")
                        }
                        if let asking = current.askingID, asking != id {
                            #expect(nextDeadline.askingID == asking, "other card deadline must not clear active askingID")
                        }
                        enqueue(nextDeadline)
                    }
                }
                for reading in readings {
                    var next = current
                    let step = next.receive(reading, approvalID: id, now: now)
                    transitions += 1
                    let mayApprove = !current.locked && current.askingID == id && reading == .matched(.touchID)
                    if mayApprove {
                        #expect(step == .clearBoth(.allow))
                        #expect(next.spent.contains(id))
                        #expect(next.askingID == nil)
                    } else {
                        #expect(step != .clearBoth(.allow), "unauthorized reading \(reading) approved card \(id)")
                    }
                    enqueue(next)
                }
            }
        }
        #expect(visited.count >= 16)
        #expect(transitions > 500)
    }
}
