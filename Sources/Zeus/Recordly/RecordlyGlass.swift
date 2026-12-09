import SwiftUI
import ZeusCore

// Shared glass pieces for the Record page. Pure drawing: every number comes from ZeusCore (RecordlyVisuals).
// Nothing here owns a timer. Animations are one-shot, or live in views that exist only while capturing and run on
// the display's own clock (DisplaySynchronizedView), which stops off screen, in Reduce Motion and in snapshots.

// MARK: Glass frame

/// The preview and clip frame: dark liquid glass with a top highlight, a hairline edge and soft depth.
struct RecordlyGlassFrame: ViewModifier {
    var radius: CGFloat = 16
    var glow: Color = Theme.accent
    var glowOpacity: Double = 0.16
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                if reduceTransparency {
                    shape.fill(Color(hex: 0x171A21))
                } else {
                    shape.fill(Color.black.opacity(0.30))
                        .overlay(shape.fill(LinearGradient(colors: [Color.white.opacity(0.09), .clear],
                                                           startPoint: .top, endPoint: .center)))
                }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.26), Color.white.opacity(0.05)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .shadow(color: reduceTransparency ? .clear : glow.opacity(glowOpacity), radius: 16, y: 7)
    }
}

extension View {
    func recordlyGlassFrame(radius: CGFloat = 16, glow: Color = Theme.accent, glowOpacity: Double = 0.16) -> some View {
        modifier(RecordlyGlassFrame(radius: radius, glow: glow, glowOpacity: glowOpacity))
    }
}

// MARK: Entrance

/// Staggered entrance when the page appears: a short rise and fade, item by item (about 0.35 s in all).
/// Reduce Motion: no movement and no stagger, a plain cross-fade. Snapshots, and views that come back after the
/// page already played its entrance (`enabled: false`), start settled.
struct RecordlyEntranceModifier: ViewModifier {
    let item: RecordlyEntrance.Item
    private var reduceMotion: Bool { Motion.reduced }
    @State private var shown: Bool

    init(item: RecordlyEntrance.Item, enabled: Bool = true) {
        self.item = item
        _shown = State(initialValue: TopBarStyle.isSnapshot || !enabled)
    }

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : RecordlyEntrance.offset(reduceMotion: reduceMotion))
            .animation(.easeOut(duration: reduceMotion ? Motion.crossfadeDuration : RecordlyEntrance.itemDuration)
                .delay(RecordlyEntrance.delay(item, reduceMotion: reduceMotion)), value: shown)
            .onAppear { shown = true }
    }
}

extension View {
    func recordlyEntrance(_ item: RecordlyEntrance.Item, enabled: Bool = true) -> some View {
        modifier(RecordlyEntranceModifier(item: item, enabled: enabled))
    }
}

// MARK: Live frame and countdown numeral

/// A thin red frame around the preview that breathes slowly. Exists only while capturing, so its repeating
/// animation stops the moment the view goes away. Still under Reduce Motion.
struct RecordlyLiveFrame: View {
    let opacity: Double
    private var reduceMotion: Bool { Motion.reduced }
    @State private var breathing = false

    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(TopBarStyle.rec, lineWidth: 2)
            .shadow(color: TopBarStyle.rec.opacity(0.5), radius: breathing ? 7 : 2)
            .opacity(opacity * (breathing ? 1 : 0.7))
            .allowsHitTesting(false)
            .onAppear {
                guard !reduceMotion, !TopBarStyle.isSnapshot else { return }
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { breathing = true }
            }
            .accessibilityHidden(true)
    }
}

/// The large 3, 2, 1 over the preview. The numeral springs in once per second on the display's own clock, which
/// exists only during the countdown and stops when it ends. Reduce Motion: the digit cross-fades and holds still.
struct RecordlyCountdownNumeral: View {
    let remaining: Int
    let beganAt: Date?
    private var reduceMotion: Bool { Motion.reduced }

    var body: some View {
        if reduceMotion || TopBarStyle.isSnapshot {
            numeral(scale: 1, opacity: 1)
        } else {
            DisplaySynchronizedView(until: beganAt?.addingTimeInterval(Double(RecordlyCountdown.seconds))) { context in
                let elapsed = beganAt.map { context.date.timeIntervalSince($0) } ?? 0
                let fraction = RecordlyCountdownVisual.stepFraction(elapsed: elapsed)
                numeral(scale: RecordlyCountdownVisual.numeralScale(stepFraction: fraction),
                        opacity: RecordlyCountdownVisual.numeralOpacity(stepFraction: fraction))
            }
        }
    }

