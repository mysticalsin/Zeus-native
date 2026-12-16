import Foundation
import Testing
import ZeusCore

@Suite("Desktop numbered navigation")
struct DesktopNumbersTests {
    private let bounds = DesktopRect(x: 0, y: 0, width: 1000, height: 800)

    private func candidates(_ unnamed: [DesktopRawControl], windowID: String = "win-a") -> [DesktopMappedControl] {
        DesktopControlMap.numberCandidates(
            snapshot: DesktopControlSnapshot(windowID: windowID, controls: [], unnamedControls: unnamed),
            bounds: bounds
        )
    }

    private let icons = [
        worldControl("far", "", x: 700, y: 400),
        worldControl("topright", "", x: 600, y: 40),
        worldControl("topleft", "", x: 100, y: 40),
    ]

    // MARK: Which controls get a number

    @Test func onlyControlsWithoutAnAXNameAreNumberedByDefault() {
        let snapshot = DesktopControlSnapshot(
            windowID: "win-a",
            controls: [worldControl("save", "Save")],
            unnamedControls: [worldControl("icon", "", x: 500, y: 500)]
        )
        let fallback = DesktopControlMap.numberCandidates(snapshot: snapshot, bounds: bounds)
        #expect(fallback.map(\.target.control.id) == ["icon"])
        let everything = DesktopControlMap.numberCandidates(snapshot: snapshot, bounds: bounds, includeNamed: true)
        #expect(Set(everything.map(\.target.control.id)) == ["save", "icon"])
    }

    @Test func numbersFollowReadingOrderAndStartAtOne() {
        var numbers = DesktopNumbers()
        let badges = numbers.show(candidates: candidates(icons), windowID: "win-a", nowMs: 0)
        #expect(badges.map(\.number) == [1, 2, 3])
        // topleft, topright, then the lower one.
        #expect(badges.map(\.x) == [Int(((100 + 40) * 1000.0 / 1000).rounded()), Int(((600 + 40) * 1000.0 / 1000).rounded()), Int(((700 + 40) * 1000.0 / 1000).rounded())])
    }

    @Test func badgesCarryPositionsOnlyAndNeverNames() {
        var numbers = DesktopNumbers()
        let mapped = DesktopControlMap.numberCandidates(
            snapshot: DesktopControlSnapshot(windowID: "w", controls: [worldControl("save", "Save")], unnamedControls: []),
            bounds: bounds,
            includeNamed: true
        )
        let badges = numbers.show(candidates: mapped, windowID: "w", nowMs: 0)
        #expect(!String(describing: badges).contains("Save"))
    }

    @Test func atMostNinetyNineControlsAreNumbered() {
        var numbers = DesktopNumbers()
        let many = (0..<150).map { worldControl("c\($0)", "", x: Double($0 % 50) * 15, y: Double($0 / 50) * 40) }
        #expect(numbers.show(candidates: candidates(many), windowID: "win-a", nowMs: 0).count == 99)
    }

    // MARK: Picks

    @Test func aPickReturnsAClickAtTheBadgeAndIsAlwaysReviewed() throws {
        var numbers = DesktopNumbers()
        _ = numbers.show(candidates: candidates(icons), windowID: "win-a", nowMs: 0)
        let pick = try numbers.pick(number: 2, windowID: "win-a", nowMs: 1_000).get()
        #expect(pick.number == 2)
        #expect(pick.requiresReview)
        #expect(pick.step.action == .click)
        #expect(pick.step.x == 640)
        #expect(pick.step.y == 69, "centre y 55 of 800 on the 0...1000 scale")
        #expect(DesktopActionGuardPolicy.needsReview(pick.step), "the review floor catches it whatever the pick carries")
        #expect(!DesktopActionGuardPolicy.runsWithoutReview(pick.step))
        #expect(pick.target.control.id == "topright", "the executor can still re-verify the control")
    }

    @Test func aSuccessfulPickConsumesTheWholeList() throws {
        var numbers = DesktopNumbers()
        _ = numbers.show(candidates: candidates(icons), windowID: "win-a", nowMs: 0)
        _ = try numbers.pick(number: 1, windowID: "win-a", nowMs: 100).get()
        #expect(!numbers.isShowing)
        #expect(numbers.badges(nowMs: 100).isEmpty)
        #expect(numbers.pick(number: 2, windowID: "win-a", nowMs: 200) == .failure(.notShowing), "one pick per list")
    }

