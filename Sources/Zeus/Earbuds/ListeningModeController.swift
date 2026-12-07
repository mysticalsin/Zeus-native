import CoreAudio
import Foundation
import Observation
import ZeusCore

/// Core Audio listening-mode controller for Bluetooth earbuds on the Music page.
/// Runs all Core Audio property probes and writes off the main actor, subscribes to default-output
/// changes only while the earbuds panel is open, and never logs device names or addresses.
@MainActor @Observable
final class ListeningModeController: EarbudsSwitchReceiving {
    static let shared = ListeningModeController()

    private(set) var status: ListeningModeStatus = .hidden
    private(set) var lastOutcome: ModeOutcome?

    @ObservationIgnored private var machine: ListeningModeMachine.State
    @ObservationIgnored private var outputWatchToken: DefaultOutputWatch.Token?
    @ObservationIgnored private var modeListener: DeviceModeListener?
    @ObservationIgnored private var readBackTask: Task<Void, Never>?
    @ObservationIgnored private var deviceGeneration = 0

    init() {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        machine = ListeningModeMachine.State(
            route: .off,
            releaseMajor: os.majorVersion,
            releaseMinor: os.minorVersion
        )
    }

    func switchChanged(on: Bool) {
        send(.switched(on: on))
    }

    func ownerPressedAllow() {
        // Core Audio listening mode needs no Bluetooth prompt.
    }

    func panelOpened() {
        send(.panelOpened)
    }

    func panelClosed() {
        send(.panelClosed)
    }

    /// Invoked only from the Music page earbuds panel button.
    func choose(_ mode: ListeningMode) {
        send(.chosen(mode))
    }

    private func send(_ event: ListeningModeMachine.Event) {
        let (next, effects) = ListeningModeMachine.reduce(machine, event)
        machine = next
        status = ListeningModeMachine.status(next)
        for effect in effects {
            run(effect)
        }
    }

