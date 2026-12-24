import AppKit
import SwiftUI
import ZeusCore

/// Recordly export speaks the format, size, quality, and cursor follow. It does not export or start a recording.
enum RecordlyExportVoice {
    @MainActor static var speakExport: () -> Void = {}
}

/// Recordly capture speaks the source and system audio. It does not start a recording or list windows.
enum RecordlyCaptureVoice {
    @MainActor static var speakCapture: () -> Void = {}
}

/// The Recordly screen speaks capture or editor, and whether a recording is open. It does not start one.
enum RecordlyScreenVoice {
    @MainActor static var speakScreen: () -> Void = {}
}

/// The Recordly button speaks the word on it, and the countdown digit. It does not start or stop a recording.
enum RecordlyButtonVoice {
    @MainActor static var speakButton: () -> Void = {}
}

/// The Recordly clock speaks whether it is hidden, recording, or saving, and the time it prints.
/// It does not start or stop a recording.
enum RecordlyClockVoice {
    @MainActor static var speakClock: () -> Void = {}
}

/// Recordly's notices speak whether Screen Recording is on, and whether a notice or another try is waiting.
/// The notice words stay unspoken. Nothing is opened or retried.
enum RecordlyBannerVoice {
    @MainActor static var speakBanner: () -> Void = {}
}

/// Try again and Open Screen Recording settings. Nothing is retried or opened.
enum NoticeButtonVoice {
    @MainActor static var speakNotice: () -> Void = {}
    @MainActor static var onCapture = false
    @MainActor static var retry = "Hidden"
    @MainActor static var open = "Hidden"

    @MainActor static func sync(capture: Bool, retry: Bool, open: Bool) {
        onCapture = capture
        self.retry = capture && retry ? "Shown" : "Hidden"
        self.open = capture && open ? "Shown" : "Hidden"
    }

    @MainActor static func close() {
        onCapture = false
        retry = "Hidden"
        open = "Hidden"
    }
}

/// The Recordly chips speak whether system audio is off, on, or locked, and whether cursor zoom is on.
/// Nothing is toggled or started.
enum RecordlyChipVoice {
    @MainActor static var speakChips: () -> Void = {}
}

/// The saved clip speaks how many zoom regions it has, and whether a save warning or a recovery note is up.
/// The warning words and the file name stay unspoken. Nothing is exported or opened.
enum RecordlyClipVoice {
    @MainActor static var speakClip: () -> Void = {}
}

/// The Recordly New button speaks whether it is ready, dim during an export, or hidden while asking first.
/// Nothing is exported or discarded.
enum RecordlyNewVoice {
    @MainActor static var speakNew: () -> Void = {}
}

/// The saved clip buttons speak Open, Show in Finder, and Copy, and Edit or Done.
/// Nothing is opened or copied.
enum ClipButtonVoice {
    @MainActor static var speakClip: () -> Void = {}
    /// True while the saved clip's edit controls are open. The editor keeps this current.
    @MainActor static var editing = false
}

/// The Recordly source buttons speak Display and Window, and Load windows, Cancel, Check again, or Refresh.
/// Nothing is listed or started.
enum WindowButtonVoice {
    @MainActor static var speakWindow: () -> Void = {}
    /// True while a source detail covers the grid. The capture view keeps this current.
    @MainActor static var detailOpen = false
}

/// The window-list pager speaks Previous page and Next page. It does not turn the page or reload windows.
enum PageButtonVoice {
    @MainActor static var speakPage: () -> Void = {}
    @MainActor static var back = "Hidden"
    @MainActor static var next = "Hidden"

    @MainActor static func sync(pages: Int, current: Int) {
        guard pages > 1 else {
            back = "Hidden"
            next = "Hidden"
            return
        }
        back = current > 0 ? "Ready" : "Dim"
        next = current < pages - 1 ? "Ready" : "Dim"
    }

    @MainActor static func close() {
        back = "Hidden"
        next = "Hidden"
    }
}

struct RecordlyPage: View {
    let topBar: TopBarModel
    let recordly: RecordlyController
    private var reduceMotion: Bool { Motion.reduced }

    private var isEditor: Bool { if case .editor = recordly.phase { true } else { false } }

