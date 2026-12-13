import AppKit
import Foundation
import Observation
import ZeusCore

/// Opt-in macOS Focus status reader for the notch, strictly gated on `lights.focus`.
/// Reads the local Focus store off-main without prompting for Full Disk Access; fails closed
/// when access is denied or the store is absent.
@MainActor @Observable
final class SystemFocusNotchController {
    static let shared = SystemFocusNotchController()
    static let settingID = "lights.focus"

    private(set) var surface: SystemFocusDisplay.Surface = SystemFocusDisplay.surface(for: SystemFocusMachine.State())
    @ObservationIgnored weak var topBar: TopBarModel?

    @ObservationIgnored private var machine = SystemFocusMachine.State()
    @ObservationIgnored private var lastReaderStamps: SystemFocusStoreReader.Stamps?
    @ObservationIgnored private var readTask: Task<Void, Never>?
    @ObservationIgnored private var statTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var appActiveObserver: NSObjectProtocol?

    private init() {}

    func launch(topBar: TopBarModel) {
        self.topBar = topBar
        let enabled = SettingsStore.shared.bool(Self.settingID)
        send(.launched(enabled: enabled, detailsHidden: MeetingState.hideDetails))
        installLifecycleObservers()
    }

    func settingChanged(_ on: Bool) {
        if !on { lastReaderStamps = nil }
        send(.settingChanged(on))
    }

    func refreshDetailsHidden() {
        send(.detailsHidden(MeetingState.hideDetails))
    }

    func rowAppeared() {
        send(.rowAppeared)
    }

    func stop() {
        readTask?.cancel()
        readTask = nil
        statTask?.cancel()
        statTask = nil
        let ws = NSWorkspace.shared.notificationCenter
        for observer in observers { ws.removeObserver(observer) }
        observers.removeAll()
        if let appActiveObserver {
            NotificationCenter.default.removeObserver(appActiveObserver)
            self.appActiveObserver = nil
        }
        machine = SystemFocusMachine.State()
        lastReaderStamps = nil
        surface = SystemFocusDisplay.surface(for: machine)
        topBar?.systemFocusShown = .none
    }

