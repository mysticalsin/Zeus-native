import Foundation
import Testing
@testable import ZeusCore

@Suite struct ComposerCoordinateContractTests {
    private func display(id: String = "main", width: Double = 1440, height: Double = 900, scale: Double = 2,
                         globalX: Double = 0, globalY: Double = 0, desktopX: Double = 0, desktopY: Double = 0) -> ComposerDisplayRecord {
        ComposerDisplayRecord(id: id, width: width, height: height, backingScale: scale,
                              globalDownOriginX: globalX, globalDownOriginY: globalY,
                              desktopUpOriginX: desktopX, desktopUpOriginY: desktopY)
    }

    @Test func globalDownAndDesktopUpStayNamedSpaces() {
        let screen = display(globalX: -1920, desktopX: -1920)
        let local = ComposerOutlineLayout.displayPoint(fromGlobalDown: ComposerPoint(x: -1200, y: 40, space: .globalDown), display: screen)
        #expect(local == ComposerPoint(x: 720, y: 40, space: .display))
        #expect(ComposerOutlineLayout.displayPoint(fromGlobalDown: ComposerPoint(x: -2000, y: 40, space: .globalDown), display: screen) == nil)
        #expect(ComposerOutlineLayout.displayPoint(fromDesktopUp: ComposerPoint(x: -1200, y: 40, space: .globalDown), display: screen) == nil)
        let bottom = ComposerOutlineLayout.displayPoint(fromDesktopUp: ComposerPoint(x: 10, y: 10, space: .desktopUp), display: display(scale: 1))
        #expect(bottom == ComposerPoint(x: 10, y: 890, space: .display))
        let top = ComposerOutlineLayout.displayPoint(fromDesktopUp: ComposerPoint(x: 10, y: 900, space: .desktopUp), display: display(scale: 1))
        #expect(top == ComposerPoint(x: 10, y: 0, space: .display))
        #expect(ComposerOutlineLayout.displayPoint(fromDesktopUp: ComposerPoint(x: .nan, y: 10, space: .desktopUp), display: screen) == nil)
        #expect(ComposerOutlineLayout.pixels(points: 10, backingScale: 2) == 20)
        #expect(ComposerOutlineLayout.pixels(points: 10, backingScale: 1) == 10)
        #expect(ComposerOutlineLayout.pixels(points: 10, backingScale: 0) == nil)
        let transform = ComposerOverlayTransform(displayId: "main", revision: 4, width: 1440, height: 900, backingScale: 2)
        let overlay = ComposerOutlineLayout.overlayPoint(fromDisplay: ComposerPoint(x: 12, y: 8, space: .display), transform: transform, expectedRevision: 4)
        #expect(overlay?.space == .overlay)
        #expect(ComposerOutlineLayout.overlayPoint(fromDisplay: ComposerPoint(x: 12, y: 8, space: .display), transform: transform, expectedRevision: 5) == nil)
    }

    @Test func letterboxAndRotationDoNotInventAPoint() {
        let capture = ComposerCaptureRecord(imageWidth: 400, imageHeight: 300, contentX: 10, contentY: 20, contentWidth: 200, contentHeight: 100, rotationDegrees: 180)
        let upright = ComposerPoint(x: 0.25, y: 0.2, space: .normalizedCrop)
        let image = ComposerOutlineLayout.imagePoint(normalized: upright, capture: capture)
        #expect(image == ComposerPoint(x: 160, y: 100, space: .image))
        let back = ComposerOutlineLayout.normalized(imageX: 160, imageY: 100, capture: capture)
        #expect(back == upright)
        let turned = ComposerCaptureRecord(imageWidth: 400, imageHeight: 300, contentX: 10, contentY: 20, contentWidth: 100, contentHeight: 200, rotationDegrees: 90)
        let turnedImage = ComposerOutlineLayout.imagePoint(normalized: upright, capture: turned)
        #expect(turnedImage == ComposerPoint(x: 90, y: 70, space: .image))
        #expect(ComposerOutlineLayout.normalized(imageX: 90, imageY: 70, capture: turned) == upright)
        #expect(ComposerOutlineLayout.normalized(imageX: 5, imageY: 5, capture: capture) == nil)
        #expect(ComposerOutlineLayout.imagePoint(normalized: ComposerPoint(x: 1.1, y: 0.2, space: .normalizedCrop), capture: capture) == nil)
        #expect(ComposerOutlineLayout.normalized(imageX: .infinity, imageY: 40, capture: capture) == nil)
    }

