import Foundation
import Observation
import ZeusCore

/// Persistent preferences and Keychain-backed credentials for Zeus Desktop Copilot
/// (adapted from saadkamal/opensky, MIT License).
/// All opt-in privacy switches (`shareControlNames`, `PhysicalPointerSettings`) default to OFF.
@MainActor
@Observable
final class DesktopCopilotSettings {
    static let shared = DesktopCopilotSettings()

    static let openRouterKeyAccount = "desktop.openrouter.api-key"
    static let vercelKeyAccount = "desktop.vercel.api-key"
    static let customKeyAccount = "desktop.custom.api-key"

    private let defaults: UserDefaults
    private let allowKeychain: Bool

    /// Master switch. Off by default: while it is off nothing desktop-related runs (no chat or voice
    /// routing, no `zeus desktop`, no bar, no live `desktop` tool).
    var enabled: Bool {
        didSet { defaults.set(enabled, forKey: "desktopCopilot.enabled") }
    }

    var connection: DesktopCopilotConnection {
        didSet {
            guard connection != oldValue else { return }
            defaults.set(connection.rawValue, forKey: "desktopCopilot.connection")
            // Switching provider resets opt-in control sharing so labels never leak unexpectedly.
            if shareControlNames { shareControlNames = false }
        }
    }

    var pointerTolerance: DesktopPointerTolerance {
        didSet { defaults.set(pointerTolerance.rawValue, forKey: "desktopCopilot.pointerTolerance") }
    }

    var slowerMouseMovement: Bool {
        didSet { defaults.set(slowerMouseMovement, forKey: "desktopCopilot.slowerMouse") }
    }

    /// Explicit opt-in: adds up to 48 sanitized foreground control labels/centers to model prompts.
    var shareControlNames: Bool {
        didSet { defaults.set(shareControlNames, forKey: "desktopCopilot.shareControls") }
    }

    /// Closed-list language code ("auto" or supported ISO/script tag).
    var language: String {
        didSet {
            let clean = DesktopLanguageCatalog.languageCode(language)
            if clean != language {
                language = clean
                return
            }
            defaults.set(clean, forKey: "desktopCopilot.language")
        }
    }

    /// Plain-text user instructions (capped at 3000 characters; never store secrets here).
    var customInstructions: String {
        didSet {
            if customInstructions.count > 3000 {
                customInstructions = String(customInstructions.prefix(3000))
                return
            }
            defaults.set(customInstructions, forKey: "desktopCopilot.customInstructions")
        }
    }

    var openRouterModel: String {
        didSet { defaults.set(openRouterModel, forKey: "desktopCopilot.openRouterModel") }
    }

    var vercelModel: String {
        didSet { defaults.set(vercelModel, forKey: "desktopCopilot.vercelModel") }
    }

    var customGatewayBaseURL: String {
        didSet {
            guard customGatewayBaseURL != oldValue else { return }
            defaults.set(customGatewayBaseURL, forKey: "desktopCopilot.customBaseURL")
            if !oldValue.isEmpty {
                if allowKeychain { _ = Keychain.remove(Self.customKeyAccount) }
                customKeySaved = false
                if shareControlNames { shareControlNames = false }
            }
        }
    }

    var customGatewayModel: String {
        didSet { defaults.set(customGatewayModel, forKey: "desktopCopilot.customModel") }
    }

    var ollamaVisionModel: String {
        didSet { defaults.set(ollamaVisionModel, forKey: "desktopCopilot.ollamaModel") }
    }

    var lmStudioBaseURL: String {
        didSet { defaults.set(lmStudioBaseURL, forKey: "desktopCopilot.lmStudioBaseURL") }
    }

    var lmStudioModel: String {
        didSet { defaults.set(lmStudioModel, forKey: "desktopCopilot.lmStudioModel") }
    }

    /// Allows active Gemini Live and OpenAI Live voice sessions to call the `desktop` tool
    /// (every mutating action still passes through visual review and takeover guards).
    /// Off by default, and only honored while the master switch `enabled` is on.
    var enableLiveDesktopTools: Bool {
        didSet { defaults.set(enableLiveDesktopTools, forKey: "desktopCopilot.liveDesktopTools") }
    }

    /// Live voice sessions get the `desktop` tool only when both switches are on.
    var liveToolsActive: Bool { enabled && enableLiveDesktopTools }

