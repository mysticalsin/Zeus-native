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
            ZeusWindowSharing.applyCurrent(to: window)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.title = "Zeus Settings"
            window.delegate = self
            let hosting = SettingsChromeHostingView(rootView: ScrollsWhenShort(content: GlanceSettingsRoot(navigation: navigation, context: context)))
            hosting.sizingOptions = []
            window.contentView = hosting
            window.setFrame(NSRect(origin: .zero, size: GS.size), display: false)
            Self.positionBelowNotch(window)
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
        let point = SettingsWindowPlacement.origin(
            size: size, visible: visible, topOffset: topOffset, notchBand: NotchClosedBodyLayout.belowNotch)
        return NSPoint(x: point.x, y: point.y)
    }

    /// Opens on the screen under the pointer, and never taller than it.
    private static func positionBelowNotch(_ window: NSWindow) {
        let screens = NSScreen.screens
        let pointed = SettingsWindowPlacement.screenIndex(of: NSEvent.mouseLocation, frames: screens.map(\.frame))
        let screen = pointed.map { screens[$0] } ?? window.screen ?? NSScreen.main ?? screens.first
        guard let visible = screen?.visibleFrame else {
            window.center()
            return
        }
        let offset = CGFloat(TopBarPositionModel.shared.offset)
        let size = SettingsWindowPlacement.fittedSize(
            GS.size, visible: visible, topOffset: offset, notchBand: NotchClosedBodyLayout.belowNotch)
        window.setFrame(NSRect(origin: Self.frameOriginBelowNotch(size: size, visible: visible, topOffset: offset),
                               size: size), display: false)
    }

    /// Command-W and the red button end calibration without saving, whether or not the page's `onDisappear` fires.
    /// They also stop any shortcut recorder so global hot keys come back.
    func windowWillClose(_ notification: Notification) {
        ShortcutRecorderModel.cancelListening()
        MarkButtonVoice.settingsUp = false
        context.drawnNotch?.send(.surfaceGone(.settingsClosed))
    }

    func windowDidMiniaturize(_ notification: Notification) {
        ShortcutRecorderModel.cancelListening()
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

/// The glass runs under the traffic lights. Clicks on those lights belong to the window buttons,
/// not to the SwiftUI fill that covers the band. Live buttons win when AppKit has placed them
/// a point or two off the measured frames.
final class SettingsChromeHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let inWindow = superview?.convert(point, to: nil) ?? point
        if SettingsWindowPlacement.yields(viewPoint: inWindow, viewSize: bounds.size) { return nil }
        if let window {
            let slop = SettingsWindowPlacement.liveButtonSlop
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                guard let button = window.standardWindowButton(kind) else { continue }
                let frame = button.convert(button.bounds, to: nil).insetBy(dx: -slop, dy: -slop)
                if frame.contains(inWindow) { return nil }
            }
        }
        return super.hitTest(point)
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
            GSSidebar(navigation: navigation)
            GSPanelHost(navigation: navigation, context: context)
                .frame(width: GS.panelFrame.width, height: GS.panelFrame.height)
                .offset(x: GS.panelFrame.minX, y: GS.panelFrame.minY)
        }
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
            MascotTile(pose: .idle, side: SettingsWindowPlacement.mascotSide, animated: false)
                .offset(x: SettingsWindowPlacement.mascotX, y: SettingsWindowPlacement.mascotY)
            Text("Zeus").font(GS.wordmark).tracking(-1.6).foregroundStyle(GS.text)
                .offset(x: SettingsWindowPlacement.wordmarkX, y: SettingsWindowPlacement.wordmarkY)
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
            .environment(\.gsNavigation, navigation)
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

private struct GSNavigationKey: EnvironmentKey {
    static let defaultValue: GSNavigation? = nil
}

private extension EnvironmentValues {
    var gsNavigation: GSNavigation? {
        get { self[GSNavigationKey.self] }
        set { self[GSNavigationKey.self] = newValue }
    }
}

/// Page heading (Jakarta 29.5 title, subtitle, 24 pt glyph at the right) above the page's cards.
struct GSPageHeading: View {
    let section: GSSection
    let subtitle: String
    @Environment(\.gsNavigation) private var navigation
    @State private var query = ""
    @State private var justReset = false

