import Foundation

/// When a Zeus answer finishes, the task word and the gold microphone bars must leave.
/// A hands-free conversation or an open listen can keep the companion on screen.
/// That hold does not keep "Playing" or a quiet gold flash.
public enum PostTaskStatusClear {
    /// Hide the bolt caption after the drawn or spoken answer is done.
    public static let hideCaptionWhenFinished = true

    /// The ring, the flight, and the bolt word (including "Playing") leave with the answer.
    public static let clearsPointingChromeWhenFinished = true

    /// A level at or below this is silence. It must not drive the gold microphone bars.
    public static let microphoneQuiet = 0.04

    /// Hide the task caption when the answer is done.
    /// A listen that is already open does not keep the previous task word.
    /// The next live partial draws its own caption.
    public static func shouldHideCaption(listening _: Bool) -> Bool {
        hideCaptionWhenFinished
    }

    /// The companion stays only while a conversation or a listen still owns the turn.
    public static func keepsCompanion(conversationActive: Bool, listening: Bool) -> Bool {
        !shouldReturnAvatarToIdle(conversationActive: conversationActive, listening: listening)
    }

    /// A finished task does not keep the microphone mark flashing.
    public static func shouldStopMicrophoneFlash(listening: Bool) -> Bool {
        !listening
    }

    /// True only for a live listen with a finite level above silence.
    /// A missing, quiet, negative, or non-finite level does not flash the gold bars.
    public static func microphoneFlashes(listening: Bool, level: Double) -> Bool {
        guard listening, level.isFinite else { return false }
        return level > microphoneQuiet
    }

    /// The bar height driver, 0...1, or nil when the gold bars must stay dark.
    /// There is no synthetic wave. Silence and a finished listen draw nothing.
    public static func microphoneBarScale(listening: Bool, level: Double) -> Double? {
        guard microphoneFlashes(listening: listening, level: level) else { return nil }
        return min(1, level)
    }

    /// Return the avatar to idle once the task is done, unless a hands-free conversation
    /// or an active listen turn still owns the companion.
    public static func shouldReturnAvatarToIdle(conversationActive: Bool, listening: Bool) -> Bool {
        !conversationActive && !listening
    }
}