    private func numeral(scale: Double, opacity: Double) -> some View {
        Text(RecordlyCountdownVisual.numeral(remaining: remaining) ?? "")
            .font(TopBarStyle.label(88, .bold).monospacedDigit())
            .foregroundStyle(Theme.cloudPrimary)
            .shadow(color: Color.black.opacity(0.45), radius: 12, y: 3)
            .scaleEffect(scale)
            .opacity(opacity)
            .id(remaining)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: Meters

/// Holds the smoothing state between frames. Not observed: only the meter's own clock reads it.
final class RecordlyMeterBox {
    var meter = RecordlyLevelMeter()
    var last: Date?

    func advance(to date: Date, peak: Float) -> Double {
        let dt = last.map { date.timeIntervalSince($0) } ?? 0
        last = date
        return meter.step(target: RecordlyLevelMeter.perceptual(peak: peak), dt: dt)
    }
}

/// A row of small segments. Lit segments are the accent; nothing red.
struct RecordlyMeterBars: View {
    let value: Double
    var count = 12
    var enabled = true

    var body: some View {
        let lit = RecordlyLevelMeter.litSegments(value: value, count: count)
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index < lit ? Theme.accent : Color.white.opacity(0.12))
                    .frame(width: 5, height: 9)
            }
        }
        .opacity(enabled ? 1 : 0.4)
    }
}

/// Mic and system level meters inside the live capsule. The system meter reads the capture engine's latest peak
/// at the display's own rate (no 30 fps cap) on a clock that exists only while recording and stops off screen.
/// The Mic row shows only when microphone capture is on.
struct RecordlyLiveMeters: View {
    let recordly: RecordlyController
    private var reduceMotion: Bool { Motion.reduced }
    @State private var box = RecordlyMeterBox()
    @State private var micBox = RecordlyMeterBox()

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if RecordlyLiveMeterRows.showsMic(recordly.audio) {
                row(symbol: "mic", title: "Mic") { micBars }
            }
            row(symbol: "speaker.wave.2", title: "System") { systemBars }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(recordly.audio.systemAudio ? "Audio levels" : (recordly.audio.microphone ? "Microphone level" : "Audio is off"))
    }

    @ViewBuilder
    private var micBars: some View {
        if !recordly.audio.microphone {
            RecordlyMeterBars(value: 0, enabled: false)
        } else if reduceMotion || TopBarStyle.isSnapshot {
            RecordlyMeterBars(value: TopBarStyle.isSnapshot ? 0.45 : 0)
        } else {
            DisplaySynchronizedView { context in
                RecordlyMeterBars(value: micBox.advance(to: context.date, peak: recordly.micAudioPeak()))
            }
        }
    }

    @ViewBuilder
    private var systemBars: some View {
        if !recordly.audio.systemAudio {
            RecordlyMeterBars(value: 0, enabled: false)
        } else if reduceMotion || TopBarStyle.isSnapshot {
            RecordlyMeterBars(value: TopBarStyle.isSnapshot ? 0.55 : 0)
        } else {
            DisplaySynchronizedView { context in
                RecordlyMeterBars(value: box.advance(to: context.date, peak: recordly.systemAudioPeak()))
            }
        }
    }

    private func row<Bars: View>(symbol: String, title: String, @ViewBuilder bars: () -> Bars) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.cloudSecondary)
                .frame(width: 14)
            Text(title).font(TopBarStyle.label(9, .semibold)).foregroundStyle(Theme.cloudSecondary).frame(width: 36, alignment: .leading)
            bars()
        }
    }
}

// MARK: Live capsule

/// Glass capsule while a capture is starting, recording, or saving.
/// Starting and Saving stay quiet. The red dot and the red timer appear only while recording.
struct RecordlyLiveCapsule: View {
    let recordly: RecordlyController
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if recordly.isRecording {
                    RecordlyPulseDotView()
                } else {
                    Circle().fill(Theme.cloudPrimary.opacity(0.45)).frame(width: 9, height: 9)
                        .frame(width: 20, height: 20)
                        .accessibilityLabel(recordly.isStopping ? "Saving" : "Starting")
                }
                Text(recordly.isStopping ? "Saving" : (recordly.isStarting ? "Starting" : "Recording"))
                    .font(TopBarStyle.label(12, .semibold)).foregroundStyle(Theme.cloudPrimary)
                if recordly.isStarting || recordly.isStopping { ProgressView().controlSize(.small) }
                Spacer(minLength: 6)
                timer
            }
            if let name = recordly.selectedSourceName {
                Text(name).font(TopBarStyle.label(10)).foregroundStyle(Theme.cloudSecondary).lineLimit(1)
            }
            if recordly.isRecording { RecordlyLiveMeters(recordly: recordly) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .recordlyGlassFrame(radius: 18, glow: recordly.isRecording ? TopBarStyle.rec : Theme.accent,
                            glowOpacity: reduceTransparency ? 0 : 0.12)
    }

    /// A run-loop tick twice a second (so the seconds turn over on time) that stops when the window is hidden and
    /// does not exist when nothing shows it. Unlike a TimelineView it does not lay out the panel every frame.
    private var timer: some View {
        let reduceMotion = Motion.reduced
        return TickingView(interval: 0.5) { context in
            let seconds = recordly.startedAt.map { max(0, context.date.timeIntervalSince($0)) } ?? recordly.elapsed
            Text(RecordlyElapsed.format(seconds))
                .font(TopBarStyle.label(26, .bold).monospacedDigit())
                .foregroundStyle(recordly.isRecording ? TopBarStyle.rec : Theme.cloudPrimary)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .accessibilityLabel("Elapsed time")
                .accessibilityValue(RecordlyElapsed.spoken(seconds))
        }
    }
}

