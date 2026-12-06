import AppKit
import SwiftUI
import ZeusCore

/// The alert under the notch speaks Accept, Dismiss, Snooze, and Reply when you point at it.
/// Titles stay unspoken. Nothing is opened, replied to, or cleared.
enum NotchAlertVoice {
    @MainActor static var speakAlert: () -> Void = {}
}

// MARK: Shared material

/// Dark glass used by every alert surface: a 1 px inner highlight and a very low accent glow.
/// Reduce Transparency swaps the material for a solid fill. No new colours: Theme tokens plus the per-app accent.
struct AlertGlass: ViewModifier {
    var accent: Color = Theme.accent
    var radius: CGFloat = 22
    var lifted = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                if reduceTransparency {
                    shape.fill(Theme.storm)
                } else {
                    shape.fill(Theme.storm.opacity(0.92)).background(.ultraThinMaterial, in: shape)
                }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.18), Color.white.opacity(0.02)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .shadow(color: accent.opacity(0.14), radius: lifted ? 18 : 14, y: lifted ? 8 : 6)
    }
}

extension View {
    func alertGlass(accent: Color = Theme.accent, radius: CGFloat = 22, lifted: Bool = false) -> some View {
        modifier(AlertGlass(accent: accent, radius: radius, lifted: lifted))
    }
}

enum AlertStyle {
    static let stretch = Animation.spring(response: AlertMotion.stretchResponse, dampingFraction: AlertMotion.stretchDamping)
    static func crossfade(_ reduceMotion: Bool) -> Animation? { reduceMotion ? .easeInOut(duration: AlertMotion.reducedFade) : nil }
    static func transition(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        // Back into the notch: shrinks toward its width and height, anchored at the top, content fading first.
        return .asymmetric(
            insertion: .identity,
            removal: .modifier(active: CollapseIntoNotch(progress: 1), identity: CollapseIntoNotch(progress: 0)))
    }
}

/// Collapse back into the notch silhouette (185 x 32 against the 360 x 64 capsule).
private struct CollapseIntoNotch: ViewModifier {
    var progress: Double
    func body(content: Content) -> some View {
        content
            .scaleEffect(x: 1 - 0.49 * progress, y: 1 - 0.5 * progress, anchor: .top)
            .offset(y: -6 * progress)
            .opacity(1 - progress)
    }
}

// MARK: Incoming alert

/// One glass capsule. It starts as the notch silhouette, stretches down with a spring, then its content
/// appears in order (icon, title, body, 60 ms apart) and a luminous edge sweeps around it once.
/// Everything is a one-shot animation: after `AlertMotion.sweepDuration` the card owns no running animation.
struct AlertCapsule: View {
    static let width: CGFloat = NotificationCardLayout.cardWidth
    static let notchWidth: CGFloat = 185
    static let notchHeight: CGFloat = 32

    let item: AlertItem
    let depth: Int
    let hovered: Bool
    var hiddenCount = 0
    var actions = AlertActions()

    @State private var landed: Bool
    @State private var sweep: Double
    @State private var sweepDone: Bool
    private var reduceMotion: Bool { Motion.reduced }

    init(item: AlertItem, depth: Int, hovered: Bool, hiddenCount: Int = 0, startSettled: Bool = false, actions: AlertActions = AlertActions()) {
        self.item = item; self.depth = depth; self.hovered = hovered; self.hiddenCount = hiddenCount; self.actions = actions
        _landed = State(initialValue: startSettled)
        _sweep = State(initialValue: startSettled ? 1 : 0)
        _sweepDone = State(initialValue: startSettled)
    }

    private var isFront: Bool { depth == 0 }
    private var settledLook: Bool { landed || reduceMotion }
    private var showActions: Bool { hovered && isFront }
    private var accent: Color { AppIconCache.shared.entry(for: item.appID).accent }
    private var radius: CGFloat { settledLook ? 22 : 10 }
    private var showsReply: Bool { AlertReply.supportsReply(item) }
    /// Full card: body lines, the action rows, and no fixed height that cuts Accept off.
    private var layout: NotificationCardLayout.Plan {
        NotificationCardLayout.plan(body: item.body, showsReply: showsReply, showsSnooze: true, actionsVisible: showActions)
    }
    private var height: CGFloat { settledLook ? layout.cardHeight : Self.notchHeight }

