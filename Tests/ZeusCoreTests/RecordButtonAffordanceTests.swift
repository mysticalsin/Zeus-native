import Foundation
import Testing
@testable import ZeusCore

@Suite("Record button affordance")
struct RecordButtonAffordanceTests {
    @Test func aGrayedIdleButtonMatchesMusicSelectionAndDoesNotMove() {
        let look = RecordButtonAffordance.look(phase: .idle, enabled: false, reduceMotion: false)
        #expect(look.grayedSelection)
        #expect(!look.pressable)
        #expect(ToggleOnLook.grayedOpacity == 0.5)
        #expect(ToggleOnLook.strokeOpacity == 0.50)
        #expect(look.glyphOpacity == ToggleOnLook.grayedOpacity)
        #expect(look.ringOpacity == ToggleOnLook.strokeOpacity)
        #expect(look.ringOpacity != RecordButtonAffordance.readyRingOpacity)
        #expect(look.pressScale == 1)
        #expect(look.hoverScale == 1)
    }

    @Test func aReadyButtonUsesTheSharedPressAndTheReadyRing() {
        let look = RecordButtonAffordance.look(phase: .idle, enabled: true, reduceMotion: false)
        #expect(!look.grayedSelection)
        #expect(look.pressable)
        #expect(look.glyphOpacity == 1)
        #expect(look.ringOpacity == RecordButtonAffordance.readyRingOpacity)
        #expect(look.pressScale == MotionTokens.pressScale)
        #expect(look.hoverScale == RecordButtonAffordance.readyHoverScale)
        #expect(MotionTokens.pressScale == 0.98)
    }

    @Test func countdownAndRecordingStayPressableAtFullStrength() {
        for phase in [RecordButtonAffordance.Phase.countdown, .recording] {
            let look = RecordButtonAffordance.look(phase: phase, enabled: true, reduceMotion: false)
            #expect(!look.grayedSelection)
            #expect(look.pressable)
            #expect(look.glyphOpacity == 1)
            #expect(look.ringOpacity == RecordButtonAffordance.readyRingOpacity)
            #expect(look.pressScale == MotionTokens.pressScale)
        }
    }

    @Test func startingIsSubduedAndStillPressable() {
        let look = RecordButtonAffordance.look(phase: .starting, enabled: true, reduceMotion: false)
        #expect(!look.grayedSelection)
        #expect(look.pressable)
        #expect(look.glyphOpacity == ToggleOnLook.grayedOpacity)
        #expect(look.ringOpacity == RecordButtonAffordance.readyRingOpacity)
        #expect(look.pressScale == MotionTokens.pressScale)
    }

    @Test func stoppingIsSubduedAndDoesNotMoveEvenIfMarkedEnabled() {
        let look = RecordButtonAffordance.look(phase: .stopping, enabled: true, reduceMotion: false)
        #expect(!look.grayedSelection)
        #expect(!look.pressable)
        #expect(look.glyphOpacity == ToggleOnLook.grayedOpacity)
        #expect(look.ringOpacity == RecordButtonAffordance.readyRingOpacity)
        #expect(look.pressScale == 1)
        #expect(look.hoverScale == 1)
    }

    @Test func reduceMotionKeepsAReadyButtonStill() {
        let look = RecordButtonAffordance.look(phase: .recording, enabled: true, reduceMotion: true)
        #expect(look.pressable)
        #expect(look.pressScale == 1)
        #expect(look.hoverScale == 1)
        #expect(look.glyphOpacity == 1)
    }

    @Test func theCaptureControlAndMusicUnknownModeReadTheSameGray() throws {
        let page = try source("Sources/Zeus/Recordly/RecordlyPage.swift")
        let controlStart = try #require(page.range(of: "struct RecordlyCaptureControl"))
        let editorStart = try #require(page.range(of: "private struct RecordlyEditor"))
        let control = String(page[controlStart.lowerBound..<editorStart.lowerBound])
        #expect(control.contains("RecordButtonAffordance.look(phase: affordancePhase, enabled: enabled, reduceMotion: reduceMotion)"))
        #expect(control.contains("look.grayedSelection ? Theme.cloudSecondary : Color.white"))
        #expect(control.contains("pressScale: look.pressScale, hoverScale: look.hoverScale"))
        #expect(control.contains("case .stopping: Theme.cloudPrimary.opacity(look.glyphOpacity)"))
        #expect(control.contains("case .recording: TopBarStyle.rec.opacity(look.glyphOpacity)"))
        #expect(!control.contains("0.97"))
        #expect(!control.contains("Color.white.opacity(0.3)"))
        #expect(!control.contains("Color.white.opacity(0.28)"))
        #expect(!control.contains("case .stopping: TopBarStyle.rec"))

        let music = try source("Sources/Zeus/TopBar/TopBarViews.swift")
        let controlsStart = try #require(music.range(of: "struct MusicControls"))
        let controlsEnd = try #require(music.range(of: "final class LyricsToggle"))
        let controls = String(music[controlsStart.lowerBound..<controlsEnd.lowerBound])
        #expect(controls.contains("Theme.cloudSecondary.opacity(ToggleOnLook.grayedOpacity)"))
        #expect(!controls.contains("Theme.cloudSecondary.opacity(0.5)"))
    }

    private func source(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }
}