    /// Drafts for Keychain fields in Settings (never persisted in UserDefaults).
    var openRouterKeyDraft = ""
    var vercelKeyDraft = ""
    var customKeyDraft = ""
    private(set) var openRouterKeySaved = false
    private(set) var vercelKeySaved = false
    private(set) var customKeySaved = false
    var keyStatusMessage: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.allowKeychain = (defaults === UserDefaults.standard)
        self.enabled = defaults.bool(forKey: "desktopCopilot.enabled")
        let rawConn = defaults.string(forKey: "desktopCopilot.connection") ?? ""
        self.connection = DesktopCopilotConnection(rawValue: rawConn) ?? .zeusBrain
        let rawTol = defaults.string(forKey: "desktopCopilot.pointerTolerance") ?? ""
        self.pointerTolerance = DesktopPointerTolerance(rawValue: rawTol) ?? .sensitive
        self.slowerMouseMovement = defaults.bool(forKey: "desktopCopilot.slowerMouse")
        self.shareControlNames = defaults.bool(forKey: "desktopCopilot.shareControls")
        self.language = DesktopLanguageCatalog.languageCode(defaults.string(forKey: "desktopCopilot.language"))
        self.customInstructions = String((defaults.string(forKey: "desktopCopilot.customInstructions") ?? "").prefix(3000))
        self.openRouterModel = defaults.string(forKey: "desktopCopilot.openRouterModel") ?? "google/gemini-4-neon"
        self.vercelModel = defaults.string(forKey: "desktopCopilot.vercelModel") ?? "google/gemini-4-neon-fast"
        self.customGatewayBaseURL = defaults.string(forKey: "desktopCopilot.customBaseURL") ?? ""
        self.customGatewayModel = defaults.string(forKey: "desktopCopilot.customModel") ?? ""
        self.ollamaVisionModel = defaults.string(forKey: "desktopCopilot.ollamaModel") ?? "qwen3-vl:2b-instruct"
        self.lmStudioBaseURL = defaults.string(forKey: "desktopCopilot.lmStudioBaseURL") ?? "http://127.0.0.1:1234/v1"
        self.lmStudioModel = defaults.string(forKey: "desktopCopilot.lmStudioModel") ?? ""
        self.enableLiveDesktopTools = defaults.object(forKey: "desktopCopilot.liveDesktopTools") as? Bool ?? false
        if allowKeychain {
            refreshKeychainFlags()
        }
    }

    func refreshKeychainFlags() {
        guard allowKeychain else {
            openRouterKeySaved = false
            vercelKeySaved = false
            customKeySaved = false
            return
        }
        openRouterKeySaved = resolvedOpenRouterKey() != nil
        vercelKeySaved = resolvedVercelKey() != nil
        customKeySaved = resolvedCustomKey() != nil
    }

    func saveOpenRouterKey() {
        let trimmed = openRouterKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let err = DesktopCredentialValidator.validateKey(trimmed, for: .openRouter) {
            keyStatusMessage = err
            return
        }
        guard Keychain.set(trimmed, for: Self.openRouterKeyAccount) else {
            keyStatusMessage = "Could not save OpenRouter key to Keychain."
            return
        }
        openRouterKeyDraft = ""
        openRouterKeySaved = true
        keyStatusMessage = "OpenRouter key saved in Keychain."
    }

    func removeOpenRouterKey() {
        _ = Keychain.remove(Self.openRouterKeyAccount)
        openRouterKeySaved = resolvedOpenRouterKey() != nil
        keyStatusMessage = "OpenRouter key removed."
    }

    func saveVercelKey() {
        let trimmed = vercelKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let err = DesktopCredentialValidator.validateKey(trimmed, for: .vercelGateway) {
            keyStatusMessage = err
            return
        }
        guard Keychain.set(trimmed, for: Self.vercelKeyAccount) else {
            keyStatusMessage = "Could not save Vercel AI Gateway key to Keychain."
            return
        }
        vercelKeyDraft = ""
        vercelKeySaved = true
        keyStatusMessage = "Vercel AI Gateway key saved in Keychain."
    }

    func removeVercelKey() {
        _ = Keychain.remove(Self.vercelKeyAccount)
        vercelKeySaved = resolvedVercelKey() != nil
        keyStatusMessage = "Vercel AI Gateway key removed."
    }

    func saveCustomGatewayKey() {
        let trimmed = customKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalizedBase: String
        do {
            normalizedBase = try DesktopGatewayURL.normalize(customGatewayBaseURL)
        } catch {
            keyStatusMessage = error.localizedDescription
            return
        }
        let packed = DesktopCredentialValidator.packCustomSecret(baseURL: normalizedBase, key: trimmed)
        guard Keychain.set(packed, for: Self.customKeyAccount) else {
            keyStatusMessage = "Could not save custom gateway key to Keychain."
            return
        }
        customKeyDraft = ""
        customKeySaved = true
        keyStatusMessage = "Custom gateway key saved and bound to \(normalizedBase)."
    }

    func removeCustomGatewayKey() {
        _ = Keychain.remove(Self.customKeyAccount)
        customKeySaved = resolvedCustomKey() != nil
        keyStatusMessage = "Custom gateway key removed."
    }

    func resolvedOpenRouterKey() -> String? {
        guard allowKeychain else { return nil }
        if let env = ProcessInfo.processInfo.environment["OPENROUTER_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines), !env.isEmpty {
            return env
        }
        let stored = Keychain.get(Self.openRouterKeyAccount)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (stored?.isEmpty == false) ? stored : nil
    }

    func resolvedVercelKey() -> String? {
        guard allowKeychain else { return nil }
        if let env = ProcessInfo.processInfo.environment["AI_GATEWAY_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines), !env.isEmpty {
            return env
        }
        let stored = Keychain.get(Self.vercelKeyAccount)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (stored?.isEmpty == false) ? stored : nil
    }

    func resolvedCustomKey() -> String? {
        guard allowKeychain else { return nil }
        guard let normalized = try? DesktopGatewayURL.normalize(customGatewayBaseURL) else { return nil }
        let env = ProcessInfo.processInfo.environment
        if let envBase = env["OPENSKY_CUSTOM_BASE_URL"],
           let envKey = env["OPENSKY_CUSTOM_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envKey.isEmpty,
           let normEnvBase = try? DesktopGatewayURL.normalize(envBase),
           normEnvBase == normalized {
            return envKey
        }
        guard let stored = Keychain.get(Self.customKeyAccount) else { return nil }
        return DesktopCredentialValidator.unpackCustomSecret(stored, expectedBaseURL: normalized)
    }

    var languageRule: String {
        DesktopLanguageCatalog.languageInstructions(language)
    }
}
