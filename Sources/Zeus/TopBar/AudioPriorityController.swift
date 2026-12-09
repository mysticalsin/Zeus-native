import CoreAudio
import Foundation
import Observation
import ZeusCore

/// Opt-in automatic audio output & input priority switcher.
///
/// Watches `kAudioHardwarePropertyDevices` via a Core Audio listener block (only installed while
/// `audio.priorityEnabled` is true) and automatically switches default output and input to the
/// highest-priority connected device. Launches off; zero Core Audio listeners exist while off.
@MainActor
@Observable
final class AudioPriorityController {
    static let shared = AudioPriorityController()

    private(set) var connectedOutputs: [AudioPriorityPolicy.Device] = []
    private(set) var connectedInputs: [AudioPriorityPolicy.Device] = []
    private(set) var outputOrder: [String] = []
    private(set) var inputOrder: [String] = []
    private(set) var lastSwitchNote: String?

    @ObservationIgnored private var listenerBlock: AudioObjectPropertyListenerBlock?
    @ObservationIgnored private var debounceTask: Task<Void, Never>?

    var enabled: Bool {
        SettingsStore.shared.bool(AudioPriorityPolicy.enabledSettingID)
    }

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop()
            return
        }
        reloadSavedOrders()
        refreshConnectedDevices()
        if enabled {
            installDeviceListenerIfNeeded()
            applyPriorityNow()
        } else {
            removeDeviceListener()
        }
    }

    func stop() {
        debounceTask?.cancel()
        debounceTask = nil
        removeDeviceListener()
    }

    func reloadSavedOrders() {
        let store = SettingsStore.shared
        outputOrder = AudioPriorityPolicy.parseOrder(store.string(AudioPriorityPolicy.outputPrioritySettingID))
        inputOrder = AudioPriorityPolicy.parseOrder(store.string(AudioPriorityPolicy.inputPrioritySettingID))
    }

    func refreshConnectedDevices() {
        guard !TopBarStyle.isSnapshot else { return }
        let outSnap = OutputDevices.factsSnapshot()
        let outputs: [AudioPriorityPolicy.Device] = outSnap.facts.compactMap { fact in
            guard (fact.outputChannels ?? 0) > 0,
                  fact.canBeDefault != false,
                  fact.isHidden != true,
                  fact.isAlive != false,
                  !fact.uid.isEmpty else { return nil }
            let cleanName = OutputName.clean(fact.name) ?? fact.name
            return AudioPriorityPolicy.Device(
                uid: fact.uid,
                name: cleanName.isEmpty ? fact.uid : cleanName,
                objectID: fact.objectID
            )
        }
        connectedOutputs = outputs

        let port = SoundDeskMacPort()
        let inputs: [AudioPriorityPolicy.Device] = port.inputDevices().map {
            AudioPriorityPolicy.Device(uid: $0.uid, name: $0.name)
        }
        connectedInputs = inputs
    }

    func moveOutput(index: Int, delta: Int) {
        let current = AudioPriorityPolicy.mergedOrder(saved: outputOrder, connected: connectedOutputs)
        let next = AudioPriorityPolicy.moveEntry(in: current, from: index, delta: delta)
        outputOrder = next
        SettingsStore.shared.set(AudioPriorityPolicy.outputPrioritySettingID, AudioPriorityPolicy.serializeOrder(next))
        if enabled { applyPriorityNow() }
    }

    func moveInput(index: Int, delta: Int) {
        let current = AudioPriorityPolicy.mergedOrder(saved: inputOrder, connected: connectedInputs)
        let next = AudioPriorityPolicy.moveEntry(in: current, from: index, delta: delta)
        inputOrder = next
        SettingsStore.shared.set(AudioPriorityPolicy.inputPrioritySettingID, AudioPriorityPolicy.serializeOrder(next))
        if enabled { applyPriorityNow() }
    }

    func applyPriorityNow() {
        guard enabled, !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        reloadSavedOrders()
        refreshConnectedDevices()

        if !outputOrder.isEmpty {
            let currentOutUID = OutputDevices.currentDefaultIdentity().uid
            if let targetOut = AudioPriorityPolicy.targetDevice(
                connected: connectedOutputs,
                priorityOrder: outputOrder,
                currentDefaultUID: currentOutUID
            ), let objID = targetOut.objectID {
                if OutputDevices.setDefault(AudioDeviceID(objID)) {
                    lastSwitchNote = "Switched output to \(targetOut.name)"
                }
            }
        }

        let port = SoundDeskMacPort()
        let currentInUID = port.inputDevices().first(where: \.isDefault)?.uid
        var effectiveInputOrder = inputOrder
        let preferredUID = SettingsStore.shared.string(AudioPriorityPolicy.preferredInputSettingID)
        if effectiveInputOrder.isEmpty, !preferredUID.isEmpty {
            effectiveInputOrder = [preferredUID]
        }
        if !effectiveInputOrder.isEmpty,
           let targetIn = AudioPriorityPolicy.targetDevice(
               connected: connectedInputs,
               priorityOrder: effectiveInputOrder,
               currentDefaultUID: currentInUID
           ) {
            if port.setDefaultInput(uid: targetIn.uid) {
                lastSwitchNote = "Switched input to \(targetIn.name)"
            }
        }
    }

    private func installDeviceListenerIfNeeded() {
        guard listenerBlock == nil else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.schedulePriorityEvaluation()
            }
        }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            .main,
            block
        )
        if status == noErr {
            listenerBlock = block
        }
    }

    private func removeDeviceListener() {
        guard let block = listenerBlock else { return }
        listenerBlock = nil
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            .main,
            block
        )
    }

    private func schedulePriorityEvaluation() {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            // Debounce Bluetooth A2DP/HFP connect bursts before switching default routes.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.applyPriorityNow()
        }
    }
}