    var body: some View {
        VStack(spacing: NotificationCardLayout.rowGap) {
            HStack(spacing: 10) {
                AlertAppIcon(bundleID: item.appID, size: 30)
                    .modifier(Stagger(index: 0, on: settledLook, reduceMotion: reduceMotion))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title.isEmpty ? item.appName : item.title)
                        .font(TopBarStyle.label(12.5, .semibold)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
                        .modifier(Stagger(index: 1, on: settledLook, reduceMotion: reduceMotion))
                    if !item.body.isEmpty {
                        Text(item.body)
                            .font(TopBarStyle.label(11.5, .regular)).foregroundStyle(Theme.cloudSecondary)
                            .lineLimit(max(layout.bodyLines, 1))
                            .modifier(Stagger(index: 2, on: settledLook, reduceMotion: reduceMotion))
                    }
                }
                Spacer(minLength: 4)
                badges.modifier(Stagger(index: 2, on: settledLook, reduceMotion: reduceMotion))
            }
            if showActions {
                NotificationCardActions(showsReply: showsReply, showsSnooze: true,
                                        contentWidth: NotificationCardLayout.contentWidth, tint: accent,
                                        reply: { actions.reply(item.id) }, snooze: { actions.snooze(item.id) },
                                        dismiss: { actions.dismiss(item.id) }, accept: { actions.open(item.id) })
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, NotificationCardLayout.horizontalPadding)
        .padding(.top, NotificationCardLayout.topPadding)
        .padding(.bottom, NotificationCardLayout.bottomPadding)
        .frame(width: settledLook ? Self.width : Self.notchWidth, height: height, alignment: .top)
        // Round the content to the glass. A rectangular clip cut the corner stroke.
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .alertGlass(accent: accent, radius: radius, lifted: showActions)
        .overlay { sweepLayer.allowsHitTesting(false) }
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .offset(y: showActions ? -2 : 0)
        .animation(reduceMotion ? AlertStyle.crossfade(true) : AlertStyle.stretch, value: settledLook)
        .animation(reduceMotion ? AlertStyle.crossfade(true) : AlertStyle.stretch, value: showActions)
        .gesture(DragGesture(minimumDistance: 12).onEnded { value in
            if isFront, value.translation.height < -24 { actions.dismiss(item.id) }
        })
        .onAppear(perform: land)
        .allowsHitTesting(isFront)
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(!isFront)
        .accessibilityLabel(item.spokenText)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the app.")
        .accessibilityAction { actions.open(item.id) }
        .accessibilityAction(named: Text(NotificationCardLayout.acceptTitle)) { actions.open(item.id) }
        .accessibilityAction(named: Text(NotificationCardLayout.dismissTitle)) { actions.dismiss(item.id) }
        .accessibilityAction(named: "Snooze for 10 minutes") { actions.snooze(item.id) }
        .modifier(AlertReplyAccess(enabled: showsReply) { actions.reply(item.id) })
        .accessibilityAction(.escape) { actions.dismiss(item.id) }
    }

    @ViewBuilder private var badges: some View {
        HStack(spacing: 4) {
            if item.count > 1 {
                Text("x\(item.count)").font(TopBarStyle.label(10, .semibold).monospacedDigit())
                    .foregroundStyle(Theme.cloudSecondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            if isFront, hiddenCount > 0 {
                Text("+\(hiddenCount)").font(TopBarStyle.label(10, .semibold).monospacedDigit())
                    .foregroundStyle(Theme.cloudPrimary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(accent.opacity(0.25)))
                    .accessibilityLabel("\(hiddenCount) more alerts")
            }
        }
    }

    /// A conic gradient in the app accent rotates once around the card, masked to a 1.5 pt border and fading out.
    /// Rotation is the only thing animated, and the layer leaves the tree when it ends.
    @ViewBuilder private var sweepLayer: some View {
        if !sweepDone, !reduceMotion, depth == 0 {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            AngularGradient(colors: [accent.opacity(0), accent, Color.white.opacity(0.9), accent.opacity(0)], center: .center)
                .frame(width: Self.width * 2, height: Self.width * 2)
                .rotationEffect(.degrees(sweep * 360))
                .opacity(1 - 0.9 * sweep)
                .frame(width: Self.width, height: height)
                .mask { shape.strokeBorder(lineWidth: 1.5).frame(width: Self.width, height: height) }
        }
    }

    private func land() {
        guard !landed else { return }
        landed = true
        guard isFront, !reduceMotion else { sweepDone = true; return }
        withAnimation(.linear(duration: AlertMotion.sweepDuration).delay(0.05)) { sweep = 1 }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(AlertMotion.sweepDuration + 0.1))
            sweepDone = true
        }
    }
}

