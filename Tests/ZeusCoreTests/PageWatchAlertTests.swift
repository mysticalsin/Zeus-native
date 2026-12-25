import Foundation
import Testing
@testable import ZeusCore

@Suite("Page watch alerts")
struct PageWatchAlertTests {
    @Test func aConditionThatStaysTrueAlertsOnce() {
        for mode in [BrowserPageWatch.MatchMode.contains, .missing] {
            var watch = BrowserPageWatch(name: "shop", url: "https://example.com/item", matchMode: mode, needle: "in stock")
            let trueText = mode == .contains ? "now in stock" : "sold out"
            let falseText = mode == .contains ? "sold out" : "now in stock"
            var alerts: [Bool] = []
            for text in [falseText, trueText, trueText, falseText, trueText] {
                let eval = watch.evaluate(pageText: text)
                alerts.append(watch.shouldAlert(eval))
                watch.lastMatched = eval.matched
            }
            #expect(alerts == [false, true, false, false, true], "\(mode)")
        }
    }

    @Test func everyChangeStillAlerts() {
        var watch = BrowserPageWatch(name: "shop", url: "https://example.com/item", matchMode: .changed)
        var alerts: [Bool] = []
        for text in ["a", "b", "c", "c"] {
            let eval = watch.evaluate(pageText: text)
            alerts.append(watch.shouldAlert(eval))
            watch.lastMatched = eval.matched
            watch.lastDigest = eval.digest
        }
        #expect(alerts == [false, true, true, false])
    }
}
