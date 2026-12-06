import CoreGraphics
import Testing
@testable import ZeusCore

@Suite struct ComposerOutlineFixtureTests {
    private let display = GuidanceDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), backingScale: 1, refreshHz: 60)
    private var layout: GuidanceDisplayLayout { GuidanceDisplayLayout(displays: [display]) }

    @Test func outlineHugsTheComposerInsideTheBudgetAndDoesNotSend() throws {
        let grounding = try grounded(rect: CGRect(x: 400, y: 80, width: 420, height: 44), source: .accessibility)
        let plan = try #require(ComposerOutlineFixture.plan(grounding: grounding, layout: layout, reduceMotion: false))
        #expect(plan.draws && plan.clickThrough && !plan.sendsMessage)
        #expect(plan.policy.windowChrome.movesToActiveSpace && !plan.policy.windowChrome.joinsEverySpace)
        #expect(!plan.grounding.actionableClick)
        #expect(plan.policy.hitTargets.isEmpty)
        #expect(plan.measurement.passesBudget)
        #expect(plan.measurement.medianEdgeDeviationPt <= 3)
        #expect(plan.measurement.maxEdgeDeviationPt <= 6)
        #expect(plan.measurement.cornerRadiusDifferencePt <= 4)
        #expect(abs(plan.measurement.medianEdgeDeviationPt - 3) < 0.001)
        #expect(abs(plan.measurement.cornerRadiusDifferencePt - 3) < 0.001)
        #expect(plan.store.frames.map(\.id) == ["composer-frame"])
        #expect(plan.store.pills.map(\.id) == ["composer-pill"])
        #expect(plan.store.pills.first?.text == "Message Zeus")
        #expect(plan.capture.excludesOverlay && !plan.capture.imageBacked)
        #expect(plan.capture.sourceKind == .boundsOnly)
        #expect(plan.receipt.contains("source=accessibility"))
        #expect(plan.receipt.contains("sendsMessage=false"))
        #expect(!plan.pill.coversTarget)
        let pill = try #require(plan.pill.overlayRect)
        let target = try #require(GuidanceCoordinates.convert(rect: grounding.desktopRect, from: .desktop, to: .overlay,
                                                              layout: layout, context: GuidanceMapContext(displayID: 1)))
        #expect(!GuidanceGeometry.overlaps(pill, target))
        #expect(!GuidanceGeometry.overlaps(CGRect(x: 0, y: 0, width: 10, height: 4), CGRect(x: 10, y: 0, width: 4, height: 4)))
        #expect(pill.maxY <= target.minY - 8 + 0.01 || pill.minY >= target.maxY + 8 - 0.01 || pill.minX >= target.maxX + 8 - 0.01 || pill.maxX <= target.minX - 8 + 0.01)
    }

    @Test func oneXAndTwoXKeepTheSameLogicalOutline() throws {
        let grounding = try grounded(rect: CGRect(x: 100, y: 100, width: 300, height: 44), source: .appProvided)
        let sharp = GuidanceDisplay(id: 1, frame: display.frame, backingScale: 2)
        let plan1 = try #require(ComposerOutlineFixture.plan(grounding: grounding, layout: layout, reduceMotion: true))
        let plan2 = try #require(ComposerOutlineFixture.plan(grounding: grounding, layout: GuidanceDisplayLayout(displays: [sharp]), reduceMotion: true))
        #expect(plan1.slices[0].overlayRect == plan2.slices[0].overlayRect)
        #expect(abs(plan2.slices[0].physicalPixelWidth - plan1.slices[0].physicalPixelWidth * 2) < 0.001)
        #expect(plan1.measurement.passesBudget && plan2.measurement.passesBudget)
    }

    @Test func negativeOriginAndMovedWindowReacquire() throws {
        let left = GuidanceDisplay(id: 2, frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080), backingScale: 2)
        let layout = GuidanceDisplayLayout(displays: [display, left])
        let firstRect = CGRect(x: -800, y: 120, width: 360, height: 44)
        var grounding = try grounded(rect: firstRect, source: .accessibility, displayID: 2, capture: 1, layoutRevision: layout.revision)
        let plan = try #require(ComposerOutlineFixture.plan(grounding: grounding, layout: layout, reduceMotion: false))
        #expect(plan.slices.allSatisfy { $0.displayID == 2 })
        #expect(plan.measurement.passesBudget)
        grounding.desktopRect = firstRect.offsetBy(dx: 50, dy: 0)
        grounding.captureRevision = 2
        let update = ComposerOutlineFixture.reconcile(plan: plan, latest: grounding, layout: layout, reduceMotion: false)
        guard case .reacquire(let next) = update else {
            Issue.record("expected reacquire")
            return
        }
        #expect(abs(next.grounding.desktopRect.minX - firstRect.minX - 50) < 0.001)
        #expect(next.measurement.passesBudget)
        #expect(ComposerOutlineFixture.reconcile(plan: next, latest: next.grounding, layout: layout, reduceMotion: false) == .keep)
    }

    @Test func aControlNearTheTopPutsThePillBelowAndAFullScreenControlDropsThePill() throws {
        let top = try grounded(rect: CGRect(x: 40, y: 1036, width: 300, height: 40), source: .appProvided)
        let topPlan = try #require(ComposerOutlineFixture.plan(grounding: top, layout: layout, reduceMotion: true))
        let topTarget = try #require(GuidanceCoordinates.convert(rect: top.desktopRect, from: .desktop, to: .overlay, layout: layout, context: GuidanceMapContext(displayID: 1)))
        let topPill = try #require(topPlan.pill.overlayRect)
        #expect(topPill.minY >= topTarget.maxY)
        #expect(!GuidanceGeometry.overlaps(topPill, topTarget))

        let filled = try grounded(rect: CGRect(x: 8, y: 8, width: 1904, height: 1064), source: .appProvided)
        let filledPlan = try #require(ComposerOutlineFixture.plan(grounding: filled, layout: layout, reduceMotion: true))
        #expect(filledPlan.pill.overlayRect == nil)
        #expect(filledPlan.pill.accessibleFallback.contains("Message Zeus"))
    }

    @Test func anOutlineThatCrossesTheScreenEdgeIsClippedPerDisplay() throws {
        let right = GuidanceDisplay(id: 4, frame: CGRect(x: 1920, y: 0, width: 1440, height: 900), backingScale: 2)
        let layout = GuidanceDisplayLayout(displays: [display, right])
        let grounding = try grounded(rect: CGRect(x: 1800, y: 200, width: 400, height: 44), source: .accessibility)
        let plan = try #require(ComposerOutlineFixture.plan(grounding: grounding, layout: layout, reduceMotion: true))
        #expect(plan.slices.map(\.displayID) == [1, 4])
        #expect(plan.slices.allSatisfy { $0.overlayRect.maxX <= ($0.displayID == 1 ? 1920 : 1440) + 0.01 })
        #expect(plan.slices[0].backingScale == 1)
        #expect(plan.slices[1].backingScale == 2)
        #expect(plan.measurement.passesBudget)
        #expect(plan.store.frames.map(\.id).sorted() == ["composer-frame-1", "composer-frame-4"])
    }

    @Test func staleDisplayLossAndDisagreementClearInsteadOfLingering() throws {
        let grounding = try grounded(rect: CGRect(x: 200, y: 80, width: 300, height: 44), source: .accessibility)
        let plan = try #require(ComposerOutlineFixture.plan(grounding: grounding, layout: layout, reduceMotion: false))
        #expect(ComposerOutlineFixture.reconcile(plan: plan, latest: nil, layout: layout, reduceMotion: false) == .clear(.targetMissing))
        let gone = GuidanceDisplayLayout(displays: [])
        #expect(ComposerOutlineFixture.reconcile(plan: plan, latest: grounding, layout: gone, reduceMotion: false) == .clear(.displayRemoved))

        let input = ComposerGroundingInput(
            appProvidedRect: CGRect(x: 100, y: 100, width: 400, height: 44),
            accessibilityRect: CGRect(x: 900, y: 800, width: 40, height: 20),
            accessibilityTrusted: true, cornerRadiusPt: 12, cursorDesktop: CGPoint(x: 1, y: 1),
            displayID: 1, windowID: 4, layoutRevision: layout.revision, captureRevision: 1,
            timestamp: 1, placeholder: "Message")
        let ambiguous = try #require(ComposerGrounding.resolve(input, mockRect: nil))
        #expect(ambiguous.ambiguous && !ambiguous.drawsOutline && !ambiguous.confident)
        #expect(ComposerOutlineFixture.plan(grounding: ambiguous, layout: layout, reduceMotion: false)?.draws == false)
    }

    @Test func mockCoordinatesAreLabeledAndTheCursorDoesNotMoveTheField() throws {
        let mockRect = ComposerOutlineFixture.mockDesktopRect(on: display)
        let withCursor = ComposerGroundingInput(
            appProvidedRect: nil, accessibilityRect: nil, accessibilityTrusted: false, cornerRadiusPt: .nan,
            cursorDesktop: CGPoint(x: 10, y: 10), displayID: 1, windowID: nil,
            layoutRevision: layout.revision, captureRevision: 1, timestamp: 2, placeholder: "Message")
        let otherCursor = ComposerGroundingInput(
            appProvidedRect: nil, accessibilityRect: nil, accessibilityTrusted: false, cornerRadiusPt: 12,
            cursorDesktop: CGPoint(x: 800, y: 700), displayID: 1, windowID: nil,
            layoutRevision: layout.revision, captureRevision: 1, timestamp: 2, placeholder: "Message")
        let first = try #require(ComposerGrounding.resolve(withCursor, mockRect: mockRect))
        let second = try #require(ComposerGrounding.resolve(otherCursor, mockRect: mockRect))
        #expect(first.labeledMock && first.source == .mock && !first.confident && first.drawsOutline)
        #expect(first.note.contains("MOCK"))
        #expect(first.desktopRect == second.desktopRect)
        #expect(first.cursor?.desktopPoint != second.cursor?.desktopPoint)
        #expect(!first.cursor!.isProof && !first.actionableClick)
        let plan = try #require(ComposerOutlineFixture.plan(grounding: first, layout: layout, reduceMotion: true))
        #expect(plan.receipt.contains("MOCK"))
        #expect(plan.pill.accessibilityLabel.contains("Mock"))
        let inset = CGRect(x: 112, y: 106, width: 360, height: 32)
        let agreed = try #require(ComposerGrounding.resolve(ComposerGroundingInput(
            appProvidedRect: CGRect(x: 100, y: 100, width: 400, height: 44), accessibilityRect: inset,
            accessibilityTrusted: true, cornerRadiusPt: 12, cursorDesktop: CGPoint(x: 9, y: 9),
            displayID: 1, windowID: 3, layoutRevision: layout.revision, captureRevision: 4,
            timestamp: 1, placeholder: "Message"), mockRect: mockRect))
        #expect(agreed.source == .accessibility && agreed.geometryBasis == .outerControl && agreed.confident)
        #expect(agreed.desktopRect == CGRect(x: 100, y: 100, width: 400, height: 44))
        #expect(ComposerGrounding.cursorDoesNotMove(agreed, rect: agreed.desktopRect))
    }

    @Test func aSevenPointOffsetFailsTheBudget() {
        let control = CGRect(x: 0, y: 0, width: 200, height: 40)
        let outline = control.insetBy(dx: -7, dy: -7)
        let measurement = ComposerGeometryMeasurement.measure(control: control, outline: outline, controlRadius: 12, outlineRadius: 19)
        #expect(!measurement.passesBudget)
        #expect(measurement.maxEdgeDeviationPt > 6)
    }

    @Test func visionAboveTheThresholdIsUsedAndAWeakSampleAsksInsteadOfDrawing() throws {
        let seen = CGRect(x: 300, y: 120, width: 280, height: 44)
        let clear = ComposerVisionSample(desktopRect: seen, confidence: 0.9, captureRevision: 4, text: "Message Zeus")
        let input = ComposerGroundingInput(
            appProvidedRect: nil, accessibilityRect: nil, accessibilityTrusted: false, cornerRadiusPt: 12,
            cursorDesktop: CGPoint(x: 1, y: 1), displayID: 1, windowID: 2, layoutRevision: layout.revision,
            captureRevision: 4, timestamp: 1, placeholder: "Message", vision: clear)
        let grounding = try #require(ComposerGrounding.resolve(input, mockRect: nil))
        #expect(grounding.source == .vision && grounding.confident && grounding.drawsOutline)
        #expect(grounding.desktopRect == seen)
        #expect(ComposerGrounding.cursorDoesNotMove(grounding, rect: seen))
        let plan = try #require(ComposerOutlineFixture.plan(grounding: grounding, layout: layout, reduceMotion: true))
        #expect(plan.overlayTransform?.displayID == 1)
        #expect(plan.overlayTransform?.ay == -1)
        #expect(!ComposerOutlineFixture.authorizeClick(plan))

        let weak = ComposerVisionSample(desktopRect: seen, confidence: 0.4, captureRevision: 4, text: "Message")
        var low = input
        low.vision = weak
        let unsure = try #require(ComposerGrounding.resolve(low, mockRect: nil))
        #expect(!unsure.drawsOutline && unsure.clarification == ComposerGrounding.lowConfidencePrompt)

        var stale = input
        stale.vision = ComposerVisionSample(desktopRect: seen, confidence: 0.95, captureRevision: 1, text: "Message Zeus")
        let old = try #require(ComposerGrounding.resolve(stale, mockRect: nil))
        #expect(!old.drawsOutline)
    }

    @Test func aCoveredScrolledOrMovedWindowClearsAndAFollowUpKeepsOnlyWhenAsked() throws {
        let grounding = try grounded(rect: CGRect(x: 200, y: 80, width: 300, height: 44), source: .appProvided)
        let plan = try #require(ComposerOutlineFixture.plan(grounding: grounding, layout: layout, reduceMotion: true))
        let same = ComposerTargetCheck(windowID: grounding.windowID, scrollOffset: .zero, covered: false,
                                       displayID: 1, layoutRevision: layout.revision)
        #expect(ComposerOutlineFixture.revalidate(plan, check: same, layout: layout) == .keep)
        let covered = ComposerTargetCheck(windowID: grounding.windowID, scrollOffset: .zero, covered: true,
                                          displayID: 1, layoutRevision: layout.revision)
        #expect(ComposerOutlineFixture.revalidate(plan, check: covered, layout: layout) == .clear(.covered))
        let otherWindow = ComposerTargetCheck(windowID: 99, scrollOffset: .zero, covered: false,
                                              displayID: 1, layoutRevision: layout.revision)
        #expect(ComposerOutlineFixture.revalidate(plan, check: otherWindow, layout: layout) == .clear(.windowChanged))
        let scrolled = ComposerTargetCheck(windowID: grounding.windowID, scrollOffset: CGPoint(x: 0, y: 40), covered: false,
                                           displayID: 1, layoutRevision: layout.revision)
        #expect(ComposerOutlineFixture.revalidate(plan, check: scrolled, layout: layout) == .clear(.scrolled))
        #expect(ComposerOutlineFixture.followUp(plan) == .clear(.followUp))
        let retained = try #require(ComposerOutlineFixture.plan(
            grounding: grounding, layout: layout, reduceMotion: true, retention: .retainForFollowUp))
        #expect(ComposerOutlineFixture.followUp(retained) == .keep)
        #expect(!ComposerOutlineFixture.authorizeClick(plan))

        var hidden = ComposerGroundingInput(
            appProvidedRect: grounding.desktopRect, accessibilityRect: nil, accessibilityTrusted: true,
            cornerRadiusPt: 12, cursorDesktop: nil, displayID: 1, windowID: 9, layoutRevision: layout.revision,
            captureRevision: 1, timestamp: 1, placeholder: "Message", covered: true)
        let coveredGrounding = try #require(ComposerGrounding.resolve(hidden, mockRect: nil))
        #expect(!coveredGrounding.drawsOutline)
        hidden.covered = false
        let ink = try #require(GuidanceColor(red: 0.1, green: 0.4, blue: 0.9))
        let shown = try #require(ComposerGrounding.resolve(hidden, mockRect: nil))
        let colored = try #require(ComposerOutlineFixture.plan(grounding: shown, layout: layout, reduceMotion: true, stroke: ink))
        #expect(colored.store.frames.first?.color == ink)
        #expect(colored.cue.source == .staticFallback)
        #expect(colored.receipt.contains("timing=staticFallback"))
    }

    @Test func theStrokeWaitsForTheSpokenPhraseAndAMissingClockIsAStaticFallback() {
        let cue = ComposerOutlineCue(phraseID: "message-zeus", onsetSeconds: 1.2, source: .phraseOnset)
        #expect(ComposerOutlineMotion.trim(at: 1.0, cue: cue, reduceMotion: false) == 0)
        #expect(ComposerOutlineMotion.trim(at: 1.2, cue: cue, reduceMotion: false) == 0)
        #expect(abs(ComposerOutlineMotion.trim(at: 1.4, cue: cue, reduceMotion: false) - 0.5) < 0.001)
        #expect(ComposerOutlineMotion.trim(at: 1.6, cue: cue, reduceMotion: false) == 1)
        // Reduce Motion still waits for the phrase, then shows the whole stroke.
        #expect(ComposerOutlineMotion.trim(at: 0, cue: cue, reduceMotion: true) == 0)
        #expect(ComposerOutlineMotion.trim(at: 1.2, cue: cue, reduceMotion: true) == 1)
        #expect(ComposerOutlineMotion.trim(at: 0, cue: .staticFallback, reduceMotion: false) == 1)
    }

    @Test func reducedMotionSnapsAtThePhraseInsteadOfSmoothstepping() {
        let cue = ComposerOutlineCue(phraseID: "message-zeus", onsetSeconds: 1.2, source: .phraseOnset)
        let before = ComposerOutlinePlayback.sample(at: 1.0, cue: cue, reduceMotion: true)
        #expect(before.trim == 0 && before.opacity == 0 && before.speechSynced == false)
        let atOnset = ComposerOutlinePlayback.sample(at: 1.2, cue: cue, reduceMotion: true)
        #expect(atOnset.trim == 1 && atOnset.opacity == 1 && atOnset.speechSynced == false)
        let moving = ComposerOutlinePlayback.sample(at: 1.4, cue: cue, reduceMotion: false)
        #expect(abs(moving.trim - 0.5) < 0.001)
        let snapped = ComposerOutlinePlayback.sample(at: 1.4, cue: cue, reduceMotion: true)
        #expect(snapped.trim == 1)
        let fallback = ComposerOutlinePlayback.sample(at: 0, cue: .staticFallback, reduceMotion: false)
        #expect(fallback.trim == 1 && fallback.speechSynced == false)
    }

    @Test func aMovedComposerKeepsThePhraseCueAndThePointerColor() throws {
        let grounding = try grounded(rect: CGRect(x: 200, y: 80, width: 300, height: 44), source: .accessibility)
        let cue = ComposerOutlineCue(phraseID: "message-zeus", onsetSeconds: 1.2, source: .phraseOnset)
        let ink = try #require(GuidanceColor(red: 0.2, green: 0.3, blue: 0.8))
        let plan = try #require(ComposerOutlineFixture.plan(
            grounding: grounding, layout: layout, reduceMotion: true, stroke: ink,
            cue: cue, retention: .retainForFollowUp))
        var moved = grounding
        moved.desktopRect = grounding.desktopRect.offsetBy(dx: 40, dy: 0)
        moved.captureRevision = grounding.captureRevision + 1
        let update = ComposerOutlineFixture.reconcile(plan: plan, latest: moved, layout: layout, reduceMotion: true)
        guard case .reacquire(let next) = update else {
            Issue.record("expected reacquire")
            return
        }
        #expect(next.cue == cue)
        #expect(next.stroke == ink)
        #expect(next.retention == .retainForFollowUp)
        #expect(next.reduceMotion)
        #expect(ComposerOutlineFixture.followUp(next) == .keep)
        let mark = try #require(next.sceneMark())
        #expect(mark.timing == .phraseOnset)
        #expect(mark.strokeHex == ink.hexRGB)
        #expect(mark.speechSynced == false)
        #expect(mark.sendsMessage == false)
        #expect(mark.clickThrough)
    }

    @Test func theSceneMarkMatchesTheClickThroughOutlineAndDoesNotSend() throws {
        let grounding = try grounded(rect: CGRect(x: 400, y: 80, width: 420, height: 44), source: .accessibility)
        let plan = try #require(ComposerOutlineFixture.plan(grounding: grounding, layout: layout, reduceMotion: false))
        let mark = try #require(plan.sceneMark())
        #expect(mark.frameIDs == plan.store.frames.map(\.id))
        #expect(mark.pillID == "composer-pill")
        #expect(mark.pillText == "Message Zeus")
        #expect(mark.strokeHex == "#E34242")
        #expect(GuidanceColor.composerRed.hexRGB == "#E34242")
        #expect(mark.targetID == ComposerOutlineFixture.identifier)
        #expect(mark.captureRevision == grounding.captureRevision)
        #expect(mark.sendsMessage == false)
        #expect(mark.clickThrough)
        #expect(mark.speechSynced == false)
        #expect(mark.timing == .staticFallback)
        #expect(mark.pillCoversControl == false)
        #expect(mark.pillU != nil && mark.pillV != nil)
        let input = ComposerGroundingInput(
            appProvidedRect: CGRect(x: 100, y: 100, width: 400, height: 44),
            accessibilityRect: CGRect(x: 900, y: 800, width: 40, height: 20),
            accessibilityTrusted: true, cornerRadiusPt: 12, cursorDesktop: nil,
            displayID: 1, windowID: 4, layoutRevision: layout.revision, captureRevision: 1,
            timestamp: 1, placeholder: "Message")
        let ambiguous = try #require(ComposerGrounding.resolve(input, mockRect: nil))
        let hidden = try #require(ComposerOutlineFixture.plan(grounding: ambiguous, layout: layout, reduceMotion: true))
        #expect(hidden.draws == false)
        #expect(hidden.sceneMark() == nil)
    }

    @Test func trimFollowsPathLengthAndReducedMotionIsImmediate() {
        let rect = CGRect(x: 10, y: 20, width: 100, height: 40)
        let radius = 10.0
        let length = ComposerOutlinePath.perimeter(rect: rect, cornerRadius: radius)!
        let start = ComposerOutlinePath.point(rect: rect, cornerRadius: radius, distance: 0)!
        #expect(abs(start.x - 60) < 0.01 && abs(start.y - 20) < 0.01)
        let arcStart = ComposerOutlinePath.point(rect: rect, cornerRadius: radius, distance: 50 - radius)!
        #expect(abs(arcStart.x - 100) < 0.05 && abs(arcStart.y - 20) < 0.05)
        let arcEnd = ComposerOutlinePath.point(rect: rect, cornerRadius: radius, distance: (50 - radius) + .pi * radius / 2)!
        #expect(abs(arcEnd.x - 110) < 0.05 && abs(arcEnd.y - 30) < 0.05)
        let closed = ComposerOutlinePath.point(rect: rect, cornerRadius: radius, distance: length)!
        #expect(abs(closed.x - start.x) < 0.05 && abs(closed.y - start.y) < 0.05)
        #expect(ComposerOutlinePath.samples(rect: rect, cornerRadius: radius, trim: 0).isEmpty)
        #expect(ComposerOutlineMotion.trim(at: 0, reduceMotion: false) == 0)
        #expect(abs(ComposerOutlineMotion.trim(at: 0.2, reduceMotion: false) - 0.5) < 0.001)
        #expect(ComposerOutlineMotion.trim(at: 0.4, reduceMotion: false) == 1)
        #expect(ComposerOutlineMotion.trim(at: 0, reduceMotion: true) == 1)
        #expect(ComposerOutlineMotion.opacity(at: 0.4, clearAt: nil, reduceMotion: false) == 1)
        #expect(abs(ComposerOutlineMotion.opacity(at: 0.5, clearAt: 0.4, reduceMotion: false) - 0.5) < 0.001)
        #expect(ComposerOutlineMotion.opacity(at: 0.6, clearAt: 0.4, reduceMotion: false) < 0.001)
        #expect(ComposerOutlineMotion.opacity(at: 0.4, clearAt: 0.4, reduceMotion: true) == 0)
    }

    private func grounded(rect: CGRect, source: ComposerGroundingSource, displayID: Int = 1, capture: UInt64 = 1, layoutRevision: UInt64? = nil) throws -> ComposerGrounding {
        let input = ComposerGroundingInput(
            appProvidedRect: source == .accessibility ? rect : (source == .appProvided ? rect : nil),
            accessibilityRect: source == .accessibility ? rect.insetBy(dx: 8, dy: 6) : nil,
            accessibilityTrusted: source != .mock, cornerRadiusPt: ComposerOutlineFixture.controlCornerRadiusPt,
            cursorDesktop: CGPoint(x: 3, y: 4), displayID: displayID, windowID: 9,
            layoutRevision: layoutRevision ?? layout.revision, captureRevision: capture,
            timestamp: 5, placeholder: "Message")
        return try #require(ComposerGrounding.resolve(input, mockRect: ComposerOutlineFixture.mockDesktopRect(on: display)))
    }
}
