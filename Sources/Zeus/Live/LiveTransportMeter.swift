import Foundation
import ZeusCore

/// Counts the bytes the Live sessions hand to the network, by kind. The privacy badge reads only this: never a
/// setting, never an intent. Each session counts in its one private send function (the single choke point every message leaves through), from any thread, so nothing can reach the network unmetered.
final class LiveTransportMeter: @unchecked Sendable {
    static let shared = LiveTransportMeter()

    private let lock = NSLock()
    private var audio = 0
    private var frames = 0
    private var text = 0

    /// What a payload carries, for the badge glyphs. A message with an image in it counts as a frame.
    enum Kind { case audio, frame, text }

    func add(_ kind: Kind, bytes byteCount: Int) {
        switch kind {
        case .audio: addAudio(byteCount)
        case .frame: addFrame(byteCount)
        case .text: addText(byteCount)
        }
    }

    func addAudio(_ byteCount: Int) { lock.withLock { audio += byteCount } }
    func addFrame(_ byteCount: Int) { lock.withLock { frames += byteCount } }
    func addText(_ byteCount: Int) { lock.withLock { text += byteCount } }

    func reading() -> LiveTransportReading {
        lock.withLock { LiveTransportReading(audioBytes: audio, frameBytes: frames, textBytes: text) }
    }
}
