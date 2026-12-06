import AppKit
import Observation
import SwiftUI
import ZeusCore

/// Glance's Settings sections, in its sidebar order and groups.
enum GSSection: String, CaseIterable, Identifiable, Sendable {
    case general, appearance, sounds, notifications, shortcuts, insomnia
    case integrations, murmure, polyglot, dictation, voice, engine, iPhone
    case license, permissions, privacy, diagnostics, about
    case features, beamer, tiling, shelf

    var id: String { rawValue }

    enum Group: String, CaseIterable { case settings = "Settings", tools = "Your tools", app = "Zeus" }

    var group: Group {
        switch self {
        case .general, .appearance, .sounds, .notifications, .shortcuts, .insomnia: .settings
        case .integrations, .murmure, .polyglot, .dictation, .voice, .engine, .iPhone, .features, .beamer, .tiling, .shelf: .tools
        case .license, .permissions, .privacy, .diagnostics, .about: .app
        }
    }

    /// Zeus has no iPhone companion to pair yet, so that page would be a single "Not available" row:
    /// the sidebar hides it until pairing exists (flip `iPhonePairingAvailable` then).
    static let iPhonePairingAvailable = false

    var isShown: Bool { self == .iPhone ? Self.iPhonePairingAvailable : true }

    static var shown: [GSSection] { allCases.filter(\.isShown) }

    /// The sidebar's vertical geometry, in points. The rows share the height between the headings and the version line,
    /// so adding a section (or showing the iPhone page) tightens the spacing instead of running into the version.
    enum SidebarLayout {
        static let top = 114.0
        static let versionY = 751.0
        static let headingHeight = 20.0
        static let headingBottom = 5.0
        static let groupGap = 8.5
        static let rowHeight = 26.0
        static let rowGap = 2.0

        /// Every group heading and the gaps between groups.
        static var headingsHeight: Double {
            let groups = Double(Group.allCases.count)
            return groups * (headingHeight + headingBottom) + (groups - 1) * groupGap
        }

        /// The row height and the gap under it for `rowCount` rows: 26 and 2 while they fit, then a whole-point pitch that ends above the version line.
        static func rowMetrics(rowCount: Int) -> (height: Double, gap: Double) {
            let full = rowHeight + rowGap
            let room = versionY - top - headingsHeight
            let pitch = min(full, (room / Double(max(rowCount, 1))).rounded(.down))
            let gap = pitch >= full ? rowGap : 1
            return (max(1, min(rowHeight, pitch - gap)), gap)
        }
    }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .sounds: "Sounds"
        case .notifications: "Notifications"
        case .shortcuts: "Shortcuts"
        case .insomnia: "Insomnia"
        case .integrations: "Integrations"
        case .murmure: "Murmure"
        case .polyglot: "Polyglot"
        case .dictation: "Dictation"
        case .voice: "Voice"
        case .engine: "Engine"
        case .iPhone: "iPhone"
        case .features: "Features"
        case .beamer: "Beamer"
        case .tiling: "Tiling"
        case .shelf: "Shelf"
        case .license: "License"
        case .permissions: "Permissions"
        case .privacy: "Privacy"
        case .diagnostics: "Diagnostics"
        case .about: "About"
        }
    }

    /// Resolves a debug `open-settings` section by raw id, title, or legacy alias (R24).
    static func matching(_ name: String) -> GSSection? {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        if let direct = allCases.first(where: { $0.rawValue.lowercased() == key || $0.title.lowercased() == key }) {
            return direct
        }
        guard let id = GlanceSettingsSnapshotMapping.resolveSectionID(name) else { return nil }
        return allCases.first { $0.rawValue.lowercased() == id.lowercased() }
    }

    var symbol: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .appearance: "circle.lefthalf.filled"
        case .sounds: "speaker.wave.2"
        case .notifications: "bell"
        case .shortcuts: "keyboard"
        case .insomnia: "moon.zzz"
        case .integrations: "link"
        case .murmure: "water.waves"
        case .polyglot: "globe"
        case .dictation: "mic"
        case .voice: "waveform"
        case .engine: "cpu"
        case .iPhone: "iphone"
        case .features: "switch.2"
        case .beamer: "rectangle.connected.to.line.below"
        case .tiling: "rectangle.split.2x2"
        case .shelf: "tray.fill"
        case .license: "key"
        case .permissions: "checkmark.shield"
        case .privacy: "lock.shield"
        case .diagnostics: "waveform.path.ecg.rectangle"
        case .about: "info.circle"
        }
    }
}

@MainActor
@Observable
final class GSNavigation {
    var section: GSSection = .general
    var meetingOpen = false
    var licenseKey = ""
    var licenseMessage: String?
}

