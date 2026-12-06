import AVFoundation
import Foundation
import ZeusCore

/// Renders the macOS voice to buffers so it can run through the Ultron chain like every other engine.
/// The buffer callback arrives on a synthesizer thread, so it is set up here, outside any actor.
enum SystemVoiceRender {
    final class Box: @unchecked Sendable {
        let buffer: AVAudioPCMBuffer
        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
    }

    /// `deliver` is called once per buffer; `finished` once, after the last (empty) buffer.
    nonisolated static func render(_ utterance: AVSpeechUtterance, with synthesizer: AVSpeechSynthesizer,
                                   deliver: @escaping @Sendable (Box) -> Void,
                                   finished: @escaping @Sendable () -> Void) {
        render(utterance, with: synthesizer, deliver: deliver, finished: finished, mark: { _ in })
    }

    /// Word and sentence markers are provider alignment. The callback may run off the main actor.
    nonisolated static func render(_ utterance: AVSpeechUtterance, with synthesizer: AVSpeechSynthesizer,
                                   deliver: @escaping @Sendable (Box) -> Void,
                                   finished: @escaping @Sendable () -> Void,
                                   mark: @escaping @Sendable (SpeechProviderMarker) -> Void) {
        synthesizer.write(utterance, toBufferCallback: { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            if pcm.frameLength == 0 { finished() } else { deliver(Box(pcm)) }
        }, toMarkerCallback: { marker in
            let kind: SpeechProviderMarker.Kind
            switch marker.mark {
            case .word: kind = .word
            case .sentence: kind = .sentence
            default: kind = .other
            }
            let range = marker.textRange
            mark(SpeechProviderMarker(kind: kind, byteSampleOffset: marker.byteSampleOffset,
                                       textLocation: range.location, textLength: range.length))
        })
    }
}