    private var catalogSection: SettingsNavigation.Section? {
        switch section {
        case .general: .general
        case .appearance: .appearance
        case .sounds: .sounds
        case .notifications: .notifications
        case .shortcuts: .shortcuts
        case .insomnia: .keepAwake
        case .integrations: .integrations
        case .dictation, .murmure: .dictation
        case .voice: .voice
        case .features: .agents
        case .tiling: .tiling
        case .shelf: .shelf
        case .permissions: .permissions
        case .privacy: .privacy
        case .diagnostics: .diagnostics
        case .about: .about
        case .license: .license
        case .iPhone: .iPhone
        case .polyglot, .engine, .beamer: nil
        }
    }

    private var searchHits: [SettingOption] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        return Array(SettingsCatalog.search(needle).filter { targetSection(for: $0) != nil }.prefix(6))
    }

    private func targetSection(for option: SettingOption) -> GSSection? {
        let target: String
        if option.id.hasPrefix("privacy.") { target = "privacy" }
        else if option.id.hasPrefix("beamer.") { target = "beamer" }
        else if option.id.hasPrefix("about.") { target = "about" }
        else if option.id == "fastPath.enabled" { target = "engine" }
        else if option.id == "dictation.engine" { target = "murmure" }
        else if option.id == "insomnia.lidClosed" { target = "insomnia" }
        else if option.id == "keepAwake.whileMusic" { target = "general" }
        else if option.group == "Utilities" || option.section == .agents || option.section == .teleprompter { target = "features" }
        else { target = option.section.rawValue }
        guard let resolved = GSSection.matching(target), resolved.isShown else { return nil }
        return resolved
    }

    private func jump(to option: SettingOption) {
        if let resolved = targetSection(for: option) {
            navigation?.section = resolved
        }
        query = ""
    }

    var body: some View {
        let _ = SnapshotPaneProbe.note(section.rawValue) // snapshot harness only; no-op outside snapshot mode
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(section.title).font(GS.pageTitle).tracking(-1.1).foregroundStyle(GS.text)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer()
                if !TopBarStyle.isSnapshot {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12))
                                .foregroundStyle(GS.secondary)
                                .accessibilityHidden(true)
                            TextField("Search settings", text: $query)
                                .textFieldStyle(.plain)
                                .font(GS.rowText)
                                .foregroundStyle(GS.text)
                                .frame(width: 150)
                                .accessibilityLabel("Search settings")
                                .onSubmit {
                                    if let first = searchHits.first { jump(to: first) }
                                }
                            if !query.isEmpty {
                                Button { query = "" } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(GS.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Clear settings search")
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.card))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.cardStroke, lineWidth: 1))

                        if let resetSection = catalogSection, SettingsStore.shared.resettable(resetSection) {
                            Button(justReset ? "Reset" : "Reset section") {
                                SettingsStore.shared.reset(resetSection)
                                justReset = true
                            }
                            .buttonStyle(GSButtonStyle())
                            .accessibilityLabel("Reset \(section.title) settings to defaults")
                        }
                    }
                    .padding(.top, 4)
                }
                Image(systemName: section.symbol).font(.system(size: 24, weight: .regular)).foregroundStyle(GS.text)
                    .padding(.top, 8).accessibilityHidden(true)
            }
            if !TopBarStyle.isSnapshot, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if searchHits.isEmpty {
                        Text("No matching settings for \u{201C}\(query)\u{201D}.")
                            .font(GS.rowText)
                            .foregroundStyle(GS.secondary)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(searchHits) { option in
                            Button { jump(to: option) } label: {
                                HStack(spacing: 8) {
                                    Text(option.title)
                                        .font(OB.font(12.5, .medium))
                                        .foregroundStyle(GS.text)
                                    Text((targetSection(for: option)?.title) ?? option.section.title)
                                        .font(OB.font(11.5))
                                        .foregroundStyle(GS.secondary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(GS.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.card))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(GS.window))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(GS.cardStroke, lineWidth: 1))
            }
        }
        .padding(.trailing, 3)
        .padding(.bottom, 31)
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

/// The page is drawn for 780 points of height. On a shorter screen the whole window scrolls.
struct ScrollsWhenShort<Content: View>: View {
    let content: Content

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.height + 0.5 >= GS.size.height {
                content
            } else {
                ScrollView(.vertical) { content.frame(width: GS.size.width, height: GS.size.height) }
            }
        }
        .ignoresSafeArea()
    }
}
