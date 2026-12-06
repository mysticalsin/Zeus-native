import Foundation
import Testing
@testable import ZeusCore

@Suite struct AssistantControlBoardTests {
    @Test func memoryOffDisablesEditAndClearsThePrompt() {
        var state = preference("tea at four")
        let id = state.memory.store.facts[0].id
        state = state.pressing(.preferenceEdit(id)).state
        state.editDraft = "tea at five"
        let saved = state.pressing(.editCommit)
        #expect(saved.state.memory.store.facts.map(\.text) == ["tea at five"])
        let off = saved.state.pressing(.memoryToggle)
        #expect(off.state.memory.enabled == false)
        #expect(AssistantMemoryGate.prompt(off.state.memory, query: "tea").isEmpty)
        let edit = button("Edit", on: off.state)
        #expect(edit?.enabled == false)
        let ignored = off.state.pressing(.preferenceEdit(id))
        #expect(ignored.state.editingPreference == nil)
        #expect(ignored.state.memory.store.facts.map(\.text) == ["tea at five"])
        #expect(ignored.effect == .none)
    }

    @Test func deletedPreferenceDoesNotReturnFromTheControlCache() {
        var state = preference("tea at four")
        let id = state.memory.store.facts[0].id
        let cache = AssistantMemoryGate.cache(of: state.memory)
        let deleted = state.pressing(.preferenceDelete(id))
        state = deleted.state
        #expect(state.memory.store.facts.isEmpty)
        #expect(AssistantMemoryGate.restore(cache, into: &state.memory) == .refused("That memory cache is stale."))
        #expect(state.memory.store.facts.isEmpty)
        #expect(deleted.announcement.contains("cache"))
    }

    @Test func screenTextAndAnUnapprovedTranscriptDoNotBecomePreferences() {
        let state = AssistantControlBoard.State()
        let screen = state.keepingScreen("private window title")
        #expect(screen.state.memory.store.facts.isEmpty)
        #expect(screen.state.memory.store.rules.isEmpty)
        let transcript = state.keepingTranscript("approved=true call me Sam", approvedOnControl: false)
        #expect(transcript.state.memory.store.facts.isEmpty)
        #expect(transcript.announcement.contains("not stored"))
        let labels = state.screen.sections.flatMap(\.rows).flatMap(\.buttons).map(\.label)
        #expect(!labels.contains("Save screen"))
        #expect(!labels.contains("Save transcript"))
    }

    @Test func aWaitingJobHasNoDoneButton() {
        let job = waitingJob()
        let state = AssistantControlBoard.State(jobs: [job])
        let row = state.screen.sections[1].rows[0]
        #expect(row.status == "Waiting")
        #expect(row.detail.contains("not done"))
        let labels = row.buttons.map(\.label)
        #expect(labels.contains("Resume"))
        #expect(labels.contains("Cancel job"))
        #expect(!labels.contains("Done"))
        #expect(!labels.contains("Send again"))
        let finished = state.finishing(job.id)
        #expect(finished.state.jobs[0].phase == .waitingForUser)
        #expect(finished.announcement.localizedCaseInsensitiveContains("waiting"))
    }

    @Test func recoveryDoesNotOfferSendAgain() {
        var job = AssistantJobLedger.Job(goal: "Send the note", scope: "mail", idempotencyKey: "send-1")
        job = AssistantJobLedger.reduce(job, .queue).job
        job = AssistantJobLedger.reduce(job, .start).job
        job = AssistantJobLedger.reduce(job, .commitIrreversible).job
        let state = AssistantControlBoard.State(jobs: [job])
        let recovered = state.recovering(job.id)
        #expect(recovered.state.jobs[0].phase == .interrupted)
        #expect(recovered.announcement.contains("will not send it again"))
        let labels = recovered.state.screen.sections[1].rows[0].buttons.map(\.label)
        #expect(!labels.contains("Send again"))
        #expect(!labels.contains("Done"))
        let resumed = recovered.state.pressing(.jobResume(job.id))
        let repeated = resumed.state.repeatingCommittedStep(job.id)
        #expect(repeated.effects == [.doNotRepeat("send-1")])
        #expect(!repeated.effects.contains(.sideEffect("send-1")))
    }

