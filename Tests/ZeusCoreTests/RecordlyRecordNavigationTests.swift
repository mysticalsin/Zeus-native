import Foundation
import Testing
@testable import ZeusCore

@Suite("Record section navigation")
struct RecordlyRecordNavigationTests {
    private let window = RecordlySourceSelection.SelectionIntent.window(number: 42, identityToken: "w42")
    private let display = RecordlySourceSelection.SelectionIntent.display(id: 1)

    @Test func singleClickSelectsAndStaysOnTheGrid() {
        var navigation = RecordlyRecordNavigation()
        let effect = navigation.click(window, count: 1, canChoose: true, isSelected: false)
        #expect(effect == .select)
        #expect(navigation.screen == .grid)
        #expect(navigation.openCount == 0)
    }

    @Test func doubleClickSelectsAndOpensTheDetail() {
        var navigation = RecordlyRecordNavigation()
        let effect = navigation.click(window, count: 2, canChoose: true, isSelected: false)
        #expect(effect == .selectAndOpen)
        #expect(navigation.screen == .detail(window))
        #expect(navigation.detailSource == window)
        #expect(navigation.isDetail)
    }

    @Test func displaysOpenTheirOwnDetailToo() {
        var navigation = RecordlyRecordNavigation()
        navigation.click(display, count: 2, canChoose: true, isSelected: true)
        #expect(navigation.screen == .detail(display))
    }

    @Test func displaySingleClickSelectsAndOpensThePreview() {
        var navigation = RecordlyRecordNavigation()
        let effect = navigation.click(display, count: 1, canChoose: true, isSelected: false)
        #expect(effect == .selectAndOpen)
        #expect(navigation.screen == .detail(display))
        #expect(navigation.localScreenPreviewID == 1)
        #expect(navigation.openCount == 1)
        navigation.back()
        #expect(navigation.localScreenPreviewID == nil)
    }

    @Test func aWindowClickDoesNotOpenTheScreenPreview() {
        var navigation = RecordlyRecordNavigation()
        let effect = navigation.click(window, count: 1, canChoose: true, isSelected: false)
        #expect(effect == .select)
        #expect(navigation.localScreenPreviewID == nil)
    }

    @Test func displaySingleClickWhileCapturingOpensOnlyWhenSelected() {
        var navigation = RecordlyRecordNavigation()
        let blocked = navigation.click(display, count: 1, canChoose: false, isSelected: false)
        #expect(blocked == .none)
        #expect(navigation.screen == .grid)
        let opened = navigation.click(display, count: 1, canChoose: false, isSelected: true)
        #expect(opened == .open)
        #expect(navigation.screen == .detail(display))
    }

    @Test func whileCapturingOnlyTheSelectedSourceOpens() {
        var navigation = RecordlyRecordNavigation()
        let other = navigation.click(window, count: 2, canChoose: false, isSelected: false)
        #expect(other == .none)
        #expect(navigation.screen == .grid)
        let single = navigation.click(window, count: 1, canChoose: false, isSelected: true)
        #expect(single == .none)
        let selected = navigation.click(window, count: 2, canChoose: false, isSelected: true)
        #expect(selected == .open)
        #expect(navigation.screen == .detail(window))
    }

    @Test func areaAndZeroClicksDoNothing() {
        var navigation = RecordlyRecordNavigation()
        let area = RecordlySourceSelection.SelectionIntent.region(displayID: 1, x: 0, y: 0, width: 10, height: 10)
        let areaEffect = navigation.click(area, count: 2, canChoose: true, isSelected: false)
        #expect(areaEffect == .none)
        let zero = navigation.click(window, count: 0, canChoose: true, isSelected: false)
        #expect(zero == .none)
        #expect(navigation.screen == .grid)
    }

    @Test func everyOpenIsANewDetailThatStartsAtTheTop() {
        var navigation = RecordlyRecordNavigation()
        navigation.open(window)
        let first = navigation.openCount
        navigation.back()
        #expect(navigation.screen == .grid)
        navigation.open(window)
        #expect(navigation.openCount == first + 1)
        navigation.open(display)
        #expect(navigation.openCount == first + 2)
        #expect(navigation.screen == .detail(display))
    }

