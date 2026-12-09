import Testing
@testable import ZeusCore

@Suite struct SpokenPointingAskTests {
    private let file = PointingProposalCandidate(id: "t3", isSecure: false, label: "File")
    private let fileMenu = PointingProposalCandidate(id: "t4", isSecure: false, label: "File Menu")
    private let password = PointingProposalCandidate(id: "t5", isSecure: true, label: "Password")

    @Test func aSpokenPointAtFileIsAGuide() {
        let shown = SpokenPointingAsk.show(in: "point at the File menu", candidates: [file, fileMenu, password])
        #expect(shown?.targetID == "t4")
        #expect(shown?.bolt == "Point at File Menu")
        #expect(shown?.spoken == "File Menu is right here.")
        #expect(PointerGuideCaptionSplit.boltText(shown?.bolt ?? "") == shown?.bolt)
    }

    @Test func aSpokenHighlightAndOutlineUseTheSameGuide() {
        let highlighted = SpokenPointingAsk.show(in: "highlight the File menu", candidates: [file, fileMenu, password])
        #expect(highlighted?.targetID == "t4")
        #expect(highlighted?.bolt == "Highlight File Menu")
        #expect(highlighted?.spoken == "File Menu is right here.")
        let outlined = SpokenPointingAsk.show(in: "outline File", candidates: [fileMenu, file])
        #expect(outlined?.targetID == "t3")
        #expect(outlined?.bolt == "Outline File")
        #expect(SpokenPointingAsk.isAsk("highlight how a car can fly") == false)
        #expect(SpokenPointingAsk.show(in: "highlight javascript:alert(1)", candidates: [file]) == nil)
    }

    @Test func anExactShortLabelBeatsALongerOne() {
        let shown = SpokenPointingAsk.show(in: "show me File", candidates: [fileMenu, file])
        #expect(shown?.targetID == "t3")
        #expect(shown?.bolt == "Point at File")
    }

    @Test func aSecureFieldIsNotPointed() {
        #expect(SpokenPointingAsk.show(in: "point at Password", candidates: [password]) == nil)
    }

    @Test func anExactSecretDoesNotFallThroughToANeighbor() {
        let settings = PointingProposalCandidate(id: "t6", isSecure: false, label: "Password settings")
        #expect(SpokenPointingAsk.show(in: "point at Password", candidates: [password, settings]) == nil)
        let shown = SpokenPointingAsk.show(in: "point at Password settings", candidates: [password, settings])
        #expect(shown?.targetID == "t6")
    }

    @Test func aBareSecretNameIsRefusedEvenWhenTheFieldIsNotMarkedSecure() {
        let apiKey = PointingProposalCandidate(id: "t7", isSecure: false, label: "API key")
        #expect(SpokenPointingAsk.show(in: "show me the API key", candidates: [apiKey, file]) == nil)
    }

