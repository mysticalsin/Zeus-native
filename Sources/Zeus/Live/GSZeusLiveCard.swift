import AppKit
import SwiftUI
import ZeusCore

/// Settings > Features > Zeus Live. Uses the Glance Settings components and its own UserDefaults keys
/// (`LiveSettingsStore.Key`), like the Desktop Copilot card, so it does not touch the generated settings catalog.
@MainActor
struct GSZeusLiveCard: View {
    @State private var values = LiveSettingsStore.load(from: .standard)

    private func save() { LiveSettingsStore.save(values, to: .standard) }

    private func binding<Value>(_ keyPath: WritableKeyPath<LiveSettingsValues, Value>) -> Binding<Value> {
        Binding(get: { values[keyPath: keyPath] }, set: { newValue in
            values[keyPath: keyPath] = newValue
            save()
        })
    }

    private var presetBinding: Binding<String> {
        Binding(get: { values.answerCardStyle.preset.title }, set: { title in
            guard let preset = AnswerCardPreset.allCases.first(where: { $0.title == title }) else { return }
            if preset == .custom {
                var custom = values.answerCardStyle
                custom.preset = .custom
                values.answerCardStyle = custom
            } else {
                values.answerCardStyle = AnswerCardStyle.preset(preset)
            }
            save()
        })
    }

    var body: some View {
        GSCard("Zeus Live") {
            GSRow(symbol: "keyboard", title: "Start or stop", text: "\(LiveSessionHub.shared.shortcutSummary) Escape twice, the Stop button, or saying \"stop listening\" also ends it.") {
                EmptyView()
            }
            GSDivider()
            GSRow(symbol: "cursorarrow.motionlines", title: "Cursor speed",
                  text: "Watch glides slowly and waits for each step. Default and Fastest never delay an action.") {
                GSPopup(selection: Binding(get: { values.cursorSpeed.title }, set: { title in
                    if let speed = LiveCursorSpeed.allCases.first(where: { $0.title == title }) { values.cursorSpeed = speed; save() }
                }), options: LiveCursorSpeed.allCases.map(\.title), label: "Cursor speed")
            }
            GSDivider()
            GSRow(symbol: "mic", title: "Start in", text: "Voice opens the microphone. Text starts with the keyboard and no microphone.") {
                GSPopup(selection: Binding(get: { values.startIn.title }, set: { title in
                    if let mode = LiveStartMode.allCases.first(where: { $0.title == title }) { values.startIn = mode; save() }
                }), options: LiveStartMode.allCases.map(\.title), label: "Start in")
            }
            GSDivider()
            GSRow(symbol: "textformat", title: "Answer card style", text: "Longer answers show on a card you can drag. Under 4.5:1 contrast the rim goes full strength and a hint shows. Your colours are never overridden.") {
                GSPopup(selection: presetBinding, options: AnswerCardPreset.allCases.map(\.title), label: "Answer card style")
            }
            if values.answerCardStyle.preset == .custom { customStyleRows }
            GSDivider()
            GSToggleRow(symbol: "speaker.wave.2", title: "Sounds", text: "Six short cues: start, resumed, needs you, done, error, stop. Off silences all of them.",
                        isOn: binding(\.earconsOn))
            if values.earconsOn {
                GSDivider()
                GSRow(symbol: "slider.horizontal.3", title: "Cue volume", text: "\(values.earconVolumePercent)%") {
                    HStack(spacing: 8) {
                        Slider(value: Binding(get: { Double(values.earconVolumePercent) },
                                              set: { values.earconVolumePercent = Int($0); save() }), in: 0...100, step: 5)
                            .frame(width: 140)
                            .accessibilityLabel("Cue volume")
                        LiveButton(help: "Play the start sound", action: playPreview) {
                            Text("Preview").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(GS.text)
                        }
                    }
                }
            }
            GSDivider()
            // Nothing reads the review mode or speculation yet, so neither is offered as if it did something.
            GSRow(symbol: "checkmark.shield", title: "Review", text: "Sensitive actions always ask first. Asking before every step is coming soon. There is no never.") {
                GSPopup(selection: .constant(LiveReviewMode.sensitive.title), options: [LiveReviewMode.sensitive.title], label: "Review")
                    .disabled(true)
            }
            GSDivider()
            GSToggleRow(symbol: "bolt", title: "Speculation", text: "Coming soon. Zeus will prepare the likely next step while you are still talking; for now it waits for you to finish.",
                        isOn: .constant(false))
                .disabled(true)
            GSDivider()
            GSToggleRow(symbol: "waveform.badge.mic", title: "Wake phrase starts Live", text: "Off by default. On: the wake phrase opens a continuous Live session with what you said, instead of one voice turn. Needs Desktop Copilot on.",
                        isOn: binding(\.wakeStartsLive))
            GSDivider()
            GSToggleRow(symbol: "cursorarrow.click", title: "Notch wing click starts Live", text: "Off by default. On: a click on a wing of the closed notch starts Live instead of opening the notch.",
                        isOn: binding(\.notchClickStartsLive))
            GSDivider()
            GSToggleRow(symbol: "dot.radiowaves.left.and.right", title: "Live stream", text: "Stream your voice and screen to the live model. Off keeps Live to typed text only.",
                        isOn: binding(\.liveStream))
            GSDivider()
            GSToggleRow(symbol: "lightbulb", title: "Ambient offers", text: "Placeholder. Zeus will not offer help unasked; this switch does nothing yet.",
                        isOn: binding(\.ambientOffers))
                .disabled(true)
            GSInfo(text: "The badge on the strip reads real network traffic: On this Mac means nothing left it this turn, Live means audio, screen or text is going out now.")
        }
        .onAppear { values = LiveSettingsStore.load(from: .standard) }
    }