/// The Settings window: 1080 x 780, the sidebar and the page panel.
@MainActor
final class GlanceSettingsWindowController: NSObject, NSWindowDelegate {
    let navigation = GSNavigation()
    private var window: NSWindow?
    private let context: GSContext

    init(context: GSContext) {
        self.context = context
    }

    var isKey: Bool { window?.isKeyWindow == true }
    /// For `zeus debug screenshot --window settings`.
    var debugWindow: NSWindow? { window }

    func show(_ section: GSSection? = nil) {
        if let section { navigation.section = section }
        if window == nil {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: GS.size),
                                  styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Zeus Settings"
            window.isReleasedWhenClosed = false
            window.delegate = self
            SettingsWindowChrome.apply(window, resolved: SettingsWindowChrome.resolved(for: window))
            let hosting = NSHostingView(rootView: GlanceSettingsRoot(navigation: navigation, context: context))
            hosting.sizingOptions = []
            window.contentView = hosting
            window.setFrame(NSRect(origin: .zero, size: GS.size), display: false)
            Self.positionBelowNotch(window)
            SettingsWindowChrome.apply(window, resolved: SettingsWindowChrome.resolved(for: window))
            self.window = window
        } else if let window {
            Self.positionBelowNotch(window)
        }
        context.refresh()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        MarkButtonVoice.settingsUp = true
    }

    /// Places Settings centered horizontally and below the closed notch band + user offset so the
    /// status-layer notch never overlaps the window header (traffic-light Close / titlebar hits).
    static func frameOriginBelowNotch(size: CGSize, visible: CGRect, topOffset: CGFloat) -> NSPoint {
        let notchClearance: CGFloat = max(18, topOffset + NotchClosedBodyLayout.belowNotch + 12)
        let safeTop = visible.maxY - notchClearance
        let x = (visible.minX + (visible.width - size.width) / 2).rounded()
        let centeredY = (visible.minY + (max(0, safeTop - visible.minY) - size.height) / 2).rounded()
        let maxYOrigin = safeTop - size.height
        let y = max(visible.minY, min(centeredY, maxYOrigin))
        return NSPoint(x: x, y: y)
    }

    private static func positionBelowNotch(_ window: NSWindow) {
        let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else {
            window.center()
            return
        }
        window.setFrameOrigin(Self.frameOriginBelowNotch(
            size: window.frame.size,
            visible: visible,
            topOffset: CGFloat(TopBarPositionModel.shared.offset)
        ))
    }

    /// Command-W and the red button end calibration without saving, whether or not the page's `onDisappear` fires.
    func windowWillClose(_ notification: Notification) {
        MarkButtonVoice.settingsUp = false
        context.drawnNotch?.send(.surfaceGone(.settingsClosed))
    }

    func windowDidMiniaturize(_ notification: Notification) {
        MarkButtonVoice.settingsUp = false
        context.drawnNotch?.send(.surfaceGone(.settingsMinimised))
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        MarkButtonVoice.settingsUp = true
    }

    func step(_ delta: Int) {
        let list = GSSection.shown
        let index = list.firstIndex(of: navigation.section) ?? 0
        navigation.section = list[min(max(index + delta, 0), list.count - 1)]
    }
}

struct GlanceSettingsRoot: View {
    let navigation: GSNavigation
    let context: GSContext
    @Environment(\.colorScheme) private var systemScheme
    @State private var storedTheme = UserDefaults.standard.string(forKey: WindowGlassPalette.storageKey)

    var body: some View {
        let resolved = WindowGlassPalette.resolve(stored: storedTheme, systemIsLight: systemScheme == .light)
        WindowGlassAppearance.install(resolved)
        return ZStack(alignment: .topLeading) {
            GS.window
                .contentShape(SettingsWindowHitShape(), eoFill: true)
            GSSidebar(navigation: navigation)
            GSPanelHost(navigation: navigation, context: context)
                .frame(width: GS.panelFrame.width, height: GS.panelFrame.height)
                .offset(x: GS.panelFrame.minX, y: GS.panelFrame.minY)
            SettingsWindowBand()
        }
        .background { SettingsChromeApplier(resolved: resolved) }
        .frame(width: GS.size.width, height: GS.size.height)
        .ignoresSafeArea()
        .preferredColorScheme(resolved == .light ? .light : .dark)
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in
            storedTheme = UserDefaults.standard.string(forKey: WindowGlassPalette.storageKey)
        }
    }
}

/// Logo tile, wordmark, three groups of items (28 pt apart, tighter when more rows show), version at the foot.
struct GSSidebar: View {
    let navigation: GSNavigation

