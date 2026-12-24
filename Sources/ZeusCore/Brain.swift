import Foundation

/// Every AI backend ZEUS can route a voice turn to.
public enum ProviderID: String, Codable, CaseIterable, Sendable {
    case claudeCLI
    case codexCLI
    case geminiCLI
    case cursorAgent
    case ollama
    case dust
    case anthropicAPI
    case openAIAPI
    case anyLLM
}

public struct ProviderCapabilities: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let images = ProviderCapabilities(rawValue: 1 << 0)
    public static let streaming = ProviderCapabilities(rawValue: 1 << 1)
    public static let browserTools = ProviderCapabilities(rawValue: 1 << 2)
    public static let mcp = ProviderCapabilities(rawValue: 1 << 3)
}

public enum ProviderHealth: Equatable, Sendable {
    case ready(version: String?)
    case notInstalled
    case notLoggedIn(hint: String)
    case outdated(found: String, minimum: String)
    case unreachable(reason: String)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

/// One display, captured at hotkey-down. JPEG, longest side 1280 px.
public struct ScreenShot: Sendable {
    public let jpegData: Data
    /// e.g. "screen 1 of 2 — cursor is on this screen (primary focus)"
    public let label: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    /// The display's frame in AppKit points (bottom-left origin), used to map POINT tags back.
    public let displayFrame: CGRect

    public init(jpegData: Data, label: String, pixelWidth: Int, pixelHeight: Int, displayFrame: CGRect) {
        self.jpegData = jpegData
        self.label = label
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.displayFrame = displayFrame
    }
}

/// The active Chrome tab, as reported by the ZEUS extension.
/// The active Chrome tab, read through the ZEUS extension when Chrome is in front.
public struct TabContext: Codable, Equatable, Sendable {
    public let url: String
    public let title: String
    public let selection: String?
    /// Visible page text, trimmed to a few thousand characters.
    public let text: String?
    /// Labels of visible links and buttons, for `browser.click`.
    public let controls: [String]?
    /// The page-state id of `elements`; indexed actions carry it so a changed page is caught.
    public let elementsState: String?
    /// Numbered interactive elements (`page.elements`), for the indexed `browser.*` actions.
    public let elements: [PageElement]?
    /// Main text from an earlier `browser.extract` on this page, already truncated.
    public let extract: String?

    public init(url: String, title: String, selection: String? = nil, text: String? = nil, controls: [String]? = nil,
                elementsState: String? = nil, elements: [PageElement]? = nil, extract: String? = nil) {
        self.url = url
        self.title = title
        self.selection = selection
        self.text = text
        self.controls = controls
        self.elementsState = elementsState
        self.elements = elements
        self.extract = extract
    }

    public func with(extract: String?) -> TabContext {
        TabContext(url: url, title: title, selection: selection, text: text, controls: controls,
                   elementsState: elementsState, elements: elements, extract: extract)
    }
}

/// One past exchange. History is text only: no screenshots, tags stripped.
public struct Exchange: Codable, Equatable, Sendable {
    public let user: String
    public let assistant: String

    /// The answer drew on the screen, a page or a file. It stays set, so a later turn that quotes it is treated the
    /// same way as the turn that saw it.
    public let fromScreen: Bool

    public init(user: String, assistant: String, fromScreen: Bool = false) {
        self.user = user
        self.assistant = assistant
        self.fromScreen = fromScreen
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        user = try values.decode(String.self, forKey: .user)
        assistant = try values.decode(String.self, forKey: .assistant)
        // Saved before the mark existed: it may quote the screen.
        fromScreen = try values.decodeIfPresent(Bool.self, forKey: .fromScreen) ?? true
    }
}

public struct BrainRequest: Sendable {
    public let turn: UUID
    public let transcript: String
    public let screenshots: [ScreenShot]
    public let axSummary: String?
    public let activeTab: TabContext?
    public let history: [Exchange]
    public let systemPrompt: String
    /// More thinking for this turn (`zeus --deep`).
    public let deep: Bool
    /// Set for a spoken turn: seconds an engine may stay silent before it is stopped, and the signal to
    /// launch a CLI lean (no hooks, plugins, MCP or tools). Nil for chat, routines and other long jobs.
    public let firstTextBudget: TimeInterval?
    /// The screenshot is attached because talk drawing is on. A persistent Claude process that took it is replaced
    /// before the next turn; with drawing off nothing is flagged and the process is reused as before.
    public let carriesDrawImage: Bool
    /// A restricted command-line turn: nothing from another turn may reach it and it may reach no other turn,
    /// so a provider must not serve it from a kept conversation.
    public let isolated: Bool
    /// Why `screenshots` is empty, when it is. Nil reads as "not captured this turn".
    public let screenReason: ScreenSightReason?
    /// Optional explicit output token cap (e.g. structured NDJSON streaming scenes). Nil keeps provider defaults.
    public let maxTokens: Int?
    /// Screenshots, screen or accessibility text, page content, an agent's memory, or an earlier answer drawn from them ride this request.
    /// Such a request goes to no CLI that keeps its tools. It stays set when the pixels are dropped.
    public let carriesScreenContent: Bool

