import AppKit
import ZeusCore

/// Carries out `zeus://` links (see `ZeusDeepLink`).
@MainActor
enum DeepLinks {
    static func handle(_ urls: [URL]) {
        for url in urls {
            if let question = showQuestion(url) {
                openShow(question)
                continue
            }
            guard let link = ZeusDeepLink.parse(url) else { continue }
            perform(link)
        }
    }

    /// Any web page can open a `zeus://` link, so a show from a link is asked for first. Tests replace this.
    static var confirmShow: (String) -> Bool = { question in
        let alert = NSAlert()
        alert.messageText = "Show this?"
        alert.informativeText = "A link asked Zeus to explain: \u{201C}\(question)\u{201D}. It may use your signed-in AI."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Show")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }

    /// `zeus://show?q=...`, with the question cleaned of control characters and bounded.
    private static func showQuestion(_ url: URL) -> String? {
        guard url.scheme?.lowercased() == ZeusDeepLink.scheme,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.host?.lowercased() == "show",
              let raw = parts.queryItems?.first(where: { $0.name == "q" })?.value else { return nil }
        let text = String(raw.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : Character($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || text.count > 300 ? nil : text
    }

    private static func openShow(_ question: String) {
        guard !CLIAccess.turnRestricted, confirmShow(question) else { return }
        Task { _ = await ShowDirector.shared.open(question) }
    }

    /// Wired by the app: whether dictation is recording right now.
    static var isDictating: () -> Bool = { false }
    /// Wired by the app: opens the Dictation tab with a notice, so capture starts only from an in-app press.
    /// Unset means a link cannot start capture at all.
    static var requestDictationStart: (() -> Void)?
    /// Wired by the app: opens the Settings window on a page (`GSSection` raw value, any case) or the last one.
    static var openSettings: ((String?) -> Void)?

    static func perform(_ link: ZeusDeepLink) {
        let dictation = DictationHub.shared.controller
        switch link {
        // An external link must never start the microphone itself; it only brings Zeus forward.
        case .dictationStart: if !isDictating() { requestDictationStart?() }
        case .dictationStop: dictation?.finish()
        case .dictationToggle:
            if isDictating() { dictation?.toggle() } else { requestDictationStart?() }
        case .dictationCancel: dictation?.cancel()
        case .dictationMode(let key): dictation?.selectMode(key)
        case .chatNew:
            ChatModel.shared.newChat()
            ChatModel.shared.openWindow()
        case .prompter:
            PrompterHub.shared.toggle()
        case .settings(let section):
            openSettings?(section)
        case .stickyNew(let text):
            StickiesController.shared.new(text: text ?? "")
        case .chatOpen(let prefill):
            if let prefill { ChatModel.shared.draft = prefill }
            ChatModel.shared.openWindow()
        }
    }
}
