import SwiftUI
import ZeusCore

/// One screen's layer of the buddy overlay. Everything is placed from the top-left corner with
/// offsets, converted from the model's global AppKit coordinates.
struct BuddyOverlayView: View {
    let model: BuddyModel
    let screenFrame: CGRect
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private func local(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - screenFrame.minX, y: screenFrame.maxY - point.y)
    }

    var body: some View {
        let spark = local(model.position)
        let strike = local(model.strikeCenter)
        let reduced = Motion.reduced
        let marker = PointingInkVariant.resolve(reduceMotion: reduced, reduceTransparency: reduceTransparency).marker
        let ringGlow = marker.glowPulses ? model.glow : marker.glowRadius
        let micOn = MicIndicator.showsYellowBars(listening: model.mode == .listening, level: model.audioLevel)
        let micLevel = MicIndicator.liveLevel(listening: model.mode == .listening, level: model.audioLevel)

        let stepHere = walkthroughStepIsOnThisDisplay
        ZStack(alignment: .topLeading) {
            Group {
                if let ring = model.ringFrame, stepHere {
                    let origin = local(CGPoint(x: ring.minX, y: ring.maxY))
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Theme.bolt.opacity(marker.ringOpacity), lineWidth: CGFloat(marker.ringWidth))
                        .frame(width: ring.width, height: ring.height)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .inset(by: -(CGFloat(marker.ringWidth) / 2 + 0.5))
                                .stroke(LiveRimStyle.outerLight.opacity(ringGlow > 0 ? 1 : 0), lineWidth: 1))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .inset(by: CGFloat(marker.ringWidth) / 2 + 0.5)
                                .stroke(LiveRimStyle.innerDark.opacity(ringGlow > 0 ? 1 : 0), lineWidth: 1))
                        .offset(x: origin.x, y: origin.y)
                }

                if model.strikeProgress < 1 {
                    let diameter = 4 + 36 * model.strikeProgress
                    Circle()
                        .stroke(Theme.bolt, lineWidth: 2)
                        .frame(width: diameter, height: diameter)
                        .overlay(Circle().inset(by: -2).stroke(LiveRimStyle.outerLight, lineWidth: 1))
                        .opacity(0.9 * (1 - model.strikeProgress))
                        .offset(x: strike.x - diameter / 2, y: strike.y - diameter / 2)
                }

                // Classic keeps the bolt. Orb replaces only this avatar; the rest of the overlay is unchanged.
                // TODO: bind the phase to CompanionTurnPhase once S1 merges. S1 owns CompanionTurnMachine.swift
                // and CompanionTurnPhase.swift. BuddyMode is the stand-in until then.
                if PersonaSetting.shared.showsOrb {
                    OrbMascotView(visualState: OrbVisualStateMap.visualState(forPhaseName: buddyOrbPhase(model.mode)),
                                  reduceMotion: reduced,
                                  paused: !(model.sparkVisible && model.hasAppeared))
                        .frame(width: 88, height: 88)
                        .opacity(model.sparkVisible && model.hasAppeared ? 1 : 0)
                        .animation(Motion.reducible(.easeIn(duration: model.hasAppeared ? 0.25 : 2)), value: model.sparkVisible)
                        .animation(Motion.reducible(.easeIn(duration: 2)), value: model.hasAppeared)
                        .offset(x: spark.x - 44, y: spark.y - 44)
                } else {
                    // The avatar art: one coloured bolt per state. It leans into a flight, upright otherwise.
                    AvatarView(state: AvatarStatus.shared.current, size: SparkView.avatarSize, paused: !(model.sparkVisible && model.hasAppeared))
                        .rotationEffect(.degrees(model.mode == .flying ? model.rotation : 0))
                        .scaleEffect(model.scale)
                        .opacity(model.sparkVisible && model.hasAppeared ? 1 : 0)
                        .animation(Motion.reducible(.easeIn(duration: model.hasAppeared ? 0.25 : 2)), value: model.sparkVisible)
                        .animation(Motion.reducible(.easeIn(duration: 2)), value: model.hasAppeared)
                        .offset(x: spark.x - SparkView.avatarSize / 2, y: spark.y - SparkView.avatarSize / 2)
                }

                WaveformView(level: micLevel, active: micOn, reduceMotion: reduced)
                    .opacity(micOn ? 1 : 0)
                    .animation(Motion.reducible(.easeInOut(duration: 0.15)), value: micOn)
                    .offset(x: spark.x - 9, y: spark.y - 8)

                SpinnerView(active: model.mode == .thinking, reduceMotion: reduced)
                    .opacity(model.mode == .thinking ? 1 : 0)
                    .animation(Motion.reducible(.easeInOut(duration: 0.15)), value: model.mode)
                    .offset(x: spark.x - 7, y: spark.y - 7)

                BubbleView(text: model.bubbleText)
                    .scaleEffect(model.bubbleVisible ? 1 : 0.5, anchor: .topLeading)
                    .opacity(model.bubbleVisible ? 1 : 0)
                    .animation(Motion.reducible(model.bubbleVisible ? .spring(response: 0.4, dampingFraction: 0.6) : .easeOut(duration: 0.5)),
                               value: model.bubbleVisible)
                    .offset(x: spark.x + 14, y: spark.y + 14)

                CaptionView(text: model.caption)
                    .opacity(model.captionVisible ? 1 : 0)
                    .animation(Motion.reducible(.easeOut(duration: 0.25)), value: model.captionVisible)
                    .offset(x: captionX(spark.x), y: spark.y + (model.bubbleVisible ? 46 : 18))
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)

            // Zeus Live: the cursor, its effects and the HID edge rim.
            LiveCursorLayer(visuals: model.live, screenFrame: screenFrame)

            if let ring = model.ringFrame, stepHere,
               let spoken = model.walkthroughStepLabel, model.onWalkthroughActivate != nil {
                let origin = local(CGPoint(x: ring.minX, y: ring.maxY))
                Button {
                    model.onWalkthroughActivate?()
                } label: {
                    Color.clear
                        .frame(width: ring.width, height: ring.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(spoken)
                .offset(x: origin.x, y: origin.y)
            }
        }
        .accessibilityElement(children: .contain)
        .frame(width: screenFrame.width, height: screenFrame.height, alignment: .topLeading)
    }

    /// A walkthrough ring stays on the display that owns the step. Other pointing rings are unchanged.
    private var walkthroughStepIsOnThisDisplay: Bool {
        guard let owned = model.ringDisplayFrame else { return true }
        return WalkthroughStepDisplay.shows(
            windowMinX: Double(screenFrame.minX), windowMinY: Double(screenFrame.minY),
            windowMaxX: Double(screenFrame.maxX), windowMaxY: Double(screenFrame.maxY),
            stepMinX: Double(owned.minX), stepMinY: Double(owned.minY),
            stepMaxX: Double(owned.maxX), stepMaxY: Double(owned.maxY))
    }
}

