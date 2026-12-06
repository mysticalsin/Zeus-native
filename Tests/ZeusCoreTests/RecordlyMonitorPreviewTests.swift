import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite("Record monitor preview")
struct RecordlyMonitorPreviewTests {
    @Test func monitorClickShowsThatDisplaysLocalStill() {
        let shown = RecordlyMonitorPreview.decide(displayID: 7, count: 1, canChoose: true, isSelected: false)
        #expect(shown == .show(.init(displayID: 7, refreshStill: true)))
    }

    @Test func monitorClickWhileChoosingIsLockedShowsOnlyTheSelectedDisplay() {
        let blocked = RecordlyMonitorPreview.decide(displayID: 7, count: 1, canChoose: false, isSelected: false)
        #expect(blocked == .blocked)
        let selected = RecordlyMonitorPreview.decide(displayID: 4, count: 1, canChoose: false, isSelected: true)
        #expect(selected == .show(.init(displayID: 4, refreshStill: false)))
    }

    @Test func aDoubleClickIsNotTheMonitorPreviewRule() {
        let decision = RecordlyMonitorPreview.decide(displayID: 7, count: 2, canChoose: true, isSelected: true)
        #expect(decision == .pass)
        let none = RecordlyMonitorPreview.decide(displayID: 7, count: 0, canChoose: true, isSelected: false)
        #expect(none == .pass)
    }

    @Test func thePreviewFrameIsReadyBeforeScreenRecording() throws {
        let display = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let stage = CGSize(width: 320, height: 180)
        let waiting = try #require(RecordlyMonitorPreview.stagePresentation(
            displayFrame: display, stageSize: stage, screenRecordingGranted: false, hasStill: false))
        #expect(waiting.frameReady)
        #expect(!waiting.showsPixels)
        #expect(abs(waiting.rect.width - 320) < 0.01)
        #expect(abs(waiting.rect.height - 180) < 0.01)
        let grantedWithoutPixels = try #require(RecordlyMonitorPreview.stagePresentation(
            displayFrame: display, stageSize: stage, screenRecordingGranted: true, hasStill: false))
        #expect(grantedWithoutPixels.frameReady)
        #expect(!grantedWithoutPixels.showsPixels)
        let shown = try #require(RecordlyMonitorPreview.stagePresentation(
            displayFrame: display, stageSize: stage, screenRecordingGranted: true, hasStill: true))
        #expect(shown.showsPixels)
        let broken = RecordlyMonitorPreview.stagePresentation(
            displayFrame: CGRect(x: 0, y: 0, width: CGFloat.nan, height: 900),
            stageSize: stage, screenRecordingGranted: true, hasStill: true)
        #expect(broken == nil)
    }

    @Test func aDisplayLeftOfMainStillFramesWithoutACapture() throws {
        let display = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let stage = CGSize(width: 200, height: 120)
        let frame = try #require(RecordlyMonitorPreview.stagePresentation(
            displayFrame: display, stageSize: stage, screenRecordingGranted: false, hasStill: false))
        #expect(frame.frameReady && !frame.showsPixels)
        #expect(abs(frame.rect.width - 200) < 0.01)
        #expect(abs(frame.rect.height - 112.5) < 0.01)
        #expect(abs(frame.rect.minY - 3.75) < 0.01)
        #expect(RecordlyMonitorPreview.letterboxedStage(content: display.size, in: stage) == frame.rect)
    }
}