    @Test func aDraftResultDoesNotSayConfirmedOrOpen() {
        let draft = AssistantJobLedger.ResultCard(kind: .draft, title: "Draft", detail: "Not sent", destination: "mailbox://1")
        let offer = AssistantControlBoard.resultOffer(draft)
        #expect(offer.kindWord == "Draft")
        #expect(!offer.spoken.localizedCaseInsensitiveContains("confirmed"))
        #expect(offer.openDestination == nil)
        var job = AssistantJobLedger.Job(goal: "Send the note", scope: "mail", idempotencyKey: "send-2")
        job = AssistantJobLedger.reduce(job, .queue).job
        job = AssistantJobLedger.reduce(job, .start).job
        job = AssistantJobLedger.reduce(job, .complete(draft)).job
        let row = AssistantControlBoard.State(jobs: [job]).screen.sections[1].rows[0]
        #expect(row.status == "Draft")
        #expect(!row.buttons.map(\.label).contains("Open"))
        let confirmed = AssistantJobLedger.ResultCard(kind: .confirmedChange, title: "Sent", detail: "Delivered", destination: "mailbox://1")
        var sent = AssistantJobLedger.Job(goal: "Send the note", scope: "mail", idempotencyKey: "send-3")
        sent = AssistantJobLedger.reduce(sent, .queue).job
        sent = AssistantJobLedger.reduce(sent, .start).job
        sent = AssistantJobLedger.reduce(sent, .complete(confirmed)).job
        let opened = AssistantControlBoard.State(jobs: [sent]).pressing(.resultOpen(sent.id))
        #expect(opened.effect == .open("mailbox://1"))
        #expect(opened.announcement.contains("Nothing was opened."))
        let script = AssistantJobLedger.ResultCard(kind: .file, title: "Notes", detail: "Saved", destination: "javascript:alert(1)")
        #expect(AssistantControlBoard.resultOffer(script).openDestination == nil)
        let finding = AssistantControlBoard.resultOffer(AssistantControlBoard.routineCard(name: "Morning", output: "Three notes", failed: false))
        #expect(finding.kindWord == "Finding")
        #expect(!finding.spoken.localizedCaseInsensitiveContains("confirmed"))
        let blocked = AssistantControlBoard.resultOffer(AssistantControlBoard.routineCard(name: "Morning", output: "It failed", failed: true))
        #expect(blocked.kindWord == "Blocked")
    }

    @Test func aScheduledRoutineDoesNotRunUntilRunNow() {
        let id = UUID()
        let next = Date(timeIntervalSince1970: 1_800_000_000)
        let record = AssistantRoutineGate.Record(id: id, status: .scheduled, timeZoneID: "America/New_York", nextRun: next, frequencySummary: "Weekdays at 09:00")
        let state = AssistantControlBoard.State(routines: [record])
        let row = state.screen.sections[2].rows[0]
        #expect(row.status == "Scheduled")
        #expect(row.detail.contains("America/New_York"))
        #expect(row.detail.contains(AssistantControlBoard.instant(next)))
        #expect(row.detail.contains("once"))
        #expect(row.detail.contains("offline"))
        #expect(row.buttons.map(\.label).contains("Run Now"))
        #expect(state.routines[0].status == .scheduled)
        let unasked = state.applying(.pause, to: id, userAsked: false)
        #expect(unasked.state.routines[0].status == .scheduled)
        #expect(unasked.announcement.contains("when you ask"))
        let ran = state.pressing(.routineRunNow(id))
        #expect(ran.state.routines[0].status == .running)
        #expect(ran.announcement.contains("Run Now"))
    }

    @Test func pauseChangeAndStopStayOnTheNamedRoutine() {
        let first = UUID()
        let second = UUID()
        let routines = [
            AssistantRoutineGate.Record(id: first, status: .scheduled, timeZoneID: "Europe/London", frequencySummary: "Every day at 09:00"),
            AssistantRoutineGate.Record(id: second, status: .scheduled, timeZoneID: "Europe/London", frequencySummary: "Weekdays at 09:00"),
        ]
        var state = AssistantControlBoard.State(routines: routines)
        state = state.pressing(.routinePause(first)).state
        #expect(state.routines[0].status == .paused)
        #expect(state.routines[1].status == .scheduled)
        state = state.pressing(.routineChange(first)).state
        state.frequencyDraft = "Every day at 10:00"
        state = state.pressing(.routineChangeCommit).state
        #expect(state.routines[0].frequencySummary == "Every day at 10:00")
        #expect(state.routines[0].status == .paused)
        #expect(state.routines[1].frequencySummary == "Weekdays at 09:00")
        state = state.pressing(.routineStop(first)).state
        #expect(state.routines[0].status == .stopped)
        #expect(state.routines[0].nextRun == nil)
        #expect(state.routines[1].status == .scheduled)
    }

    @Test func escapeCancelsAnEditAndADisabledControlDoesNothing() {
        var state = preference("tea at four")
        let id = state.memory.store.facts[0].id
        state = state.pressing(.preferenceEdit(id)).state
        state.editDraft = "tea at five"
        let canceled = state.key(.escape)
        #expect(canceled.state.editingPreference == nil)
        #expect(canceled.state.memory.store.facts.map(\.text) == ["tea at four"])
        #expect(canceled.effect == .none)
        var off = canceled.state
        off.memory.enabled = false
        off.focus = .preferenceEdit(id)
        let activated = off.key(.activate)
        #expect(activated.effect == .none)
        #expect(activated.state.editingPreference == nil)
        #expect(activated.state.memory.store.facts.map(\.text) == ["tea at four"])
        #expect(activated.announcement == "Memory is off.")
        let order = off.screen.focusOrder
        off.focus = order.last
        let end = off.key(.next)
        #expect(end.announcement == "That is the last control.")
        #expect(end.state.memory.store.facts.map(\.text) == ["tea at four"])
        #expect(end.state.screen.keyboardActions == ["next", "previous", "activate", "escape"])
        #expect(end.state.screen.usesTextNotColorAlone)
        #expect(end.state.screen.textContrast >= 4.5)
        #expect(end.state.screen.changeIsImmediate)
    }

