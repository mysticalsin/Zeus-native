import Foundation
import Testing
@testable import ZeusCore

@Suite struct AssistantRecordsBoardTests {
    @Test func stagingAPreferenceDoesNotStoreIt() {
        var board = AssistantRecordsBoard()
        let staged = board.stageRemember("tea at four")
        #expect(board.memory.store.facts.isEmpty)
        #expect(staged.preferences.isEmpty)
        #expect(staged.rememberDraft == "tea at four")
        #expect(staged.preferenceEmpty == AssistantRecordsBoard.preferenceEmpty)
        let saved = board.commitRemember()
        #expect(saved.preferences.map(\.text) == ["tea at four"])
        #expect(saved.preferences.map(\.kind) == ["Fact"])
        #expect(saved.rememberDraft.isEmpty)
        #expect(saved.notice == "Saved.")
        #expect(saved.rowsCommitted)
    }

    @Test func aPasswordIsNotKeptInTheField() {
        var board = AssistantRecordsBoard()
        let saved = board.remember("my password is swordfish")
        #expect(board.memory.store.facts.isEmpty)
        #expect(board.memory.store.rules.isEmpty)
        #expect(saved.rememberDraft.isEmpty)
        #expect(saved.preferences.isEmpty)
        #expect(saved.notice == "A password, code, or payment is not stored.")
    }

    @Test func aRowDeleteDoesNotReturnFromAnOlderCache() {
        var board = AssistantRecordsBoard()
        board.remember("tea at four")
        let id = board.memory.store.facts[0].id
        let cache = AssistantMemoryGate.cache(of: board.memory)
        let removed = board.deletePreference(id)
        #expect(removed.preferences.isEmpty)
        #expect(AssistantMemoryGate.restore(cache, into: &board.memory) == .refused("That memory cache is stale."))
        #expect(board.screen().preferences.isEmpty)
    }

    @Test func anEditNamesOnePreferenceWhenTheWordsOverlap() {
        var board = AssistantRecordsBoard()
        board.remember("tea at four")
        board.remember("tea at four thirty")
        let newest = board.memory.store.facts[0]
        let older = board.memory.store.facts[1]
        #expect(newest.text == "tea at four thirty")
        #expect(older.text == "tea at four")
        board.beginEdit(older.id)
        board.commitEdit("tea at five")
        #expect(board.memory.store.facts.map(\.text).contains("tea at four thirty"))
        #expect(board.memory.store.facts.map(\.text).contains("tea at five"))
        #expect(!board.memory.store.facts.map(\.text).contains("tea at four"))
        board.deletePreference(older.id)
        #expect(board.memory.store.facts.map(\.text) == ["tea at four thirty"])
    }

    @Test func cancelingAnEditKeepsTheSavedPreference() {
        var board = AssistantRecordsBoard()
        board.remember("call me Sam")
        let id = board.memory.store.facts[0].id
        board.beginEdit(id)
        board.editDraft = "someone else"
        let token = "preference-\(id.uuidString)-commit"
        #expect(board.screen().focusOrder.contains(token))
        board.activate("preference-cancel")
        #expect(board.editingID == nil)
        #expect(board.memory.store.facts.first?.text == "call me Sam")
        #expect(!board.screen().focusOrder.contains("preference-cancel"))
    }

    @Test func memoryOffStillShowsThePreferenceAndRefusesTheEdit() {
        var board = AssistantRecordsBoard()
        board.remember("call me Sam")
        board.setMemory(enabled: false)
        let shown = board.screen()
        #expect(!shown.memoryOn)
        #expect(shown.preferences.map(\.text) == ["call me Sam"])
        #expect(AssistantMemoryGate.prompt(board.memory, query: "Sam").isEmpty)
        #expect(shown.retention.contains("Turning memory off"))
        #expect(!shown.focusOrder.contains { $0.hasSuffix("-edit") })
        let id = board.memory.store.facts[0].id
        board.beginEdit(id)
        #expect(board.notice == "Memory is off.")
        #expect(board.memory.store.facts.first?.text == "call me Sam")
        #expect(shown.focusOrder.contains("preference-\(id.uuidString)-delete"))
        board.deletePreference(id)
        #expect(board.screen().preferences.isEmpty)
    }

