import Testing
@testable import ZeusCore

struct FaceAuthDrawTests {
    private func cards(_ plan: FaceAuthDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theKnownTripleNamesNoFaceIDAndNoStoredLogin() {
        let plan = FaceAuthDraw.plan(face: "None", held: "Not stored", unlock: "Mac")
        #expect(cards(plan) == ["Unlock", "Face ID: None", "Login: Not stored", "Unlock: Mac"])
        #expect(FaceAuthAsk.line(face: "None", held: "Not stored", unlock: "Mac") == FaceAuthAsk.sentence)
        #expect(FaceAuthAsk.sentence.contains("macOS has no Face ID"))
        #expect(FaceAuthAsk.sentence.contains("an app cannot unlock the Mac login screen by itself"))
        #expect(FaceAuthAsk.sentence.contains("Zeus never stores, reads, asks for or types the macOS login password"))
        #expect(FaceAuthAsk.sentence.contains("Zeus never unlocks the Mac"))
        #expect(FaceAuthAsk.sentence.contains("Unlocking stays with the system: password, Touch ID, Apple Watch"))
        #expect(plan.boltCaption(at: 0) == "Unlock")
        #expect(plan.boltCaption(at: ExplainBeatSchedule.gap) == "Face ID: None")
        #expect(plan.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Unlock: Mac")
        #expect(plan.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
    }

    @Test func aPasswordEnrollmentOrOtherWordIsNotDrawn() {
        let secret = "hunter2"
        let refused = FaceAuthDraw.plan(face: "On", held: secret, unlock: "Zeus")
        #expect(cards(refused) == ["Unlock", "Can't"])
        #expect(FaceAuthAsk.line(face: "On", held: secret, unlock: "Zeus") == "I can't read Face ID or local authentication.")
        #expect(!cards(refused).joined(separator: "\n").contains(secret))
        #expect(!refused.draw.json.contains(secret))
        let saved = FaceAuthDraw.plan(face: "None", held: "Saved", unlock: "Mac")
        #expect(cards(saved) == ["Unlock", "Can't"])
        #expect(!cards(saved).joined(separator: "\n").contains("Saved"))
        let enrolled = FaceAuthDraw.plan(face: "Enrolled", held: "Not stored", unlock: "Mac")
        #expect(cards(enrolled) == ["Unlock", "Can't"])
        #expect(FaceAuthAsk.line(face: "None", held: "Not stored hunter2", unlock: "Mac") == FaceAuthAsk.unread)
    }

    @Test func facePresenceAndKeepStayOffThisAsk() {
        #expect(FaceAuthAsk.matches("is Face ID on"))
        #expect(FaceAuthAsk.matches("Hey Zeus, how's local auth?"))
        #expect(FaceAuthAsk.matches("does this Mac have Face ID"))
        #expect(FaceAuthAsk.matches("can Zeus unlock the Mac"))
        #expect(FaceAuthAsk.matches("does Zeus store a login password"))
        #expect(FaceAuthAsk.matches("is Touch ID on"))
        #expect(!FaceAuthAsk.matches("how is face presence"))
        #expect(!FaceAuthAsk.matches("is face presence on"))
        #expect(!FaceAuthAsk.matches("is my face present"))
        #expect(!FaceAuthAsk.matches("how's face presence set"))
        #expect(!FaceAuthAsk.matches("local permission settings"))
        #expect(!FaceAuthAsk.matches("is full disk access on"))
        #expect(!FaceAuthAsk.matches("what does the keep saved button say"))
        #expect(!FaceAuthAsk.matches("how's the heat"))
        #expect(!KeepButtonAsk.matches("is Face ID on"))
        #expect(!FaceAsk.matches("is face id on"))
        #expect(!FacePresenceSetAsk.matches("how is local authentication set"))
        #expect(!LocalAccessAsk.matches("how is local auth"))
    }
}