    var body: some View {
        // The card is the only row. A stack above it (the removed speaker probes) shrinks the
        // capture below RecordlyRecordLayout.minimumHeight and the page starts scrolling.
        HStack(spacing: 8) {
            Tile(padding: 0) {
                ZStack(alignment: .topLeading) {
                    RecordlyCardBeam(recordly: recordly)
                    Group {
                        switch RecordlyCaptureChrome.result(editorOpen: isEditor) {
                        case .savedEditor:
                            RecordlyEditor(recordly: recordly).transition(.opacity)
                        case .capture:
                            RecordlyCapture(recordly: recordly, topBar: topBar).transition(.opacity)
                        }
                    }
                    .padding(CardFinish.inset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: Motion.crossfadeDuration) : TopBarStyle.pageSpring, value: isEditor)
        // Lists the displays and selects the main one with no click and no Screen Recording permission.
        .onAppear { recordly.pageAppeared(); publishNoticeButtons() }
        .onDisappear { recordly.pageDisappeared() }
        .onChange(of: noticeToken) { publishNoticeButtons() }
    }

    /// Try again and Open Screen Recording settings as the capture screen draws them. Reading this does not retry.
    private var noticeToken: String { "\(isEditor)|\(recordly.failureReason != nil)|\(recordly.screenRecordingGranted)" }

    private func publishNoticeButtons() {
        NoticeButtonVoice.sync(capture: !isEditor, retry: recordly.failureReason != nil, open: !recordly.screenRecordingGranted)
    }
}

/// Decorative recording/export activity only. Recordly has no microphone meter, so level stays zero.
/// Export percentages, controls and success/failure still come exclusively from its controller.
private struct RecordlyCardBeam: View {
    let recordly: RecordlyController
    private var reduceMotion: Bool { Motion.reduced }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var timeline: RecordingFeedback.BeamTimeline?
    @State private var workSnapshot: RecordingFeedback.Snapshot?
    @State private var recordingOrigin: Date?

    var body: some View {
        let feedback = recordly.topBarFeedback()
        let active = recordly.showsRunning || recordly.isExporting || feedback?.phase == .completed
        let completionEnd = feedback.flatMap { snapshot in
            snapshot.phase == .completed
                ? Date(timeIntervalSinceReferenceDate: snapshot.beganAt + RecordingFeedback.Motion.revealDuration) : nil
        }
        DisplaySynchronizedView(paused: !active || reduceMotion || reduceTransparency,
                                preferredFramesPerSecond: 240, until: completionEnd) { context in
            if active {
                let now = context.date.timeIntervalSinceReferenceDate
                let elapsed = (recordly.startedAt ?? recordingOrigin).map { max(0, context.date.timeIntervalSince($0)) }
                    ?? timeline?.elapsed(at: now) ?? 0
                let processing = recordly.isStopping || recordly.isExporting
                    || (feedback?.phase == .completed && workSnapshot != nil)
                AssistantBeamView(frame: AssistantBeam.frame(elapsed: elapsed, level: 0,
                    processing: processing,
                    processingElapsed: workSnapshot.map { max(0, now - $0.beganAt) } ?? 0,
                    reduceMotion: reduceMotion || reduceTransparency),
                    reduceTransparency: reduceTransparency, cornerRadius: CardFinish.radius)
                    .opacity(beamOpacity(feedback, at: now))
            }
        }
        .onChange(of: feedback, initial: true) { _, snapshot in
            guard let snapshot, snapshot.phase != .failed else {
                timeline = nil
                workSnapshot = nil
                if snapshot?.phase == .failed { recordingOrigin = nil }
                return
            }
            if timeline == nil { timeline = RecordingFeedback.BeamTimeline(snapshot) }
            else { timeline?.update(snapshot) }
            // Completion fades the same processing shape. A new export gets its own gather clock.
            if snapshot.phase != .completed { workSnapshot = snapshot }
        }
        .onChange(of: recordly.startedAt, initial: true) { _, start in
            // The controller clears startedAt when the saved project replaces the running capture.
            // Keep this drawing origin through that completion fade, including the new media-path key.
            if let start { recordingOrigin = start }
        }
        .onChange(of: recordly.phase) { _, phase in
            switch phase {
            case .idle, .starting, .failed: recordingOrigin = nil
            default: break
            }
        }
        .onChange(of: recordly.project?.rawMediaPath) { previous, next in
            // nil → first saved project is the capture above; replacing/removing it starts a new lifetime.
            if previous != nil && previous != next { recordingOrigin = nil }
        }
    }

    private func beamOpacity(_ snapshot: RecordingFeedback.Snapshot?, at now: TimeInterval) -> Double {
        guard let snapshot, snapshot.phase == .completed else { return 1 }
        if reduceMotion || reduceTransparency { return 0 }
        return RecordingFeedback.frame(snapshot, at: now, reduceMotion: false, reduceTransparency: false).beamOpacity / 0.6
    }
}

// MARK: Capture page (idle, countdown, starting, recording, stopping)

/// Two screens in the same card, both sized to the top bar page with no scroll view (docs/RECORD-LAYOUT.md):
/// the source grid, and a setup screen for one source that a double click opens. Both keep the options and the
/// capture control in the same side column, so nothing jumps when the capture state changes.
private struct RecordlyCapture: View {
    let recordly: RecordlyController
    let topBar: TopBarModel
    @State private var navigation = RecordlyRecordNavigation()
    /// The staggered entrance plays once, when the page opens, not again after Back.
    @State private var entranceDone = TopBarStyle.isSnapshot
    private var reduceMotion: Bool { Motion.reduced }

    var body: some View {
        RecordlyFitOrScroll(minimumHeight: RecordlyRecordLayout.minimumHeight, resetToken: navigation.openCount) {
            ZStack(alignment: .topLeading) {
                if let intent = navigation.detailSource {
                    RecordlyDetail(recordly: recordly, topBar: topBar, intent: intent,
                                   localScreenPreviewID: navigation.localScreenPreviewID) { navigation.back() }
                        // A new identity per open: the setup screen always starts at its top.
                        .id(navigation.openCount)
                        .transition(RecordlyPush.detail(reduceMotion: reduceMotion))
                } else {
                    RecordlyGrid(recordly: recordly, topBar: topBar, entrance: !entranceDone,
                                 onMonitor: showSelectedMonitor) { intent, count in
                        click(intent, count: count)
                    }
                    .transition(RecordlyPush.grid(reduceMotion: reduceMotion))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .animation(RecordlyPush.motion(reduceMotion: reduceMotion), value: navigation)
        .onChange(of: detailSourceAvailable) { reconcile() }
        .onChange(of: recordly.canChooseSource) { reconcile() }
        .onAppear { WindowButtonVoice.detailOpen = navigation.detailSource != nil }
        .onDisappear { WindowButtonVoice.detailOpen = false }
        .onChange(of: navigation.detailSource != nil) { WindowButtonVoice.detailOpen = navigation.detailSource != nil }
    }

    private var detailSourceAvailable: Bool {
        navigation.detailSource.map { recordly.isAvailable($0) } ?? true
    }

    private func reconcile() {
        navigation.reconcile(sourceAvailable: detailSourceAvailable, capturing: !recordly.canChooseSource, editor: false)
    }

    private func showSelectedMonitor() {
        let displayID: UInt32? = switch recordly.selectionIntent {
        case .display(let id): id
        default: recordly.displays.first(where: \.isMain)?.id ?? recordly.displays.first?.id
        }
        guard let displayID else { return }
        click(.display(id: displayID), count: 1)
    }

    private func click(_ intent: RecordlySourceSelection.SelectionIntent, count: Int) {
        let effect = navigation.click(intent, count: count, canChoose: recordly.canChooseSource,
                                      isSelected: recordly.isSelected(intent))
        switch effect {
        case .select:
            recordly.selectSource(intent)
        case .selectAndOpen:
            entranceDone = true
            recordly.selectSource(intent)
        case .open:
            entranceDone = true
        case .none:
            break
        }
    }
}

/// Grid and setup screen slide a short way past each other: the setup screen comes in from the trailing side,
/// the grid leaves toward the leading side, and Back reverses it. Reduce Motion: a plain cross-fade.
private enum RecordlyPush {
    static let distance: CGFloat = 28

    static func motion(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: Motion.crossfadeDuration) : .spring(response: 0.3, dampingFraction: 0.9)
    }

    static func detail(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(x: distance))
    }

    static func grid(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(x: -distance))
    }
}

/// Lays the content out at the room it gets. A measured room under `minimumHeight` keeps that
/// height inside a vertical scroll view, which a new `resetToken` returns to the top. A zero
/// offer is an unfinished pass, and the top bar page is never that short, so neither scrolls.
/// ImageRenderer cannot draw scroll views, so snapshots always lay out flat.
private struct RecordlyFitOrScroll<Content: View>: View {
    let minimumHeight: CGFloat
    let resetToken: Int
    @ViewBuilder var content: Content

    private static var topID: String { "recordly.top" }

    var body: some View {
        GeometryReader { proxy in
            if TopBarStyle.isSnapshot || !RecordlyPageFit.scrolls(offeredHeight: proxy.size.height, minimumHeight: minimumHeight) {
                content.frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            } else {
                ScrollViewReader { reader in
                    ScrollView(.vertical) {
                        content
                            .frame(width: proxy.size.width, height: minimumHeight, alignment: .topLeading)
                            .id(Self.topID)
                    }
                    .onAppear { reader.scrollTo(Self.topID, anchor: .top) }
                    .onChange(of: resetToken) { reader.scrollTo(Self.topID, anchor: .top) }
                }
            }
        }
    }
}

/// ImageRenderer cannot draw scroll views, so the offscreen snapshots lay the content out flat.
private struct RecordlyScroll<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        if TopBarStyle.isSnapshot {
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollView(showsIndicators: false) {
                content.frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }
}

private enum RecordlySurface {
    static func soft(_ reduceTransparency: Bool) -> Color {
        reduceTransparency ? Color(hex: 0x242933) : Color.white.opacity(0.07)
    }
    static func stage(_ reduceTransparency: Bool) -> Color {
        reduceTransparency ? Color(hex: 0x171A21) : Color.black.opacity(0.28)
    }
}

/// The click count of the mouse event that triggered a button: 2 on the second click of a double click.
/// Keyboard and VoiceOver activation count as one click (they have their own "Open setup" action).
@MainActor
private enum RecordlyClick {
    static func count() -> Int {
        guard let event = NSApp.currentEvent else { return 1 }
        switch event.type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp:
            return max(1, event.clickCount)
        default:
            return 1
        }
    }
}

private extension RecordlyController {
    /// The windows of the current or last known catalog.
    var catalogWindows: [RecordlySourceSelection.CatalogSnapshot.Window] {
        switch pickerState {
        case .loaded(let snapshot, _): snapshot.windows
        case .stale(let snapshot, _, _): snapshot?.windows ?? []
        case .notLoaded, .loading, .denied, .failed: []
        }
    }

    /// Whether a source can still be shown on its setup screen. A catalog that is reloading counts as available,
    /// so a refresh never throws the person back to the grid.
    func isAvailable(_ intent: RecordlySourceSelection.SelectionIntent) -> Bool {
        switch intent {
        case .display(let id):
            return displays.contains { $0.id == id }
        case .window(let number, let token):
            if case .loading = pickerState { return true }
            return catalogWindows.contains { $0.number == number && $0.identityToken == token && $0.isPresent }
        case .region:
            return false
        }
    }
}

// MARK: Grid screen

private struct RecordlyGrid: View {
    let recordly: RecordlyController
    let topBar: TopBarModel
    let entrance: Bool
    let onMonitor: () -> Void
    let onClick: (RecordlySourceSelection.SelectionIntent, Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: RecordlyRecordLayout.sectionGap) {
            HStack(spacing: 10) {
                RecordlySourceSwitcher(recordly: recordly, onMonitor: onMonitor)
                Spacer(minLength: 8)
                if !recordly.screenRecordingGranted {
                    RecordlyPermissionPill(recordly: recordly, compact: false).transition(.opacity)
                }
            }
            .frame(height: RecordlyRecordLayout.headerHeight)
            .recordlyEntrance(.picker, enabled: entrance)
            HStack(alignment: .top, spacing: 12) {
                RecordlyStageFrame(recordly: recordly) {
                    RecordlySourceStage(recordly: recordly, onClick: onClick)
                }
                .recordlyEntrance(.preview, enabled: entrance)
                RecordlySideColumn(recordly: recordly, topBar: topBar, showsPermission: false, entrance: entrance)
                    .frame(width: RecordlyRecordLayout.sideColumnWidth)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(RecordlyCaptureChrome.gridIdentifier)
    }
}

/// What the stage holds on the grid screen: the displays to scale, the window tiles, or the Area picker.
private struct RecordlySourceStage: View {
    let recordly: RecordlyController
    let onClick: (RecordlySourceSelection.SelectionIntent, Int) -> Void