/// The live dot with a slow halo. Standing still under Reduce Motion.
struct RecordlyPulseDotView: View {
    private var reduceMotion: Bool { Motion.reduced }
    @State private var pulsing = false

    var body: some View {
        Circle().fill(TopBarStyle.rec).frame(width: 9, height: 9)
            .overlay {
                Circle().strokeBorder(TopBarStyle.rec.opacity(0.6), lineWidth: 1.5)
                    .scaleEffect(pulsing ? 2.4 : 1).opacity(pulsing ? 0 : 0.8)
            }
            .frame(width: 20, height: 20)
            .onAppear {
                guard !reduceMotion, !TopBarStyle.isSnapshot else { return }
                withAnimation(.easeOut(duration: 1.5).repeatForever(autoreverses: false)) { pulsing = true }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Recording")
    }
}

// MARK: Selection capsule

/// The top-bar selected surface: a fill and a rim from `SurfaceAffordance`. Off has neither.
/// Reduce Transparency uses a solid fill so the state does not depend on blending.
enum SelectionCapsule {
    static func fill(selected: Bool, reduceTransparency: Bool) -> Color {
        guard selected else { return .clear }
        return reduceTransparency ? Color(hex: 0x3A4150) : Color.white.opacity(SurfaceAffordance.fill(selected: true))
    }

    static func stroke(selected: Bool) -> Color {
        Color.white.opacity(SurfaceAffordance.stroke(selected: selected))
    }
}

// MARK: Source chip

/// One toggle chip with a clear state: on (top-bar capsule and a check), off (outline), needs permission (lock, amber),
/// unavailable (dim, "Soon" in the tooltip and VoiceOver value). On never uses recording red.
struct RecordlySourceChip: View {
    let symbol: String
    let title: String
    let state: RecordlySourceChipState
    let help: String
    let action: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var reduceMotion: Bool { Motion.reduced }

