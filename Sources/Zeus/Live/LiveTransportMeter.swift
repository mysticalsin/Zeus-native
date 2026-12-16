import Foundation
import ZeusCore

/// Counts the bytes the Live sessions hand to the network, by kind. The privacy badge reads only this: never a
/// setting, never an intent. The sessions call `add*` from their send functions, from any thread.
final class LiveTransportMeter: @unchecked Sendable {
    static let shared = LiveTransportMeter()

    private let lock = NSLock()
    private var audio = 0
    private var frames = 0
    private var text = 0

    func addAudio(_ byteCount: Int) { lock.withLock { audio += byteCount } }
    func addFrame(_ byteCount: Int) { lock.withLock { frames += byteCount } }
    func addText(_ byteCount: Int) { lock.withLock { text += byteCount } }

    func reading() -> LiveTransportReading {
        lock.withLock { LiveTransportReading(audioBytes: audio, frameBytes: frames, textBytes: text) }
    }
}