    private func installLifecycleObservers() {
        guard observers.isEmpty else { return }
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.send(.didWake) }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.send(.sessionBecameActive) }
        })
        if appActiveObserver == nil {
            appActiveObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.send(.appBecameActive) }
            }
        }
    }

    private func send(_ event: SystemFocusMachine.Event) {
        let (next, effects) = SystemFocusMachine.reduce(machine, event)
        machine = next
        let nextSurface = SystemFocusDisplay.surface(for: next)
        surface = nextSurface
        switch nextSurface.shown {
        case .none:
            topBar?.systemFocusShown = .none
        case .on(let label, let symbol):
            topBar?.systemFocusShown = .on(label: label, symbol: symbol)
        }
        for effect in effects {
            run(effect)
        }
    }

    private func run(_ effect: SystemFocusMachine.Effect) {
        switch effect {
        case .read(let generation, let after, let expectedStamps):
            readTask?.cancel()
            let previousStamps = expectedStamps == nil ? nil : lastReaderStamps
            readTask = Task { [weak self] in
                if after > 0 {
                    try? await Task.sleep(for: .seconds(after))
                }
                guard !Task.isCancelled else { return }
                let outcome = await Task.detached(priority: .utility) {
                    Self.readStore(ifChangedFrom: previousStamps)
                }.value
                guard !Task.isCancelled else { return }
                self?.lastReaderStamps = outcome.readerStamps
                self?.send(.readFinished(
                    generation: generation,
                    result: outcome.result,
                    stamps: outcome.machineStamps,
                    now: ProcessInfo.processInfo.systemUptime
                ))
            }
        case .cancelRead:
            readTask?.cancel()
            readTask = nil
        case .startWatch:
            // Use the pure machine's stat fallback polling so we never hold open TCC-protected directory fds.
            send(.watchFailed)
        case .stopWatch:
            statTask?.cancel()
            statTask = nil
        case .scheduleStat(let after):
            statTask?.cancel()
            statTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(after))
                guard !Task.isCancelled else { return }
                self?.send(.statTick)
            }
        case .cancelStat:
            statTask?.cancel()
            statTask = nil
        case .cue(let cue):
            if cue.on {
                let text = cue.label == SystemFocusDisplay.onLabel ? cue.label : "Focus: \(cue.label)"
                topBar?.show(.hint(text))
            } else {
                topBar?.show(.hint("Focus off"))
            }
        case .withdrawCue:
            break
        case .openPane:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private nonisolated static func readStore(
        ifChangedFrom previous: SystemFocusStoreReader.Stamps?
    ) -> (result: SystemFocusMachine.Read, machineStamps: SystemFocusMachine.Stamps?, readerStamps: SystemFocusStoreReader.Stamps?) {
        guard let folder = SystemFocusStoreReader.liveFolder() else {
            return (.missing, nil, nil)
        }
        switch SystemFocusStoreReader.read(folder: folder, ifChangedFrom: previous) {
        case .unchanged(let stamps):
            return (.unchanged, convert(stamps), stamps)
        case .folder(let fault):
            return (convert(fault), nil, nil)
        case .opened(let assertionsBody, let configBody, let stamps):
            let convertedStamps = convert(stamps)
            switch assertionsBody {
            case .denied:
                return (.denied, nil, nil)
            case .missing:
                return (.ok(.off), convertedStamps, stamps)
            case .tooLarge:
                return (.unreadable(.tooLarge), nil, nil)
            case .notAFile:
                return (.unreadable(.notAFile), nil, nil)
            case .other:
                return (.unreadable(.other), nil, nil)
            case .bytes(let assertionData):
                let configData: Data?
                if case .bytes(let data) = configBody { configData = data } else { configData = nil }
                let parsed = SystemFocusStore.parse(assertions: assertionData, configurations: configData)
                let converted = convert(parsed)
                if case .ok = converted {
                    return (converted, convertedStamps, stamps)
                }
                return (converted, nil, nil)
            }
        }
    }

    private nonisolated static func convert(_ fault: SystemFocusStoreReader.FolderFault) -> SystemFocusMachine.Read {
        switch fault {
        case .denied: .denied
        case .missing: .missing
        case .notAFile: .unreadable(.notAFile)
        case .other: .unreadable(.other)
        }
    }

    private nonisolated static func convert(_ parsed: SystemFocusStore.Read) -> SystemFocusMachine.Read {
        switch parsed {
        case .unchanged: return .unchanged
        case .denied: return .denied
        case .missing: return .missing
        case .unreadable(let reason):
            switch reason {
            case .malformed: return .unreadable(.malformed)
            case .tooLarge: return .unreadable(.tooLarge)
            case .notAFile: return .unreadable(.notAFile)
            case .refused: return .unreadable(.refused)
            case .other: return .unreadable(.other)
            }
        case .ok(let reading):
            switch reading {
            case .unknown: return .ok(.unknown)
            case .off: return .ok(.off)
            case .on(let mode):
                return .ok(.on(SystemFocusMachine.Focus(id: mode.id, name: mode.name, symbol: mode.symbol)))
            }
        }
    }

    private nonisolated static func convert(_ stamps: SystemFocusStoreReader.Stamps) -> SystemFocusMachine.Stamps {
        SystemFocusMachine.Stamps(
            assertions: stamps.assertions.map {
                SystemFocusMachine.Stamp(inode: $0.inode, size: $0.size, seconds: $0.seconds, nanoseconds: Int32(clamping: $0.nanoseconds))
            },
            configurations: stamps.configurations.map {
                SystemFocusMachine.Stamp(inode: $0.inode, size: $0.size, seconds: $0.seconds, nanoseconds: Int32(clamping: $0.nanoseconds))
            }
        )
    }
}