    private func run(_ effect: ListeningModeMachine.Effect) {
        switch effect {
        case .watchOutput:
            guard outputWatchToken == nil else { return }
            outputWatchToken = DefaultOutputWatch.shared.subscribe { [weak self] in
                Task { @MainActor [weak self] in
                    self?.send(.outputChanged)
                }
            }
        case .unwatchOutput:
            if let token = outputWatchToken {
                DefaultOutputWatch.shared.unsubscribe(token)
                outputWatchToken = nil
            }
        case .probe(let token):
            deviceGeneration += 1
            let generation = deviceGeneration
            Task.detached(priority: .utility) { [weak self] in
                let probe = Self.probeDefaultOutput(generation: generation)
                await MainActor.run { [weak self] in
                    self?.send(.probed(token: token, probe: probe))
                }
            }
        case .listen(let key):
            stopListening()
            let listener = DeviceModeListener(deviceID: AudioObjectID(key.objectID))
            if listener.install({ [weak self] raw in
                Task { @MainActor [weak self] in
                    self?.send(.externalChange(key: key, raw: raw))
                }
            }) {
                modeListener = listener
            }
        case .stopListening:
            stopListening()
        case .write(let key, let code, let token):
            Task.detached(priority: .utility) { [weak self] in
                let ok = Self.writeMode(code, to: AudioObjectID(key.objectID))
                await MainActor.run { [weak self] in
                    self?.send(.writeFinished(token: token, ok: ok))
                }
            }
        case .scheduleReadBack(let key, let token, let after):
            readBackTask?.cancel()
            readBackTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(after))
                guard !Task.isCancelled else { return }
                let raw = await Task.detached(priority: .utility) {
                    Self.readCurrentMode(of: AudioObjectID(key.objectID))
                }.value
                guard !Task.isCancelled else { return }
                self?.send(.readBack(token: token, raw: raw))
            }
        case .announce(let outcome):
            lastOutcome = outcome
        }
    }

    private func stopListening() {
        readBackTask?.cancel()
        readBackTask = nil
        modeListener?.remove()
        modeListener = nil
    }

    private nonisolated static func probeDefaultOutput(generation: Int) -> ModeProbe? {
        guard let deviceID = DefaultOutput.current() else { return nil }
        let uid = stringProperty(deviceID, kAudioDevicePropertyDeviceUID) ?? ""
        let rawName = stringProperty(deviceID, kAudioObjectPropertyName) ?? ""
        let name = OutputName.clean(rawName) ?? "Earbuds"
        let transport = uint32Property(deviceID, kAudioDevicePropertyTransportType)
        let key = ModeKey(objectID: UInt32(deviceID), generation: generation)
        let readResult = ListeningModeDevice.read(makeReadGate(for: deviceID))
        switch readResult {
        case .values(let mode, let mask):
            return ModeProbe(
                key: key,
                uid: uid,
                name: name,
                transportCode: transport,
                hasProperty: true,
                byteSize: ListeningModeDevice.byteCount,
                rawMode: mode,
                rawMask: mask
            )
        case .unbound:
            return ModeProbe(
                key: key,
                uid: uid,
                name: name,
                transportCode: transport,
                hasProperty: false,
                byteSize: 0,
                rawMode: nil,
                rawMask: nil
            )
        }
    }

    private nonisolated static func readCurrentMode(of deviceID: AudioObjectID) -> UInt32? {
        switch ListeningModeDevice.read(makeReadGate(for: deviceID)) {
        case .values(let mode, _): return mode
        case .unbound: return nil
        }
    }

    private nonisolated static func writeMode(_ code: UInt32, to deviceID: AudioObjectID) -> Bool {
        let gate = ListeningModeDevice.WriteGate(
            isDefault: { DefaultOutput.current() == deviceID },
            transportBluetooth: {
                let transport = uint32Property(deviceID, kAudioDevicePropertyTransportType)
                return transport == kAudioDeviceTransportTypeBluetooth
                    || transport == kAudioDeviceTransportTypeBluetoothLE
            },
            hasProperty: { addr in
                var address = caAddress(addr)
                return AudioObjectHasProperty(deviceID, &address)
            },
            dataSize: { addr in
                var address = caAddress(addr)
                var size: UInt32 = 0
                let status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size)
                return ListeningModeDevice.SizeAnswer(status: status, bytes: Int(size))
            },
            isSettable: { addr in
                var address = caAddress(addr)
                var settable: DarwinBoolean = false
                let status = AudioObjectIsPropertySettable(deviceID, &address, &settable)
                return ListeningModeDevice.FlagAnswer(status: status, settable: settable.boolValue)
            },
            writeBytes: { addr, bytes in
                var address = caAddress(addr)
                var buffer = bytes
                let count = UInt32(buffer.count)
                return buffer.withUnsafeMutableBytes { raw in
                    guard let base = raw.baseAddress else { return OSStatus(-1) }
                    return AudioObjectSetPropertyData(deviceID, &address, 0, nil, count, base)
                }
            }
        )
        switch ListeningModeDevice.write(code, gate: gate) {
        case .wrote(let ok): return ok
        case .notWritten: return false
        }
    }

    private nonisolated static func makeReadGate(for deviceID: AudioObjectID) -> ListeningModeDevice.ReadGate {
        ListeningModeDevice.ReadGate(
            hasProperty: { addr in
                var address = caAddress(addr)
                return AudioObjectHasProperty(deviceID, &address)
            },
            dataSize: { addr in
                var address = caAddress(addr)
                var size: UInt32 = 0
                let status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size)
                return ListeningModeDevice.SizeAnswer(status: status, bytes: Int(size))
            },
            readBytes: { addr in
                var address = caAddress(addr)
                var bytes = [UInt8](repeating: 0, count: ListeningModeDevice.byteCount)
                var size = UInt32(bytes.count)
                let status: OSStatus = bytes.withUnsafeMutableBytes { raw in
                    guard let base = raw.baseAddress else { return OSStatus(-1) }
                    return AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, base)
                }
                return ListeningModeDevice.BytesAnswer(status: status, bytes: Array(bytes.prefix(Int(size))))
            }
        )
    }

    private nonisolated static func caAddress(_ addr: ListeningModeDevice.Address) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: addr.selector, mScope: addr.scope, mElement: addr.element)
    }

    private nonisolated static func stringProperty(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private nonisolated static func uint32Property(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }
}

private final class DeviceModeListener: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.zeus.earbuds.mode")
    private let deviceID: AudioObjectID
    private var block: AudioObjectPropertyListenerBlock?

    init(deviceID: AudioObjectID) {
        self.deviceID = deviceID
    }

    func install(_ onChange: @escaping @Sendable (UInt32) -> Void) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: ListeningModeDevice.modeSelector,
            mScope: ListeningModeDevice.scopeGlobal,
            mElement: ListeningModeDevice.elementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        let devID = deviceID
        let listener: AudioObjectPropertyListenerBlock = { _, _ in
            var prop = AudioObjectPropertyAddress(
                mSelector: ListeningModeDevice.modeSelector,
                mScope: ListeningModeDevice.scopeGlobal,
                mElement: ListeningModeDevice.elementMain
            )
            var bytes = [UInt8](repeating: 0, count: ListeningModeDevice.byteCount)
            var size = UInt32(bytes.count)
            let status: OSStatus = bytes.withUnsafeMutableBytes { raw in
                guard let base = raw.baseAddress else { return OSStatus(-1) }
                return AudioObjectGetPropertyData(devID, &prop, 0, nil, &size, base)
            }
            guard status == noErr, let value = ListeningModeDevice.integer(from: Array(bytes.prefix(Int(size)))) else { return }
            onChange(value)
        }
        guard AudioObjectAddPropertyListenerBlock(deviceID, &address, queue, listener) == noErr else { return false }
        block = listener
        return true
    }

    func remove() {
        guard let block else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: ListeningModeDevice.modeSelector,
            mScope: ListeningModeDevice.scopeGlobal,
            mElement: ListeningModeDevice.elementMain
        )
        AudioObjectRemovePropertyListenerBlock(deviceID, &address, queue, block)
        self.block = nil
    }
}
