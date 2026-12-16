import AppKit
import SwiftUI
import ZeusCore

/// The Zeus Live surfaces the QA snapshot run and the snapshot tests render: the strip in its 7 states, the cursor
/// and its effects, the answer card presets and the HID rim. Everything is built from synthetic values.
@MainActor
enum LiveSnapshotSurfaces {
    struct Surface {
        let name: String
        let size: CGSize
        let view: AnyView
    }

    static func stripModel(_ phase: LivePhase) -> LiveStripModel {
        let model = LiveStripModel()
        model.isVisible = true
        model.phase = phase
        model.privacy = .live([.mic, .screen])
        model.privacyLabel = "Live"
        switch phase {
        case .listening:
            model.partialTranscript = "rename the file on my desktop"
        case .preparing:
            model.partialTranscript = "rename the file on my desktop to notes"
        case .acting:
            model.partialTranscript = "rename the file"
            model.stepChip = LiveStepChip(index: 2, total: 4, title: "Rename file")
        case .asking:
            model.approvalSecondsLeft = 18
            model.privacy = .paused
            model.privacyLabel = "Paused"
        case .paused:
            model.privacy = .paused
            model.privacyLabel = "Paused"
        case .done:
            model.replyLine = "Renamed to notes.txt"
        case .error:
            model.replyLine = "I could not find that file"
            model.privacy = .onThisMac
            model.privacyLabel = "On this Mac"
        }
        return model
    }

    static func strips() -> [Surface] {
        LivePhase.allCases.map { phase in
            Surface(name: "live-strip-\(phase.rawValue)", size: CGSize(width: 400, height: 64),
                    view: AnyView(LiveStripView(model: stripModel(phase)).padding(20).background(Color.gray.opacity(0.3))))
        }
    }

    /// A cursor visual `sinceArrivalMs` after it reached `target` (AppKit points on a 240 x 160 display).
    static func cursorVisuals(cue: LiveCursorCue, speed: LiveCursorSpeed = .standard, reduceMotion: Bool = false,
                              sinceArrivalMs: Double = 60, hollow: Bool = false,
                              start: CGPoint = CGPoint(x: 40, y: 40)) -> LiveCursorVisuals {
        let visuals = LiveCursorVisuals()
        let plan = LiveCursorPlanner.plan(cue: cue, from: start, speed: speed, reduceMotion: reduceMotion)
        visuals.glide = plan.glide
        visuals.plan = plan
        visuals.glideStartMs = LiveCursorVisuals.nowMs() - Double(plan.glide.durationMs) - sinceArrivalMs
        visuals.isActive = true
        visuals.isHollow = hollow
        return visuals
    }

    static let cursorScreen = CGRect(x: 0, y: 0, width: 240, height: 160)
    static let cursorTarget = CGPoint(x: 120, y: 80)

    static func cursors() -> [Surface] {
        let target = cursorTarget
        let caret = CGRect(x: 120, y: 76, width: 2, height: 16)
        let cases: [(String, LiveCursorVisuals)] = [
            ("rest", cursorVisuals(cue: .glide(to: target), sinceArrivalMs: 5_000)),
            ("hollow", cursorVisuals(cue: .glide(to: target), sinceArrivalMs: 5_000, hollow: true)),
            ("pulse", cursorVisuals(cue: .glide(to: target), sinceArrivalMs: 60)),
            ("click", cursorVisuals(cue: .click(at: target, kind: .single), sinceArrivalMs: 100)),
            ("double-click", cursorVisuals(cue: .click(at: target, kind: .double), sinceArrivalMs: 120)),
            ("typing", cursorVisuals(cue: .typing(caret: caret, secure: false), sinceArrivalMs: 300)),
            ("secure", cursorVisuals(cue: .typing(caret: nil, secure: true), sinceArrivalMs: 300, start: target)),
            ("scroll", cursorVisuals(cue: .scroll(dy: 300), sinceArrivalMs: 100, start: target)),
            ("reduce-motion", cursorVisuals(cue: .click(at: target, kind: .single), reduceMotion: true, sinceArrivalMs: 100)),
        ]
        return cases.map { name, visuals in
            Surface(name: "live-cursor-\(name)", size: cursorScreen.size,
                    view: AnyView(LiveCursorLayer(visuals: visuals, screenFrame: cursorScreen).background(Color.gray.opacity(0.4))))
        }
    }

    static func answerCardModel(_ style: AnswerCardStyle) -> LiveAnswerCardModel {
        let model = LiveAnswerCardModel()
        model.text = "The file is on your Desktop. I renamed it to notes.txt and left the original folder alone."
        model.style = style
        return model
    }

    static func answerCards() -> [Surface] {
        var lowContrast = AnswerCardStyle.preset(.dark)
        lowContrast.preset = .custom
        lowContrast.textColor = LiveColor(red: 0.45, green: 0.45, blue: 0.5)
        let styles: [(String, AnswerCardStyle)] = [
            ("dark", .preset(.dark)), ("light", .preset(.light)), ("high-contrast", .preset(.highContrast)),
            ("low-contrast", lowContrast),
        ]
        return styles.map { name, style in
            Surface(name: "live-answer-card-\(name)", size: CGSize(width: 340, height: 130),
                    view: AnyView(LiveAnswerCardView(model: answerCardModel(style)).frame(width: 340)))
        }
    }

    static func hidRim() -> Surface {
        Surface(name: "live-hid-rim", size: CGSize(width: 240, height: 160),
                view: AnyView(LiveHIDRimView().frame(width: 240, height: 160).background(Color.black)))
    }

    static func all() -> [Surface] { strips() + cursors() + answerCards() + [hidRim()] }
}