/// Content that fades and rises 3 pt after the shape lands, `index` steps of 60 ms apart.
private struct Stagger: ViewModifier {
    let index: Int
    let on: Bool
    let reduceMotion: Bool
    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .offset(y: on || reduceMotion ? 0 : 3)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2).delay(AlertMotion.contentDelay(index: index)), value: on)
    }
}

/// Accept and Dismiss, plus Reply and Snooze when that card has them.
/// Accept moves to the next row when `NotificationCardLayout` says the shared row is too tight.
/// Reply is a VoiceOver action only when the card can open a reply. Otherwise it would duplicate Accept.
private struct AlertReplyAccess: ViewModifier {
    var enabled: Bool
    var action: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAction(named: Text(NotificationCardLayout.replyTitle), action)
        } else {
            content
        }
    }
}

struct NotificationCardActions: View {
    var showsReply = false
    var showsSnooze = false
    var contentWidth: CGFloat
    var tint: Color = Theme.accent
    var reply: () -> Void = {}
    var snooze: () -> Void = {}
    let dismiss: () -> Void
    let accept: () -> Void

    var body: some View {
        let plan = NotificationCardLayout.plan(body: "", showsReply: showsReply, showsSnooze: showsSnooze,
                                               actionsVisible: true, contentWidth: contentWidth)
        VStack(alignment: .trailing, spacing: NotificationCardLayout.rowGap) {
            HStack(spacing: NotificationCardLayout.actionSpacing) {
                ForEach(plan.sharedTitles, id: \.self) { title in
                    button(title)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: NotificationCardLayout.actionRowHeight)
            if plan.acceptOnOwnRow {
                HStack(spacing: NotificationCardLayout.actionSpacing) {
                    Spacer(minLength: 0)
                    button(NotificationCardLayout.acceptTitle)
                }
                .frame(minHeight: NotificationCardLayout.actionRowHeight)
            }
        }
    }

    @ViewBuilder private func button(_ title: String) -> some View {
        switch title {
        case NotificationCardLayout.replyTitle:
            AlertActionButton(title: title, symbol: "arrowshape.turn.up.left.fill", tint: tint, action: reply)
        case NotificationCardLayout.snoozeTitle:
            AlertActionButton(title: title, symbol: "moon.zzz.fill", tint: nil, action: snooze)
        case NotificationCardLayout.dismissTitle:
            AlertActionButton(title: title, symbol: "xmark", tint: nil, action: dismiss)
                .keyboardShortcut(.cancelAction)
        default:
            AlertActionButton(title: title, symbol: "checkmark", tint: tint, action: accept)
        }
    }
}

struct AlertActions {
    var open: (String) -> Void = { _ in }
    var reply: (String) -> Void = { _ in }
    var dismiss: (String) -> Void = { _ in }
    var snooze: (String) -> Void = { _ in }
}

struct AlertActionButton: View {
    let title: String
    let symbol: String
    let tint: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .font(TopBarStyle.label(10.5, .semibold))
                .foregroundStyle(tint == nil ? Theme.cloudSecondary : Theme.cloudPrimary)
                .padding(.horizontal, 9).frame(height: 24)
                .background(Capsule().fill((tint ?? Color.white).opacity(tint == nil ? 0.07 : 0.26)))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(title)
    }
}

/// Up to three cards fan behind the newest one; the front card carries a "+N" chip for the rest.
struct AlertStackView: View {
    let stack: AlertStack
    var settled = false
    var actions = AlertActions()
    var onHover: (Bool) -> Void = { _ in }
    private var reduceMotion: Bool { Motion.reduced }

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(Array(stack.visible.enumerated()), id: \.element.id) { depth, item in
                AlertCapsule(item: item, depth: depth, hovered: stack.isHovered, hiddenCount: stack.hiddenCount,
                             startSettled: settled, actions: actions)
                    .scaleEffect(1 - 0.06 * CGFloat(depth), anchor: .top)
                    .offset(y: 8 * CGFloat(depth))
                    .opacity(1 - 0.45 * Double(depth))
                    .zIndex(Double(-depth))
                    .transition(AlertStyle.transition(reduceMotion: reduceMotion))
            }
        }
        .frame(width: AlertCapsule.width, alignment: .top)
        // The glow draws in this margin. Without it a parent clip squares the glass.
        .padding(.horizontal, NotificationCardLayout.chromeBleed)
        .padding(.bottom, NotificationCardLayout.chromeBleed)
        .animation(reduceMotion ? AlertStyle.crossfade(true) : AlertStyle.stretch, value: stack.visible.map(\.id))
        .onHover(perform: onHover)
    }
}
