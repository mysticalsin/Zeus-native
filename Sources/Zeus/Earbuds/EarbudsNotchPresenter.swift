import Foundation
import ZeusCore

/// Puts an earbud connect or disconnect on the closed notch and says the sentence.
/// The TopBar offer asks Canopy. A refusal leaves the notch unchanged. A blank device id is dropped.
@MainActor
final class EarbudsNotchPresenter {
    weak var topBar: TopBarModel?
    var say: (String) -> Void = { _ in }
    var hideDetails: () -> Bool = { false }
    private var canopy = CanopyNotchOffer()

    func present(_ facts: EarbudsCueFacts, id: String, speak: Bool) {
        let line = EarbudsNotchCue.make(facts, hideDetails: hideDetails())
        let notchCue = NotchCue.earbuds(text: line.text, connected: line.connected)
        guard let topBar, topBar.canShowOnNotch(notchCue) else { return }
        let kind: EarbudsCueShow.Kind = facts.connected ? .connected : .disconnected
        let request = EarbudsCueShow(id: id, name: facts.name, kind: kind)
        let decision = canopy.offer(request, visible: occupant(topBar.cue))
        guard decision.shown else { return }
        topBar.show(notchCue)
        if speak, !line.spoken.isEmpty { say(line.spoken) }
    }

    private func occupant(_ cue: NotchCue?) -> EarbudsCueOccupant {
        switch cue {
        case nil: return .none
        case .hint: return .protected(.hint)
        case .usageAlert: return .protected(.usage)
        case .focusFinished: return .protected(.focus)
        case .keepAwake: return .protected(.keepAwake)
        case .dictation: return .protected(.dictation)
        case .volume: return .protected(.volume)
        case .brightness: return .protected(.brightness)
        case .keyboardBacklight: return .protected(.keyboardLight)
        case .permission: return .protected(.permission)
        case .earbuds: return .earbuds(id: "shown", name: "", connected: true)
        default: return .other
        }
    }
}
