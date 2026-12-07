import SwiftUI
import ZeusCore

/// Jev speaks whether it is on, whether a key is saved, and whether a limit is set. It does not read the key or the amount.
enum JevSetupVoice {
    @MainActor static var speakJev: () -> Void = {}
}

/// Confirm no charge and Try with Jev speak which Jev buttons are up. Nothing is billed or retried.
enum JevButtonVoice {
    @MainActor static var speakButtons: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var pause = "Hidden"
    @MainActor static var trial = "Hidden"

    @MainActor static func sync(pause: String, trial: Bool) {
        onPage = true
        self.pause = pause
        self.trial = trial ? "Shown" : "Hidden"
    }

    @MainActor static func close() {
        onPage = false
        pause = "Hidden"
        trial = "Hidden"
    }
}

/// Save key and Remove speak which Jev key buttons are up. The key stays unspoken. Nothing is saved.
enum JevKeyVoice {
    @MainActor static var speakKey: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var save = "Hidden"
    @MainActor static var drop = "Hidden"

    @MainActor static func sync(save: String, drop: String) {
        onPage = true
        self.save = save
        self.drop = drop
    }

    @MainActor static func close() {
        onPage = false
        save = "Hidden"
        drop = "Hidden"
    }
}

/// Set limit and Remove speak which monthly-limit buttons are up. The amount stays unspoken.
enum LimitButtonVoice {
    @MainActor static var speakLimit: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var set = "Dim"
    @MainActor static var drop = "Hidden"

    @MainActor static func sync(set: String, drop: String) {
        onPage = true
        self.set = set
        self.drop = drop
    }

    @MainActor static func close() {
        onPage = false
        set = "Dim"
        drop = "Hidden"
    }
}

/// Draft for the Engine page text fields (this toolchain has no SwiftUI `@State` macro).
@MainActor
@Observable
final class EnginePageState {
    static let shared = EnginePageState()
    var kevEndpointDraft = ""
    var kevKeyDraft = ""
    var jevKeyDraft = ""
    var jevInputTokensDraft = ""
    /// "Confirm no charge" needs a second click before it clears the pending request.
    var confirmingNoCharge = false
    /// The monthly limit being typed. Empty by default: the owner sets the amount.
    var capDraft = ""
}

/// Settings > Engine: optional local/self-hosted Kev (free, calibrated probabilities, runs first)
/// and paid cloud Jev (TypeSafe System One, behind a key in the Keychain and a monthly limit).
/// The estimate is local; provider billing remains authoritative.
@MainActor
struct EnginePage: View {
    private let center: IntelligenceCenter
    private let page: EnginePageState
    private let testMode: Bool

    init(center: IntelligenceCenter = .shared, page: EnginePageState = .shared, testMode: Bool = false) {
        self.center = center
        self.page = page
        self.testMode = testMode
    }

