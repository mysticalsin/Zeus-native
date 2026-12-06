import Foundation
import Testing
@testable import ZeusCore

@Suite struct RoadsterExplainCardsTests {
    @Test func roadsterExplainCaptionsAreCardsWhileThatSentencePlays() throws {
        let roadster = try #require(ExplainShowcase.plan(for: "How could a Tesla Roadster appear to fly?"))
        let car = try #require(ExplainShowcase.plan(for: "explain how a car can fly"))
        let tesla = try #require(ExplainShowcase.plan(for: "how can this Tesla fly"))
        #expect(RoadsterExplainCards.isExample(roadster))
        #expect(RoadsterExplainCards.isExample(car))
        #expect(RoadsterExplainCards.isExample(tesla))
        #expect(RoadsterExplainCards.isExample("Hey Zeus, draw on my screen how a car can fly"))

        let opening = try #require(roadster.penFrame(at: 0, audioStarts: [0, nil, nil]))
        let openingCards = RoadsterExplainCards.keepingCards(
            in: opening.draw,
            beats: RoadsterExplainCards.captionBeats(speak: true, audioStarts: [0, nil, nil], elapsed: 0, scheduledBeat: opening.beat))
        let openingChips = RoadsterExplainCards.chips(in: openingCards, imageWidth: ExplainShowcase.canvasWidth, imageHeight: ExplainShowcase.canvasHeight)
        #expect(openingChips.map(\.text) == ["upward force"])
        #expect(openingChips[0].beat == 0)
        #expect(openingChips[0].width > Double(openingChips[0].text.count))
        #expect(openingChips[0].height >= 32)
        #expect(openingChips[0].x >= 0 && openingChips[0].y >= 0)
        #expect(openingChips[0].x + openingChips[0].width <= ExplainShowcase.canvasWidth)
        #expect(openingChips[0].y + openingChips[0].height <= ExplainShowcase.canvasHeight)
        #expect(RoadsterExplainCards.clearOfStrokes(openingChips, marks: openingCards.marks))

        let beforeSpeech = RoadsterExplainCards.captionBeats(speak: true, audioStarts: [nil, nil, nil], elapsed: 1, scheduledBeat: 2)
        #expect(beforeSpeech.isEmpty)
        let hidden = RoadsterExplainCards.keepingCards(in: opening.draw, beats: beforeSpeech)
        #expect(RoadsterExplainCards.chips(in: hidden, imageWidth: 1280, imageHeight: 720).isEmpty)
        #expect(hidden.marks.contains { if case .ink = $0.shape { return true }; return false })

        let firstSentence = RoadsterExplainCards.captionBeats(speak: true, audioStarts: [0.4, nil, nil], elapsed: 0.5, scheduledBeat: 2)
        #expect(firstSentence == Set([0]))
        let mid = try #require(roadster.penFrame(at: 1.2, audioStarts: [0, 1, nil]))
        let midBeats = RoadsterExplainCards.captionBeats(speak: true, audioStarts: [0, 1, nil], elapsed: 1.2, scheduledBeat: mid.beat)
        #expect(midBeats == Set([0, 1]))
        let midCards = RoadsterExplainCards.keepingCards(in: mid.draw, beats: midBeats)
        #expect(!RoadsterExplainCards.chips(in: midCards, imageWidth: 1280, imageHeight: 720).map(\.text).contains("fly?"))

        let done = try #require(roadster.penFrame(at: 5, audioStarts: [0, 1, 2]))
        let doneBeats = RoadsterExplainCards.captionBeats(speak: true, audioStarts: [0, 1, 2], elapsed: 5, scheduledBeat: done.beat)
        let doneCards = RoadsterExplainCards.keepingCards(in: done.draw, beats: doneBeats)
        let doneChips = RoadsterExplainCards.chips(in: doneCards, imageWidth: 1280, imageHeight: 720)
        #expect(doneChips.map(\.text).contains("upward force"))
        #expect(doneChips.map(\.text).contains("fly?"))
        #expect(doneChips.allSatisfy { $0.beat == 0 || $0.beat == 2 })
        #expect(RoadsterExplainCards.clearOfStrokes(doneChips, marks: doneCards.marks))

        let silent = RoadsterExplainCards.captionBeats(speak: false, audioStarts: [nil, nil, nil], elapsed: 0, scheduledBeat: 0)
        #expect(silent == Set([0]))
        let silentDone = RoadsterExplainCards.captionBeats(speak: false, audioStarts: [nil, nil, nil], elapsed: 0, scheduledBeat: 2)
        #expect(silentDone == Set([0, 1, 2]))

        #expect(RoadsterExplainCards.isExample("explain how a bird can fly") == false)
        #expect(RoadsterExplainCards.isExample("explain how bread rises") == false)
        #expect(RoadsterExplainCards.isExample("explain how photosynthesis works") == false)
        #expect(RoadsterExplainCards.isExample("how can I open Safari") == false)
        let bird = try #require(ExplainShowcase.plan(for: "explain how a bird can fly"))
        #expect(bird.travels)
        #expect(RoadsterExplainCards.isExample(bird) == false)
    }

    @Test func aCaptionOnARingMovesClearOfTheStroke() {
        let draw = TalkDraw(screen: 1, marks: [
            .init(shape: .ring(center: .init(x: 100, y: 100), radius: 30), at: 0),
            .init(shape: .card(origin: .init(x: 100, y: 100), text: "upward force"), at: 0),
        ])
        let chips = RoadsterExplainCards.chips(in: draw, imageWidth: 1280, imageHeight: 720)
        let chip = chips[0]
        #expect(chip.text == "upward force")
        #expect(chip.x > 100)
        #expect(chip.y == 100)
        #expect(chip.x >= 0 && chip.y >= 0)
        #expect(chip.x + chip.width <= 1280)
        #expect(chip.y + chip.height <= 720)
        #expect(RoadsterExplainCards.clearOfStrokes(chips, marks: draw.marks))
    }
}
