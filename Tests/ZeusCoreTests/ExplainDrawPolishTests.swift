import Testing
@testable import ZeusCore

@Suite struct ExplainDrawPolishTests {
    @Test func aCaptionInsideTheImageStaysWhereItWasAsked() {
        let box = ExplainDrawPolish.placeCard(origin: .init(x: 440, y: 120), text: "Export as PDF",
                                              blocked: [], imageWidth: 1280, imageHeight: 800)
        let size = ExplainDrawPolish.cardSize(text: "Export as PDF")
        #expect(box.x == 440 && box.y == 120)
        #expect(box.width == size.width && box.height == size.height)
        #expect(box.height == 32)
    }

    @Test func aCaptionPastTheEdgeStaysFullyOnTheImage() {
        let box = ExplainDrawPolish.placeCard(origin: .init(x: 1275, y: 900), text: "Save",
                                              blocked: [], imageWidth: 1280, imageHeight: 800)
        #expect(box.x == 1220)
        #expect(box.y == 768)
        #expect(box.x + box.width == 1280)
        #expect(box.y + box.height == 800)
    }

    @Test func aCaptionOnARingMovesAboveIt() {
        let ring = TalkDraw.Mark(shape: .ring(center: .init(x: 100, y: 100), radius: 20), at: 0)
        let blocked = ExplainDrawPolish.strokeBoxes(marks: [ring])
        let box = ExplainDrawPolish.placeCard(origin: .init(x: 80, y: 80), text: "Hi",
                                              blocked: blocked, imageWidth: 1280, imageHeight: 800)
        #expect(box.x == 80)
        #expect(box.y == 32)
        #expect(box.y + box.height <= 100 - 20 - ExplainDrawPolish.clearance)
    }

    @Test func aCaptionOnAnArrowMovesOffTheShaft() {
        let arrow = TalkDraw.Mark(shape: .arrow(from: .init(x: 0, y: 100), to: .init(x: 200, y: 100)), at: 0)
        let blocked = ExplainDrawPolish.strokeBoxes(marks: [arrow])
        let box = ExplainDrawPolish.placeCard(origin: .init(x: 40, y: 90), text: "Hi",
                                              blocked: blocked, imageWidth: 1280, imageHeight: 800)
        #expect(box.x == 40)
        #expect(box.y == 114)
        #expect(box.y >= 100 + ExplainDrawPolish.clearance)
    }

    @Test func twoCaptionsAtOneOriginDoNotShareABox() {
        let first = ExplainDrawPolish.placeCard(origin: .init(x: 100, y: 100), text: "One",
                                                blocked: [], imageWidth: 1280, imageHeight: 800)
        let second = ExplainDrawPolish.placeCard(origin: .init(x: 100, y: 100), text: "Two",
                                                 blocked: [first], imageWidth: 1280, imageHeight: 800)
        #expect(second.y == 64)
        #expect(second.x == 100)
        #expect(second.y + second.height <= first.y)
    }

    @Test func aNonFiniteOriginAndImageStayAtTheCorner() {
        let box = ExplainDrawPolish.placeCard(origin: .init(x: .nan, y: .infinity), text: "Hi",
                                              blocked: [], imageWidth: .nan, imageHeight: -4)
        #expect(box.x == 0 && box.y == 0)
        #expect(box.width > 0 && box.height == 32)
        #expect(ExplainDrawPolish.markLineWidth == 2)
        #expect(ExplainDrawPolish.cardLineWidth == 1)
        #expect(ExplainDrawPolish.cardCornerRadius == 8)
    }

    @Test func aLongCaptionUsesASecondLineAndStaysInsideTheWidthCap() {
        let text = String(repeating: "word ", count: 20)
        let size = ExplainDrawPolish.cardSize(text: text)
        #expect(size.width == 244)
        #expect(size.height == 52)
    }
}