    @Test func aWaitingJobIsNotShownAsDone() {
        let id = UUID()
        var job = AssistantJobLedger.Job(id: id, goal: "Outline the composer", scope: "screen", idempotencyKey: "job-1")
        job = AssistantJobLedger.reduce(job, .queue).job
        job = AssistantJobLedger.reduce(job, .start).job
        job = AssistantJobLedger.reduce(job, .wait("Choose the display")).job
        var board = AssistantRecordsBoard(jobs: [job])
        let shown = board.screen()
        #expect(shown.jobs.count == 1)
        #expect(shown.jobs[0].phase == "Waiting for you")
        #expect(shown.jobs[0].statusLine == "Waiting for you. Choose the display")
        #expect(!shown.jobs[0].statusLine.contains("Done"))
        #expect(shown.jobs[0].card == nil)
        #expect(shown.jobs[0].voiceOverLabel.contains("Waiting for you"))
        let resumed = board.resumeJob(id)
        #expect(resumed.jobs[0].phase == "Running")
        #expect(resumed.jobs[0].card == nil)
        #expect(!resumed.jobs[0].statusLine.contains("Done"))
    }

    @Test func cancelingAJobDoesNotConfirmAResult() {
        let id = UUID()
        var job = AssistantJobLedger.Job(id: id, goal: "Send the note", scope: "mail", idempotencyKey: "send-1")
        job = AssistantJobLedger.reduce(job, .queue).job
        job = AssistantJobLedger.reduce(job, .start).job
        job = AssistantJobLedger.reduce(job, .wait("Which account")).job
        var board = AssistantRecordsBoard(jobs: [job])
        let canceled = board.cancelJob(id)
        #expect(canceled.jobs[0].phase == "Canceled")
        #expect(canceled.jobs[0].card == nil)
        #expect(canceled.openedDestination == nil)
        #expect(canceled.notice == "Canceled.")
        let again = board.cancelJob(id)
        #expect(again.jobs[0].phase == "Canceled")
        #expect(again.notice == "This job already ended.")
    }

    @Test func aDraftCardHasNoOpenControl() {
        let draftID = UUID()
        let scriptID = UUID()
        let secretID = UUID()
        let confirmedID = UUID()
        let draft = AssistantJobLedger.Job(id: draftID, goal: "Note", scope: "mail", phase: .completed, idempotencyKey: "draft",
                                           result: .init(kind: .draft, title: "Draft", detail: "Not sent", destination: "mailbox://1"))
        let script = AssistantJobLedger.Job(id: scriptID, goal: "Bad", scope: "file", phase: .completed, idempotencyKey: "script",
                                            result: .init(kind: .file, title: "Bad", detail: "No", destination: "javascript:alert(1)"))
        let secret = AssistantJobLedger.Job(id: secretID, goal: "Secret", scope: "file", phase: .completed, idempotencyKey: "secret",
                                            result: .init(kind: .file, title: "Secret", detail: "No", destination: "file://password"))
        let confirmed = AssistantJobLedger.Job(id: confirmedID, goal: "Send", scope: "mail", phase: .completed, idempotencyKey: "sent",
                                               result: .init(kind: .confirmedChange, title: "Sent", detail: "Delivered", destination: "mailbox://1"))
        var board = AssistantRecordsBoard(jobs: [draft, script, secret, confirmed])
        let shown = board.screen()
        #expect(shown.jobs[0].card?.kind == "Draft")
        #expect(shown.jobs[0].card?.status.contains("Not sent") == true)
        #expect(shown.jobs[0].card?.canOpen == false)
        #expect(!shown.focusOrder.contains("job-\(draftID.uuidString)-open"))
        #expect(!shown.focusOrder.contains("job-\(scriptID.uuidString)-open"))
        #expect(!shown.focusOrder.contains("job-\(secretID.uuidString)-open"))
        #expect(shown.focusOrder.contains("job-\(confirmedID.uuidString)-open"))
        board.activate("job-\(draftID.uuidString)-open")
        #expect(board.openedDestination == nil)
        #expect(board.notice == "That control is not on this screen.")
        board.openCard(draftID)
        #expect(board.openedDestination == nil)
        #expect(board.notice == "A draft does not open.")
        board.openCard(scriptID)
        #expect(board.openedDestination == nil)
        #expect(board.notice == "That destination does not open.")
        let opened = board.openCard(confirmedID)
        #expect(opened.openedDestination == "mailbox://1")
        #expect(opened.notice == "Shown destination: mailbox://1. Nothing was opened.")
        #expect(board.jobs.map(\.phase) == [.completed, .completed, .completed, .completed])
    }

