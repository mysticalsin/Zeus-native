import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

/// Earcons, settings, the shortcut choice, spoken commands and status reading for Zeus Live.
@Suite("Live support")
struct LiveSupportTests {
    // MARK: Earcons

    @Test func sixMomentsMapToTheSoundCatalog() {
        #expect(LiveEarcon.allCases.count == 6)
        #expect(LiveEarconPolicy.slot(for: .start) == .listenStart)
        #expect(LiveEarconPolicy.slot(for: .resumed) == .todo)
        #expect(LiveEarconPolicy.slot(for: .needsYou) == .request)
        #expect(LiveEarconPolicy.slot(for: .done) == .voiceDone)
        #expect(LiveEarconPolicy.slot(for: .error) == .failure)
        #expect(LiveEarconPolicy.slot(for: .stop) == .listenStop)
        for earcon in LiveEarcon.allCases {
            let slot = LiveEarconPolicy.slot(for: earcon)
            #expect(!SoundCatalog.styles(for: slot).isEmpty, "\(earcon) has no bundled sound")
        }
    }

    @Test func volumeDefaultsToThirtyFivePercentAndOneSwitchTurnsThemAllOff() {
        #expect(LiveEarconPolicy.defaultVolumePercent == 35)
        let context = LiveEarconContext()
        let decision = LiveEarconPolicy.decision(.start, context: context)
        #expect(decision?.volume == 0.35)
        #expect(decision?.maxSeconds == 0.25)
        var off = context
        off.enabled = false
        for earcon in LiveEarcon.allCases { #expect(LiveEarconPolicy.decision(earcon, context: off) == nil) }
    }

    @Test func theSliderRangesFromZeroToOneHundred() {
        var context = LiveEarconContext()
        context.volumePercent = 100
        #expect(LiveEarconPolicy.decision(.done, context: context)?.volume == 1.0)
        context.volumePercent = 0
        #expect(LiveEarconPolicy.decision(.done, context: context) == nil, "silent is no sound")
        context.volumePercent = 400
        #expect(LiveEarconPolicy.decision(.done, context: context)?.volume == 1.0)
    }

    @Test func mutedOnBuiltInSpeakersWhileTheMicIsHotUnlessTheEchoGateIsActive() {
        var context = LiveEarconContext()
        context.builtInSpeakersWithHotMic = true
        #expect(LiveEarconPolicy.decision(.start, context: context) == nil)
        context.echoGateActive = true
        #expect(LiveEarconPolicy.decision(.start, context: context) != nil)
    }

    @Test func quietHoursSilenceEveryEarcon() {
        var context = LiveEarconContext()
        context.quietHours = true
        for earcon in LiveEarcon.allCases { #expect(LiveEarconPolicy.decision(earcon, context: context) == nil) }
    }

    @Test func actingMakesNoSoundExceptAnOptionalTickInWatch() {
        #expect(LiveEarconPolicy.commitTick(speed: .watch, context: LiveEarconContext()) != nil)
        #expect(LiveEarconPolicy.commitTick(speed: .standard, context: LiveEarconContext()) == nil)
        #expect(LiveEarconPolicy.commitTick(speed: .fastest, context: LiveEarconContext()) == nil)
    }

    // MARK: Settings

    @Test func defaultsMatchTheDesign() {
        let values = LiveSettingsValues()
        #expect(values.cursorSpeed == .standard)
        #expect(values.startIn == .voice)
        #expect(values.earconsOn)
        #expect(values.earconVolumePercent == 35)
        #expect(values.reviewMode == .sensitive)
        #expect(values.speculation == false, "nothing reads it yet")
        #expect(values.liveStream)
        #expect(values.ambientOffers == false)
        #expect(values.answerCardStyle == AnswerCardStyle.preset(.dark))
    }

    @Test func thereIsNoNeverReviewMode() {
        #expect(LiveReviewMode.allCases.map(\.rawValue) == ["sensitive", "everything"])
    }

    @Test func settingsRoundTripThroughUserDefaults() throws {
        let suite = NSTemporaryDirectory() + "zeus.live.settings.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var values = LiveSettingsValues()
        values.cursorSpeed = .watch
        values.startIn = .text
        values.earconsOn = false
        values.earconVolumePercent = 80
        values.liveStream = false
        values.ambientOffers = true
        values.answerCardStyle = AnswerCardStyle.preset(.highContrast)
        LiveSettingsStore.save(values, to: defaults)
        #expect(LiveSettingsStore.load(from: defaults) == values)
    }

    @Test func garbageStoredValuesFallBackToTheDefaults() throws {
        let suite = NSTemporaryDirectory() + "zeus.live.settings.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("warp", forKey: LiveSettingsStore.Key.cursorSpeed)
        defaults.set("never", forKey: LiveSettingsStore.Key.reviewMode)
        defaults.set(Data([1, 2, 3]), forKey: LiveSettingsStore.Key.answerCardStyle)
        defaults.set(900, forKey: LiveSettingsStore.Key.earconVolume)
        let values = LiveSettingsStore.load(from: defaults)
        #expect(values.cursorSpeed == .standard)
        #expect(values.reviewMode == .sensitive)
        #expect(values.answerCardStyle == AnswerCardStyle.preset(.dark))
        #expect(values.earconVolumePercent == 100)
    }

    // MARK: Shortcut

    @Test func theDefaultIsControlOptionSpaceWhenFree() {
        #expect(LiveShortcut.pick(taken: []) == LiveShortcut.candidates[0])
        #expect(LiveShortcut.candidates[0].keyCode == 49)
        #expect(LiveShortcut.candidates[0].title == "Control-Option-Space")
    }

    @Test func aTakenShortcutMovesTheDefaultToTheNextFreeCandidate() {
        let space = Shortcut(keyCode: 49, modifiers: [.control, .option])
        let picked = LiveShortcut.pick(taken: [space])
        #expect(picked.keyCode != 49)
        #expect(picked.control && picked.option)
        let second = Shortcut(keyCode: picked.keyCode, modifiers: [.control, .option])
        let third = LiveShortcut.pick(taken: [space, second])
        #expect(third != picked && third.keyCode != 49)
    }

    @Test func everyCandidateUsesControlAndOptionAndIsDistinct() {
        #expect(Set(LiveShortcut.candidates.map(\.keyCode)).count == LiveShortcut.candidates.count)
        #expect(LiveShortcut.candidates.allSatisfy { $0.control && $0.option })
    }

    // MARK: Spoken commands

    @Test func stopListeningAndStopEndTheSession() {
        #expect(LiveVoicePhrases.command(for: "Stop listening.") == .stop)
        #expect(LiveVoicePhrases.command(for: "stop") == .stop)
        #expect(LiveVoicePhrases.command(for: "  STOP LISTENING!  ") == .stop)
    }

    @Test func continueAndGoOnResumeAndUndoThatUndoes() {
        #expect(LiveVoicePhrases.command(for: "continue") == .resume)
        #expect(LiveVoicePhrases.command(for: "Go on.") == .resume)
        #expect(LiveVoicePhrases.command(for: "undo that") == .undo)
    }

    @Test func aPhraseInsideALongerUtteranceIsNotACommand() {
        #expect(LiveVoicePhrases.command(for: "please stop listening to that podcast and open Notes") == nil)
        #expect(LiveVoicePhrases.command(for: "continue the list from item four") == nil)
        #expect(LiveVoicePhrases.command(for: "") == nil)
    }

    // MARK: Status reading (today's engine reports status text)

    @Test func theTakeoverStatusIsATakeover() {
        let reading = LiveStatusInterpreter.read("Paused · You took control.")
        #expect(reading.event == .takeover)
    }

    @Test func otherPausesAreFailuresAndStopsAreIgnored() {
        #expect(LiveStatusInterpreter.read("Paused · The target changed. Ask again.").event == .runFailed)
        #expect(LiveStatusInterpreter.read("Stopped.").event == nil)
        #expect(LiveStatusInterpreter.read("Cancelled.").event == nil)
    }

    @Test func lookingAndThinkingPrepareAndDoneFinishes() {
        #expect(LiveStatusInterpreter.read("Looking...").event == .stablePartial)
        #expect(LiveStatusInterpreter.read("Thinking...").event == .stablePartial)
        #expect(LiveStatusInterpreter.read("Done").event == .postconditionsPassed)
        #expect(LiveStatusInterpreter.read("Marked on screen.").event == .postconditionsPassed)
    }

    @Test func everyActionVerbBecomesAStepChipAndACommit() {
        for kind in DesktopActionKind.allCases {
            let reading = LiveStatusInterpreter.read(kind.statusVerb)
            #expect(reading.event == .commit, "\(kind)")
            #expect(reading.chipTitle == kind.statusVerb.replacingOccurrences(of: "...", with: ""))
        }
    }

    @Test func aStepChipReadsStepNOfMWhenTheTotalIsKnown() {
        #expect(LiveStepChip(index: 2, total: 4, title: "Rename file").text == "2 of 4 Rename file")
        #expect(LiveStepChip(index: 2, total: nil, title: "Clicking").text == "Step 2 Clicking")
    }

    // MARK: Review findings: shortcut, VoiceOver, the input-source key

    @Test func voiceOverTakesEveryControlOptionKeyAndLiveRegistersNone() {
        #expect(LiveShortcut.choice(taken: [], voiceOverOn: true, inputSourceKeyOn: false) == nil)
        #expect(LiveShortcut.choice(taken: [], voiceOverOn: false, inputSourceKeyOn: false) == LiveShortcut.candidates[0])
    }

    @Test func theSystemInputSourceKeyKeepsControlOptionSpaceOffLive() {
        let choice = LiveShortcut.choice(taken: [], voiceOverOn: false, inputSourceKeyOn: true)
        #expect(choice != nil && choice?.keyCode != 49)
        #expect(LiveShortcut.inputSourceShortcut == Shortcut(keyCode: 49, modifiers: [.control, .option]))
    }

    @Test func aHeldKeyMovesLiveOnAndAnExhaustedListYieldsNothing() {
        var taken: [Shortcut] = []
        var seen: [UInt16] = []
        while let choice = LiveShortcut.choice(taken: taken, voiceOverOn: false, inputSourceKeyOn: false) {
            #expect(!seen.contains(choice.keyCode))
            seen.append(choice.keyCode)
            taken.append(Shortcut(keyCode: choice.keyCode, modifiers: [.control, .option]))
        }
        #expect(seen == LiveShortcut.candidates.map(\.keyCode), "every candidate, in order, then none")
    }

    @Test func theInputSourceKeyIsReadFromTheSymbolicHotKeys() {
        #expect(LiveShortcut.inputSourceKeyIsOn(symbolicHotKeys: nil), "absent is the macOS default: on")
        #expect(LiveShortcut.inputSourceKeyIsOn(symbolicHotKeys: ["61": ["enabled": true]]))
        #expect(!LiveShortcut.inputSourceKeyIsOn(symbolicHotKeys: ["61": ["enabled": false]]))
        #expect(!LiveShortcut.inputSourceKeyIsOn(symbolicHotKeys: ["61": ["enabled": 0]]))
        #expect(LiveShortcut.inputSourceKeyIsOn(symbolicHotKeys: ["60": ["enabled": false]]), "only entry 61 is the next-source key")
    }

    // MARK: Review findings: a typed run end, never a sentence

    @Test func theRealLiveToolStatusStringsReadAsNothingSoOnlyTheTypedOutcomeEndsARun() {
        #expect(LiveStatusInterpreter.read("Done.").event == nil)
        #expect(LiveStatusInterpreter.read(DesktopActionGuardPolicy.changedMessage).event == nil)
        #expect(LiveStatusInterpreter.read(DesktopActionGuardPolicy.uncertainMessage).event == nil)
    }

    // MARK: Review findings: observers by token

    @Test func observersAreCalledInOrderAndRemovedByToken() {
        var list = LiveObserverList<String>()
        var calls: [String] = []
        let first = list.add { calls.append("a:" + $0) }
        let second = list.add { calls.append("b:" + $0) }
        list.notify("x")
        #expect(calls == ["a:x", "b:x"])
        list.remove(first)
        list.notify("y")
        #expect(calls == ["a:x", "b:x", "b:y"], "removing one leaves the other untouched")
        list.remove(second)
        #expect(list.isEmpty)
        list.remove(first)
        list.notify("z")
        #expect(calls.count == 3)
    }

    // MARK: Review findings: a surface for the open microphone

    @Test func aVisibleStripNeedsTheFallbackUnlessTheClosedNotchCarriesIt() {
        #expect(!LiveSurfacePolicy.needsFallbackStrip(stripVisible: true, notchAttached: true, notchClosed: true))
        #expect(LiveSurfacePolicy.needsFallbackStrip(stripVisible: true, notchAttached: true, notchClosed: false), "the notch panel is open")
        #expect(LiveSurfacePolicy.needsFallbackStrip(stripVisible: true, notchAttached: false, notchClosed: true), "notch UI is off")
        #expect(LiveSurfacePolicy.needsFallbackStrip(stripVisible: true, notchAttached: false, notchClosed: false))
        #expect(!LiveSurfacePolicy.needsFallbackStrip(stripVisible: false, notchAttached: false, notchClosed: false), "nothing to show")
    }

    // MARK: Review findings: opt-ins default off

    @Test func theWakePhraseAndTheNotchClickAreOffUnlessChosen() throws {
        let suite = NSTemporaryDirectory() + "zeus.live.optin.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var values = LiveSettingsStore.load(from: defaults)
        #expect(!values.wakeStartsLive && !values.notchClickStartsLive)
        values.wakeStartsLive = true
        values.notchClickStartsLive = true
        LiveSettingsStore.save(values, to: defaults)
        let back = LiveSettingsStore.load(from: defaults)
        #expect(back.wakeStartsLive && back.notchClickStartsLive)
    }

    // MARK: Re-review: unsupported settings load as the supported values

    @Test func aSavedEverythingReviewAndSpeculationLoadAsTheSupportedValues() throws {
        let suite = NSTemporaryDirectory() + "zeus.live.settings.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var values = LiveSettingsValues()
        values.reviewMode = .everything
        values.speculation = true
        LiveSettingsStore.save(values, to: defaults)
        let back = LiveSettingsStore.load(from: defaults)
        #expect(back.reviewMode == .sensitive, "nothing reads Everything yet, so it must not load as if it were on")
        #expect(back.speculation == false, "nothing reads Speculation yet, so it must not load as if it were on")
    }

    // MARK: Re-review: no screenshot leaves with Live stream off

    @Test func aToolResultScreenshotIsDroppedWhenLiveStreamIsOff() {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3])
        #expect(LiveToolImagePolicy.image(jpeg, streamsScreen: false) == nil)
        #expect(LiveToolImagePolicy.image(jpeg, streamsScreen: true) == jpeg)
        #expect(LiveToolImagePolicy.image(nil, streamsScreen: true) == nil)
        #expect(LiveToolImagePolicy.image(Data(), streamsScreen: true) == nil, "an empty image is no image")
    }

