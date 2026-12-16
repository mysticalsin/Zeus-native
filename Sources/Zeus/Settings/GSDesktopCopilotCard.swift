import SwiftUI
import ZeusCore

/// Settings > Features > Desktop Copilot card (adapted from saadkamal/opensky, MIT License).
/// Uses Glance Settings components (`GSCard`, `GSRow`, `GSPopup`, `GSToggleRow`, `GSTextInput`, `GSButtonStyle`).
@MainActor
struct GSDesktopCopilotCard: View {
    private var settings: DesktopCopilotSettings { .shared }
    private var bar: DesktopCopilotBarController { .shared }
    private var agent: DesktopCopilotAgent { .shared }

    var body: some View {
        GSCard("Desktop Copilot") {
            GSToggleRow(
                symbol: "power",
                title: "Enable Desktop Copilot",
                text: "Off by default. While off, Zeus does not route chat, voice, the command line or live voice sessions to the desktop copilot, and the floating bar stays closed.",
                isOn: Binding(
                    get: { settings.enabled },
                    set: { turnedOn in agent.setEnabled(turnedOn) }
                )
            )

            // Stop sits outside the dimmed block so it stays usable while something is running.
            if agent.isRunning || bar.isLiveVoiceActive {
                GSDivider()
                GSRow(
                    symbol: "stop.circle",
                    title: "Stop Desktop Copilot",
                    text: "Ends the current run and any live voice session it started."
                ) {
                    Button("Stop") { bar.stopAll() }
                        .buttonStyle(GSButtonStyle())
                }
            }

            GSDivider()
            VStack(alignment: .leading, spacing: 0) {
                GSRow(
                    symbol: "macwindow.badge.plus",
                    title: "Floating command bar",
                    text: "Compact bar for instant local shortcuts, screen annotations, and multi-step desktop actions. Always excluded from screen capture."
                ) {
                    HStack(spacing: 8) {
                        Button(bar.isVisible ? "Hide bar" : "Open bar") {
                            bar.toggle()
                        }
                        .buttonStyle(GSButtonStyle())
                    }
                }

                GSDivider()
                GSRow(
                    symbol: "network",
                    title: "Model connection",
                    text: connectionSummary
                ) {
                    GSPopup(
                        selection: Binding(
                            get: { settings.connection.title },
                            set: { title in
                                if let matched = DesktopCopilotConnection.allCases.first(where: { $0.title == title }) {
                                    settings.connection = matched
                                }
                            }
                        ),
                        options: DesktopCopilotConnection.allCases.map(\.title),
                        label: "Desktop Copilot connection"
                    )
                }

                connectionConfigRows

                if let status = settings.keyStatusMessage, !status.isEmpty {
                    GSDivider()
                    GSInfo(text: status)
                }

                GSDivider()
                GSToggleRow(
                    symbol: "waveform.and.magnifyingglass",
                    title: "Desktop tools in Live Voice",
                    text: "Lets active Gemini Live and OpenAI Live voice sessions invoke safe desktop actions. Clicks, typing, screenshots, and recordings still require visual review.",
                    isOn: Binding(
                        get: { settings.enableLiveDesktopTools },
                        set: { settings.enableLiveDesktopTools = $0 }
                    )
                )

                GSDivider()
                GSRow(
                    symbol: "hand.raised.fingers.spread",
                    title: "Pointer takeover sensitivity",
                    text: settings.pointerTolerance.detail
                ) {
                    GSPopup(
                        selection: Binding(
                            get: { settings.pointerTolerance.title },
                            set: { title in
                                if let matched = DesktopPointerTolerance.allCases.first(where: { $0.title == title }) {
                                    settings.pointerTolerance = matched
                                }
                            }
                        ),
                        options: DesktopPointerTolerance.allCases.map(\.title),
                        label: "Pointer takeover sensitivity"
                    )
                }

                GSDivider()
                GSToggleRow(
                    symbol: "tortoise",
                    title: "Slower mouse movement",
                    text: "Moves the pointer smoothly across 16 steps when system pointer clicks are enabled, making it easier to see and take over.",
                    isOn: Binding(
                        get: { settings.slowerMouseMovement },
                        set: { settings.slowerMouseMovement = $0 }
                    )
                )

                GSDivider()
                GSToggleRow(
                    symbol: "text.viewfinder",
                    title: "Share active control names",
                    text: "Off by default. Sends up to 48 sanitized foreground button and link labels (never passwords, values, or window titles) to help vision models aim accurately. Resets if you switch providers.",
                    isOn: Binding(
                        get: { settings.shareControlNames },
                        set: { settings.shareControlNames = $0 }
                    )
                )

                GSDivider()
                GSRow(
                    symbol: "globe",
                    title: "Command language",
                    text: "Controls offline multilingual quick commands and reply language."
                ) {
                    GSPopup(
                        selection: Binding(
                            get: { DesktopLanguageCatalog.displayName(for: settings.language) },
                            set: { label in
                                if let match = DesktopLanguageCatalog.pickerOptions.first(where: { $0.label == label }) {
                                    settings.language = match.id
                                } else {
                                    settings.language = "auto"
                                }
                            }
                        ),
                        options: DesktopLanguageCatalog.pickerOptions.map(\.label),
                        label: "Desktop Copilot language"
                    )
                }

                GSDivider()
                GSRow(
                    symbol: "text.alignleft",
                    title: "Custom instructions",
                    text: "Plain-text preferences sent with desktop requests. Never store passwords or API keys here."
                ) {
                    GSTextInput(
                        text: Binding(
                            get: { settings.customInstructions },
                            set: { settings.customInstructions = $0 }
                        ),
                        placeholder: "e.g. Confirm before closing tabs",
                        label: "Desktop Copilot custom instructions"
                    )
                }

                GSDivider()
                GSInfo(
                    text: "Headless native button clicks (AXPress), keyboard shortcuts, scrolling, opening apps, and screen annotations work without moving your mouse. Raw pointer clicks remain gated by Move the system pointer in Settings > Privacy."
                )
            }
            .disabled(!settings.enabled)
            .opacity(settings.enabled ? 1 : 0.5)
        }
    }

