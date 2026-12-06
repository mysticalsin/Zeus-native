import Foundation
import Testing
@testable import ZeusCore

/// One click-grow curve, shared by every top-bar icon, including the last.
@Suite("Top bar click grow")
struct TopBarClickGrowTests {
    @Test func everyTabIconIsInTheClickGrowSet() {
        let symbols = TopBarClickGrow.symbols
        #expect(TopBarTab.allCases.count == Set(TopBarTab.allCases.map(\.symbol)).count)
        for tab in TopBarTab.allCases {
            #expect(TopBarClickGrow.grows(tab.symbol), "\(tab.rawValue) \(tab.symbol)")
            #expect(symbols.contains(tab.symbol))
        }
    }

    @Test func theTrailingIconsAreTheLastAndShareThePeak() {
        let trailing = TopBarClickGrow.trailingSymbols
        #expect(trailing == ["gearshape", "xmark", "ellipsis"])
        #expect(trailing.count == Set(trailing).count)
        for symbol in trailing {
            #expect(!TopBarTab.allCases.map(\.symbol).contains(symbol), "\(symbol) is a tab glyph, not a trailing icon")
            #expect(TopBarClickGrow.grows(symbol))
            let grown = TopBarClickGrow.scale(symbol: symbol, elapsed: TopBarClickGrow.rise, reduceMotion: false)
            #expect(grown == TopBarClickGrow.peak)
        }
        #expect(TopBarClickGrow.symbols.suffix(trailing.count).elementsEqual(trailing))
        #expect(TopBarClickGrow.symbols.last == "ellipsis")
        #expect(TopBarClickGrow.peak == MotionTokens.iconGrowPeak)
        #expect(TopBarClickGrow.peak > 1)
        #expect(MotionTokens.pressScale < 1)
    }

    @Test func theLastIconGrowsOnTheSameCurve() {
        let count = TopBarClickGrow.symbols.count
        #expect(count > 1)
        let samples = [
            0.0,
            TopBarClickGrow.rise / 2,
            TopBarClickGrow.rise,
            TopBarClickGrow.rise + TopBarClickGrow.settle / 2,
            TopBarClickGrow.duration,
            TopBarClickGrow.duration + 0.5,
        ]
        for elapsed in samples {
            let first = TopBarClickGrow.scale(index: 0, count: count, elapsed: elapsed, reduceMotion: false)
            let last = TopBarClickGrow.scale(index: count - 1, count: count, elapsed: elapsed, reduceMotion: false)
            let shared = TopBarClickGrow.scale(elapsed: elapsed, reduceMotion: false)
            #expect(last == first)
            #expect(last == shared)
            #expect(last >= 1)
        }
        let peak = TopBarClickGrow.rise
        #expect(TopBarClickGrow.scale(index: -1, count: count, elapsed: peak, reduceMotion: false) == 1)
        #expect(TopBarClickGrow.scale(index: count, count: count, elapsed: peak, reduceMotion: false) == 1)
        #expect(TopBarClickGrow.scale(index: 0, count: 0, elapsed: peak, reduceMotion: false) == 1)
        #expect(TopBarClickGrow.scale(symbol: "not.a.top.bar.icon", elapsed: peak, reduceMotion: false) == 1)
    }

    @Test func aClickGrowsThenReturnsToRest() {
        #expect(TopBarClickGrow.rise > 0)
        #expect(TopBarClickGrow.settle > 0)
        #expect(TopBarClickGrow.duration == TopBarClickGrow.rise + TopBarClickGrow.settle)
        let rise = TopBarClickGrow.rise
        let midRise = TopBarClickGrow.scale(elapsed: rise / 2, reduceMotion: false)
        let linearMid = 1 + (TopBarClickGrow.peak - 1) * 0.5
        #expect(TopBarClickGrow.scale(elapsed: 0, reduceMotion: false) == 1)
        #expect(midRise > linearMid)
        #expect(midRise < TopBarClickGrow.peak)
        #expect(TopBarClickGrow.scale(elapsed: rise, reduceMotion: false) == TopBarClickGrow.peak)
        let midSettle = TopBarClickGrow.scale(elapsed: rise + TopBarClickGrow.settle / 2, reduceMotion: false)
        #expect(midSettle > 1)
        #expect(midSettle < TopBarClickGrow.peak)
        #expect(TopBarClickGrow.scale(elapsed: TopBarClickGrow.duration, reduceMotion: false) == 1)
        #expect(TopBarClickGrow.scale(elapsed: TopBarClickGrow.duration + 1, reduceMotion: false) == 1)
        #expect(TopBarClickGrow.scale(elapsed: -0.01, reduceMotion: false) == 1)
        #expect(TopBarClickGrow.scale(elapsed: .nan, reduceMotion: false) == 1)
        #expect(TopBarClickGrow.scale(elapsed: .infinity, reduceMotion: false) == 1)
    }

    @Test func theGrowRisesThenFallsWithoutShrinking() {
        let steps = 60
        var rising = 1.0
        for step in 0...steps {
            let elapsed = TopBarClickGrow.rise * Double(step) / Double(steps)
            let scale = TopBarClickGrow.scale(elapsed: elapsed, reduceMotion: false)
            #expect(scale >= 1)
            #expect(scale <= TopBarClickGrow.peak)
            #expect(scale + 1e-9 >= rising)
            rising = scale
        }
        #expect(rising == TopBarClickGrow.peak)
        var falling = TopBarClickGrow.peak
        for step in 0...steps {
            let elapsed = TopBarClickGrow.rise + TopBarClickGrow.settle * Double(step) / Double(steps)
            let scale = TopBarClickGrow.scale(elapsed: elapsed, reduceMotion: false)
            #expect(scale >= 1)
            #expect(scale <= TopBarClickGrow.peak)
            #expect(scale <= falling + 1e-9)
            falling = scale
        }
        #expect(falling == 1)
    }

    @Test func reduceMotionKeepsTheLastIconAtRest() {
        let count = TopBarClickGrow.symbols.count
        let samples = [0.0, TopBarClickGrow.rise / 2, TopBarClickGrow.rise, TopBarClickGrow.duration]
        for elapsed in samples {
            #expect(TopBarClickGrow.scale(index: count - 1, count: count, elapsed: elapsed, reduceMotion: true) == 1)
            #expect(TopBarClickGrow.scale(index: 0, count: count, elapsed: elapsed, reduceMotion: true) == 1)
            for symbol in TopBarClickGrow.symbols {
                #expect(TopBarClickGrow.scale(symbol: symbol, elapsed: elapsed, reduceMotion: true) == 1)
            }
        }
        #expect(TopBarClickGrow.scale(elapsed: TopBarClickGrow.rise, reduceMotion: true) == 1)
    }
}
