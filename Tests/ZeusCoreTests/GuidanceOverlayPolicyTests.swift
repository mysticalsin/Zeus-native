import CoreGraphics
import Testing
@testable import ZeusCore

@Suite struct GuidanceOverlayPolicyTests {
    private let layout = GuidanceDisplayLayout(displays: [
        GuidanceDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 800, height: 600), backingScale: 2),
    ])

    @Test func passiveModeDoesNotHitTheComposer() {
        let policy = GuidanceOverlayPolicy.passive()
        #expect(policy.fullScreenIgnoresMouse)
        #expect(!policy.canBecomeKey && !policy.canBecomeMain && !policy.activatesApplication)
        #expect(policy.excludesFromCapture)
        #expect(policy.spaceBehavior == .activeSpace)
        #expect(policy.windowChrome.movesToActiveSpace && !policy.windowChrome.joinsEverySpace)
        #expect(policy.windowChrome.isConsistent)
        #expect(policy.target(atOverlay: CGPoint(x: 20, y: 20), displayID: 1) == nil)
        #expect(policy.hitPanelFrames(layout: layout).isEmpty)
    }

    @Test func allSpacesStaysPutInsteadOfFollowingTheActiveSpace() {
        let chrome = GuidanceOverlayPolicy.passive(space: .allSpaces).windowChrome
        #expect(chrome.joinsEverySpace && chrome.stationary)
        #expect(!chrome.movesToActiveSpace)
        #expect(chrome.isConsistent)
        let active = GuidanceOverlayPolicy.bounded(hits: [], space: .activeSpace).windowChrome
        #expect(active.movesToActiveSpace && !active.joinsEverySpace && !active.stationary)
    }

    @Test func boundedHitsOwnOnlyTheirRect() {
        let hit = GuidanceHitTarget(id: "close", displayID: 1, overlayRect: CGRect(x: 10, y: 10, width: 44, height: 22),
                                    accessibilityLabel: "Close outline", role: .close)
        let policy = GuidanceOverlayPolicy.bounded(hits: [hit])
        #expect(policy.fullScreenIgnoresMouse)
        #expect(policy.target(atOverlay: CGPoint(x: 12, y: 12), displayID: 1)?.id == "close")
        #expect(policy.target(atOverlay: CGPoint(x: 80, y: 12), displayID: 1) == nil)
        #expect(policy.target(atOverlay: CGPoint(x: 54, y: 12), displayID: 1) == nil)
        #expect(policy.target(atOverlay: CGPoint(x: 12, y: 12), displayID: 2) == nil)
        let frames = policy.hitPanelFrames(layout: layout)
        #expect(frames.count == 1)
        #expect(abs(frames[0].minX - 10) < 0.001)
        #expect(abs(frames[0].width - 44) < 0.001)
        #expect(abs(frames[0].height - 22) < 0.001)
        // Overlay y 10 is 10 pt below the top of a 600 pt display, so the desktop origin is 600 - 32.
        #expect(abs(frames[0].minY - 568) < 0.001)
    }

    @Test func aHitThatRunsPastTheDisplayDoesNotCoverTheNextOne() {
        let main = GuidanceDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 800, height: 600), backingScale: 2)
        let next = GuidanceDisplay(id: 2, frame: CGRect(x: 800, y: 0, width: 800, height: 600), backingScale: 1)
        let desk = GuidanceDisplayLayout(displays: [main, next])
        let spill = GuidanceHitTarget(id: "close", displayID: 1,
                                      overlayRect: CGRect(x: 760, y: 10, width: 80, height: 22),
                                      accessibilityLabel: "Close outline", role: .close)
        let policy = GuidanceOverlayPolicy.bounded(hits: [spill])
        let frames = policy.hitPanelFrames(layout: desk)
        #expect(frames.count == 1)
        #expect(abs(frames[0].minX - 760) < 0.001)
        #expect(abs(frames[0].width - 40) < 0.001)
        #expect(frames[0].maxX <= main.frame.maxX + 0.001)
        #expect(!GuidanceGeometry.overlaps(frames[0], next.frame))
        #expect(policy.target(atOverlay: CGPoint(x: 790, y: 20), displayID: 1, layout: desk)?.id == "close")
        #expect(policy.target(atOverlay: CGPoint(x: 810, y: 20), displayID: 1, layout: desk) == nil)
        #expect(policy.target(atOverlay: CGPoint(x: 800, y: 20), displayID: 1, layout: desk) == nil)
        let duplicate = GuidanceHitTarget(id: "close", displayID: 1,
                                          overlayRect: CGRect(x: 12, y: 12, width: 20, height: 10),
                                          accessibilityLabel: "Close outline", role: .close)
        let doubled = GuidanceOverlayPolicy.bounded(hits: [spill, duplicate])
        #expect(doubled.hitPanels(layout: desk).isEmpty)
        #expect(doubled.target(atOverlay: CGPoint(x: 790, y: 20), displayID: 1, layout: desk) == nil)
    }

    @Test func aCaptureDropsTheTransparentOverlayAndKeepsTheComposer() {
        let windows = [
            GuidanceCaptureWindow(windowID: 10, title: "Zeus Chat", isGuidanceOverlay: false),
            GuidanceCaptureWindow(windowID: 11, title: "composer outline", isGuidanceOverlay: true),
            GuidanceCaptureWindow(windowID: 12, title: "Mail", isGuidanceOverlay: false),
        ]
        #expect(GuidanceCaptureFilter.included(windows).map(\.windowID) == [10, 12])
        #expect(GuidanceCaptureFilter.excludedIDs(windows) == [11])
        #expect(GuidanceCaptureFilter.excludedIDs(registered: [11, 99], candidates: [10, 11]) == [11])
        #expect(GuidanceCaptureFilter.exceptedContentWindows(candidates: [10, 11, 10], overlayIDs: [11]) == [10])
    }

    @Test func clearingATurnKeepsAUserMark() {
        var store = GuidanceMarkStore()
        store.upsert(GuidanceFrameMark(id: "composer-frame", scope: .turn, displayID: 1,
                                       overlayRect: CGRect(x: 0, y: 0, width: 10, height: 10),
                                       cornerRadiusPt: 12, strokeWidthPt: 2, color: .composerRed, accessibilityLabel: "outline"))
        store.upsert(GuidancePillMark(id: "composer-pill", scope: .turn, displayID: 1,
                                      overlayRect: CGRect(x: 0, y: 0, width: 40, height: 20), text: "Message Zeus", accessibilityLabel: "Message Zeus"))
        store.upsert(GuidanceFrameMark(id: "saved", scope: .user, displayID: 1,
                                       overlayRect: CGRect(x: 4, y: 4, width: 8, height: 8),
                                       cornerRadiusPt: 2, strokeWidthPt: 1, color: .composerRed, accessibilityLabel: "saved"))
        store.clear(scope: .turn)
        #expect(store.frames.map(\.id) == ["saved"])
        #expect(store.pills.isEmpty)
        store.clear(scope: .user)
        #expect(store.frames.isEmpty)
        store.upsert(GuidancePillMark(id: "composer-pill", scope: .turn, displayID: 1,
                                      overlayRect: CGRect(x: 1, y: 1, width: 4, height: 4), text: "Message Zeus", accessibilityLabel: "Message Zeus"))
        store.clearAll()
        #expect(store.pills.isEmpty)
    }
}
