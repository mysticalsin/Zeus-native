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
    let clearWords = CanopySlot.dropReadout(show(.connected, name: "Secret Buds"), over: .none, note: "Secret Buds")
    let emptyWords = CanopySlot.dropReadout(show(.levels, name: "Secret Buds"), over: .none)
    let elsewhereWords = CanopySlot.dropReadout(show(.levels, name: "Secret Buds"), over: .other, note: "\u{200B}")
    record(
        &cases, "canopy.connect-over-clear",
        admitted == direct && admitted.shown && admitted.duration == 4 && admitted.queued == 0
            && admitted.occupant == .earbuds(id: "bud-1", name: "Quiet", connected: true)
            && clear.occupant == admitted.occupant
            && clearWords == "" && !clearWords.contains("Secret")
            && emptyWords == "Empty" && !emptyWords.contains("Secret")
            && elsewhereWords == "Elsewhere \u{200B}",
        "shown 4s queued 0"
    )

    var protectedGate = CanopyNotchOffer()
    var protectedOK = EarbudsProtectedCue.allCases.count == 9
    for cue in EarbudsProtectedCue.allCases {
        let decision = protectedGate.offer(show(.connected), visible: .protected(cue))
        let directDecision = CanopySlot.offer(show(.connected), over: .protected(cue))
        let held = CanopySlot.dropReadout(show(.connected, name: "Secret Buds"), over: .protected(cue), note: "Secret Buds")
        let blankHeld = CanopySlot.dropReadout(show(.connected, id: " ", name: "Secret Buds"), over: .protected(cue))
        if decision != directDecision || decision.shown || decision.queued != 0
            || decision.occupant != .protected(cue) || protectedGate.occupant != .none
            || held != "" || held.contains("Secret") || blankHeld != "Blank" {
            protectedOK = false
        }
    }
    record(&cases, "canopy.connect-refused-over-protected", protectedOK, "9 protected cues dropped")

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
        && after.shown == false && after.queued == 0 && after.occupant == gone.occupant
        && CanopySlot.dropReadout(show(.levels, name: "Secret Buds"), over: gone.occupant) == "Disconnected"
        && CanopySlot.dropReadout(show(.levels, name: "Secret Buds"), over: directConnected.occupant) == ""
    record(&cases, "canopy.levels-then-disconnect-blocks-levels", journeyOK, "shown shown shown refused queued 0")

    var same = CanopyNotchOffer()
    _ = same.offer(show(.connected), visible: .none)
    let other = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Quiet", connected: true)
    let jumped = same.offer(show(.levels, id: "bud-2"), visible: notchEarbuds)
    let directJumped = CanopySlot.offer(show(.levels, id: "bud-2"), over: other)
    record(
        &cases, "canopy.levels-same-id-only",
        jumped == directJumped && jumped.shown == false && jumped.occupant == other && same.occupant == other
            && CanopySlot.dropReadout(show(.levels, id: "bud-2", name: "Secret Buds"), over: other) == "Other device",
        "other id refused"
    )

    var blankGate = CanopyNotchOffer()
    let blank = blankGate.offer(show(.connected, id: " \n"), visible: .none)
    record(
        &cases, "canopy.blank-id-refused",
        blank.shown == false && blank.occupant == .none && blankGate.occupant == .none
            && CanopySlot.dropReadout(show(.connected, id: " \n", name: "Secret Buds"), over: .none, note: "\u{3000}") == "Blank \u{3000}",
        "blank dropped"
    )

    var empty = CanopyNotchOffer()
    let placeholder = EarbudsCueOccupant.earbuds(id: "shown", name: "", connected: true)
    let emptyCurrent = CanopyNotchOffer.slot(visible: placeholder, remembered: .none)
    let adopted = empty.offer(show(.levels, id: "shown"), visible: placeholder)
    let occupantAfterRefuse = empty.occupant
    let directAdopted = CanopySlot.offer(show(.levels, id: "shown"), over: emptyCurrent)
    let blankRemembered = EarbudsCueOccupant.earbuds(id: " \n\u{3000}", name: "Quiet", connected: true)
    let blankSession = CanopyNotchOffer.slot(visible: placeholder, remembered: blankRemembered)
    let admittedConnect = empty.offer(show(.connected), visible: .none)
    let directAdmitted = CanopySlot.offer(show(.connected), over: .none)
    let returned = empty.offer(show(.levels), visible: .none)
    let directReturned = CanopySlot.offer(show(.levels), over: directAdmitted.occupant)
    let jumpedId = empty.offer(show(.levels, id: "bud-2"), visible: .none)
    let directJumpedId = CanopySlot.offer(show(.levels, id: "bud-2"), over: directReturned.occupant)
    let blankAfter = empty.offer(show(.levels, id: " \t"), visible: .none)
    let directBlankAfter = CanopySlot.offer(show(.levels, id: " \t"), over: directReturned.occupant)
    let emptyOK = emptyCurrent == .none && blankSession == .none
        && adopted == directAdopted && adopted.shown == false && adopted.queued == 0
        && adopted.occupant == .none && occupantAfterRefuse == .none
        && admittedConnect == directAdmitted && admittedConnect.shown
        && returned == directReturned && returned.shown && returned.duration == 4 && returned.queued == 0
        && returned.occupant == EarbudsCueOccupant.earbuds(id: "bud-1", name: "Quiet", connected: true)
        && jumpedId == directJumpedId && jumpedId.shown == false && jumpedId.occupant == returned.occupant
        && blankAfter == directBlankAfter && blankAfter.shown == false && blankAfter.queued == 0
        && empty.occupant == returned.occupant
    record(
        &cases, "canopy.empty-session-keeps-levels",
        emptyOK,
        "empty refused; clear notch kept the device"
    )

    var keptGate = CanopyNotchOffer()
    let kept = keptGate.offer(show(.connected, id: "\u{200B}bud-1"), visible: .none)
    record(
        &cases, "canopy.zero-width-id-kept",
        kept.shown && kept.occupant == .earbuds(id: "\u{200B}bud-1", name: "Quiet", connected: true)
            && keptGate.occupant == kept.occupant
            && CanopySlot.dropReadout(show(.connected, id: "\u{200B}bud-1", name: "Secret Buds"), over: .none) == "",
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
            && mappedDecision.shown && mappedDecision.queued == 0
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
