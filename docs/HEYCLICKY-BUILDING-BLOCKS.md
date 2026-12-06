# Reference building blocks

These are the public candidates from section 26 and the Zeus module each one maps to. `AssistantBuildingBlocks` is the checked list. Nothing in that list was added as a new package by this branch.

| Candidate | Zeus module | In this build |
| --- | --- | --- |
| FluidAudio | `Package.swift` dependency 0.18.0, Zeus speech target | Already integrated |
| Argmax WhisperKit | `ZeusWhisperKit`, argmax-oss-swift from 1.1.1 | Already integrated. TTSKit is not added |
| OpenAI Realtime console | `Sources/ZeusCore/Voice/OpenAILiveProtocol.swift` | Adapter already in Zeus. The console repository is not a dependency |
| ElevenLabs JavaScript SDK | `PointingSpeechAlignment.swift`, `VoiceQuality.swift` | Server adapter already in Zeus. The JavaScript SDK is not added |
| LiveKit Agents | none | Not added |
| Three.js | `ExplanationModel3D.swift` is the native path | Not added |
| Excalidraw | explanation reducer and the snapshots that landed with PR #949 | Not added. Whiteboard pulls #954, #956, and #957 are open and are not on this checkout |
| OBS Studio | `AssistantParityStudy` stores paths only | Not added and not launched |

Licenses were not re-audited in this change because no new dependency was introduced. A later change that vendors any of the unselected repositories has to check the license, version, model terms, and platform before it lands.
