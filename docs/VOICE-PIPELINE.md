# Zeus voice pipeline

Zeus speaks as an original synthetic persona: a deep baritone, calm, precise diction, a faint synthetic sheen,
measured pacing, dry wit, quiet courtesy and a hint of grandeur. It does not clone or imitate any real actor's
voice and quotes no film lines. The persona and the voice effect are the default on a fresh install.

## Why the Mac voice "Samantha" was heard (build 0405391)

The log line `engine=system voice=Samantha default` came from three facts together: no ElevenLabs or OpenAI key
in the Zeus Keychain (`voice: ready engines=` was empty), Kokoro not set up, and a system fallback that picked
the best-quality voice for the locale, which on a Mac with only compact voices is Samantha. The old fallback
also used `AVSpeechSynthesizer.speak`, which bypasses any audio processing, so no Ultron effect was applied.

## Engine routing (`ZeusCore/Voice/UltronEngineRouter.swift`)

`auto` (default) tries, in order: ElevenLabs (key or worker route, using your saved custom/Ultron voice ID or selected voice), Google Gemini 3.8 TTS, Google Cloud Text-to-Speech, Kokoro (on this Mac), then the Mac voice. With no cloud keys saved, `auto` stays strictly offline (Kokoro then the Mac voice). An explicit pick in Settings still wins and falls back to local Kokoro then the Mac voice. Paused engines are skipped: a 401, 402 or quota failure pauses ElevenLabs for 15 minutes (persisted, it expires so ElevenLabs is retried after credits reset); a network error, first-audio timeout or rate limit pauses it for 60 seconds (timeouts and errors in memory only), so the rest of that reply and the next few fail over to Google Voice or Kokoro. ElevenLabs is never demoted for being slow; another non-ElevenLabs engine whose recent first-audio time is over 2.5 s drops behind a faster one.
OpenAI and Chatterbox are used only when explicitly chosen in Settings. The Mac voice is always last.
Every spoken line logs `engine=... voice=... effect=75% reason=... first_audio_ms=...` (keys are never logged).

## Voices per engine

- ElevenLabs: Paste your custom/Ultron voice ID in Settings > Voice (`ElevenLabs voice ID`, stored in Keychain `elevenlabs.voice-id`), load and pick any voice from your ElevenLabs account library, choose a stock premade voice, or design an original voice with `VoiceDesigner`. Nothing designs a voice automatically (it spends credits). With none saved the stock voice (`JBFqnCBsd6RMkjVDRZzb`) speaks. Delivery settings (take C: faster, fewer breaths): stability 0.6, similarity boost 0.85, style 0.3, speaker boost on, speed 1.0. The default model stays `eleven_flash_v2_5` for latency, with Studio (`eleven_multilingual_v2`) selectable in Voice quality.
- Google Gemini 3.8 TTS: AI Studio key (`gemini-tts.api-key`), 30 prebuilt voices, Extended Voice Library, Voice Studio custom voices (`voice_...`), and structured delivery factors (`GeminiVoiceFactors`).
- Google Cloud Text-to-Speech: API key (`google-cloud-tts.api-key`), Neural2 / WaveNet / Chirp HD / Chirp 3 HD voices (defaults to `en-US-Neural2-D`), 24 kHz LINEAR16 played through the Ultron effect chain.
- OpenAI: model `gpt-4o-mini-tts`, voice `onyx`, with tone instructions (sent only to gpt-4o models), raw 24 kHz PCM streamed while it downloads (explicit pick only).
- Kokoro: `am_michael` at speed 0.88, rendered per sentence.
- Mac voice: the deepest male voice installed (`UltronSystemVoicePick`: premium and enhanced first, never Samantha, never a female or novelty voice), rate 0.92 of normal, pitch 0.82, rendered to buffers with `AVSpeechSynthesizer.write` and played through the same effect chain.

## Effect chain (`Sources/Zeus/Voice/UltronAudioChain.swift`)

Every engine's audio is converted to 24 kHz mono and played through one `AVAudioEngine` graph:
time pitch (-350 cents at 60 %, about -388 at the 75 % default, -450 at 100 %), EQ (low shelf 140 Hz up to +7.5 dB, high shelf 4.5 kHz up to
+5 dB), radio-tower distortion at a very low mix (up to 10 %), a 10 ms comb delay (feedback up to 35 %, wet up to
17 %) for the metallic sheen, and a small room (wet up to 10 %), with an output trim. The numbers by intensity
are `UltronEffectParameters.make(percent:)`. Settings > Voice has the toggle and an intensity slider (0 to 100 %,
default 75 %). Intensity 0 or the toggle off is neutral. The same graph runs offline for silent previews and tests.

## Latency and the sentence API

Playback starts when the first buffer of the first sentence arrives. ElevenLabs and OpenAI stream bytes into the
player; Kokoro and the Mac voice schedule per sentence. A sentence is scheduled, not awaited, so the next sentence
is requested while the previous one plays. The engine is warmed lazily on the first talk-key press
(`Speaker.talkKeyPressed`), never at launch.

The brain agent calls this protocol (`ZeusCore/Voice/SentenceStreaming.swift`):

```swift
@MainActor public protocol SentenceSpeaking: AnyObject {
    func speak(sentenceStream: AsyncStream<String>) async -> SpeakOutcome
    func prewarm()
    func stop()
}
```

`Speaker` conforms. Feed it complete sentences, for example from `SentenceChunker` (`feed(delta)` returns finished
sentences, `flush()` returns the tail). The call returns when the last sentence has played or the task is
cancelled; `SpeakOutcome` carries the engine, voice, reason and time to first audio. `Speaker.speak(_:)`, used by
`VoiceTurnController` today, queues a sentence the same way.

## Self-test

`bash scripts/voice-selftest.sh [--silent] [<Zeus.app>]` runs `Zeus --voice-engine-selftest`: one fixed line through
each available engine with the effect, then a receipt in `~/AI-Brain-build/voice-selftest/` listing engine,
availability reason, spoke or not, and time to first audio in ms. It exits 0 when the Mac voice spoke through the
effect and was not Samantha. It refuses to run in CI. `--silent` runs the chain with the volume at zero.