    var body: some View {
        ZStack(alignment: .topLeading) {
            MascotTile(pose: .idle, side: CGFloat(SettingsChromeLayout.mark.width), animated: false)
                .offset(x: CGFloat(SettingsChromeLayout.mark.x), y: CGFloat(SettingsChromeLayout.mark.y))
            Text("Zeus").font(GS.wordmark).tracking(-1.6).foregroundStyle(GS.text)
                .offset(x: CGFloat(SettingsChromeLayout.wordmark.x), y: CGFloat(SettingsChromeLayout.wordmark.y))
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(GSSection.Group.allCases, id: \.self) { group in
                    Text(group.rawValue).font(GS.sidebarHead).foregroundStyle(GS.secondary)
                        .frame(height: GSSection.SidebarLayout.headingHeight, alignment: .leading)
                        .padding(.leading, 14)
                        .padding(.top, group == .settings ? 0 : GSSection.SidebarLayout.groupGap)
                        .padding(.bottom, GSSection.SidebarLayout.headingBottom)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(GSSection.shown.filter { $0.group == group }) { section in
                        item(section)
                    }
                }
            }
            .frame(width: 194)
            .offset(x: 12, y: GSSection.SidebarLayout.top)
            Text("Zeus \(Self.version)").font(OB.font(13)).foregroundStyle(GS.secondary).offset(x: 26, y: GSSection.SidebarLayout.versionY)
        }
    }

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1" }

    private func item(_ section: GSSection) -> some View {
        let selected = navigation.section == section
        let metrics = GSSection.SidebarLayout.rowMetrics(rowCount: GSSection.shown.count)
        return Button { navigation.section = section } label: {
            HStack(spacing: 0) {
                Image(systemName: section.symbol).font(.system(size: 15, weight: .regular))
                    .frame(width: 29, alignment: .leading)
                Text(section.title).font(GS.sidebarItem)
                Spacer()
            }
            .foregroundStyle(selected ? GS.selectedText : GS.text)
            .padding(.leading, 14)
            .frame(height: metrics.height)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? GS.selectedFill : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.bottom, metrics.gap)
        .accessibilityLabel(section.title)
        .accessibilityIdentifier("settings.sidebar.\(section.rawValue)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// The rounded panel: page title, subtitle, header glyph and the page's cards, scrolling.
struct GSPanelHost: View {
    let navigation: GSNavigation
    let context: GSContext

    var body: some View {
        let page = GSPageView(section: navigation.section, navigation: navigation, context: context)
            .padding(.leading, GS.pagePadding)
            .padding(.trailing, 28)
            .padding(.top, 25)
            .padding(.bottom, 32)
            .id(navigation.section)
        ZStack {
            RoundedRectangle(cornerRadius: GS.panelRadius, style: .continuous).fill(GS.panel)
            // QA7 round 11 (report-11.md): named surfaces that go through this exact view
            // (`murmur-settings`, every live `settings-<name>` in `SnapshotRenderer.swift`) rendered
            // a blank content pane under `ImageRenderer`'s one-shot `--snapshots` pass -- round 10
            // already found and documented this (`ImageRenderer` never lays out a `ScrollView` on a
            // headless render) and worked around it for the *new*, separately-named `settings-full-*`
            // surfaces it added, but never fixed this view itself, so every snapshot that still asks
            // for the real windowed `GlanceSettingsRoot`/`GSPanelHost` (sidebar and all, which
            // `settings-full-*` deliberately omits) was still blank. Fixed at the root instead of
            // adding yet another parallel surface name: skip the `ScrollView` entirely while
            // snapshotting (no live scrolling needed for a single static frame anyway) so
            // `ImageRenderer` lays out the real page content directly.
            // `fixedSize(vertical:)` hands the page its own height: a taller page would otherwise be
            // proposed the panel's height and centre its overflow, so long pages (Murmure, Voice)
            // rendered scrolled to the middle instead of from the top.
            if TopBarStyle.isSnapshot {
                // A flexible frame would grow with the page and the ZStack would then centre it in the panel;
                // a fixed height with top alignment keeps the page's first line at the panel's top edge.
                page.fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .top)
                    .frame(height: GS.panelFrame.height, alignment: .top)
                    .clipShape(RoundedRectangle(cornerRadius: GS.panelRadius, style: .continuous))
            } else {
                ScrollView(.vertical) { page }
                    // Last row never sits against the panel edge: the scroll content ends 28 pt higher.
                    .contentMargins(.bottom, 28, for: .scrollContent)
                    .scrollIndicators(.automatic)
                    .clipShape(RoundedRectangle(cornerRadius: GS.panelRadius, style: .continuous))
            }
            RoundedRectangle(cornerRadius: GS.panelRadius, style: .continuous).strokeBorder(GS.panelStroke, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

/// Page heading (Jakarta 29.5 title, subtitle, 24 pt glyph at the right) above the page's cards.
struct GSPageHeading: View {
    let section: GSSection
    let subtitle: String
    var body: some View {
        let _ = SnapshotPaneProbe.note(section.rawValue) // snapshot harness only; no-op outside snapshot mode
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 9) {
                Text(section.title).font(GS.pageTitle).tracking(-1.1).foregroundStyle(GS.text)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            Image(systemName: section.symbol).font(.system(size: 24, weight: .regular)).foregroundStyle(GS.text)
                .padding(.top, 8).accessibilityHidden(true)
        }
        .padding(.trailing, 3)
        .padding(.bottom, 31)
    }
}

/// Paints the AppKit window band to the glass palette and keeps the system titlebar line off.
@MainActor
enum SettingsWindowChrome {
    static func resolved(for window: NSWindow) -> WindowGlassPalette.Resolved {
        let stored = UserDefaults.standard.string(forKey: WindowGlassPalette.storageKey)
        let match = window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
        return WindowGlassPalette.resolve(stored: stored, systemIsLight: match == .aqua)
    }

    static func apply(_ window: NSWindow, resolved: WindowGlassPalette.Resolved) {
        let rgb = SettingsChromeLayout.background(resolved)
        window.backgroundColor = NSColor(
            srgbRed: CGFloat(rgb.red) / 255,
            green: CGFloat(rgb.green) / 255,
            blue: CGFloat(rgb.blue) / 255,
            alpha: 1)
        window.isOpaque = true
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = SettingsChromeLayout.showsTitlebarSeparator ? .line : .none
        window.appearance = NSAppearance(named: resolved == .light ? .aqua : .darkAqua)
        window.isMovableByWindowBackground = true
        let close = window.standardWindowButton(.closeButton)
        close?.isHidden = false
        close?.isEnabled = true
    }
}

/// Writes the palette onto the live window when the Settings theme changes.
private struct SettingsChromeApplier: NSViewRepresentable {
    var resolved: WindowGlassPalette.Resolved

    func makeNSView(context: Context) -> SettingsChromeAnchor {
        let view = SettingsChromeAnchor()
        view.resolved = resolved
        return view
    }

    func updateNSView(_ view: SettingsChromeAnchor, context: Context) {
        view.resolved = resolved
        view.applyIfNeeded()
    }
}

private final class SettingsChromeAnchor: NSView {
    var resolved = WindowGlassPalette.Resolved.dark
    private var applied: WindowGlassPalette.Resolved?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applied = nil
        applyIfNeeded()
    }

    func applyIfNeeded() {
        guard let window, applied != resolved else { return }
        applied = resolved
        SettingsWindowChrome.apply(window, resolved: resolved)
    }
}

/// The window fill stays painted, and the traffic-light cluster is a hole so Close receives the click.
private struct SettingsWindowHitShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        path.addRect(CGRect(x: 0, y: 0, width: CGFloat(SettingsChromeLayout.trafficWidth), height: CGFloat(SettingsChromeLayout.bandHeight)))
        return path
    }
}

/// The window band beside Close. Dragging here moves Settings. The traffic cluster is left to the system buttons.
private struct SettingsWindowBand: View {
    var body: some View {
        HStack(spacing: 0) {
            Color.clear
                .frame(width: CGFloat(SettingsChromeLayout.trafficWidth), height: CGFloat(SettingsChromeLayout.bandHeight))
                .allowsHitTesting(false)
            SettingsWindowBandDrag()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: CGFloat(SettingsChromeLayout.windowWidth), height: CGFloat(SettingsChromeLayout.bandHeight), alignment: .leading)
        .accessibilityHidden(true)
    }
}

private struct SettingsWindowBandDrag: NSViewRepresentable {
    func makeNSView(context: Context) -> SettingsWindowBandDragView { SettingsWindowBandDragView() }
    func updateNSView(_ view: SettingsWindowBandDragView, context: Context) {}
}

private final class SettingsWindowBandDragView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

/// `Zeus --settings-only [--settings-section permissions]`: only the Settings window (no notch, no
/// menu bar item), for live parity captures.
@MainActor
enum GSParity {
    static func runIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        guard arguments.contains("--settings-only") else { return false }
        NSApp.setActivationPolicy(.accessory)
        let services = OnboardingServices(permissions: PermissionsModel())
        let controller = GlanceSettingsWindowController(context: GSContext(services: services))
        var section: GSSection?
        if let flag = arguments.firstIndex(of: "--settings-section"), flag + 1 < arguments.count {
            section = GSSection(rawValue: arguments[flag + 1])
        }
        controller.show(section)
        keep = controller
        return true
    }

    private static var keep: GlanceSettingsWindowController?
}
