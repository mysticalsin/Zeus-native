import AppKit
import EventKit
import SwiftUI
import UniformTypeIdentifiers
import ZeusCore

// MARK: Shared pieces

enum TopBarStyle {
    /// ImageRenderer can't draw scroll views, so snapshots lay pages out flat.
    @MainActor static var isSnapshot = false
    /// Glance's open panel: about 870 x 340 pt. Pages get the room under the tab row.
    static let panelWidth: CGFloat = 870
    static let pageHeight: CGFloat = 236
    /// Glance-feel motion, from the token table: open has a touch of overshoot, close has none.
    @MainActor static var openSpring: Animation? { Motion.live(MotionTokens.panelOpen) }
    @MainActor static var closeMotion: Animation? { Motion.reducible(Motion.panelClose) }
    /// The selected tab's label: Glance draws it in a geometric sans; Plus Jakarta Sans (OFL, bundled).
    static var tabLabel: Font {
        GlassFonts.registered ? .custom(GlassFonts.family, size: 12.5).weight(.semibold) : .system(size: 12.5, weight: .semibold)
    }
    @MainActor static var openHeightSpring: Animation? { Motion.live(MotionTokens.panelOpenHeight) }
    @MainActor static var pageSpring: Animation? { Motion.page(reduceMotion: Motion.reduced) }
    static let tile = Glass.notchTile
    static let tileStroke = Glass.notchTileStroke
    /// Notch accent lighting: Zeus purple (was a hard-coded violet).
    static let violet = Theme.glow
    static let rec = Color(hex: 0xFF4D5E)

    static func label(_ size: CGFloat = 11, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// A rounded glass tile used by every zone and page.
private struct CardFinishOverrideKey: EnvironmentKey {
    static var defaultValue: CardFinish? { nil }
}

extension EnvironmentValues {
    /// A scoped appearance value, used by isolated hosts without reading process-global preferences.
    var cardFinishOverride: CardFinish? {
        get { self[CardFinishOverrideKey.self] }
        set { self[CardFinishOverrideKey.self] = newValue }
    }
}

struct Tile<Content: View>: View {
    @Environment(\.cardFinishOverride) private var finishOverride
    var padding: CGFloat = CardFinish.inset
    /// Home band tiles follow Home style; every other card follows Card style.
    var home = false
    var tint: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        let finish: CardFinish? = finishOverride ?? (home ? CardFinish.home.finish : CardFinish.current)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .notchCard(finish, tint: finishOverride == nil && home && CardFinish.home.tinted ? tint : nil)
            .cardHoverLift()
    }
}

/// Small round icon button for the notch (big enough to hit, quiet until hovered).
struct GlyphButton: View {
    let symbol: String
    var size: CGFloat = 13
    var tint: Color = Theme.cloudPrimary
    let label: String
    /// A toggle that is on: a filled, bordered capsule and the glyph in the primary tone, so the state
    /// never rests on colour alone. Off has no capsule.
    var active = false
    /// Spoken state for a toggle ("on", "all"); none for a plain button.
    var value: String?
    var identifier: String?
    /// Play and pause swap glyphs without a symbol bounce, so the button stays where it is.
    var steadySymbol = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            glyph
                .frame(width: max(28, size + 16), height: max(28, size + 16))
                .background(Capsule().fill(Color.white.opacity(ToggleOnLook.fill(active: active))))
                .overlay(Capsule().strokeBorder(Color.white.opacity(ToggleOnLook.stroke(active: active)), lineWidth: 1))
                .contentShape(Circle().inset(by: -2))
        }
        .buttonStyle(PressableStyle())
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityValue(value ?? "")
        .accessibilityIdentifier(identifier ?? "")
    }

    @ViewBuilder
    private var glyph: some View {
        let image = Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(active ? Theme.cloudPrimary : tint)
        if steadySymbol {
            image.contentTransition(.identity)
        } else {
            image
        }
    }
}

/// Album tile: the real cover once it is fetched (crossfading in), over a gradient in the player's
/// own colour that stays as the placeholder while it loads or when no cover can be found.
struct AlbumTile: View {
    let playing: NowPlaying?

    /// Glance Home Music art tile is 48 pt (TOPBAR-SPEC §4); empty state keeps the quiet grey fill.
    var size: CGFloat = 48
    /// Output mute uses the same gray as the empty music note.
    var muted = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(10, size * 0.22), style: .continuous)
        let store = ArtworkStore.shared
        let art = store.image(for: playing)
        Group {
            if let playing {
                let hue = playing.hue
                shape
                    .fill(LinearGradient(colors: [Color(hue: hue, saturation: 0.65, brightness: 0.85),
                                                  Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.8, brightness: 0.45)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        Image(systemName: NowPlayingDisplay.glyph(for: playing.source))
                            .font(.system(size: size * 0.35, weight: .medium))
                            .foregroundStyle(.white.opacity(art == nil ? 0.9 : 0))
                    )
                    .overlay {
                        if let art {
                            Image(nsImage: art)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFill()
                                .frame(width: size, height: size)
                                .clipShape(shape)
                                .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
                                .transition(.opacity)
                        }
                    }
                    .shadow(color: store.tint(for: playing, saturation: 0.7, brightness: 0.9).opacity(0.45), radius: size * 0.18)
            } else {
                shape.fill(Color.white.opacity(0.08))
                    .overlay(musicNote)
            }
        }
        .opacity((playing != nil && muted) ? MusicIconTone.grayedOpacity : 1)
        .overlay { if muted, playing != nil { musicNote } }
        .frame(width: size, height: size)
        .animation(Motion.reduced ? nil : .easeInOut(duration: 0.35), value: art != nil)
        .animation(Motion.reduced ? nil : .easeInOut(duration: 0.35), value: store.currentKey)
    }

    /// The empty album's note, and the same note laid over a muted cover.
    private var musicNote: some View {
        Image(systemName: "music.note")
            .font(.system(size: min(17, size * 0.45), weight: .medium))
            .foregroundStyle(Color.white.opacity(MusicIconTone.grayedOpacity))
    }
}

/// Bars that dance while music plays, or follow the microphone while dictating.
struct LevelBars: View {
    var count = 4
    var color: Color
    var active: Bool
    /// When set, bars follow this level (0…1) instead of the built-in rhythm.
    var level: Double?
    /// Optional per-band FFT levels (0…1) from AudioSpectrumService when live spectrum is active.
    var bands: [Float]? = nil
    var height: CGFloat = 14

    var body: some View {
        DisplaySynchronizedView(paused: !active || Motion.reduced, preferredFramesPerSecond: Motion.ambientFPS) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<count, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: 2.6, height: barHeight(index: index, time: t))
                }
            }
            .frame(height: height)
        }
    }

    private func barHeight(index: Int, time: TimeInterval) -> CGFloat {
        if active, let bands, !bands.isEmpty {
            let bucket = min(bands.count - 1, Int(Double(index) / Double(max(1, count)) * Double(bands.count)))
            let energy = Double(max(0, min(1, bands[bucket])))
            let fraction = CGFloat(max(0.14, min(1.0, 0.14 + energy * 0.86)))
            return max(CGFloat(3), height * fraction)
        }
        let phase: Double = sin(time * (5.1 + Double(index) * 1.7) + Double(index) * 1.3)
        let base: Double = level.map { max($0, 0.08) * (0.6 + 0.4 * abs(phase)) } ?? (0.35 + 0.65 * abs(phase))
        let fraction = CGFloat(active ? base : 0.2)
        return max(CGFloat(3), height * fraction)
    }
}

/// The finger on a progress line: its place while it is dragged, so the bar and the clock follow it.
@MainActor
@Observable
final class ScrubState {
    static let shared = ScrubState()
    var fraction: Double?
}

/// A thin progress bar. Give it `onSeek` and it becomes a scrubber: the playhead stays visible
/// before the drag, press or drag anywhere on it and the bar follows the pointer; the seek is sent
/// when the pointer is released.
/// Sixteen-step level bar for volume, brightness and keyboard backlight HUD cues.
struct HUDSegmentBar: View {
    let fraction: Double
    var muted: Bool = false
    private let segments = SystemHUDMath.segmentCount

    var body: some View {
        let filled = muted ? 0 : SystemHUDMath.filledSegmentCount(for: fraction)
        HStack(spacing: 2) {
            ForEach(0..<segments, id: \.self) { index in
                Capsule()
                    .fill(index < filled ? Theme.cloudPrimary : Color.white.opacity(0.14))
                    .frame(width: 3, height: index < filled ? 10 : 6)
            }
        }
        .animation(Motion.reduced ? nil : .easeOut(duration: 0.08), value: filled)
    }
}

struct ProgressLine: View {
    let fraction: Double
    var tint: Color = Theme.cloudPrimary
    /// Called with 0...1 on release. nil keeps the line passive.
    var onSeek: ((Double) -> Void)?

    var body: some View {
        let scrub = ScrubState.shared
        let dragging = onSeek != nil ? scrub.fraction : nil
        let shown = min(max(dragging ?? fraction, 0), 1)
        let seekable = onSeek != nil
        GeometryReader { proxy in
            let barHeight = CGFloat(PlayheadAffordance.barHeight(seekable: seekable))
            let knob = CGFloat(PlayheadAffordance.knob)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12)).frame(height: barHeight)
                Capsule().fill(tint).frame(width: proxy.size.width * shown, height: barHeight)
                    .shadow(color: tint.opacity(0.6), radius: 3)
                if PlayheadAffordance.showsKnob(seekable: seekable) {
                    Circle().fill(Color.white).frame(width: knob, height: knob)
                        .shadow(color: .black.opacity(0.4), radius: 2)
                        .offset(x: CGFloat(PlayheadAffordance.knobOrigin(fraction: shown, width: Double(proxy.size.width))))
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(onSeek == nil ? nil : DragGesture(minimumDistance: 0)
                .onChanged { value in scrub.fraction = MusicSeek.fraction(x: value.location.x, width: proxy.size.width) }
                .onEnded { value in
                    let end = MusicSeek.fraction(x: value.location.x, width: proxy.size.width)
                    scrub.fraction = nil
                    onSeek?(end)
                })
        }
        .frame(height: seekable ? 22 : 3)
        .animation(Motion.reduced ? nil : .easeOut(duration: 0.12), value: dragging == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(seekable ? "Playback position" : "Progress")
        .accessibilityValue("\(Int(shown * 100)) percent")
        .accessibilityHint(seekable ? "Drag to move through the track." : "")
        .accessibilityIdentifier(seekable ? "music.scrub" : "progress.line")
        .accessibilityAdjustableAction { direction in
            guard let onSeek else { return }
            onSeek(min(max(fraction + (direction == .increment ? 0.05 : -0.05), 0), 1))
        }
    }
}

// MARK: Header

/// The open notch speaks the page, the more menu, and tab editing. It does not switch a tab.
enum OpenPageVoice {
    @MainActor static var speakPage: () -> Void = {}
}

/// The tab row speaks how many tabs are switched on and whether fourteen fit. It does not switch a tab.
enum TabRowVoice {
    @MainActor static var speakRow: () -> Void = {}
}

/// The notch header speaks whether the island is closed, peeked, or open, and which card is showing.
/// It does not open or close the notch.
enum NotchShapeVoice {
    @MainActor static var speakShape: () -> Void = {}
}

/// Tab icons along the top of the open notch, split around the camera housing like the
/// menu bar itself. The selected tab sits on a sliding pill.
struct TopBarHeader: View {
    let topBar: TopBarModel
    let agentCount: Int
    let needsYou: Bool
    let notchWidth: CGFloat
    let height: CGFloat
    @Namespace private var pill
    @FocusState private var focusedChrome: TopBarHeaderChrome.Control?
    private var reduceMotion: Bool { Motion.reduced }

    /// One glass capsule under the notch row. Icons share it (#944) and the spare width is split
    /// into equal gaps, so the logos fill the bar instead of sitting in a cluster. Settings, Close
    /// and More stay on the trailing edge.
    var body: some View {
        if topBar.tabEditing {
            TabEditorRow(topBar: topBar)
        } else {
            let tabs = stripTabs
            let hasEarbuds = topBar.earbudsStatus != nil
            let activeFocus: (label: String, symbol: String)? = {
                if case .on(let label, let symbol) = topBar.systemFocusShown { return (label, symbol) }
                return nil
            }()
            let hasAccessory = hasEarbuds || activeFocus != nil
            let metrics = TopBarHeaderChromeMetrics.resolve(hasDailyTabs: !dailyQuickTabs.isEmpty, hasEarbuds: hasAccessory)
            let accessoryWidth: CGFloat = hasAccessory
                ? (dailyQuickTabs.isEmpty ? TopBarHeaderChromeMetrics.earbudsCapWide : TopBarHeaderChromeMetrics.earbudsCap)
                : 0
            let placement = TopBarHeaderChrome.placement(
                contentWidth: TopBarHeaderChromeMetrics.openContentWidth,
                button: metrics.circle,
                buttonSpacing: metrics.circleGap,
                clusterGap: metrics.outerGap,
                accessoryWidth: accessoryWidth)
            HStack(spacing: metrics.outerGap) {
                iconStrip(tabs, maxWidth: placement.capsuleMaxWidth)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let earbuds = topBar.earbudsStatus {
                    earbudsChip(earbuds, maxWidth: accessoryWidth)
                } else if let activeFocus {
                    focusChip(label: activeFocus.label, symbol: activeFocus.symbol, maxWidth: accessoryWidth)
                }
                controlCluster(metrics)
            }
            .frame(width: placement.contentWidth, height: GlanceTopBar.tabRowHeight, alignment: .leading)
            // N9 (parity/N9-glance-switch): new label appears at once; pill slides about 3 frames later
            // (~50 ms) and settles by about 420 ms. Labels use a blur-out removal, not a shared spring.
            .animation(nil, value: topBar.selectedTab)
        }
    }

