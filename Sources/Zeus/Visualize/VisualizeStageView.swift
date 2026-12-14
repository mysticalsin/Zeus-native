import SwiftUI
import ZeusCore

/// Cinema-minimal floating studio UI for Zeus's native Visualize engine.
///
/// Keeps >= 85% of the stage unobstructed for Engine A (Metal 3D CAD) or Engine C (120Hz 2D Tactile),
/// layered with a top-left title badge, top-right monospace Telemetry HUD, collision-resolved floating
/// callouts, crisp floating subtitle bar, and a compact bottom Pill Dock with collapsible Tune sliders.
struct VisualizeStageView: View {
    let presenter: VisualizePresenter

    @State private var projected3DAnchors: [String: VisualizePoint2D] = [:]

    var body: some View {
        DisplaySynchronizedView(paused: !presenter.shouldTick, preferredFramesPerSecond: 120) { tick in
            let sample = presenter.sampleFrame(at: tick.date)
            let frame = sample.frame
            let dt = sample.dt
            let theme = presenter.director.theme
            let scene = presenter.director.scene

            GeometryReader { geo in
                let size = geo.size
                let anchors: [String: VisualizePoint2D] = {
                    switch scene.header.engine {
                    case .engineA:
                        return projected3DAnchors
                    case .engineC:
                        return VisualizeEngineCView.projectedAnchors(for: frame, viewport: size)
                    }
                }()

                ZStack {
                    // 1. Primary Visual Stage (>= 85% unobstructed canvas)
                    Group {
                        switch scene.header.engine {
                        case .engineA:
                            VisualizeEngineAView(
                                scene: scene,
                                frame: frame,
                                theme: theme,
                                sceneEpoch: presenter.sceneEpoch,
                                cameraRevision: presenter.director.cameraRevision,
                                isPlaying: presenter.director.isPlaying,
                                dt: dt,
                                onUserInteract: { presenter.handleUserStageInteraction() },
                                onProjectedAnchors: { next in
                                    updateAnchorsIfNeeded(next)
                                }
                            )
                        case .engineC:
                            VisualizeEngineCView(
                                frame: frame,
                                theme: theme,
                                sceneEpoch: presenter.sceneEpoch,
                                dt: dt,
                                isPlaying: presenter.director.isPlaying
                            )
                        }
                    }
                    .ignoresSafeArea()

                    // 2. Collision-Resolved Floating Callouts (<= 2 Engine A, <= 1 Engine C)
                    if presenter.director.showLabels && !frame.callouts.isEmpty {
                        VisualizeCalloutOverlay(
                            callouts: frame.callouts,
                            anchors: anchors,
                            viewport: size,
                            engine: scene.header.engine,
                            theme: theme
                        )
                        .allowsHitTesting(false)
                    }

                    // 3. Cinema-Minimal Floating HUD Chrome
                    VStack(spacing: 0) {
                        HStack(alignment: .top, spacing: 12) {
                            titleBadge(scene: scene, theme: theme)
                            Spacer(minLength: 16)
                            if !frame.telemetry.isEmpty {
                                telemetryHUD(readings: frame.telemetry, theme: theme)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 16)

                        Spacer(minLength: 12)

                        if presenter.showTuneDrawer && !scene.header.controls.isEmpty {
                            tuneDrawer(controls: scene.header.controls, theme: theme)
                                .padding(.horizontal, 20)
                                .padding(.bottom, 10)
                                .transition(Motion.reduced ? .opacity : .opacity.combined(with: .offset(y: 8)))
                        }

                        if !frame.narration.isEmpty {
                            subtitleBar(text: frame.narration, theme: theme)
                                .padding(.horizontal, 28)
                                .padding(.bottom, 10)
                        }

                        bottomPillDock(scene: scene, frame: frame, theme: theme)
                            .padding(.horizontal, 18)
                            .padding(.bottom, 16)
                    }
                }
                .onChange(of: tick.date) { _, newDate in
                    presenter.commitTick(at: newDate)
                }
            }
            .background(color(theme.backdrop))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(color(theme.contourEdge, alpha: 0.16), lineWidth: 1)
            )
            .animation(Motion.reducible(.easeOut(duration: Motion.feedbackDuration)), value: presenter.showTuneDrawer)
            .animation(Motion.reducible(.easeOut(duration: Motion.feedbackDuration)), value: presenter.director.stepIndex)
            .animation(Motion.reducible(.easeOut(duration: Motion.feedbackDuration)), value: presenter.director.theme)
        }
    }