    @Test func refsExpireAfterTwentySecondsAndAnExpiredPickClearsTheList() {
        var numbers = DesktopNumbers()
        _ = numbers.show(candidates: candidates(icons), windowID: "win-a", nowMs: 5_000)
        #expect(numbers.badges(nowMs: 24_999).count == 3)
        #expect(numbers.badges(nowMs: 25_001).isEmpty, "badges are hidden once the refs are older than 20 s")
        #expect(numbers.pick(number: 1, windowID: "win-a", nowMs: 25_001) == .failure(.expired))
        #expect(!numbers.isShowing)
        #expect(DesktopNumbers.referenceLifetimeMs == 20_000)
    }

    @Test func aPickJustInsideTheWindowStillWorks() throws {
        var numbers = DesktopNumbers()
        _ = numbers.show(candidates: candidates(icons), windowID: "win-a", nowMs: 0)
        _ = try numbers.pick(number: 3, windowID: "win-a", nowMs: 20_000).get()
    }

    @Test func anUnknownNumberIsRefusedAndKeepsTheListForARetry() throws {
        var numbers = DesktopNumbers()
        _ = numbers.show(candidates: candidates(icons), windowID: "win-a", nowMs: 0)
        #expect(numbers.pick(number: 0, windowID: "win-a", nowMs: 1) == .failure(.unknownNumber))
        #expect(numbers.pick(number: 4, windowID: "win-a", nowMs: 1) == .failure(.unknownNumber))
        #expect(numbers.isShowing)
        _ = try numbers.pick(number: 3, windowID: "win-a", nowMs: 2).get()
    }

    @Test func aPickInAnotherWindowIsRefusedAndClearsTheList() {
        var numbers = DesktopNumbers()
        _ = numbers.show(candidates: candidates(icons), windowID: "win-a", nowMs: 0)
        #expect(numbers.pick(number: 1, windowID: "win-b", nowMs: 1) == .failure(.windowChanged))
        #expect(!numbers.isShowing)
    }

    @Test func stopClearsTheNumbers() {
        var numbers = DesktopNumbers()
        _ = numbers.show(candidates: candidates(icons), windowID: "win-a", nowMs: 0)
        numbers.clear()
        #expect(!numbers.isShowing)
        #expect(numbers.pick(number: 1, windowID: "win-a", nowMs: 1) == .failure(.notShowing))
    }

    @Test func showingAgainReplacesTheOldList() throws {
        var numbers = DesktopNumbers()
        _ = numbers.show(candidates: candidates(icons), windowID: "win-a", nowMs: 0)
        _ = numbers.show(candidates: candidates([worldControl("only", "", x: 10, y: 10)]), windowID: "win-a", nowMs: 5_000)
        #expect(numbers.pick(number: 2, windowID: "win-a", nowMs: 5_001) == .failure(.unknownNumber))
        #expect(try numbers.pick(number: 1, windowID: "win-a", nowMs: 5_002).get().target.control.id == "only")
    }

    // MARK: Spoken commands

    @Test func showHideAndPickCommandsParse() {
        #expect(DesktopNumbers.parse("show numbers") == .show)
        #expect(DesktopNumbers.parse("Show the numbers.") == .show)
        #expect(DesktopNumbers.parse("hide numbers") == .hide)
        #expect(DesktopNumbers.parse("click 7") == .pick(7))
        #expect(DesktopNumbers.parse("click number 12") == .pick(12))
        #expect(DesktopNumbers.parse("Click number seven.") == .pick(7))
        #expect(DesktopNumbers.parse("click twenty-three") == .pick(23))
        #expect(DesktopNumbers.parse("click number ninety nine") == .pick(99))
    }

    @Test func ordinaryClickPhrasesAreNotNumberCommands() {
        #expect(DesktopNumbers.parse("click save") == nil)
        #expect(DesktopNumbers.parse("click the 3rd result") == nil)
        #expect(DesktopNumbers.parse("scroll down") == nil)
        #expect(DesktopNumbers.parse("click number 0") == .invalidNumber)
        #expect(DesktopNumbers.parse("click number 100") == .invalidNumber)
        #expect(DesktopNumbers.parse("") == nil)
    }
}
