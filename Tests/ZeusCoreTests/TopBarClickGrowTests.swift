import Foundation
import Testing
@testable import ZeusCore

/// Click-grow is one curve, and every top-bar icon uses it.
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

    @Test func everyChromeIconIsInTheClickGrowSet() {
        #expect(TopBarClickGrow.chromeSymbols.count == Set(TopBarClickGrow.chromeSymbols).count)
        for symbol in TopBarClickGrow.chromeSymbols {
            #expect(TopBarClickGrow.grows(symbol))
            #expect(!TopBarTab.allCases.map(\.symbol).contains(symbol), "\(symbol) is a tab glyph, not chrome")
        }
    }

    @Test func everyIconSharesOnePeakAboveRest() {
        #expect(TopBarClickGrow.peak > 1)
        #expect(TopBarClickGrow.rise > 0)
        #expect(TopBarClickGrow.settle > 0)
        #expect(TopBarClickGrow.duration == TopBarClickGrow.rise + TopBarClickGrow.settle)
        let symbols = TopBarClickGrow.symbols
        #expect(symbols.count == Set(symbols).count)
        #expect(!symbols.isEmpty)
        for symbol in symbols {
            let grown = TopBarClickGrow.scale(symbol: symbol, elapsed: TopBarClickGrow.rise, reduceMotion: false)
            #expect(grown == TopBarClickGrow.peak)
            #expect(grown == TopBarClickGrow.scale(elapsed: TopBarClickGrow.rise, reduceMotion: false))
        }
        #expect(TopBarClickGrow.scale(symbol: "not.a.top.bar.icon", elapsed: TopBarClickGrow.rise, reduceMotion: false) == 1)
    }

    @Test func aClickGrowsThenReturnsToRest() {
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

    @Test func reduceMotionKeepsEveryIconAtRest() {
        for symbol in TopBarClickGrow.symbols {
            for elapsed in [0.0, TopBarClickGrow.rise / 2, TopBarClickGrow.rise, TopBarClickGrow.duration] {
                #expect(TopBarClickGrow.scale(symbol: symbol, elapsed: elapsed, reduceMotion: true) == 1)
            }
        }
        #expect(TopBarClickGrow.scale(elapsed: TopBarClickGrow.rise, reduceMotion: true) == 1)
    }
}