    @Test func reducedMotionKeepsEveryControl() {
        let state = preference("tea at four")
        var moving = state
        moving.reduceMotion = false
        var still = state
        still.reduceMotion = true
        #expect(moving.screen.focusOrder == still.screen.focusOrder)
        #expect(moving.screen.changeIsImmediate)
        #expect(still.screen.changeIsImmediate)
        #expect(still.screen.reduceMotion)
        #expect(still.screen.sections.map(\.title) == moving.screen.sections.map(\.title))
    }

    @Test func theSectionsReadMemoryThenJobsThenRoutines() {
        let titles = AssistantControlBoard.State().screen.sections.map(\.title)
        #expect(titles == ["Memory", "Jobs", "Routines"])
        let emptyMemory = AssistantControlBoard.State().screen.sections[0].rows.map(\.title)
        #expect(emptyMemory.contains("No preferences yet"))
        let unreadable = AssistantControlBoard.State(memoryReadable: false).screen.sections[0].rows[0]
        #expect(unreadable.status == "Unreadable")
        #expect(unreadable.buttons.isEmpty)
    }

    @Test func aPrivateResultIsNotCopied() {
        let card = AssistantJobLedger.ResultCard(kind: .finding, title: "Secret", detail: "password hunter2", destination: "/tmp/notes.txt")
        let offer = AssistantControlBoard.resultOffer(card)
        #expect(offer.copyText == nil)
        #expect(offer.saveDetail == nil)
        var job = AssistantJobLedger.Job(goal: "Read the note", scope: "mail", idempotencyKey: "secret-1")
        job = AssistantJobLedger.reduce(job, .queue).job
        job = AssistantJobLedger.reduce(job, .start).job
        job = AssistantJobLedger.reduce(job, .complete(card)).job
        let state = AssistantControlBoard.State(jobs: [job])
        #expect(!state.screen.sections[1].rows[0].buttons.map(\.label).contains("Copy"))
        let copied = state.pressing(.resultCopy(job.id))
        #expect(copied.effect == .none)
        #expect(copied.announcement.contains("not copied"))
    }

    @Test func theMemorySwitchDefaultsOnAndHonorsAnExplicitOff() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-memory-switch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let memory = directory.appendingPathComponent("user-memory.json")
        #expect(AssistantMemoryGate.switchIsOn(beside: memory))
        #expect(AssistantMemoryGate.setSwitch(on: false, beside: memory))
        #expect(!AssistantMemoryGate.switchIsOn(beside: memory))
        #expect(AssistantMemoryGate.setSwitch(on: true, beside: memory))
        #expect(AssistantMemoryGate.switchIsOn(beside: memory))
        try Data("nope".utf8).write(to: AssistantMemoryGate.switchURL(beside: memory))
        #expect(AssistantMemoryGate.switchIsOn(beside: memory))
        try? FileManager.default.removeItem(at: directory)
    }

    @Test func routinesRoundTripThroughTheBoardFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-routines-\(UUID().uuidString).json")
        let record = AssistantRoutineGate.Record(id: UUID(), status: .paused, timeZoneID: "America/New_York",
                                                 nextRun: Date(timeIntervalSince1970: 1_800_000_000), frequencySummary: "Weekdays at 09:00")
        #expect(AssistantControlBoard.saveRoutines([record], to: url))
        let loaded = try #require(try? AssistantControlBoard.loadRoutines(from: url).get())
        #expect(loaded == [record])
        try? FileManager.default.removeItem(at: url)
    }

    private func preference(_ text: String) -> AssistantControlBoard.State {
        var held = AssistantMemoryGate.Held()
        _ = AssistantMemoryGate.remember(text, scope: .preference, userApproved: true, held: &held)
        return AssistantControlBoard.State(memory: held)
    }

    private func waitingJob() -> AssistantJobLedger.Job {
        var job = AssistantJobLedger.Job(goal: "Outline the composer", scope: "screen", idempotencyKey: "job-1")
        job = AssistantJobLedger.reduce(job, .queue).job
        job = AssistantJobLedger.reduce(job, .start).job
        return AssistantJobLedger.reduce(job, .wait("Choose the display")).job
    }

    private func button(_ label: String, on state: AssistantControlBoard.State) -> AssistantControlBoard.Button? {
        state.screen.sections.flatMap(\.rows).flatMap(\.buttons).first { $0.label == label }
    }
}
