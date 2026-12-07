import CoreAudio
import Foundation
import Observation
import ZeusCore

/// Non-blocking inline audio output picker controller for the Music page.
/// Drives `OutputList` off the main thread via `OutputDevices` and `DefaultOutputWatch`.
@MainActor @Observable
final class OutputListController: OutputListControlling {
    static let shared = OutputListController()

    private(set) var state: OutputList.State = .closed(run: 0)
    @ObservationIgnored weak var topBar: TopBarModel?
    @ObservationIgnored private var watchToken: DefaultOutputWatch.Token?
    @ObservationIgnored private var readBackTasks: [UInt64: Task<Void, Never>] = [:]
    @ObservationIgnored private var expiryTasks: [UInt64: Task<Void, Never>] = [:]

    var isOpen: Bool {
        if case .open = state { return true }
        return false
    }

    var rows: [OutputRow] {
        OutputList.rows(state)
    }

    var failureSentence: String? {
        guard case .open(let open) = state, let failure = open.failure else { return nil }
        return OutputListText.sentence(for: failure)
    }

    func toggle() {
        send(.toggled)
    }

    func close() {
        send(.closed)
    }

    func pick(uid: String) {
        send(.picked(uid))
    }

    private func send(_ event: OutputList.Event) {
        let (next, effects) = OutputList.reduce(state, event)
        state = next
        for effect in effects {
            run(effect)
        }
    }

    private func run(_ effect: OutputList.Effect) {
        switch effect {
        case .startListening:
            guard watchToken == nil else { return }
            watchToken = DefaultOutputWatch.shared.subscribe { [weak self] in
                Task { @MainActor [weak self] in
                    self?.send(.devicesChanged)
                }
            }
        case .stopListening:
            if let token = watchToken {
                DefaultOutputWatch.shared.unsubscribe(token)
                watchToken = nil
            }
        case .readDevices(let token):
            let locale = Locale.current
            Task.detached(priority: .utility) { [weak self] in
                let snapshot = OutputDevices.factsSnapshot()
                let built = OutputRouteRules.routes(
                    from: snapshot.facts,
                    defaultObjectID: snapshot.defaultObjectID,
                    locale: locale
                )
                let routes = built.map { route in
                    OutputList.Route(
                        uid: route.uid,
                        objectID: route.objectID,
                        name: route.name,
                        symbol: route.symbol,
                        isCurrent: route.isCurrent
                    )
                }
                await MainActor.run { [weak self] in
                    self?.send(.facts(token: token, routes: routes))
                }
            }
        case .write(let token, let uid):
            Task.detached(priority: .utility) { [weak self] in
                let snapshot = OutputDevices.factsSnapshot()
                let status: Int32?
                if let target = snapshot.facts.first(where: { $0.uid == uid }) {
                    status = OutputDevices.setDefaultStatus(AudioDeviceID(target.objectID))
                } else {
                    status = nil
                }
                await MainActor.run { [weak self] in
                    self?.send(.writeFinished(token: token, status: status))
                }
            }
        case .readBackAfter(let token, let seconds):
            readBackTasks[token]?.cancel()
            readBackTasks[token] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                let read = await Task.detached(priority: .utility) {
                    OutputDevices.currentDefaultIdentity()
                }.value
                guard !Task.isCancelled else { return }
                self?.readBackTasks[token] = nil
                self?.send(.readBack(token: token, uid: read.uid, name: read.name))
            }
        case .expireAfter(let token, let seconds):
            expiryTasks[token]?.cancel()
            expiryTasks[token] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                self?.expiryTasks[token] = nil
                self?.send(.expired(token))
            }
        case .announce:
            break
        case .cue(let message):
            if !message.isEmpty {
                topBar?.show(.hint(message))
            }
        }
    }
}