    /// The capsule fills the room `TopBarHeaderChrome` leaves before the trailing controls.
    /// Icons share `DistributedIconStrip` with equal gaps when they fit, and scroll horizontally
    /// if crowded, so Settings, Close, and More are never pushed past the open notch edge.
    private func iconStrip(_ tabs: [TopBarTab], maxWidth: CGFloat) -> some View {
        let innerTarget = max(0, maxWidth - 2 * GlanceTopBar.capsuleInset.width)
        return tabScroller {
            DistributedIconStrip(targetWidth: innerTarget) {
                ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                    StripIconButton(
                        topBar: topBar,
                        tab: tab,
                        index: index,
                        count: tabs.count,
                        countValue: count(for: tab),
                        pill: pill)
                }
            }
        }
        .padding(.horizontal, GlanceTopBar.capsuleInset.width)
        .frame(maxWidth: maxWidth, alignment: .leading)
        .frame(height: GlanceTopBar.tabRowHeight)
        .background(Capsule().fill(GlanceTint.capsule))
        .overlay(Capsule().strokeBorder(GlanceTint.capsuleRim, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Top bar tabs")
    }

    @ViewBuilder
    private func tabScroller<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if TopBarStyle.isSnapshot {
            content()
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                content()
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }

    private func earbudsChip(_ earbuds: TopBarEarbudsStatus, maxWidth: CGFloat) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "headphones")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.leaf)
            Text(earbuds.compactLevels ?? earbuds.displayName)
                .font(TopBarStyle.label(10, .semibold).monospacedDigit())
                .foregroundStyle(Theme.cloudSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .frame(height: 24)
        .frame(maxWidth: maxWidth)
        .layoutPriority(1)
        .background(Capsule().fill(Color.white.opacity(0.08)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        .padding(.trailing, 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(earbuds.accessibilityLabel)
    }

    private func focusChip(label: String, symbol: String, maxWidth: CGFloat) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.ember)
            Text(verbatim: label)
                .font(TopBarStyle.label(10, .semibold))
                .foregroundStyle(Theme.cloudSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .frame(height: 24)
        .frame(maxWidth: maxWidth)
        .layoutPriority(1)
        .background(Capsule().fill(Color.white.opacity(0.08)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        .padding(.trailing, 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Focus \(label)")
    }

    private func controlCluster(_ metrics: TopBarHeaderChromeMetrics) -> some View {
        HStack(spacing: metrics.circleGap) {
            ForEach(TopBarHeaderChrome.Control.allCases, id: \.rawValue) { control in
                headerCircleButton(control, size: metrics.circle)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(2)
        .zIndex(1)
    }

    private func headerCircleButton(_ control: TopBarHeaderChrome.Control, size: CGFloat = GlanceTopBar.moreSize) -> some View {
        let glyph = control.glyph
        return Button { perform(control) } label: {
            Image(systemName: control.symbol)
                .font(.system(size: glyph.pointSize, weight: .bold))
                .foregroundStyle(Color.white.opacity(TopBarHeaderChrome.inkOpacity))
                .offset(y: glyph.opticalY)
                .frame(width: size, height: size)
                .background(Circle().fill(GlanceTint.more))
                .overlay(Circle().strokeBorder(Color.white.opacity(TopBarHeaderChrome.rimOpacity), lineWidth: TopBarHeaderChrome.rimWidth))
                .overlay {
                    if focusedChrome == control {
                        Circle()
                            .strokeBorder(Color.white.opacity(TopBarHeaderChrome.focusRingOpacity), lineWidth: TopBarHeaderChrome.focusRingWidth)
                            .padding(TopBarHeaderChrome.focusRingInset)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .focused($focusedChrome, equals: control)
        .help(control.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(control.title)
        .accessibilityHint(control.hint)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(control.identifier)
        .accessibilityAction { perform(control) }
    }

    private func perform(_ control: TopBarHeaderChrome.Control) {
        switch control.command {
        case .openSettings:
            topBar.openSettings()
        case .closePanel:
            NotchControllerBridge.dismissExplicitly()
        case .showMore:
            MoreMenu.show(topBar: topBar)
        }
    }

    /// At most fourteen tabs, in your order; the selected one always shows.
    private var rowTabs: [TopBarTab] {
        GlanceTabRow.visible(topBar.layout.tabs, selected: topBar.selectedTab)
    }

    /// Daily-driver tabs kept one click away in the same capsule when omitted from the default row.
    /// To-do sits here with Music/Calendar/Weather so the checklist is not duplicated in the primary row.
    private var dailyQuickTabs: [TopBarTab] {
        guard !TopBarStyle.isSnapshot else { return [] }
        return TopBarIconStripLayout.dailyOrder.filter { !rowTabs.contains($0) }
    }

    /// Primary logos and the daily logos, in one list. Every index is a `StripIconButton`.
    private var stripTabs: [TopBarTab] {
        TopBarIconStripLayout.orderedTabs(primary: rowTabs, daily: dailyQuickTabs)
    }

    /// Counts shown as numbers (Glance): alerts from the last day, files in the Inbox, clipboard items.
    private func count(for tab: TopBarTab) -> Int? {
        switch tab {
        case .notifications:
            let since = Date().addingTimeInterval(-86_400)
            return NotificationsController.shared.visibleItems.filter { $0.date > since }.count
        case .shelf: return topBar.shelf.count
        case .clipboard: return topBar.clipboard.entries.count
        default: return nil
        }
    }

}

/// Equal gaps across the capsule. When icons fit inside `targetWidth`, spare width is split into
/// equal gaps even inside a horizontal `ScrollView` (which proposes `nil`). If icons overflow
/// `targetWidth`, the strip returns its natural compact width so the scroll view can pan cleanly.
private struct DistributedIconStrip: Layout {
    var targetWidth: CGFloat? = nil

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        let compact = TopBarIconStripLayout.distribute(slotWidths: widths, proposed: nil)
        let effectiveWidth: CGFloat?
        if let offered = proposal.width, offered.isFinite {
            effectiveWidth = offered
        } else if let targetWidth, targetWidth.isFinite, compact.width <= targetWidth {
            effectiveWidth = targetWidth
        } else {
            effectiveWidth = nil
        }
        let placed = TopBarIconStripLayout.distribute(slotWidths: widths, proposed: effectiveWidth)
        return CGSize(width: placed.width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        let offered: CGFloat? = bounds.width.isFinite ? bounds.width : nil
        let placed = TopBarIconStripLayout.distribute(slotWidths: widths, proposed: offered)
        let hits = placed.hitSlots
        for index in subviews.indices {
            let height = subviews[index].sizeThatFits(.unspecified).height
            let hit = index < hits.count ? hits[index] : (origin: CGFloat(0), width: widths[index])
            subviews[index].place(
                at: CGPoint(x: bounds.minX + hit.origin, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: hit.width, height: height))
        }
    }
}

/// Blur + fade used when a tab label leaves the selected pill (N9 Glance right column).
private struct TabLabelBlur: ViewModifier {
    var blur: CGFloat
    var opacity: Double

    func body(content: Content) -> some View {
        content.blur(radius: blur).opacity(opacity)
    }
}

/// One icon button for every logo in the strip, including the last daily tabs.
/// The selected pill, its spring, and the press scale do not change with the index.
private struct StripIconButton: View {
    let topBar: TopBarModel
    let tab: TopBarTab
    let index: Int
    let count: Int
    let countValue: Int?
    var pill: Namespace.ID
    @State private var hovered = false
    private var reduceMotion: Bool { Motion.reduced }

    var body: some View {
        let motion = TopBarIconMotionPlan.plan(index: index, count: count, reduceMotion: reduceMotion)
        let selected = topBar.selectedTab == tab
        let musicMuted = tab == .music && topBar.outputMuted
        let iconOpacity = musicMuted ? MusicIconTone.grayedOpacity : (selected ? 1 : 0.78)
        let badge = countValue.flatMap { TabBadge.text($0) }
        let spring = motion.animates ? Motion.spring(motion.spring, reduceMotion: false) : nil
        let baseLabel = countValue.map { $0 > 0 ? "\(tab.help), \($0)" : tab.help } ?? tab.help
        let spokenLabel = musicMuted ? "\(baseLabel), muted" : baseLabel
        Button {
            topBar.selectedTab = tab
        } label: {
            HStack(spacing: selected ? 7 : 4) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(Color.white.opacity(iconOpacity))
                    // A fixed 13 pt slot: symbol boxes are wider than their ink, which spread the row.
                    .frame(width: GlanceTopBar.tabIcon)
                    // Same glyph spring for hover and selection, on the first icon and the last.
                    .scaleEffect(motion.animates && (hovered || selected) ? TopBarIconMotionPlan.emphasisScale : 1)
                    .animation(spring, value: hovered)
                    .animation(spring, value: topBar.selectedTab)
                if selected {
                    // Glance's geometric label (12.5 pt: its "Home" is 35 pt wide). Appears at once;
                    // the outgoing label blurs out (parity/N9 right column).
                    Text(tab.title)
                        .font(TopBarStyle.tabLabel)
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .fixedSize()
                        .transition(reduceMotion ? .identity : .asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.05)),
                            removal: .modifier(active: TabLabelBlur(blur: 5, opacity: 0),
                                               identity: TabLabelBlur(blur: 0, opacity: 1))
                                .animation(.easeOut(duration: 0.18))
                        ))
                }
                if let badge {
                    // Plain grey counts beside the icon or label (Clipboard 52, Shelf 7), selected or not; no dots.
                    Text(badge)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(MusicIconTone.grayedOpacity))
                        .fixedSize()
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, selected ? 12 : TopBarIconStripLayout.iconPadding)
            .frame(minWidth: selected ? GlanceTopBar.selectedPill.width : nil)
            .frame(height: GlanceTopBar.selectedPill.height)
            // Width springs with the same token for every index. The value is this icon's own
            // selection, so the header's animation(nil) on the tab change does not cancel it.
            .animation(spring, value: selected)
            .background {
                if selected {
                    Capsule().fill(GlanceTint.pill)
                        .overlay(Capsule().strokeBorder(GlanceTint.pillRim, lineWidth: 1))
                        .matchedGeometryEffect(id: "pill", in: pill, properties: motion.animates ? .frame : [])
                        // Pill lags the label by about 3 frames at 60 fps, then springs (~420 ms).
                        .animation(spring?.delay(0.05), value: topBar.selectedTab)
                }
            }
            // The layout offers the icon plus the gap after it. The pill stays on the ink; the
            // rest of the slot and vertical glass rim are the hit target, including for the last icon.
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, GlanceTopBar.capsuleInset.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovered = $0 }
        .help(tab.help)
        // One element per tab: its name (and count), whether it is the open one, and what it does.
        // Unselected tabs draw only an icon, so the name must not come from the visible text.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(selected ? "" : "Shows \(tab.title).")
        .accessibilityIdentifier("notch.tab.\(tab.rawValue)")
        // `.ignore` replaces the Button with a new element that has no default action of its own, so AXPress
        // from outside (VoiceOver, Switch Control) did nothing. Say what pressing it does.
        .accessibilityAction { topBar.selectedTab = tab }
    }
}


/// The ... button's menu: Settings, and where Zeus shows beside the pointer.
@MainActor
enum MoreMenu {
    static func show(topBar: TopBarModel) {
        let menu = NSMenu(title: "More")
        let settings = NSMenuItem(title: "Settings\u{2026}", action: #selector(MoreMenuTarget.openSettings), keyEquivalent: ",")
        settings.target = MoreMenuTarget.shared
        menu.addItem(settings)
        menu.addItem(.separator())
        let tabsParent = NSMenuItem(title: "Open tab", action: nil, keyEquivalent: "")
        let tabsSub = NSMenu(title: "Open tab")
        for tab in TopBarTab.allCases {
            let item = NSMenuItem(title: tab.title, action: #selector(MoreMenuTarget.selectTab(_:)), keyEquivalent: "")
            item.target = MoreMenuTarget.shared
            item.representedObject = tab.rawValue
            item.state = topBar.selectedTab == tab ? .on : .off
            tabsSub.addItem(item)
        }
        tabsParent.submenu = tabsSub
        menu.addItem(tabsParent)
        let editTabs = NSMenuItem(title: "Edit tabs\u{2026}", action: #selector(MoreMenuTarget.editTabs), keyEquivalent: "")
        editTabs.target = MoreMenuTarget.shared
        menu.addItem(editTabs)
        if topBar.selectedTab == .home {
            let customize = NSMenuItem(title: "Customize Home\u{2026}", action: #selector(MoreMenuTarget.customizeHome), keyEquivalent: "")
            customize.target = MoreMenuTarget.shared
            menu.addItem(customize)
        }
        menu.addItem(.separator())
        let parent = NSMenuItem(title: "Show Zeus beside the pointer", action: nil, keyEquivalent: "")
        let sub = NSMenu(title: "Show Zeus beside the pointer")
        for choice in BuddyShow.allCases {
            let item = NSMenuItem(title: choice.title, action: #selector(MoreMenuTarget.chooseBuddy(_:)), keyEquivalent: "")
            item.target = MoreMenuTarget.shared
            item.representedObject = choice.rawValue
            item.state = BuddyPreference.shared.show == choice ? .on : .off
            sub.addItem(item)
        }
        parent.submenu = sub
        menu.addItem(parent)
        menu.addItem(.separator())
        let search = NSMenuItem(title: "Search Zeus…", action: #selector(MoreMenuTarget.openCommandBar), keyEquivalent: "")
        search.target = MoreMenuTarget.shared
        menu.addItem(search)
        let ocr = NSMenuItem(title: "Capture text (OCR)", action: #selector(MoreMenuTarget.captureOCR), keyEquivalent: "")
        ocr.target = MoreMenuTarget.shared
        menu.addItem(ocr)
        let color = NSMenuItem(title: "Pick color", action: #selector(MoreMenuTarget.pickColor), keyEquivalent: "")
        color.target = MoreMenuTarget.shared
        menu.addItem(color)
        let pastePlain = NSMenuItem(title: "Paste without formatting", action: #selector(MoreMenuTarget.pasteWithoutFormatting), keyEquivalent: "")
        pastePlain.target = MoreMenuTarget.shared
        menu.addItem(pastePlain)
        let fillWindow = NSMenuItem(title: "Fill window (no Space)", action: #selector(MoreMenuTarget.fillWindowWithoutSpace), keyEquivalent: "")
        fillWindow.target = MoreMenuTarget.shared
        menu.addItem(fillWindow)
        let scratch = NSMenuItem(title: "Scratchpad", action: #selector(MoreMenuTarget.toggleScratchpad), keyEquivalent: "")
        scratch.target = MoreMenuTarget.shared
        menu.addItem(scratch)
        let radial = NSMenuItem(title: "Radial menu", action: #selector(MoreMenuTarget.toggleRadialMenu), keyEquivalent: "")
        radial.target = MoreMenuTarget.shared
        menu.addItem(radial)
        let camera = NSMenuItem(title: "Camera preview", action: #selector(MoreMenuTarget.toggleCameraPreview), keyEquivalent: "")
        camera.target = MoreMenuTarget.shared
        menu.addItem(camera)
        let cleanLock = NSMenuItem(title: "Cleaning lock", action: #selector(MoreMenuTarget.startCleaningLock), keyEquivalent: "")
        cleanLock.target = MoreMenuTarget.shared
        menu.addItem(cleanLock)
        let togglesParent = NSMenuItem(title: "Quick toggles", action: nil, keyEquivalent: "")
        let togglesSub = NSMenu()
        for (title, sel) in [
            ("Toggle Dark Mode", #selector(MoreMenuTarget.toggleDarkMode)),
            ("Toggle hidden files in Finder", #selector(MoreMenuTarget.toggleHiddenFiles)),
            ("Toggle Desktop icons", #selector(MoreMenuTarget.toggleDesktopIcons)),
            ("Toggle output mute", #selector(MoreMenuTarget.toggleOutputMute)),
        ] {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = MoreMenuTarget.shared
            togglesSub.addItem(item)
        }
        togglesParent.submenu = togglesSub
        menu.addItem(togglesParent)
        let quitAll = NSMenuItem(title: "Quit all apps", action: #selector(MoreMenuTarget.quitAllApps), keyEquivalent: "")
        quitAll.target = MoreMenuTarget.shared
        menu.addItem(quitAll)
        let micMute = NSMenuItem(
            title: SoundDeskModel.shared.state.micWord == .muted ? "Unmute microphone" : "Mute microphone",
            action: #selector(MoreMenuTarget.toggleMicrophoneMute),
            keyEquivalent: ""
        )
        micMute.target = MoreMenuTarget.shared
        menu.addItem(micMute)
        if MusicLaunchBlockerController.shared.isEnabled {
            let allowMusic = NSMenuItem(title: "Open Apple Music anyway (60 s)", action: #selector(MoreMenuTarget.allowAppleMusicTemporarily), keyEquivalent: "")
            allowMusic.target = MoreMenuTarget.shared
            menu.addItem(allowMusic)
        }
        menu.addItem(.separator())
        menu.addItem(ScreenShareQuickToggle.menuItem(target: MoreMenuTarget.shared, action: #selector(MoreMenuTarget.toggleScreenShareVisibility)))
        ScreenShareQuickToggle.installCatcher(on: menu)
        MoreMenuTarget.shared.topBar = topBar
        let currentPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        if currentPID > 0, currentPID != ProcessInfo.processInfo.processIdentifier {
            MoreMenuTarget.shared.priorPID = currentPID
        }
        let point = NSEvent.mouseLocation
        topBar.menuOpen = true
        // AXPress returns -25204 when popUp's tracking loop runs inside the press.
        guard NotchMorePress.showsOnNextTurn() else {
            menu.popUp(positioning: nil, at: point, in: nil)
            topBar.menuOpen = false
            return
        }
        Task { @MainActor in
            menu.popUp(positioning: nil, at: point, in: nil)
            topBar.menuOpen = false
        }
    }
}

@MainActor
final class MoreMenuTarget: NSObject {
    static let shared = MoreMenuTarget()
    weak var topBar: TopBarModel?
    var priorPID: pid_t = 0

    @objc func openSettings() { topBar?.openSettings() }
    @objc func selectTab(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let tab = TopBarTab(rawValue: raw) else { return }
        topBar?.selectedTab = tab
    }
    @objc func editTabs() { topBar?.beginTabEditing() }
    @objc func customizeHome() { topBar?.beginHomeCustomize() }
    @objc func openCommandBar() {
        guard let topBar else { return }
        NotchControllerBridge.controller?.dismissExplicitly()
        CommandBarController.shared.toggle(topBar: topBar)
    }
    @objc func captureOCR() {
        guard let topBar else { return }
        NotchControllerBridge.controller?.dismissExplicitly()
        ScreenUtilitiesController.shared.startRegionOCR(topBar: topBar)
    }
    @objc func pickColor() {
        guard let topBar else { return }
        NotchControllerBridge.controller?.dismissExplicitly()
        ScreenUtilitiesController.shared.pickColor(topBar: topBar)
    }
    @objc func pasteWithoutFormatting() {
        guard let topBar else { return }
        NotchControllerBridge.controller?.dismissExplicitly()
        ScreenUtilitiesController.pasteWithoutFormatting(topBar: topBar, targetPID: priorPID)
    }
    @objc func fillWindowWithoutSpace() {
        NotchControllerBridge.controller?.dismissExplicitly()
        let pid = priorPID
        if pid > 0, pid != ProcessInfo.processInfo.processIdentifier {
            NSRunningApplication(processIdentifier: pid)?.activate()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                _ = TilingController.shared.fillFocusedWindow()
            }
        } else {
            _ = TilingController.shared.fillFocusedWindow()
        }
    }
    @objc func toggleScratchpad() {
        guard let topBar else { return }
        NotchControllerBridge.controller?.dismissExplicitly()
        QuickUtilitiesController.shared.toggleScratchpad(topBar: topBar)
    }
    @objc func toggleRadialMenu() {
        guard let topBar else { return }
        NotchControllerBridge.controller?.dismissExplicitly()
        QuickUtilitiesController.shared.toggleRadialMenu(topBar: topBar)
    }
    @objc func toggleCameraPreview() {
        NotchControllerBridge.controller?.dismissExplicitly()
        CameraPreviewController.shared.toggle()
    }
    @objc func startCleaningLock() {
        NotchControllerBridge.controller?.dismissExplicitly()
        QuickUtilitiesController.shared.startCleaningLock()
    }
    @objc func toggleDarkMode() { QuickUtilitiesController.shared.toggleDarkMode() }
    @objc func toggleHiddenFiles() { QuickUtilitiesController.shared.toggleHiddenFiles() }
    @objc func toggleDesktopIcons() { QuickUtilitiesController.shared.toggleDesktopIcons() }
    @objc func toggleOutputMute() { QuickUtilitiesController.shared.toggleSystemOutputMute() }
    @objc func quitAllApps() {
        let count = QuickUtilitiesController.shared.quitAllApps()
        topBar?.show(.hint(count == 0 ? "No other apps to quit." : "Asked \(count) apps to quit."))
    }
    @objc func toggleMicrophoneMute() {
        SoundDeskModel.shared.toggleMicrophoneMute()
    }
    @objc func allowAppleMusicTemporarily() {
        MusicLaunchBlockerController.shared.allowTemporarily(seconds: 60)
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: MusicLaunchBlockerPolicy.appleMusicBundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
    @objc func toggleScreenShareVisibility() {
        guard ScreenShareQuickToggle.allowMenuAction() else { return }
        ScreenShareQuickToggle.toggle()
    }

    @objc func chooseBuddy(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let choice = BuddyShow(rawValue: raw) else { return }
        BuddyPreference.shared.show = choice
    }
}

// MARK: Pages

struct TopBarPage: View {
    let topBar: TopBarModel
    let agentSummary: String
    let agents: AnyView
    /// Fitted page height when the open island yields room for a hardware-notch drop and approval.
    var pageFrameHeight: CGFloat? = nil
    private var reduceMotion: Bool { Motion.reduced }

    var body: some View {
        PageSwitcher(key: topBar.selectedTab, reduceMotion: reduceMotion) { page }
            .overlay(alignment: .bottom) {
                if let receipt = topBar.actionReceipts.current {
                    PrivateActionReceiptStrip(receipt: receipt) { topBar.performPrivateUndo() }
                        .padding(.bottom, 8)
                }
            }
    }

    private var page: some View {
        let naturalHeight = GlanceTopBar.pageHeight(home: topBar.selectedTab == .home)
            + (topBar.selectedTab == .home ? topBar.homeExtraHeight : 0)
        return Group {
            switch topBar.selectedTab {
            case .home:
                VStack(spacing: HomeStrip.gap) {
                    GlanceHomeCards(topBar: topBar, agentSummary: agentSummary)
                    if topBar.homeCustomizing {
                        HomeCustomizeBar(topBar: topBar).transition(.opacity)
                    } else if topBar.homeStrip.isVisible {
                        HomeStripView(topBar: topBar).transition(.opacity)
                    }
                }
            case .agents: agents
            case .music: MusicPage(topBar: topBar)
            case .calendar: CalendarPage(topBar: topBar)
            case .todo: TodoPage(topBar: topBar, todo: .shared)
            case .weather: WeatherPage(topBar: topBar)
            case .clipboard: ClipboardPage(topBar: topBar)
            case .shelf: ShelfPage(topBar: topBar)
            case .focus: FocusPage(topBar: topBar)
            case .dictation: DictationPage(topBar: topBar)
            case .teleprompter: TeleprompterPage(topBar: topBar)
            case .insomnia: InsomniaPage(insomnia: .shared)
            case .continuity: ContinuityPage()
            case .waves: WavesPage(topBar: topBar)
            case .polyglot: PolyglotPage(polyglot: .shared, topBar: topBar)
            case .recordly: RecordlyPage(topBar: topBar, recordly: topBar.recordlyForSnapshot ?? .shared)
            case .scribe: ScribePage(topBar: topBar, scribe: .shared)
            case .tiling: TilingPage(topBar: topBar, tiling: topBar.tilingForSnapshot ?? .shared)
            case .chat: ChatPage(chat: .shared)
            case .usage: UsagePage(usage: .shared)
            case .machine: MachinePage(topBar: topBar)
            case .today: TodayPage(topBar: topBar, today: .shared)
            case .reminders: RemindersPage(topBar: topBar, reminders: .shared)
            case .notifications: NotificationsPage(topBar: topBar, notifications: .shared)
            }
        }
        .frame(height: pageFrameHeight ?? naturalHeight, alignment: .top)
    }
}

/// The pages overlap from the top: while one leaves, the new one is laid out where it will stay, not pushed down
/// by the old one above it.
struct PageStack<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { ZStack(alignment: .topLeading, content: content) }
}

/// Glance's section switch: the new page crossfades in with a small rise and scale, and the old one fades out fast
/// (0.08 s) over it. A slower fade drew its title (e.g. Music's "Nothing playing") on top of the Calendar's
/// add-event field. The leaving page takes no clicks.
struct PageSwitcher<Key: Hashable, Page: View>: View {
    let key: Key
    let reduceMotion: Bool
    @ViewBuilder let page: () -> Page

    /// A page that is on its way out: faded and not hittable.
    private struct Leaving: ViewModifier {
        let leaving: Bool
        func body(content: Content) -> some View {
            content.opacity(leaving ? 0 : 1).allowsHitTesting(!leaving)
        }
    }

    private var transition: AnyTransition {
        .asymmetric(
            insertion: reduceMotion ? .identity : .opacity.combined(with: .offset(y: 8)).combined(with: .scale(scale: 0.985, anchor: .top)),
            removal: reduceMotion ? .identity : AnyTransition.modifier(active: Leaving(leaving: true), identity: Leaving(leaving: false))
                .animation(Motion.pageOut))
    }

    var body: some View {
        PageStack {
            page().id(key).transition(transition)
        }
        .animation(Motion.page(reduceMotion: reduceMotion), value: key)
    }
}

/// Shuffle and repeat speak the modes the player has reported. They do not change playback.
enum PlaybackModeVoice {
    @MainActor static var speakModes: () -> Void = {}
}

/// Lyrics speak whether they are on screen and whether the playhead is being dragged. They do not seek.
enum LyricShowVoice {
    @MainActor static var speakLyrics: () -> Void = {}
}

/// Track progress speaks whether it is playing and how far through. The title stays unspoken.
enum TrackPlaceVoice {
    @MainActor static var speakPlace: () -> Void = {}
}

/// The shuffle and repeat buttons speak whether each is missing, ready, or waiting to be read.
/// They do not shuffle or repeat.
enum ModeButtonVoice {
    @MainActor static var speakModes: () -> Void = {}
}

struct MusicControls: View {
    let topBar: TopBarModel
    var size: CGFloat = 13

    var body: some View {
        let modes = topBar.musicModes
        // A control the shown source cannot honour is not drawn; the rest keep their place and the row stays centred.
        let shown = NowPlayingDisplay.visibleControls(for: topBar.nowPlaying)
        // Until the player has answered, a mode control is drawn subdued; it still takes a press.
        let known = Theme.cloudPrimary
        let unknown = Theme.cloudSecondary.opacity(ToggleOnLook.grayedOpacity)
        let isPlaying = topBar.nowPlaying?.isPlaying == true
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            if shown.contains(.shuffle) {
                GlyphButton(symbol: "shuffle", size: size, tint: modes.shuffle == nil ? unknown : known, label: "Shuffle",
                            active: modes.shuffle == true, value: MusicModeRules.spokenShuffle(modes.shuffle),
                            identifier: "music.shuffle") { topBar.musicCommand(.toggleShuffle) }
            }
            if shown.contains(.previous) {
                GlyphButton(symbol: "backward.fill", size: size, label: "Previous",
                            identifier: "music.previous") { topBar.musicCommand(.previous) }
            }
            if shown.contains(.playPause) {
                GlyphButton(symbol: isPlaying ? "pause.fill" : "play.fill", size: size + 3,
                            label: isPlaying ? "Pause" : "Play",
                            identifier: "music.playPause",
                            steadySymbol: true) {
                    topBar.musicCommand(.playPause)
                }
            }
            if shown.contains(.next) {
                GlyphButton(symbol: "forward.fill", size: size, label: "Next",
                            identifier: "music.next") { topBar.musicCommand(.next) }
            }
            if shown.contains(.repeatMode) {
                GlyphButton(symbol: modes.repeatMode == .one ? "repeat.1" : "repeat", size: size,
                            tint: modes.repeatMode == nil ? unknown : known, label: "Repeat",
                            active: modes.repeatMode.map { $0 != .off } ?? false, value: MusicModeRules.spokenRepeat(modes.repeatMode),
                            identifier: "music.repeat") { topBar.musicCommand(.cycleRepeat) }
            }
            Spacer(minLength: 0)
        }
    }
}

@MainActor
final class LyricsToggle: ObservableObject {
    enum Panel: Equatable {
        case track
        case lyrics
        case earbuds
        case outputs
        case queue
    }

    /// Snapshots draw the page with the lyrics already showing.
    static var snapshotShow = false
    /// Whether the Music page is showing lyrics right now. The page writes this; voice only reads it.
    static var liveShow = false
    static func remember(_ showing: Bool) { liveShow = showing }
    @Published var panel: Panel = (TopBarStyle.isSnapshot && LyricsToggle.snapshotShow) ? .lyrics : .track

    var show: Bool {
        get { panel == .lyrics }
        set { panel = newValue ? .lyrics : .track }
    }

    func toggle(_ target: Panel) {
        panel = (panel == target) ? .track : target
    }
}

/// The music progress line speaks whether it is up and whether you can drag it.
/// It does not seek or skip.
enum MusicScrubVoice {
    @MainActor static var speakScrub: () -> Void = {}
}

struct MusicPage: View {
    let topBar: TopBarModel
    /// The SwiftUI @State macro is unavailable to this toolchain, so the toggle lives in an ObservableObject.
    @StateObject private var lyricsToggle = LyricsToggle()
    @ObservedObject private var soundDesk = SoundDeskModel.shared
    private var outputList: OutputListController { OutputListController.shared }
    private var listeningMode: ListeningModeController { ListeningModeController.shared }
    private var queueController: NotchQueueController { NotchQueueController.shared }
    private static let buttonGap: CGFloat = 8
    /// Output, Sound, Lyrics and Open: four 30 pt buttons and the gaps between them.
    private static let trailingWidth: CGFloat = 4 * 30 + 3 * buttonGap

    private var canShowEarbudsPanel: Bool {
        topBar.earbudsStatus != nil || SettingsStore.shared.bool(EarbudsSwitchForwarder.modeID)
    }

    var body: some View {
        let scrub = ScrubState.shared
        let shown = NowPlayingDisplay.visibleControls(for: topBar.nowPlaying)
        // Lyrics a source cannot give are not shown, even if the toggle was on for the last one.
        let showLyrics = lyricsToggle.panel == .lyrics && shown.contains(.lyrics)
        let showEarbuds = lyricsToggle.panel == .earbuds && canShowEarbudsPanel
        let showOutputs = lyricsToggle.panel == .outputs
        let showQueue = lyricsToggle.panel == .queue
        let _ = LyricsToggle.remember(showLyrics)
        HStack(spacing: 14) {
            AlbumTile(playing: topBar.nowPlaying, size: 132, muted: topBar.outputMuted)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        if let playing = topBar.nowPlaying {
                            Text(NowPlayingDisplay.sourceLine(playing.source))
                                .font(TopBarStyle.label(10, .semibold)).foregroundStyle(Theme.cloudQuiet)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        Spacer(minLength: 4)
                        if let earbuds = topBar.earbudsStatus {
                            Button {
                                togglePanel(.earbuds)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "headphones")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Theme.leaf)
                                    if let levels = earbuds.compactLevels {
                                        Text(verbatim: "\(earbuds.displayName) · \(levels)")
                                            .font(TopBarStyle.label(10, .semibold).monospacedDigit())
                                            .foregroundStyle(Theme.cloudSecondary)
                                            .lineLimit(1)
                                    } else {
                                        Text(verbatim: earbuds.displayName)
                                            .font(TopBarStyle.label(10, .semibold))
                                            .foregroundStyle(Theme.cloudSecondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(earbuds.accessibilityLabel)
                            .accessibilityIdentifier("music.earbudsChip")
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        if showOutputs {
                            musicOutputsBlock
                        } else if showEarbuds {
                            musicEarbudsBlock
                        } else if showQueue {
                            musicQueueBlock
                        } else if showLyrics {
                            Text([topBar.nowPlaying?.title, topBar.nowPlaying?.artist].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " \u{00B7} "))
                                .font(TopBarStyle.label(12, .semibold)).foregroundStyle(Theme.cloudSecondary).lineLimit(1)
                            LyricsView(playing: topBar.nowPlaying, rows: 3, rowHeight: 24, fontSize: 14)
                        } else {
                            Text(topBar.nowPlaying?.title ?? "Nothing playing")
                                .font(TopBarStyle.label(17, .bold)).foregroundStyle(Theme.cloudPrimary).lineLimit(2)
                            Text([topBar.nowPlaying?.artist, topBar.nowPlaying?.album].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " \u{00B7} "))
                                .font(TopBarStyle.label(12)).foregroundStyle(Theme.cloudSecondary).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
                if let playing = topBar.nowPlaying {
                    let tint = ArtworkStore.shared.tint(for: playing, saturation: 0.55, brightness: 1)
                    TickingView(interval: 1) { context in
                        let elapsed = scrub.fraction.map { $0 * playing.duration } ?? playing.elapsed(at: context.date)
                        VStack(spacing: 2) {
                            ProgressLine(fraction: MusicSeek.fraction(elapsed: playing.elapsed(at: context.date), duration: playing.duration),
                                         tint: tint,
                                         onSeek: shown.contains(.scrub) ? { fraction in
                                             if let seconds = MusicSeek.seconds(fraction: fraction, duration: playing.duration) { topBar.seek(seconds) }
                                         } : nil)
                            HStack {
                                Text(FocusTimer.format(elapsed))
                                Spacer()
                                Text(FocusTimer.format(playing.duration))
                            }
                            .font(TopBarStyle.label(10).monospacedDigit()).foregroundStyle(Theme.cloudQuiet)
                        }
                    }
                }
                HStack(spacing: 0) {
                    MusicControls(topBar: topBar, size: 16)
                    HStack(spacing: Self.buttonGap) {
                        OutputDeviceMenu(topBar: topBar, active: showOutputs) {
                            togglePanel(.outputs)
                        }
                        SoundDeskToggle(model: soundDesk)
                        if canShowEarbudsPanel {
                            GlyphButton(symbol: "headphones", size: 12, tint: Theme.cloudSecondary, label: "Earbuds",
                                        active: showEarbuds, value: ToggleOnLook.spoken(showEarbuds),
                                        identifier: "music.earbuds") {
                                togglePanel(.earbuds)
                            }
                        }
                        if !TopBarStyle.isSnapshot {
                            GlyphButton(symbol: "list.bullet", size: 12, tint: Theme.cloudSecondary, label: "Up Next Queue",
                                        active: showQueue, value: ToggleOnLook.spoken(showQueue),
                                        identifier: "music.queue") {
                                togglePanel(.queue)
                            }
                        }
                        if shown.contains(.lyrics) {
                            GlyphButton(symbol: "quote.bubble", size: 12, tint: Theme.cloudSecondary, label: "Lyrics",
                                        active: showLyrics, value: ToggleOnLook.spoken(showLyrics),
                                        identifier: "music.lyrics") {
                                togglePanel(.lyrics)
                            }
                        }
                        GlyphButton(symbol: "arrow.up.forward.app", size: 12, tint: Theme.cloudSecondary,
                                    label: NowPlayingDisplay.openLabel(for: topBar.commandTarget),
                                    identifier: "music.openPlayer") { topBar.musicCommand(.open) }
                    }
                    // The trailing buttons keep the width of the full set, so the transport stays where it is when
                    // the Lyrics button is not drawn.
                    .frame(minWidth: Self.trailingWidth, alignment: .trailing)
                }
                if soundDesk.notch.visible {
                    ScrollView {
                        SoundDeskRows(model: soundDesk)
                    }
                    .frame(maxHeight: 96)
                }
            }
        }
        .padding(.vertical, 6)
        .onAppear {
            topBar.musicPageVisible = true
            LyricsToggle.liveShow = lyricsToggle.show && NowPlayingDisplay.visibleControls(for: topBar.nowPlaying).contains(.lyrics)
            soundDesk.resume()
        }
        .onDisappear {
            topBar.musicPageVisible = false
            LyricsToggle.liveShow = false
            if lyricsToggle.panel == .earbuds { listeningMode.panelClosed() }
            if outputList.isOpen { outputList.close() }
            if lyricsToggle.panel == .earbuds || lyricsToggle.panel == .outputs || lyricsToggle.panel == .queue {
                lyricsToggle.panel = .track
            }
            soundDesk.rest()
        }
    }

    private func togglePanel(_ target: LyricsToggle.Panel) {
        let wasEarbuds = lyricsToggle.panel == .earbuds
        let wasOutputs = lyricsToggle.panel == .outputs
        withAnimation(TopBarStyle.pageSpring) {
            lyricsToggle.toggle(target)
        }
        let isEarbuds = lyricsToggle.panel == .earbuds
        let isOutputs = lyricsToggle.panel == .outputs
        let isQueue = lyricsToggle.panel == .queue
        if wasEarbuds && !isEarbuds { listeningMode.panelClosed() }
        if !wasEarbuds && isEarbuds { listeningMode.panelOpened() }
        if wasOutputs && !isOutputs { outputList.close() }
        if !wasOutputs && isOutputs {
            if !outputList.isOpen { outputList.toggle() }
        }
        if isQueue {
            queueController.refresh(for: topBar.nowPlaying)
        }
    }

    @ViewBuilder
    private var musicQueueBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Up Next")
                    .font(TopBarStyle.label(11, .semibold))
                    .foregroundStyle(Theme.cloudSecondary)
                Spacer()
                Button("Refresh") { queueController.refresh(for: topBar.nowPlaying) }
                    .buttonStyle(.plain)
                    .font(TopBarStyle.label(9.5, .semibold))
                    .foregroundStyle(Theme.accent)
            }
            if queueController.isLoading {
                Text("Loading queue…")
                    .font(TopBarStyle.label(11))
                    .foregroundStyle(Theme.cloudQuiet)
            } else if queueController.tracks.isEmpty {
                Text(queueController.statusNote ?? "No upcoming tracks.")
                    .font(TopBarStyle.label(10.5))
                    .foregroundStyle(Theme.cloudQuiet)
                    .lineLimit(2)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(queueController.tracks) { track in
                            Button {
                                queueController.playTrack(track, topBar: topBar)
                            } label: {
                                HStack(spacing: 6) {
                                    Text(track.title)
                                        .font(TopBarStyle.label(11, .medium))
                                        .foregroundStyle(Theme.cloudPrimary)
                                        .lineLimit(1)
                                    if !track.artist.isEmpty {
                                        Text(track.artist)
                                            .font(TopBarStyle.label(10))
                                            .foregroundStyle(Theme.cloudQuiet)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    if track.durationSeconds > 0 {
                                        Text(FocusTimer.format(track.durationSeconds))
                                            .font(TopBarStyle.label(9.5).monospacedDigit())
                                            .foregroundStyle(Theme.cloudQuiet)
                                    }
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.05)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 82)
            }
        }
    }

    @ViewBuilder
    private var musicOutputsBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Audio output")
                .font(TopBarStyle.label(11, .semibold))
                .foregroundStyle(Theme.cloudSecondary)
            if let failure = outputList.failureSentence {
                Text(verbatim: failure)
                    .font(TopBarStyle.label(10, .medium))
                    .foregroundStyle(Theme.ember)
                    .lineLimit(1)
            }
            if outputList.rows.isEmpty {
                Text("Reading audio outputs…")
                    .font(TopBarStyle.label(11))
                    .foregroundStyle(Theme.cloudQuiet)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(outputList.rows, id: \.route.id) { row in
                            Button {
                                outputList.pick(uid: row.route.uid)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: row.symbol)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(row.status == .current ? Theme.leaf : Theme.cloudSecondary)
                                        .frame(width: 14)
                                    Text(verbatim: row.route.name)
                                        .font(TopBarStyle.label(11.5, row.status == .current ? .semibold : .medium))
                                        .foregroundStyle(Theme.cloudPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if !row.status.symbol.isEmpty {
                                        Image(systemName: row.status.symbol)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(row.status == .current ? Theme.leaf : Theme.cloudQuiet)
                                    }
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(row.status == .current ? 0.12 : 0.05)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(row.route.name)\(row.status.word.isEmpty ? "" : ", \(row.status.word)")")
                        }
                    }
                }
                .frame(maxHeight: 68)
            }
        }
    }

    @ViewBuilder
    private var musicEarbudsBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let earbuds = topBar.earbudsStatus {
                HStack(spacing: 6) {
                    Image(systemName: "headphones")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.leaf)
                    Text(verbatim: earbuds.displayName)
                        .font(TopBarStyle.label(12.5, .semibold))
                        .foregroundStyle(Theme.cloudPrimary)
                        .lineLimit(1)
                    if let levels = earbuds.compactLevels {
                        Text(verbatim: levels)
                            .font(TopBarStyle.label(11, .medium).monospacedDigit())
                            .foregroundStyle(Theme.cloudSecondary)
                    }
                }
            } else {
                Text("Earbuds")
                    .font(TopBarStyle.label(12, .semibold))
                    .foregroundStyle(Theme.cloudSecondary)
            }
            if case .shown(_, _, let current, let choices, let pending) = listeningMode.status {
                HStack(spacing: 6) {
                    ForEach(choices, id: \.mode) { choice in
                        let selected = current == choice.mode
                        let busy = pending == choice.mode
                        Button {
                            listeningMode.choose(choice.mode)
                        } label: {
                            Text(Self.listeningModeLabel(choice.mode))
                                .font(TopBarStyle.label(10.5, .semibold))
                                .foregroundStyle(selected ? .black : Theme.cloudPrimary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(selected ? Color.white : Color.white.opacity(busy ? 0.22 : 0.10))
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(choice.offer == .refused || pending != nil)
                        .opacity(choice.offer == .refused ? 0.45 : 1)
                        .accessibilityLabel("\(Self.listeningModeLabel(choice.mode))\(selected ? ", selected" : "")")
                    }
                    if current == .adaptive {
                        Text("Adaptive")
                            .font(TopBarStyle.label(10.5, .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.white))
                            .accessibilityLabel("Adaptive, selected")
                    }
                }
            } else if SettingsStore.shared.bool(EarbudsSwitchForwarder.modeID) {
                Text("Listening mode unavailable on current output.")
                    .font(TopBarStyle.label(10.5))
                    .foregroundStyle(Theme.cloudQuiet)
                    .lineLimit(1)
            }
        }
    }

    private static func listeningModeLabel(_ mode: ListeningMode) -> String {
        switch mode {
        case .off: "Off"
        case .noiseCancelling: "Noise cancelling"
        case .transparency: "Transparency"
        case .adaptive: "Adaptive"
        }
    }

    private func sayTrack() {
        if let playing = topBar.nowPlaying {
            topBar.speakNowPlaying(playing.title, playing.artist, playing.isPlaying)
        } else {
            topBar.speakNothingPlaying()
        }
    }
}

/// Where the sound goes: opens the inline non-blocking output list when provided,
/// or falls back to the classic system output menu.
struct OutputDeviceMenu: View {
    let topBar: TopBarModel
    var active: Bool = false
    var onToggleInline: (() -> Void)? = nil

    var body: some View {
        Button {
            if let onToggleInline {
                onToggleInline()
            } else {
                topBar.chooseOutputDevice()
            }
        } label: {
            Image(systemName: "hifispeaker.and.homepod.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? Theme.cloudPrimary : Theme.cloudSecondary)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help("Output device")
        .accessibilityLabel("Choose the output device")
        .accessibilityIdentifier("music.output")
    }
}

/// The calendar page speaks whether the picked day is today and whether an event is open. It does not add an event.
enum CalendarPageVoice {
    @MainActor static var speakPage: () -> Void = {}
}

/// The calendar grid speaks the month on screen and whether a quick add is typed. The words stay unspoken.
enum CalendarGridVoice {
    @MainActor static var speakGrid: () -> Void = {}
}

/// The calendar add line speaks whether it is typed and what kind of note is beside it.
/// The words stay unspoken. Nothing is added.
enum CalendarAddVoice {
    @MainActor static var speakNote: () -> Void = {}
}

/// The add event button speaks Add, and Open Settings or the month arrows. Nothing is added.
enum EventButtonVoice {
    @MainActor static var speakEvent: () -> Void = {}
}

/// The picked day speaks how many events are showing and how many are all day. Nothing is added.
enum DayEventsVoice {
    @MainActor static var speakDay: () -> Void = {}
}

/// Hear the agenda on the calendar page. Hidden while a snapshot is being drawn.
private struct HearAgendaButton: View {
    let topBar: TopBarModel

    var body: some View {
        if !TopBarStyle.isSnapshot {
            GlyphButton(symbol: "speaker.wave.2", size: 11, tint: Theme.cloudSecondary,
                        label: "Hear the agenda", identifier: "calendar.hearAgenda") {
                guard !TopBarStyle.isSnapshot else { return }
                topBar.speakAgenda()
            }
            .accessibilityHint("Speaks what is still coming up. Nothing is added.")
        }
    }
}

struct CalendarPage: View {
    let topBar: TopBarModel

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                QuickAddEventBar(topBar: topBar)
                    .frame(maxWidth: .infinity)
                HearAgendaButton(topBar: topBar)
            }
            if topBar.calendarAccess == .denied {
                AccessPrompt(symbol: "calendar", title: "See and add events",
                             detail: "Calendar access is off. Turn it on in System Settings, Privacy & Security, Calendars.",
                             button: "Open Settings") { topBar.openPermissions() }
            } else {
                HStack(spacing: 8) {
                    Tile(padding: 8) { CalendarMonthGrid(topBar: topBar) }
                        .frame(width: 262)
                    Tile(padding: 8) { CalendarDayList(topBar: topBar) }
                    Tile(padding: 8) { CalendarSidePanel(topBar: topBar) }
                        .frame(width: 232)
                }
            }
        }
        .onAppear { if !TopBarStyle.isSnapshot { topBar.refreshCalendarMonth() } }
    }
}

/// "Lunch with Ana tomorrow at 1 pm": one field, Return adds it. The first add asks for Calendar access.
private struct QuickAddEventBar: View {
    let topBar: TopBarModel

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle.fill").font(.system(size: 14)).foregroundStyle(Theme.glow).accessibilityHidden(true)
            if TopBarStyle.isSnapshot {
                Text(topBar.quickAddText.isEmpty ? "Add an event: lunch with Ana tomorrow at 1 pm" : topBar.quickAddText)
                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.white.opacity(topBar.quickAddText.isEmpty ? 0.4 : 1))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                NotchTextField(text: Binding(get: { topBar.quickAddText }, set: { topBar.quickAddText = $0 }),
                               placeholder: "Add an event: lunch with Ana tomorrow at 1 pm", onSubmit: submit)
                    .accessibilityLabel("Add an event")
            }
            if let note = topBar.quickAddNote {
                Text(note).font(.system(size: 10.5)).foregroundStyle(Theme.cloudSecondary).lineLimit(1).truncationMode(.tail).frame(maxWidth: 300, alignment: .trailing)
            }
            Button(action: submit) {
                Text("Add").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.black)
                    .padding(.horizontal, 12).frame(height: 22).background(Capsule().fill(Color.white))
            }
            .buttonStyle(PressableStyle())
            .disabled(topBar.quickAddText.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityLabel("Add event")
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(Capsule().fill(Color.white.opacity(0.07)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func submit() {
        let text = topBar.quickAddText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        Task { @MainActor in
            let problem = await topBar.addEvent(from: text)
            if let problem {
                topBar.speakQuickAdd(.problem(problem))
            } else if let parsed = CalendarQuickAdd.parse(text) {
                topBar.speakQuickAdd(.added(parsed))
            }
        }
    }
}

/// A month: arrows, the title, weekday initials, days with a dot under the busy ones; a click picks the day.
private struct CalendarMonthGrid: View {
    let topBar: TopBarModel

    var body: some View {
        let calendar = ZeusDates.calendar()
        let weeks = CalendarGrid.weeks(month: topBar.calendarMonth, calendar: calendar)
        let month = calendar.component(.month, from: topBar.calendarMonth)
        let today = Date()
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Text(ZeusDates.string(topBar.calendarMonth, template: "MMMMy")).font(TopBarStyle.label(12, .bold)).foregroundStyle(Theme.cloudPrimary)
                Spacer()
                navButton("chevron.left", "Previous month") { topBar.showMonth(offset: -1) }
                Button { topBar.goToToday() } label: {
                    Text("Today").font(TopBarStyle.label(10, .semibold)).foregroundStyle(Theme.cloudSecondary)
                        .padding(.horizontal, 7).frame(height: 20).background(Capsule().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(PressableStyle())
                navButton("chevron.right", "Next month") { topBar.showMonth(offset: 1) }
            }
            HStack(spacing: 0) {
                ForEach(Array(CalendarGrid.weekdayInitials(calendar: calendar).enumerated()), id: \.offset) { _, initial in
                    Text(initial).font(TopBarStyle.label(9, .semibold)).foregroundStyle(Theme.cloudQuiet).frame(maxWidth: .infinity)
                }
            }
            ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { day in dayCell(day, month: month, today: today, calendar: calendar) }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func navButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.cloudSecondary)
                .frame(width: 22, height: 20).background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    private func dayCell(_ day: Date, month: Int, today: Date, calendar: Calendar) -> some View {
        let inMonth = calendar.component(.month, from: day) == month
        let isToday = calendar.isDate(day, inSameDayAs: today)
        let picked = calendar.isDate(day, inSameDayAs: topBar.calendarDay)
        let colors = topBar.events(on: day).prefix(3).map { Color(hex: $0.colorHex) }
        return Button { topBar.pickDay(day) } label: {
            VStack(spacing: 1) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.system(size: 11, weight: isToday || picked ? .bold : .regular).monospacedDigit())
                    .foregroundStyle(isToday ? Color.black : (inMonth ? Theme.cloudPrimary : Theme.cloudQuiet.opacity(0.5)))
                    .frame(width: 22, height: 20)
                    .background { if isToday { Circle().fill(Color.white) } else if picked { Circle().strokeBorder(Theme.glow, lineWidth: 1.5) } }
                HStack(spacing: 1.5) {
                    ForEach(Array(colors.enumerated()), id: \.offset) { _, color in Circle().fill(color).frame(width: 3, height: 3) }
                }
                .frame(height: 3)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.formatted(ZeusDates.style.weekday(.wide).day().month(.wide)))
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// Join on the day's events speaks whether a row says Join, and whether the selected row is one of them.
/// Titles and links stay unspoken. Nothing is joined or opened.
enum CalendarJoinVoice {
    @MainActor static var speakJoin: () -> Void = {}
}

/// The picked day's events; a click opens one in the panel on the right.
private struct CalendarDayList: View {
    let topBar: TopBarModel

    var body: some View {
        let events = topBar.events(on: topBar.calendarDay)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(topBar.calendarDay.formatted(ZeusDates.style.weekday(.wide).day().month(.wide)))
                    .font(TopBarStyle.label(12, .semibold)).foregroundStyle(Theme.cloudPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            if events.isEmpty {
                if topBar.calendarAccess == .granted {
                    Text("Nothing on this day")
                        .font(TopBarStyle.label(11)).foregroundStyle(Theme.cloudQuiet)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(topBar.calendarAccess == .denied
                             ? "Calendar access is off in System Settings."
                             : "Allow Calendar to see your events here.")
                            .font(TopBarStyle.label(11)).foregroundStyle(Theme.cloudQuiet)
                        Button {
                            if topBar.calendarAccess == .denied {
                                topBar.openPermissions()
                            } else {
                                topBar.requestCalendarAccess()
                            }
                        } label: {
                            Text(topBar.calendarAccess == .denied ? "Open Permissions" : "Allow Calendar")
                                .font(TopBarStyle.label(10.5, .semibold))
                                .foregroundStyle(Theme.storm)
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(Capsule().fill(Color.white))
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityIdentifier("calendar.allowAccess")
                    }
                }
            }
            PageScroll(.vertical) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(events) { event in
                        Button { topBar.calendarDetailID = event.id } label: {
                            EventRow(event: event, openURL: { _ in topBar.join(event) }, selected: topBar.calendarDetailID == event.id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows the details.")
                        .accessibilityAddTraits(topBar.calendarDetailID == event.id ? .isSelected : [])
                    }
                }
            }
        }
    }
}

/// The calendar side speaks the open event's span and join, or the reminder list beside the day.
/// It does not open an event, join it, or speak a title.
enum CalendarSideVoice {
    @MainActor static var speakSide: () -> Void = {}
}

/// Close and Join, or Allow Reminders, speak what the calendar side buttons say.
/// Nothing is closed, joined, or requested.
enum SideButtonVoice {
    @MainActor static var speakSide: () -> Void = {}
}

/// The same access check the side list uses. Reading it does not ask for Reminders.
enum CalendarSideRead {
    @MainActor static func allowed() -> Bool {
        TopBarStyle.isSnapshot || EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }
}

/// Details of the picked event, or the open reminders when none is picked.
private struct CalendarSidePanel: View {
    let topBar: TopBarModel

    var body: some View {
        if let id = topBar.calendarDetailID, let event = topBar.calendarEvents.first(where: { $0.id == id }) ?? topBar.events.first(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Capsule().fill(Color(hex: event.colorHex)).frame(width: 3, height: 16)
                    Text(event.title).font(TopBarStyle.label(13, .bold)).foregroundStyle(Theme.cloudPrimary).lineLimit(2)
                    Spacer(minLength: 0)
                }
                Text(event.isAllDay ? "All day, \(event.start.formatted(ZeusDates.style.weekday(.abbreviated).day().month(.abbreviated)))"
                     : "\(event.start.formatted(ZeusDates.style.weekday(.abbreviated).day().month(.abbreviated).hour().minute())) - \(event.end.formatted(ZeusDates.style.hour().minute()))")
                    .font(TopBarStyle.label(10.5).monospacedDigit()).foregroundStyle(Theme.cloudSecondary)
                if let name = event.calendarName { detail("calendar", name) }
                if let location = event.location, !location.isEmpty { detail("mappin.and.ellipse", location) }
                if let notes = event.notes, !notes.isEmpty { detail("note.text", notes) }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if event.meetingURL != nil {
                        NotchActionButton(title: "Join", tint: Theme.leaf) { topBar.join(event) }
                    }
                    NotchActionButton(title: "Close", tint: Theme.cloudSecondary, filled: false) { topBar.calendarDetailID = nil }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("REMINDERS").font(TopBarStyle.label(9.5, .bold)).foregroundStyle(Theme.ember)
                    Spacer(minLength: 0)
                }
                let remindersAllowed = CalendarSideRead.allowed()
                if !remindersAllowed {
                    Text("Allow Reminders to see them here.").font(TopBarStyle.label(11)).foregroundStyle(Theme.cloudQuiet)
                    NotchActionButton(title: "Allow Reminders", tint: Theme.bolt) { topBar.openPermissions() }
                } else if topBar.openReminders.isEmpty {
                    Text("All done").font(TopBarStyle.label(11)).foregroundStyle(Theme.cloudQuiet)
                }
                ForEach(remindersAllowed ? Array(topBar.openReminders.prefix(CalendarSideAsk.shown)) : []) { reminder in
                    HStack(spacing: 6) {
                        Circle().strokeBorder(Theme.cloudSecondary, lineWidth: 1.2).frame(width: 11, height: 11)
                        Text(reminder.title).font(TopBarStyle.label(11)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func detail(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Image(systemName: symbol).font(.system(size: 9.5)).foregroundStyle(Theme.cloudQuiet).frame(width: 12)
            Text(text).font(TopBarStyle.label(10.5)).foregroundStyle(Theme.cloudSecondary).lineLimit(2)
        }
    }
}

private struct EventRow: View {
    let event: TopBarModel.CalendarItem
    let openURL: (URL) -> Void
    var selected = false

    var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(Color(hex: event.colorHex)).frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(TopBarStyle.label(11.5, .semibold)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
                Text(event.isAllDay ? "All day" : "\(event.start.formatted(ZeusDates.style.hour().minute())) - \(event.end.formatted(ZeusDates.style.hour().minute()))")
                    .font(TopBarStyle.label(10).monospacedDigit()).foregroundStyle(Theme.cloudQuiet).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let url = event.meetingURL {
                Button("Join") { openURL(url) }
                    .buttonStyle(PressableStyle())
                    .font(TopBarStyle.label(11, .bold))
                    .foregroundStyle(Theme.storm)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Theme.leaf))
                    .accessibilityLabel("Join \(event.title)")
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Color.white.opacity(0.08) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(selected ? 0.28 : 0), lineWidth: 1))
        .contentShape(Rectangle())
    }
}

/// Place, feels-like, humidity, and wind as their own chips. One row when they fit, two when they do not.
private struct WeatherFactBand: View {
    let facts: [WeatherAgendaBarLayout.Fact]

    var body: some View {
        if facts.isEmpty {
            EmptyView()
        } else if facts.count <= 2 {
            factLine(facts)
        } else {
            ViewThatFits(in: .horizontal) {
                factLine(facts)
                VStack(alignment: .leading, spacing: 6) {
                    let first = WeatherAgendaBarLayout.split(facts.count)
                    factLine(Array(facts.prefix(first)))
                    factLine(Array(facts.dropFirst(first)))
                }
            }
        }
    }

    private func factLine(_ facts: [WeatherAgendaBarLayout.Fact]) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                VStack(alignment: .leading, spacing: 1) {
                    Text(fact.label).font(TopBarStyle.label(9, .semibold)).foregroundStyle(Theme.cloudQuiet)
                    Text(fact.value)
                        .font(TopBarStyle.label(12, .semibold).monospacedDigit())
                        .foregroundStyle(Theme.cloudPrimary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(TopBarStyle.tile, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(fact.spoken)
            }
        }
    }
}

/// The weather page speaks whether the forecast is ready and whether the rain banner is showing. It does not fetch.
enum WeatherPageVoice {
    @MainActor static var speakPage: () -> Void = {}
}

/// The humidity and wind speak the numbers on the forecast. They do not fetch the weather.
enum WeatherAirVoice {
    @MainActor static var speakAir: () -> Void = {}
}

/// The hour strip speaks how many forecast hours there are and whether eight fit. It does not fetch.
enum HourStripVoice {
    @MainActor static var speakStrip: () -> Void = {}
}

struct WeatherPage: View {
    let topBar: TopBarModel

    var body: some View {
        Group {
            if let weather = topBar.weather {
                VStack(alignment: .leading, spacing: 8) {
                    let band = WeatherAgendaBarLayout.facts(
                        place: topBar.weatherPlace,
                        feels: topBar.temperature(weather.apparent),
                        humidity: weather.humidity,
                        windKilometersPerHour: weather.wind)
                    HStack(alignment: .center, spacing: 14) {
                        Image(systemName: weather.symbol).symbolRenderingMode(.multicolor).font(.system(size: 40))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(topBar.temperature(weather.temperature))  \(weather.phrase)")
                                .font(TopBarStyle.label(18, .bold).monospacedDigit()).foregroundStyle(Theme.cloudPrimary)
                                .accessibilityLabel(forecastSpoken(weather))
                            if let range = WeatherAgendaBarLayout.rangeLine(
                                high: topBar.temperature(weather.high), low: topBar.temperature(weather.low)) {
                                Text(range)
                                    .font(TopBarStyle.label(11).monospacedDigit()).foregroundStyle(Theme.cloudSecondary)
                            }
                        }
                        Spacer()
                        hearForecast
                        GlyphButton(symbol: "arrow.clockwise", size: 11, tint: Theme.cloudSecondary, label: "Refresh weather") { topBar.refreshWeather() }
                    }
                    if !band.isEmpty {
                        WeatherFactBand(facts: band)
                    }
                    if let rain = weather.rainSoon() {
                        Label("Rain likely around \(rain.time.formatted(ZeusDates.style.hour()))", systemImage: "umbrella.fill")
                            .font(TopBarStyle.label(11, .semibold).monospacedDigit()).foregroundStyle(Theme.sky)
                    }
                    HStack(spacing: 6) {
                        ForEach(Array(weather.hours.prefix(HourStripAsk.shown).enumerated()), id: \.offset) { _, hour in
                            let hourOfDay = ZeusDates.calendar().component(.hour, from: hour.time)
                            VStack(spacing: 4) {
                                Text(hour.time.formatted(ZeusDates.style.hour())).font(TopBarStyle.label(9.5).monospacedDigit()).foregroundStyle(Theme.cloudQuiet)
                                Image(systemName: WeatherAgendaBarLayout.hourSymbol(sky: hour.sky, hour: hourOfDay))
                                    .symbolRenderingMode(.multicolor).font(.system(size: 15))
                                    .accessibilityHidden(true)
                                Text(topBar.temperature(hour.temperature)).font(TopBarStyle.label(11, .semibold).monospacedDigit()).foregroundStyle(Theme.cloudPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(TopBarStyle.tile, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                    }
                }
            } else {
                ZStack(alignment: .topTrailing) {
                    VStack(spacing: 8) {
                        if topBar.weatherCity.trimmingCharacters(in: .whitespaces).isEmpty, !TimeZone.current.identifier.contains("/") {
                            AccessPrompt(symbol: "cloud.sun.fill", title: "Weather", detail: "Type your city in Settings to see the weather.",
                                         button: "Open Settings") { topBar.openSettings() }
                        } else {
                            AccessPrompt(symbol: "cloud.sun.fill", title: "Weather", detail: topBar.weatherError ?? "Loading the forecast for your city…",
                                         button: "Try again") { topBar.refreshWeather() }
                        }
                    }
                    hearForecast
                        .padding(.top, 6)
                        .padding(.trailing, 6)
                }
            }
        }
        .onAppear {
            if topBar.weather == nil && !TopBarStyle.isSnapshot {
                topBar.refreshWeather()
            }
        }
    }

    /// Speaks the forecast already on this page. Hidden in snapshots so a still image does not grow a control.
    @ViewBuilder private var hearForecast: some View {
        if !TopBarStyle.isSnapshot {
            GlyphButton(symbol: "speaker.wave.2", size: 11, tint: Theme.cloudSecondary,
                        label: "Hear the forecast", identifier: "weather.hear") { sayForecast() }
                .accessibilityHint("Speaks the forecast already loaded on this page. Nothing is fetched.")
        }
    }

    private func forecastSpoken(_ weather: WeatherSnapshot) -> String {
        guard let degrees = DailyPagePickup.degrees(celsius: weather.temperature, useCelsius: topBar.useCelsius) else {
            return WeatherAsk.notReady
        }
        return DailyPagePickup.weather(degrees: degrees, phrase: weather.phrase, place: topBar.weatherPlace, ready: true)
    }

    private func sayForecast() {
        guard !TopBarStyle.isSnapshot else { return }
        guard let weather = topBar.weather,
              let degrees = DailyPagePickup.degrees(celsius: weather.temperature, useCelsius: topBar.useCelsius) else {
            topBar.speakWeatherNotReady()
            return
        }
        topBar.speakWeather(degrees, weather.phrase, topBar.weatherPlace)
    }
}

/// The Clipboard page's search text (kept here: this toolchain has no @State).
@MainActor
@Observable
final class ClipboardSearchState {
    static let shared = ClipboardSearchState()
    var query = ""
}

/// The clipboard chips speak which kind is showing and how many clips are pinned. They do not copy or clear.
enum ClipboardFilterVoice {
    @MainActor static var speakFilter: () -> Void = {}
}

/// The clipboard search speaks whether a search is typed and whether it narrows the list. The words stay unspoken.
enum ClipSearchVoice {
    @MainActor static var speakSearch: () -> Void = {}
}

/// Clipboard kinds speak how many images and how many links are kept. The words stay unspoken.
enum ClipKindsVoice {
    @MainActor static var speakKinds: () -> Void = {}
}

/// Clipboard text and files speak how many text items and how many files are kept. The words stay unspoken.
enum ClipTextVoice {
    @MainActor static var speakText: () -> Void = {}
}

/// The clipboard page speaks whether it says empty, whether the visible list is narrowed, and whether Clear is on the page.
/// The words on a clip stay unspoken. Nothing is copied or cleared.
enum ClipboardPageVoice {
    @MainActor static var speakPage: () -> Void = {}
}

/// The clipboard pin speaks Pin, Unpin, or both, and whether that button is on the row or in the menu.
/// The words on a clip stay unspoken. Nothing is pinned or removed.
enum ClipboardPinVoice {
    @MainActor static var speakPin: () -> Void = {}
}

struct ClipboardPage: View {
    let topBar: TopBarModel
    @State private var showSnippets = false
    @State private var snippetSearch = ""
    @State private var newTrigger = ""
    @State private var newBody = ""
    @State private var snippetError = ""
    @State private var previewEntry: ClipboardEntry?

    private var filtered: [ClipboardEntry] {
        let found = Set(topBar.clipboard.search(ClipboardSearchState.shared.query).map(\.id))
        return topBar.clipboard.entries.filter { topBar.clipboardFilter.includes($0) && found.contains($0.id) }
    }

    private var filteredSnippets: [SnippetDesk.Snippet] {
        let q = snippetSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return SnippetStore.shared.snippets }
        return SnippetStore.shared.snippets.filter {
            $0.trigger.lowercased().contains(q) || $0.body.lowercased().contains(q)
        }
    }

    private func instantPaste(at index: Int) {
        guard filtered.indices.contains(index) else { return }
        let entry = filtered[index]
        let myPID = ProcessInfo.processInfo.processIdentifier
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        let targetPID = (frontPID > 0 && frontPID != myPID) ? frontPID : MoreMenuTarget.shared.priorPID
        if entry.kind == .text || entry.kind == .link {
            let text = ClipboardAutoClearPolicy.plainText(
                from: entry.text,
                cleanLinks: SettingsStore.shared.bool(ClipboardAutoClearPolicy.cleanLinksSettingID)
            )
            NotchControllerBridge.controller?.dismissExplicitly()
            ScreenUtilitiesController.pasteTextDirect(text, topBar: topBar, targetPID: targetPID)
        } else {
            topBar.suppressClipboardReceipt = true
            ClipboardMedia.copyBack(entry)
            NotchControllerBridge.controller?.dismissExplicitly()
            if AccessibilityGate.trusted {
                if targetPID > 0 && targetPID != myPID {
                    NSRunningApplication(processIdentifier: targetPID)?.activate()
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(70))
                    KeyboardUtilityController.postSyntheticKey(keyCode: 9, flags: .maskCommand)
                }
            } else {
                topBar.show(.copied(entry.preview))
            }
        }
    }

    var body: some View {
        if topBar.clipboard.entries.isEmpty && !showSnippets {
            VStack(spacing: 8) {
                AccessPrompt(symbol: "doc.on.clipboard", title: "Clipboard empty",
                             detail: "Copy anything. Click an item to copy it again. Passwords that password managers mark as concealed are never kept.",
                             button: TopBarStyle.isSnapshot ? nil : "Snippets") {
                    showSnippets = true
                }
            }
        } else {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(TopBarModel.ClipboardFilter.allCases) { item in
                        Button {
                            topBar.clipboardFilter = item
                        } label: {
                            Text(item.rawValue)
                                .font(TopBarStyle.label(11, .semibold))
                                .foregroundStyle(topBar.clipboardFilter == item ? .white : Theme.cloudSecondary)
                                .padding(.horizontal, 10)
                                .frame(height: 26)
                                .background(Capsule().fill(Color.white.opacity(topBar.clipboardFilter == item ? 0.16 : 0.06)))
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityAddTraits(topBar.clipboardFilter == item ? [.isSelected] : [])
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.cloudQuiet)
                        .accessibilityHidden(true)
                    if !TopBarStyle.isSnapshot {
                        NotchTextField(text: Binding(get: { ClipboardSearchState.shared.query }, set: { ClipboardSearchState.shared.query = $0 }),
                                       placeholder: "Search", onSubmit: {})
                            .frame(width: 118, height: 22)
                            .accessibilityLabel("Search the clipboard")
                        GlyphButton(symbol: "text.insert", size: 10, tint: Theme.cloudSecondary, label: "Snippets",
                                    active: showSnippets, value: showSnippets ? "on" : "off") {
                            showSnippets.toggle()
                        }
                        GlyphButton(symbol: "text.viewfinder", size: 10, tint: Theme.cloudSecondary, label: "Capture text (OCR)") {
                            NotchControllerBridge.controller?.dismissExplicitly()
                            ScreenUtilitiesController.shared.startRegionOCR(topBar: topBar)
                        }
                        GlyphButton(symbol: "eyedropper", size: 10, tint: Theme.cloudSecondary, label: "Pick color") {
                            ScreenUtilitiesController.shared.pickColor(topBar: topBar)
                        }
                    }
                    GlyphButton(symbol: "trash", size: 10, tint: Theme.cloudSecondary, label: "Clear clipboard") {
                        topBar.clipboard.clear()
                    }
                }
                if showSnippets && !TopBarStyle.isSnapshot {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            NotchTextField(text: $newTrigger, placeholder: ";trigger", onSubmit: saveSnippet)
                                .frame(width: 96, height: 22)
                                .accessibilityLabel("Snippet trigger")
                            NotchTextField(text: $newBody, placeholder: "Text ({{date}}, {{time}}, {{clipboard}})", onSubmit: saveSnippet)
                                .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22)
                                .accessibilityLabel("Snippet text")
                            Button("Save", action: saveSnippet)
                                .buttonStyle(PressableStyle())
                                .font(TopBarStyle.label(10, .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Theme.accent))
                        }
                        if !snippetError.isEmpty {
                            Text(snippetError)
                                .font(TopBarStyle.label(10))
                                .foregroundStyle(Theme.ember)
                        }
                        if !SnippetStore.shared.snippets.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Theme.cloudQuiet)
                                    .accessibilityHidden(true)
                                NotchTextField(text: $snippetSearch, placeholder: "Filter snippets", onSubmit: {})
                                    .frame(width: 112, height: 20)
                                    .accessibilityLabel("Filter snippets")
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(filteredSnippets) { snippet in
                                            HStack(spacing: 2) {
                                                Button {
                                                    SnippetStore.shared.togglePin(trigger: snippet.trigger)
                                                } label: {
                                                    Image(systemName: snippet.pinned ? "pin.fill" : "pin")
                                                        .font(.system(size: 8.5, weight: .semibold))
                                                        .foregroundStyle(snippet.pinned ? Theme.accent : Theme.cloudQuiet)
                                                        .frame(width: 22, height: 22)
                                                        .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityLabel(snippet.pinned ? "Unpin snippet \(snippet.trigger)" : "Pin snippet \(snippet.trigger)")
                                                Button(snippet.trigger) {
                                                    let expanded = SnippetStore.shared.expand(trigger: snippet.trigger) ?? snippet.body
                                                    let ownPID = ProcessInfo.processInfo.processIdentifier
                                                    let zeusHasFocus = NSApp.keyWindow != nil
                                                        || NSWorkspace.shared.frontmostApplication?.processIdentifier == ownPID
                                                    if zeusHasFocus {
                                                        ScreenUtilitiesController.copyPlainString(expanded, topBar: topBar)
                                                    } else {
                                                        ScreenUtilitiesController.pasteTextDirect(expanded, topBar: topBar)
                                                    }
                                                }
                                                .buttonStyle(PressableStyle())
                                                .font(TopBarStyle.label(10, .semibold))
                                                .foregroundStyle(Theme.cloudPrimary)
                                                .padding(.horizontal, 2)
                                                Button {
                                                    newTrigger = snippet.trigger
                                                    newBody = snippet.body
                                                } label: {
                                                    Image(systemName: "pencil")
                                                        .font(.system(size: 8.5, weight: .semibold))
                                                        .foregroundStyle(Theme.cloudQuiet)
                                                        .frame(width: 22, height: 22)
                                                        .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityLabel("Edit snippet \(snippet.trigger)")
                                                Button {
                                                    SnippetStore.shared.remove(trigger: snippet.trigger)
                                                } label: {
                                                    Image(systemName: "xmark")
                                                        .font(.system(size: 8, weight: .bold))
                                                        .foregroundStyle(Theme.cloudQuiet)
                                                        .frame(width: 22, height: 22)
                                                        .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityLabel("Delete snippet \(snippet.trigger)")
                                            }
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(Color.white.opacity(0.08)))
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.05)))
                }
                if let color = ScreenUtilitiesController.shared.lastColor {
                    HStack(spacing: 6) {
                        Text(color.hex)
                            .font(TopBarStyle.label(10.5, .bold).monospacedDigit())
                            .foregroundStyle(Theme.cloudPrimary)
                        ForEach([("HEX", color.hex), ("RGB", color.rgb), ("HSL", color.hsl), ("SwiftUI", color.swiftUI)], id: \.0) { label, value in
                            Button(label) {
                                ScreenUtilitiesController.shared.copyLastColorFormat(value, topBar: topBar)
                            }
                            .buttonStyle(PressableStyle())
                            .font(TopBarStyle.label(10, .semibold))
                            .foregroundStyle(Theme.cloudPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                            .accessibilityLabel("Copy \(label) color \(value)")
                        }
                        Spacer(minLength: 0)
                        GlyphButton(symbol: "xmark", size: 9, tint: Theme.cloudQuiet, label: "Dismiss color readout") {
                            ScreenUtilitiesController.shared.clearLastColor()
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
                }
                if let entry = previewEntry {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(entry.sourceApp ?? "Clipboard preview")
                                .font(TopBarStyle.label(10.5, .semibold))
                                .foregroundStyle(Theme.cloudSecondary)
                            Spacer()
                            if entry.kind == .file, let first = entry.filePaths.first {
                                Button("Reveal") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: first)])
                                }
                                .buttonStyle(PressableStyle())
                                .font(TopBarStyle.label(10, .semibold))
                                .foregroundStyle(Theme.cloudPrimary)
                            }
                            Button("Copy") {
                                if entry.kind == .text || entry.kind == .link {
                                    topBar.copyText(entry.text)
                                } else {
                                    ClipboardMedia.copyBack(entry)
                                }
                                topBar.show(.copied(entry.preview))
                            }
                            .buttonStyle(PressableStyle())
                            .font(TopBarStyle.label(10, .semibold))
                            .foregroundStyle(Theme.accent)
                            GlyphButton(symbol: "xmark", size: 9, tint: Theme.cloudQuiet, label: "Close preview") {
                                previewEntry = nil
                            }
                        }
                        if entry.kind == .image, let thumb = ClipboardMedia.thumbnail(for: entry) {
                            Image(nsImage: thumb)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: .infinity, maxHeight: 110)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        } else {
                            ScrollView {
                                Text(entry.kind == .file ? entry.filePaths.joined(separator: "\n") : entry.text)
                                    .font(TopBarStyle.label(11))
                                    .foregroundStyle(Theme.cloudPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                            .frame(maxHeight: 96)
                        }
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
                }
                let items = filtered
                if items.isEmpty && !topBar.clipboard.entries.isEmpty {
                    VStack(spacing: 6) {
                        Text("No clips match your filter.")
                            .font(TopBarStyle.label(11))
                            .foregroundStyle(Theme.cloudSecondary)
                        Button("Reset filters") {
                            topBar.clipboardFilter = .all
                            ClipboardSearchState.shared.query = ""
                        }
                        .buttonStyle(PressableStyle())
                        .font(TopBarStyle.label(10, .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Theme.accent.opacity(0.16)))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    PageScroll(.vertical) {
                        LazyVStack(spacing: 4) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, entry in
                                ClipboardRow(
                                    entry: entry,
                                    shortcutSlot: index < 9 ? (index + 1) : nil,
                                    topBar: topBar,
                                    onPreview: { previewEntry = (previewEntry?.id == entry.id) ? nil : entry }
                                )
                            }
                        }
                    }
                }
                if !TopBarStyle.isSnapshot {
                    HStack(spacing: 0) {
                        ForEach(0..<min(9, items.count), id: \.self) { idx in
                            Button("") { instantPaste(at: idx) }
                                .keyboardShortcut(KeyEquivalent(Character("\(idx + 1)")), modifiers: .command)
                                .frame(width: 0, height: 0)
                                .opacity(0)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(height: 0)
                }
                HStack(spacing: 8) {
                    Text("\(items.count) of \(topBar.clipboard.entries.count) clips")
                        .font(TopBarStyle.label(10).monospacedDigit())
                        .foregroundStyle(Theme.cloudQuiet)
                    Spacer()
                    Text("⌘1-9 paste  ·  keeps \(topBar.clipboard.limit) + pins")
                        .font(TopBarStyle.label(10).monospacedDigit())
                        .foregroundStyle(Theme.cloudQuiet)
                        .lineLimit(1)
                }
            }
        }
    }

    private func saveSnippet() {
        let readout = SnippetStore.shared.save(trigger: newTrigger, body: newBody)
        snippetError = readout
        if readout.isEmpty {
            newTrigger = ""
            newBody = ""
        }
    }
}

private struct ClipboardRow: View {
    let entry: ClipboardEntry
    var shortcutSlot: Int? = nil
    let topBar: TopBarModel
    var onPreview: () -> Void = {}
    @State private var isHovered = false

    private var hasThumb: Bool { entry.kind == .image || entry.kind == .file }
    private var symbol: String {
        if entry.pinned { return "pin.fill" }
        switch entry.kind {
        case .link: return "link"
        case .image: return "photo"
        case .file: return "doc"
        case .text: return "text.alignleft"
        }
    }

    /// A click, and the default accessibility action: copy this entry again.
    private func copyBack() {
        if entry.kind == .text || entry.kind == .link {
            let text = ClipboardAutoClearPolicy.plainText(
                from: entry.text,
                cleanLinks: SettingsStore.shared.bool(ClipboardAutoClearPolicy.cleanLinksSettingID)
            )
            topBar.copyText(text)
        } else {
            ClipboardMedia.copyBack(entry)
        }
        topBar.show(.copied(entry.preview))
    }

    private func copyCleanLink() {
        guard let cleaned = LinkClean.cleaned(entry.text) else { return }
        ScreenUtilitiesController.copyPlainString(cleaned, topBar: topBar)
    }

    private func pastePlain() {
        if entry.kind == .text || entry.kind == .link {
            topBar.copyText(entry.text)
            NotchControllerBridge.controller?.dismissExplicitly()
            let myPID = ProcessInfo.processInfo.processIdentifier
            let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
            let targetPID = (frontPID > 0 && frontPID != myPID) ? frontPID : MoreMenuTarget.shared.priorPID
            ScreenUtilitiesController.pasteWithoutFormatting(topBar: topBar, targetPID: targetPID)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            if hasThumb, let thumb = ClipboardMedia.thumbnail(for: entry) {
                Image(nsImage: thumb).resizable().aspectRatio(contentMode: entry.kind == .image ? .fill : .fit)
                    .frame(width: 44, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                    .accessibilityHidden(true)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(entry.pinned ? Theme.bolt : Theme.cloudQuiet).frame(width: 14)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.preview).font(TopBarStyle.label(11.5)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
                if entry.kind == .file, entry.filePaths.count == 1, let first = entry.filePaths.first {
                    Text((first as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(TopBarStyle.label(9.5)).foregroundStyle(Theme.cloudQuiet).lineLimit(1).truncationMode(.head)
                }
            }
            Spacer(minLength: 6)
            if isHovered {
                GlyphButton(symbol: "eye", size: 10, tint: Theme.cloudSecondary, label: "Preview clip") {
                    onPreview()
                }
                GlyphButton(symbol: entry.pinned ? "pin.slash" : "pin", size: 10, tint: Theme.cloudSecondary, label: entry.pinned ? "Unpin" : "Pin") {
                    topBar.clipboard.togglePin(entry.id)
                }
                GlyphButton(symbol: "xmark", size: 10, tint: Theme.cloudSecondary, label: "Remove") {
                    topBar.clipboard.remove(entry.id)
                    ClipboardMedia.prune(keeping: topBar.clipboard.imageFilesInUse)
                }
            } else {
                if let slot = shortcutSlot, !TopBarStyle.isSnapshot {
                    Text("⌘\(slot)")
                        .font(TopBarStyle.label(9.5, .medium).monospacedDigit())
                        .foregroundStyle(Theme.cloudQuiet)
                }
                Text(entry.sourceApp ?? "").font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudQuiet).lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: hasThumb ? 40 : 30)
        .background(Color.white.opacity(isHovered ? 0.1 : 0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { copyBack() }
        .live { $0.onDrag { ClipboardMedia.dragProvider(for: entry) } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Copies this again. Drag it out to drop it elsewhere.")
        .accessibilityAction { copyBack() }
        // Pin and Remove only draw while hovered; VoiceOver and the keyboard get them here.
        .accessibilityAction(named: entry.pinned ? "Unpin" : "Pin") { topBar.clipboard.togglePin(entry.id) }
        .accessibilityAction(named: "Remove") { removeEntry() }
        .contextMenu {
            if entry.kind == .text || entry.kind == .link {
                Button("Copy plain text") { ScreenUtilitiesController.copyPlainString(entry.text, topBar: topBar) }
                Button("Paste without formatting") { pastePlain() }
                if entry.isLink, let cleaned = LinkClean.cleaned(entry.text), cleaned != entry.text {
                    Button("Copy clean link") { copyCleanLink() }
                }
                Divider()
            }
            Button(entry.pinned ? "Unpin" : "Pin") { topBar.clipboard.togglePin(entry.id) }
            Button("Remove", role: .destructive) { removeEntry() }
        }
    }

    private func removeEntry() {
        topBar.clipboard.remove(entry.id)
        ClipboardMedia.prune(keeping: topBar.clipboard.imageFilesInUse)
    }
}

/// Shelf stacks speak how many files are verified and how many groups there are. Names stay unspoken.
enum ShelfStackVoice {
    @MainActor static var speakStacks: () -> Void = {}
}

/// Shelf media speaks how many files can be transcribed and how many are other files. Names stay unspoken.
enum ShelfMediaVoice {
    @MainActor static var speakMedia: () -> Void = {}
}

/// The shelf grid speaks how many loose files and how many stacks it draws. Names stay unspoken.
enum ShelfGridVoice {
    @MainActor static var speakGrid: () -> Void = {}
}

/// The shelf drop well speaks whether a file is over it, and whether the shelf is already holding files.
/// Names stay unspoken. Nothing is added.
enum ShelfDropVoice {
    @MainActor static var speakDrop: () -> Void = {}
}

/// The shelf file row speaks AirDrop or Fling to, and whether Transcribe is on a media file.
/// Names stay unspoken. Nothing is sent or transcribed.
enum ShelfSendVoice {
    @MainActor static var speakSend: () -> Void = {}
}

/// A shelf stack speaks Open stack, Save, and Ungroup, and whether Fling to is on that menu.
/// Names stay unspoken. Nothing is opened or sent.
enum ShelfGroupVoice {
    @MainActor static var speakGroup: () -> Void = {}
}

/// The shelf file menu speaks Save to Brain, and whether Make Sticky is on a text file.
/// Names stay unspoken. Nothing is saved or stuck.
enum ShelfBrainVoice {
    @MainActor static var speakBrain: () -> Void = {}
}

/// Remove is on each loose file, faded until the pointer is over it. An open stack hides it. Nothing is removed.
enum BinButtonVoice {
    @MainActor static var speakBin: () -> Void = {}
    @MainActor static var ribbon = false

    @MainActor static func closeRibbon() { ribbon = false }
}

struct ShelfPage: View {
    let topBar: TopBarModel
    /// The stack whose files are laid out in a ribbon, if one is open.
    @State private var openStack: UUID?
    @State private var showDownloads = false
    private var floatingShelf: FloatingShelfController { .shared }

    var body: some View {
        HStack(spacing: 8) {
            VStack(spacing: 6) {
                Image(systemName: topBar.shelfTargeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                    .font(.system(size: 26, weight: .semibold)).foregroundStyle(topBar.shelfTargeted ? Theme.bolt : Theme.cloudSecondary)
                    .scaleEffect(topBar.shelfTargeted && !Motion.reduced ? 1.12 : 1)
                Text("Drop files here").font(TopBarStyle.label(11.5, .semibold)).foregroundStyle(Theme.cloudPrimary)
                Text("Drag them out again, AirDrop, or transcribe audio")
                    .font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudQuiet).multilineTextAlignment(.center)
                if !TopBarStyle.isSnapshot {
                    HStack(spacing: 5) {
                        Button("Park Clip") {
                            floatingShelf.parkClipboardText(topBar: topBar)
                        }
                        .buttonStyle(PressableStyle())
                        .font(TopBarStyle.label(9.5, .semibold))
                        .foregroundStyle(Theme.cloudPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        if SettingsStore.shared.bool(NotchDownloadsPolicy.settingID) {
                            let activeCount = floatingShelf.activeDownloads.count
                            Button(showDownloads ? "Shelf" : (activeCount > 0 ? "Downloads (\(activeCount))" : "Downloads")) {
                                showDownloads.toggle()
                                if showDownloads { floatingShelf.refreshRecentDownloads() }
                            }
                            .buttonStyle(PressableStyle())
                            .font(TopBarStyle.label(9.5, .semibold))
                            .foregroundStyle(showDownloads || activeCount > 0 ? Theme.accent : Theme.cloudPrimary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                        }
                        if SettingsStore.shared.bool(NotchDownloadsPolicy.embeddedCameraSettingID) {
                            GlyphButton(symbol: "camera", size: 9.5, tint: CameraPreviewController.shared.isOpen ? Theme.accent : Theme.cloudSecondary, label: "Camera mirror") {
                                CameraPreviewController.shared.toggle()
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .frame(width: 220)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: CardFinish.radius, style: .continuous)
                .strokeBorder(topBar.shelfTargeted ? Theme.bolt : TopBarStyle.tileStroke, style: StrokeStyle(lineWidth: 1.4, dash: [5, 4])))
            .animation(Motion.live(MotionTokens.panelResize), value: topBar.shelfTargeted)

            VStack(alignment: .leading, spacing: 4) {
                if let fling = topBar.fling { FlingNearbyStrip(fling: fling, topBar: topBar) }
                if showDownloads && !TopBarStyle.isSnapshot && SettingsStore.shared.bool(NotchDownloadsPolicy.settingID) {
                    PageScroll(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(floatingShelf.activeDownloads) { active in
                                VStack(spacing: 4) {
                                    Image(systemName: "arrow.down.circle.fill")
                                        .font(.system(size: 24, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                        .frame(width: 44, height: 44)
                                    Text(NotchDownloadsProgressPolicy.displayName(for: active.fileName))
                                        .font(TopBarStyle.label(9.5, .semibold))
                                        .foregroundStyle(Theme.cloudPrimary)
                                        .lineLimit(1)
                                        .frame(width: 84)
                                    Text(NotchDownloadsPolicy.formatSize(UInt64(max(0, active.bytesWritten))))
                                        .font(TopBarStyle.label(8.5).monospacedDigit())
                                        .foregroundStyle(Theme.accent)
                                    Text("Downloading")
                                        .font(TopBarStyle.label(8, .semibold))
                                        .foregroundStyle(Theme.cloudQuiet)
                                }
                                .padding(6)
                                .background(Theme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            ForEach(floatingShelf.recentDownloads) { dl in
                                VStack(spacing: 4) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: dl.path))
                                        .resizable()
                                        .frame(width: 44, height: 44)
                                    Text(dl.name)
                                        .font(TopBarStyle.label(9.5, .medium))
                                        .foregroundStyle(Theme.cloudPrimary)
                                        .lineLimit(1)
                                        .frame(width: 80)
                                    Text(NotchDownloadsPolicy.formatSize(dl.sizeBytes))
                                        .font(TopBarStyle.label(8.5).monospacedDigit())
                                        .foregroundStyle(Theme.cloudQuiet)
                                    HStack(spacing: 2) {
                                        GlyphButton(symbol: "square.and.arrow.up", size: 8.5, tint: Theme.cloudSecondary, label: "Share \(dl.name)") {
                                            floatingShelf.shareItems([URL(fileURLWithPath: dl.path)])
                                        }
                                        GlyphButton(symbol: "folder", size: 8.5, tint: Theme.cloudSecondary, label: "Reveal \(dl.name)") {
                                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: dl.path)])
                                        }
                                    }
                                }
                                .padding(6)
                                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .onDrag { NSItemProvider(contentsOf: URL(fileURLWithPath: dl.path)) ?? NSItemProvider() }
                            }
                            if floatingShelf.recentDownloads.isEmpty && floatingShelf.activeDownloads.isEmpty {
                                Text("No recent files in Downloads.")
                                    .font(TopBarStyle.label(10.5))
                                    .foregroundStyle(Theme.cloudQuiet)
                                    .padding(8)
                            }
                        }
                    }
                } else {
                    PageScroll(.horizontal) {
                        HStack(spacing: 8) {
                            if let openStack, case let files = topBar.shelf.filter({ $0.stackID == openStack }), files.count > 1 {
                                FlingStackRibbon(items: files, topBar: topBar) { self.openStack = nil }
                            } else {
                                if !TopBarStyle.isSnapshot {
                                    ForEach(floatingShelf.parkedItems) { parked in
                                        VStack(spacing: 5) {
                                            Image(systemName: parked.kind == .link ? "link.circle.fill" : "doc.plaintext.fill")
                                                .font(.system(size: 24, weight: .semibold))
                                                .foregroundStyle(Theme.accent)
                                                .frame(width: 48, height: 48)
                                            Text(parked.title)
                                                .font(TopBarStyle.label(9.5, .medium))
                                                .foregroundStyle(Theme.cloudPrimary)
                                                .lineLimit(1)
                                                .frame(width: 82)
                                            HStack(spacing: 2) {
                                                GlyphButton(symbol: "doc.on.doc", size: 8.5, tint: Theme.cloudSecondary, label: "Copy \(parked.title)") {
                                                    ScreenUtilitiesController.copyPlainString(parked.payload, topBar: topBar)
                                                }
                                                GlyphButton(symbol: "square.and.arrow.up", size: 8.5, tint: Theme.cloudSecondary, label: "Share \(parked.title)") {
                                                    if parked.kind == .link, let u = URL(string: parked.payload) {
                                                        floatingShelf.shareItems([u])
                                                    } else {
                                                        floatingShelf.shareItems([parked.payload])
                                                    }
                                                }
                                                GlyphButton(symbol: "xmark", size: 8.5, tint: Theme.cloudQuiet, label: "Remove \(parked.title)") {
                                                    floatingShelf.removeParked(parked.id)
                                                }
                                            }
                                        }
                                        .padding(6)
                                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }
                                }
                                ForEach(ShelfStacks.cells(topBar.shelf)) { cell in
                                    switch cell {
                                    case .item(let item):
                                        ShelfCell(item: item, topBar: topBar).contextMenu {
                                            ShelfBrainMenu(url: item.url, item: item, fling: topBar.fling) { message in
                                                topBar.show(.hint(message))
                                            }
                                        }
                                    case .stack(let id, let items):
                                        FlingStackCell(stack: id, items: items, topBar: topBar) { openStack = id }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .live { $0.onDrop(of: [.fileURL], isTargeted: Binding(get: { topBar.shelfTargeted }, set: { topBar.shelfTargeted = $0 })) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { topBar.addToShelf([url]) } }
                }
            }
            return true
        } }
        .onAppear {
            publishBinButtons()
            if SettingsStore.shared.bool(NotchDownloadsPolicy.settingID) {
                floatingShelf.refreshRecentDownloads()
            }
        }
        .onDisappear { BinButtonVoice.closeRibbon() }
        .onChange(of: binToken) { publishBinButtons() }
    }

    /// An open stack replaces the file row. Reading this does not open or remove one.
    private var ribbonOpen: Bool {
        guard let openStack else { return false }
        return topBar.shelf.filter { $0.stackID == openStack }.count > 1
    }

    private var binToken: String { "\(openStack?.uuidString ?? "")|\(topBar.shelf.count)" }

    private func publishBinButtons() {
        BinButtonVoice.ribbon = ribbonOpen
    }
}

struct ShelfCell: View {
    let item: TopBarModel.ShelfItem
    let topBar: TopBarModel

    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable().frame(width: 52, height: 52)
                .overlay(alignment: .bottomTrailing) {
                    if item.verified {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 11)).foregroundStyle(Theme.leaf)
                            .accessibilityLabel("Verified")
                    }
                }
            Text(item.name).font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudPrimary).lineLimit(1).frame(width: 84)
            HStack(spacing: 0) {
                if let fling = topBar.fling, fling.isEnabled {
                    FlingPickerMenu(items: [item], fling: fling)
                    FlingFlickHandle(items: [item], fling: fling, sensitivity: fling.flickSensitivity)
                } else {
                    GlyphButton(symbol: "airplayaudio", size: 9, tint: Theme.cloudSecondary, label: "AirDrop") {
                        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: [item.url])
                    }
                }
                GlyphButton(symbol: "square.and.arrow.up", size: 9, tint: Theme.cloudSecondary, label: "Share") {
                    FloatingShelfController.shared.shareItems([item.url])
                }
                if item.isMedia {
                    GlyphButton(symbol: "text.bubble", size: 9, tint: Theme.cloudSecondary, label: "Transcribe") { topBar.transcribeFile(item.url) }
                }
                GlyphButton(symbol: "xmark", size: 9, tint: Theme.cloudSecondary, label: "Remove from shelf") { topBar.removeFromShelf(item.id) }
            }
            .opacity((topBar.hovered == "s\(item.id)") ? 1 : 0.0)
        }
        .padding(6)
        .background(Color.white.opacity((topBar.hovered == "s\(item.id)") ? 0.08 : 0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { topBar.hovered = $0 ? "s\(item.id)" : (topBar.hovered == "s\(item.id)" ? nil : topBar.hovered) }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
        .live { $0.onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() } }
        .accessibilityLabel(item.name)
        .accessibilityAction(named: "Open") { NSWorkspace.shared.open(item.url) }
        .accessibilityAction(named: "AirDrop") {
            NSSharingService(named: .sendViaAirDrop)?.perform(withItems: [item.url])
        }
        .accessibilityAction(named: "Share") {
            FloatingShelfController.shared.shareItems([item.url])
        }
        .accessibilityAction(named: "Remove from shelf") {
            topBar.removeFromShelf(item.id)
        }
        .modifier(ShelfCellMediaAccessibilityModifier(isMedia: item.isMedia) {
            topBar.transcribeFile(item.url)
        })
    }
}

private struct ShelfCellMediaAccessibilityModifier: ViewModifier {
    let isMedia: Bool
    let onTranscribe: () -> Void

    func body(content: Content) -> some View {
        if isMedia {
            content.accessibilityAction(named: "Transcribe", onTranscribe)
        } else {
            content
        }
    }
}

/// The focus page speaks the round length and the break. It does not start a round.
enum FocusLengthVoice {
    @MainActor static var speakLength: () -> Void = {}
}

/// The focus clock speaks whether it is running and what kind of round is on. It does not start a round.
enum FocusClockVoice {
    @MainActor static var speakClock: () -> Void = {}
}

/// The focus ring speaks the word in the middle and how far around it has gone. It does not start a round.
enum FocusRingVoice {
    @MainActor static var speakRing: () -> Void = {}
}

/// The focus buttons speak Start, Pause, or Resume, and whether Stop is on the page.
/// They do not start, pause, or stop a round.
enum FocusButtonVoice {
    @MainActor static var speakButtons: () -> Void = {}
}

/// The focus chips speak which of 15, 25, or 50 is lit, and whether a round is going.
/// Nothing is started or extended.
enum FocusChipVoice {
    @MainActor static var speakChips: () -> Void = {}
}

/// The music buttons speak Play or Pause, and which skip buttons are drawn. They do not play or skip.
enum MusicButtonsVoice {
    @MainActor static var speakButtons: () -> Void = {}
}

/// The Open button speaks Music, Spotify, or Chrome, and whether the lyrics button is drawn.
/// The track and the site stay unspoken. Nothing is opened or played.
enum MusicOpenVoice {
    @MainActor static var speakOpen: () -> Void = {}
}

struct FocusPage: View {
    let topBar: TopBarModel

    var body: some View {
        TickingView(interval: 0.5) { context in
            let timer = topBar.focus
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.1), lineWidth: 8)
                    Circle().trim(from: 0, to: timer.progress(at: context.date))
                        .stroke(timer.phase == .rest ? Theme.leaf : TopBarStyle.violet, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: TopBarStyle.violet.opacity(0.6), radius: 6)
                    VStack(spacing: 2) {
                        Text(FocusTimer.format(timer.phase == .idle ? timer.focusLength : timer.remaining(at: context.date)))
                            .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(Theme.cloudPrimary)
                        Text(timer.phase == .rest ? "Break" : timer.isPaused ? "Paused" : timer.phase == .focus ? "Focus" : "Ready")
                            .font(TopBarStyle.label(10.5, .semibold)).foregroundStyle(Theme.cloudSecondary)
                    }
                }
                .frame(width: 132, height: 132)
                .contentShape(Circle())
                .live { $0.gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let timer = topBar.focus
                    let current = timer.phase == .idle ? Int(timer.focusLength / 60) : Int((timer.remaining() / 60).rounded())
                    let fraction = FocusDial.fraction(dx: drag.location.x - 66, dy: drag.location.y - 66)
                    topBar.focus.setTime(minutes: FocusDial.minutes(fraction: fraction, previous: current))
                }) }
                .accessibilityLabel("Focus time")
                .accessibilityValue("\(Int((timer.phase == .idle ? timer.focusLength : timer.remaining(at: context.date)) / 60)) minutes")
                .accessibilityAdjustableAction { direction in
                    let t = topBar.focus
                    let minutes = t.phase == .idle ? Int(t.focusLength / 60) : Int((t.remaining() / 60).rounded())
                    topBar.focus.setTime(minutes: max(5, minutes + (direction == .increment ? 5 : -5)))
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Text("Rounds today: \(timer.roundsToday(at: context.date))").font(TopBarStyle.label(12, .semibold).monospacedDigit()).foregroundStyle(Theme.cloudPrimary)
                        Spacer(minLength: 0)
                    }
                    Text("Drag the ring to set the time").font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudQuiet)
                    HStack(spacing: 6) {
                        ForEach([15, 25, 50], id: \.self) { minutes in
                            chip("\(minutes) min", selected: Int(timer.focusLength / 60) == minutes) {
                                topBar.focus.focusLength = Double(minutes * 60)
                            }
                        }
                        chip("+5 min", selected: false) { topBar.focus.extend() }
                    }
                    HStack(spacing: 8) {
                        if timer.phase == .idle {
                            NotchActionButton(title: "Start focus", tint: TopBarStyle.violet) { topBar.speakFocus(topBar.beginFocus()) }
                        } else {
                            NotchActionButton(title: timer.isPaused ? "Resume" : "Pause", tint: TopBarStyle.violet) {
                                if topBar.focus.isPlainTimer {
                                    timer.isPaused ? topBar.focus.resume() : topBar.focus.pause()
                                } else {
                                    topBar.speakFocus(timer.isPaused ? topBar.resumeFocusSession() : topBar.pauseFocusSession())
                                }
                            }
                            NotchActionButton(title: "Stop", tint: Theme.cloudSecondary, filled: false) {
                                if topBar.focus.isPlainTimer { topBar.focus.stop() }
                                else { topBar.speakFocus(topBar.endFocusSession()) }
                            }
                        }
                    }
                }
                Spacer()
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(TopBarStyle.label(11, .semibold))
                .foregroundStyle(selected ? Theme.storm : Theme.cloudSecondary)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(selected ? TopBarStyle.violet : Color.white.opacity(0.08)))
        }
        .buttonStyle(PressableStyle())
    }
}

/// Saved dictations speak how many are kept and how many were saved today. The words stay unspoken.
enum DictationListVoice {
    @MainActor static var speakList: () -> Void = {}
}

/// The history list speaks whether every saved dictation is showing. The words stay unspoken.
enum DictationShownVoice {
    @MainActor static var speakShown: () -> Void = {}
}

/// Transcribe a file and the history Copy button speak whether dictation is going and where Copy sits.
/// The words stay unspoken. Nothing is transcribed or copied.
enum DictationCopyVoice {
    @MainActor static var speakCopy: () -> Void = {}
}

/// The dictation chip speaks whether it is built in or custom, and whether it rewrites.
/// The name and the instructions stay unspoken. Nothing is changed.
enum DictationChipVoice {
    @MainActor static var speakChip: () -> Void = {}
}

struct DictationPage: View {
    let topBar: TopBarModel

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Tile(padding: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle().fill(topBar.isDictating ? TopBarStyle.rec : Color.white.opacity(0.1)).frame(width: 30, height: 30)
                            Image(systemName: topBar.isDictating ? "waveform" : "mic.fill")
                                .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(status).font(TopBarStyle.label(12, .semibold)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
                            Text(hint).font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudQuiet).lineLimit(2)
                        }
                        Spacer(minLength: 4)
                    }
                    HStack(spacing: 6) {
                        Text("MODE").font(TopBarStyle.label(9.5, .bold)).foregroundStyle(Theme.cloudQuiet)
                        Spacer(minLength: 0)
                    }
                    FlowChips(modes: topBar.dictationModes, selected: topBar.selectedModeKey) { topBar.selectedModeKey = $0 }
                    Spacer(minLength: 0)
                    Button { topBar.chooseFileToTranscribe() } label: {
                        Label("Transcribe a file…", systemImage: "doc.text.magnifyingglass").font(TopBarStyle.label(11, .semibold))
                    }
                    .buttonStyle(PressableStyle()).foregroundStyle(Theme.sky)
                }
            }
            .frame(width: 360)
            Tile(padding: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("HISTORY").font(TopBarStyle.label(9.5, .bold)).foregroundStyle(Theme.cloudQuiet)
                        Spacer()
                        Text("\(wordsToday) words today").font(TopBarStyle.label(10).monospacedDigit()).foregroundStyle(Theme.cloudQuiet)
                    }
                    if topBar.dictationHistory.isEmpty {
                        Text("Your dictations appear here, on this Mac only.").font(TopBarStyle.label(11)).foregroundStyle(Theme.cloudQuiet)
                    }
                    PageScroll(.vertical) {
                        VStack(spacing: 4) {
                            ForEach(topBar.dictationHistory.prefix(DictationShownAsk.shown)) { record in
                                HStack(spacing: 6) {
                                    Text(record.result).font(TopBarStyle.label(11)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(record.modeName).font(TopBarStyle.label(9.5)).foregroundStyle(Theme.cloudQuiet).lineLimit(1)
                                    GlyphButton(symbol: "doc.on.doc", size: 9, tint: Theme.cloudSecondary, label: "Copy") {
                                        topBar.copyText(record.result)
                                        topBar.show(.copied(record.result))
                                    }
                                }
                                .padding(.horizontal, 6)
                                .frame(height: 24)
                                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                        }
                    }
                }
            }
        }
    }

    private var status: String {
        switch topBar.dictationPhase {
        case .idle, .done: "Ready to dictate"
        case .listening: "Listening · \(topBar.dictationModeName)"
        case .transcribing: "Transcribing on your Mac…"
        case .rewriting: "Polishing with \(topBar.dictationModeName)…"
        case .failed(let message): message
        }
    }

    private var hint: String {
        if case .listening = topBar.dictationPhase, !topBar.dictationPartial.isEmpty { return topBar.dictationPartial }
        let key = DictationSettings.shared.key?.symbols ?? "a dictation key (Settings)"
        return "Hold \(key) and speak; release to type. Double-tap for hands-free, Esc cancels."
    }

    private var wordsToday: Int {
        let start = Calendar.current.startOfDay(for: Date())
        return topBar.dictationHistory.filter { $0.datetime >= start }.reduce(0) { $0 + $1.wordCount }
    }
}

private struct FlowChips: View {
    let modes: [DictationMode]
    let selected: String
    let choose: (String) -> Void

    var body: some View {
        let rows = stride(from: 0, to: modes.count, by: 3).map { Array(modes[$0..<min($0 + 3, modes.count)]) }
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 5) {
                    ForEach(row) { mode in
                        Button { choose(mode.key) } label: {
                            Label(mode.name, systemImage: mode.symbol)
                                .font(TopBarStyle.label(10.5, .semibold))
                                .foregroundStyle(mode.key == selected ? Theme.storm : Theme.cloudSecondary)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Capsule().fill(mode.key == selected ? Theme.cloudPrimary : Color.white.opacity(0.08)))
                        }
                        .buttonStyle(PressableStyle())
                        .help(mode.usesAI ? "Rewrites with your Claude plan" : "Plain voice to text, fully on your Mac")
                    }
                }
            }
        }
    }
}

struct AccessPrompt: View {
    let symbol: String
    let title: String
    let detail: String
    let button: String?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).symbolRenderingMode(.multicolor).font(.system(size: 34)).foregroundStyle(Theme.cloudSecondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(TopBarStyle.label(14, .bold)).foregroundStyle(Theme.cloudPrimary)
                Text(detail).font(TopBarStyle.label(11)).foregroundStyle(Theme.cloudSecondary).fixedSize(horizontal: false, vertical: true)
                if let button { NotchActionButton(title: button, tint: Theme.bolt, action: action) }
            }
            Spacer()
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
    }
}

struct NotchActionButton: View {
    let title: String
    let tint: Color
    var filled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(TopBarStyle.label(12, .semibold))
                .foregroundStyle(filled ? Theme.storm : tint)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 14)
                .frame(minHeight: 28)
                .background(Capsule().fill(filled ? tint : Color.white.opacity(0.12)))
                .shadow(color: filled ? tint.opacity(0.5) : .clear, radius: 6)
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: Closed-notch wings

/// The closed wings speak which live thing they are showing, and whether Scribe rides with Recordly.
/// Titles and cue text stay unspoken. Nothing is stopped.
enum ClosedWingVoice {
    @MainActor static var speakWings: () -> Void = {}
}

/// The closed-wing spring's identity. HUD levels share one case so the open does not replay.
enum WingSpringIdentity: Equatable {
    case hud(SystemHUDKind)
    case exact(ClosedWings.Kind)
}

/// What sits either side of the camera housing while the notch is closed: a cue, a live
/// dictation, a focus countdown or the track that's playing (in that order of importance).
struct ClosedWings: View {
    let topBar: TopBarModel
    /// The width between the wings: the footprint's wing base, so the gap is exactly the notch.
    var notchGap: CGFloat = NotchClosedBodyLayout.noNotchGap

    enum Kind: Equatable {
        case recordly, scribe, recordingFeedback, actionReceipt, cue(NotchCue), dictation, avatar(AvatarState), focus, music, none

        /// What the wing spring watches. A HUD level change stays on the same identity.
        var springIdentity: WingSpringIdentity {
            switch self {
            case .cue(let cue):
                if let hud = WingMotion.hudIdentity(cue) { return .hud(hud) }
                return .exact(self)
            default:
                return .exact(self)
            }
        }
    }

    static func kind(of topBar: TopBarModel) -> Kind {
        if RecordlyController.shared.isRecording { return .recordly }
        if ScribeController.shared.isRecording { return .scribe }
        if topBar.isDictating { return .dictation }
        if RecordlyController.shared.topBarFeedback() != nil || ScribeController.shared.topBarFeedback() != nil {
            return .recordingFeedback
        }
        if topBar.actionReceipts.current != nil { return .actionReceipt }
        if let cue = topBar.cue { return .cue(cue) }
        let avatar = AvatarStatus.shared
        if avatar.posePreview != nil || avatar.current != .idle { return .avatar(avatar.current) }
        if topBar.focus.phase != .idle, SettingsStore.shared.bool("lights.timer") { return .focus }
        if topBar.showsMusicWings { return .music }
        if avatar.alwaysInNotch { return .avatar(.idle) }
        return .none
    }

    var body: some View {
        switch Self.kind(of: topBar) {
        case .recordly:
            wings {
                RecordingActivityWings.Leading(input: .recordly(elapsed: RecordlyController.shared.elapsed))
            } right: {
                HStack(spacing: 8) {
                    // Scribe captures audio too: its indicator must not vanish while Recordly records.
                    if ScribeController.shared.isRecording {
                        ScribeWings.Leading(elapsed: ScribeController.shared.elapsed, compact: true, announces: true)
                    } else if let snapshot = ScribeController.shared.topBarFeedback() {
                        RecordingFeedbackView(snapshot: snapshot) { topBar.onOpenTab(.scribe) }
                    }
                    RecordingActivityWings.Trailing(
                        input: .recordly(elapsed: RecordlyController.shared.elapsed),
                        elapsedText: RecordlyElapsed.format(RecordlyController.shared.elapsed)
                    ) {
                        Task { await RecordlyController.shared.stop() }
                    }
                }
            }
        case .scribe:
            let scribe = ScribeController.shared
            wings {
                ScribeWings.Leading(elapsed: scribe.elapsed)
            } right: {
                HStack(spacing: 5) {
                    ScribeWings.Trailing(scribe: scribe, topBar: topBar)
                    if let snapshot = RecordlyController.shared.topBarFeedback() {
                        RecordingFeedbackView(snapshot: snapshot) { topBar.onOpenTab(.recordly) }
                    }
                }
            }
        case .recordingFeedback:
            wings {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 16)).foregroundStyle(Color(middleBar: MiddleBarTone.bar))
                    .accessibilityHidden(true)
            } right: {
                HStack(spacing: 5) {
                    if let snapshot = RecordlyController.shared.topBarFeedback() {
                        RecordingFeedbackView(snapshot: snapshot) { topBar.onOpenTab(.recordly) }
                    }
                    if let snapshot = ScribeController.shared.topBarFeedback() {
                        RecordingFeedbackView(snapshot: snapshot) { topBar.onOpenTab(.scribe) }
                    }
                }
            }
        case .dictation:
            wings {
                HStack(spacing: 5) {
                    Circle().fill(TopBarStyle.rec).frame(width: 7, height: 7).shadow(color: TopBarStyle.rec, radius: 4)
                    Image(systemName: topBar.dictationModeSymbol).font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.cloudPrimary)
                }
            } right: {
                if let words = DictationWingText.line(listening: topBar.dictationPhase == .listening, partial: topBar.dictationPartial) {
                    Text(words)
                        .font(TopBarStyle.label(11, .medium))
                        .foregroundStyle(Theme.cloudPrimary)
                        .lineLimit(1)
                        .frame(width: 180, alignment: .trailing)
                } else if topBar.dictationPhase == .listening {
                    DictationWave(levels: topBar.dictationLevels, color: TopBarStyle.rec)
                } else {
                    ProgressView().controlSize(.mini).tint(Theme.cloudPrimary)
                }
            }
        case .actionReceipt:
            if let receipt = topBar.actionReceipts.current {
                wings {
                    Image(systemName: receipt.symbol)
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.cloudPrimary)
                        .accessibilityHidden(true)
                } right: {
                    PrivateActionReceiptStrip(receipt: receipt, compact: true) { topBar.performPrivateUndo() }
                }
            }
        case .cue(let cue):
            wings { cueIcon(cue) } right: { cueDetail(cue) }
        case .avatar(let state):
            // ZEUS itself: the v2 mascot posed for what it is doing, and a word for it.
            wings { MiniMascotView(state: state, size: NotchClosedBodyLayout.miniMascotSize) } right: {
                if state != .idle {
                    Text(state.short).font(TopBarStyle.label(10.5, .semibold)).foregroundStyle(.white.opacity(0.88))
                        .lineLimit(1).contentTransition(.opacity)
                        .animation(Motion.feedback(reduceMotion: Motion.reduced), value: state)
                }
            }
        case .focus:
            wings {
                Image(systemName: "timer").font(.system(size: 11, weight: .bold)).foregroundStyle(TopBarStyle.violet)
            } right: {
                TickingView(interval: 1) { context in
                    Text(FocusTimer.format(topBar.focus.remaining(at: context.date)))
                        .font(TopBarStyle.label(11, .semibold).monospacedDigit()).foregroundStyle(TopBarStyle.violet)
                }
            }
        case .music:
            let playing = topBar.nowPlaying?.isPlaying == true
            let musicName = topBar.nowPlaying.map(NowPlayingDisplay.accessibilityLabel(for:)) ?? "Nothing playing"
            wings {
                AlbumTile(playing: topBar.nowPlaying, size: 18, muted: topBar.outputMuted)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(topBar.outputMuted ? "\(musicName), muted" : musicName)
                    .allowsHitTesting(false)
            } right: {
                Button {
                    topBar.musicCommand(.playPause)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: MusicBarTransport.symbol(isPlaying: playing))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.cloudPrimary)
                            .frame(width: 22, height: 22)
                        let spectrum = AudioSpectrumService.shared
                        LevelBars(color: ArtworkStore.shared.tint(for: topBar.nowPlaying, saturation: 0.55, brightness: 1),
                                  active: playing,
                                  level: (spectrum.running && playing) ? Double(spectrum.overall) : nil,
                                  bands: (spectrum.running && playing) ? spectrum.levels : nil,
                                  height: 12)
                            .allowsHitTesting(false)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .help(MusicBarTransport.label(isPlaying: playing))
                .accessibilityLabel(MusicBarTransport.label(isPlaying: playing))
                .accessibilityIdentifier("music.bar.playPause")
            }
        case .none:
            EmptyView()
        }
    }

    private func wings<L: View, R: View>(@ViewBuilder left: () -> L, @ViewBuilder right: () -> R) -> some View {
        // Width springs via `NotchView.wingsSpring`; scale insertion caused a one-frame full-size jump (R24 C1).
        ClosedWingsRow(notchGap: notchGap, extra: Self.extraWidth(for: topBar), left: left(), right: right())
    }

    static let wingWidth: CGFloat = NotchClosedBodyLayout.wingWidth
    /// Cues with text widen both wings by the same extra.
    static func extraWidth(for topBar: TopBarModel) -> CGFloat {
        switch kind(of: topBar) {
        case .actionReceipt: return 150
        case .cue(let cue):
            switch cue {
            case .copied, .trackChanged, .focusFinished, .dictation, .usageAlert, .decided, .hint, .keepAwake, .earbuds: return 150
            case .facePresence, .macUnlocked: return 126
            case .permission: return 230
            case .shortcut, .rain: return 70
            case .volume, .brightness, .keyboardBacklight: return 58
            default: return 30
            }
        // An idle mascot has no word beside it, so the closed bar hugs the notch and the mascot (finding 24).
        case .avatar(let state): return state == .idle ? NotchClosedBodyLayout.idleMascotExtra : 14
        case .dictation:
            return DictationWingText.line(listening: topBar.dictationPhase == .listening, partial: topBar.dictationPartial) == nil ? 60 : 190
        case .recordly:
            if ScribeController.shared.isRecording { return 230 }
            return ScribeController.shared.topBarFeedback() != nil ? 300 : 110
        case .scribe: return RecordlyController.shared.topBarFeedback() != nil ? 300 : 230
        case .recordingFeedback:
            return RecordlyController.shared.topBarFeedback() != nil && ScribeController.shared.topBarFeedback() != nil ? 300 : 180
        case .music: return MusicBarTransport.closedWingExtra
        case .none: return 0
        default: return 0
        }
    }

    @ViewBuilder
    private func cueIcon(_ cue: NotchCue) -> some View {
        switch cue {
        case .facePresence(_, let symbol, let recognized):
            FacePresenceCueGlyph(symbol: symbol, recognized: recognized)
        case .macUnlocked:
            MacUnlockCueGlyph()
        default:
            let (symbol, color): (String, Color) = switch cue {
            case .copied: ("doc.on.doc.fill", Theme.sky)
            case .capsLock(let on): (on ? "capslock.fill" : "capslock", on ? Theme.bolt : Theme.cloudSecondary)
            case .volume(let level, let muted): (muted || level == 0 ? "speaker.slash.fill" : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill", Theme.cloudPrimary)
            case .charging: ("battery.100percent.bolt", Theme.leaf)
            case .lowBattery: ("battery.25percent", Theme.danger)
            case .trackChanged(_, _, let source, _): (NowPlayingDisplay.cueGlyph(for: source), Theme.leaf)
            case .shelfAdded: ("tray.and.arrow.down.fill", Theme.bolt)
            case .focusFinished: ("timer", TopBarStyle.violet)
            case .dictation: ("waveform", TopBarStyle.rec)
            case .usageAlert: ("gauge.with.dots.needle.67percent", Theme.ember)
            case .hint, .permission: ("lock.fill", Theme.ember)
            case .keepAwake: ("cup.and.saucer.fill", Theme.ember)
            case .brightness(let level): (level < 0.5 ? "sun.min.fill" : "sun.max.fill", Theme.cloudPrimary)
            case .keyboardBacklight: ("keyboard.fill", Theme.cloudPrimary)
            case .shortcut(let peek): (peek.symbol, Theme.cloudPrimary)
            case .rain: ("cloud.rain.fill", Theme.sky)
            case .decided: ("checkmark.circle.fill", Theme.bolt)
            case .screenshot: ("camera.fill", Theme.bolt)
            case .flingArrived, .flingSent: ("paperplane.fill", Theme.leaf)
            case .flingProblem: ("exclamationmark.triangle.fill", Theme.ember)
            case .earbuds(_, let connected): (connected ? "headphones" : "speaker.slash", connected ? Theme.leaf : Theme.cloudSecondary)
            case .facePresence(_, let symbol, let recognized): (symbol, recognized ? Theme.leaf : Theme.sky)
            case .macUnlocked: ("lock.open.fill", Theme.leaf)
            }
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).foregroundStyle(color)
                .contentTransition(.identity)
                .shadow(color: color.opacity(0.7), radius: 4)
        }
    }

    @ViewBuilder
    private func cueDetail(_ cue: NotchCue) -> some View {
        switch cue {
        case .volume(let level, let muted):
            HUDSegmentBar(fraction: muted ? 0 : level, muted: muted).frame(width: 72)
        case .brightness(let level):
            HUDSegmentBar(fraction: level, muted: false).frame(width: 72)
        case .keyboardBacklight(let level):
            HUDSegmentBar(fraction: level, muted: false).frame(width: 72)
        case .shortcut(let peek):
            HStack(spacing: 6) {
                Text(peek.title).font(TopBarStyle.label(11, .semibold)).foregroundStyle(Theme.cloudPrimary)
                Text(peek.key).font(TopBarStyle.label(11, .medium)).foregroundStyle(Theme.cloudSecondary)
            }.lineLimit(1)
        case .decided(let engine, let summary):
            HStack(spacing: 6) {
                Text(summary).font(TopBarStyle.label(11, .medium)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
                EngineBadge(engine: engine)
            }.frame(width: 190, alignment: .trailing)
        case .rain(let minutes):
            Text("Rain in \(minutes) min").font(TopBarStyle.label(11, .semibold).monospacedDigit()).foregroundStyle(Theme.sky).lineLimit(1)
        case .capsLock(let on):
            Text(on ? "ON" : "OFF").font(TopBarStyle.label(10.5, .bold)).foregroundStyle(on ? Theme.bolt : Theme.cloudSecondary)
        case .charging(let level), .lowBattery(let level):
            Text("\(level)%").font(TopBarStyle.label(11, .semibold).monospacedDigit()).foregroundStyle(Theme.cloudPrimary)
        case .shelfAdded(let count):
            Text("+\(count)").font(TopBarStyle.label(11, .bold).monospacedDigit()).foregroundStyle(Theme.bolt)
        case .screenshot(let title):
            Text(title).font(TopBarStyle.label(11, .medium)).foregroundStyle(Theme.cloudPrimary).lineLimit(1).frame(width: 190, alignment: .trailing)
        case .flingArrived(let count, let from):
            Text("\(count) from \(from)").font(TopBarStyle.label(11, .medium).monospacedDigit()).foregroundStyle(Theme.cloudPrimary).lineLimit(1).frame(width: 190, alignment: .trailing)
        case .flingSent(let count, let to):
            Text("Sent \(count) to \(to)").font(TopBarStyle.label(11, .medium).monospacedDigit()).foregroundStyle(Theme.cloudPrimary).lineLimit(1).frame(width: 190, alignment: .trailing)
        case .flingProblem(let text):
            Text(text).font(TopBarStyle.label(11, .medium)).foregroundStyle(Theme.cloudPrimary).lineLimit(1).frame(width: 190, alignment: .trailing)
        case .earbuds(let text, let connected):
            Text(text)
                .font(TopBarStyle.label(11, .medium).monospacedDigit())
                .foregroundStyle(Theme.cloudPrimary)
                .lineLimit(1)
                .frame(width: 190, alignment: .trailing)
                .accessibilityLabel(connected ? "Earbuds, \(text)" : "Earbuds, \(text)")
        case .facePresence(let title, _, let recognized):
            HStack(spacing: 6) {
                Text(title)
                    .font(TopBarStyle.label(11, .semibold))
                    .foregroundStyle(recognized ? Theme.leaf : Theme.cloudPrimary)
                    .lineLimit(1)
                Circle()
                    .fill(recognized ? Theme.leaf : Theme.sky)
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: (recognized ? Theme.leaf : Theme.sky).opacity(0.8), radius: 3)
            }
            .frame(width: 148, alignment: .trailing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Face presence, \(title)")
        case .macUnlocked(let title):
            HStack(spacing: 6) {
                Text(title)
                    .font(TopBarStyle.label(11, .semibold))
                    .foregroundStyle(Theme.cloudPrimary)
                    .lineLimit(1)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.leaf)
            }
            .frame(width: 148, alignment: .trailing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Mac unlocked, \(title)")
        case .copied(let text), .dictation(let text), .focusFinished(let text), .usageAlert(let text), .hint(let text), .keepAwake(let text):
            Text(text).font(TopBarStyle.label(11, .medium)).foregroundStyle(Theme.cloudPrimary).lineLimit(1).frame(width: 190, alignment: .trailing)
        case .permission(let text, let pane):
            HStack(spacing: 6) {
                // Wraps on word boundaries instead of cutting mid-word: the wing width is fixed and the copy varies.
                Text(text).font(TopBarStyle.label(10.5, .medium)).foregroundStyle(Theme.cloudPrimary)
                    .lineLimit(2).multilineTextAlignment(.trailing).minimumScaleFactor(0.85).fixedSize(horizontal: false, vertical: true)
                Button("Open") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
                }
                .buttonStyle(.plain).font(TopBarStyle.label(10.5, .bold)).foregroundStyle(Theme.bolt)
                .accessibilityLabel("Open System Settings")
            }.frame(width: 250, alignment: .trailing)
        case .trackChanged(let title, let artist, let source, let sourceChanged):
            Text(NowPlayingDisplay.cueText(title: title, artist: artist, source: source, sourceChanged: sourceChanged)).font(TopBarStyle.label(11, .medium)).foregroundStyle(Theme.cloudPrimary)
                .lineLimit(1).frame(width: 190, alignment: .trailing)
        }
    }
}

/// Face ID style closed-notch glyph: pulses smoothly while checking/enrolling, springs to mint checkmark on match.
private struct FacePresenceCueGlyph: View {
    let symbol: String
    let recognized: Bool
    @State private var pulsing = false
    @State private var confirmed = false

    var body: some View {
        let color = recognized ? Theme.leaf : Theme.sky
        let shownSymbol = recognized ? "checkmark.circle.fill" : symbol
        let ringScale: CGFloat = Motion.reduced ? 0.96 : (recognized ? (confirmed ? 1.15 : 0.92) : (pulsing ? 1.06 : 0.92))
        let ringOpacity: Double = Motion.reduced ? 0.25 : ((recognized ? confirmed : pulsing) ? 0.55 : 0.2)
        ZStack {
            Circle()
                .stroke(color.opacity(ringOpacity), lineWidth: 1.2)
                .frame(width: 18, height: 18)
                .scaleEffect(ringScale)
            Image(systemName: shownSymbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(color)
                .scaleEffect(recognized && confirmed && !Motion.reduced ? 1.08 : 1.0)
                .shadow(color: color.opacity(0.75), radius: 4)
        }
        .onAppear {
            guard !Motion.reduced else { return }
            if recognized {
                withAnimation(Motion.live(MotionTokens.peekContent)) { confirmed = true }
            } else {
                withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) { pulsing = true }
            }
        }
        .onChange(of: recognized) { _, isMatch in
            guard !Motion.reduced else { return }
            if isMatch {
                withAnimation(.linear(duration: 0.01)) { pulsing = false }
                confirmed = false
                withAnimation(Motion.live(MotionTokens.peekContent)) { confirmed = true }
            } else {
                confirmed = false
                withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) { pulsing = true }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Canopy unlock glyph: smoothly transitions from locked to open in mint when macOS unlocks.
private struct MacUnlockCueGlyph: View {
    @State private var unlocked = false

    var body: some View {
        let isOpen = Motion.reduced || unlocked
        let color = isOpen ? Theme.leaf : Theme.sky
        Image(systemName: isOpen ? "lock.open.fill" : "lock.fill")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(color)
            .scaleEffect(isOpen && !Motion.reduced ? 1.06 : 0.94)
            .shadow(color: color.opacity(0.75), radius: 4)
            .onAppear {
                guard !Motion.reduced else { return }
                withAnimation(Motion.reducible(Motion.peekContent)) {
                    unlocked = true
                }
            }
            .accessibilityHidden(true)
    }
}

/// Scribe's own closed-notch wings, in the manner of a compact recording pill: a live scrolling waveform on the
/// left, and on the right the newest words as they are spoken (the clock until there are any). The whole right
/// wing opens Scribe, where the meeting is ended. No red: it is a calm "listening" cue, not a warning.
enum ScribeWings {
    struct Leading: View {
        let elapsed: TimeInterval
        /// The small capsule meter of the combined Recordly wings. Alone, the left wing is the scrolling waveform.
        var compact = false
        /// True where this meter is the only Scribe indicator (the combined Recordly wings): it then
        /// is its own accessibility element. Alone, the trailing ticker speaks for Scribe.
        var announces = false
        private var reduceMotion: Bool { Motion.reduced }

        var body: some View {
            if compact {
                // Reduce Motion: a steady set of bars.
                let meter = ScribeMeterView(
                    history: ScribeController.shared.levelHistory,
                    height: 12, barWidth: 2.5, spacing: 2.5, reduceMotion: reduceMotion
                )
                .padding(.horizontal, 6)
                .frame(height: 22)
                .background(Capsule().fill(Color.white.opacity(0.16)))
                if announces {
                    meter.accessibilityElement(children: .ignore)
                        .accessibilityLabel("Scribe is recording")
                        .accessibilityValue(RecordingMotion.spokenElapsed(elapsed) ?? "Elapsed time unavailable")
                } else {
                    meter.accessibilityHidden(true)
                }
            } else {
                Wave(history: ScribeController.shared.levelHistory, reduceMotion: reduceMotion)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    /// The last levels scroll right to left, newest next to the notch; silence is a row of small dots.
    /// Reduce Motion draws one steady set of bars.
    struct Wave: View {
        let history: [Double]
        var reduceMotion = false

        static let barCount = 12
        private static let steady: [Double] = [0.2, 0.35, 0.5, 0.7, 0.9, 0.7, 0.5, 0.8, 0.6, 0.4, 0.3, 0.2]

        var body: some View {
            let levels = reduceMotion ? Self.steady : ScribeLevelMeter.bars(history: history, count: Self.barCount)
            HStack(alignment: .center, spacing: 1.5) {
                ForEach(Array(levels.enumerated()), id: \.offset) { index, level in
                    let age = Double(index) / Double(max(levels.count - 1, 1))
                    if !reduceMotion && level < ScribeLevelMeter.silentBelow {
                        Circle().fill(Theme.leaf.opacity(0.3 + 0.4 * age)).frame(width: 2.5, height: 2.5)
                    } else {
                        Capsule().fill(Theme.leaf.opacity(0.4 + 0.6 * age))
                            .frame(width: 2.5, height: max(2.5, 3 + 13 * CGFloat(min(1, level))))
                    }
                }
            }
            .frame(height: 18)
            .animation(reduceMotion ? nil : .linear(duration: 0.06), value: levels)
            .accessibilityHidden(true)
        }
    }

    struct Trailing: View {
        let scribe: ScribeController
        let topBar: TopBarModel
        private var reduceMotion: Bool { Motion.reduced }

        var body: some View {
            // Ending is confirmed on the page, so this only brings the person there (capture continues).
            Button { topBar.onOpenTab(.scribe) } label: {
                ticker
            }
            .buttonStyle(PressableStyle())
            // The words are not read out as they stream in: VoiceOver gets the status, the page has the text.
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Scribe recording")
            .accessibilityValue(RecordingMotion.spokenElapsed(scribe.elapsed) ?? "Elapsed time unavailable")
            .accessibilityHint("Opens Scribe, where you can end the meeting.")
            .accessibilityAction { topBar.onOpenTab(.scribe) }
        }

        /// The clock for the words' pacing runs only while this wing is on screen (that is, while recording).
        @ViewBuilder
        private var ticker: some View {
            if reduceMotion {
                Ticker(scribe: scribe, date: Date(), reduceMotion: true)
            } else {
                TimelineView(.periodic(from: Date(), by: 1.0 / 20)) { context in
                    Ticker(scribe: scribe, date: context.date, reduceMotion: false)
                }
            }
        }
    }

    /// One line: a dot in the speaker's colour, the newest words with the older ones fading out on the left,
    /// and a small clock. Before any words, or when details are hidden, only status and the clock.
    struct Ticker: View {
        let scribe: ScribeController
        let date: Date
        let reduceMotion: Bool

        /// How many of the newest words are laid out (the rest could never be seen).
        private static let tailWords = 14

        var body: some View {
            let time = RecordlyElapsed.format(scribe.elapsed)
            if MeetingState.hideDetails {
                pill {
                    Circle().fill(Theme.leaf).frame(width: 6, height: 6)
                    Text("Recording").font(TopBarStyle.label(11, .medium)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
                    clock(time)
                }
            } else if let segment = scribe.latestWordsSegment() {
                let shown = ScribeWordText.prefix(
                    segment.text,
                    words: scribe.visibleWordCount(for: segment, at: date, reduceMotion: reduceMotion)
                )
                let rgb = ScribeSpeakerPalette.color(for: segment.speaker)
                pill {
                    Circle().fill(Color(red: rgb.red, green: rgb.green, blue: rgb.blue)).frame(width: 6, height: 6)
                    // The words overlay a flexible spacer, so a long sentence is clipped to the wing and
                    // never widens the pill leftwards under the notch.
                    Color.clear.frame(maxWidth: .infinity).frame(height: 14)
                        .overlay(alignment: .trailing) {
                            Text(ScribeTickerText.tail(shown, words: Self.tailWords))
                                .font(TopBarStyle.label(11, .medium)).foregroundStyle(Theme.cloudPrimary)
                                .lineLimit(1).fixedSize()
                        }
                        .clipped()
                        .mask(LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .black, location: 0.3),
                                .init(color: .black, location: 1),
                            ],
                            startPoint: .leading, endPoint: .trailing
                        ))
                    clock(time)
                }
            } else {
                pill {
                    Text(time)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.white)
                        .fixedSize()
                }
            }
        }

        private func clock(_ time: String) -> some View {
            Text(time)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.cloudSecondary)
                .fixedSize()
        }

        private func pill<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
            HStack(spacing: 6) { content() }
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(Capsule().fill(Color.white.opacity(0.16)))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .contentShape(Rectangle())
        }
    }
}

/// Live waveform: the last levels scroll right to left, newest at the notch.
struct DictationWave: View {
    let levels: [Double]
    let color: Color

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(Array(levels.enumerated()), id: \.offset) { index, level in
                let age = Double(index) / Double(max(levels.count - 1, 1))
                Capsule()
                    .fill(color.opacity(0.35 + 0.65 * age))
                    .frame(width: 2, height: max(2, min(16, 2 + level * 30)))
            }
        }
        .frame(height: 18)
        .animation(Motion.reduced ? nil : .linear(duration: 0.08), value: levels)
    }
}

/// The closed wings as `NotchClosedBodyLayout.closedWingGeometry` places them: two equal wings and a gap that
/// is exactly the notch, so no wing content can start under the camera.
struct ClosedWingsRow<L: View, R: View>: View {
    let notchGap: CGFloat
    let extra: CGFloat
    let left: L
    let right: R

    var body: some View {
        let geometry = NotchClosedBodyLayout.closedWingGeometry(notchWidth: notchGap, shoulder: 0, extra: extra)
        // Each wing is a fixed-width clear box with its content overlaid: a wing with nothing in it (the resting
        // mascot's right side) still takes its width, so the gap cannot slide off the notch.
        HStack(spacing: 0) {
            Color.clear.frame(width: geometry.wingContentWidth).frame(maxHeight: .infinity)
                .overlay(alignment: .leading) { left.ownedJourneyControl("closed-wings.left.content") }
                .ownedJourneyControl("closed-wings.left")
            Color.clear.frame(width: geometry.gapWidth)
            Color.clear.frame(width: geometry.wingContentWidth).frame(maxHeight: .infinity)
                .overlay(alignment: .trailing) { right.ownedJourneyControl("closed-wings.right.content") }
                .ownedJourneyControl("closed-wings.right")
        }
    }
}

/// A scroll view in the app, a plain clipped stack in `--snapshots` renders.
struct PageScroll<Content: View>: View {
    let axis: Axis.Set
    let content: Content

    init(_ axis: Axis.Set, @ViewBuilder content: () -> Content) {
        self.axis = axis
        self.content = content()
    }

    var body: some View {
        if TopBarStyle.isSnapshot {
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
        } else {
            ScrollView(axis, showsIndicators: false) { content }
        }
    }
}

extension View {
    /// Applies interaction-only modifiers (drag and drop) everywhere except snapshot renders,
    /// where ImageRenderer would draw them as placeholders.
    @ViewBuilder
    func live<V: View>(_ transform: (Self) -> V) -> some View {
        if TopBarStyle.isSnapshot { self } else { transform(self) }
    }
}

/// The small engine tag on a decided command: which engine understood it.
struct EngineBadge: View {
    let engine: String
    var body: some View {
        Text(engine)
            .font(TopBarStyle.label(11, .bold))
            .foregroundStyle(engine == "Jev" ? Theme.accent : Theme.bolt)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Capsule().strokeBorder((engine == "Jev" ? Theme.accent : Theme.bolt).opacity(0.6), lineWidth: 1))
            .accessibilityLabel("Answered by \(engine)")
    }
}

/// Dictation in one click: start talking, click again (or press the talk key) to type it
/// into the app you were in. The notch never takes focus, so the text lands where your cursor was.
struct DictateButton: View {
    let topBar: TopBarModel

    var body: some View {
        let listening = topBar.dictationPhase == .listening
        let busy = topBar.isDictating && !listening
        let pressed = DictateHold.shared.pressedAt != nil
        // Click to latch (click again to stop and type), or hold to talk: a press of at least
        // DictateHold.threshold that started dictation stops it on release.
        HStack(spacing: 5) {
            Image(systemName: listening ? "stop.fill" : (busy ? "ellipsis" : "mic.fill"))
                .font(.system(size: 11.5, weight: .bold))
            Text(listening ? (DictateHold.shared.holding ? "Release" : "Stop") : (busy ? "Typing" : "Dictate"))
                .font(Glass.font(12, .semibold))
                .fixedSize()
        }
        .foregroundStyle(listening ? Color.white : Color.black)
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Capsule().fill(listening ? TopBarStyle.rec : Color.white))
        .shadow(color: (listening ? TopBarStyle.rec : Color.white).opacity(0.3), radius: 6)
        .scaleEffect((!Motion.reduced && pressed) ? Motion.pressedScale : 1)
        .animation(Motion.feedback(reduceMotion: Motion.reduced), value: pressed)
        .contentShape(Capsule())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in DictateHold.shared.press(topBar) }
            .onEnded { _ in DictateHold.shared.release(topBar) })
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { topBar.toggleDictation() }
        .help(listening ? "Stop and type it" : "Dictate into the app you're in")
        .accessibilityLabel(listening ? "Stop dictation" : "Start dictation")
    }
}

