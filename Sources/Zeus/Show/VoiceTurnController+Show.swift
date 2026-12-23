import Foundation
import ZeusCore

/// How a voice or typed turn reaches the Show Director.
extension VoiceTurnController {
    /// Outer nil: not a show, carry on as before. Inner nil: the show could not be drawn properly, so
    /// answer in plain words with the ordinary brain. A restricted command-line turn never starts one.
    func runShowTurn(_ transcript: String, speak: Bool, pagesOnly: Bool = false) async -> TurnResult?? {
        guard !CLIAccess.turnRestricted else { return nil }
        let director = ShowDirector.shared
        guard let intent = ShowIntentClassifier.classify(transcript, active: director.isActive ? .board : nil) else {
            return nil
        }
        let french = intent.language.lowercased().hasPrefix("fr")
        if intent.stage == .page {
            VoiceLog.log("route", "show page not ready")
            let note = french ? "La création de pages n'est pas encore prête."
                : "Building pages is not ready yet."
            return .some(showReply(note, transcript: transcript, speak: speak))
        }
        guard !pagesOnly else { return nil }
        if intent.verb == .control {
            guard let control = intent.control else { return nil }
            return .some(steerShow(control, director: director, french: french, transcript: transcript, speak: speak))
        }
        // The hologram is still the old stage, and only one visual answer is up at a time.
        guard intent.stage == .board else {
            director.close()
            return nil
        }
        VoiceLog.log("route", "show")
        var ask = intent
        if intent.verb == .refine, let previous = director.intent {
            ask.topic = String((previous.topic + ". " + intent.topic).prefix(ShowLimits.topic))
        }
        clearDrawingForNewTurn()
        VisualizePresenter.shared.stop(hide: true)
        buddy.idle()
        buddy.hideCaptionNow()
        let engines = engineCandidatesOverride.map { ShowDirector.engines($0()) }
            ?? ShowDirector.signedInEngines(claude: brain)
        let outcome = await director.run(ask, turn: UUID(), speaker: speaker, speak: speak, engines: engines)
        switch outcome {
        case .played:
            remember(transcript, director.title)
            return .some(TurnResult(spoken: director.title, actions: ["show.board"]))
        case .spokenOnly:
            return .some(nil)
        case .failed(let reason):
            return .some(showReply(reason, transcript: transcript, speak: speak))
        case .cancelled:
            return .some(TurnResult(cancelled: true))
        }
    }

    private func steerShow(_ control: ShowControl, director: ShowDirector, french: Bool,
                           transcript: String, speak: Bool) -> TurnResult {
        buddy.idle()
        buddy.hideCaptionNow()
        switch control {
        case .pause: director.phase == .finished ? director.close() : director.pause()
        case .resume: director.resume()
        case .replay: director.replay()
        case .next: director.next()
        case .back: director.back()
        case .close: director.close()
        case .slower, .faster:
            return showReply(french ? "Je ne peux pas encore changer la vitesse." : "I can't change the speed yet.",
                             transcript: transcript, speak: speak)
        case .save:
            return showReply(french ? "Utilisez le bouton Enregistrer sur la feuille." : "Use the save button on the sheet.",
                             transcript: transcript, speak: speak)
        }
        return TurnResult(spoken: "")
    }

    private func showReply(_ note: String, transcript: String, speak: Bool) -> TurnResult {
        buddy.idle()
        if speak {
            say(note)
        } else {
            buddy.showCaption(note)
            buddy.hideCaption()
        }
        remember(transcript, note)
        return TurnResult(spoken: note)
    }
}