    public init(
        turn: UUID = UUID(),
        transcript: String,
        screenshots: [ScreenShot] = [],
        axSummary: String? = nil,
        activeTab: TabContext? = nil,
        history: [Exchange] = [],
        systemPrompt: String,
        deep: Bool = false,
        firstTextBudget: TimeInterval? = nil,
        carriesDrawImage: Bool = false,
        screenReason: ScreenSightReason? = nil,
        maxTokens: Int? = nil,
        carriesScreenContent: Bool = false,
        isolated: Bool = false
    ) {
        // A plain context line (front app, clock) is one line; a window or page reading is more.
        self.carriesScreenContent = carriesScreenContent || !screenshots.isEmpty || carriesDrawImage || activeTab != nil
            || history.contains(where: \.fromScreen)
            || axSummary?.contains("\n") == true
            || [transcript, systemPrompt].contains {
                $0.range(of: #"<untrusted_data nonce="[0-9a-f]{32}""#, options: .regularExpression) != nil
            }
        self.isolated = isolated
        self.carriesDrawImage = carriesDrawImage
        self.screenReason = screenReason
        self.maxTokens = maxTokens
        self.turn = turn
        self.transcript = transcript
        self.screenshots = screenshots
        self.axSummary = axSummary
        self.activeTab = activeTab
        self.history = history
        self.systemPrompt = systemPrompt
        self.deep = deep
        self.firstTextBudget = firstTextBudget
    }

    /// A copy with one field changed. Used when a turn retries deeper, or a racer needs its own id so cancelling the loser leaves the winner running.
    public func with(turn: UUID? = nil, transcript: String? = nil, screenshots: [ScreenShot]? = nil,
                     systemPrompt: String? = nil, deep: Bool? = nil,
                     firstTextBudget: TimeInterval? = nil, screenReason: ScreenSightReason? = nil,
                     carriesDrawImage: Bool? = nil, maxTokens: Int? = nil) -> BrainRequest {
        BrainRequest(turn: turn ?? self.turn, transcript: transcript ?? self.transcript,
                     screenshots: screenshots ?? self.screenshots, axSummary: axSummary, activeTab: activeTab,
                     history: history, systemPrompt: systemPrompt ?? self.systemPrompt, deep: deep ?? self.deep,
                     firstTextBudget: firstTextBudget ?? self.firstTextBudget,
                     carriesDrawImage: carriesDrawImage ?? self.carriesDrawImage,
                     screenReason: screenReason ?? self.screenReason,
                     maxTokens: maxTokens ?? self.maxTokens,
                     carriesScreenContent: carriesScreenContent, isolated: isolated)
    }
}

public struct Usage: Equatable, Sendable {
    public let inputTokens: Int?
    public let outputTokens: Int?

    public init(inputTokens: Int? = nil, outputTokens: Int? = nil) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
    }
}

public enum BrainEvent: Equatable, Sendable {
    case textDelta(String)
    /// A complete sentence, sent to TTS right away.
    case sentence(String)
    case tag(ZeusTag)
    /// Tool use in progress, e.g. "reading github.com".
    case progress(String)
    case done(Usage?)
}

public protocol BrainProvider: Sendable {
    var id: ProviderID { get }
    var capabilities: ProviderCapabilities { get }
    func healthCheck() async -> ProviderHealth
    func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error>
    func cancel(turn: UUID) async
}