/// Press state for DictateButton (an @Observable singleton: the SwiftUI @State macro is not
/// available to this toolchain). Pure timing logic so a hold and a click behave predictably.
@MainActor @Observable
final class DictateHold {
    static let shared = DictateHold()
    static let threshold: TimeInterval = 0.35
    private(set) var pressedAt: Date?
    private var startedHere = false
    private var holdTask: Task<Void, Never>?
    var holding = false

    func press(_ topBar: TopBarModel) {
        guard pressedAt == nil else { return }
        pressedAt = Date()
        startedHere = !topBar.isDictating
        if startedHere { topBar.toggleDictation() }
        holdTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.threshold))
            guard let self, !Task.isCancelled, self.pressedAt != nil, self.startedHere else { return }
            self.holding = true
        }
    }

    func release(_ topBar: TopBarModel) {
        guard let at = pressedAt else { return }
        holdTask?.cancel()
        pressedAt = nil
        holding = false
        let held = Date().timeIntervalSince(at) >= Self.threshold
        // Started by this press: a hold ends it now, a quick click leaves it latched.
        // Already dictating before the press: the click stops it.
        if startedHere ? held : true { topBar.toggleDictation() }
        startedHere = false
    }
}

// MARK: Tab editor

/// The notch row in edit mode: every tab in the row as a chip you drag to reorder, an x to take one out,
/// a + for the ones that are out, and Done. Lists `TopBarTab.allCases` generically, so a new tab needs nothing here.
struct TabEditorRow: View {
    let topBar: TopBarModel

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(topBar.layout.tabs) { tab in chip(tab) }
                addMenu
            }
            .padding(.horizontal, GlanceTopBar.capsuleInset.width + 2)
            .frame(height: GlanceTopBar.tabRowHeight)
            .background(Capsule().fill(GlanceTint.capsule))
            .overlay(Capsule().strokeBorder(GlanceTint.capsuleRim, lineWidth: 1))
            Text(topBar.tabEditorNote ?? "Drag to reorder. Tap \u{2715} to remove.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(topBar.tabEditorNote == nil ? Color.white.opacity(0.5) : Theme.ember)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            Button { topBar.endTabEditing() } label: {
                Text("Done").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.black)
                    .padding(.horizontal, 16).frame(height: GlanceTopBar.moreSize)
                    .background(Capsule().fill(Color.white))
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Done editing tabs")
            .accessibilityIdentifier("notch.tabs.done")
        }
        .frame(height: GlanceTopBar.tabRowHeight)
        .onDisappear { topBar.draggedTab = nil }
    }

    private func chip(_ tab: TopBarTab) -> some View {
        let isHome = tab == .home
        return ZStack(alignment: .topTrailing) {
            Image(systemName: tab.symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.9))
                .frame(width: 30, height: 26)
                .background(Capsule().fill(topBar.draggedTab == tab ? Theme.glow.opacity(0.5) : GlanceTint.pill))
                .contentShape(Capsule())
                .live { view in
                    view.onDrag {
                        topBar.draggedTab = tab
                        return NSItemProvider(object: tab.rawValue as NSString)
                    }
                }
            if !isHome {
                Button { withAnimation(TopBarStyle.pageSpring) { topBar.removeTab(tab) } } label: {
                    Image(systemName: "xmark").font(.system(size: 6.5, weight: .heavy)).foregroundStyle(Color.black)
                        .frame(width: 14, height: 14).background(Circle().fill(Color.white))
                        .frame(width: 18, height: 18, alignment: .topTrailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: -4)
                .accessibilityLabel("Remove \(tab.title)")
            }
        }
        .padding(.top, 2)
        .padding(.trailing, 2)
        .help(isHome ? "Home stays first" : "\(tab.title): drag to reorder")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tab.title)
        .accessibilityAction(named: "Move left") { if let index = topBar.layout.tabs.firstIndex(of: tab), index > 1 { topBar.moveTab(tab, onto: topBar.layout.tabs[index - 1]) } }
        .accessibilityAction(named: "Move right") { if let index = topBar.layout.tabs.firstIndex(of: tab), index + 1 < topBar.layout.tabs.count { topBar.moveTab(tab, onto: topBar.layout.tabs[index + 1]) } }
        .live { view in
            view.onDrop(of: [.text], delegate: TabDropDelegate(target: tab, topBar: topBar))
        }
    }

    private var addMenu: some View {
        Button {
            TabAddMenu.show(topBar: topBar)
        } label: {
            Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.white.opacity(0.85))
                .frame(width: 30, height: 26)
                .background(Capsule().strokeBorder(Color.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .help("Add a tab")
        .accessibilityLabel("Add a tab")
        .opacity(topBar.layout.removedTabs.isEmpty ? 0.35 : 1)
    }
}

private struct TabDropDelegate: DropDelegate {
    let target: TopBarTab
    let topBar: TopBarModel

    func dropEntered(info: DropInfo) {
        guard let dragged = topBar.draggedTab, dragged != target else { return }
        withAnimation(TopBarStyle.pageSpring) { topBar.moveTab(dragged, onto: target) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        topBar.draggedTab = nil
        return true
    }
}

/// The + menu: every tab that is not in the row.
@MainActor
enum TabAddMenu {
    static func show(topBar: TopBarModel) {
        let menu = NSMenu(title: "Add a tab")
        for tab in topBar.layout.removedTabs {
            let item = NSMenuItem(title: tab.title, action: #selector(TabAddTarget.add(_:)), keyEquivalent: "")
            item.target = TabAddTarget.shared
            item.representedObject = tab.rawValue
            item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        if menu.items.isEmpty {
            let none = NSMenuItem(title: "Every tab is in the row", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        TabAddTarget.shared.topBar = topBar
        topBar.menuOpen = true
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        topBar.menuOpen = false
    }
}

@MainActor
final class TabAddTarget: NSObject {
    static let shared = TabAddTarget()
    weak var topBar: TopBarModel?

    @objc func add(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let tab = TopBarTab(rawValue: raw) else { return }
        topBar?.addTab(tab)
    }
}
