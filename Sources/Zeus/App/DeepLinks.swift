import AppKit
import ZeusCore

/// Carries out `zeus://` links (see `ZeusDeepLink`).
@MainActor
enum DeepLinks {
    static func handle(_ urls: [URL]) {
        for url in urls {
            guard let link = ZeusDeepLink.parse(url) else { continue }
            perform(link)
        }
    }

    /// Wired by the app: whether dictation is recording right now.
    static var isDictating: () -> Bool = { false }
    /// Wired by the app: opens the Dictation tab with a notice, so capture starts only from an in-app press.
    /// Unset means a link cannot start capture at all.
    static var requestDictationStart: (() -> Void)?
    /// Wired by the app: opens the Settings window on a page (`GSSection` raw value, any case) or the last one.
    static var openSettings: ((String?) -> Void)?

    private static var recentNotes: [Date] = []
    /// Lessons started by a link; each one costs a model call.
    static var recentLessons: [Date] = []

    /// `zeus://lesson?topic=`: its own path, not chat. Chat decides from the topic text whether to capture the
    /// screen and the active tab, and a link must never do that. No screenshot, tab, context, microphone or speech.
    static var lessonTopicHandler: @MainActor (String) -> Void = { topic in
        Task { @MainActor in
            let candidates = RouterSettings.shared.brainEngineCandidates(
                task: RouterTask.classify(topic),
                hasAnthropicKey: AnthropicAPIProvider.hasKey,
                claude: ChatModel.shared.brain,
                preferAppClaude: true
            )
            _ = await VisualizePresenter.shared.presentLessonFromLink(topic: topic, candidates: candidates)
        }
    }

    static func perform(_ link: ZeusDeepLink) {
        guard DeepLinkGuard.allows(link, dictating: isDictating()) else { return }
        let dictation = DictationHub.shared.controller
        switch link {
        // An external link must never start the microphone itself; it only brings Zeus forward.
        case .dictationStart: if !isDictating() { requestDictationStart?() }
        case .dictationStop, .dictationCancel: break // refused above: a recording is the person's to end
        case .dictationToggle: requestDictationStart?()
        case .dictationMode(let key): dictation?.selectMode(key)
        case .chatNew:
            // A new chat clears the box, so a half-written message stays where it is.
            if ChatModel.shared.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { ChatModel.shared.newChat() }
            ChatModel.shared.openWindow()
        case .prompter:
            PrompterHub.shared.toggle()
        case .settings(let section):
            openSettings?(section)
        case .stickyNew(let text):
            let now = Date()
            recentNotes = recentNotes.filter { now.timeIntervalSince($0) < DeepLinkGuard.noteWindow }
            guard DeepLinkGuard.allowsNote(recent: recentNotes, now: now) else { return }
            recentNotes.append(now)
            StickiesController.shared.new(text: text ?? "")
        case .lesson(let topic, let sample):
            // Silent on purpose: an external link never makes Zeus speak or listen.
            if let sample {
                _ = VisualizePresenter.shared.presentSample(slug: sample, speaker: nil)
            } else if let topic {
                let now = Date()
                recentLessons = recentLessons.filter { now.timeIntervalSince($0) < DeepLinkGuard.lessonWindow }
                guard DeepLinkGuard.allowsLesson(recent: recentLessons, now: now) else { return }
                recentLessons.append(now)
                lessonTopicHandler(topic)
            }
        case .chatOpen(let prefill):
            if let prefill { ChatModel.shared.draft = DeepLinkGuard.draft(prefill: prefill, existing: ChatModel.shared.draft) }
            ChatModel.shared.openWindow()
        }
    }
}
