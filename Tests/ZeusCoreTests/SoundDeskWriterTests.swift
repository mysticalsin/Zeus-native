import Testing
@testable import ZeusCore

@Suite("Sound desk writer")
struct SoundDeskWriterTests {
    private let music = SoundDesk.AppFact(id: "com.apple.Music", name: "Music", playing: true)
    private let speakers = SoundDesk.RouteFact(uid: "speakers", name: "MacBook Speakers", isDefault: true)

    private final class DeskPort: SoundDeskPort {
        var accept = true
        var microphone = SoundDesk.MicFacts(hardware: .live, gainAdjustable: true, gain: 0.8)
        var calls: [SoundDesk.Effect] = []
        var reads = 0

        func perform(_ effect: SoundDesk.Effect) -> SoundDeskPortAnswer {
            calls.append(effect)
            return SoundDeskPortAnswer(accepted: accept)
        }

        func readMicrophone() -> SoundDesk.MicFacts {
            reads += 1
            return microphone
        }
    }

    private func liveMic() -> SoundDesk.State {
        let facts = SoundDesk.MicFacts(hardware: .live, gainAdjustable: true, gain: 0.8)
        return SoundDesk.reduce(SoundDesk.State.closed(), .mic(facts)).0
    }

    private func openDesk(_ apps: [SoundDesk.AppFact]) -> SoundDesk.State {
        var state = SoundDesk.State.closed()
        state = SoundDesk.reduce(state, .apps(apps)).0
        state = SoundDesk.reduce(state, .routes([speakers])).0
        return SoundDesk.reduce(state, .opened).0
    }

    @Test func aSuccessfulMuteWriteStillWaitsUntilTheSwitchReadsMuted() {
        let port = DeskPort()
        let waiting = SoundDeskSession.step(liveMic(), .requestMicMute, port: port)
        #expect(waiting.1.accepted.contains(.writeInputMute(true)))
        #expect(port.reads == 1)
        #expect(waiting.0.micWord == .waiting)
        port.microphone = SoundDesk.MicFacts(hardware: .muted, gainAdjustable: true, gain: 0)
        let confirmed = SoundDeskSession.step(waiting.0, .requestMicMute, port: port)
        #expect(confirmed.0.micWord == .muted)
        #expect(port.reads == 2)
    }

    @Test func zeroGainDoesNotConfirmAMute() {
        let port = DeskPort()
        port.microphone = SoundDesk.MicFacts(hardware: .live, gainAdjustable: true, gain: 0)
        let stepped = SoundDeskSession.step(liveMic(), .requestMicMute, port: port)
        #expect(stepped.1.accepted.contains(.writeInputGain(0)))
        #expect(stepped.0.micWord == .waiting)
        #expect(stepped.0.mic.gain == 0)
    }

    @Test func aQuietGainWithNoSwitchStaysUnconfirmed() {
        let port = DeskPort()
        let facts = SoundDesk.MicFacts(hardware: .noSwitch, gainAdjustable: false, gain: nil)
        let state = SoundDesk.reduce(SoundDesk.State.closed(), .mic(facts)).0
        let stepped = SoundDeskSession.step(state, .requestMicMute, port: port)
        #expect(port.calls.isEmpty)
        #expect(port.reads == 0)
        #expect(stepped.0.micWord == .unconfirmed)
        #expect(stepped.1.microphone == nil)
    }

    @Test func aRefusedLevelStaysARequest() {
        let port = DeskPort()
        port.accept = false
        let state = openDesk([music])
        let stepped = SoundDeskSession.step(state, .setVolume(id: music.id, unit: 1.5), port: port)
        #expect(stepped.0.lanes[0].volume == 1.5)
        #expect(stepped.1.accepted.isEmpty)
        #expect(stepped.1.refused == [.applyGain(id: music.id, unit: 1.5)])
        #expect(SoundDeskWriter.deviceNote(for: stepped.1) == SoundDeskWriter.levelNotApplied)
        #expect(stepped.1.microphone == nil)
        let route = SoundDeskSession.step(stepped.0, .chooseOutput(id: music.id, uid: speakers.uid), port: port)
        #expect(route.0.lanes[0].outputUID == speakers.uid)
        #expect(SoundDeskWriter.deviceNote(for: route.1) == SoundDeskWriter.routeNotApplied)
    }

    @Test func notchRowsUseTheReadoutWords() {
        var state = openDesk([music])
        state = SoundDesk.reduce(state, .setVolume(id: music.id, unit: 1.5)).0
        state = SoundDesk.reduce(state, .toggleMute(id: music.id)).0
        let readout = SoundDeskReadout.make(state)
        let notch = SoundDeskNotch.make(state)
        let row = readout.rows.first { $0.id == "app:\(music.id)" }
        #expect(notch.visible)
        #expect(notch.title == readout.title)
        #expect(notch.lanes.count == 1)
        #expect(notch.lanes[0].title == row?.title)
        #expect(notch.lanes[0].value == row?.value)
        #expect(notch.lanes[0].accessibilityLabel == row?.accessibilityLabel)
        #expect(notch.microphone == readout.rows.first { $0.id == "microphone" })
        #expect(notch.warning == nil)
        let emptyState = openDesk([])
        let empty = SoundDeskNotch.make(emptyState)
        #expect(empty.lanes.isEmpty)
        #expect(empty.empty == SoundDeskReadout.make(emptyState).rows.first { $0.id == "apps" })
        #expect(SoundDeskRows.event(for: .toggleMute(id: music.id)) == .toggleMute(id: music.id))
        #expect(SoundDeskRows.event(for: .requestMicLive) == .requestMicLive)
    }

    @Test func aClosedSectionDrawsNoRows() {
        let notch = SoundDeskNotch.make(.closed())
        #expect(!notch.visible)
        #expect(notch.lanes.isEmpty)
        #expect(notch.microphone == nil)
        #expect(notch.empty == nil)
        #expect(notch.warning == nil)
    }
}