    @ViewBuilder
    private var customStyleRows: some View {
        let style = values.answerCardStyle
        GSDivider()
        GSRow(symbol: "paintpalette", title: "Text colour", text: nil) {
            ColorPicker("Text colour", selection: colorBinding(\.textColor), supportsOpacity: false).labelsHidden()
        }
        GSDivider()
        GSRow(symbol: "square.fill", title: "Background colour", text: nil) {
            ColorPicker("Background colour", selection: colorBinding(\.backgroundColor), supportsOpacity: false).labelsHidden()
        }
        GSDivider()
        GSRow(symbol: "circle.lefthalf.filled", title: "Background opacity", text: "\(Int((style.clamped.backgroundOpacity * 100).rounded()))%") {
            Slider(value: Binding(get: { style.backgroundOpacity }, set: { value in
                values.answerCardStyle.backgroundOpacity = min(max(value, AnswerCardStyle.minimumOpacity), 1)
                save()
            }), in: AnswerCardStyle.minimumOpacity...1)
                .frame(width: 140)
                .accessibilityLabel("Background opacity")
        }
        GSDivider()
        GSRow(symbol: "textformat.alt", title: "Font", text: nil) {
            GSPopup(selection: Binding(get: { style.font.title }, set: { title in
                if let font = AnswerCardFont.allCases.first(where: { $0.title == title }) { values.answerCardStyle.font = font; save() }
            }), options: AnswerCardFont.allCases.map(\.title), label: "Font")
        }
        GSDivider()
        GSRow(symbol: "textformat.size", title: "Size", text: nil) {
            GSPopup(selection: Binding(get: { style.size.title }, set: { title in
                if let size = AnswerCardSize.allCases.first(where: { $0.title == title }) { values.answerCardStyle.size = size; save() }
            }), options: AnswerCardSize.allCases.map(\.title), label: "Size")
        }
        if let hint = style.lowContrastHint {
            GSInfo(text: "\(hint): \(String(format: "%.1f", style.contrastRatio)) to 1. The card keeps your colours and draws a stronger rim.")
        }
    }

    private func colorBinding(_ keyPath: WritableKeyPath<AnswerCardStyle, LiveColor>) -> Binding<Color> {
        Binding(get: { values.answerCardStyle[keyPath: keyPath].swiftUIColor }, set: { color in
            let converted = NSColor(color).usingColorSpace(.sRGB) ?? .white
            values.answerCardStyle[keyPath: keyPath] = LiveColor(red: Double(converted.redComponent),
                                                                 green: Double(converted.greenComponent),
                                                                 blue: Double(converted.blueComponent))
            values.answerCardStyle.preset = .custom
            save()
        })
    }

    private func playPreview() {
        var context = LiveEarconContext()
        context.enabled = true
        context.volumePercent = values.earconVolumePercent
        if let decision = LiveEarconPolicy.decision(.start, context: context) { LiveEarconPlayer().play(decision) }
    }
}
