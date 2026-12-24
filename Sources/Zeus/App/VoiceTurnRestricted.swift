import Foundation
import ZeusCore

/// `zeus ask` while "Allow command-line control" is off (or from an unverified program).
///
/// This is an allow-list. Such a turn may do three things: give an instant public answer (time, date, sums,
/// what Zeus can do), give the time in a named city, or ask a model a plain question with nothing of the
/// owner's attached. It never reaches the local handlers, so nothing stored is read, written or acted on.
/// The command matchers below only decide whether to say no plainly instead of letting a model reply
/// "done" to a command it cannot run.
@MainActor
extension VoiceTurnController {
    func deliverRestricted(transcript: String, turn: UUID, deep: Bool, speak: Bool, awaitActions: Bool) async -> TurnResult {
        switch InstantTable.route(transcript) {
        case .spoken(let answer):
            VoiceLog.log("route", "restricted instant")
            if speak { say(answer) }
            return TurnResult(spoken: answer)
        case .brain:
            break
        case .files, .page, .web, .mixed, .fastCommand:
            return refuseRestricted(speak: speak)
        }
        if let city = CityTimeAsk.city(in: transcript) {
            return answerCityTime(city, speak: speak)
        }
        guard !namesALocalCommand(transcript) else { return refuseRestricted(speak: speak) }
        return await runTurn(transcript: transcript, screenshots: [], activeTab: nil, turn: turn,
                             deep: deep, speak: speak, awaitActions: awaitActions)
    }

    /// Pure matching only: nothing here reads a store, asks for access or records the words.
    private func namesALocalCommand(_ transcript: String) -> Bool {
        let routes = Self.explainAskRoutesGroup1 + Self.explainAskRoutesGroup3 + Self.explainAskRoutesGroup4
            + Self.explainAskRoutesGroup5 + Self.explainAskRoutesGroup6
        if routes.contains(where: { $0.match(transcript) }) { return true }
        if FocusSessionAsk.command(in: transcript) != nil || MeetingAsk.matches(transcript) { return true }
        if ReminderAsk.body(in: transcript) != nil || KeepAwakeAsk.command(in: transcript) != nil { return true }
        if RecordingAsk.who(in: transcript) != nil || PrompterAsk.matches(transcript) || ChatCountAsk.matches(transcript) { return true }
        if PersonaQueries.localAnswer(for: transcript) != nil { return true }
        if UserMemoryCommands.parse(transcript) != nil || BrainRecall.topic(from: transcript) != nil { return true }
        if transcript.lowercased().contains("stop watching") || ZeusWatchVoice.parse(transcript) != nil { return true }
        if RoutineVoiceParse.parse(transcript) != nil || TodoVoice.parse(transcript) != nil { return true }
        if NotchStopAll.matchesVoice(transcript, enabled: true) { return true }
        // A named agent carries its own saved notes into the prompt, and can be told to keep new ones.
        return AgentRouter.route(transcript, agents: agentStore.profiles()) != nil
    }
}
