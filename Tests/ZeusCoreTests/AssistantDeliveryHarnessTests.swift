import Foundation
import Testing
@testable import ZeusCore

@Suite("Assistant delivery matrix, budgets, and parity")
struct AssistantDeliveryHarnessTests {
    private func matrix() throws -> AssistantMatrixDocument { try AssistantProductMatrix.load() }

    @Test func matrixListsEveryRequiredFeature() throws {
        let document = try matrix()
        let ids = document.rows.map(\.id)
        #expect(AssistantProductMatrix.problems(in: document).isEmpty)
        for id in AssistantProductMatrix.requiredIDs {
            #expect(ids.filter { $0 == id }.count == 1)
        }
        #expect(document.rows.contains { $0.id == "F37" && $0.status == "tested" })
        #expect(document.rows.contains { $0.id == "F38" && $0.status == "blocked" && $0.evidence == "unmeasured" })
    }

    @Test func sceneProtocolLandedOnMainAndWasNotRerun() throws {
        let document = try matrix()
        let seam = try #require(document.rows.first { $0.id == "SEAM-947" })
        #expect(seam.status == "implemented")
        #expect(seam.execution == "main-module-present-not-rerun")
        #expect(seam.referenceParity == "unmeasured")
        #expect(seam.blocker.contains("634a75d1"))
        #expect(!seam.blocker.contains("not compiled"))
        #expect(document.note.contains("634a75d1"))
        #expect(document.productRule.softDigests == "void")
        #expect(document.productRule.zeusDeskPull == 754)
        let contracts = AssistantPhasePlan.snapshot(parityUnmeasured: true).first { $0.id == 2 }
        #expect(contracts?.state == AssistantPhasePlan.siblingReported)
        #expect(contracts?.note.contains("634a75d1") == true)
        #expect(contracts?.note.contains("does not compile") != true)
        let checkout = AssistantClockBridge.select(AssistantClockBridge.thisCheckout())
        #expect(checkout.source == AssistantFixtureClock.source)
    }

    @Test func guidanceLandedOnMainAndWasNotRerun() throws {
        let document = try matrix()
        let seam = try #require(document.rows.first { $0.id == "SEAM-949" })
        #expect(seam.status == "implemented")
        #expect(seam.execution == "main-module-present-not-rerun")
        #expect(seam.referenceParity == "unmeasured")
        #expect(seam.blocker.contains("c5f5263e"))
        #expect(!seam.blocker.contains("Not linked"))
        #expect(document.note.contains("c5f5263e"))
        #expect(document.productRule.softDigests == "void")
        #expect(document.productRule.zeusDesk == "hold")
        #expect(document.productRule.zeusDeskPull == 754)
        #expect(document.holds.contains { $0.pull == 754 && $0.state == "hold" && $0.note.contains("forever") })
        let desk = try #require(document.rows.first { $0.id == "SEAM-754" })
        #expect(desk.requirement == "hold")
        #expect(desk.status == "unsupported")
        #expect(desk.blocker.contains("forever"))
        let digest = try #require(document.rows.first { $0.id == "SEAM-SOFT-DIGEST" })
        #expect(digest.requirement == "void")
        #expect(digest.status == "unsupported")
        let phase = AssistantPhasePlan.snapshot(parityUnmeasured: true).first { $0.id == 6 }
        #expect(phase?.state == AssistantPhasePlan.siblingReported)
        #expect(phase?.note.contains("c5f5263e") == true)
        for id in ["F25", "F26", "F27", "F28", "F29", "F30", "F31", "F32", "F33", "F36"] {
            let row = try #require(document.rows.first { $0.id == id })
            #expect(row.execution == "main-module-present-not-rerun")
            #expect(row.status == "implemented")
            #expect(row.referenceParity == "unmeasured")
        }
    }

    @Test func noRowClaimsParityOrAMatch() throws {
        let document = try matrix()
        #expect(document.rows.allSatisfy { $0.referenceParity == "unmeasured" && $0.status != "matched" && $0.evidence != "observed" })
        #expect(document.note.contains("not re-run"))
    }

    @Test func whiteboardIsAbsentAndDeskStaysHeld() throws {
        let document = try matrix()
        #expect(!document.whiteboard.present)
        #expect(document.rows.contains { $0.id == "SEAM-whiteboard" && $0.status == "not started" })
        #expect(document.rows.contains { $0.id == "SEAM-754" && $0.status == "unsupported" })
        #expect(document.holds.contains { $0.pull == 754 && $0.state == "hold" })
        #expect(document.holds.contains { $0.pull == 944 && $0.state == "preserve" })
        #expect(document.holds.contains { $0.pull == 946 && $0.state == "preserve" })
    }