    @Test func anOpenOrALinkIsNotAPointingAsk() {
        let candidates = [file]
        #expect(SpokenPointingAsk.show(in: "open Safari", candidates: candidates) == nil)
        #expect(SpokenPointingAsk.show(in: "point at javascript:alert(1)", candidates: candidates) == nil)
        #expect(SpokenPointingAsk.show(in: "show me https://example.com", candidates: candidates) == nil)
        #expect(SpokenPointingAsk.show(in: "point at data:text/html,hello", candidates: candidates) == nil)
        #expect(SpokenPointingAsk.show(in: "show me file:notes", candidates: candidates) == nil)
        let mailto = PointingProposalCandidate(id: "t9", isSecure: false, label: "Mailto File")
        #expect(SpokenPointingAsk.show(in: "point at mailto:File", candidates: [mailto]) == nil)
        #expect(SpokenPointingAsk.show(in: "highlight about:This Mac", candidates: [
            PointingProposalCandidate(id: "t10", isSecure: false, label: "About This Mac"),
        ]) == nil)
        #expect(SpokenPointingAsk.show(in: "outline blob:File", candidates: [file]) == nil)
        let about = SpokenPointingAsk.show(in: "point at About This Mac", candidates: [
            PointingProposalCandidate(id: "t10", isSecure: false, label: "About This Mac"),
        ])
        #expect(about?.targetID == "t10")
    }

    @Test func aBareSecretAskDoesNotRingALongerControl() {
        let settings = PointingProposalCandidate(id: "t6", isSecure: false, label: "Password settings")
        #expect(SpokenPointingAsk.show(in: "point at the password", candidates: [settings]) == nil)
        #expect(SpokenPointingAsk.show(in: "highlight the API key", candidates: [
            PointingProposalCandidate(id: "t8", isSecure: false, label: "API key help"),
        ]) == nil)
        let shown = SpokenPointingAsk.show(in: "point at Password settings", candidates: [settings])
        #expect(shown?.targetID == "t6")
        #expect(shown?.bolt == "Point at Password settings")
    }

    @Test func aMissingControlStaysOffTheModel() {
        #expect(SpokenPointingAsk.blocksModel("point at the File menu"))
        #expect(SpokenPointingAsk.held("point at the File menu") == SpokenPointingAsk.notFound)
        #expect(SpokenPointingAsk.notFound.bolt == "Not found")
        #expect(SpokenPointingAsk.blocksModel("open Safari") == false)
        #expect(SpokenPointingAsk.held("open Safari") == nil)
        #expect(SpokenPointingAsk.held("show me how a car can fly") == nil)
        #expect(SpokenPointingAsk.blocksModel("point at the password"))
        #expect(SpokenPointingAsk.isAsk("point at the password") == false)
        #expect(SpokenPointingAsk.held("point at the password") == SpokenPointingAsk.secret)
        #expect(SpokenPointingAsk.held("highlight the API key")?.bolt == "Secret")
        #expect(SpokenPointingAsk.held("point at Password settings") == SpokenPointingAsk.notFound)
    }

    @Test func anExplainHowStaysOffThisPath() {
        #expect(SpokenPointingAsk.isAsk("show me how a car can fly") == false)
        #expect(SpokenPointingAsk.show(in: "show me how a car can fly", candidates: [file]) == nil)
    }

    @Test func anEmptyAskShowsNothing() {
        #expect(SpokenPointingAsk.show(in: "   ", candidates: [file]) == nil)
        #expect(SpokenPointingAsk.show(in: "show me", candidates: [file]) == nil)
        #expect(SpokenPointingAsk.show(in: "point at File", candidates: []) == nil)
    }

    @Test func screenTextGuidesARingTheAccessibilityTreeMissed() {
        let boxes = [
            SpokenPointingAsk.ScreenTextBox(id: "o1", text: "Ring"),
            SpokenPointingAsk.ScreenTextBox(id: "o2", text: "File"),
        ]
        let shown = SpokenPointingAsk.screenTextGuide(in: "point at the ring", boxes: boxes)
        #expect(shown?.targetID == "o1")
        #expect(shown?.spoken == "Ring is right here.")
        #expect(shown?.bolt == "Point at Ring")
        #expect(SpokenPointingAsk.screenTextGuide(in: "point at the password", boxes: [
            SpokenPointingAsk.ScreenTextBox(id: "o3", text: "Password"),
        ]) == nil)
        #expect(SpokenPointingAsk.screenTextGuide(in: "open Safari", boxes: boxes) == nil)
    }

    @Test func aMissedRingAskStillDrawsAtThePointer() {
        #expect(PointingRingFallback.usesPointerRing(utterance: "point at the ring", matched: false))
        #expect(PointingRingFallback.spoken == "The ring is right here.")
        #expect(!PointingRingFallback.usesPointerRing(utterance: "point at the ring", matched: true))
        #expect(!PointingRingFallback.usesPointerRing(utterance: "point at File", matched: false))
        #expect(!PointingRingFallback.usesPointerRing(utterance: "point at the password", matched: false))
        #expect(!PointingRingFallback.usesPointerRing(utterance: "open Safari", matched: false))
    }

    @Test func aVisibleScreenDoesNotUseTheNotFoundLine() {
        #expect(PointingVisibleMiss.drawsAnyway(isPointAsk: true, sawLabels: true))
        #expect(PointingVisibleMiss.spoken != SpokenPointingAsk.notFound.spoken)
        #expect(!PointingVisibleMiss.spoken.lowercased().contains("couldn't find that on screen"))
        #expect(!PointingVisibleMiss.drawsAnyway(isPointAsk: true, sawLabels: false))
        #expect(!PointingVisibleMiss.drawsAnyway(isPointAsk: false, sawLabels: true))
    }

    @Test func aTargetTheGateRefusesIsNotShown() {
        let broken = PointingProposalCandidate(id: "file", isSecure: false, label: "File")
        #expect(SpokenPointingAsk.show(in: "point at File", candidates: [broken]) == nil)
    }

    @Test func trailingUIFillerNounMatchesPlainControlWhileSecretsStayRefused() {
        let share = PointingProposalCandidate(id: "t11", isSecure: false, label: "Share")
        let search = PointingProposalCandidate(id: "t12", isSecure: false, label: "Search")
        let shown = SpokenPointingAsk.show(in: "where is the Share button", candidates: [share, search])
        #expect(shown?.targetID == "t11")
        #expect(shown?.bolt == "Point at Share")

        let highlighted = SpokenPointingAsk.show(in: "highlight the Search field", candidates: [share, search])
        #expect(highlighted?.targetID == "t12")

        // Exact multi-word label still wins over stripped fallback.
        let exact = SpokenPointingAsk.show(in: "point at the File menu", candidates: [file, fileMenu])
        #expect(exact?.targetID == "t4")

        // Bare secret with a container noun stays blocked from both local guide and vision model handoff.
        #expect(SpokenPointingAsk.show(in: "point at the password field", candidates: [password, share]) == nil)
        #expect(SpokenPointingAsk.held("point at the password field") == SpokenPointingAsk.secret)
        #expect(SpokenPointingAsk.held("point at the password bar") == SpokenPointingAsk.secret)
        #expect(SpokenPointingAsk.held("point at the password text field") == SpokenPointingAsk.secret)
        #expect(SpokenPointingAsk.held("show me the API key box") == SpokenPointingAsk.secret)
    }
}