    // MARK: - Top-Left Title & Streaming Indicator

    private func titleBadge(scene: VisualizeScene, theme: VisualizeTheme) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(scene.header.title)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(color(theme.inkPrimary))
                        .lineLimit(1)

                    Text(scene.header.engine.displayName)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(color(VisualizeTone.orange.rgb))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(color(VisualizeTone.orange.rgb, alpha: 0.14), in: Capsule())

                    if presenter.isStreaming {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(color(VisualizeTone.teal.rgb))
                                .frame(width: 6, height: 6)
                            Text("Live")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(color(VisualizeTone.teal.rgb))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(color(VisualizeTone.teal.rgb, alpha: 0.14), in: Capsule())
                    }
                }

                let sub = presenter.statusText ?? (scene.header.subtitle.isEmpty ? scene.header.engine.interactionHint : scene.header.subtitle)
                Text(sub)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(color(theme.inkSecondary))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(hudSurface(theme: theme), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(color(theme.contourEdge, alpha: 0.14), lineWidth: 1)
        )
    }

    // MARK: - Top-Right Monospace Telemetry HUD

    private func telemetryHUD(readings: [VisualizeTelemetryReading], theme: VisualizeTheme) -> some View {
        HStack(spacing: 12) {
            ForEach(readings) { reading in
                VStack(alignment: .trailing, spacing: 1) {
                    Text(reading.label.uppercased())
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(color(theme.inkSecondary))
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(reading.formattedValue)
                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(color((reading.accent ?? .orange).rgb))
                        if !reading.unit.isEmpty {
                            Text(reading.unit)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(color(theme.inkSecondary))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(hudSurface(theme: theme), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(color(theme.contourEdge, alpha: 0.14), lineWidth: 1)
        )
    }

    // MARK: - Collapsible Tune Slider Drawer

    private func tuneDrawer(controls: [VisualizeControl], theme: VisualizeTheme) -> some View {
        HStack(spacing: 16) {
            ForEach(controls) { ctrl in
                let val = presenter.director.controlValues[ctrl.id] ?? ctrl.defaultValue
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(ctrl.label)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(color(theme.inkPrimary))
                        Spacer(minLength: 8)
                        Text("\(String(format: "%.\(ctrl.decimals)f", val)) \(ctrl.unit)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(color(VisualizeTone.orange.rgb))
                    }
                    Slider(
                        value: Binding(
                            get: { presenter.director.controlValues[ctrl.id] ?? ctrl.defaultValue },
                            set: { presenter.setControl(ctrl.id, value: $0) }
                        ),
                        in: ctrl.min...ctrl.max,
                        step: ctrl.step
                    )
                    .controlSize(.small)
                    .tint(color(VisualizeTone.orange.rgb))
                    .accessibilityLabel(ctrl.label)
                }
                .frame(minWidth: 150, maxWidth: 220)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(hudSurface(theme: theme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(color(theme.contourEdge, alpha: 0.18), lineWidth: 1)
        )
    }

    // MARK: - Floating Subtitle Bar

    private func subtitleBar(text: String, theme: VisualizeTheme) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(color(theme.inkPrimary))
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(hudSurface(theme: theme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(color(theme.contourEdge, alpha: 0.12), lineWidth: 1)
            )
            .frame(maxWidth: 660)
    }

    // MARK: - Compact Bottom Pill Dock

    private func bottomPillDock(scene: VisualizeScene, frame: VisualizeEvaluatedFrame, theme: VisualizeTheme) -> some View {
        HStack(spacing: 8) {
            dockIconButton(symbol: "chevron.left", label: "Previous step", theme: theme) {
                presenter.previousStep()
            }
            .keyboardShortcut(.leftArrow, modifiers: [])

            dockIconButton(
                symbol: presenter.director.isPlaying ? "pause.fill" : "play.fill",
                label: presenter.director.isPlaying ? "Pause animation" : "Play animation",
                active: presenter.director.isPlaying,
                theme: theme
            ) {
                presenter.togglePlay()
            }
            .keyboardShortcut(.space, modifiers: [])

            if !scene.steps.isEmpty {
                HStack(spacing: 5) {
                    ForEach(Array(scene.steps.enumerated()), id: \.offset) { idx, step in
                        let current = idx == presenter.director.stepIndex
                        Button {
                            presenter.selectStep(idx)
                        } label: {
                            Text(current ? step.label : "\(idx + 1)")
                                .font(.system(size: 11, weight: current ? .semibold : .medium, design: .rounded))
                                .foregroundStyle(current ? Color.white : color(theme.inkPrimary))
                                .padding(.horizontal, current ? 9 : 7)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(current ? color(VisualizeTone.orange.rgb) : color(theme.contourEdge, alpha: 0.10))
                                )
                        }
                        .buttonStyle(.plain)
                        .help(step.label)
                        .accessibilityLabel("Step \(idx + 1): \(step.label)")
                    }
                }
            }

            dockIconButton(symbol: "chevron.right", label: "Next step", theme: theme) {
                presenter.nextStep()
            }
            .keyboardShortcut(.rightArrow, modifiers: [])

            if scene.header.variants.count > 1 {
                Divider()
                    .frame(height: 18)
                    .overlay(color(theme.contourEdge, alpha: 0.2))

                HStack(spacing: 3) {
                    ForEach(scene.header.variants) { variant in
                        let selected = presenter.director.activeVariant == variant.id
                        Button {
                            presenter.selectVariant(variant.id)
                        } label: {
                            Text(variant.shortLabel ?? variant.label)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .rounded))
                                .foregroundStyle(selected ? Color.white : color(theme.inkPrimary))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(selected ? color(VisualizeTone.cobalt.rgb) : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Mode \(variant.label)")
                    }
                }
                .padding(2)
                .background(color(theme.contourEdge, alpha: 0.08), in: Capsule())
            }

            Divider()
                .frame(height: 18)
                .overlay(color(theme.contourEdge, alpha: 0.2))

            if !scene.header.controls.isEmpty {
                Button {
                    presenter.showTuneDrawer.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Tune")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(presenter.showTuneDrawer ? Color.white : color(theme.inkPrimary))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(presenter.showTuneDrawer ? color(VisualizeTone.orange.rgb) : color(theme.contourEdge, alpha: 0.10))
                    )
                }
                .buttonStyle(.plain)
                .help("Tune live simulation parameters")
                .accessibilityLabel("Tune parameters")
            }

            dockIconButton(
                symbol: presenter.director.showLabels ? "tag.fill" : "tag",
                label: presenter.director.showLabels ? "Hide labels" : "Show labels",
                active: presenter.director.showLabels,
                theme: theme
            ) {
                presenter.toggleLabels()
            }
            .keyboardShortcut("l", modifiers: [])

            dockIconButton(
                symbol: theme == .light ? "moon.fill" : "sun.max.fill",
                label: theme == .light ? "Switch to dark studio" : "Switch to light studio",
                theme: theme
            ) {
                presenter.toggleTheme()
            }

            if scene.header.engine == .engineA {
                dockIconButton(symbol: "arrow.counterclockwise", label: "Reset 3D camera", theme: theme) {
                    presenter.resetView()
                }
                .keyboardShortcut("r", modifiers: [])
            }

            dockIconButton(symbol: "xmark", label: "Close Visualize studio", theme: theme) {
                presenter.close()
            }
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(hudSurface(theme: theme), in: Capsule())
        .overlay(
            Capsule().strokeBorder(color(theme.contourEdge, alpha: 0.16), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(theme == .light ? 0.08 : 0.28), radius: 14, y: 4)
    }

    private func dockIconButton(
        symbol: String,
        label: String,
        active: Bool = false,
        theme: VisualizeTheme,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(active ? color(VisualizeTone.orange.rgb) : color(theme.inkPrimary))
                .frame(width: 26, height: 26)
                .background(
                    Circle().fill(active ? color(VisualizeTone.orange.rgb, alpha: 0.15) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private func hudSurface(theme: VisualizeTheme) -> Color {
        theme == .light
            ? Color(.sRGB, red: 0.99, green: 0.99, blue: 0.97, opacity: 0.88)
            : Color(.sRGB, red: 0.10, green: 0.12, blue: 0.16, opacity: 0.88)
    }

    private func color(_ rgb: VisualizeRGB, alpha: Double = 1.0) -> Color {
        Color(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: alpha)
    }

    private func updateAnchorsIfNeeded(_ next: [String: VisualizePoint2D]) {
        let changed = next.count != projected3DAnchors.count || next.contains { key, val in
            guard let old = projected3DAnchors[key] else { return true }
            return abs(old.x - val.x) > 1.8 || abs(old.y - val.y) > 1.8
        }
        guard changed else { return }
        Task { @MainActor in
            projected3DAnchors = next
        }
    }
}

// MARK: - Collision-Resolved Callout Overlay

private struct VisualizeCalloutOverlay: View {
    let callouts: [VisualizeCalloutSpec]
    let anchors: [String: VisualizePoint2D]
    let viewport: CGSize
    let engine: VisualizeEngineKind
    let theme: VisualizeTheme

    var body: some View {
        let inputs: [VisualizeCalloutSolver.Input] = callouts.compactMap { spec in
            guard let anchor = anchors[spec.target] else { return nil }
            return VisualizeCalloutSolver.Input(
                id: spec.id,
                label: spec.label,
                anchor: anchor,
                accent: spec.accent ?? .orange
            )
        }
        let placed = VisualizeCalloutSolver.resolve(
            inputs,
            viewportWidth: Double(viewport.width),
            viewportHeight: Double(viewport.height),
            engine: engine
        )

        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                for item in placed {
                    let accentColor = Color(.sRGB, red: item.accent.rgb.r, green: item.accent.rgb.g, blue: item.accent.rgb.b, opacity: 0.9)
                    var leader = Path()
                    leader.move(to: CGPoint(x: item.anchor.x, y: item.anchor.y))
                    leader.addLine(to: CGPoint(x: item.elbow.x, y: item.elbow.y))
                    let attachX = item.anchor.x >= item.box.midX ? item.box.maxX : item.box.minX
                    leader.addLine(to: CGPoint(x: attachX, y: item.box.midY))
                    ctx.stroke(leader, with: .color(accentColor), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: item.anchor.x - 3.5, y: item.anchor.y - 3.5, width: 7, height: 7)),
                        with: .color(accentColor)
                    )
                }
            }

            ForEach(placed, id: \.id) { item in
                let accentColor = Color(.sRGB, red: item.accent.rgb.r, green: item.accent.rgb.g, blue: item.accent.rgb.b, opacity: 1)
                let bgColor = theme == .light
                    ? Color(.sRGB, red: 0.99, green: 0.99, blue: 0.97, opacity: 0.94)
                    : Color(.sRGB, red: 0.11, green: 0.13, blue: 0.17, opacity: 0.94)
                let inkColor = Color(.sRGB, red: theme.inkPrimary.r, green: theme.inkPrimary.g, blue: theme.inkPrimary.b, opacity: 1)

                HStack(spacing: 6) {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 6, height: 6)
                    Text(item.label)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(inkColor)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .frame(width: CGFloat(item.box.width), height: CGFloat(item.box.height))
                .background(bgColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(accentColor.opacity(0.55), lineWidth: 1)
                )
                .position(x: CGFloat(item.box.midX), y: CGFloat(item.box.midY))
            }
        }
    }
}