    private var connectionSummary: String {
        switch settings.connection {
        case .zeusBrain:
            "Uses your configured Zeus AI vision model (Claude, OpenAI, or Anthropic)."
        case .geminiLive:
            "Streams 1 fps screen vision and live audio to Gemini Live (key saved in Settings > Voice)."
        case .openAILive:
            "Streams live audio and screen context to OpenAI Realtime (key saved in Settings > Voice)."
        case .openRouter:
            "OpenAI-compatible tool loop via openrouter.ai."
        case .vercelGateway:
            "OpenAI-compatible tool loop via Vercel AI Gateway."
        case .customGateway:
            "Custom HTTPS endpoint (or HTTP on localhost only) with URL-bound Keychain credential."
        case .ollamaVision:
            "Runs locally on http://127.0.0.1:11434 with local vision models only."
        case .lmStudio:
            "Runs against LM Studio or another local OpenAI-compatible vision server."
        }
    }

    @ViewBuilder
    private var connectionConfigRows: some View {
        switch settings.connection {
        case .openRouter:
            GSDivider()
            GSRow(symbol: "cpu", title: "OpenRouter model", text: "Vision-capable model ID (for example google/gemini-4-neon).") {
                GSTextInput(
                    text: Binding(get: { settings.openRouterModel }, set: { settings.openRouterModel = $0 }),
                    placeholder: "google/gemini-4-neon",
                    label: "OpenRouter model"
                )
            }
            GSDivider()
            GSRow(
                symbol: "key",
                title: "OpenRouter API key",
                text: settings.openRouterKeySaved ? "Saved in Keychain." : "Stored only in your Keychain. Starts with sk-or-."
            ) {
                keyFieldRow(
                    saved: settings.openRouterKeySaved,
                    draft: Binding(get: { settings.openRouterKeyDraft }, set: { settings.openRouterKeyDraft = $0 }),
                    label: "OpenRouter API key",
                    onSave: { settings.saveOpenRouterKey() },
                    onClear: { settings.removeOpenRouterKey() }
                )
            }

        case .vercelGateway:
            GSDivider()
            GSRow(symbol: "cpu", title: "Vercel Gateway model", text: "Vision-capable model ID.") {
                GSTextInput(
                    text: Binding(get: { settings.vercelModel }, set: { settings.vercelModel = $0 }),
                    placeholder: "google/gemini-4-neon-fast",
                    label: "Vercel Gateway model"
                )
            }
            GSDivider()
            GSRow(
                symbol: "key",
                title: "Vercel AI Gateway key",
                text: settings.vercelKeySaved ? "Saved in Keychain." : "Stored only in your Keychain."
            ) {
                keyFieldRow(
                    saved: settings.vercelKeySaved,
                    draft: Binding(get: { settings.vercelKeyDraft }, set: { settings.vercelKeyDraft = $0 }),
                    label: "Vercel AI Gateway key",
                    onSave: { settings.saveVercelKey() },
                    onClear: { settings.removeVercelKey() }
                )
            }

        case .customGateway:
            GSDivider()
            GSRow(symbol: "link", title: "Gateway base URL", text: "HTTPS for remote gateways; HTTP allowed only on localhost/127.0.0.1.") {
                GSTextInput(
                    text: Binding(get: { settings.customGatewayBaseURL }, set: { settings.customGatewayBaseURL = $0 }),
                    placeholder: "https://gateway.example.com/v1",
                    label: "Custom gateway base URL"
                )
            }
            GSDivider()
            GSRow(symbol: "cpu", title: "Gateway model", text: "Vision-capable model ID served by your endpoint.") {
                GSTextInput(
                    text: Binding(get: { settings.customGatewayModel }, set: { settings.customGatewayModel = $0 }),
                    placeholder: "model-name",
                    label: "Custom gateway model"
                )
            }
            GSDivider()
            GSRow(
                symbol: "key",
                title: "Gateway API key",
                text: settings.customKeySaved ? "Saved in Keychain and bound to this base URL." : "Optional. Stored in Keychain and cleared automatically if you change the base URL."
            ) {
                keyFieldRow(
                    saved: settings.customKeySaved,
                    draft: Binding(get: { settings.customKeyDraft }, set: { settings.customKeyDraft = $0 }),
                    label: "Custom gateway API key",
                    onSave: { settings.saveCustomGatewayKey() },
                    onClear: { settings.removeCustomGatewayKey() }
                )
            }

        case .ollamaVision:
            GSDivider()
            GSRow(symbol: "desktopcomputer", title: "Ollama vision model", text: "Local vision model (for example qwen3-vl:2b-instruct). Cloud-tagged Ollama models are refused.") {
                GSTextInput(
                    text: Binding(get: { settings.ollamaVisionModel }, set: { settings.ollamaVisionModel = $0 }),
                    placeholder: "qwen3-vl:2b-instruct",
                    label: "Ollama vision model"
                )
            }

        case .lmStudio:
            GSDivider()
            GSRow(symbol: "link", title: "Local server URL", text: "Default LM Studio endpoint is http://127.0.0.1:1234/v1.") {
                GSTextInput(
                    text: Binding(get: { settings.lmStudioBaseURL }, set: { settings.lmStudioBaseURL = $0 }),
                    placeholder: "http://127.0.0.1:1234/v1",
                    label: "LM Studio server URL"
                )
            }
            GSDivider()
            GSRow(symbol: "cpu", title: "Loaded vision model", text: "Model identifier loaded in LM Studio.") {
                GSTextInput(
                    text: Binding(get: { settings.lmStudioModel }, set: { settings.lmStudioModel = $0 }),
                    placeholder: "qwen3-vl-2b-instruct",
                    label: "LM Studio model"
                )
            }

        case .zeusBrain, .geminiLive, .openAILive:
            EmptyView()
        }
    }

    private func keyFieldRow(
        saved: Bool,
        draft: Binding<String>,
        label: String,
        onSave: @escaping () -> Void,
        onClear: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            SecureField(saved ? "Saved" : "Paste a key", text: draft)
                .textFieldStyle(.plain)
                .snapshotSafeText(draft.wrappedValue, placeholder: saved ? "Saved" : "Paste a key", secure: true)
                .font(OB.font(13.5)).foregroundStyle(GS.text)
                .padding(.horizontal, 10).frame(width: 200, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                .accessibilityLabel(label)
                .onSubmit { onSave() }
            Button("Save key") { onSave() }
                .buttonStyle(GSButtonStyle())
                .disabled(draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if saved {
                Button("Clear") { onClear() }
                    .buttonStyle(GSButtonStyle())
            }
        }
    }
}