struct SparkView: View {
    static let size: CGFloat = 18
    static let avatarSize: CGFloat = 26
    let rotation: Double
    let scale: Double

    var body: some View {
        BoltShape()
            .fill(Theme.bolt)
            .frame(width: Self.size, height: Self.size)
            .overlay(BoltShape().stroke(LiveRimStyle.outerLight, lineWidth: 1))
            .rotationEffect(.degrees(rotation))
            .scaleEffect(scale)
    }
}

/// Five gold bars for a real mic level. Silence and a finished listen draw nothing,
/// so the bars cannot flash on a fake wave or stay yellow after the turn.
struct WaveformView: View {
    let level: Double?
    /// Hidden bars must not tick: an always-on .animation timeline redrew the overlay every frame.
    var active = true
    var reduceMotion = false
    private let profile: [Double] = [0.4, 0.7, 1, 0.7, 0.4]

    var body: some View {
        if active {
            // Reduce Motion and the live meter draw the same still bars. The level is the motion.
            staticBars
        }
    }

    private var staticBars: some View {
        let value = min(max(level ?? 0, 0), 1)
        return HStack(alignment: .center, spacing: 2) {
            ForEach(0..<5, id: \.self) { index in
                Capsule()
                    .fill(Theme.bolt)
                    .frame(width: 2, height: 3 + pow(value, 0.76) * 10 * profile[index])
            }
        }
        .frame(height: 16)
    }
}

struct SpinnerView: View {
    var active = true
    var reduceMotion = false

    var body: some View {
        if active {
            if reduceMotion {
                Circle()
                    .stroke(Theme.sky.opacity(0.85), lineWidth: 2.5)
                    .frame(width: 14, height: 14)
            } else {
                DisplaySynchronizedView(preferredFramesPerSecond: Motion.spinnerFPS) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    Circle()
                        .trim(from: 0.15, to: 0.85)
                        .stroke(
                            AngularGradient(colors: [Theme.sky.opacity(0), Theme.sky, Theme.bolt], center: .center),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                        )
                        .frame(width: 14, height: 14)
                        .rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 0.8) / 0.8 * 360))
                }
            }
        }
    }
}

extension BuddyOverlayView {
    func buddyOrbPhase(_ mode: BuddyModel.Mode) -> String {
        switch mode {
        case .listening: "listening"
        case .thinking: "thinking"
        case .flying, .pointing: "speaking"
        case .following, .returning: AvatarStatus.shared.current == .speaking ? "speaking" : "idle"
        }
    }

    /// Keeps the caption on screen near the right edge.
    func captionX(_ sparkX: CGFloat) -> CGFloat {
        min(sparkX + 14, screenFrame.width - CaptionView.maxWidth - 16)
    }
}

/// Spoken reply as text: dark plate, light text (well above 7:1), 13 pt.
struct CaptionView: View {
    static let maxWidth: CGFloat = 340
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(Theme.cloudPrimary)
            .lineLimit(4)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: Self.maxWidth, alignment: .leading)
            .background(Theme.storm.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.bubbleRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.bubbleRadius, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
            .frame(width: Self.maxWidth, alignment: .leading)
    }
}

struct BubbleView: View {
    let text: String

    var body: some View {
        Text(text.isEmpty ? " " : text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.storm)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Theme.bolt, in: RoundedRectangle(cornerRadius: Theme.bubbleRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.bubbleRadius, style: .continuous).strokeBorder(LiveRimStyle.outerLight, lineWidth: 1))
            .fixedSize()
    }
}