    var body: some View {
        if testMode { testModeBanner }
        GSPageHeading(section: .engine, subtitle: "How instant commands are understood, and what it costs.")
            .padding(.bottom, -GS.cardGap)
        kevCard
        GSCard("Instant commands") {
            GSRow(symbol: "bolt", title: "Jev", text: center.jevReadiness.statusText) {
                HStack(spacing: 8) {
                    GSStatus(ok: center.jevReadiness == .ready, text: center.jevReadiness == .ready ? "On" : "Off")
                }
            }
            GSDivider()
            if testMode {
                GSRow(symbol: "key", title: "API key", text: "Disabled in Test Mode. No Keychain item is read or written.") {
                    HStack(spacing: 8) {
                        Text("Unavailable").font(OB.font(13.5, .semibold)).foregroundStyle(GS.secondary)
                    }
                }
            } else {
                GSRow(symbol: "key", title: "API key", text: center.hasJevKey ? "Saved in your Keychain. Zeus reads it once." : "Kept in your Keychain. Without a key Jev never runs.") {
                    HStack(spacing: 10) {
                        SecureField(center.hasJevKey ? "Saved" : "Paste a key", text: Binding(get: { page.jevKeyDraft }, set: { page.jevKeyDraft = $0 }))
                            .textFieldStyle(.plain)
                            .snapshotSafeText(page.jevKeyDraft, placeholder: center.hasJevKey ? "Saved" : "Paste a key", secure: true)
                            .font(OB.font(13.5)).foregroundStyle(GS.text)
                            .padding(.horizontal, 10).frame(width: 170, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                            .accessibilityLabel("Jev API key")
                            .onSubmit(saveKey)
                        Button("Save key", action: saveKey)
                            .buttonStyle(GSButtonStyle())
                            .disabled(page.jevKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityLabel("Save Jev API key")
                        if center.hasJevKey {
                            Button("Remove") { center.saveJevKey("") }
                                .buttonStyle(GSButtonStyle())
                                .accessibilityLabel("Remove Jev API key")
                        }
                    }
                }
            }
            GSDivider()
            GSRow(symbol: "dollarsign.circle", title: "Monthly limit", text: capRowText) {
                HStack(spacing: 10) {
                    TextField("US$", text: Binding(get: { page.capDraft }, set: { page.capDraft = $0 }))
                        .textFieldStyle(.plain)
                        .snapshotSafeText(page.capDraft, placeholder: "US$")
                        .font(OB.font(13.5)).foregroundStyle(GS.text)
                        .padding(.horizontal, 10).frame(width: 88, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                        .accessibilityLabel("Jev monthly limit in US dollars")
                        .accessibilityIdentifier("settings.engine.jevLimit")
                        .onSubmit(saveCap)
                    Button("Set limit", action: saveCap).buttonStyle(GSButtonStyle()).disabled(parsedCapDraft == nil)
                    if (center.jevBudget.monthlyCap ?? 0) > 0 {
                        Button("Remove") { page.capDraft = ""; center.setJevCap(nil) }
                            .buttonStyle(GSButtonStyle())
                            .accessibilityLabel("Remove Jev monthly limit")
                    }
                }
            }
            GSDivider()
            GSRow(symbol: "chart.bar", title: "This month", text: monthSummary) {
                CapMeter(fraction: Self.fraction(center.jevBudget))
                    .frame(width: 120, height: 8)
                    .accessibilityLabel("Jev spend this month").accessibilityValue(monthSummary)
            }
            if center.jevReservationStatus == .reconciliationRequired {
                GSDivider()
                GSRow(symbol: "exclamationmark.triangle", title: "Jev paused", text: "Check the provider usage page before reconciling this request.")
                GSRow(title: "Billed input tokens", text: "Enter the input-token count shown by the provider.") {
                    HStack(spacing: 8) {
                        TextField("Tokens", text: Binding(get: { page.jevInputTokensDraft }, set: { page.jevInputTokensDraft = $0 }))
                            .textFieldStyle(.plain)
                            .snapshotSafeText(page.jevInputTokensDraft, placeholder: "Tokens")
                            .font(OB.font(13.5)).foregroundStyle(GS.text)
                            .padding(.horizontal, 10).frame(width: 88, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                            .accessibilityLabel("Billed cloud model input tokens")
                        Button("Record usage", action: reconcileBilledUsage)
                            .buttonStyle(GSButtonStyle()).disabled(parsedBilledInputTokens == nil)
                    }
                }
                GSRow(title: "No charge", text: "Choose only after provider usage confirms this request was not billed.") {
                    if page.confirmingNoCharge {
                        HStack(spacing: 8) {
                            Button("Yes, not billed") { confirmNoCharge() }
                                .buttonStyle(GSButtonStyle(prominent: true))
                                .accessibilityLabel("Yes, provider usage shows this request was not billed")
                            Button("Cancel") { page.confirmingNoCharge = false }.buttonStyle(GSButtonStyle())
                        }
                    } else {
                        HStack(spacing: 8) {
                            Button("Confirm no charge") { page.confirmingNoCharge = true }.buttonStyle(GSButtonStyle())
                        }
                    }
                }
            }
            if let message = center.jevMessage { GSInfo(text: message) }
        }
        .onAppear {
            if !testMode {
                if page.kevEndpointDraft.isEmpty { page.kevEndpointDraft = center.kevConfig.endpoint }
                center.refreshKevStatus(probeNetwork: true)
            }
            publishJevButtons()
            publishJevKeyButtons()
            publishLimitButtons()
        }
        .onDisappear {
            JevButtonVoice.close()
            JevKeyVoice.close()
            LimitButtonVoice.close()
        }
        .onChange(of: jevButtonToken) { publishJevButtons() }
        .onChange(of: jevKeyToken) { publishJevKeyButtons() }
        .onChange(of: limitToken) { publishLimitButtons() }
        GSCard("Recent answers") {
            if center.history.isEmpty {
                GSRow(title: "Nothing yet", text: "Commands you give appear here with the engine that understood them.")
            }
            ForEach(Array(center.history.prefix(6).enumerated()), id: \.element.id) { index, record in
                if index > 0 { GSDivider() }
                GSRow(title: record.utterance, text: record.intent) {
                    HStack(spacing: 8) {
                        EngineBadge(engine: record.engineName)
                        if !testMode, record.decision?.source != .kev, center.kevAvailable {
                            Button("Try with Kev") { Task { await center.tryWithKev(record) } }
                                .buttonStyle(GSButtonStyle()).accessibilityLabel("Run \(record.utterance) again with Kev")
                        }
                        if !testMode, record.decision?.source != .jev, center.jevAvailable {
                            Button("Try with Jev") { Task { await center.tryWithJev(record) } }
                                .buttonStyle(GSButtonStyle()).accessibilityLabel("Run \(record.utterance) again with Jev")
                        }
                    }
                }
            }
        }
        .task { await center.refreshBudget() }
    }

    @ViewBuilder
    private var kevCard: some View {
        GSCard(testMode || center.kevConfig.isLocalEndpoint ? "Kev (local)" : "Kev (remote)") {
            if testMode {
                GSRow(symbol: "cpu", title: "Kev", text: "Disabled in Test Mode. No local server, network probe, or Keychain item is used.") {
                    Text("Unavailable").font(OB.font(13.5, .semibold)).foregroundStyle(GS.secondary)
                }
            } else {
                GSRow(symbol: "cpu", title: "Kev", text: center.kevReadiness.statusText) {
                    HStack(spacing: 12) {
                        GSStatus(ok: center.kevReadiness.isReady, text: center.kevReadiness.statusPillText)
                        Toggle("Enable Kev", isOn: Binding(
                            get: { center.kevConfig.enabled },
                            set: { center.setKevEnabled($0) }
                        ))
                        .toggleStyle(GSToggleStyle())
                        .labelsHidden()
                        .accessibilityIdentifier("settings.engine.kevEnabled")
                    }
                }
                if center.kevConfig.enabled {
                    if center.kevConfig.isLocalEndpoint {
                        GSDivider()
                        GSRow(symbol: "server.rack", title: "Local server", text: center.kevConfig.model.memoryHint) {
                            HStack(spacing: 0) {
                                GSPopup(
                                    selection: Binding(
                                        get: { center.kevConfig.model.displayName },
                                        set: { if let choice = KevModelChoice.fromDisplayName($0) { center.setKevModel(choice) } }
                                    ),
                                    options: KevModelChoice.allDisplayNames,
                                    label: "Kev model"
                                )
                                .disabled(center.kevReadiness.isBusy)
                                kevLocalActionControl
                            }
                        }
                    }
                    GSDivider()
                    GSRow(
                        symbol: "network",
                        title: "Endpoint",
                        text: center.kevConfig.isLocalEndpoint
                            ? "Local loopback URL. Enter an https:// URL for a remote or Modal Kev server."
                            : "Remote HTTPS server. Stays active even when your Mac is on Low Power Mode."
                    ) {
                        HStack(spacing: 8) {
                            TextField(KevEndpointPolicy.defaultBaseURLString, text: Binding(
                                get: { page.kevEndpointDraft },
                                set: { page.kevEndpointDraft = $0 }
                            ))
                            .textFieldStyle(.plain)
                            .snapshotSafeText(page.kevEndpointDraft, placeholder: KevEndpointPolicy.defaultBaseURLString)
                            .font(OB.font(13.5)).foregroundStyle(GS.text)
                            .padding(.horizontal, 10).frame(width: 210, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                            .accessibilityLabel("Kev server endpoint")
                            .accessibilityIdentifier("settings.engine.kevEndpoint")
                            .onSubmit(saveKevEndpoint)
                            Button("Save", action: saveKevEndpoint)
                                .buttonStyle(GSButtonStyle())
                                .disabled(page.kevEndpointDraft.trimmingCharacters(in: .whitespacesAndNewlines) == center.kevConfig.endpoint)
                            Button("Test") { center.probeKev() }
                                .buttonStyle(GSButtonStyle())
                                .disabled(center.kevReadiness.isBusy)
                        }
                    }
                    GSDivider()
                    GSRow(
                        symbol: "key",
                        title: "API key",
                        text: center.hasKevKey
                            ? "Saved in your Keychain as bearer auth for Kev requests."
                            : "Optional locally. Set only if your Kev server requires KEV_API_KEY."
                    ) {
                        HStack(spacing: 10) {
                            SecureField(center.hasKevKey ? "Saved" : "Optional key", text: Binding(
                                get: { page.kevKeyDraft },
                                set: { page.kevKeyDraft = $0 }
                            ))
                            .textFieldStyle(.plain)
                            .snapshotSafeText(page.kevKeyDraft, placeholder: center.hasKevKey ? "Saved" : "Optional key", secure: true)
                            .font(OB.font(13.5)).foregroundStyle(GS.text)
                            .padding(.horizontal, 10).frame(width: 170, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                            .accessibilityLabel("Kev API key")
                            .onSubmit(saveKevKey)
                            Button("Save key", action: saveKevKey)
                                .buttonStyle(GSButtonStyle())
                                .disabled(page.kevKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                .accessibilityLabel("Save Kev API key")
                            if center.hasKevKey {
                                Button("Remove") { center.saveKevKey("") }
                                    .buttonStyle(GSButtonStyle())
                                    .accessibilityLabel("Remove Kev API key")
                            }
                        }
                    }
                    if let message = center.kevStatusMessage { GSInfo(text: message) }
                }
            }
        }
    }

    @ViewBuilder
    private var kevLocalActionControl: some View {
        switch center.kevReadiness {
        case .installing:
            HStack(spacing: 8) {
                Button("Setting up...") {}
                    .buttonStyle(GSButtonStyle())
                    .disabled(true)
                Button("Cancel") { center.stopKev() }
                    .buttonStyle(GSButtonStyle())
            }
        case .starting:
            HStack(spacing: 8) {
                Button("Starting...") {}
                    .buttonStyle(GSButtonStyle())
                    .disabled(true)
                Button("Stop") { center.stopKev() }
                    .buttonStyle(GSButtonStyle())
            }
        case .ready:
            if center.kevManagedRunning {
                Button("Stop") { center.stopKev() }
                    .buttonStyle(GSButtonStyle())
            } else {
                Text("External")
                    .font(OB.font(13, .semibold))
                    .foregroundStyle(GS.secondary)
            }
        default:
            if center.kevInstalled {
                Button("Start") { center.startKev() }
                    .buttonStyle(GSButtonStyle(prominent: true))
                    .disabled(center.kevConfig.sidecarPort == nil)
            } else {
                Button("Set up Kev") { center.setUpKev() }
                    .buttonStyle(GSButtonStyle(prominent: true))
            }
        }
    }

    private func saveKevEndpoint() {
        if center.saveKevEndpoint(page.kevEndpointDraft) {
            page.kevEndpointDraft = center.kevConfig.endpoint
        }
    }

    private func saveKevKey() {
        guard !page.kevKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if center.saveKevKey(page.kevKeyDraft) { page.kevKeyDraft = "" }
    }

    private var testModeBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "testtube.2").font(.system(size: 19, weight: .semibold)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("TEST MODE: SYNTHETIC DATA ONLY").font(OB.font(13, .bold))
                Text("In-memory state only. No Keychain, model providers, routines, hooks, or helper installers are available.")
                    .font(OB.font(12.5)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Color.orange)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orange.opacity(0.5)))
        .accessibilityElement(children: .combine)
    }

    /// Confirm no charge, or Try with Jev. Reading them does not bill a request or retry one.
    private var jevButtonToken: String {
        let parts = jevButtonParts()
        return "\(parts.pause)|\(parts.trial)"
    }

    private func jevButtonParts() -> (pause: String, trial: Bool) {
        let pause = center.jevReservationStatus == .reconciliationRequired
            ? (page.confirmingNoCharge ? "Yes" : "Ask")
            : "Hidden"
        let trial = !testMode && center.jevAvailable && center.history.prefix(6).contains { $0.decision?.source != .jev }
        return (pause, trial)
    }

    private func publishJevButtons() {
        let parts = jevButtonParts()
        JevButtonVoice.sync(pause: parts.pause, trial: parts.trial)
    }

    /// Save key follows an empty field. Remove follows a saved key. Reading them does not save or remove it.
    private var jevKeyToken: String {
        let parts = jevKeyParts()
        return "\(parts.save)|\(parts.drop)"
    }

    private func jevKeyParts() -> (save: String, drop: String) {
        if testMode { return ("Hidden", "Hidden") }
        let save = page.jevKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Dim" : "Ready"
        let drop = center.hasJevKey ? "Shown" : "Hidden"
        return (save, drop)
    }

    private func publishJevKeyButtons() {
        let parts = jevKeyParts()
        JevKeyVoice.sync(save: parts.save, drop: parts.drop)
    }

    /// Set limit follows a real amount. Remove follows a saved limit. Reading them does not save or clear it.
    private var limitToken: String {
        let parts = limitParts()
        return "\(parts.set)|\(parts.drop)"
    }

    private func limitParts() -> (set: String, drop: String) {
        let set = parsedCapDraft == nil ? "Dim" : "Ready"
        let drop = (center.jevBudget.monthlyCap ?? 0) > 0 ? "Shown" : "Hidden"
        return (set, drop)
    }

    private func publishLimitButtons() {
        let parts = limitParts()
        LimitButtonVoice.sync(set: parts.set, drop: parts.drop)
    }

    /// Return in an empty field must not remove the saved key; Remove is the only way to delete it.
    private func saveKey() {
        guard !page.jevKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if center.saveJevKey(page.jevKeyDraft) { page.jevKeyDraft = "" }
    }

    private var parsedCapDraft: Double? {
        let text = page.capDraft.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "US$", with: "").replacingOccurrences(of: "$", with: "")
        guard let value = Double(text), value > 0 else { return nil }
        return min(value, JevBudgetStore.maxCap)
    }

    private func saveCap() {
        guard let value = parsedCapDraft else { return }
        center.setJevCap(value)
        page.capDraft = ""
    }

    private var capRowText: String {
        guard let cap = center.jevBudget.monthlyCap, cap > 0 else { return "Set a monthly limit to turn Jev on" }
        return String(format: "Limit US$%.0f a month (the most is US$%.0f). Local estimate only; provider billing decides the real limit.", min(cap, JevBudgetStore.maxCap), JevBudgetStore.maxCap)
    }

    private func confirmNoCharge() {
        page.confirmingNoCharge = false
        Task { await center.reconcileJevPending(.confirmedUnbilled) }
    }

    /// The "This month" sentence, from the same live budget the cap pop-up reads, so the two never disagree
    /// (the controller's cached summary starts as "no cap set" until its first refresh finishes).
    private var monthSummary: String {
        guard center.jevReservationStatus == .clear else { return center.budgetSummary }
        let budget = center.jevBudget
        guard let cap = budget.monthlyCap, cap > 0 else { return "Set a monthly limit to turn Jev on" }
        return String(format: "Jev $%.2f of $%.0f", budget.spent, min(cap, JevBudgetStore.maxCap))
    }

    private var parsedBilledInputTokens: Int? {
        guard let tokens = Int(page.jevInputTokensDraft.trimmingCharacters(in: .whitespacesAndNewlines)), tokens >= 0 else { return nil }
        return tokens
    }

    private func reconcileBilledUsage() {
        guard let tokens = parsedBilledInputTokens else { return }
        Task {
            // On failure the token count stays in the field and `jevMessage` explains.
            if await center.reconcileJevPending(.billed(inputTokens: tokens)) { page.jevInputTokensDraft = "" }
        }
    }

    static func fraction(_ budget: JevBudget) -> Double {
        guard let cap = budget.monthlyCap, cap > 0 else { return 0 }
        return min(1, budget.spent / min(cap, JevBudgetStore.maxCap))
    }
}

private struct CapMeter: View {
    let fraction: Double
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(GS.toggleOff)
                Capsule().fill(fraction > 0.9 ? Color.orange : OB.allowed).frame(width: max(fraction > 0 ? 4 : 0, proxy.size.width * fraction))
            }
        }
    }
}
