import Foundation

/// Schedules whiteboard strokes on the same sample clock the speech cue scheduler uses.
///
/// `VoiceVisualFakeClock` is the clock `#947` told `PlaybackClock` / `CueScheduler` to call.
/// `scheduleCue` records the arguments of `SpeechCueSession.scheduleCue(at:id:duration:persistence:kind:)`
/// from `#948`: media time in seconds, a duration in seconds, persistence `turn` or `persistent`,
/// and kind `reveal`, `hold`, or `pulse`. `deliver(to:)` hands those to whatever object
/// actually owns `CueScheduler`. This type does not copy that scheduler and it does not
/// open a window. Reveal is a function of the playhead, so pause, seek, and a dropped
/// frame recompute the current stroke instead of replaying obsolete frames.
public enum WhiteboardCueMotion: String, Equatable, Sendable {
    case reveal, hold, pulse
}

public enum WhiteboardCueTiming {
    /// Proposed stroke window from the timing spec. Not a measured reference recording.
    public static let strokeSeconds: ClosedRange<Double> = 0.300...0.500
    public static let proposedStroke = 0.400

    public static func clampedRevealMs(_ durationMs: Int) -> Int {
        let seconds = Double(durationMs) / 1000
        let finite = seconds.isFinite ? seconds : proposedStroke
        let clamped = min(strokeSeconds.upperBound, max(strokeSeconds.lowerBound, finite))
        return Int((clamped * 1000).rounded())
    }

    /// Smoothstep. The value stays inside 0...1. This is the same curve `SpeechCueMotion.ease` uses.
    public static func ease(_ unit: Double) -> Double {
        let x = min(1, max(0, unit))
        return x * x * (3 - 2 * x)
    }
}

public struct WhiteboardCueSchedule: Equatable, Sendable {
    public var id: String
    public var phraseID: String?
    /// Nil while the phrase has not been installed. CueScheduler would leave this pending.
    public var atMs: Int?
    public var durationMs: Int
    public var persistence: VoiceVisualScope
    public var motion: WhiteboardCueMotion
    /// `phrase`, `pending`, or `staticFallback`. `staticFallback` is not word sync.
    public var quality: String
}

/// The `scheduleCue` arguments a `SpeechCueSession` accepts, in seconds.
public struct WhiteboardCueHandoff: Equatable, Sendable {
    public var id: String
    public var mediaTime: Double
    public var duration: Double
    public var persistence: String
    public var kind: String
}

public struct WhiteboardCuePose: Equatable, Sendable {
    public var id: String
    public var progress: Double
    public var opacity: Double
    public var scheduledAt: Double
    public var persistence: VoiceVisualScope
    public var obsolete: Bool
}

/// The slice of `SpeechCueSession.scheduleCue` this bridge is allowed to call.
/// The speech owner adopts it. A missing owner leaves the strokes on the fake clock.
public protocol WhiteboardCueScheduling: AnyObject {
    func scheduleCue(atMediaTime mediaTime: Double, id: String, duration: Double, persistence: String, kind: String) -> String
}

public struct WhiteboardCueBridge: Equatable, Sendable {
    public static let maxCues = 64
    public private(set) var clock: VoiceVisualFakeClock
    public private(set) var phrases: [VoiceVisualPhraseSpan]
    public private(set) var schedules: [WhiteboardCueSchedule]
    public var reducedMotion: Bool

    public init(generationId: String, sampleRate: Int = VoiceVisualFakeClock.defaultSampleRate, reducedMotion: Bool = false) throws {
        clock = try VoiceVisualFakeClock(sampleRate: sampleRate, generationId: generationId)
        phrases = []
        schedules = []
        self.reducedMotion = reducedMotion
    }

    public mutating func install(phrases specs: [(id: String, sampleCount: Int)]) throws {
        phrases = try VoiceVisualFakeClock.spans(specs)
        resolvePending()
    }

    /// `phraseID` and `atMs` are alternatives. A phrase resolves to that phrase's first sample.
    /// Reveal and pulse durations are clamped into the 300...500 ms window.
    @discardableResult
    public mutating func scheduleCue(id: String, phraseID: String? = nil, atMs: Int? = nil,
                                     durationMs: Int = 400, persistence: VoiceVisualScope = .turn,
                                     motion: WhiteboardCueMotion = .reveal) throws -> WhiteboardCueSchedule {
        let cueID = try Self.cueID(id)
        guard schedules.count < Self.maxCues else { throw VoiceVisualFailure.oversized("cues") }
        guard !schedules.contains(where: { $0.id == cueID }) else { throw VoiceVisualFailure.conflictingDuplicate }
        if phraseID != nil, atMs != nil { throw VoiceVisualFailure.outOfRange("atMs") }
        if phraseID == nil, atMs == nil { throw VoiceVisualFailure.missingField("atMs") }
        let duration = try Self.duration(durationMs, motion: motion)
        var schedule = WhiteboardCueSchedule(id: cueID, phraseID: phraseID, atMs: nil, durationMs: duration,
                                              persistence: persistence, motion: motion, quality: "pending")
        if let atMs {
            guard atMs >= 0, atMs <= 3_600_000 else { throw VoiceVisualFailure.outOfRange("atMs") }
            schedule.atMs = atMs
            schedule.quality = "phrase"
        } else if let phraseID {
            let phrase = try Self.cueID(phraseID)
            schedule.phraseID = phrase
            if let span = phrases.first(where: { $0.id == phrase }) {
                schedule.atMs = clock.milliseconds(for: span.startSample)
                schedule.quality = "phrase"
            }
        }
        schedules.append(schedule)
        return schedule
    }

