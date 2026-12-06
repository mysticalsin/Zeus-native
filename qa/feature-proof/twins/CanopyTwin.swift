import Foundation

/// Linux twin of the Canopy notch slot. It runs the production `CanopySlot` and prints one JSON object.
/// A failed case stays in the document and the process exits 1. This file does not draw, capture, or open Bluetooth.

struct CaseReport {
    var id: String
    var ok: Bool
    var evidence: String
}

func record(_ cases: inout [CaseReport], _ id: String, _ ok: Bool, _ evidence: String) {
    cases.append(CaseReport(id: id, ok: ok, evidence: evidence))
}

func show(_ kind: EarbudsCueShow.Kind, id: String = "bud-1", name: String = "Quiet") -> EarbudsCueShow {
    EarbudsCueShow(id: id, name: name, kind: kind)
}

/// The notch maps a visible earbud cue to this occupant. The device id lives on the offer.
let notchEarbuds = EarbudsCueOccupant.earbuds(id: "shown", name: "", connected: true)

func runCanopy() -> [CaseReport] {
    var cases: [CaseReport] = []

    var clear = CanopyNotchOffer()
    let admitted = clear.offer(show(.connected), visible: .none)
    let direct = CanopySlot.offer(show(.connected), over: .none)
    let namedNote = CanopySlot.dropReadout(show(.connected), over: .none, note: "Quiet")
    record(
        &cases, "canopy.connect-over-clear",
        admitted == direct && admitted.shown && admitted.duration == 4 && admitted.queued == 0
            && admitted.reason == "" && namedNote == ""
            && admitted.occupant == .earbuds(id: "bud-1", name: "Quiet", connected: true)
            && clear.occupant == admitted.occupant,
        "shown 4s queued 0 quiet"
    )

    var protectedGate = CanopyNotchOffer()
    var protectedOK = EarbudsProtectedCue.allCases.count == 9
    for cue in EarbudsProtectedCue.allCases {
        let decision = protectedGate.offer(show(.connected), visible: .protected(cue))
        let directDecision = CanopySlot.offer(show(.connected), over: .protected(cue))
        let levels = CanopySlot.offer(show(.levels), over: .protected(cue))
        let blankLevels = CanopySlot.offer(show(.levels, id: " \n"), over: .protected(cue))
        let hold = CanopyHoldReadout.title(over: .protected(cue)) ?? ""
        if decision != directDecision || decision.shown || decision.queued != 0 || decision.reason != ""
            || decision.occupant != .protected(cue) || protectedGate.occupant != .none
            || hold.isEmpty || levels.shown || levels.reason != hold
            || blankLevels.shown || blankLevels.reason != "Blank"
            || levels.reason.contains("Quiet") || blankLevels.reason.contains("Quiet") {
            protectedOK = false
        }
    }
    record(&cases, "canopy.connect-refused-over-protected", protectedOK, "9 protected cues dropped; levels named; blank says Blank")

    var journey = CanopyNotchOffer()
    let connected = journey.offer(show(.connected), visible: .none)
    let levels = journey.offer(show(.levels), visible: notchEarbuds)
    let gone = journey.offer(show(.disconnected), visible: notchEarbuds)
    let after = journey.offer(show(.levels), visible: notchEarbuds)
    let directConnected = CanopySlot.offer(show(.connected), over: .none)
    let directLevels = CanopySlot.offer(show(.levels), over: directConnected.occupant)
    let directGone = CanopySlot.offer(show(.disconnected), over: directLevels.occupant)
    let directAfter = CanopySlot.offer(show(.levels), over: directGone.occupant)
    let journeyOK = connected == directConnected && levels == directLevels && gone == directGone
        && after == directAfter && levels.shown && levels.duration == 4 && gone.shown && gone.duration == 3
        && gone.occupant == .earbuds(id: "bud-1", name: "Quiet", connected: false)
        && after.shown == false && after.queued == 0 && after.reason == "Disconnected"
        && after.occupant == gone.occupant && levels.reason == "" && gone.reason == ""
        && CanopySlot.dropReadout(show(.levels), over: directGone.occupant, note: "\u{200B}") == "Disconnected \u{200B}"
    record(&cases, "canopy.levels-then-disconnect-blocks-levels", journeyOK, "shown shown shown Disconnected queued 0")

    var same = CanopyNotchOffer()
    _ = same.offer(show(.connected), visible: .none)
    let other = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Quiet", connected: true)
    let jumped = same.offer(show(.levels, id: "bud-2"), visible: notchEarbuds)
    let directJumped = CanopySlot.offer(show(.levels, id: "bud-2"), over: other)
    record(
        &cases, "canopy.levels-same-id-only",
        jumped == directJumped && jumped.shown == false && jumped.reason == "Different"
            && jumped.reason.contains("Quiet") == false && jumped.occupant == other && same.occupant == other
            && CanopySlot.dropReadout(show(.levels, id: "bud-2"), over: other, note: "\u{3000}") == "Different \u{3000}",
        "other id says Different"
    )

    var blankGate = CanopyNotchOffer()
    let blank = blankGate.offer(show(.connected, id: " \n"), visible: .none)
    let connectedBlank = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Quiet", connected: true)
    let blankLevels = blankGate.offer(show(.levels, id: " \n\u{3000}"), visible: connectedBlank)
    let directBlankLevels = CanopySlot.offer(show(.levels, id: " \n\u{3000}"), over: connectedBlank)
    record(
        &cases, "canopy.blank-id-refused",
        blank.shown == false && blank.queued == 0 && blank.reason == "Blank"
            && blank.reason.contains("Quiet") == false
            && blank.occupant == .none && blankGate.occupant == .none
            && blankLevels == directBlankLevels && blankLevels.shown == false && blankLevels.queued == 0
            && blankLevels.reason == "Blank" && blankLevels.occupant == connectedBlank
            && CanopySlot.dropReadout(show(.connected, id: " \n"), over: .none, note: "\u{200B}") == "Blank \u{200B}",
        "blank connect and levels say Blank"
    )

    var keptGate = CanopyNotchOffer()
    let kept = keptGate.offer(show(.connected, id: "\u{200B}bud-1"), visible: .none)
    record(
        &cases, "canopy.zero-width-id-kept",
        kept.shown && kept.reason == ""
            && kept.occupant == .earbuds(id: "\u{200B}bud-1", name: "Quiet", connected: true)
            && keptGate.occupant == kept.occupant,
        "zero-width id kept"
    )

    let cue = EarbudsCue(id: EarbudsID("bud-1"), name: "Quiet", event: .connected, levels: [.left: .fresh(80)])
    let mapped = CanopySlot.show(from: cue)
    var mappedGate = CanopyNotchOffer()
    _ = mappedGate.offer(show(.connected), visible: .none)
    let mappedDecision = mappedGate.offer(mapped, visible: notchEarbuds)
    let directMapped = CanopySlot.offer(mapped, over: .earbuds(id: "bud-1", name: "Quiet", connected: true))
    let described = String(describing: mapped)
    record(
        &cases, "canopy.presence-cue-maps-levels",
        mapped.kind == .levels && mapped.id == "bud-1" && mappedDecision == directMapped
            && mappedDecision.shown && mappedDecision.reason == "" && mappedDecision.queued == 0
            && described == "earbuds" && described.contains("Quiet") == false,
        "levels update; description omits the name"
    )
    return cases
}

@main
struct CanopyTwinMain {
    static func main() throws {
        let cases = runCanopy()
        let ok = cases.allSatisfy(\.ok)
        let payload: [String: Any] = [
            "surface": "canopy",
            "ok": ok,
            "cases": cases.map { ["id": $0.id, "ok": $0.ok, "evidence": $0.evidence] },
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        FileHandle.standardOutput.write(data)
        if !ok { exit(1) }
    }
}
