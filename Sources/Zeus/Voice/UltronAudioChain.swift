import AudioToolbox
import AVFoundation
import Foundation
import ZeusCore
import ZeusObjCGuard

/// Where the voice meets one AVAudioEngine: the source wired into the main mixer, with the checks that
/// keep AVAudioEngine.connect from raising. The effect itself is not made of engine units: it is
/// `VoiceEffectProcessor`, run on each buffer before it is queued, so none of Zeus's code is on the
/// realtime audio thread.
final class UltronEffectGraph {
    /// No units to add today; kept so callers build the graph the same way.
    func attach(to engine: AVAudioEngine) {}

    /// Whether `format` can be handed to AVAudioEngine.connect. An invalid format makes AVFAudio raise an
    /// Objective-C exception (error -10868), which Swift cannot catch and which ends the process.
    nonisolated static func isConnectable(_ format: AVAudioFormat) -> Bool {
        format.sampleRate >= 8_000 && format.sampleRate <= 384_000
            && format.channelCount >= 1 && format.channelCount <= 8
            && format.commonFormat == .pcmFormatFloat32
    }

    /// Why the engine cannot take this chain right now, or nil when it can. Live engines need an output
    /// device with a sane format (a Mac without one, or mid device change, reports 0 Hz); manual
    /// (offline) rendering mode never touches hardware.
    static func unavailableReason(engine: AVAudioEngine, format: AVAudioFormat) -> String? {
        guard isConnectable(format) else {
            return "chain format \(format.sampleRate) Hz x \(format.channelCount) is not connectable"
        }
        if engine.isInManualRenderingMode { return nil }
        let output = engine.outputNode.outputFormat(forBus: 0)
        guard output.sampleRate > 0, output.channelCount > 0 else { return "no usable audio output device" }
        return nil
    }

    /// Wires source -> main mixer. Returns the reason it did not (nothing is connected then and the
    /// caller reports no output); it never reaches AVAudioEngine.connect with a format or device
    /// AVFAudio would reject. For offline use call `enableManualRenderingMode` first.
    @discardableResult
    func connect(from source: AVAudioNode, format: AVAudioFormat, engine: AVAudioEngine) -> String? {
        if let reason = Self.unavailableReason(engine: engine, format: format) { return reason }
        // AVFAudio raises (not throws) when it refuses a format, for example on a Mac whose output
        // device vanished. Caught here, so the process does not end.
        let failure = ZeusCatchObjCException {
            engine.connect(source, to: engine.mainMixerNode, format: format)
        }
        guard let failure else {
            // Offline rendering makes samples, not sound, and tests read them.
            if !engine.isInManualRenderingMode, ZeusSound.isMutedForTesting { engine.mainMixerNode.outputVolume = 0 }
            return nil
        }
        engine.disconnectNodeOutput(source)
        return "audio engine refused the chain (\(failure))"
    }
}

/// Thread-safe count of scheduled buffers. A completion from before `reset()` is ignored.
final class PendingBuffers: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var generation = 0

    var value: Int { lock.withLock { count } }
    func increment() -> Int { lock.withLock { count += 1; return generation } }
    func decrement(generation made: Int) { lock.withLock { if made == generation { count = max(0, count - 1) } } }
    func reset() { lock.withLock { generation += 1; count = 0 } }
}

/// Counts the buffers the chain was given and the buffers that have finished playing, in order, so the
/// moment a line's own audio begins to play is known: it is when everything queued before it has played.
/// A `reset` (stop, device change) drops waiting callbacks and ignores completions from before it.
@MainActor
final class PlaybackLedger {
    private(set) var scheduled = 0
    private(set) var completed = 0
    private(set) var generation = 0
    private var waiters: [(upTo: Int, run: @MainActor () -> Void)] = []

    @discardableResult
    func noteScheduled() -> Int {
        scheduled += 1
        return scheduled
    }

