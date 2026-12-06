import Foundation
import ZeusCore

/// Puts an earbud connect, disconnect, or battery level update on the closed notch and says the sentence.
/// The TopBar offer asks Canopy. A refusal leaves the notch unchanged.
/// A blank device id is dropped before the top bar or the notch changes.
/// A levels update publishes its charge only when Canopy shows it.
/// The decision says why a blank id or a levels update was dropped. The device name is not in that reason.
@MainActor
final class EarbudsNotchPresenter {
    weak var topBar: TopBarModel?
    var say: (String) -> Void = { _ in }
    var hideDetails: () -> Bool = { false }
    private var canopy = CanopyNotchOffer()

    func updateStatus(_ facts: EarbudsCueFacts?) {
        topBar?.updateEarbuds(facts, hideDetails: hideDetails())
    }

    func present(_ facts: EarbudsCueFacts, id: String, speak: Bool, kind: EarbudsCueShow.Kind? = nil) {
        let resolvedKind: EarbudsCueShow.Kind = kind ?? (facts.connected ? .connected : .disconnected)
        // The same trim as the cue policy. A zero-width space stays, so it is still an id.
        // A blank id is dropped here, before the top bar or the notch. Canopy's offer says Blank for that id.
        guard !EarbudsCuePolicyBox.trimmedID(id).isEmpty else { return }

        let hidden = hideDetails()
        let line = EarbudsNotchCue.make(facts, hideDetails: hidden)
        let notchCue = NotchCue.earbuds(facts, hideDetails: hidden)
        let request = EarbudsCueShow(id: id, name: facts.name, kind: resolvedKind)
        if resolvedKind != .levels {
            topBar?.updateEarbuds(facts.connected ? facts : nil, hideDetails: hidden)
        }
        guard let topBar else { return }
        if resolvedKind == .levels {
            let decision = canopy.offer(request, visible: occupant(topBar.cue))
            guard decision.shown else { return }
            topBar.updateEarbuds(facts.connected ? facts : nil, hideDetails: hidden)
            guard topBar.canShowOnNotch(notchCue) else { return }
            topBar.show(notchCue)
            return
        }
        guard topBar.canShowOnNotch(notchCue) else { return }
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
