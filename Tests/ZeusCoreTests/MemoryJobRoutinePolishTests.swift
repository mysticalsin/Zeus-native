import Foundation
import Testing
@testable import ZeusCore

@Suite struct MemoryJobRoutinePolishTests {
    @Test func runNowIsPrimaryAndARunningRoutineIsNotDone() {
        let ready = MemoryJobRoutinePolish.routine(name: "  Morning summary  ", schedule: "Weekdays at 09:00",
                                                    enabled: true, running: false, prompt: "Summarize the repos")
        #expect(ready.title == "Morning summary")
        #expect(ready.status == "On")
        #expect(ready.runTitle == "Run now")
        #expect(ready.runEnabled)
        #expect(ready.runRole == MemoryJobRoutinePolish.primaryRole)
        #expect(ready.deleteTitle == "Delete")
        #expect(ready.deleteRole == MemoryJobRoutinePolish.dangerRole)
        #expect(!ready.showsDone)
        #expect(ready.voiceOver.contains("Run now is ready."))
        #expect(!ready.voiceOver.contains("Summarize"))

        let running = MemoryJobRoutinePolish.routine(name: "Morning summary", schedule: "Weekdays at 09:00",
                                                      enabled: true, running: true, prompt: "Summarize the repos")
        #expect(running.runTitle == "Running…")
        #expect(!running.runEnabled)
        #expect(!running.showsDone)
        #expect(running.note.contains("Running"))
        #expect(running.voiceOver.contains("not finished"))

        let blank = MemoryJobRoutinePolish.routine(name: "   ", schedule: "Every day at 09:00",
                                                    enabled: false, running: false, prompt: "  ")
        #expect(blank.title == "Untitled routine")
        #expect(blank.status == "Off")
        #expect(!blank.runEnabled)
        #expect(blank.note.contains("Add a prompt"))
        #expect(MemoryJobRoutinePolish.actionHeight == 28)
    }

    @Test func aFailedRunSaysFailedAndAPasswordIsNotCopied() {
        let failed = MemoryJobRoutinePolish.history(name: "Morning summary", failed: true, when: "6 Dec 2026, 9:00",
                                                     engine: "Codex")
        #expect(failed.status == "Failed")
        #expect(failed.note.hasPrefix("Failed"))
        #expect(failed.note.contains("Codex"))
        #expect(failed.note.contains("6 Dec 2026, 9:00"))
        #expect(failed.voiceOver == "Morning summary, Failed.")

        let finished = MemoryJobRoutinePolish.history(name: "Morning summary", failed: false, when: "6 Dec 2026, 9:00",
                                                       engine: nil)
        #expect(finished.status == "Finished")
        #expect(finished.note.hasPrefix("Finished"))

        let card = MemoryJobRoutinePolish.card(failed: true, output: "The model did not answer.")
        #expect(card.status == "Couldn't finish")
        #expect(card.canCopy)
        #expect(card.canSave)
        #expect(card.copyTitle == "Copy")
        #expect(card.saveTitle == "Save to Brain…")
        #expect(card.withheld == nil)

        let secret = MemoryJobRoutinePolish.card(failed: false, output: "The password is hunter2")
        #expect(!secret.canCopy)
        #expect(!secret.canSave)
        #expect(secret.withheld == "A password or code is not copied.")
        #expect(!secret.voiceOver.contains("hunter2"))

        let code = MemoryJobRoutinePolish.card(failed: false, output: "Your otp is 445566")
        #expect(!code.canCopy)
        #expect(!code.canSave)
        #expect(MemoryJobRoutinePolish.card(failed: false, output: "   ").canCopy == false)
    }

    @Test func aDisconnectedVaultDoesNotEnableAccess() {
        let off = MemoryJobRoutinePolish.vault(connected: false, inboxFolder: "ZEUS/Inbox")
        #expect(!off.accessEnabled)
        #expect(!off.disconnectShown)
        #expect(off.accessNote == "Connect a vault before choosing access.")
        #expect(off.inboxValue == "Not connected")

        let on = MemoryJobRoutinePolish.vault(connected: true, inboxFolder: "  Notes/Inbox  ")
        #expect(on.accessEnabled)
        #expect(on.disconnectShown)
        #expect(on.inboxValue == "Notes/Inbox")
        #expect(on.inboxNote == "New notes land here.")

        let fallback = MemoryJobRoutinePolish.vault(connected: true, inboxFolder: " ")
        #expect(fallback.inboxValue == "ZEUS/Inbox")
    }

    @Test func aWaitingJobOffersResumeAndNotDone() {
        let waiting = MemoryJobRoutinePolish.job(phase: .waitingForUser, goal: "Outline the composer",
                                                  waiting: "Choose the display", irreversibleCommitted: false)
        #expect(waiting.status == "Waiting for you")
        #expect(waiting.primaryTitle == "Resume")
        #expect(waiting.primaryRole == MemoryJobRoutinePolish.primaryRole)
        #expect(waiting.cancelTitle == "Cancel")
        #expect(waiting.cancelRole == MemoryJobRoutinePolish.quietRole)
        #expect(!waiting.showsDone)
        #expect(waiting.detail.contains("Choose the display"))
        #expect(waiting.voiceOver.contains("No Done button."))
        #expect(!waiting.voiceOver.contains("press Done"))

        let done = MemoryJobRoutinePolish.job(phase: .completed, goal: "Outline the composer",
                                               waiting: nil, irreversibleCommitted: false)
        #expect(done.status == "Done")
        #expect(done.primaryTitle == nil)
        #expect(done.cancelTitle == nil)
        #expect(!done.showsDone)

        let interrupted = MemoryJobRoutinePolish.job(phase: .interrupted, goal: "Send the note",
                                                      waiting: nil, irreversibleCommitted: true)
        #expect(interrupted.primaryTitle == "Resume")
        #expect(interrupted.detail.contains("will not run again"))
        #expect(!interrupted.showsDone)

        let running = MemoryJobRoutinePolish.job(phase: .running, goal: "Morning summary",
                                                  waiting: nil, irreversibleCommitted: false)
        #expect(running.status == "Running")
        #expect(running.primaryTitle == nil)
        #expect(!running.showsDone)
    }

    @Test func reducedMotionDoesNotChangeTheLabels() {
        let still = MemoryJobRoutinePolish.routine(name: "Morning summary", schedule: "Weekdays at 09:00",
                                                    enabled: true, running: false, prompt: "Summarize",
                                                    reducedMotion: true)
        let moving = MemoryJobRoutinePolish.routine(name: "Morning summary", schedule: "Weekdays at 09:00",
                                                     enabled: true, running: false, prompt: "Summarize",
                                                     reducedMotion: false)
        #expect(still == moving)

        let waitingStill = MemoryJobRoutinePolish.job(phase: .waitingForUser, goal: "Outline",
                                                       waiting: "Choose", irreversibleCommitted: false,
                                                       reducedMotion: true)
        let waitingMoving = MemoryJobRoutinePolish.job(phase: .waitingForUser, goal: "Outline",
                                                        waiting: "Choose", irreversibleCommitted: false,
                                                        reducedMotion: false)
        #expect(waitingStill == waitingMoving)
        #expect(MemoryJobRoutinePolish.vault(connected: false, inboxFolder: nil, reducedMotion: true)
            == MemoryJobRoutinePolish.vault(connected: false, inboxFolder: nil, reducedMotion: false))
        #expect(MemoryJobRoutinePolish.card(failed: false, output: "Ready", reducedMotion: true)
            == MemoryJobRoutinePolish.card(failed: false, output: "Ready", reducedMotion: false))
    }
}