    func noteCompleted(generation made: Int) {
        guard made == generation else { return }
        completed += 1
        let ready = waiters.filter { completed >= $0.upTo }
        waiters.removeAll { completed >= $0.upTo }
        for waiter in ready { waiter.run() }
    }

    /// Takes back bookings for buffers that will never be made.
    func retract(_ count: Int) {
        guard count > 0 else { return }
        scheduled = max(completed, scheduled - count)
        waiters = waiters.map { (min($0.upTo, scheduled), $0.run) }
        let ready = waiters.filter { completed >= $0.upTo }
        waiters.removeAll { completed >= $0.upTo }
        for waiter in ready { waiter.run() }
    }

    /// Runs `run` once `upTo` buffers have played: now when that is already so.
    func whenPlayed(upTo: Int, run: @escaping @MainActor () -> Void) {
        if completed >= upTo { run() } else { waiters.append((upTo, run)) }
    }

    func reset() {
        generation += 1
        scheduled = 0
        completed = 0
        waiters = []
    }
}

/// Every engine's audio goes through here: converted to 24 kHz mono float, given the persona effect,
/// queued on one player node into the speakers. With the effect off, buffers are queued at once and
/// exactly as converted. With it on, they are processed on `VoiceEffectWorker` in quarter-second pieces
/// and queued as each comes back; up to about 45 ms of a line waits in the effect until `endLine()`.
/// The settings read at a line's first buffer hold until that line ends.
@MainActor
final class UltronAudioChain {
    nonisolated static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false)!

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let graph = UltronEffectGraph()
    private let worker = VoiceEffectWorker(sampleRate: UltronAudioChain.format.sampleRate)
    /// The open line's effect; nil between lines.
    private var lineSpec: VoiceEffectSpec?
    /// Bumped when audio still inside the worker must never play.
    private var workGeneration = 0
    private var jobsInWorker = 0
    private var framesInWorker = 0
    private var paused = false
    private let pending = PendingBuffers()
    let ledger = PlaybackLedger()
    /// Seconds of audio queued on the player. Visuals must not run past this.
    private(set) var scheduledSeconds: Double = 0
    /// Frames queued on the 24 kHz player. Phrase ranges are differences of this counter.
    private(set) var scheduledFrames: Int = 0
    /// Recent output level on the microphone's 0...1 scale. Zero when nothing is queued.
    private(set) var outputLevel: Double = 0
    /// Bumped on barge-in and stop so a late render cannot enter the next cue generation.
    private var mediaClockEpoch: UInt64 = 1
    /// Queued timeline at the last clock break. The cue clock hears only audio scheduled after this.
    private var cueSecondsOrigin: Double = 0
    private var cueFramesOrigin: Int = 0
    private var ducked = false
    var outputSampleRate: Double { Self.format.sampleRate }
    /// PCM still held for a seek, capped at 90 seconds. Not a recording of the user.
    private var retained: [AVAudioPCMBuffer] = []
    private var retainedFrames = 0
    private var retainScheduledAudio = true
    private static let maxRetainedFrames = 24_000 * 90
    /// Main-actor sample of the player timeline. Nil means the node has no render time.
    var onMediaClock: ((Double?, Double) -> Void)?
    /// The output device changed. The cue clock freezes, then continues after the next render sample.
    var onDeviceChange: (() -> Void)?
    private var carry: UInt8?
    private var wired = false
    private var configObserver: NSObjectProtocol?

    /// Silent runs (the owner's quiet mode, tests) go through the whole chain with the volume at zero.
    var muted = false { didSet { player.volume = muted ? 0 : 1 } }
    private(set) var firstScheduledAt: Date?
    /// Times this chain started its output engine: only `prepare()` does, and `schedule` calls it.
    private(set) var engineStarts = 0

    /// Every buffer handed to the player, for tests.
    var onQueued: (([Float]) -> Void)?
    /// Time this chain has spent on the main actor scheduling audio.
    private(set) var mainThreadSeconds = 0.0
    /// Counts lines, so a finished stream can end its own line and never a later one.
    private(set) var lineNumber = 0
    var lineIsOpen: Bool { lineSpec != nil }
    private let parameters: @MainActor () -> UltronEffectParameters

    /// `offline` renders in AVAudioEngine's manual mode, on no device: tests drive it with `renderOffline`.
    init(parameters: @escaping @MainActor () -> UltronEffectParameters = { UltronVoiceEffect.parameters },
         offline: Bool = false) {
        self.parameters = parameters
        engine.attach(player)
        if offline { try? engine.enableManualRenderingMode(.offline, format: Self.format, maximumFrameCount: 4_096) }
        // A device change stops the engine and can change the output format; the next prepare()
        // re-validates the output and restarts. The wiring uses the fixed chain format, so it stays.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.noteConfigurationChange() }
        }
    }

    /// A route change leaves the engine looking alive on a dead device. Drop the wiring so the
    /// next spoken line connects again. The restart happens in `prepare()`, not in this callback.
    private func noteConfigurationChange() {
        guard VoiceOutputRestore.rewiresAfterConfigurationChange else { return }
        invalidateMediaClock()
        discardWork()
        ducked = false
        player.volume = muted ? 0 : 1
        player.stop()
        pending.reset()
        ledger.reset()
        scheduledSeconds = 0
        scheduledFrames = 0
        discardCueTimeline()
        outputLevel = 0
        retained.removeAll()
        retainedFrames = 0
        carry = nil
        if engine.isRunning { engine.stop() }
        wired = false
        onDeviceChange?()
    }

    isolated deinit {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
    }

    /// Audio still being processed counts as playing: it is part of the line.
    var isPlaying: Bool { pending.value > 0 || jobsInWorker > 0 }

    var isPlayerRunning: Bool { player.isPlaying }

    /// Connects the graph on first use, once an output device exists (never at construction, so a Mac
    /// without one cannot crash the app). False, with a logged reason, when nothing can be wired; the
    /// caller then reports no audio output and the spoken line falls back to its other paths.
    private func wire() -> Bool {
        if wired { return true }
        if let reason = graph.connect(from: player, format: Self.format, engine: engine) {
            NSLog("[ZEUS] voice: effect graph not connected (%@); no audio output", reason)
            return false
        }
        wired = true
        return true
    }

    /// Applies the current Settings values and starts the engine. False when no output is available.
    @discardableResult
    func prepare() -> Bool {
        guard wire() else { return false }
        if !engine.isRunning {
            engine.prepare()
            do { try engine.start() } catch { return false }
            engineStarts += 1
        }
        return true
    }

    /// Plays `frames` of the queue into nothing. Offline chains only.
    func renderOffline(frames: AVAudioFrameCount = 4_096) {
        guard engine.isInManualRenderingMode, engine.isRunning,
              let scratch = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4_096) else { return }
        _ = try? engine.renderOffline(min(frames, 4_096), to: scratch)
    }

    /// Barge-in: what the player already holds fades out ducked, and nothing still in the worker follows it.
    func abandonLine() {
        ledger.retract(jobsInWorker)
        discardWork()
    }

    private func discardWork() {
        workGeneration += 1
        worker.discard(before: workGeneration)
        jobsInWorker = 0
        framesInWorker = 0
        lineSpec = nil
        paused = false
    }

    @discardableResult
    func schedule(_ buffer: AVAudioPCMBuffer) -> Bool {
        let began = Date()
        defer { mainThreadSeconds += Date().timeIntervalSince(began) }
        guard buffer.frameLength > 0, let converted = Self.convert(buffer), prepare() else { return false }
        paused = false
        let spec: VoiceEffectSpec
        if let open = lineSpec {
            spec = open
        } else {
            spec = VoiceEffectPresets.ultron(parameters())
            lineSpec = spec
            lineNumber += 1
        }
        // Neutral audio goes straight to the player, unless an earlier line is still being processed.
        if spec.isNeutral, jobsInWorker == 0 {
            enqueue(converted)
        } else {
            for slice in VoiceEffectWorker.slices(Self.samples(of: converted), sampleRate: Self.format.sampleRate) {
                let generation = reserve(frames: slice.count)
                worker.process(slice, spec: spec, generation: generation,
                               then: delivery(generation: generation, frames: slice.count))
            }
        }
        return true
    }

    /// The end of a sentence: queues what the effect still holds, with a short ring-out. Does nothing
    /// with the effect off, when no line is open, or when `line` is no longer the open one.
    func endLine(_ line: Int? = nil) {
        let began = Date()
        defer { mainThreadSeconds += Date().timeIntervalSince(began) }
        guard let spec = lineSpec, line == nil || line == lineNumber else { return }
        lineSpec = nil
        guard !spec.isNeutral else { return }
        let frames = Int(Self.lineTailSeconds * Self.format.sampleRate)
        let generation = reserve(frames: frames)
        worker.finish(spec: spec, generation: generation, tailSeconds: Self.lineTailSeconds,
                      then: delivery(generation: generation, frames: frames))
    }

    /// Books one worker job; its buffer is counted as scheduled from now.
    private func reserve(frames: Int) -> Int {
        jobsInWorker += 1
        framesInWorker += frames
        ledger.noteScheduled()
        return workGeneration
    }

    /// Brings a result back to the main actor. The main queue is first in, first out, so order holds.
    private func delivery(generation: Int, frames: Int) -> @Sendable ([Float]) -> Void {
        { [weak self] samples in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.deliver(samples, generation: generation, frames: frames) }
            }
        }
    }

    private func deliver(_ samples: [Float], generation: Int, frames: Int) {
        guard generation == workGeneration else { return }
        let began = Date()
        defer { mainThreadSeconds += Date().timeIntervalSince(began) }
        jobsInWorker -= 1
        framesInWorker -= frames
        if let buffer = Self.buffer(from: samples), prepare() {
            enqueue(buffer, booked: true)
        } else {
            ledger.noteCompleted(generation: ledger.generation)
        }
    }

    private static let lineTailSeconds = 0.12

    /// Queues audio that already carries the effect.
    private func enqueue(_ converted: AVAudioPCMBuffer, booked: Bool = false) {
        onQueued?(Self.samples(of: converted))
        Self.publishOrbBands(from: converted)
        if firstScheduledAt == nil { firstScheduledAt = Date() }
        releaseDuck(newSchedule: true, drained: false)
        if retainScheduledAudio { remember(converted) }
        outputLevel = SpeechLevelScale.unit(rms: Self.rms(converted))
        scheduledSeconds += Double(converted.frameLength) / converted.format.sampleRate
        scheduledFrames += Int(converted.frameLength)
        let generation = pending.increment()
        let counter = pending
        if !booked { ledger.noteScheduled() }
        let ledger = ledger, ledgerGeneration = ledger.generation
        let clockEpoch = mediaClockEpoch
        player.scheduleBuffer(converted) { [weak self] in
            counter.decrement(generation: generation)
            Task { @MainActor in
                guard let self else { return }
                let ledgerEpoch = self.ledger.generation
                ledger.noteCompleted(generation: ledgerGeneration)
                guard self.ledger.generation == ledgerEpoch, ledgerGeneration == ledgerEpoch else { return }
                if !self.isPlaying {
                    self.outputLevel = 0
                    self.releaseDuck(newSchedule: false, drained: true)
                }
                guard let playhead = MediaClockGate.playhead(scheduledEpoch: clockEpoch, liveEpoch: self.mediaClockEpoch, renderPlayhead: self.rawMediaPlayhead(), origin: self.cueSecondsOrigin, audibleSinceOrigin: self.cueAudibleSeconds) else { return }
                self.onMediaClock?(playhead, self.cueAudibleSeconds)
            }
        }
        if !paused, !player.isPlaying { player.play() }
    }

    /// Publishes bass and mid for the optional orb. Classic skips the work, and playback itself is unchanged.
    private static func publishOrbBands(from buffer: AVAudioPCMBuffer) {
        guard PersonaCatalog.current().mascotKind == .orb, let channel = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }
        let take = min(OrbAnalyser.fftSize, count)
        let start = count - take
        var samples = [Float](repeating: 0, count: take)
        for index in 0..<take { samples[index] = channel[start + index] }
        OrbPlaybackMeter.shared.ingest(samples: samples, sampleRate: buffer.format.sampleRate)
    }

    /// 16-bit little-endian mono PCM at 24 kHz, as ElevenLabs and OpenAI stream it.
    @discardableResult
    func scheduleInt16(_ data: Data, fadeHead: Bool = false, fadeTail: Bool = false) -> Bool {
        var bytes = data
        if let carry { bytes.insert(carry, at: 0); self.carry = nil }
        if bytes.count % 2 == 1 { carry = bytes.removeLast() }
        guard let buffer = Self.buffer(fromInt16: bytes) else { return false }
        if fadeHead || fadeTail { Self.fadeEdges(buffer, head: fadeHead, tail: fadeTail) }
        // A sentence ends here: an odd leftover byte must not leak into the next sentence's first sample.
        if fadeTail { carry = nil }
        let scheduled = schedule(buffer)
        if fadeTail { endLine() }
        return scheduled
    }

    /// A few milliseconds of fade at a sentence's first or last buffer, only where that edge is not already
    /// near zero (`AudioEdge`), so consecutive sentences join without a click.
    nonisolated static func fadeEdges(_ buffer: AVAudioPCMBuffer, head: Bool, tail: Bool) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        var samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        AudioEdge.applyFades(&samples, sampleRate: buffer.format.sampleRate, head: head, tail: tail)
        for index in 0..<samples.count { channel[index] = samples[index] }
    }

    /// A WAV (or raw .pcm) file; the file is deleted afterwards.
    @discardableResult
    func scheduleFile(_ url: URL) -> Bool {
        defer { try? FileManager.default.removeItem(at: url) }
        guard let buffer = Self.read(url), schedule(buffer) else { return false }
        endLine()
        return true
    }

    func drained() async {
        while isPlaying, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(40)) }
    }

    func stop() {
        invalidateMediaClock()
        player.stop()
        pending.reset()
        ledger.reset()
        ducked = false
        scheduledSeconds = 0
        scheduledFrames = 0
        discardCueTimeline()
        outputLevel = 0
        retained.removeAll()
        retainedFrames = 0
        player.volume = muted ? 0 : 1
        carry = nil
        discardWork()
        firstScheduledAt = nil
    }

    /// Rewinds to audio this turn still holds. False when that audio was not retained.
    /// The player is left running only after every slice exists, so a failed cut does not stop speech.
    func seekPlayback(to seconds: Double) -> Bool {
        let point = PlaybackSeek.frame(at: seconds, sampleRate: outputSampleRate, availableFrames: retainedFrames)
        guard point.available, !retained.isEmpty else { return false }
        var pieces: [AVAudioPCMBuffer] = []
        var cursor = 0
        for buffer in retained {
            let frames = Int(buffer.frameLength)
            if cursor + frames <= point.frame {
                cursor += frames
                continue
            }
            if cursor < point.frame {
                guard let slice = Self.slice(buffer, fromFrame: point.frame - cursor) else { return false }
                pieces.append(slice)
            } else {
                pieces.append(buffer)
            }
            cursor += frames
        }
        guard !pieces.isEmpty else {
            if point.frame == retainedFrames {
                player.stop()
                pending.reset()
                resetLedger()
            }
            return point.frame == retainedFrames
        }
        player.stop()
        pending.reset()
        resetLedger()
        scheduledSeconds = 0
        scheduledFrames = 0
        discardCueTimeline()
        retainScheduledAudio = false
        defer { retainScheduledAudio = true }
        // Retained audio already carries the effect: queued as it is, never processed twice.
        guard prepare() else { return false }
        for piece in pieces { enqueue(piece) }
        return true
    }

    /// A seek keeps the line's unprocessed rest, so its bookings carry over.
    private func resetLedger() {
        ledger.reset()
        for _ in 0..<jobsInWorker { ledger.noteScheduled() }
    }

    private func remember(_ buffer: AVAudioPCMBuffer) {
        let frames = Int(buffer.frameLength)
        guard frames > 0, retainedFrames + frames <= Self.maxRetainedFrames else { return }
        retained.append(buffer)
        retainedFrames += frames
    }

    private static func rms(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let channel = buffer.floatChannelData?[0] else { return 0 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0 }
        var sum = 0.0
        for index in 0..<count {
            let sample = Double(channel[index])
            sum += sample * sample
        }
        return (sum / Double(count)).squareRoot()
    }

    private static func slice(_ buffer: AVAudioPCMBuffer, fromFrame frame: Int) -> AVAudioPCMBuffer? {
        let total = Int(buffer.frameLength)
        guard frame >= 0, frame < total, let source = buffer.floatChannelData?[0] else { return nil }
        let count = total - frame
        guard let out = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: AVAudioFrameCount(count)),
              let destination = out.floatChannelData?[0] else { return nil }
        out.frameLength = AVAudioFrameCount(count)
        for index in 0..<count { destination[index] = source[frame + index] }
        return out
    }

    /// Seconds of audio queued after the last barge-in, stop, or device change.
    var cueAudibleSeconds: Double { max(0, scheduledSeconds - cueSecondsOrigin) }
    /// Frames queued after that same break. Phrase ranges use this, not the node's whole timeline.
    var cueFrameIndex: Int { max(0, scheduledFrames + framesInWorker - cueFramesOrigin) }

    /// Drops in-flight render samples. The node may keep playing; its old time cannot enter the next cue generation.
    func invalidateMediaClock() {
        mediaClockEpoch &+= 1
        if mediaClockEpoch == 0 { mediaClockEpoch = 1 }
        cueSecondsOrigin = scheduledSeconds + Double(framesInWorker) / outputSampleRate
        cueFramesOrigin = scheduledFrames + framesInWorker
    }

    private func discardCueTimeline() {
        cueSecondsOrigin = 0
        cueFramesOrigin = 0
    }

    /// Lowers Zeus's own speech. The fraction is `SpeechBargeInDecision.duckFraction`. Mute stays mute.
    func duckPlayback(fraction: Float) {
        guard !muted else { return }
        player.volume = max(0, min(1, fraction))
        ducked = true
    }

    private func releaseDuck(newSchedule: Bool, drained: Bool) {
        guard ducked, !SpeechDuckRelease.stillDucked(newSchedule: newSchedule, drained: drained) else { return }
        ducked = false
        if !muted { player.volume = 1 }
    }

    /// Output latency in seconds. Non-finite or absurd values stay at zero so cues are not shifted by a bad node.
    func outputLatencySeconds() -> Double {
        let latency = engine.outputNode.presentationLatency
        guard latency.isFinite, latency >= 0, latency < 2 else { return 0 }
        return latency
    }

    /// Freezes the player node. The cue clock freezes with it; this does not invent elapsed time.
    func pausePlayback() {
        guard isPlaying else { return }
        paused = true
        if player.isPlaying { player.pause() }
    }

    func resumePlayback() {
        paused = false
        guard pending.value > 0, !player.isPlaying else { return }
        player.play()
    }

    /// Player timeline in seconds. Nil when the node has not rendered or the time is not a sample time.
    func mediaPlayheadSeconds() -> Double? {
        MediaClockGate.playhead(scheduledEpoch: mediaClockEpoch, liveEpoch: mediaClockEpoch, renderPlayhead: rawMediaPlayhead(), origin: cueSecondsOrigin, audibleSinceOrigin: cueAudibleSeconds)
    }

    private func rawMediaPlayhead() -> Double? {
        guard let nodeTime = player.lastRenderTime, let playerTime = player.playerTime(forNodeTime: nodeTime),
              playerTime.isSampleTimeValid else { return nil }
        let rate = playerTime.sampleRate
        guard rate.isFinite, rate > 0, playerTime.sampleTime >= 0 else { return nil }
        return Double(playerTime.sampleTime) / rate
    }

    /// Stops the output engine so a direct Mac voice can be heard. `AVSpeechSynthesizer`
    /// stays silent while this engine still owns the device.
    func releaseOutput() {
        stop()
        muted = false
        if engine.isRunning { engine.stop() }
    }

    func resetFirstAudioClock() { firstScheduledAt = nil }

    // MARK: Pure helpers (no engine)

    nonisolated static func samples(of buffer: AVAudioPCMBuffer) -> [Float] {
        guard let channel = buffer.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    /// A chain-format buffer holding `samples`; nil when there are none.
    nonisolated static func buffer(from samples: [Float]) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let out = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (index, sample) in samples.enumerated() { out[index] = sample }
        return buffer
    }

    nonisolated static func buffer(fromInt16 bytes: Data) -> AVAudioPCMBuffer? {
        let frames = bytes.count / 2
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let out = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        bytes.withUnsafeBytes { raw in
            for index in 0..<frames {
                let sample = Int16(littleEndian: raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self))
                out[index] = Float(sample) / 32_768
            }
        }
        return buffer
    }

    nonisolated static func read(_ url: URL) -> AVAudioPCMBuffer? {
        if url.pathExtension.lowercased() == "pcm" {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return buffer(fromInt16: data)
        }
        guard let file = try? AVAudioFile(forReading: url), file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil else { return nil }
        return buffer
    }

    /// To 24 kHz mono float, the one format the chain is connected with.
    nonisolated static func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format.sampleRate == format.sampleRate, buffer.format.channelCount == 1,
           buffer.format.commonFormat == .pcmFormatFloat32, !buffer.format.isInterleaved { return buffer }
        guard let converter = AVAudioConverter(from: buffer.format, to: format) else { return nil }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 1_024
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) let source = buffer
        nonisolated(unsafe) var supplied = false
        var failure: NSError?
        let status = converter.convert(to: out, error: &failure) { _, inputStatus in
            if supplied { inputStatus.pointee = .endOfStream; return nil }
            supplied = true
            inputStatus.pointee = .haveData
            return source
        }
        return status == .error || out.frameLength == 0 ? nil : out
    }
}

/// The same effect run offline (no engine, no speakers): used by the silent preview and by tests.
enum UltronOfflineRender {
    /// The processed audio with its ring-out. Neutral parameters return the converted input unchanged.
    /// Nil when the input cannot be converted.
    nonisolated static func render(_ input: AVAudioPCMBuffer, parameters: UltronEffectParameters) -> AVAudioPCMBuffer? {
        guard let source = UltronAudioChain.convert(input) else { return nil }
        var effect = VoiceEffectProcessor(spec: VoiceEffectPresets.ultron(parameters),
                                          sampleRate: UltronAudioChain.format.sampleRate)
        guard !effect.isNeutral else { return source }
        var samples = effect.process(UltronAudioChain.samples(of: source))
        samples += effect.finish(tailSeconds: 0.6)
        return UltronAudioChain.buffer(from: samples)
    }

    nonisolated static func writeProcessedCopy(from source: URL, to destination: URL, parameters: UltronEffectParameters) throws {
        guard let input = UltronAudioChain.read(source),
              let processed = render(input, parameters: parameters) else { throw CocoaError(.fileReadUnknown) }
        let out = try AVAudioFile(forWriting: destination, settings: UltronAudioChain.format.settings)
        try out.write(from: processed)
    }
}
