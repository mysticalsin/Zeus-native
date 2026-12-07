import Foundation
import Testing
@testable import ZeusCore

@Suite("Control+Option talk hold")
struct TalkHoldTests {
    @Test func holdPlaysTheStartCueOnceAndReleasePlaysTheEndCueOnce() {
        var session = TalkRehearsal(fileIsReadable: { _ in true })
        session.flags(.controlOption, at: 0)
        #expect(session.preloaded)
        #expect(session.plays.isEmpty)
        session.advance(at: TalkHold.debounce)
        session.flags([], at: 0.8)
        #expect(session.plays.map(\.kind) == [.start, .end])
        // Bundled Sounds/StartClassic preferred when readable; Superwhisper.app is the fallback.
        for play in session.plays {
            guard case .file(let path) = play.source else {
                Issue.record("expected file cue, got \(play.source)")
                return
            }
            #expect(path.hasSuffix("StartClassic.m4a") || path.hasSuffix("StopClassic.m4a"))
        }
    }

    @Test func aSecondFlagsEventWhileHeldDoesNotReplayTheStartCue() {
        var session = TalkRehearsal()
        session.flags(.controlOption, at: 0)
        session.advance(at: 0.15)
        session.flags(.controlOption, at: 0.4)
        session.flags([], at: 0.9)
        #expect(session.plays.map(\.kind) == [.start, .end])
    }

    @Test func optionAloneDoesNothing() {
        var session = TalkRehearsal()
        session.flags(.option, at: 0)
        session.advance(at: 1)
        session.flags([], at: 1.2)
        #expect(session.plays.isEmpty)
        #expect(!session.preloaded)
    }

    @Test func anExtraModifierDoesNotStartTheHold() {
        var session = TalkRehearsal()
        session.flags([.control, .option, .command], at: 0)
        session.advance(at: 0.2)
        #expect(session.plays.isEmpty)
    }

    @Test func aTooShortHoldPlaysNeitherCue() {
        var session = TalkRehearsal()
        session.flags(.controlOption, at: 0)
        session.flags([], at: 0.14)
        session.advance(at: 0.15)
        #expect(session.plays.isEmpty)
        #expect(session.hold.phase == .idle)
    }

    @Test func aCancelBeforeBeginPlaysNeitherCue() {
        var session = TalkRehearsal()
        session.flags(.controlOption, at: 0)
        session.cancel()
        session.advance(at: 0.15)
        #expect(session.plays.isEmpty)
    }

    @Test func aCancelDoesNotStartAgainUntilTheChordIsReleased() {
        var session = TalkRehearsal()
        session.flags(.controlOption, at: 0)
        session.advance(at: 0.15)
        session.cancel()
        session.flags(.controlOption, at: 0.3)
        session.advance(at: 0.5)
        #expect(session.plays.map(\.kind) == [.start, .end])
        session.flags([], at: 0.6)
        session.flags(.controlOption, at: 0.7)
        session.advance(at: 0.85)
        #expect(session.plays.map(\.kind) == [.start, .end, .start])
    }

    @Test func aCancelAfterBeginPlaysTheEndCueOnce() {
        var session = TalkRehearsal()
        session.flags(.controlOption, at: 0)
        session.advance(at: 0.15)
        session.cancel()
        #expect(session.plays.map(\.kind) == [.start, .end])
        #expect(session.hold.phase == .idle)
    }

    @Test func releasingEitherModifierEndsTheHold() {
        var session = TalkRehearsal()
        session.flags(.controlOption, at: 0)
        session.advance(at: 0.15)
        session.flags(.control, at: 0.4)
        #expect(session.plays.map(\.kind) == [.start, .end])
    }

