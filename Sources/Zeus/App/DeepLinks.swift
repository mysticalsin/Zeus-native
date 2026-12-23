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
        case .chatOpen(let prefill):
            if let prefill { ChatModel.shared.draft = DeepLinkGuard.draft(prefill: prefill, existing: ChatModel.shared.draft) }
            ChatModel.shared.openWindow()
        }
    }
}
