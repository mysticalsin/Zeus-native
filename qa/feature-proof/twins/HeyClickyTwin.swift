import Foundation

/// Linux twin of the HeyClicky (pointing) hold. It feeds production `PointingKeyGesture` and
/// `PointingSession`. Keys, the pointer, capture, and the overlay are not this process.

struct CaseReport {
    var id: String
    var ok: Bool
    var evidence: String
}

func record(_ cases: inout [CaseReport], _ id: String, _ ok: Bool, _ evidence: String) {
    cases.append(CaseReport(id: id, ok: ok, evidence: evidence))
}

let control = ShortcutEvent.flags(keyCode: 59, modifiers: [.control])
let chord = ShortcutEvent.flags(keyCode: 58, modifiers: [.control, .option])

func beganHold(_ gesture: inout PointingKeyGesture, at time: TimeInterval) -> PointingKeyGesture.Output? {
    _ = gesture.feed(control, at: time)
    return gesture.feed(chord, at: time + 0.01)
}

func runHeyClicky() -> [CaseReport] {
    var cases: [CaseReport] = []

    var gesture = PointingKeyGesture()
    var session = PointingSession()
    let began = beganHold(&gesture, at: 0)
    let down = session.send(.keyDown)
    record(
        &cases, "heyclicky.hold-begins-listening",
        began == .began && gesture.isActive && session.state == .listening
            && down.effects == [.startListening] && session.generation == 1,
        "began listening generation 1"
    )

    let ended = gesture.feed(.flags(keyCode: 58, modifiers: [.control]), at: 1)
    let up = session.send(.keyUp)
    let speaking = session.send(.firstPlaybackStart)
    let done = session.send(.turnCompleted)
    record(
        &cases, "heyclicky.release-processes-then-speaks",
        ended == .ended && up.effects == [.stopListening, .hideInk] && session.generation == 2
            && speaking.to == .speaking && done.to == .idle && session.state == .idle,
        "ended processing speaking idle"
    )

    gesture = PointingKeyGesture()
    session = PointingSession()
    _ = beganHold(&gesture, at: 0)
    _ = session.send(.keyDown)
    let spoiled = gesture.feed(.keyDown(keyCode: 49, modifiers: [.control, .option]), at: 0.5)
    let cancel = session.send(.spoiled)
    record(
        &cases, "heyclicky.spoil-cancels-without-submit",
        spoiled == .cancelled && cancel.to == .cancelled
            && cancel.effects == [.discardCapture, .hideInk]
            && cancel.effects.contains(.stopListening) == false,
        "cancelled; capture discarded; listening was not finished"
    )

    session = PointingSession()
    _ = session.send(.keyDown)
    let generation = session.generation
    let again = session.send(.keyDown)
    record(
        &cases, "heyclicky.second-keydown-does-not-start-another-generation",
        again.changed == false && session.generation == generation && session.state == .listening,
        "generation stayed 1"
    )

    session = PointingSession()
    _ = session.send(.keyDown)
    let old = session.generation
    _ = session.send(.keyUp)
    _ = session.send(.keyDown)
    let late = session.send(.firstPlaybackStart, generation: old)
    record(
        &cases, "heyclicky.late-generation-dropped",
        late.changed == false && session.state == .listening && session.generation == 3,
        "old token dropped"
    )

    session = PointingSession()
    _ = session.send(.keyDown)
    _ = session.send(.keyUp)
    _ = session.send(.firstPlaybackStart)
    let interrupt = session.send(.escape)
    record(
        &cases, "heyclicky.escape-interrupts-speech",
        interrupt.to == .interrupted && interrupt.effects == [.stopOutput],
        "interrupted; output stopped"
    )

    session = PointingSession()
    _ = session.send(.keyDown)
    let timed = session.send(.holdTimedOut)
    record(
        &cases, "heyclicky.hold-timeout-finishes-listening",
        timed.to == .processing && timed.effects == [.stopListening, .hideInk],
        "timeout finishes listening"
    )

    session = PointingSession()
    _ = session.send(.keyDown)
    _ = session.send(.keyUp)
    _ = session.send(.firstPlaybackStart)
    let barge = session.send(.keyDown)
    record(
        &cases, "heyclicky.barge-in-stops-output",
        barge.to == .listening && barge.effects == [.stopOutput, .startListening],
        "stop output then listen"
    )
    return cases
}

@main
struct HeyClickyTwinMain {
    static func main() throws {
        let cases = runHeyClicky()
        let ok = cases.allSatisfy(\.ok)
        let payload: [String: Any] = [
            "surface": "heyclicky",
            "ok": ok,
            "cases": cases.map { ["id": $0.id, "ok": $0.ok, "evidence": $0.evidence] },
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        FileHandle.standardOutput.write(data)
        if !ok { exit(1) }
    }
}