    @Test func detailClosesWhenItsSourceIsGoneWhileIdle() {
        var navigation = RecordlyRecordNavigation()
        navigation.open(window)
        navigation.reconcile(sourceAvailable: true, capturing: false, editor: false)
        #expect(navigation.isDetail)
        navigation.reconcile(sourceAvailable: false, capturing: true, editor: false)
        #expect(navigation.isDetail)
        navigation.reconcile(sourceAvailable: false, capturing: false, editor: false)
        #expect(navigation.screen == .grid)
    }

    @Test func savedClipReturnsToTheGrid() {
        var navigation = RecordlyRecordNavigation()
        navigation.open(display)
        navigation.reconcile(sourceAvailable: true, capturing: false, editor: true)
        #expect(navigation.screen == .grid)
    }

    @Test func pagingFitsTilesAndNeverDropsBelowOne() {
        let paging = RecordlySourceGridPaging(width: 520, height: RecordlyRecordLayout.standardTileRoomHeight,
                                              minTileWidth: RecordlyRecordLayout.windowTileMinWidth,
                                              tileHeight: RecordlyRecordLayout.windowTileHeight,
                                              spacing: RecordlyRecordLayout.gridSpacing)
        #expect(paging.columns == 3)
        #expect(paging.rows == 3)
        #expect(paging.pageSize == 9)
        let tiny = RecordlySourceGridPaging(width: 10, height: 10, minTileWidth: 150, tileHeight: 38, spacing: 6)
        #expect(tiny.pageSize == 1)
        let broken = RecordlySourceGridPaging(width: .infinity, height: .nan, minTileWidth: 0, tileHeight: 38, spacing: 6)
        #expect(broken.pageSize >= 1)
    }

    @Test func pagesClampAndSlice() {
        let paging = RecordlySourceGridPaging(columns: 3, rows: 2)
        #expect(paging.pageCount(items: 0) == 1)
        #expect(paging.pageCount(items: 6) == 1)
        #expect(paging.pageCount(items: 7) == 2)
        #expect(paging.clamp(-3, items: 7) == 0)
        #expect(paging.clamp(9, items: 7) == 1)
        #expect(paging.range(page: 0, items: 7) == 0..<6)
        #expect(paging.range(page: 1, items: 7) == 6..<7)
        #expect(paging.range(page: 5, items: 7) == 6..<7)
        #expect(paging.range(page: 0, items: 0) == 0..<0)
        #expect(paging.page(of: 0) == 0)
        #expect(paging.page(of: 6) == 1)
    }