    @Test func splitMarksKeepEachDisplayScale() {
        let left = display(id: "left", scale: 1, desktopX: -1440)
        let main = display(id: "main", scale: 2, desktopX: 0)
        let mark = ComposerRect(x: -100, y: 100, width: 200, height: 50, space: .desktopUp)
        let slices = ComposerOutlineLayout.split(desktop: mark, displays: [left, main])
        #expect(slices.count == 2)
        #expect(slices[0].displayId == "left")
        #expect(slices[0].backingScale == 1)
        #expect(slices[0].rect == ComposerRect(x: 1340, y: 750, width: 100, height: 50, space: .display))
        #expect(slices[1].displayId == "main")
        #expect(slices[1].backingScale == 2)
        #expect(slices[1].rect == ComposerRect(x: 0, y: 750, width: 100, height: 50, space: .display))
        #expect(ComposerOutlineLayout.pixels(points: slices[0].rect.width, backingScale: slices[0].backingScale) == 100)
        #expect(ComposerOutlineLayout.pixels(points: slices[1].rect.width, backingScale: slices[1].backingScale) == 200)
    }

    @Test func aCursorHintIsNotProofAndDoesNotMoveTheField() {
        let proposed = ComposerRect(x: 40, y: 50, width: 200, height: 40, space: .display)
        let first = ComposerCursorHint(x: 1, y: 2)
        let second = ComposerCursorHint(x: 900, y: 800)
        #expect(first.isProof == false)
        #expect(second.isProof == false)
        #expect(ComposerOutlineLayout.field(proposed: proposed, hint: first) == proposed)
        #expect(ComposerOutlineLayout.field(proposed: proposed, hint: second) == proposed)
    }

    @Test func aDisagreementOrWeakVisionDoesNotDraw() {
        let caller = ComposerRect(x: 20, y: 30, width: 180, height: 44, space: .display)
        #expect(ComposerOutlineLayout.groundedField(caller: caller, captureRevision: 3, accessibility: nil, vision: nil) == caller)
        let agreed = ComposerRect(x: 24, y: 33, width: 184, height: 46, space: .display)
        #expect(ComposerOutlineLayout.groundedField(caller: caller, captureRevision: 3, accessibility: agreed, vision: nil) == agreed)
        let disagreed = ComposerRect(x: 40, y: 30, width: 180, height: 44, space: .display)
        #expect(ComposerOutlineLayout.groundedField(caller: caller, captureRevision: 3, accessibility: disagreed, vision: nil) == nil)
        let seen = ComposerVisionSample(rect: ComposerRect(x: 22, y: 31, width: 180, height: 44, space: .display), confidence: 0.9, captureRevision: 3)
        #expect(ComposerOutlineLayout.groundedField(caller: caller, captureRevision: 3, accessibility: nil, vision: seen) == seen.rect)
        let weak = ComposerVisionSample(rect: seen.rect, confidence: 0.74, captureRevision: 3)
        #expect(ComposerOutlineLayout.groundedField(caller: caller, captureRevision: 3, accessibility: nil, vision: weak) == nil)
        let stale = ComposerVisionSample(rect: seen.rect, confidence: 0.9, captureRevision: 2)
        #expect(ComposerOutlineLayout.groundedField(caller: caller, captureRevision: 3, accessibility: nil, vision: stale) == nil)
    }

