import Testing
@testable import ZeusCore

@Suite("Color words")
struct ColorWordsTests {
    @Test func redIsHexRgbHslAndSwiftUI() {
        let reading = ColorWords.reading(.init(red: 255, green: 0, blue: 0))
        #expect(reading?.hex == "#FF0000")
        #expect(reading?.rgb == "rgb(255, 0, 0)")
        #expect(reading?.hsl == "hsl(0, 100%, 50%)")
        #expect(reading?.swiftUI == "Color(red: 1.000, green: 0.000, blue: 0.000)")
    }

    @Test func whiteAndBlackStayNeutral() {
        let white = ColorWords.reading(.init(red: 255, green: 255, blue: 255))
        let black = ColorWords.reading(.init(red: 0, green: 0, blue: 0))
        #expect(white?.hex == "#FFFFFF")
        #expect(white?.hsl == "hsl(0, 0%, 100%)")
        #expect(black?.hex == "#000000")
        #expect(black?.hsl == "hsl(0, 0%, 0%)")
        #expect(black?.swiftUI == "Color(red: 0.000, green: 0.000, blue: 0.000)")
    }

    @Test func aChannelOutsideZeroTo255IsRefused() {
        #expect(ColorWords.reading(.init(red: 256, green: 0, blue: 0)) == nil)
        #expect(ColorWords.reading(.init(red: -1, green: 10, blue: 10)) == nil)
        #expect(ColorWords.reading(.init(red: 18, green: 52, blue: 86))?.hex == "#123456")
    }
}