    @Test func roadsterFixtureLandedOnMainAndWasNotRerun() throws {
        let document = try matrix()
        let seam = try #require(document.rows.first { $0.id == "SEAM-950" })
        #expect(seam.status == "implemented")
        #expect(seam.execution == "main-module-present-not-rerun")
        #expect(seam.referenceParity == "unmeasured")
        #expect(seam.blocker.contains("f808aa66"))
        #expect(seam.blocker.contains("stub-pending-voice-clock"))
        #expect(document.note.contains("f808aa66"))
        #expect(PlaybackClockStub.source == "stub-pending-voice-clock")
        #expect(AssistantClockBridge.stubSource == PlaybackClockStub.source)
        let onlyStub = AssistantClockBridge.select([
            AssistantClockCandidate(source: PlaybackClockStub.source, linked: true)
        ])
        #expect(!onlyStub.authoritative)
        #expect(onlyStub.source == PlaybackClockStub.source)
        let phase = AssistantPhasePlan.snapshot(parityUnmeasured: true).first { $0.id == 5 }
        #expect(phase?.state == AssistantPhasePlan.siblingReported)
        #expect(phase?.note.contains("f808aa66") == true)
        #expect(phase?.note.contains("not re-run") == true)
        for id in ["F12", "F14", "F15", "F19", "F21", "F22"] {
            let row = try #require(document.rows.first { $0.id == id })
            #expect(row.execution == "main-module-present-not-rerun")
            #expect(row.status != "tested")
            #expect(row.referenceParity == "unmeasured")
        }
    }

    @Test func whiteboardPullsStayOffThisCheckout() throws {
        let document = try matrix()
        #expect(!document.whiteboard.present)
        #expect(document.whiteboard.note.contains("954"))
        #expect(document.whiteboard.note.contains("956"))
        #expect(document.whiteboard.note.contains("957"))
        #expect(!document.whiteboard.note.contains("None found"))
        let row = try #require(document.rows.first { $0.id == "SEAM-whiteboard" })
        #expect(row.status == "not started")
        #expect(row.execution == "absent")
        #expect(row.blocker.contains("954"))
        #expect(row.blocker.contains("956"))
        #expect(row.blocker.contains("957"))
        #expect(row.referenceParity == "unmeasured")
    }

    @Test func aStubClockCannotBecomeTheDeliveryClock() {
        let onlyStub = AssistantClockBridge.select([
            AssistantClockCandidate(source: AssistantClockBridge.stubSource, linked: true)
        ])
        #expect(!onlyStub.authoritative)
        #expect(onlyStub.source == AssistantClockBridge.stubSource)
        #expect(onlyStub.source == PlaybackClockStub.source)
        let checkout = AssistantClockBridge.select(AssistantClockBridge.thisCheckout())
        #expect(checkout.source == AssistantFixtureClock.source)
        #expect(checkout.authoritative)
    }

    @Test func speechClockWinsOverTheRoadsterStub() {
        let selected = AssistantClockBridge.select([
            AssistantClockCandidate(source: AssistantClockBridge.stubSource, linked: true),
            AssistantClockCandidate(source: AssistantClockBridge.speechSource, linked: true),
            AssistantClockCandidate(source: AssistantClockBridge.adapterSource, linked: true),
        ])
        #expect(selected.source == AssistantClockBridge.speechSource)
        #expect(selected.authoritative)
    }

    @Test func adapterFixtureClockMovesOnlyBySamples() {
        var clock = AssistantFixtureClock()
        clock.advance(bySamples: 48_000)
        #expect(clock.playheadSamples == 0)
        clock.setAudibleThrough(samples: 48_000)
        clock.advance(bySamples: 24_000)
        #expect(clock.playheadSeconds == 0.5)
        let rejected = clock.setRate(4)
        let accepted = clock.setRate(2)
        #expect(rejected == false && accepted)
        clock.advance(bySamples: 12_000)
        #expect(clock.playheadSamples == 48_000)
    }

    @Test func pauseAndBufferingHoldThePlayhead() {
        var clock = AssistantFixtureClock()
        clock.setAudibleThrough(samples: 48_000)
        clock.pause()
        clock.advance(bySamples: 48_000)
        #expect(clock.playheadSamples == 0)
        clock.resume()
        clock.setBuffering(true)
        clock.advance(bySamples: 48_000)
        #expect(clock.playheadSamples == 0)
        clock.setBuffering(false)
        clock.advance(bySamples: 48_000)
        #expect(clock.playheadSamples == 48_000)
    }

    @Test func seekDoesNotInventFramesBetween() {
        var clock = AssistantFixtureClock()
        clock.setAudibleThrough(samples: 10_000)
        clock.seek(toSamples: 50_000)
        #expect(clock.playheadSamples == 10_000)
        clock.seek(toSamples: 2_000)
        #expect(clock.playheadSamples == 2_000)
    }