    /// Unresolved phrase cues start at media time zero. This does not claim word sync.
    public mutating func useStaticFallback() {
        for index in schedules.indices where schedules[index].atMs == nil {
            schedules[index].atMs = 0
            schedules[index].quality = "staticFallback"
        }
    }

    public func handoffs() -> [WhiteboardCueHandoff] {
        schedules.compactMap { schedule in
            guard let atMs = schedule.atMs else { return nil }
            return WhiteboardCueHandoff(id: schedule.id, mediaTime: Double(atMs) / 1000,
                                         duration: Double(schedule.durationMs) / 1000,
                                         persistence: schedule.persistence.rawValue, kind: schedule.motion.rawValue)
        }
    }

    public func deliver(to scheduler: WhiteboardCueScheduling) -> [String] {
        handoffs().map {
            scheduler.scheduleCue(atMediaTime: $0.mediaTime, id: $0.id, duration: $0.duration,
                                   persistence: $0.persistence, kind: $0.kind)
        }
    }

    public mutating func pause() { clock.pause() }
    public mutating func resume() { clock.resume() }

    public mutating func advance(samples: Int) { clock.advance(samples: samples) }

    public mutating func seek(toSamples samples: Int) throws { try clock.seek(to: samples) }

    public func progress(of schedule: WhiteboardCueSchedule) -> Double {
        guard let atMs = schedule.atMs, !clock.cancelled else { return 0 }
        let now = clock.playheadMs
        guard now >= atMs else { return 0 }
        let finishedPulse = schedule.motion == .pulse && now > atMs + schedule.durationMs
        if reducedMotion { return finishedPulse ? 0 : 1 }
        switch schedule.motion {
        case .hold:
            return 1
        case .reveal, .pulse:
            if finishedPulse { return 0 }
            let span = max(schedule.durationMs, 1)
            let unit = min(1, Double(now - atMs) / Double(span))
            return WhiteboardCueTiming.ease(unit)
        }
    }

    public func poses() -> [WhiteboardCuePose] {
        schedules.compactMap { schedule in
            guard let atMs = schedule.atMs else { return nil }
            let value = progress(of: schedule)
            let obsolete = schedule.motion == .pulse && clock.playheadMs > atMs + schedule.durationMs
            return WhiteboardCuePose(id: schedule.id, progress: value, opacity: value, scheduledAt: Double(atMs) / 1000,
                                      persistence: schedule.persistence, obsolete: obsolete)
        }
    }

    /// Writes reveal onto assistant freehand, sticky, and shape strokes.
    /// User-owned strokes and explain-draw frames stay as they are.
    /// A cancelled generation leaves the scene alone so persistent marks keep their last pose.
    public func apply(to scene: VoiceVisualScene) -> VoiceVisualScene {
        guard !clock.cancelled else { return scene }
        var next = scene
        for schedule in schedules {
            guard schedule.atMs != nil, let object = next.objects[schedule.id] else { continue }
            guard object.owner == .assistant else { continue }
            guard object.kind == .freehand || object.kind == .sticky || object.kind == .shape else { continue }
            if let updated = try? VoiceVisualSceneReducer.setReveal(progress(of: schedule), of: schedule.id, in: next) {
                next = updated
            }
        }
        return next
    }

    /// Drops turn-scoped assistant marks, keeps user strokes and persistent marks, and cancels the clock.
    public mutating func bargeIn(_ scene: VoiceVisualScene) -> (scene: VoiceVisualScene, preservedIDs: [String]) {
        let preserved = scene.objects.values.filter { $0.scope == .persistent }.map(\.id).sorted()
        var next = scene
        next.objects = next.objects.filter { $0.value.scope == .persistent || $0.value.owner == .user }
        next.cancelled = true
        schedules = schedules.filter { $0.persistence == .persistent }
        clock.cancelGeneration()
        return (next, preserved)
    }

    private mutating func resolvePending() {
        for index in schedules.indices {
            guard schedules[index].atMs == nil, let phraseID = schedules[index].phraseID,
                  let span = phrases.first(where: { $0.id == phraseID }) else { continue }
            schedules[index].atMs = clock.milliseconds(for: span.startSample)
            schedules[index].quality = "phrase"
        }
    }

    private static func duration(_ durationMs: Int, motion: WhiteboardCueMotion) throws -> Int {
        switch motion {
        case .reveal, .pulse:
            return WhiteboardCueTiming.clampedRevealMs(durationMs)
        case .hold:
            guard (0...VoiceVisualLimits.maxDurationMs).contains(durationMs) else {
                throw VoiceVisualFailure.outOfRange("durationMs")
            }
            return durationMs
        }
    }

    private static func cueID(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= VoiceVisualLimits.maxIdLength else {
            throw VoiceVisualFailure.missingField("cueId")
        }
        let folded = trimmed.lowercased()
        if folded.contains("://") || folded.contains("javascript:") || folded.contains("<script") || trimmed.contains("\u{0000}") {
            throw VoiceVisualFailure.executableContent
        }
        return trimmed
    }
}
