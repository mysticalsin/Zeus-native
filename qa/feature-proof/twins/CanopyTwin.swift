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

func runCanopy() -> [CaseReport] {
    var cases: [CaseReport] = []

    let admitted = CanopySlot.offer(show(.connected), over: .none)
    record(
        &cases, "canopy.connect-over-clear",
        admitted.shown && admitted.duration == 4 && admitted.queued == 0
            && admitted.occupant == .earbuds(id: "bud-1", name: "Quiet", connected: true),
        "shown 4s queued 0"
    )

    var protectedOK = EarbudsProtectedCue.allCases.count == 9
    for cue in EarbudsProtectedCue.allCases {
        let decision = CanopySlot.offer(show(.connected), over: .protected(cue))
        if decision.shown || decision.queued != 0 || decision.occupant != .protected(cue) {
            protectedOK = false
        }
    }
    record(&cases, "canopy.connect-refused-over-protected", protectedOK, "9 protected cues dropped")

    let connected = CanopySlot.offer(show(.connected), over: .none)
    let levels = CanopySlot.offer(show(.levels), over: connected.occupant)
    let gone = CanopySlot.offer(show(.disconnected), over: levels.occupant)
    let after = CanopySlot.offer(show(.levels), over: gone.occupant)
    let journeyOK = levels.shown && levels.duration == 4 && gone.shown && gone.duration == 3
        && gone.occupant == .earbuds(id: "bud-1", name: "Quiet", connected: false)
        && after.shown == false && after.queued == 0 && after.occupant == gone.occupant
    record(&cases, "canopy.levels-then-disconnect-blocks-levels", journeyOK, "shown shown shown refused queued 0")

    let other = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Quiet", connected: true)
    let jumped = CanopySlot.offer(show(.levels, id: "bud-2"), over: other)
    record(
        &cases, "canopy.levels-same-id-only",
        jumped.shown == false && jumped.occupant == other,
        "other id refused"
    )

    let blank = CanopySlot.offer(show(.connected, id: " \n"), over: .none)
    record(&cases, "canopy.blank-id-refused", blank.shown == false && blank.occupant == .none, "blank dropped")

    let kept = CanopySlot.offer(show(.connected, id: "\u{200B}bud-1"), over: .none)
    record(
        &cases, "canopy.zero-width-id-kept",
        kept.shown && kept.occupant == .earbuds(id: "\u{200B}bud-1", name: "Quiet", connected: true),
        "zero-width id kept"
    )

    let cue = EarbudsCue(id: EarbudsID("bud-1"), name: "Quiet", event: .connected, levels: [.left: .fresh(80)])
    let mapped = CanopySlot.show(from: cue)
    let mappedDecision = CanopySlot.offer(mapped, over: .earbuds(id: "bud-1", name: "Quiet", connected: true))
    let described = String(describing: mapped)
    record(
        &cases, "canopy.presence-cue-maps-levels",
        mapped.kind == .levels && mapped.id == "bud-1" && mappedDecision.shown && mappedDecision.queued == 0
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