    @Test func aMissingFileFallsBackToTheNeutralSystemSound() {
        var session = TalkRehearsal(fileIsReadable: { _ in false })
        session.flags(.controlOption, at: 0)
        session.advance(at: TalkHold.debounce)
        session.flags([], at: 1)
        let fallback = TalkCueSource.system(TalkCueFiles.fallbackSystemSound)
        #expect(session.plays == [
            TalkCuePlay(kind: .start, source: fallback),
            TalkCuePlay(kind: .end, source: fallback),
        ])
    }

    @Test func reduceMotionDoesNotSilenceTheCues() {
        #expect(TalkRehearsal.playsAudio(reduceMotion: true))
        #expect(TalkRehearsal.playsAudio(reduceMotion: false))
        var session = TalkRehearsal(fileIsReadable: { _ in true })
        session.flags(.controlOption, at: 0, reduceMotion: true)
        session.advance(at: 0.15, reduceMotion: true)
        session.flags([], at: 0.4, reduceMotion: true)
        #expect(session.plays.map(\.kind) == [.start, .end])
    }

    @Test func theApprovedFilesLiveInOneRuntimeConstant() {
        #expect(TalkCueFiles.startPath == "/Applications/superwhisper.app/Contents/Resources/StartClassic.m4a")
        #expect(TalkCueFiles.endPath == "/Applications/superwhisper.app/Contents/Resources/StopClassic.m4a")
        #expect(TalkCueFiles.startFileName == "StartClassic.m4a")
        #expect(TalkCueFiles.endFileName == "StopClassic.m4a")
        // path() prefers a readable bundled copy, else the Superwhisper install fallback.
        let start = TalkCueFiles.path(.start)
        let end = TalkCueFiles.path(.end)
        #expect(start.hasSuffix("StartClassic.m4a"))
        #expect(end.hasSuffix("StopClassic.m4a"))
        #expect(TalkCueFiles.startPath.hasPrefix("/"))
        #expect(TalkCueFiles.endPath.hasPrefix("/"))
    }

    @Test func superwhisperClassicMayLiveInSoundsForMurmur() throws {
        // LOCAL Totos Mac: Murmur Cmd-hold bundles StartClassic/StopClassic under Sources/Zeus/Sounds.
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let allowedSuffixes = [
            "/Sources/Zeus/Sounds/StartClassic.m4a",
            "/Sources/Zeus/Sounds/StopClassic.m4a",
        ]
        let names: Set<String> = ["StartClassic.m4a", "StopClassic.m4a"]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else {
            Issue.record("Could not walk \(root.path)")
            return
        }
        var hits: [String] = []
        while let url = walker.nextObject() as? URL {
            let path = url.path
            if path.contains("/.git/") || path.contains("/.build/") || path.contains("/build/") { continue }
            let name = url.lastPathComponent
            if names.contains(name) {
                if allowedSuffixes.contains(where: { path.hasSuffix($0) }) { continue }
                hits.append(path)
            }
        }
        #expect(hits.isEmpty)
    }

    @Test func aSpoiledTalkHoldDoesNotSendOrRearmUntilBothModifiersAreUp() {
        var session = TalkRehearsal()
        session.flags([.control, .option, .shift], at: 0)
        session.flags(.controlOption, at: 0.05)
        session.advance(at: 0.3)
        #expect(session.plays.isEmpty)
        #expect(session.closures.isEmpty)

        session.flags([], at: 0.4)
        session.flags(.controlOption, at: 0.5)
        session.advance(at: 0.7)
        session.flags([.control, .option, .command], at: 0.9)
        #expect(session.closures == [.abort])
        #expect(session.plays.map(\.kind) == [.start, .end])

        session.flags(.controlOption, at: 1.0)
        session.advance(at: 1.2)
        #expect(session.closures == [.abort])

        session.flags(.option, at: 1.3)
        session.flags([], at: 1.4)
        session.flags(.controlOption, at: 1.5)
        session.advance(at: 1.7)
        session.flags([], at: 1.9)
        #expect(session.closures == [.abort, .end])
        #expect(session.plays.map(\.kind) == [.start, .end, .start, .end])

        var pending = TalkRehearsal()
        pending.flags(.controlOption, at: 0)
        pending.flags([.control, .option, .shift], at: 0.05)
        pending.advance(at: 0.3)
        pending.flags(.controlOption, at: 0.4)
        pending.advance(at: 0.6)
        #expect(pending.plays.isEmpty)
        #expect(pending.closures.isEmpty)
    }

    @Test func aCuePathOutsideTheApprovedListOrWithADotDotSegmentIsRefused() {
        let approved = TalkCueFiles.candidates(.start)
        let readable: (String) -> Bool = { _ in true }
        let same: (String) -> String? = { $0 }
        #expect(CueFileAdmission.admits(path: TalkCueFiles.startPath, approved: approved,
                                        isRegularFile: readable, resolvedPath: same))
        let planted = "/tmp/evil/Sounds/StartClassic.m4a"
        #expect(!approved.contains(planted))
        #expect(!CueFileAdmission.admits(path: planted, approved: approved, isRegularFile: readable, resolvedPath: same))
        let dotted = "/Applications/superwhisper.app/Contents/Resources/../Resources/StartClassic.m4a"
        #expect(!CueFileAdmission.admits(path: dotted, approved: [dotted], isRegularFile: readable, resolvedPath: same))
        let doubled = "/tmp//Sounds/StartClassic.m4a"
        #expect(!CueFileAdmission.admits(path: doubled, approved: [doubled], isRegularFile: readable, resolvedPath: same))
        #expect(!CueFileAdmission.admits(path: "file:///etc/passwd", approved: ["file:///etc/passwd"],
                                         isRegularFile: readable, resolvedPath: same))
        #expect(!CueFileAdmission.admits(path: TalkCueFiles.startPath, approved: approved,
                                         isRegularFile: readable, resolvedPath: { _ in "/etc/passwd" }))
        #expect(!CueFileAdmission.admits(path: TalkCueFiles.startPath, approved: approved,
                                         isRegularFile: { _ in false }, resolvedPath: same))
    }
}