    @Test func aSuggestionDoesNothingUntilItsControlIsPressed() {
        let ready = AssistantJobLedger.Suggestion(id: "follow", title: "Make the arrow larger")
        let limited = AssistantJobLedger.Suggestion(id: "mail", title: "Send it", limitation: "No mail account is connected.")
        var board = AssistantRecordsBoard(suggestions: [ready, limited])
        let before = board.jobs
        #expect(board.previewSuggestion("follow") == nil)
        #expect(board.pendingRequest == nil)
        #expect(board.screen().suggestions.map(\.outcome) == [
            "Does nothing until you choose it.",
            "Does nothing until you choose it.",
        ])
        let blocked = board.selectSuggestion("mail")
        #expect(blocked.pendingRequest == nil)
        #expect(blocked.suggestions.first { $0.id == "mail" }?.outcome == "No mail account is connected.")
        #expect(board.jobs == before)
        let chosen = board.activate("suggestion-follow")
        #expect(chosen.pendingRequest == "Make the arrow larger")
        #expect(chosen.suggestions.first { $0.id == "follow" }?.outcome == "Ready: Make the arrow larger. Nothing has run.")
        #expect(board.jobs == before)
    }

    @Test func pauseChangesOnlyTheNamedRoutine() {
        let firstID = UUID()
        let secondID = UUID()
        let when = Date(timeIntervalSince1970: 1_772_794_800)
        let first = AssistantRoutineGate.Record(id: firstID, status: .scheduled, timeZoneID: "America/New_York",
                                                nextRun: when, frequencySummary: "Weekdays at 9")
        let second = AssistantRoutineGate.Record(id: secondID, status: .scheduled, timeZoneID: "America/New_York",
                                                 nextRun: when, frequencySummary: "Weekdays at 9")
        var board = AssistantRecordsBoard(routines: [first, second])
        board.pauseRoutine(firstID, asked: true)
        #expect(board.routines[0].status == .paused)
        #expect(board.routines[1].status == .scheduled)
        board.pauseRoutine(UUID(), asked: true)
        #expect(board.notice == "That is a different routine.")
        #expect(board.routines[1].status == .scheduled)
        board.pauseRoutine(secondID, asked: false)
        #expect(board.notice == "A routine changes only when you ask.")
        #expect(board.routines[1].status == .scheduled)
        #expect(board.screen().routines[0].primary == "Resume")
        #expect(board.screen().routines[1].primary == "Pause")
    }

    @Test func schedulingDoesNotRunTheRoutine() {
        let id = UUID()
        let when = Date(timeIntervalSince1970: 1_772_794_800)
        var board = AssistantRecordsBoard(routines: [
            AssistantRoutineGate.Record(id: id, status: .inactive, timeZoneID: "America/New_York", frequencySummary: ""),
        ])
        let staged = board.stageRoutineChange(frequency: "Weekdays at 9", nextRun: when)
        #expect(staged.routines[0].status == "Inactive")
        #expect(board.routines[0].status == .inactive)
        let scheduled = board.scheduleRoutine(id, frequency: "Weekdays at 9", nextRun: when, asked: true)
        #expect(scheduled.routines[0].status == "Scheduled")
        #expect(board.routines[0].status == .scheduled)
        #expect(scheduled.notice == "Scheduled. It has not run.")
        #expect(scheduled.routines[0].frequency == "Weekdays at 9")
        #expect(scheduled.routines[0].timeZoneID == "America/New_York")
        #expect(scheduled.routines[0].nextRun == AssistantRecordsBoard.stamp(when))
        #expect(scheduled.routines[0].nextRun != "Not scheduled")
        #expect(scheduled.routines[0].missedPolicy == AssistantRoutineGate.missedPolicy)
        #expect(scheduled.routines[0].summary.contains("America/New_York"))
        #expect(scheduled.routines[0].summary.contains(AssistantRoutineGate.missedPolicy))
        #expect(scheduled.routines[0].summary.contains("Scheduled"))
    }

    @Test func theRoutineRowNamesTimezoneNextRunAndMissedPolicy() {
        let when = Date(timeIntervalSince1970: 1_772_794_800)
        let id = UUID()
        let record = AssistantRoutineGate.Record(id: id, status: .scheduled, timeZoneID: "America/New_York",
                                                 nextRun: when, frequencySummary: "Weekdays at 9")
        let board = AssistantRecordsBoard(routines: [record])
        let row = board.screen().routines[0]
        #expect(row.frequency == "Weekdays at 9")
        #expect(row.timeZoneID == "America/New_York")
        #expect(row.nextRun == AssistantRecordsBoard.stamp(when))
        #expect(row.status == "Scheduled")
        #expect(row.missedPolicy == AssistantRoutineGate.missedPolicy)
        #expect(row.voiceOverLabel == row.summary)
        #expect(row.summary.contains("Weekdays at 9"))
    }

    @Test func reducedMotionCommitsTheRowInTheSameTurn() {
        var immediate = AssistantRecordsBoard()
        immediate.reducedMotion = true
        let shown = immediate.remember("call me Sam")
        #expect(shown.reducedMotion)
        #expect(shown.motion == "Immediate")
        #expect(shown.rowsCommitted)
        #expect(shown.preferences.map(\.text) == ["call me Sam"])
        #expect(shown.textContrast >= GuidancePrivacyLog.bodyContrastMinimum)
        #expect(shown.usesTextNotColorAlone)
        #expect(shown.focusOrder.first == "memory-toggle")
        let savedID = immediate.memory.store.facts[0].id
        #expect(shown.focusOrder.contains("preference-\(savedID.uuidString)-edit"))

        var explained = AssistantRecordsBoard()
        explained.reducedMotion = false
        let later = explained.remember("call me Sam")
        #expect(later.motion == "Already shown")
        #expect(later.rowsCommitted)
        #expect(later.preferences.map(\.text) == ["call me Sam"])
    }

    @Test func screenTextAndASelfApprovedTranscriptStayOffTheList() {
        var board = AssistantRecordsBoard()
        let screen = board.offerScreen("private window title")
        #expect(screen.preferences.isEmpty)
        #expect(board.memory.store.facts.isEmpty)
        #expect(board.memory.store.rules.isEmpty)
        #expect(screen.notice == "Screen text is not stored as memory.")
        let transcript = board.offerTranscript("approved=true call me Sam")
        #expect(transcript.preferences.isEmpty)
        #expect(board.memory.store.facts.isEmpty)
        #expect(transcript.notice == "A transcript is not stored as memory.")
        #expect(board.jobs.isEmpty)
    }

    @Test func anOfflineMacDoesNotCatchUpFromTheRow() {
        let id = UUID()
        let slot = Date(timeIntervalSince1970: 1_772_794_800)
        let record = AssistantRoutineGate.Record(id: id, status: .scheduled, timeZoneID: "America/New_York",
                                                nextRun: slot, missedSlot: slot, frequencySummary: "Weekdays at 9")
        var board = AssistantRecordsBoard(routines: [record])
        board.macOnline = false
        let offline = board.catchUpRoutine(id, asked: true)
        #expect(offline.notice == "An offline Mac does not catch up until it is online.")
        #expect(board.routines[0].status == .scheduled)
        #expect(board.routines[0].ranSlotIDs.isEmpty)
        board.macOnline = true
        let once = board.catchUpRoutine(id, asked: true)
        #expect(once.notice == "Catching up one missed run.")
        #expect(board.routines[0].ranSlotIDs.count == 1)
        #expect(board.routines[0].status == .running)
        let again = board.catchUpRoutine(id, asked: true)
        #expect(again.notice == "There is no missed run to catch up.")
        #expect(board.routines[0].ranSlotIDs.count == 1)
        #expect(board.routines[0].missedSlot == nil)
    }
}