    // MARK: Re-review: the fallback strip sits below an open notch panel

    @Test func theFallbackStripHangsFromTheTopAndDropsBelowAnOpenNotchPanel() {
        let screen = CGRect(x: 0, y: 40, width: 1440, height: 860)
        let closed = LiveStripPlacement.frame(visibleFrame: screen, width: 320, height: 46, topInset: 0)
        #expect(closed.maxY == screen.maxY - 8)
        #expect(closed.midX == screen.midX)
        let open = LiveStripPlacement.frame(visibleFrame: screen, width: 320, height: 46, topInset: 180)
        #expect(open.maxY == screen.maxY - 8 - 180, "below the open panel, not on top of its header")
        #expect(open.midX == closed.midX)
    }

    // MARK: Re-review 2: the release goes where the press went

    @Test func theTalkKeyReleaseGoesToTheSamePathThePressTook() {
        var latch = LiveTalkKeyLatch()
        // Pressed with no microphone open (the normal talk path), and Live opened one while the key was down.
        let firstPress = latch.press(microphoneOpen: false)
        let firstRelease = latch.release(microphoneOpen: true)
        #expect(firstPress == false)
        #expect(firstRelease == false, "the press belonged to the talk path, so the release does too")
        // Pressed with Live's microphone open, and the session ended while the key was down.
        let secondPress = latch.press(microphoneOpen: true)
        let secondRelease = latch.release(microphoneOpen: false)
        #expect(secondPress)
        #expect(secondRelease, "the press belonged to Live, so the release does too")
        #expect(latch.ownedByLive == false, "released: nothing is latched")
    }
}
