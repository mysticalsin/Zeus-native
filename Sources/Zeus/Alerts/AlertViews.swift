import AppKit
import SwiftUI
import ZeusCore

/// The alert under the notch speaks Accept, Snooze, Dismiss, and Reply when you point at it.
/// Titles stay unspoken. Nothing is opened, replied to, or dismissed.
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
    static let width: CGFloat = CGFloat(AlertCardHit.width)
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
    private var plan: AlertCardHit {
        AlertCardHit.plan(
            title: AlertCardHit.displayTitle(item.title, appName: item.appName),
            body: item.body,
            showsReply: AlertReply.supportsReply(item),
            hovered: showActions,
            decisionRow: isFront,
            badge: item.count > 1 || hiddenCount > 0)
    }
    private var height: CGFloat { settledLook ? CGFloat(plan.cardHeight) : Self.notchHeight }

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(AlertCardHit.rowGap)) {
            HStack(alignment: .top, spacing: CGFloat(AlertCardHit.iconGap)) {
                AlertAppIcon(bundleID: item.appID, size: CGFloat(AlertCardHit.icon))
                    .modifier(Stagger(index: 0, on: settledLook, reduceMotion: reduceMotion))
                VStack(alignment: .leading, spacing: CGFloat(AlertCardHit.textGap)) {
                    ForEach(Array(shownTitle.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(TopBarStyle.label(12.5, .semibold)).foregroundStyle(Theme.cloudPrimary).lineLimit(1)
                    }
                    .modifier(Stagger(index: 1, on: settledLook, reduceMotion: reduceMotion))
                    ForEach(Array(plan.bodyLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(TopBarStyle.label(11.5, .regular)).foregroundStyle(Theme.cloudSecondary).lineLimit(1)
                    }
                    .modifier(Stagger(index: 2, on: settledLook, reduceMotion: reduceMotion))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(item.spokenText)
                Spacer(minLength: 4)
                badges.modifier(Stagger(index: 2, on: settledLook, reduceMotion: reduceMotion))
            }
            if settledLook, isFront {
                if showActions {
                    replyRow.transition(.opacity)
                }
                decisionRow
            }
        }
        .padding(.horizontal, CGFloat(AlertCardHit.horizontalPadding))
        .padding(.vertical, settledLook ? CGFloat(AlertCardHit.verticalPadding) : 0)
        .frame(width: settledLook ? Self.width : Self.notchWidth, height: height, alignment: settledLook ? .top : .center)
        .clipped()
        .alertGlass(accent: accent, radius: radius, lifted: showActions)
        .overlay { sweepLayer.allowsHitTesting(false) }
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .offset(y: showActions ? -CGFloat(AlertCardHit.hoverLift) : 0)
        .animation(reduceMotion ? AlertStyle.crossfade(true) : AlertStyle.stretch, value: settledLook)
        .animation(reduceMotion ? AlertStyle.crossfade(true) : AlertStyle.stretch, value: showActions)
        .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { value in
            if isFront, value.translation.height < -24 { actions.dismiss(item.id) }
        })
        .onAppear(perform: land)
        .allowsHitTesting(isFront)
        .accessibilityElement(children: .contain)
        .accessibilityHidden(!isFront)
        .accessibilityAction(named: "Snooze for 10 minutes") { actions.snooze(item.id) }
        .modifier(AlertReplyAccess(enabled: AlertReply.supportsReply(item)) { actions.reply(item.id) })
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

    private var shownTitle: [String] {
        plan.titleLines.isEmpty ? [AlertCardHit.displayTitle(item.title, appName: item.appName)] : plan.titleLines
    }

    private var replyRow: some View {
        HStack(spacing: CGFloat(AlertCardHit.buttonGap)) {
            if AlertReply.supportsReply(item) {
                AlertActionButton(title: "Reply", symbol: "arrowshape.turn.up.left.fill", tint: accent) { actions.reply(item.id) }
            }
            AlertActionButton(title: "Snooze", symbol: "moon.zzz.fill") { actions.snooze(item.id) }
            Spacer(minLength: 0)
        }
    }

    private var decisionRow: some View {
        HStack(spacing: CGFloat(AlertCardHit.buttonGap)) {
            AlertActionButton(title: AlertCardHit.acceptWord, symbol: "arrow.up.forward.app.fill",
                              filled: true, tint: accent, minWidth: CGFloat(AlertCardHit.acceptMinWidth)) { actions.open(item.id) }
            AlertActionButton(title: AlertCardHit.dismissWord, symbol: "xmark",
                              minWidth: CGFloat(AlertCardHit.dismissMinWidth)) { actions.dismiss(item.id) }
                .keyboardShortcut(.cancelAction)
            Spacer(minLength: 0)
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

struct AlertActions {
    var open: (String) -> Void = { _ in }
    var reply: (String) -> Void = { _ in }
    var dismiss: (String) -> Void = { _ in }
    var snooze: (String) -> Void = { _ in }
}

struct AlertActionButton: View {
    let title: String
    let symbol: String
    var filled = false
    var tint: Color? = nil
    var minWidth: CGFloat = 0
    let action: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .font(TopBarStyle.label(10.5, .semibold))
                .foregroundStyle(filled || tint != nil ? Theme.cloudPrimary : Theme.cloudSecondary)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .frame(minWidth: minWidth, minHeight: CGFloat(AlertCardHit.buttonHeight))
                .background(Capsule().fill(fill))
                .overlay(Capsule().strokeBorder(Color.white.opacity(focused ? 0.9 : 0), lineWidth: focused ? 1.5 : 0))
        }
        .buttonStyle(PressableStyle())
        .focused($focused)
        .accessibilityLabel(title)
    }

    private var fill: Color {
        if filled { return (tint ?? Theme.accent).opacity(0.92) }
        return (tint ?? Color.white).opacity(tint == nil ? 0.07 : 0.26)
    }
}

/// Reply stays a named action when the card can open one, including before the pointer reveals the row.
private struct AlertReplyAccess: ViewModifier {
    var enabled: Bool
    var reply: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAction(named: "Reply") { reply() }
        } else {
            content
        }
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
        .animation(reduceMotion ? AlertStyle.crossfade(true) : AlertStyle.stretch, value: stack.visible.map(\.id))
        .onHover(perform: onHover)
    }
}