    var body: some View {
        let shape = Capsule()
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                Text(title).font(TopBarStyle.label(10, .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                badge
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 9).frame(height: 26)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(stroke, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle())
        .disabled(state == .unavailable)
        .animation(reduceMotion ? .easeInOut(duration: Motion.crossfadeDuration) : .spring(response: 0.28, dampingFraction: 0.85), value: state)
        .help(help)
        .accessibilityLabel(title)
        .accessibilityValue(state == .unavailable ? "Soon. \(help)" : state.word)
        .accessibilityAddTraits(state == .on ? .isSelected : [])
    }

    @ViewBuilder
    private var badge: some View {
        switch state {
        case .on:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(Theme.cloudPrimary)
        case .off:
            Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 1).frame(width: 9, height: 9)
        case .needsPermission:
            Image(systemName: "lock.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.bolt)
        case .unavailable:
            Text("Soon").font(TopBarStyle.label(8, .bold)).foregroundStyle(Theme.cloudSecondary)
        }
    }

    private var foreground: Color {
        switch state {
        case .on: Theme.cloudPrimary
        case .off, .needsPermission: Theme.cloudSecondary
        case .unavailable: Theme.cloudSecondary.opacity(0.7)
        }
    }

    private var fill: Color {
        switch state {
        case .on: SelectionCapsule.fill(selected: true, reduceTransparency: reduceTransparency)
        case .off, .needsPermission: reduceTransparency ? Color(hex: 0x242933) : Color.white.opacity(0.07)
        case .unavailable: reduceTransparency ? Color(hex: 0x1D2129) : Color.white.opacity(0.04)
        }
    }

    private var stroke: Color {
        switch state {
        case .on: SelectionCapsule.stroke(selected: true)
        case .needsPermission: Theme.bolt.opacity(0.55)
        case .off: Color.white.opacity(0.12)
        case .unavailable: Color.clear
        }
    }
}

// MARK: Clip card

/// The saved clip: first frame (the pinned preview player), duration and size, and four actions.
struct RecordlyClipCard: View {
    let recordly: RecordlyController
    @Binding var showsEditing: Bool
    private var reduceMotion: Bool { Motion.reduced }
    @State private var blurDragStart: CGPoint?
    @State private var blurDragCurrent: CGPoint?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RecordlyMediaPreview(media: recordly.mediaAuthority, unavailableReason: recordly.previewUnavailableReason)
                if showsEditing, let project = recordly.project {
                    blurOverlay(regions: project.blurRegions)
                }
            }
            .frame(width: 168)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 8) {
                header
                actions
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .recordlyGlassFrame(radius: 16, glow: Theme.accent, glowOpacity: 0.18)
        .transition(reduceMotion ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
    }

    private func blurOverlay(regions: [RecordlyBlurRegion]) -> some View {
        GeometryReader { proxy in
            let w = max(1, proxy.size.width)
            let h = max(1, proxy.size.height)
            ZStack(alignment: .topLeading) {
                ForEach(regions) { region in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Theme.accent.opacity(0.24))
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(Theme.accent.opacity(0.85), lineWidth: 1)
                        )
                        .frame(width: region.width * w, height: region.height * h)
                        .offset(x: region.x * w, y: region.y * h)
                        .allowsHitTesting(false)
                }
                if let start = blurDragStart, let current = blurDragCurrent {
                    let rx = min(start.x, current.x)
                    let ry = min(start.y, current.y)
                    let rw = abs(current.x - start.x)
                    let rh = abs(current.y - start.y)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, dash: [4, 2]))
                        .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.white.opacity(0.14)))
                        .frame(width: rw, height: rh)
                        .offset(x: rx, y: ry)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .local)
                    .onChanged { value in
                        blurDragStart = value.startLocation
                        blurDragCurrent = value.location
                    }
                    .onEnded { value in
                        let rx = min(value.startLocation.x, value.location.x)
                        let ry = min(value.startLocation.y, value.location.y)
                        let rw = abs(value.location.x - value.startLocation.x)
                        let rh = abs(value.location.y - value.startLocation.y)
                        blurDragStart = nil
                        blurDragCurrent = nil
                        let nx = min(max(Double(rx / w), 0), 1)
                        let ny = min(max(Double(ry / h), 0), 1)
                        let nw = min(max(Double(rw / w), 0), 1 - nx)
                        let nh = min(max(Double(rh / h), 0), 1 - ny)
                        if nw >= 0.04 && nh >= 0.04 {
                            recordly.addBlurRegion(x: nx, y: ny, width: nw, height: nh)
                        }
                    }
            )
            .help("Drag across the preview to add a blur redaction box")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(Theme.accent)
                Text("Recording saved").font(TopBarStyle.label(12, .semibold)).foregroundStyle(Theme.cloudPrimary)
            }
            let line = RecordlyClipSummary.line(duration: recordly.elapsed, bytes: recordly.mediaByteCount)
            if !line.isEmpty {
                Text(line).font(TopBarStyle.label(10).monospacedDigit()).foregroundStyle(Theme.cloudSecondary)
            }
            if let url = recordly.lastMediaURL {
                Text(url.lastPathComponent).font(TopBarStyle.label(9)).foregroundStyle(Theme.cloudSecondary).lineLimit(1)
            }
            if let project = recordly.project {
                Text("\(project.zoomRegions.count) zoom regions")
                    .font(TopBarStyle.label(9)).foregroundStyle(Theme.cloudSecondary)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if let url = recordly.lastMediaURL {
            HStack(spacing: 6) {
                clipButton("Open", symbol: "play.rectangle") { recordly.openMedia(url) }
                clipButton("Show in Finder", symbol: "folder") { recordly.revealInFinder(url) }
                    .accessibilityLabel("Show \(url.lastPathComponent) in Finder")
            }
            HStack(spacing: 6) {
                clipButton("Copy", symbol: "doc.on.doc") { recordly.copyMedia(url) }
                clipButton(showsEditing ? "Done" : "Edit", symbol: "slider.horizontal.3", prominent: true) {
                    showsEditing.toggle()
                }
            }
        } else if recordly.project != nil {
            HStack(spacing: 6) {
                clipButton(showsEditing ? "Done" : "Edit", symbol: "slider.horizontal.3", prominent: true) {
                    showsEditing.toggle()
                }
            }
        }
    }

    private func clipButton(_ title: String, symbol: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                Text(title).font(TopBarStyle.label(10, .semibold)).lineLimit(1)
            }
            .foregroundStyle(prominent ? Theme.storm : Theme.cloudPrimary)
            .padding(.horizontal, 9).frame(height: 24)
            .background(Capsule().fill(prominent ? Theme.cloudPrimary : Color.white.opacity(0.10)))
        }
        .buttonStyle(PressableStyle())
    }
}