    @Test func bargeInDropsTheOldGeneration() {
        var clock = AssistantFixtureClock()
        clock.setAudibleThrough(samples: 1_000)
        clock.advance(bySamples: 1_000)
        let previous = clock.generation
        clock.bargeIn()
        #expect(clock.generation != previous)
        #expect(clock.playheadSamples == 0)
        let cue = AssistantCue(id: "mark", atSeconds: 0, durationSeconds: 0.4, transient: false)
        #expect(AssistantCueEvaluator.pose(cue: cue, playhead: 0.2, generationMatches: false,
                                           timingAvailable: true, reducedMotion: false) == .dropped)
    }

    @Test func timingUnavailableDoesNotShowACue() {
        let cue = AssistantCue(id: "mark", atSeconds: 0, durationSeconds: 0.4, transient: false)
        #expect(AssistantCueEvaluator.pose(cue: cue, playhead: 0.2, generationMatches: true,
                                           timingAvailable: false, reducedMotion: false) == .timingUnavailable)
    }

    @Test func reducedMotionHoldsWithoutTravel() {
        let cue = AssistantCue(id: "stroke", atSeconds: 0, durationSeconds: 0.4, transient: true)
        #expect(AssistantCueEvaluator.pose(cue: cue, playhead: 0.1, generationMatches: true,
                                           timingAvailable: true, reducedMotion: true) == .holding)
        #expect(AssistantStrokeMotion.progress(time: 0.1, start: 0, duration: 0.4, reducedMotion: true) == 1)
    }

    @Test func aLateTransientIsSkipped() {
        let transient = AssistantCue(id: "pulse", atSeconds: 0, durationSeconds: 0.2, transient: true)
        let hold = AssistantCue(id: "frame", atSeconds: 0, durationSeconds: 0.2, transient: false)
        #expect(AssistantCueEvaluator.pose(cue: transient, playhead: 0.5, generationMatches: true,
                                           timingAvailable: true, reducedMotion: false) == .skippedLate)
        #expect(AssistantCueEvaluator.pose(cue: hold, playhead: 0.5, generationMatches: true,
                                           timingAvailable: true, reducedMotion: false) == .holding)
        if case .showing(let progress) = AssistantCueEvaluator.pose(cue: transient, playhead: 0.1, generationMatches: true,
                                                                     timingAvailable: true, reducedMotion: false) {
            #expect(progress > 0 && progress < 1)
        } else {
            Issue.record("expected a showing pose")
        }
    }

    @Test func fakeClockCueErrorMeetsTheFiftyMillisecondBudget() {
        let errors = Array(repeating: 0.030, count: 40)
        #expect(AssistantTimingBudget.meetsFakeClockBudget(errors))
        let summary = AssistantTimingBudget.distribution(errors)
        #expect(summary?.p95 == 0.030)
        #expect(summary?.preliminary == false)
    }

    @Test func aFiftyOneMillisecondSeriesFailsTheBudget() {
        let errors = Array(repeating: 0.010, count: 9) + [0.051]
        #expect(!AssistantTimingBudget.meetsFakeClockBudget(errors))
        #expect(AssistantTimingBudget.distribution(errors)?.p95 == 0.051)
    }

    @Test func aSmallSampleIsPreliminary() {
        let errors = Array(repeating: 0.010, count: 9)
        #expect(AssistantTimingBudget.distribution(errors)?.preliminary == true)
        #expect(!AssistantTimingBudget.meetsFakeClockBudget(errors))
        #expect(!AssistantTimingBudget.meetsAcknowledgement(errors))
    }

    @Test func acknowledgementAndFrameBudgetsRejectOverruns() {
        let fast = Array(repeating: 0.040, count: 12)
        let slow = Array(repeating: 0.150, count: 12)
        #expect(AssistantTimingBudget.meetsAcknowledgement(fast))
        #expect(!AssistantTimingBudget.meetsAcknowledgement(slow))
        #expect(AssistantTimingBudget.meetsControlled60Hz(Array(repeating: 0.016, count: 12)))
        #expect(!AssistantTimingBudget.meetsControlled60Hz(Array(repeating: 0.020, count: 12)))
        #expect(AssistantTimingBudget.meetsFirstVisibleSlack(0.100))
        #expect(!AssistantTimingBudget.meetsFirstVisibleSlack(0.101))
        #expect(AssistantTimingBudget.meetsPhraseOnsetSlack(0.250))
        #expect(!AssistantTimingBudget.meetsPhraseOnsetSlack(0.251))
    }

    @Test func aHigherRefreshReportsItsOwnMissedFrames() {
        let frames = Array(repeating: 0.010, count: 8)
        #expect(AssistantTimingBudget.missedFrames(frames, refreshHz: 120) == 8)
        #expect(AssistantTimingBudget.missedFrames(frames, refreshHz: 60) == 0)
        #expect(AssistantTimingBudget.missedFrames(frames, refreshHz: 0) == nil)
        #expect(AssistantTimingBudget.refreshFrameSeconds(60) == 1.0 / 60.0)
    }

    @Test func composerGeometryBudgetPassesAndFails() {
        #expect(ComposerGeometryBudget.meets(ComposerGeometryError(edgeErrors: [1, 2, 3], cornerRadiusDifference: 1)))
        #expect(!ComposerGeometryBudget.meets(ComposerGeometryError(edgeErrors: [1, 2, 7], cornerRadiusDifference: 1)))
        #expect(!ComposerGeometryBudget.meets(ComposerGeometryError(edgeErrors: [1, 2, 3], cornerRadiusDifference: 5)))
        #expect(!ComposerGeometryBudget.meets(ComposerGeometryError(edgeErrors: [], cornerRadiusDifference: 0)))
        #expect(ComposerGeometryBudget.median([1, 2, 3, 4]) == 2.5)
    }

    @Test func strokeEasingStaysInsideZeroToOne() {
        #expect(AssistantStrokeMotion.ease(0) == 0)
        #expect(AssistantStrokeMotion.ease(1) == 1)
        #expect(AssistantStrokeMotion.ease(0.5) == 0.5)
        #expect(AssistantStrokeMotion.ease(2) == 1)
        #expect(AssistantStrokeMotion.ease(-1) == 0)
        #expect(AssistantStrokeMotion.strokeIsInsideProposedRange(0.400))
        #expect(!AssistantStrokeMotion.strokeIsInsideProposedRange(0.200))
        let progress = AssistantStrokeMotion.progress(time: 0.2, start: 0, duration: 0.4, reducedMotion: false)
        #expect(progress > 0 && progress < 1)
    }

    @Test func missingLatencyStagesStayNil() {
        let report = LatencyReport.summarize([LatencySample(stage: "cueError", seconds: 0.02)])
        #expect(report.count == AssistantTimingBudget.latencyStages.count)
        #expect(report.first { $0.stage == "cueError" }?.distribution?.count == 1)
        #expect(report.first { $0.stage == "gpu" }?.distribution == nil)
        #expect(report.first { $0.stage == "memory" }?.distribution == nil)
        #expect(!MeasurementConditions.notADevice.devicePercentile)
    }

    @Test func parityWithoutAuthorizationIsUnmeasured() {
        let report = AssistantParityStudy.study(.none)
        #expect(report.verdict == AssistantParityStudy.unmeasured)
        #expect(report.deltas.isEmpty)
        #expect(!report.claimParity)
        #expect(!report.exactClone)
        let unauthorized = ParityStudyInput(
            authorized: false, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: [take(1, reference: 1, zeus: 1.1)], conditions: .notADevice)
        #expect(AssistantParityStudy.study(unauthorized).verdict == AssistantParityStudy.unmeasured)
    }

    @Test func parityAlignsBySemanticBeatNotRawTime() {
        let first = ParityTake(index: 1, reference: [
            ParityAnnotation(beatID: "rampDeparture", onsetSeconds: 1.0),
            ParityAnnotation(beatID: "landing", onsetSeconds: nil),
        ], zeus: [ParityAnnotation(beatID: "rampDeparture", onsetSeconds: 1.2)])
        let second = ParityTake(index: 2, reference: [
            ParityAnnotation(beatID: "rampDeparture", onsetSeconds: 10.0),
        ], zeus: [ParityAnnotation(beatID: "rampDeparture", onsetSeconds: 10.2)])
        let input = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: [first, second], conditions: .notADevice, recordingsAttested: true)
        let report = AssistantParityStudy.study(input)
        let departures = report.deltas.filter { $0.beatID == "rampDeparture" }
        #expect(departures.count == 2)
        for delta in departures {
            #expect(abs((delta.deltaSeconds ?? 99) - 0.2) < 0.000_001)
        }
        #expect(report.deltas.contains { $0.beatID == "landing" && $0.deltaSeconds == nil })
        #expect(report.missingBeats == 1)
        #expect(report.preliminary)
        #expect(!report.claimParity)
    }

    @Test func tenRepetitionsStayMeasurementsWithoutACloneClaim() {
        let takes = (1...10).map { take($0, reference: 1.0, zeus: 1.04) }
        let input = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: takes, conditions: .notADevice, recordingsAttested: true)
        let report = AssistantParityStudy.study(input)
        #expect(report.verdict == AssistantParityStudy.measured)
        #expect(!report.preliminary)
        #expect(!report.exactClone)
        #expect(!report.claimParity)
        #expect(report.uncertainty.contains("does not infer"))
    }

    @Test func fewerThanTenRepetitionsStayPreliminary() {
        let takes = (1...9).map { take($0, reference: 1.0, zeus: 1.04) }
        let input = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: takes, conditions: .notADevice, recordingsAttested: true)
        #expect(AssistantParityStudy.study(input).preliminary)
    }

    @Test func generatedImagesStayOffWithoutConsent() {
        var flags = AssistantProductFlags(generatedImages: true, generatedImageConsent: true)
        #expect(!flags.sanitized().allowsGeneratedImage)
        flags.generatedImageSpendApproved = true
        #expect(flags.sanitized().allowsGeneratedImage)
        flags.generatedImageConsent = false
        #expect(!flags.allowsGeneratedImage)
    }

    @Test func cameraAndZeusDeskStayOff() {
        let flags = AssistantProductFlags(cameraForScreenAssistance: true, zeusDesk: true).sanitized()
        #expect(!flags.cameraForScreenAssistance)
        #expect(!flags.zeusDesk)
        #expect(!AssistantProductFlags.productDefaults.systemAudio)
        #expect(!AssistantProductFlags.productDefaults.continuousCapture)
    }

    @Test func hardeningCannotPassWhileParityIsUnmeasured() {
        let phases = AssistantPhasePlan.snapshot(parityUnmeasured: true)
        #expect(phases.count == 8)
        #expect(phases.first { $0.id == 8 }?.state == AssistantPhasePlan.blocked)
        #expect(!AssistantPhasePlan.hardeningPassed(phases, parityUnmeasured: true))
        let forced = phases.map { phase in
            phase.id == 8
                ? AssistantPhaseSnapshot(id: 8, name: phase.name, state: AssistantPhasePlan.contractTested, note: phase.note)
                : phase
        }
        let accepted = AssistantPhasePlan.accepting(forced, parityUnmeasured: true)
        #expect(accepted.first { $0.id == 8 }?.state == AssistantPhasePlan.blocked)
        #expect(AssistantPhasePlan.hardeningPassed(phases, parityUnmeasured: false) == false)
        let measured = AssistantPhasePlan.snapshot(parityUnmeasured: false)
        #expect(AssistantPhasePlan.hardeningPassed(measured, parityUnmeasured: false))
    }

    @Test func buildingBlocksLeaveUnselectedPackagesOut() {
        let names = Set(AssistantBuildingBlocks.blocks.filter { !$0.integrate }.map(\.name))
        #expect(names.contains("LiveKit Agents"))
        #expect(names.contains("Three.js"))
        #expect(names.contains("Excalidraw"))
        #expect(names.contains("OBS Studio"))
        #expect(AssistantBuildingBlocks.newlyAddedPackages.isEmpty)
        #expect(AssistantBuildingBlocks.blocks.contains { $0.name == "FluidAudio" && $0.integrate })
        #expect(AssistantBuildingBlocks.blocks.contains { $0.name == "Argmax WhisperKit" && $0.integrate })
    }

    @Test func deliveryRecordCoversTheTenSections() throws {
        let report = AssistantDeliveryHarness.report()
        #expect(report.sections.map(\.index) == Array(1...10))
        #expect(report.sections.first { $0.index == 9 }?.state == "unmeasured")
        #expect(report.truthfulDeliveryRecorded)
        #expect(!report.productDeviceAcceptance)
        #expect(!report.devicePercentile)
        #expect(!report.claimParity)
        #expect(!report.exactClone)
        #expect(report.clockSource == AssistantFixtureClock.source)
        #expect(report.matrixProblems.isEmpty)
        #expect(report.observedTestResult == "not run")
        let document = try matrix()
        #expect(document.rows.first { $0.id == "F38" }?.status == "blocked")
    }

    @Test func anObservedPassDoesNotClearBlockedRows() throws {
        let report = AssistantDeliveryHarness.report(observedTestResult: "portable assistant-delivery passed")
        #expect(report.observedTestResult == "portable assistant-delivery passed")
        #expect(!report.productDeviceAcceptance)
        #expect(report.parityVerdict == AssistantParityStudy.unmeasured)
        let document = try matrix()
        #expect(document.rows.first { $0.id == "F38" }?.status == "blocked")
        #expect(document.rows.first { $0.id == "F19" }?.status == "unsupported")
        #expect(report.truthfulDeliveryRecorded)
    }

    @Test func generalExplainIsRequiredAndTheGoldenFixturesAreNotTheProduct() throws {
        let document = try matrix()
        #expect(document.productRule.generalExplain == "required")
        #expect(document.productRule.generalExplainId == "REQ-EXPLAIN")
        #expect(document.productRule.goldenFixtures == ["F22", "F23"])
        #expect(document.productRule.softDigests == "void")
        #expect(document.productRule.zeusDesk == "hold")
        #expect(document.productRule.zeusDeskPull == 754)
        let explain = try #require(document.rows.first { $0.id == "REQ-EXPLAIN" })
        #expect(explain.requirement == "required")
        #expect(explain.implementationPath.contains("ExplainShowcase"))
        #expect(document.rows.first { $0.id == "F22" }?.requirement == "golden-fixture")
        #expect(document.rows.first { $0.id == "F23" }?.requirement == "golden-fixture")
        #expect(document.rows.first { $0.id == "SEAM-SOFT-DIGEST" }?.requirement == "void")
        #expect(document.rows.first { $0.id == "SEAM-SOFT-DIGEST" }?.status == "unsupported")
        #expect(document.rows.first { $0.id == "SEAM-754" }?.requirement == "hold")
        #expect(AssistantProductMatrix.problems(in: document).isEmpty)
        var optional = document
        optional.productRule.generalExplain = "optional"
        #expect(AssistantProductMatrix.problems(in: optional).contains("general explain must be required"))
        var promoted = document
        if let index = promoted.rows.firstIndex(where: { $0.id == "F22" }) {
            promoted.rows[index].requirement = "required"
        }
        #expect(AssistantProductMatrix.problems(in: promoted).contains("F22 golden fixture"))
    }

    @Test func referenceParityRowMustStayBlocked() throws {
        var document = try matrix()
        guard let index = document.rows.firstIndex(where: { $0.id == "F38" }) else {
            Issue.record("missing F38")
            return
        }
        document.rows[index].status = "not started"
        #expect(AssistantProductMatrix.problems(in: document).contains("F38 must stay unmeasured and blocked"))
        document.rows[index].status = "blocked"
        document.rows[index].evidence = "proposed"
        #expect(AssistantProductMatrix.problems(in: document).contains("F38 must stay unmeasured and blocked"))
    }

    @Test func aSecretInTheObservedResultIsRejected() {
        let report = AssistantDeliveryHarness.report(observedTestResult: "sk-live-token")
        #expect(report.secretsInReport)
        #expect(!report.truthfulDeliveryRecorded)
    }

    @Test func nonfiniteSamplesDoNotMeetABudget() {
        #expect(!AssistantTimingBudget.meetsFakeClockBudget([.nan, .infinity, -.infinity]))
        #expect(AssistantTimingBudget.distribution([.nan]) == nil)
        #expect(AssistantTimingBudget.percentile([], fraction: 0.95) == nil)
        #expect(!AssistantTimingBudget.meetsControlled60Hz([0.0168, 0.0168, 0.0168, 0.0168, 0.0168,
                                                             0.0168, 0.0168, 0.0168, 0.0168, 0.0168]))
        #expect(AssistantTimingBudget.meetsControlled60Hz(Array(repeating: 0.0167, count: 10)))
    }

    @Test func negativeSeekAndUnavailableTimingHoldThePlayhead() {
        var clock = AssistantFixtureClock()
        clock.setAudibleThrough(samples: 4_000)
        clock.advance(bySamples: 1_000)
        clock.seek(toSamples: -5)
        #expect(clock.playheadSamples == 1_000)
        clock.setTimingAvailable(false)
        clock.advance(bySamples: 1_000)
        #expect(clock.playheadSamples == 1_000)
        let cue = AssistantCue(id: "mark", atSeconds: 1, durationSeconds: 0.2, transient: false)
        #expect(AssistantCueEvaluator.pose(cue: cue, playhead: 0, generationMatches: true,
                                           timingAvailable: true, reducedMotion: false) == .waiting)
    }

    @Test func anEmptyRecordingPathStaysUnmeasured() {
        let input = ParityStudyInput(
            authorized: true, referenceRecordingPath: "", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: [take(1, reference: 1, zeus: 1)], conditions: .notADevice)
        let report = AssistantParityStudy.study(input)
        #expect(report.verdict == AssistantParityStudy.unmeasured)
        #expect(report.deltas.isEmpty)
    }

    @Test func theMeasurementHookKeepsFixtureResultsOffTheDevicePercentile() throws {
        let hook = AssistantMeasurementHook(
            cueErrors: Array(repeating: 0.02, count: 12),
            acknowledgement: Array(repeating: 0.04, count: 12),
            frameSeconds: Array(repeating: 0.016, count: 12),
            geometry: ComposerGeometryError(edgeErrors: [1, 2, 2], cornerRadiusDifference: 1),
            latency: [LatencySample(stage: "cancellationLatency", seconds: 0.03)])
        let verdict = hook.verdict()
        #expect(verdict.fakeClockPass && verdict.acknowledgementPass && verdict.framePass)
        #expect(verdict.geometryPass == true)
        #expect(!verdict.devicePercentile)
        #expect(!verdict.preliminary)
        #expect(verdict.latency.first { $0.stage == "cpu" }?.distribution == nil)
        var named = hook
        named.conditions = MeasurementConditions(hardware: "test-mac", operatingSystem: "macOS",
                                                  displayScale: "2x", refreshHz: 60, provider: "fixture", network: "none")
        named.sampledOnDevice = true
        #expect(!named.verdict().devicePercentile)
        named.conditions = MeasurementConditions(hardware: "lab-host", operatingSystem: "fixture",
                                                  displayScale: "1x", refreshHz: 60, provider: "fixture", network: "none")
        #expect(!named.verdict().devicePercentile)
        let sections = AssistantSpecChecklist.evaluate(
            report: AssistantDeliveryHarness.report(), matrix: try matrix(), hook: named)
        #expect(sections.first { $0.section == "23" }?.deviceProven == false)
    }

    @Test func totosAndMacHostsStayUnmeasured() {
        let takes = (1...10).map { take($0, reference: 1, zeus: 1.02) }
        let totos = MeasurementConditions(hardware: "Totos", operatingSystem: "fixture",
                                          displayScale: "2x", refreshHz: 60, provider: "fixture", network: "none")
        let input = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: takes, conditions: totos)
        let report = AssistantParityStudy.study(input)
        #expect(report.verdict == AssistantParityStudy.unmeasured)
        #expect(report.deltas.isEmpty)
        #expect(!report.claimParity)
        #expect(AssistantProofHost.isForbidden(hardware: "studio", operatingSystem: "macOS"))
    }

    @Test func anUnattestedPathStaysUnmeasured() {
        let input = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: [take(1, reference: 1, zeus: 1.1)], conditions: .notADevice)
        let report = AssistantParityStudy.study(input)
        #expect(report.verdict == AssistantParityStudy.unmeasured)
        #expect(report.deltas.isEmpty)
        #expect(!AssistantCIRecord.selfMerge)
        #expect(!AssistantCIRecord.isDeliveryProof(AssistantCICheck(name: "app", state: "passed", host: "macos-15")))
        #expect(AssistantCIRecord.isLinuxPass(AssistantCICheck(name: "extension", state: "passed", host: "ubuntu-latest")))
        #expect(!AssistantCIRecord.isLinuxPass(AssistantCICheck(name: "feature-map", state: "queued", host: "ubuntu-latest")))
        #expect(!AssistantCIRecord.isLinuxPass(AssistantCICheck(name: "app", state: "passed", host: "")))
        #expect(!AssistantCIRecord.isLinuxPass(AssistantCICheck(name: "app", state: "passed", host: "darwin")))
        let duplicated = ParityTake(index: 1, reference: [
            ParityAnnotation(beatID: "thrust", onsetSeconds: 1),
            ParityAnnotation(beatID: "thrust", onsetSeconds: 2),
        ], zeus: [ParityAnnotation(beatID: "thrust", onsetSeconds: 1.1)])
        let attested = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: [duplicated], conditions: .notADevice, recordingsAttested: true)
        let compared = AssistantParityStudy.study(attested)
        #expect(compared.deltas.contains { $0.beatID == "thrust" && $0.deltaSeconds == nil })
        #expect(compared.missingBeats == 1)
    }

    @Test func tenEmptyTakesStayUnmeasured() {
        let takes = (1...10).map { ParityTake(index: $0, reference: [], zeus: []) }
        let input = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: takes, conditions: .notADevice, recordingsAttested: true)
        let study = AssistantParityStudy.study(input)
        #expect(study.verdict == AssistantParityStudy.unmeasured)
        #expect(study.preliminary)
        #expect(study.deltas.isEmpty)
        #expect(!study.claimParity)
        let report = AssistantDeliveryHarness.report(parity: input)
        #expect(report.sections.first { $0.index == 9 }?.state == "unmeasured")
        #expect(!report.truthfulDeliveryRecorded)
    }

    @Test func aGeneralExplainSubjectStaysRequired() {
        #expect(AssistantExplainScope.satisfiesRequiredExplain("explain how photosynthesis works"))
        #expect(!AssistantExplainScope.satisfiesRequiredExplain("explain how a Tesla Roadster could appear to fly"))
        #expect(!AssistantExplainScope.satisfiesRequiredExplain("Message Zeus"))
        #expect(!AssistantExplainScope.satisfiesRequiredExplain("explain"))
    }

    @Test func specSectionsTwentyTwoThroughTwentySevenAreAddressed() throws {
        let document = try matrix()
        let report = AssistantDeliveryHarness.report()
        let sections = AssistantSpecChecklist.evaluate(report: report, matrix: document, hook: AssistantMeasurementHook())
        #expect(AssistantSpecChecklist.sectionsAddressed(sections))
        #expect(sections.allSatisfy { !$0.deviceProven })
    }

    @Test func aPreliminaryStudyDoesNotFinishSectionNineOrPhaseEight() {
        let takes = (1...2).map { take($0, reference: 1.0, zeus: 1.04) }
        let input = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: takes, conditions: .notADevice, recordingsAttested: true)
        let study = AssistantParityStudy.study(input)
        #expect(study.verdict == AssistantParityStudy.measured)
        #expect(study.preliminary)
        #expect(!study.comparisonRecorded)
        #expect(!study.claimParity)
        #expect(!study.exactClone)
        let report = AssistantDeliveryHarness.report(parity: input)
        #expect(report.sections.first { $0.index == 9 }?.state == "unmeasured")
        #expect(report.sections.first { $0.index == 10 }?.detail.contains("8:blocked") == true)
        #expect(report.truthfulDeliveryRecorded)
        #expect(!report.productDeviceAcceptance)
    }

    @Test func aStudyWithoutSystemAudioConsentStaysUnmeasured() {
        let takes = (1...10).map { take($0, reference: 1.0, zeus: 1.04) }
        let input = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: false, takes: takes, conditions: .notADevice, recordingsAttested: true)
        let study = AssistantParityStudy.study(input)
        #expect(study.verdict == AssistantParityStudy.unmeasured)
        #expect(study.preliminary)
        #expect(study.deltas.isEmpty)
        #expect(!study.comparisonRecorded)
        #expect(!study.claimParity)
        #expect(study.uncertainty.contains("consent"))
        let report = AssistantDeliveryHarness.report(parity: input)
        #expect(report.sections.first { $0.index == 9 }?.state == "unmeasured")
        #expect(report.sections.first { $0.index == 10 }?.detail.contains("8:blocked") == true)
        #expect(!report.devicePercentile)
    }

    @Test func aMeasuredStudyStillRefusesACloneClaim() {
        let takes = (1...10).map { take($0, reference: 2, zeus: 2.05) }
        let input = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: takes, conditions: .notADevice, recordingsAttested: true)
        let report = AssistantDeliveryHarness.report(parity: input)
        #expect(report.parityVerdict == AssistantParityStudy.measured)
        #expect(report.sections.first { $0.index == 9 }?.state == "measured")
        #expect(report.sections.first { $0.index == 10 }?.detail.contains("8:blocked") == true)
        #expect(!report.claimParity)
        #expect(!report.exactClone)
        #expect(!report.productDeviceAcceptance)
        #expect(report.truthfulDeliveryRecorded)
    }

    @Test func signedCueErrorsUseAbsoluteError() {
        let early = Array(repeating: -0.051, count: 10)
        let inside = Array(repeating: -0.030, count: 10)
        let edge = Array(repeating: -0.050, count: 10)
        #expect(!AssistantTimingBudget.meetsFakeClockBudget(early))
        #expect(AssistantTimingBudget.meetsFakeClockBudget(inside))
        #expect(AssistantTimingBudget.meetsFakeClockBudget(edge))
        let negativeTime = Array(repeating: -0.01, count: 12)
        #expect(!AssistantTimingBudget.meetsAcknowledgement(negativeTime))
        #expect(!AssistantTimingBudget.meetsControlled60Hz(negativeTime))
        #expect(!ComposerGeometryBudget.meets(
            ComposerGeometryError(edgeErrors: [1, -7, 2], cornerRadiusDifference: 1)))
        #expect(ComposerGeometryBudget.meets(
            ComposerGeometryError(edgeErrors: [1, -2, 3], cornerRadiusDifference: -4)))
    }

    @Test func aBlankOrIdenticalRecordingPathStaysUnmeasured() {
        let takes = (1...10).map { take($0, reference: 1.0, zeus: 1.02) }
        let blank = ParityStudyInput(
            authorized: true, referenceRecordingPath: "   ", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: takes, conditions: .notADevice, recordingsAttested: true)
        let same = ParityStudyInput(
            authorized: true, referenceRecordingPath: " /tmp/both.mov ", zeusRecordingPath: "/tmp/both.mov",
            systemAudioConsent: true, takes: takes, conditions: .notADevice, recordingsAttested: true)
        #expect(AssistantParityStudy.study(blank).verdict == AssistantParityStudy.unmeasured)
        #expect(AssistantParityStudy.study(blank).deltas.isEmpty)
        #expect(AssistantParityStudy.study(same).verdict == AssistantParityStudy.unmeasured)
        #expect(!AssistantParityStudy.study(same).comparisonRecorded)
        let report = AssistantDeliveryHarness.report(parity: same)
        #expect(report.sections.first { $0.index == 9 }?.state == "unmeasured")
        #expect(report.sections.first { $0.index == 10 }?.detail.contains("8:blocked") == true)
    }

    @Test func aBlankBeatIdIsNotAPairedMeasurement() {
        let blankTakes = (1...10).map { index in
            ParityTake(index: index,
                       reference: [ParityAnnotation(beatID: "  ", onsetSeconds: 1)],
                       zeus: [ParityAnnotation(beatID: "\n", onsetSeconds: 1)])
        }
        let blanks = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: blankTakes, conditions: .notADevice, recordingsAttested: true)
        let blankStudy = AssistantParityStudy.study(blanks)
        #expect(blankStudy.verdict == AssistantParityStudy.unmeasured)
        #expect(blankStudy.deltas.isEmpty)
        #expect(blankStudy.missingBeats == 10)
        let padded = ParityTake(index: 1,
                                reference: [ParityAnnotation(beatID: " thrust ", onsetSeconds: 1)],
                                zeus: [ParityAnnotation(beatID: "thrust", onsetSeconds: 1.2)])
        let negative = ParityTake(index: 2,
                                  reference: [ParityAnnotation(beatID: "landing", onsetSeconds: -0.1)],
                                  zeus: [ParityAnnotation(beatID: "landing", onsetSeconds: -0.1)])
        let mixed = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: [padded, negative], conditions: .notADevice, recordingsAttested: true)
        let study = AssistantParityStudy.study(mixed)
        #expect(study.deltas.contains { $0.beatID == "thrust" && abs(($0.deltaSeconds ?? 99) - 0.2) < 0.000_001 })
        #expect(study.deltas.contains { $0.beatID == "landing" && $0.deltaSeconds == nil })
        #expect(study.preliminary)
        #expect(!study.claimParity)
    }

    @Test func annotationMathDoesNotFinishPhaseEight() {
        let takes = (1...10).map { take($0, reference: 2, zeus: 2.05) }
        let input = ParityStudyInput(
            authorized: true, referenceRecordingPath: "/tmp/reference.mov", zeusRecordingPath: "/tmp/zeus.mov",
            systemAudioConsent: true, takes: takes, conditions: .notADevice, recordingsAttested: true)
        let closed = AssistantPhasePlan.deliveryPhases(filesOpened: false, comparisonRecorded: true)
        #expect(closed.first { $0.id == 8 }?.state == AssistantPhasePlan.blocked)
        let opened = AssistantPhasePlan.deliveryPhases(filesOpened: true, comparisonRecorded: true)
        #expect(opened.first { $0.id == 8 }?.state == AssistantPhasePlan.contractTested)
        let report = AssistantDeliveryHarness.report(parity: input)
        #expect(report.parityVerdict == AssistantParityStudy.measured)
        #expect(report.sections.first { $0.index == 9 }?.state == "measured")
        #expect(report.sections.first { $0.index == 10 }?.detail.contains("8:blocked") == true)
        #expect(report.truthfulDeliveryRecorded)
        #expect(!report.claimParity)
        #expect(!report.exactClone)
    }

    @Test func aLinuxPassDoesNotNameMacOrTotos() {
        #expect(AssistantCIRecord.isLinuxPass(AssistantCICheck(name: "extension", state: "passed", host: "ubuntu-latest")))
        #expect(!AssistantCIRecord.isLinuxPass(AssistantCICheck(name: "app", state: "passed", host: "ubuntu-macos")))
        #expect(!AssistantCIRecord.isLinuxPass(AssistantCICheck(name: "app", state: "passed", host: "linux-totos")))
        #expect(!AssistantCIRecord.isDeliveryProof(AssistantCICheck(name: "extension", state: "passed", host: "ubuntu-latest")))
    }

    private func take(_ index: Int, reference: Double, zeus: Double) -> ParityTake {
        ParityTake(index: index,
                   reference: [ParityAnnotation(beatID: "thrust", onsetSeconds: reference)],
                   zeus: [ParityAnnotation(beatID: "thrust", onsetSeconds: zeus)])
    }
}