    @Test func revalidateClearsAMovedOrStaleField() {
        let field = ComposerRect(x: 10, y: 20, width: 100, height: 40, space: .display)
        let previous = ComposerGroundingSnapshot(windowId: "chat", captureRevision: 4, scrollY: 10, field: field)
        #expect(ComposerOutlineLayout.revalidate(previous: previous, next: previous))
        var scrolled = previous
        scrolled.scrollY = 16
        #expect(ComposerOutlineLayout.revalidate(previous: previous, next: scrolled))
        scrolled.scrollY = 16.1
        #expect(ComposerOutlineLayout.revalidate(previous: previous, next: scrolled) == false)
        var otherWindow = previous
        otherWindow.windowId = "other"
        #expect(ComposerOutlineLayout.revalidate(previous: previous, next: otherWindow) == false)
        var stale = previous
        stale.captureRevision = 5
        #expect(ComposerOutlineLayout.revalidate(previous: previous, next: stale) == false)
        var moved = previous
        moved.field.x = 18
        #expect(ComposerOutlineLayout.revalidate(previous: previous, next: moved) == false)
    }

    @Test func anOutsetPastTheDisplayIsRefused() throws {
        let grounding = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 0, y: 40, width: 100, height: 40, cornerRadiusPt: 12)
        #expect(throws: VoiceVisualFailure.outOfRange("outline")) {
            try VoiceVisualComposerFixture.outline(grounding: grounding, displayWidth: 800, displayHeight: 600)
        }
    }

    @Test func aSevenPointGapFailsTheEdgeBudget() throws {
        let field = ComposerRect(x: 10, y: 10, width: 100, height: 40, space: .display)
        let wide = ComposerRect(x: 3, y: 3, width: 114, height: 54, space: .display)
        let seven = try #require(ComposerOutlineLayout.edgeDeviation(field: field, stroke: wide))
        #expect(seven.median == 7)
        #expect(seven.max == 7)
        #expect(ComposerOutlineLayout.meetsEdgeBudget(seven) == false)
        let fitted = ComposerRect(x: 8, y: 8, width: 104, height: 44, space: .display)
        let two = try #require(ComposerOutlineLayout.edgeDeviation(field: field, stroke: fitted))
        #expect(two.median == 2)
        #expect(two.max == 2)
        #expect(ComposerOutlineLayout.meetsEdgeBudget(two))
        #expect(ComposerOutlineLayout.meetsRadiusBudget(field: 16, outline: 18))
        #expect(ComposerOutlineLayout.meetsRadiusBudget(field: 16, outline: 23) == false)
    }

    @Test func thePillSitsAboveAndMovesBelowNearTheTop() throws {
        let room = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 80, y: 80, width: 420, height: 52, cornerRadiusPt: 16)
        let above = try VoiceVisualComposerFixture.outline(grounding: room, displayWidth: 1440, displayHeight: 900)
        #expect(above.pillText == "Message Zeus")
        #expect(above.geometry.pill.y + above.geometry.pill.height + ComposerOutlineLayout.pillGapPt == above.geometry.field.y)
        let tight = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 10, y: 4, width: 200, height: 40, cornerRadiusPt: 12)
        let below = try VoiceVisualComposerFixture.outline(grounding: tight, displayWidth: 800, displayHeight: 600)
        #expect(below.geometry.pill.y == below.geometry.field.y + below.geometry.field.height + ComposerOutlineLayout.pillGapPt)
        #expect(below.pillV > (4 + 40) / 600)
        let narrowField = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 10, y: 40, width: 70, height: 40, cornerRadiusPt: 8)
        let short = try VoiceVisualComposerFixture.outline(grounding: narrowField, displayWidth: 90, displayHeight: 200)
        #expect(short.pillText == "Message")
        #expect(short.geometry.pill.width == ComposerOutlineLayout.shortPillWidthPt)
        let color = try VoiceVisualComposerFixture.outline(grounding: room, displayWidth: 1440, displayHeight: 900, pointerFill: "#112233")
        #expect(color.stroke == "#112233")
        let ignored = try VoiceVisualComposerFixture.outline(grounding: room, displayWidth: 1440, displayHeight: 900, pointerFill: "red")
        #expect(ignored.stroke == "#E34242")
    }

    @Test func aSharedEdgeDoesNotCoverTheField() {
        let field = ComposerRect(x: 10, y: 10, width: 40, height: 20, space: .display)
        let touching = ComposerRect(x: 10, y: 0, width: 40, height: 10, space: .display)
        #expect(ComposerOutlineLayout.covers(touching, field) == false)
        let overlap = ComposerRect(x: 10, y: 0, width: 40, height: 11, space: .display)
        #expect(ComposerOutlineLayout.covers(overlap, field))
    }

    @Test func reduceMotionAndStaticFallbackShowTheOutlineWhole() throws {
        let grounding = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 80, y: 80, width: 200, height: 40, cornerRadiusPt: 12)
        let reduced = try VoiceVisualComposerFixture.outline(grounding: grounding, displayWidth: 800, displayHeight: 600, reduceMotion: true)
        #expect(reduced.timing == .phraseOnset)
        #expect(reduced.revealDurationMs == 0)
        let decoded = try VoiceVisualDecoder.event(from: VoiceVisualEncoder.json(reduced.events[0]))
        let revealed = decoded.cue?.ops.contains { op in
            if case .reveal(_, 0) = op { return true }
            return false
        }
        #expect(revealed == true)
        let still = try VoiceVisualComposerFixture.outline(grounding: grounding, displayWidth: 800, displayHeight: 600, hasPhraseClock: false)
        #expect(still.timing == .staticFallback)
        #expect(still.revealDurationMs == 0)
    }

    @Test func aComposerClickPassesThroughAndDoesNotSend() throws {
        let grounding = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 7, x: -1200, y: 40, width: 420, height: 52, cornerRadiusPt: 16)
        let outline = try VoiceVisualComposerFixture.outline(grounding: grounding, displayWidth: 1440, displayHeight: 900, originX: -1920, originY: 0, atMs: 1200)
        let draft = "keep this draft"
        let field = outline.geometry.field
        let center = ComposerPoint(x: field.x + field.width / 2, y: field.y + field.height / 2, space: .display)
        let onStroke = ComposerPoint(x: outline.geometry.stroke.x, y: field.y + field.height / 2, space: .display)
        let pill = outline.geometry.pill
        let onPill = ComposerPoint(x: pill.x + pill.width / 2, y: pill.y + pill.height / 2, space: .display)
        let outside = ComposerPoint(x: 4, y: 4, space: .display)
        let wrongSpace = ComposerPoint(x: center.x, y: center.y, space: .globalDown)
        let hits = [
            (center, ComposerHitRegion.field),
            (onStroke, ComposerHitRegion.stroke),
            (onPill, ComposerHitRegion.pill),
            (outside, ComposerHitRegion.outside),
            (wrongSpace, ComposerHitRegion.outside),
        ]
        for (point, region) in hits {
            let receipt = ComposerOutlineLayout.click(at: point, geometry: outline.geometry, draft: draft)
            #expect(receipt.region == region)
            #expect(receipt.passesThrough)
            #expect(receipt.sendsMessage == false)
            #expect(receipt.draft == draft)
            #expect(receipt.authorizeClick == false)
        }
        #expect(outline.passiveClickThrough)
        #expect(outline.sendsMessage == false)
    }

    @Test func theOverlayPolicyIsClickThroughAndCaptureDropsTheMark() {
        let policy = ComposerOverlayPolicy.passive
        #expect(policy.ignoresMouseEvents)
        #expect(policy.canBecomeKey == false)
        #expect(policy.canBecomeMain == false)
        #expect(policy.isOpaque == false)
        #expect(policy.backgroundClear)
        #expect(policy.hostAcceptsHits == false)
        #expect(policy.excludedFromCapture)
        #expect(policy.authorizeClick == false)
        #expect(ComposerCaptureFilter.included(.composer))
        #expect(ComposerCaptureFilter.included(.overlay) == false)
        #expect(ComposerCaptureFilter.allowedExceptions([.overlay, .composer, .other]) == [.composer, .other])
    }

    @Test func followUpKeepsTheMarkOnlyWhenAsked() {
        #expect(ComposerOutlineLayout.keepsMark(onFollowUp: .clearOnFollowUp) == false)
        #expect(ComposerOutlineLayout.keepsMark(onFollowUp: .retainForFollowUp))
    }
}