    var body: some View {
        switch recordly.sourceKind {
        case .display:
            RecordlyDisplayDiagram(recordly: recordly, onClick: onClick)
        case .window:
            RecordlyWindowGrid(recordly: recordly, onClick: onClick)
                .padding(RecordlyRecordLayout.stagePadding)
        case .region:
            VStack(spacing: 10) {
                Image(systemName: "rectangle.dashed")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(Theme.cloudSecondary)
                Text("Drag any area on screen to record it.")
                    .font(TopBarStyle.label(11, .semibold))
                    .foregroundStyle(Theme.cloudPrimary)
                NotchActionButton(title: "Select Area on Screen", tint: Theme.accent) {
                    if let topBar = NotchControllerBridge.controller?.topBar {
                        CaptureEditorController.shared.startAreaRecordingSelection(topBar: topBar)
                    }
                }
                .disabled(!recordly.canChooseSource)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: Side column (options, notices, capture control)

private struct RecordlySideColumn: View {
    let recordly: RecordlyController
    let topBar: TopBarModel
    let showsPermission: Bool
    let entrance: Bool
    private var reduceMotion: Bool { Motion.reduced }

    var body: some View {
        VStack(alignment: .leading, spacing: RecordlyRecordLayout.sectionGap) {
            Group {
                switch RecordlyCaptureChrome.column(for: recordly.controlVisual.chrome) {
                case .feedback:
                    RecordlyLiveCapsule(recordly: recordly)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .transition(.opacity)
                case .setup:
                    VStack(alignment: .leading, spacing: RecordlyRecordLayout.sectionGap) {
                        RecordlyOptionChips(recordly: recordly)
                            .frame(height: RecordlyRecordLayout.optionsHeight, alignment: .top)
                            .recordlyEntrance(.chips, enabled: entrance)
                        RecordlyNotices(recordly: recordly, showsPermission: showsPermission)
                            .frame(maxHeight: .infinity, alignment: .topLeading)
                    }
                    .transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            RecordlyControlRow(recordly: recordly, topBar: topBar, entrance: entrance)
        }
        .animation(reduceMotion ? .easeInOut(duration: Motion.crossfadeDuration) : .easeInOut(duration: 0.25),
                   value: recordly.showsFeedback)
    }
}

// MARK: Source switcher

private struct RecordlySourceSwitcher: View {
    let recordly: RecordlyController
    let onMonitor: () -> Void
    @Namespace private var selection
    private var reduceMotion: Bool { Motion.reduced }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private static func symbol(_ kind: RecordlyCaptureSource.Kind) -> String {
        switch kind {
        case .display: "display"
        case .window: "macwindow"
        case .region: "rectangle.dashed"
        }
    }

    private static func title(_ kind: RecordlyCaptureSource.Kind) -> String {
        switch kind {
        case .display: "Display"
        case .window: "Window"
        case .region: "Area"
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(RecordlyCaptureSource.Kind.allCases, id: \.self) { kind in
                segment(kind)
            }
        }
        .padding(2)
        .background(Capsule().fill(RecordlySurface.soft(reduceTransparency)))
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: recordly.sourceKind)
        .fixedSize()
    }

    private func segment(_ kind: RecordlyCaptureSource.Kind) -> some View {
        let selected = recordly.sourceKind == kind
        let enabled = recordly.canChooseSource
        return Button {
            recordly.selectSourceKind(kind)
            if kind == .region {
                if CGPreflightScreenCaptureAccess(),
                   let topBar = NotchControllerBridge.controller?.topBar {
                    CaptureEditorController.shared.startAreaRecordingSelection(topBar: topBar)
                }
            } else if kind == .display {
                onMonitor()
            } else {
                Task { await recordly.loadSourceCatalog() }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: Self.symbol(kind)).font(.system(size: 11, weight: .semibold))
                Text(Self.title(kind)).font(TopBarStyle.label(11, .semibold))
            }
            .foregroundStyle(selected ? Theme.cloudPrimary : Theme.cloudSecondary)
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background {
                if selected {
                    Capsule().fill(reduceTransparency ? Color(hex: 0x3A4150) : Color.white.opacity(0.16))
                        .matchedGeometryEffect(id: "segment", in: selection)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled || selected ? 1 : 0.6)
        .help(kind == .display ? "Show a preview of this Mac's screen" : (kind == .region ? "Drag a custom screen area to record" : ""))
        .accessibilityLabel(Self.title(kind))
        .accessibilityHint(kind == .display ? "Shows a local preview of this Mac's screen" : (kind == .region ? "Starts custom screen area selection" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(kind == .display ? "record.monitor" : "record.source.\(kind.rawValue)")
    }
}

// MARK: Window grid (Screen Recording permission is needed to list windows)

/// Window tiles in pages that fit the stage: never a scroll view. Opens on the page that holds the selection.
private struct RecordlyWindowGrid: View {
    let recordly: RecordlyController
    let onClick: (RecordlySourceSelection.SelectionIntent, Int) -> Void
    @State private var page = 0
    private var reduceMotion: Bool { Motion.reduced }

    var body: some View {
        switch recordly.pickerState {
        case .notLoaded:
            centered { quietButton("Load windows") { Task { await recordly.loadSourceCatalog() } } }
        case .loading:
            centered {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading windows").font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary)
                    quietButton("Cancel") { recordly.cancelLoading() }
                        .accessibilityLabel("Cancel loading sources")
                }
            }
        case .loaded(let snapshot, _):
            grid(snapshot.windows, notice: nil)
        case .stale(let snapshot, _, let reason):
            grid(snapshot?.windows ?? [], notice: reason)
        case .denied(let reason):
            if recordly.screenRecordingGranted {
                message(reason, button: "Check again")
            } else {
                centered {
                    Text("Windows show here once Screen Recording is on.")
                        .font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary)
                }
            }
        case .failed(let reason):
            message(reason, button: "Refresh")
        }
    }

    private func centered<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func message(_ text: String, button: String) -> some View {
        centered {
            VStack(spacing: 6) {
                Text(text).font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary)
                    .multilineTextAlignment(.center).lineLimit(3)
                quietButton(button) { Task { await recordly.loadSourceCatalog() } }
            }
            .padding(.horizontal, 16)
        }
    }

    private func quietButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.plain).font(TopBarStyle.label(9, .semibold)).foregroundStyle(Theme.cloudPrimary)
    }

    private func grid(_ windows: [RecordlySourceSelection.CatalogSnapshot.Window], notice: String?) -> some View {
        GeometryReader { proxy in
            let layout = RecordlyRecordLayout.self
            let paging = RecordlySourceGridPaging(
                width: Double(proxy.size.width),
                height: Double(proxy.size.height - layout.pagerHeight - layout.gridSpacing),
                minTileWidth: Double(layout.windowTileMinWidth), tileHeight: Double(layout.windowTileHeight),
                spacing: Double(layout.gridSpacing))
            let current = paging.clamp(page, items: windows.count)
            let range = paging.range(page: current, items: windows.count)
            let rows = (range.count + paging.columns - 1) / paging.columns
            VStack(alignment: .leading, spacing: layout.gridSpacing) {
                VStack(spacing: layout.gridSpacing) {
                    ForEach(0..<rows, id: \.self) { row in
                        HStack(spacing: layout.gridSpacing) {
                            ForEach(0..<paging.columns, id: \.self) { column in
                                let index = range.lowerBound + row * paging.columns + column
                                if index < range.upperBound {
                                    tile(windows[index])
                                } else {
                                    Color.clear.frame(maxWidth: .infinity).frame(height: layout.windowTileHeight)
                                }
                            }
                        }
                    }
                }
                .id(current)
                .transition(.opacity)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                footer(empty: windows.isEmpty, notice: notice, pages: paging.pageCount(items: windows.count), current: current)
                    .frame(height: layout.pagerHeight)
            }
            .onAppear {
                // Open on the page that holds the selected window.
                if let index = windows.firstIndex(where: {
                    recordly.isSelected(.window(number: $0.number, identityToken: $0.identityToken))
                }) {
                    page = paging.page(of: index)
                }
            }
        }
    }

    private func footer(empty: Bool, notice: String?, pages: Int, current: Int) -> some View {
        HStack(spacing: 8) {
            if let text = notice ?? (empty ? "No eligible owned windows available." : nil) {
                Text(text).font(TopBarStyle.label(9)).foregroundStyle(Theme.cloudSecondary).lineLimit(1).help(text)
            }
            Spacer(minLength: 4)
            if pages > 1 {
                pagerButton("chevron.left", label: "Previous page", enabled: current > 0) { turn(to: current - 1) }
                Text("\(current + 1) / \(pages)")
                    .font(TopBarStyle.label(9, .semibold).monospacedDigit()).foregroundStyle(Theme.cloudSecondary)
                    .accessibilityLabel("Page \(current + 1) of \(pages)")
                pagerButton("chevron.right", label: "Next page", enabled: current < pages - 1) { turn(to: current + 1) }
            }
            quietButton("Refresh") { Task { await recordly.loadSourceCatalog() } }
                .disabled(!recordly.canChooseSource)
                .accessibilityLabel("Refresh windows")
        }
        .onAppear { PageButtonVoice.sync(pages: pages, current: current) }
        .onDisappear { PageButtonVoice.close() }
        .onChange(of: pages) { PageButtonVoice.sync(pages: pages, current: current) }
        .onChange(of: current) { PageButtonVoice.sync(pages: pages, current: current) }
    }

    private func turn(to target: Int) {
        withAnimation(reduceMotion ? .easeInOut(duration: Motion.crossfadeDuration) : .easeOut(duration: 0.2)) {
            page = target
        }
    }

    private func pagerButton(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold))
                .foregroundStyle(Theme.cloudPrimary)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.white.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    private func tile(_ window: RecordlySourceSelection.CatalogSnapshot.Window) -> some View {
        let intent = RecordlySourceSelection.SelectionIntent.window(number: window.number, identityToken: window.identityToken)
        let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let owner = window.ownerName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = title.flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled window"
        let ownerLabel = owner.flatMap { $0.isEmpty ? nil : $0 } ?? "Owned app"
        let selected = recordly.isSelected(intent)
        return Button { onClick(intent, RecordlyClick.count()) } label: {
            RecordlyWindowTile(title: displayTitle, detail: "\(ownerLabel) \u{00B7} Window \(window.number)",
                               selected: selected, dimmed: !recordly.canChooseSource && !selected)
        }
        .buttonStyle(PressableStyle())
        .disabled(window.number <= 0 || !window.isPresent)
        .frame(maxWidth: .infinity)
        .frame(height: RecordlyRecordLayout.windowTileHeight)
        .help("Click to choose, double-click to set up this window")
        .accessibilityLabel("\(displayTitle), \(ownerLabel)")
        .accessibilityHint("Double-click to open its recording setup")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction(named: "Open setup") { onClick(intent, 2) }
        .accessibilityIdentifier("record.source.window.\(window.number)")
    }
}

private struct RecordlyWindowTile: View {
    let title: String
    let detail: String
    let selected: Bool
    let dimmed: Bool
    @State private var hovering = false
    private var reduceMotion: Bool { Motion.reduced }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        HStack(spacing: 7) {
            Image(systemName: selected ? "checkmark.circle.fill" : "macwindow")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(selected ? Theme.cloudPrimary : Theme.cloudSecondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(TopBarStyle.label(10, .semibold)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
                Text(detail).font(TopBarStyle.label(9)).foregroundStyle(Theme.cloudSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(fill))
        .overlay(shape.strokeBorder(selected ? SelectionCapsule.stroke(selected: true) : Color.white.opacity(hovering ? 0.16 : 0.06), lineWidth: 1))
        .opacity(dimmed ? 0.55 : 1)
        .contentShape(shape)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? .easeInOut(duration: Motion.crossfadeDuration) : .spring(response: 0.25, dampingFraction: 0.85),
                   value: selected)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
    }

    private var fill: Color {
        if selected { return reduceTransparency ? Color(hex: 0x3A4150) : Color.white.opacity(SurfaceAffordance.fill(selected: true)) }
        if hovering { return reduceTransparency ? Color(hex: 0x2E3440) : Color.white.opacity(0.11) }
        return RecordlySurface.soft(reduceTransparency)
    }
}

// MARK: Detail screen (double click on a source)

/// The setup screen for one source: Back, a large preview, then the same options and capture control.
private struct RecordlyDetail: View {
    let recordly: RecordlyController
    let topBar: TopBarModel
    let intent: RecordlySourceSelection.SelectionIntent
    let localScreenPreviewID: UInt32?
    let onBack: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(alignment: .leading, spacing: RecordlyRecordLayout.sectionGap) {
            header.frame(height: RecordlyRecordLayout.headerHeight)
            HStack(alignment: .top, spacing: 12) {
                RecordlyStageFrame(recordly: recordly) { preview }
                    .frame(width: RecordlyRecordLayout.detailPreviewWidth)
                RecordlySideColumn(recordly: recordly, topBar: topBar, showsPermission: true, entrance: false)
                    .frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(RecordlyCaptureChrome.detailIdentifier)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                    Text("Back").font(TopBarStyle.label(11, .semibold))
                }
                .foregroundStyle(Theme.cloudPrimary)
                .padding(.horizontal, 10).frame(height: 24)
                .background(Capsule().fill(RecordlySurface.soft(reduceTransparency)))
                .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            .keyboardShortcut("[", modifiers: .command)
            .help("Back to sources")
            .accessibilityLabel("Back to sources")
            .accessibilityIdentifier("record.back")
            Text(title).font(TopBarStyle.label(13, .semibold)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
            Spacer(minLength: 8)
            if let subtitle {
                Text(subtitle).font(TopBarStyle.label(10).monospacedDigit()).foregroundStyle(Theme.cloudSecondary)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
    }

    private var title: String {
        switch intent {
        case .display: "Record this display"
        case .window: "Record this window"
        case .region: "Record an area"
        }
    }

    private var display: (RecordlySourceSelection.CatalogSnapshot.Display, Int)? {
        guard case .display(let id) = intent,
              let index = recordly.displays.firstIndex(where: { $0.id == id }) else { return nil }
        return (recordly.displays[index], index)
    }

    private var window: RecordlySourceSelection.CatalogSnapshot.Window? {
        guard case .window(let number, let token) = intent else { return nil }
        return recordly.catalogWindows.first { $0.number == number && $0.identityToken == token }
    }

    private var windowTitle: String {
        let title = window?.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? "Untitled window" : title
    }

    private var windowOwner: String {
        let owner = window?.ownerName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return owner.isEmpty ? "Owned app" : owner
    }

    private var subtitle: String? {
        if let pair = display {
            let main = pair.0.isMain ? "Main, " : ""
            return "\(RecordlyDisplayChoice.title(pair.0, position: pair.1)), \(main)\(RecordlyDisplayChoice.size(pair.0))"
        }
        if case .window(let number, _) = intent { return "\(windowOwner) \u{00B7} Window \(number)" }
        return nil
    }

    @ViewBuilder
    private var preview: some View {
        Group {
            switch intent {
            case .display:
                let displayName = display.map { RecordlyDisplayChoice.title($0.0, position: $0.1) } ?? "Display"
                if recordly.isSelected(intent), let thumbnail = recordly.thumbnail {
                    Color.black.opacity(0.32)
                        .overlay {
                            Image(decorative: thumbnail, scale: 1)
                                .resizable()
                                .scaledToFit()
                        }
                        .clipped()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Screen preview, \(displayName)")
                        .accessibilityIdentifier("record.screenPreview")
                } else {
                    let status = recordly.previewStatusMessage ?? (
                        localScreenPreviewID != nil
                            ? (recordly.screenRecordingGranted ? "Loading live screen preview..." : "No preview until Screen Recording is on.")
                            : display.map { RecordlyDisplayChoice.size($0.0) }
                    )
                    placeholder(symbol: "display", title: displayName, detail: status, showRetry: recordly.screenRecordingGranted)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Screen preview, \(displayName)")
                        .accessibilityIdentifier("record.screenPreview")
                }
            case .window:
                if recordly.isSelected(intent), let windowImage = recordly.windowThumbnail {
                    Color.black.opacity(0.32)
                        .overlay {
                            Image(decorative: windowImage, scale: 1)
                                .resizable()
                                .scaledToFit()
                        }
                        .clipped()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Window preview, \(windowTitle)")
                        .accessibilityIdentifier("record.screenPreview")
                } else {
                    placeholder(
                        symbol: "macwindow",
                        title: windowTitle,
                        detail: recordly.previewStatusMessage ?? windowOwner,
                        showRetry: recordly.screenRecordingGranted
                    )
                }
            case .region:
                placeholder(symbol: "rectangle.dashed", title: "Area recording", detail: "Select Area to drag any screen region.", showRetry: false)
            }
        }
        .onAppear {
            if !TopBarStyle.isSnapshot {
                recordly.ensurePreviewActive()
            }
        }
    }

    private func placeholder(symbol: String, title: String, detail: String?, showRetry: Bool = false) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 34, weight: .light)).foregroundStyle(Theme.cloudSecondary)
            Text(title).font(TopBarStyle.label(12, .semibold)).foregroundStyle(Theme.cloudPrimary)
                .multilineTextAlignment(.center).lineLimit(2)
            if let detail {
                Text(detail).font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary).lineLimit(1)
            }
            if showRetry && !TopBarStyle.isSnapshot {
                Button("Retry preview") { recordly.retryPreview() }
                    .buttonStyle(.plain)
                    .font(TopBarStyle.label(10, .semibold))
                    .foregroundStyle(Theme.bolt)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Notices

/// Display, action, selection and failure notices in one compact slot: two lines, the full text in the tooltip.
private struct RecordlyNotices: View {
    let recordly: RecordlyController
    let showsPermission: Bool

    var body: some View {
        let needsPermission = showsPermission && !recordly.screenRecordingGranted
        VStack(alignment: .leading, spacing: 4) {
            if needsPermission {
                RecordlyPermissionPill(recordly: recordly, compact: true)
            }
            if let summary {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(summary).font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary)
                        .lineLimit(needsPermission ? 1 : 2)
                        .help(summary)
                    if recordly.failureReason != nil {
                        Button("Try again") { recordly.retry() }.buttonStyle(.plain)
                            .font(TopBarStyle.label(10, .semibold)).foregroundStyle(Theme.cloudPrimary)
                            .fixedSize()
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .animation(Motion.reduced ? nil : .easeOut(duration: 0.2), value: summary)
    }

    private var summary: String? {
        let lines = [recordly.displayNotice, recordly.actionNotice, recordly.selectionNotice, recordly.failureReason,
                     recordly.recoveryNotice].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }
}

/// Inline permission prompt: never prompts by itself; the button opens System Settings.
private struct RecordlyPermissionPill: View {
    let recordly: RecordlyController
    let compact: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "lock.shield").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.bolt)
            if !compact {
                Text("Screen Recording is off for Zeus.")
                    .font(TopBarStyle.label(10, .medium)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
            }
            Button { recordly.openScreenRecordingSettings() } label: {
                Text("Open Screen Recording settings")
                    .font(TopBarStyle.label(10, .semibold)).foregroundStyle(Theme.storm).lineLimit(1)
                    .padding(.horizontal, 9).frame(height: 20)
                    .background(Capsule().fill(Theme.cloudPrimary))
            }
            .buttonStyle(PressableStyle())
            .help("Screen Recording is off for Zeus.")
        }
        .padding(.leading, 9).padding(.trailing, 2)
        .frame(height: 24)
        .background(Capsule().fill(RecordlySurface.soft(reduceTransparency)))
        .overlay(Capsule().strokeBorder(Theme.bolt.opacity(0.4), lineWidth: 1))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Screen Recording is off for Zeus.")
    }
}

// MARK: Option chips

private struct RecordlyOptionChips: View {
    let recordly: RecordlyController

    private var systemState: RecordlySourceChipState {
        .resolve(on: recordly.audio.systemAudio, available: true, needsPermission: !recordly.screenRecordingGranted)
    }

    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow {
                RecordlySourceChip(symbol: "mic", title: "Microphone",
                                   state: .resolve(on: recordly.audio.microphone, available: true, needsPermission: false),
                                   help: "Record your microphone on a separate audio track.") {
                    guard recordly.canChooseSource else { return }
                    recordly.audio.microphone.toggle()
                }
                    .frame(maxWidth: .infinity)
                RecordlySourceChip(symbol: "speaker.wave.2", title: "System audio", state: systemState,
                                   help: systemState == .needsPermission
                                       ? "Allow Screen Recording to record the sound your Mac plays"
                                       : "Record the sound your Mac plays") { toggleSystemAudio() }
                    .frame(maxWidth: .infinity)
            }
            GridRow {
                RecordlySourceChip(symbol: "camera", title: "Camera", state: .unavailable,
                                   help: "Camera in recordings is coming soon") { }
                    .frame(maxWidth: .infinity)
                RecordlySourceChip(symbol: "cursorarrow.rays", title: "Cursor zoom",
                                   state: .resolve(on: recordly.exportSettings.followCursor, available: true, needsPermission: false),
                                   help: "Smoothly follows the cursor during zooms on a verified display recording.") {
                    guard recordly.canChooseSource else { return }
                    recordly.exportSettings.followCursor.toggle()
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func toggleSystemAudio() {
        if !recordly.screenRecordingGranted {
            recordly.openScreenRecordingSettings()
            return
        }
        guard recordly.canChooseSource else { return }
        recordly.audio.systemAudio.toggle()
    }
}

// MARK: Stage

/// The glass stage around the source grid or a source preview: dims during the countdown, shows the 3 2 1
/// numeral, and wears the live frame while capturing.
private struct RecordlyStageFrame<Content: View>: View {
    let recordly: RecordlyController
    @ViewBuilder var content: Content
    private var reduceMotion: Bool { Motion.reduced }

    var body: some View {
        let tokens = RecordlyVisualTokens.tokens(for: recordly.visualPhase)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack {
            content
            shape.fill(Color.black.opacity(tokens.previewDim)).allowsHitTesting(false)
            if tokens.showsCountdownNumeral, let remaining = recordly.countdownRemaining {
                RecordlyCountdownNumeral(remaining: remaining, beganAt: recordly.countdownBeganAt)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(shape)
        .overlay {
            if tokens.liveFrameOpacity > 0 {
                RecordlyLiveFrame(opacity: tokens.liveFrameOpacity).transition(.opacity)
            }
        }
        .recordlyGlassFrame(radius: 16, glow: recordly.showsRunning ? TopBarStyle.rec : Theme.accent,
                            glowOpacity: recordly.showsRunning ? 0.14 : 0.18)
        .animation(reduceMotion ? .easeInOut(duration: Motion.crossfadeDuration) : .easeInOut(duration: 0.25),
                   value: recordly.visualPhase)
    }
}

/// The connected displays as rectangles to scale, placed like System Settings > Displays.
/// Click chooses a display (the main one is chosen already); double click opens its setup screen.
private struct RecordlyDisplayDiagram: View {
    let recordly: RecordlyController
    let onClick: (RecordlySourceSelection.SelectionIntent, Int) -> Void

    var body: some View {
        GeometryReader { proxy in
            let inset: CGFloat = 16
            let bounds = CGSize(width: max(1, proxy.size.width - inset * 2), height: max(1, proxy.size.height - inset * 2))
            let displays = recordly.displays
            let tiles = RecordlyDisplayChoice.arrangement(displays, in: bounds, gap: displays.count > 1 ? 6 : 0)
            ZStack(alignment: .topLeading) {
                Color.clear
                if displays.isEmpty {
                    Text("No displays found.").font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                ForEach(Array(displays.enumerated()), id: \.element.id) { index, display in
                    if let tile = tiles.first(where: { $0.id == display.id }) {
                        let intent = RecordlySourceSelection.SelectionIntent.display(id: display.id)
                        RecordlyDisplayTile(
                            display: display, position: index, size: tile.rect.size,
                            selected: recordly.isSelected(intent),
                            live: recordly.showsRunning,
                            thumbnail: recordly.thumbnail
                        ) { count in onClick(intent, count) }
                        .position(x: inset + tile.rect.midX, y: inset + tile.rect.midY)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }
}

private struct RecordlyDisplayTile: View {
    let display: RecordlySourceSelection.CatalogSnapshot.Display
    let position: Int
    let size: CGSize
    let selected: Bool
    let live: Bool
    let thumbnail: CGImage?
    let action: (Int) -> Void
    @State private var hovering = false
    private var reduceMotion: Bool { Motion.reduced }

    var body: some View {
        Button { action(RecordlyClick.count()) } label: { tile }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help("Click to preview this display")
            .accessibilityLabel(RecordlyDisplayChoice.spokenLabel(display, position: position))
            .accessibilityValue(SurfaceAffordance.spoken(selected))
            .accessibilityHint("Shows a preview of this display")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityAction(named: "Show preview") { action(1) }
            .accessibilityIdentifier("record.source.display.\(position + 1)")
    }

    private var tile: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let outline = selected ? SelectionCapsule.stroke(selected: true) : Color.white.opacity(hovering ? 0.32 : 0.2)
        return ZStack {
            shape.fill(selected ? Color.white.opacity(SurfaceAffordance.fill(selected: true)) : Color.white.opacity(hovering ? 0.11 : 0.07))
            if selected, let thumbnail {
                Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
                    .frame(width: size.width, height: size.height).clipShape(shape)
                    .transition(.opacity)
            }
            label
            shape.strokeBorder(outline, lineWidth: selected ? (live ? 2.5 : 2) : 1)
        }
        .frame(width: size.width, height: size.height)
        .contentShape(shape)
        .animation(reduceMotion ? .easeInOut(duration: Motion.crossfadeDuration) : .spring(response: 0.3, dampingFraction: 0.85), value: selected)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
    }

    @ViewBuilder
    private var label: some View {
        if size.width > 70, size.height > 34 {
            VStack(spacing: 1) {
                Text(RecordlyDisplayChoice.title(display, position: position))
                    .font(TopBarStyle.label(9, .semibold)).lineLimit(1)
                Text(display.isMain ? "Main, \(RecordlyDisplayChoice.size(display))" : RecordlyDisplayChoice.size(display))
                    .font(TopBarStyle.label(8).monospacedDigit()).lineLimit(1)
            }
            .foregroundStyle(Theme.cloudPrimary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(Color.black.opacity(selected && thumbnail != nil ? 0.55 : 0)))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 6)
        } else {
            Text("\(position + 1)").font(TopBarStyle.label(11, .bold).monospacedDigit()).foregroundStyle(Theme.cloudPrimary)
        }
    }
}

// MARK: Capture control

enum RecordlyControlVisual: Equatable {
    case idle
    case countdown(Int)
    case starting
    case recording
    case stopping
}

extension RecordlyControlVisual {
    var visualPhase: RecordlyVisualPhase {
        switch self {
        case .idle: .idle
        case .countdown(let n): .countdown(n)
        case .starting: .starting
        case .recording: .recording
        case .stopping: .stopping
        }
    }

    var chrome: RecordlyCaptureChrome.Phase {
        switch self {
        case .idle: .idle
        case .countdown(let n): .countdown(n)
        case .starting: .starting
        case .recording: .recording
        case .stopping: .stopping
        }
    }
}

private extension RecordlyController {
    /// The whole page's visual phase: the control's phase, or saved once a clip is open.
    var visualPhase: RecordlyVisualPhase {
        if case .editor = phase { return .saved }
        return controlVisual.visualPhase
    }

    var controlVisual: RecordlyControlVisual {
        if let remaining = countdownRemaining { return .countdown(remaining) }
        if isStopping { return .stopping }
        if isRecording { return .recording }
        if isStarting { return .starting }
        return .idle
    }
}

private struct RecordlyControlRow: View {
    let recordly: RecordlyController
    let topBar: TopBarModel
    var entrance = true

    var body: some View {
        let visual = recordly.controlVisual
        HStack(spacing: 14) {
            RecordlyCaptureControl(
                visual: visual, enabled: enabled(visual), countdownBeganAt: recordly.countdownBeganAt,
                help: disabledReason ?? "", spokenSource: recordly.selectedSourceName
            ) { activate(visual) }
            VStack(alignment: .leading, spacing: 2) {
                Text(headline(visual)).font(TopBarStyle.label(13, .semibold)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
                Text(caption(visual)).font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .frame(height: RecordlyRecordLayout.controlHeight)
        .recordlyEntrance(.button, enabled: entrance)
        .background {
            if recordly.isCountingDown {
                // Escape cancels the countdown.
                Button("Cancel countdown") { recordly.cancelCountdown() }
                    .keyboardShortcut(.cancelAction).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
            }
        }
    }

    private var disabledReason: String? {
        if !recordly.screenRecordingGranted { return "Allow Screen Recording in System Settings to record." }
        if recordly.canStart { return nil }
        return "Choose a display or window first."
    }

    private func enabled(_ visual: RecordlyControlVisual) -> Bool {
        RecordlyCaptureChrome.controlEnabled(visual.chrome, canRecord: recordly.canRecord)
    }

    private func activate(_ visual: RecordlyControlVisual) {
        switch RecordlyCaptureChrome.press(visual.chrome) {
        case .start: recordly.pressRecord(topBar: topBar)
        case .cancelCountdown: recordly.cancelCountdown()
        case .cancelStart: Task { await recordly.cancelStart() }
        case .stop: Task { await recordly.stop() }
        case .ignore: break
        }
    }

    private func headline(_ visual: RecordlyControlVisual) -> String {
        RecordlyCaptureChrome.headline(visual.chrome)
    }

    private func caption(_ visual: RecordlyControlVisual) -> String {
        RecordlyCaptureChrome.caption(visual.chrome, sourceName: recordly.selectedSourceName, blockedReason: disabledReason)
    }
}

/// The round glass capture control. Idle and allowed: white ring and a filled dot. Idle and not allowed: Music's
/// grayed selection (secondary cloud, selection border, no press and no hover). Countdown: a ring draws around
/// the digits. Recording: the dot morphs into a rounded square. Red only appears while capturing.
struct RecordlyCaptureControl: View {
    let visual: RecordlyControlVisual
    let enabled: Bool
    let countdownBeganAt: Date?
    let help: String
    let spokenSource: String?
    /// Scribe draws this symbol in the idle ring instead of the filled dot.
    let idleSymbol: String?
    /// The spoken name of the idle action ("Record" on the Record page).
    let idleLabel: String
    /// Spoken while capturing ("Stop recording").
    let stopLabel: String
    let action: () -> Void
    private var reduceMotion: Bool { Motion.reduced }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var hovering = false

    /// Explicit because the private properties above would make the memberwise one private to this file.
    init(visual: RecordlyControlVisual, enabled: Bool, countdownBeganAt: Date?, help: String, spokenSource: String?,
         idleSymbol: String? = nil, idleLabel: String = "Record", stopLabel: String = "Stop recording",
         action: @escaping () -> Void) {
        self.visual = visual
        self.enabled = enabled
        self.countdownBeganAt = countdownBeganAt
        self.help = help
        self.spokenSource = spokenSource
        self.idleSymbol = idleSymbol
        self.idleLabel = idleLabel
        self.stopLabel = stopLabel
        self.action = action
    }

    private var motion: Animation {
        reduceMotion ? .easeInOut(duration: Motion.crossfadeDuration) : .spring(response: 0.38, dampingFraction: 0.74)
    }

    private var affordancePhase: RecordButtonAffordance.Phase {
        switch visual {
        case .idle: .idle
        case .countdown: .countdown
        case .starting: .starting
        case .recording: .recording
        case .stopping: .stopping
        }
    }

    private var look: RecordButtonAffordance.Look {
        RecordButtonAffordance.look(phase: affordancePhase, enabled: enabled, reduceMotion: reduceMotion)
    }

    var body: some View {
        let look = self.look
        Button(action: action) {
            ZStack {
                Circle().fill(reduceTransparency ? Color(hex: 0x2A2F3A) : Color.white.opacity(0.10))
                Circle().strokeBorder((look.grayedSelection ? Theme.cloudSecondary : Color.white).opacity(look.ringOpacity), lineWidth: 2.5)
                countdownRing
                glyph
            }
            .frame(width: 56, height: 56)
            .background { ambientGlow }
            .shadow(color: reduceTransparency ? .clear : Color.black.opacity(0.35), radius: 8, y: 3)
            .contentShape(Circle())
        }
        .buttonStyle(RecordlyControlStyle(
            hovering: hovering, reduceMotion: reduceMotion, pressScale: look.pressScale, hoverScale: look.hoverScale
        ))
        .disabled(!enabled)
        .onHover { hovering = $0 }
        .animation(motion, value: visual)
        .help(help)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(spokenSource ?? "")
        .accessibilityHint(enabled || help.isEmpty ? "" : help)
        .accessibilityIdentifier(RecordlyCaptureChrome.controlIdentifier)
    }

    /// A calm, static halo behind the button. No animation, so it costs nothing at rest.
    @ViewBuilder
    private var ambientGlow: some View {
        let glow = RecordlyVisualTokens.tokens(for: visual.visualPhase).ambientGlow
        if !reduceTransparency, enabled || visual != .idle {
            Circle().fill(Theme.accent.opacity(glow)).frame(width: 64, height: 64).blur(radius: 14)
        }
    }

    private var accessibilityLabel: String {
        RecordlyCaptureChrome.spokenLabel(visual.chrome, idle: idleLabel, stop: stopLabel)
    }

    // MARK: Glyph

    private var isCountdown: Bool { if case .countdown = visual { true } else { false } }

    private var shapeSide: CGFloat {
        switch visual {
        case .idle, .starting: 30
        case .countdown: 12
        case .recording, .stopping: 20
        }
    }

    private var shapeRadius: CGFloat {
        switch visual {
        case .idle, .starting, .countdown: 15
        case .recording, .stopping: 6
        }
    }

    private var shapeColor: Color {
        let look = self.look
        return switch visual {
        case .idle:
            look.grayedSelection ? Theme.cloudSecondary.opacity(look.glyphOpacity) : Theme.cloudPrimary
        case .starting, .countdown, .stopping: Theme.cloudPrimary.opacity(look.glyphOpacity)
        case .recording: TopBarStyle.rec.opacity(look.glyphOpacity)
        }
    }

    @ViewBuilder
    private var glyph: some View {
        ZStack {
            if reduceMotion {
                // Cross-fades only: each glyph keeps its own geometry and fades in or out.
                let look = self.look
                Circle().fill(look.grayedSelection ? Theme.cloudSecondary : Theme.cloudPrimary).frame(width: 30, height: 30)
                    .opacity(visual == .idle && idleSymbol == nil ? look.glyphOpacity : 0)
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(TopBarStyle.rec).frame(width: 20, height: 20)
                    .opacity(visual == .recording ? look.glyphOpacity : 0)
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.cloudPrimary).frame(width: 20, height: 20)
                    .opacity(visual == .stopping ? look.glyphOpacity : 0)
            } else {
                RoundedRectangle(cornerRadius: shapeRadius, style: .continuous)
                    .fill(shapeColor).frame(width: shapeSide, height: shapeSide)
                    .opacity(isCountdown || showsIdleSymbol ? 0 : 1)
            }
            idleSymbolGlyph
            if isCountdown {
                Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.cloudPrimary)
            }
            if visual == .starting || visual == .stopping { ProgressView().controlSize(.small) }
        }
    }

    private var showsIdleSymbol: Bool { idleSymbol != nil && (visual == .idle || visual == .starting) }

    @ViewBuilder
    private var idleSymbolGlyph: some View {
        if let idleSymbol, showsIdleSymbol {
            let look = self.look
            Image(systemName: idleSymbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(look.grayedSelection ? Theme.cloudSecondary : Theme.cloudPrimary)
                .opacity(look.grayedSelection || visual == .starting ? look.glyphOpacity : 1)
        }
    }

    @ViewBuilder
    private var countdownRing: some View {
        if case .countdown(let remaining) = visual {
            if reduceMotion {
                ring(progress: Double(RecordlyCountdown.seconds - remaining + 1) / Double(RecordlyCountdown.seconds))
            } else {
                // Exists only during the countdown and runs at the display's own rate until the ring is full,
                // so nothing redraws while idle, off screen or after the countdown.
                DisplaySynchronizedView(until: countdownBeganAt?.addingTimeInterval(Double(RecordlyCountdown.seconds))) { context in
                    let began = countdownBeganAt ?? context.date
                    ring(progress: min(1, max(0, context.date.timeIntervalSince(began) / Double(RecordlyCountdown.seconds))))
                }
            }
        }
    }

    private func ring(progress: Double) -> some View {
        Circle().trim(from: 0, to: progress)
            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .padding(1)
    }
}

struct RecordlyControlStyle: ButtonStyle {
    let hovering: Bool
    let reduceMotion: Bool
    var pressScale: Double = MotionTokens.pressScale
    var hoverScale: Double = RecordButtonAffordance.readyHoverScale

    func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = reduceMotion ? 1 : (configuration.isPressed ? CGFloat(pressScale) : (hovering ? CGFloat(hoverScale) : 1))
        configuration.label
            .scaleEffect(scale)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.8), value: hovering)
    }
}

/// The saved clip in two columns so it fits the page: the clip card and its notices on the left, export options,
/// export and the New or discard flow on the right. The right column only scrolls if a long export result outgrows it.
private struct RecordlyEditor: View {
    let recordly: RecordlyController
    @State private var showsEditing = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                RecordlyClipCard(recordly: recordly, showsEditing: $showsEditing)
                if let notice = recordly.recoveryNotice {
                    Text(notice).font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary)
                        .lineLimit(2).help(notice)
                }
                if let warning = recordly.checkpointWarning {
                    Text(warning).font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary)
                        .lineLimit(2).help(warning)
                }
            }
            .frame(width: 400, alignment: .topLeading)
            RecordlyScroll {
                VStack(alignment: .leading, spacing: 8) {
                    RecordlyExportPanel(recordly: recordly, showsOptions: showsEditing)
                    if recordly.isConfirmingNew {
                        Text("This recording is saved and will reopen next time unless you discard it. Discarding keeps the video file unless you also delete it.")
                            .font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            NotchActionButton(title: "Keep saved", tint: Theme.cloudSecondary) { recordly.reset() }
                                .accessibilityLabel("Start a new recording and keep this one saved")
                            NotchActionButton(title: "Cancel", tint: Theme.cloudSecondary) { recordly.cancelNew() }
                            Spacer()
                        }
                        HStack(spacing: 8) {
                            NotchActionButton(title: "Discard recording", tint: TopBarStyle.rec) {
                                recordly.discardRecording(deleteMedia: false)
                            }
                            NotchActionButton(title: "Discard and delete file", tint: TopBarStyle.rec) {
                                recordly.discardRecording(deleteMedia: true)
                            }
                            Spacer()
                        }
                    } else {
                        HStack {
                            if recordly.checkpointWarning != nil {
                                NotchActionButton(title: "Retry save", tint: TopBarStyle.rec) { recordly.retryCheckpoint() }
                            }
                            NotchActionButton(title: "New", tint: Theme.cloudSecondary) { recordly.requestNew() }
                                .disabled(recordly.isExporting)
                            Spacer()
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onAppear { ClipButtonVoice.editing = showsEditing }
        .onDisappear { ClipButtonVoice.editing = false }
        .onChange(of: showsEditing) { ClipButtonVoice.editing = showsEditing }
    }
}

/// Keep saved and Retry save speak which editor buttons are up. Nothing is kept or saved again.
enum KeepButtonVoice {
    @MainActor static var speakKeep: () -> Void = {}
}

/// The export button speaks Export, Cancel, or that Export is dim, and whether Show in Finder is up.
/// File names stay unspoken. Nothing is exported or revealed.
enum RecordlyGoVoice {
    @MainActor static var speakGo: () -> Void = {}
}

/// The export chips speak whether they can be pressed, and whether Follow while zoomed is on.
/// Nothing is exported.
enum ExportChipVoice {
    @MainActor static var speakChips: () -> Void = {}
    @MainActor static var onEditor = false
    @MainActor static var press = "Away"
    @MainActor static var follow = "Away"

    @MainActor static func sync(options: Bool, exporting: Bool, followOn: Bool) {
        onEditor = true
        if !options {
            press = "Hidden"
            follow = "Hidden"
            return
        }
        press = exporting ? "Dim" : "Ready"
        follow = followOn ? "On" : "Off"
    }

    @MainActor static func close() {
        onEditor = false
        press = "Away"
        follow = "Away"
    }
}

private struct RecordlyExportPanel: View {
    let recordly: RecordlyController
    let showsOptions: Bool

    private static let qualityOrder: [RecordlyExportQuality] = [.light, .balanced, .high]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsOptions { options }
            controls
            result
        }
        .onAppear { publishExportChips() }
        .onDisappear { ExportChipVoice.close() }
        .onChange(of: exportChipToken) { publishExportChips() }
    }

    /// The chips follow an open options row, a running export, and Follow while zoomed. Reading this does not export.
    private var exportChipToken: String { "\(showsOptions)|\(recordly.isExporting)|\(recordly.exportSettings.followCursor)" }

    private func publishExportChips() {
        ExportChipVoice.sync(options: showsOptions, exporting: recordly.isExporting, followOn: recordly.exportSettings.followCursor)
    }

    @ViewBuilder
    private var options: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Format").font(TopBarStyle.label(10, .semibold)).foregroundStyle(Theme.cloudSecondary)
                ForEach(RecordlyExportFormat.allCases, id: \.self) { format in
                    RecordlyChip(
                        title: format.rawValue.uppercased(),
                        selected: recordly.exportSettings.formats.contains(format),
                        enabled: !recordly.isExporting
                    ) { toggle(format) }
                    .accessibilityLabel("Export as \(format.rawValue.uppercased())")
                }
            }
            HStack(spacing: 6) {
                Text("Size").font(TopBarStyle.label(10, .semibold)).foregroundStyle(Theme.cloudSecondary)
                ForEach(RecordlyVideoPreset.allCases, id: \.self) { preset in
                    RecordlyChip(
                        title: preset.label,
                        selected: recordly.exportSettings.preset == preset,
                        enabled: !recordly.isExporting
                    ) { recordly.exportSettings.preset = preset }
                    .accessibilityLabel("Export size \(preset.label)")
                }
            }
            HStack(spacing: 6) {
                Text("Quality").font(TopBarStyle.label(10, .semibold)).foregroundStyle(Theme.cloudSecondary)
                ForEach(Self.qualityOrder, id: \.self) { quality in
                    RecordlyChip(
                        title: quality.rawValue.capitalized,
                        selected: recordly.exportSettings.quality == quality,
                        enabled: !recordly.isExporting
                    ) { recordly.exportSettings.quality = quality }
                    .accessibilityLabel("Export quality \(quality.rawValue)")
                }
            }
            HStack(spacing: 6) {
                Text("Cursor").font(TopBarStyle.label(10, .semibold)).foregroundStyle(Theme.cloudSecondary)
                RecordlyChip(title: "Follow while zoomed", selected: recordly.exportSettings.followCursor,
                             enabled: !recordly.isExporting) {
                    recordly.exportSettings.followCursor.toggle()
                }
                .accessibilityLabel("Follow cursor while zoomed")
                .help("Smoothly follows the cursor during zooms on a verified display recording.")
            }
            if let project = recordly.project {
                let clipDuration = max(1.0, max(recordly.elapsed, project.trimEnd ?? 0))
                if project.micMediaPath != nil || project.audio.systemAudio {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("Audio").font(TopBarStyle.label(10, .semibold)).foregroundStyle(Theme.cloudSecondary)
                            if project.micMediaPath != nil {
                                RecordlyChip(title: project.audioMix.micMuted ? "Mic muted" : "Mic on",
                                             selected: !project.audioMix.micMuted,
                                             enabled: !recordly.isExporting) {
                                    recordly.setMicMuted(!project.audioMix.micMuted)
                                }
                            }
                            if project.audio.systemAudio {
                                RecordlyChip(title: project.audioMix.systemAudioMuted ? "System muted" : "System on",
                                             selected: !project.audioMix.systemAudioMuted,
                                             enabled: !recordly.isExporting) {
                                    recordly.setSystemAudioMuted(!project.audioMix.systemAudioMuted)
                                }
                            }
                        }
                        if project.micMediaPath != nil && !project.audioMix.micMuted {
                            HStack(spacing: 6) {
                                Text("Mic gain")
                                    .font(TopBarStyle.label(9.5)).foregroundStyle(Theme.cloudSecondary)
                                    .frame(width: 54, alignment: .leading)
                                Slider(
                                    value: Binding(
                                        get: { project.audioMix.micGain },
                                        set: { recordly.setMicGain($0) }
                                    ),
                                    in: 0.0...2.0
                                )
                                .controlSize(.mini)
                                .disabled(recordly.isExporting)
                                Text("\(Int((project.audioMix.micGain * 100).rounded()))%")
                                    .font(TopBarStyle.label(9.5).monospacedDigit())
                                    .foregroundStyle(Theme.cloudSecondary)
                                    .frame(width: 34, alignment: .trailing)
                            }
                        }
                        if project.audio.systemAudio && !project.audioMix.systemAudioMuted {
                            HStack(spacing: 6) {
                                Text("Sys gain")
                                    .font(TopBarStyle.label(9.5)).foregroundStyle(Theme.cloudSecondary)
                                    .frame(width: 54, alignment: .leading)
                                Slider(
                                    value: Binding(
                                        get: { project.audioMix.systemAudioGain },
                                        set: { recordly.setSystemAudioGain($0) }
                                    ),
                                    in: 0.0...2.0
                                )
                                .controlSize(.mini)
                                .disabled(recordly.isExporting)
                                Text("\(Int((project.audioMix.systemAudioGain * 100).rounded()))%")
                                    .font(TopBarStyle.label(9.5).monospacedDigit())
                                    .foregroundStyle(Theme.cloudSecondary)
                                    .frame(width: 34, alignment: .trailing)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    let currentEnd = min(clipDuration, project.trimEnd ?? clipDuration)
                    HStack(spacing: 6) {
                        Text("Trim")
                            .font(TopBarStyle.label(10, .semibold)).foregroundStyle(Theme.cloudSecondary)
                        Text("\(String(format: "%.1fs", project.trimStart)) to \(String(format: "%.1fs", currentEnd))")
                            .font(TopBarStyle.label(9.5).monospacedDigit()).foregroundStyle(Theme.cloudSecondary)
                        Spacer()
                        if project.trimStart > 0.05 || project.trimEnd != nil {
                            Button("Reset") { recordly.setTrim(start: 0, end: nil) }
                                .buttonStyle(.plain)
                                .font(TopBarStyle.label(9, .semibold))
                                .foregroundStyle(Theme.accent)
                                .disabled(recordly.isExporting)
                        }
                    }
                    HStack(spacing: 6) {
                        Text("In")
                            .font(TopBarStyle.label(9)).foregroundStyle(Theme.cloudQuiet)
                            .frame(width: 22, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { min(project.trimStart, max(0, currentEnd - 0.3)) },
                                set: { recordly.setTrim(start: $0, end: project.trimEnd) }
                            ),
                            in: 0...max(0.5, clipDuration - 0.3)
                        )
                        .controlSize(.mini)
                        .disabled(recordly.isExporting)
                    }
                    HStack(spacing: 6) {
                        let minOut = max(0.3, min(clipDuration - 0.25, project.trimStart + 0.3))
                        Text("Out")
                            .font(TopBarStyle.label(9)).foregroundStyle(Theme.cloudQuiet)
                            .frame(width: 22, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { min(clipDuration, max(minOut, currentEnd)) },
                                set: { newVal in
                                    let clamped = max(minOut, newVal)
                                    recordly.setTrim(start: project.trimStart, end: clamped >= clipDuration - 0.05 ? nil : clamped)
                                }
                            ),
                            in: minOut...clipDuration
                        )
                        .controlSize(.mini)
                        .disabled(recordly.isExporting)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("Edit").font(TopBarStyle.label(10, .semibold)).foregroundStyle(Theme.cloudSecondary)
                        RecordlyChip(title: "+ Cut", selected: false, enabled: !recordly.isExporting) {
                            recordly.addDefaultMiddleCut()
                        }
                        RecordlyChip(title: "+ Blur", selected: false, enabled: !recordly.isExporting) {
                            recordly.addBlurRegion(x: 0.25, y: 0.25, width: 0.50, height: 0.25)
                        }
                        RecordlyChip(title: "+ Zoom", selected: false, enabled: !recordly.isExporting) {
                            let start = min(max(0, clipDuration * 0.25), max(0, clipDuration - 1.0))
                            let end = min(clipDuration, start + RecordlyZoomPlanner.defaultDuration)
                            recordly.addZoomRegion(start: start, end: max(start + 0.5, end))
                        }
                    }
                    if !project.cutRanges.isEmpty {
                        HStack(spacing: 4) {
                            Text("Cuts").font(TopBarStyle.label(9, .semibold)).foregroundStyle(Theme.cloudQuiet)
                            ForEach(Array(project.cutRanges.enumerated()), id: \.element.id) { idx, cut in
                                Button("\(idx + 1): \(String(format: "%.1f-%.1fs", cut.start, cut.end)) x") {
                                    recordly.removeCutRange(id: cut.id)
                                }
                                .buttonStyle(.plain)
                                .font(TopBarStyle.label(9).monospacedDigit())
                                .foregroundStyle(Theme.cloudPrimary)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Color.white.opacity(0.08)))
                                .disabled(recordly.isExporting)
                            }
                            if project.cutRanges.count > 1 {
                                Button("Clear") { recordly.clearCutRanges() }
                                    .buttonStyle(.plain).font(TopBarStyle.label(9, .semibold))
                                    .foregroundStyle(Theme.cloudSecondary)
                                    .disabled(recordly.isExporting)
                            }
                        }
                    }
                    if !project.blurRegions.isEmpty {
                        HStack(spacing: 4) {
                            Text("Blurs").font(TopBarStyle.label(9, .semibold)).foregroundStyle(Theme.cloudQuiet)
                            ForEach(Array(project.blurRegions.enumerated()), id: \.element.id) { idx, blur in
                                Button("Box \(idx + 1) x") {
                                    recordly.removeBlurRegion(id: blur.id)
                                }
                                .buttonStyle(.plain)
                                .font(TopBarStyle.label(9).monospacedDigit())
                                .foregroundStyle(Theme.cloudPrimary)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Color.white.opacity(0.08)))
                                .disabled(recordly.isExporting)
                            }
                            if project.blurRegions.count > 1 {
                                Button("Clear") { recordly.clearBlurRegions() }
                                    .buttonStyle(.plain).font(TopBarStyle.label(9, .semibold))
                                    .foregroundStyle(Theme.cloudSecondary)
                                    .disabled(recordly.isExporting)
                            }
                        }
                    }
                    if !project.zoomRegions.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text("Zooms (\(project.zoomRegions.count))")
                                    .font(TopBarStyle.label(9, .semibold)).foregroundStyle(Theme.cloudQuiet)
                                Spacer()
                                Button("Clear") { recordly.clearZoomRegions() }
                                    .buttonStyle(.plain).font(TopBarStyle.label(9, .semibold))
                                    .foregroundStyle(Theme.cloudSecondary)
                                    .disabled(recordly.isExporting)
                            }
                            ForEach(Array(project.zoomRegions.prefix(4).enumerated()), id: \.element.id) { _, zoom in
                                HStack(spacing: 6) {
                                    Text(String(format: "%.1f-%.1fs", zoom.start, zoom.end))
                                        .font(TopBarStyle.label(9).monospacedDigit())
                                        .foregroundStyle(Theme.cloudSecondary)
                                    Button(String(format: "%.1fx", zoom.scale)) {
                                        let next = zoom.scale < 1.6 ? 1.8 : (zoom.scale < 2.1 ? 2.2 : 1.4)
                                        recordly.updateZoomRegionScale(id: zoom.id, scale: next)
                                    }
                                    .buttonStyle(.plain)
                                    .font(TopBarStyle.label(9, .semibold).monospacedDigit())
                                    .foregroundStyle(Theme.accent)
                                    .disabled(recordly.isExporting)
                                    Spacer()
                                    Button("Remove") { recordly.removeZoomRegion(id: zoom.id) }
                                        .buttonStyle(.plain)
                                        .font(TopBarStyle.label(9))
                                        .foregroundStyle(Theme.cloudQuiet)
                                        .disabled(recordly.isExporting)
                                }
                            }
                        }
                    }
                }
            }
        }
        .transition(.opacity)
        .task(id: recordly.project?.rawMediaPath) {
            recordly.ensureClipDurationProbed()
        }
    }

    @ViewBuilder
    private var controls: some View {
        if case .exporting(let value) = recordly.exportState {
            HStack(spacing: 8) {
                ProgressView(value: value)
                    .accessibilityLabel("Export progress")
                    .accessibilityValue("\(Int((value * 100).rounded())) percent")
                Text("\(Int((value * 100).rounded()))%")
                    .font(TopBarStyle.label(10).monospacedDigit()).foregroundStyle(Theme.cloudSecondary)
                NotchActionButton(title: "Cancel", tint: Theme.cloudSecondary) { recordly.cancelExport() }
                    .accessibilityLabel("Cancel export")
            }
        } else {
            HStack {
                NotchActionButton(title: "Export", tint: TopBarStyle.rec) { recordly.export() }
                    .disabled(recordly.exportSettings.formats.isEmpty)
                    .accessibilityLabel("Export recording")
                Spacer()
            }
        }
    }

    @ViewBuilder
    private var result: some View {
        switch recordly.exportState {
        case .idle, .exporting:
            EmptyView()
        case .exported(let urls):
            Text(urls.count == 1 ? "Exported 1 file to Movies/Zeus Recordings." : "Exported \(urls.count) files to Movies/Zeus Recordings.")
                .font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudPrimary)
            ForEach(urls, id: \.self) { url in
                HStack(spacing: 6) {
                    Text(url.lastPathComponent)
                        .font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary).lineLimit(1)
                    Spacer()
                    Button("Share") { FloatingShelfController.shared.shareItems([url]) }
                        .buttonStyle(.plain).font(TopBarStyle.label(9, .semibold))
                        .accessibilityLabel("Share \(url.lastPathComponent)")
                    if ExpiringLinkUploader.isConfiguredAndEnabled {
                        Button("Link") { recordly.uploadExportedToExpiringLink(url) }
                            .buttonStyle(.plain).font(TopBarStyle.label(9, .semibold))
                            .accessibilityLabel("Upload \(url.lastPathComponent) to expiring link")
                    }
                    Button("Show in Finder") { recordly.revealInFinder(url) }
                        .buttonStyle(.plain).font(TopBarStyle.label(9, .semibold))
                        .accessibilityLabel("Show \(url.lastPathComponent) in Finder")
                }
            }
        case .failed(let message):
            Text(message).font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(Array(recordly.exportNotes.enumerated()), id: \.offset) { _, note in
            Text(note).font(TopBarStyle.label(9)).foregroundStyle(Theme.cloudSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func toggle(_ format: RecordlyExportFormat) {
        var formats = recordly.exportSettings.formats
        if let index = formats.firstIndex(of: format) {
            formats.remove(at: index)
        } else {
            formats.append(format)
        }
        recordly.exportSettings.formats = formats
    }
}

private struct RecordlyChip: View {
    let title: String
    let selected: Bool
    var enabled = true
    var disabledHelp = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(TopBarStyle.label(10, .semibold))
                .foregroundStyle(selected ? Theme.cloudPrimary : Theme.cloudSecondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(selected
                    ? Color.white.opacity(SurfaceAffordance.fill(selected: true))
                    : Color.white.opacity(0.08)))
                .overlay(Capsule().strokeBorder(SelectionCapsule.stroke(selected: selected), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .help(enabled ? "" : disabledHelp)
        .accessibilityLabel(title)
        .accessibilityValue(SurfaceAffordance.spoken(selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

enum RecordlyElapsed {
    static func format(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded()))
        let m = total / 60
        let s = total % 60
        return String(format: "%d:%02d", m, s)
    }

    /// The same time as VoiceOver should say it: "1 minute 5 seconds".
    static func spoken(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded()))
        let m = total / 60
        let s = total % 60
        let seconds = "\(s) second\(s == 1 ? "" : "s")"
        return m == 0 ? seconds : "\(m) minute\(m == 1 ? "" : "s") \(seconds)"
    }
}