    @Test func bothScreensFitTheTopBarPageWithoutScrolling() {
        #expect(RecordlyRecordLayout.contentHeight <= RecordlyPageLayout.innerHeight)
        #expect(RecordlyRecordLayout.minimumHeight <= RecordlyPageLayout.innerHeight)
        #expect(RecordlyRecordLayout.headerHeight + RecordlyRecordLayout.sectionGap
            + RecordlyRecordLayout.idleColumnHeight <= RecordlyPageLayout.innerHeight)
        #expect(RecordlyRecordLayout.headerHeight + RecordlyRecordLayout.sectionGap
            + RecordlyRecordLayout.capturingColumnHeight <= RecordlyPageLayout.innerHeight)
        // Three rows of window tiles fit the stage with the pager under them.
        #expect(3 * RecordlyRecordLayout.windowTileHeight + 2 * RecordlyRecordLayout.gridSpacing
            <= RecordlyRecordLayout.standardTileRoomHeight)
    }

    @Test func startStopAndSavingStayDistinct() {
        #expect(RecordlyCaptureChrome.headline(.idle) == "Record")
        #expect(RecordlyCaptureChrome.headline(.countdown(3)) == "Starting in 3")
        #expect(RecordlyCaptureChrome.headline(.starting) == "Starting")
        #expect(RecordlyCaptureChrome.headline(.recording) == "Stop")
        #expect(RecordlyCaptureChrome.headline(.stopping) == "Saving")
        #expect(RecordlyCaptureChrome.caption(.idle, sourceName: "Built-in Retina", blockedReason: nil) == "Records Built-in Retina")
        #expect(RecordlyCaptureChrome.caption(.idle, sourceName: nil, blockedReason: "Choose a display or window first.")
            == "Choose a display or window first.")
        #expect(RecordlyCaptureChrome.caption(.countdown(2), sourceName: nil, blockedReason: nil) == "Press Esc or the button to cancel")
        #expect(RecordlyCaptureChrome.caption(.starting, sourceName: nil, blockedReason: nil) == "Checking the source")
        #expect(RecordlyCaptureChrome.caption(.recording, sourceName: "Desk", blockedReason: nil) == "Saves when you stop")
        #expect(RecordlyCaptureChrome.caption(.stopping, sourceName: nil, blockedReason: nil) == "Finishing the file")
        #expect(RecordlyCaptureChrome.spokenLabel(.idle) == "Record")
        #expect(RecordlyCaptureChrome.spokenLabel(.countdown(1)) == "Cancel countdown, 1")
        #expect(RecordlyCaptureChrome.spokenLabel(.starting) == "Cancel starting the recording")
        #expect(RecordlyCaptureChrome.spokenLabel(.recording) == "Stop recording")
        #expect(RecordlyCaptureChrome.spokenLabel(.stopping) == "Stopping, unavailable")
        #expect(RecordlyCaptureChrome.press(.idle) == .start)
        #expect(RecordlyCaptureChrome.press(.countdown(1)) == .cancelCountdown)
        #expect(RecordlyCaptureChrome.press(.starting) == .cancelStart)
        #expect(RecordlyCaptureChrome.press(.recording) == .stop)
        #expect(RecordlyCaptureChrome.press(.stopping) == .ignore)
        #expect(RecordlyCaptureChrome.controlEnabled(.idle, canRecord: true))
        #expect(RecordlyCaptureChrome.controlEnabled(.idle, canRecord: false) == false)
        #expect(RecordlyCaptureChrome.controlEnabled(.recording, canRecord: false))
        #expect(RecordlyCaptureChrome.controlEnabled(.stopping, canRecord: true) == false)
    }

    @Test func runningReplacesOptionsWithLiveFeedback() {
        #expect(RecordlyCaptureChrome.column(running: false) == .setup)
        #expect(RecordlyCaptureChrome.column(running: true) == .feedback)
        #expect(RecordlyCaptureChrome.column(for: .idle) == .setup)
        #expect(RecordlyCaptureChrome.column(for: .countdown(2)) == .setup)
        #expect(RecordlyCaptureChrome.column(for: .starting) == .feedback)
        #expect(RecordlyCaptureChrome.column(for: .recording) == .feedback)
        #expect(RecordlyCaptureChrome.column(for: .stopping) == .feedback)
        #expect(RecordlyCaptureChrome.gridIdentifier == "record.grid")
        #expect(RecordlyCaptureChrome.detailIdentifier == "record.detail")
        #expect(RecordlyCaptureChrome.controlIdentifier == "record.capture")
    }

    @Test func aSavedClipOpensTheEditorAndReturnsToTheGrid() {
        #expect(RecordlyCaptureChrome.result(editorOpen: false) == .capture)
        #expect(RecordlyCaptureChrome.result(editorOpen: true) == .savedEditor)
        var navigation = RecordlyRecordNavigation()
        navigation.open(display)
        navigation.reconcile(sourceAvailable: true, capturing: false, editor: true)
        #expect(navigation.screen == .grid)
        #expect(navigation.isDetail == false)
    }

    @Test func theStandardPageDoesNotScrollAndAnUnfinishedPassDoesNotEither() {
        let minimum = RecordlyRecordLayout.minimumHeight
        #expect(RecordlyPageFit.scrolls(offeredHeight: RecordlyPageLayout.innerHeight, minimumHeight: minimum) == false)
        #expect(RecordlyPageFit.scrolls(offeredHeight: minimum, minimumHeight: minimum) == false)
        #expect(RecordlyPageFit.scrolls(offeredHeight: 0, minimumHeight: minimum) == false)
        #expect(RecordlyPageFit.scrolls(offeredHeight: -1, minimumHeight: minimum) == false)
        #expect(RecordlyPageFit.scrolls(offeredHeight: minimum - 1, minimumHeight: minimum))
    }
}
