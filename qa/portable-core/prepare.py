#!/usr/bin/env python3
"""Snapshot selected real Zeus sources into isolated Swift 6 validation packages.

This is a synthetic test harness, not a Linux port or a native macOS build.
The production Package.swift and source files are never changed.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


REPO = Path(__file__).resolve().parents[2]
CORE = "Sources/ZeusCore/"
TESTS = "Tests/ZeusCoreTests/"


def core(*paths):
    return [CORE + path for path in paths]


def tests(*names):
    return [TESTS + name + ".swift" for name in names]


# The Windows validation package prepares only these groups. Every other group
# stays on the macOS app package or the Linux/Mac portable run. See docs/WINDOWS-BUILD.md.
WINDOWS_BUILD_GROUPS = ("windows-path",)


GROUPS = {
    "privacy-safety": (
        core("SpeechText.swift", "EarlyClauseBox.swift", "SplitSentenceBox.swift", "LongFirstWordsBox.swift",
             "SentenceFlushBox.swift", "HookEnvelope.swift", "JSONValue.swift", "AgentCards.swift",
             "AgentCardsBox.swift", "ClientInputPolicy.swift", "CompletionSummaryBox.swift"),
        tests("ApprovalPhraseSafetyTests", "VoiceKeywordTests"),
    ),
    "timed-reminders": (
        core("Reminders/ReminderParse.swift", "Reminders/ReminderPlan.swift", "Reminders/ReminderRunner.swift"),
        tests("ReminderParseTests", "ReminderPlanTests", "ReminderRunnerTests", "ReminderReviewTests"),
    ),
    "desktop-copilot": (
        core("DesktopCopilot/DesktopAction.swift", "DesktopCopilot/DesktopPhrasebookData.swift",
             "DesktopCopilot/DesktopLocalCommands.swift", "DesktopCopilot/DesktopControlMap.swift",
             "DesktopCopilot/DesktopInputGuard.swift", "DesktopCopilot/DesktopLatencyBudget.swift",
             "DesktopCopilot/DesktopRunCounters.swift", "DesktopCopilot/DesktopSettle.swift",
             "DesktopCopilot/DesktopFrameStreamPolicy.swift", "Mac/DriveTypingFlow.swift"),
        tests("DesktopCopilotTests", "DesktopLatencyBudgetTests", "DesktopSettleTests",
              "DesktopFrameStreamPolicyTests", "DesktopFrameStreamHardeningTests", "DesktopInputSeamCoreTests"),
    ),
    "affordance": (
        core("Affordance/AffordanceGraph.swift", "Affordance/AffordanceResolver.swift",
             "Affordance/AffordanceRisk.swift", "Affordance/AffordanceFileOps.swift",
             "Affordance/AppleEventTemplates.swift", "Affordance/ScriptPolicy.swift",
             "Affordance/ScriptApproval.swift", "Affordance/AffordanceApproval.swift"),
        tests("AffordanceResolverTests", "AffordanceRiskTests", "AffordanceFileOpsTests",
              "AppleEventTemplatesTests", "ScriptPolicyTests", "ScriptPolicyReviewFindingsTests",
              "AffordanceResolverReviewFindingsTests", "AffordanceRiskLanguageTests", "AffordanceReReviewFindingsTests",
              "AffordanceHardeningTests"),
    ),
    "world-model": (
        core("DesktopCopilot/DesktopAction.swift", "DesktopCopilot/DesktopControlMap.swift",
             "DesktopCopilot/DesktopInputGuard.swift", "DesktopCopilot/DesktopNumbers.swift", "World/WorldModel.swift", "World/WorldDelta.swift",
             "World/WorldSerializer.swift", "World/WorldNotifications.swift", "World/WorldPrompt.swift",
             "Mac/DriveTypingFlow.swift"),
        tests("WorldModelTests", "WorldSerializerTests", "DesktopNumbersTests", "WorldModelHardeningTests"),
    ),
    "visualize": (
        core("Visualize/VisualizeRouter.swift", "Visualize/VisualizeTokens.swift",
             "Visualize/VisualizeExpr.swift", "Visualize/VisualizeSceneIR.swift",
             "Visualize/VisualizePrompt.swift", "Visualize/VisualizeBuiltinScenes.swift",
             "Visualize/VisualizeLessonPlan.swift", "Visualize/VisualizeLessonTiming.swift",
             "Visualize/VisualizeSceneMetrics.swift", "Visualize/VisualizeHologramLayout.swift",
             "Visualize/VisualizePointerGesture.swift", "Visualize/VisualizeLessonSamples.swift",
             "Visualize/VisualizeLessonCutaway.swift", "Visualize/VisualizeLessonKit.swift",
             "Visualize/VisualizeLessonOps.swift", "Visualize/VisualizeLessonLayoutSolver.swift",
             "Visualize/VisualizeLessonCompiler.swift", "Visualize/VisualizeLessonQualityGate.swift",
             "Visualize/VisualizeLessonL3Samples.swift"),
        tests("VisualizeStudioTests", "VisualizeLessonPlanTests", "VisualizeLessonStreamTests",
              "VisualizeLessonTimingTests", "VisualizeSceneMetricsTests",
              "VisualizeLessonHardeningTests", "VisualizeLessonL3OpsTests",
              "VisualizeLessonL3LayoutAndRulesTests", "VisualizeLessonL3FuzzTests"),
    ),
    "explanation": (
        core("Explanation/ExplanationProtocol.swift", "Explanation/ExplanationReducer.swift",
             "Explanation/ExplanationModel3D.swift", "Explanation/ExplanationModelReducer.swift",
             "Explanation/ExplanationModelWire.swift", "Explanation/ExplanationRecipes.swift",
             "Explanation/ExplanationModelMotion.swift",
             "Explanation/ExplanationStream.swift", "Explanation/ExplanationCompletionStream.swift",
             "Explanation/ExplanationPlayback.swift", "Explanation/ExplanationPresentationRules.swift",
             "Explanation/ExplanationCoordinates.swift",
             "Explanation/ExplanationHistory.swift", "Explanation/ExplanationDiagnostics.swift",
             "Explanation/ExplanationChartMath.swift", "Explanation/ExplanationCardPlacement.swift",
             "Explanation/ExplanationCardContentBuilder.swift", "Explanation/ExplanationOverlayFit.swift",
             "Explanation/ExplanationCardDrag.swift"),
        tests("ExplanationProtocolTests", "ExplanationReducerTests", "ExplanationStreamTests",
              "ExplanationCompletionStreamTests", "ExplanationPlaybackTests", "ExplanationCoordinatesTests",
              "ExplanationHistoryTests", "ExplanationDiagnosticsTests", "ExplanationModelSchemaTests",
              "ExplanationRecipeTests", "ExplanationModelEditTests", "ExplanationModelMotionTests",
              "ExplanationChartMathTests", "ExplanationCardPlacementTests", "ExplanationCardDragTests"),
    ),
    "voice-visual": (
        core("JSONValue.swift", "Present/TalkDraw.swift", "VoiceVisual/VoiceVisualScene.swift", "VoiceVisual/VoiceVisualFakeClock.swift",
             "VoiceVisual/VoiceVisualFixtures.swift", "VoiceVisual/VoiceVisualExplain.swift", "VoiceVisual/ExplainWalkthroughCaptureShare.swift", "Walkthrough/WalkthroughMachine.swift",
             "VoiceVisual/WhiteboardStrokes.swift", "VoiceVisual/WhiteboardCueBridge.swift",
             "VoiceVisual/WhiteboardSceneStore.swift", "VoiceVisual/WhiteboardSceneLink.swift",
             "Whiteboard/WhiteboardExplanationDraft.swift", "Whiteboard/WhiteboardHostTools.swift",
             "Whiteboard/WhiteboardOverlayGeometry.swift",
             "Whiteboard/WhiteboardOverlayModel.swift", "Whiteboard/WhiteboardOverlayMotion.swift",
             "Whiteboard/WhiteboardOverlaySession.swift"),
        tests("VoiceVisualSceneTests", "VoiceVisualFixtureTests", "VoiceVisualExplainTests", "ExplainWalkthroughCaptureShareTests", "WhiteboardSceneTests"),
    ),
    # "Show" contracts (G0). The later packages share the two contract files. A file that does not
    # exist yet is not listed: each package appends its own sources and tests to its group.
    "show-contracts": (
        core("Show/ShowTypes.swift", "Show/BoardModel.swift"),
        tests("ShowTypesTests", "BoardModelTests", "ShowFixtures"),
    ),
    "show-intent": (
        # G1 appends: "Show/ShowIntentClassifier.swift" and tests "ShowIntentClassifierTests".
        core("Show/ShowTypes.swift"),
        tests("ShowTypesTests"),
    ),
    "show-layout": (
        # G2 appends: "Show/BoardCompiler.swift", "Show/BoardLayouts.swift" and tests "BoardCompilerTests".
        core("Show/ShowTypes.swift", "Show/BoardModel.swift"),
        tests("BoardModelTests", "ShowFixtures"),
    ),
    "show-ink": (
        # G3 appends: "Show/InkStroke.swift", "Show/InkGlyphs.swift", "Show/InkPathParser.swift",
        # "Show/BoardTheme.swift", "Show/BoardRenderer.swift" and tests "InkTests".
        core("Show/ShowTypes.swift", "Show/BoardModel.swift"),
        tests("BoardModelTests", "ShowFixtures"),
    ),
    "show-script": (
        # G4 appends: "Show/BoardScriptParser.swift", "Show/ShowLint.swift", "Show/ShowRepair.swift",
        # "Show/ShowPrompt.swift", "Show/FactCard.swift", "Show/BuiltinBoards.swift" and tests "BoardScriptTests".
        core("Show/ShowTypes.swift", "Show/BoardModel.swift"),
        tests("BoardModelTests", "ShowFixtures"),
    ),
    "voice-dsp": (
        core("Voice/VoiceEffectSpec.swift", "Voice/UltronEffectParameters.swift",
             "Voice/SpectralEnvelopeShifter.swift", "Voice/VoiceMetrics.swift", "Voice/VoiceEffectProcessor.swift",
             "Voice/VoiceEffectWorker.swift"),
        tests("VoiceDSPTests", "VoiceRenderProofTests"),
    ),
    "voice-effect-spec": (
        core("Voice/VoiceEffectSpec.swift"),
        tests("VoiceEffectSpecTests"),
    ),
    "voice-path-seams": (
        core("Voice/VoicePathSeam.swift"),
        tests("VoicePathSeamTests"),
    ),
    "whiteboard-overlay": (
        core("Whiteboard/WhiteboardOverlayGeometry.swift", "Whiteboard/WhiteboardOverlayMotion.swift",
             "Whiteboard/WhiteboardOverlayModel.swift", "Whiteboard/WhiteboardOverlaySession.swift",
             "Whiteboard/WhiteboardHostTools.swift", "Whiteboard/WhiteboardExplanationDraft.swift"),
        tests("WhiteboardOverlayTests"),
    ),
    "roadster-visuals": (
        core("Explanation/ExplanationProtocol.swift", "Explanation/ExplanationReducer.swift",
             "Explanation/ExplanationModel3D.swift", "Explanation/ExplanationModelReducer.swift",
             "Explanation/ExplanationModelWire.swift", "Explanation/ExplanationRecipes.swift",
             "Explanation/ExplanationModelMotion.swift", "Explanation/ExplanationStream.swift",
             "Explanation/ExplanationPlayback.swift", "Explanation/ExplanationPresentationRules.swift",
             "Explanation/ExplanationChartMath.swift",
             "Explanation/FixturePlaybackClock.swift", "Explanation/ExplainCueScheduler.swift",
             "Explanation/VisualPrimitiveRenderer.swift", "Explanation/VisualCapabilityKit.swift",
             "Explanation/VisualCapabilityMatrix.swift", "Explanation/OverlayClock3D.swift",
             "Explanation/RoadsterFixture.swift", "Explanation/ExplainSceneBuilder.swift",
             "Explanation/OverlaySampleClock.swift", "Explanation/LiveMarkAccessibility.swift",
             "Explanation/ExplanationElevenLabsAlignment.swift", "Explanation/ExplanationElevenLabsAlignmentBox.swift",
             "Pointing/SystemSpeechMarkerAlignment.swift", "Pointing/SystemSpeechMarkerAlignmentBox.swift",
             "Explanation/VisualMarkLabel.swift"),
        tests("RoadsterFixtureTests", "VisualPrimitiveRendererTests", "ExplainSceneBuilderTests", "OverlayClock3DTests", "OverlaySampleClockTests", "LiveMarkAccessibilityTests",
              "VisualMarkLabelTests"),
    ),
    "composer-outline": (
        core("Present/CoordinateMapper.swift",
             "Overlay/CursorPresence.swift", "Overlay/CursorPresenceBox.swift",
             "Overlay/GuidanceCoordinateContract.swift", "Overlay/GuidanceOverlayPolicy.swift",
             "Grounding/ComposerGrounding.swift", "Composer/ComposerOutlineFixture.swift"),
        tests("GuidanceCoordinateContractTests", "GuidanceOverlayPolicyTests", "ComposerOutlineFixtureTests"),
    ),
    "notification-decision": (
        core("Alerts/NotificationDecision.swift"),
        tests("NotificationDecisionTests"),
    ),
    "socket-safety": (
        core("UnixSocket.swift", "PeerCredentials.swift", "PeerSigning.swift", "PeerBinaryRule.swift", "ZeusPaths.swift"),
        tests("UnixSocketSafetyTests", "PeerCredentialsTests", "PeerBinaryRuleTests", "PollingWait"),
    ),
    # Foundation only. Mac and Windows support-folder layout. Not the app target.
    "windows-path": (
        core("ZeusPaths.swift"),
        tests("ZeusPathLayoutTests", "ZeusPathReadoutTests"),
    ),
    "bridge-transport": (
        core("Bridge.swift", "BridgePendingReplies.swift", "NativeMessageIO.swift", "UnixSocket.swift",
             "PeerCredentials.swift", "PeerSigning.swift", "PeerBinaryRule.swift", "JSONValue.swift", "ZeusPaths.swift",
             "Version.swift") + ["Sources/zeus-bridge/main.swift"],
        tests("NativeMessagingFrameTests", "NativeMessageIOTests", "BridgePendingRepliesTests", "NativeHostProcessTests", "PollingWait"),
    ),
    "keychain": (
        core("Keychain/KeychainStore.swift", "Connections/AIConnectionRegistry.swift",
             "Voice/VoiceTTSProvider.swift", "Voice/VoiceProviderKeychain.swift"),
        tests("KeychainStoreTests", "AIConnectionRegistryTests"),
    ),
    "wiki-export": (
        core("MeetingCopilot.swift", "Scribe/ScribeCapture.swift", "Scribe/ScribeNotes.swift", "Scribe/ScribeNotesLineBox.swift",
             "Scribe/ScribeTranscript.swift", "Scribe/ScribeSourceLabelBox.swift", "Scribe/ScribeSpeakerBookModel.swift",
             "Scribe/ScribeBindNameBox.swift", "Scribe/ScribeConfirmedNameBox.swift",
             "Wiki/WikiPage.swift", "Wiki/WikiCompiler.swift", "Wiki/WikiCompilerBox.swift", "Wiki/SensitiveInfoScanner.swift",
             "Wiki/WikiExportModels.swift", "Wiki/WikiExportVault.swift", "Wiki/WikiExportMCP.swift",
             "Wiki/WikiExportJournal.swift", "Wiki/WikiExportTransaction.swift",
             "SecondBrain/SecondBrain.swift", "SecondBrain/VaultPathBoundary.swift", "JSONValue.swift",
             "BrowserAgent/BrowserUseProtocol.swift"),
        tests("WikiExportTests", "WikiPrivacyHardeningTests"),
    ),
    "dictation-insertion": (
        core("Dictation/TextInsertionReceipt.swift", "Dictation/WarmFieldInsert.swift", "Dictation/WarmFieldInsertBox.swift",
             "Dictation/DictationWingText.swift",
             "Edit/SelectionEdit.swift", "Edit/SelectionEditBox.swift"),
        tests("TextInsertionReceiptTests", "WarmFieldInsertTests", "WarmFieldInsertBoxTests", "SelectionEditBoxTests", "DictationWingTextTests"),
    ),
    "polyglot": (
        core("Polyglot/PolyglotModels.swift", "Polyglot/PolyglotPinPolicy.swift", "Polyglot/PolyglotPipeline.swift",
             "Polyglot/PolyglotHeardBox.swift", "Polyglot/PolyglotAnswerBox.swift", "Polyglot/PolyglotSegmenter.swift"),
        tests("PolyglotTests", "PolyglotPinPolicyTests", "PolyglotTargetChangeTests", "W7PolyglotTests", "PolyglotHardeningTests"),
    ),
    "regressions": (
        core("Dictation/DictationCore.swift", "Dictation/SpeechEngineCatalog.swift",
             "Voice/PartialActionGate.swift", "Voice/PartialActionGateBox.swift",
             "Voice/OnDeviceSpeechAcceptance.swift", "Voice/LiveWordsPartialBox.swift",
             "Earbuds/ListeningMode.swift", "Earbuds/EarbudsCuePolicy.swift",
             "Earbuds/EarbudsBattery.swift", "Earbuds/EarbudsPresence.swift", "Earbuds/CanopySlot.swift", "Earbuds/EarbudsCuePolicyBox.swift",
             "Dictation/SpokenDictationMarkup.swift", "Dictation/TranscriptionEngine.swift", "Dictation/WhisperPromptRecovery.swift",
             "Dictation/DictationPushToTalkReturn.swift", "Shortcut.swift", "KeyFacts.swift", "VoiceKeyMachine.swift",
             "Dictation/ThinkingOrbMath.swift", "Dictation/FocusedFieldWrite.swift",
             "Voice/UltronVoiceSignal.swift", "Voice/STTLatency.swift", "Voice/STTFlushLines.swift", "Voice/CommandHotkeyAccess.swift",
             "Voice/PartialPause.swift", "Voice/LatestValueSlot.swift",
             "Voice/UltronEngineRouter.swift", "Voice/OpenAISpeechRetirement.swift", "Voice/VoiceCatalog.swift",
             "Voice/GeminiTTSRequest.swift", "Voice/GeminiAudioStudio.swift", "Voice/OpenAILiveProtocol.swift", "Voice/VoicePipelineSeam.swift",
             "Dictation/CloudTranscription.swift", "Dictation/CohereTranscription.swift", "Dictation/STTReliability.swift",
             "TopBar/LiveDataRetryPolicy.swift",
             "Recordly/RecordlyCaptureTimeline.swift", "Mac/DriveTypingFlow.swift",
             "Security/SecretPatterns.swift", "Security/EgressScrubber.swift", "Security/EgressLedger.swift"),
        tests("DictationExplicitCorrectionTests", "DictationQAFixTests", "SpeechEngineCatalogTests",
              "PartialActionQualityTests", "ListeningModeTests", "EarbudsCuePolicyTests",
              "CanopyDropReadoutTests", "CanopySlotTests", "EarbudsCuePolicyBoxTests",
              "UltronVoiceSignalTests", "RecordlyCaptureTimelineTests", "DriveTypingFlowTests", "WhisperPromptRecoveryTests",
              "ThinkingOrbMathTests", "STTLatencyTests", "STTFlushLinesTests", "CommandDictatePathTests",
              "LatencyLeanTests", "Gemini38AudioTests", "OpenAILiveProtocolTests", "VoicePipelineSeamTests",
              "DictationPushToTalkReturnTests", "STTReliabilityTests", "CohereTranscriptionTests",
              "LiveDataRetryPolicyTests"),
    ),
    "scribe": (
        core("MeetingCopilot.swift", "TopBar/RecordingMotion.swift", "TopBar/RecordingFeedback.swift",
             "Scribe/ScribeCapture.swift", "Scribe/ScribeMicGate.swift", "Scribe/ScribeNotes.swift", "Scribe/ScribeNotesLineBox.swift",
             "Scribe/ScribePresentation.swift", "Scribe/ScribeSession.swift", "Scribe/ScribeSpeakerStats.swift",
             "Scribe/ScribeStatsTextBox.swift", "Scribe/ScribeTickerTextBox.swift",
             "Scribe/ScribeTranscript.swift", "Scribe/ScribeSourceLabelBox.swift", "Scribe/ScribeMicrophoneIngress.swift",
             "Scribe/ScribeEndWorkflow.swift", "Scribe/ScribeBundleIDBox.swift",
             "Scribe/ScribeMuteReadScheduler.swift", "Scribe/ScribeIncomingWordLayout.swift", "Scribe/MicInputOwnership.swift",
             "Scribe/ScribeMeetingCard.swift", "Scribe/ScribeAutoStart.swift",
             "Scribe/ScribeMeetingSignals.swift", "Scribe/ScribeMeetingLedger.swift", "Scribe/ScribeMeetingContext.swift",
             "Scribe/ScribeAutoStartOptIn.swift", "Scribe/ScribeDetectorPlan.swift", "Scribe/ScribeJoinApps.swift",
             "Alerts/AppBrandCatalog.swift"),
        tests("ScribeCoreTests", "ScribePresentationTests", "W7ScribeTests", "W8ScribeLookTests", "RecordingMotionTests", "ScribeCompletionTests",
              "ScribeMicrophoneIngressTests", "ScribeEndWorkflowTests", "RecordingFeedbackTests",
              "ScribeMuteReadSchedulerTests", "ScribeIncomingWordLayoutTests", "MicInputOwnershipTests",
              "ScribeMeetingCardTests", "ScribeAutoStartTests", "ScribeMeetingLedgerTests",
              "ScribeMeetingContextTests", "ScribeAutoStartOptInTests", "ScribeMeetingStartOutcomeTests",
              "ScribeDetectorPlanTests", "ScribeMeetingCardDesignTests"),
    ),
    "presentation": (
        core("JSONValue.swift", "Mac/Walkthrough.swift", "Mac/MacActionNumbers.swift", "Mac/DrivePlan.swift", "Mac/DriveStepBeat.swift",
             "Present/SpeechTimeline.swift", "Voice/AssistantBeam.swift", "Voice/MiddleBarTone.swift",
             "ThemeTokens.swift", "Performance/DisplayAnimationPolicy.swift",
             "TopBar/RecordingFeedback.swift"),
        tests("WalkthroughRevisionTests", "SpeechTimelineTests", "MacActionNumberTests", "AssistantBeamTests", "DisplayAnimationPolicyTests", "DriveStepBeatTests"),
    ),
    # Foundation only. Phrase clocks and cue onsets. No audio device, no words-per-minute clock.
    "speech-cues": (
        core("Speech/PlaybackClock.swift", "Speech/CueScheduler.swift", "Speech/SpeechCueSession.swift",
             "Voice/AudioQuiet.swift"),
        tests("SpeechCueSchedulerTests"),
    ),
    "explain-showcase": (
        core("Present/TalkDraw.swift", "Present/ExplainShowcase.swift", "Present/ExplainOverlayCapture.swift", "Present/ResearchSourceDraw.swift", "Present/LocalAnswerDraw.swift",
             "Present/TodoListDraw.swift", "Present/CalendarEventDraw.swift", "Present/AgentStartDraw.swift",
             "Present/TodayBoardDraw.swift", "Present/RoutineSavedDraw.swift",              "Present/MemoryKeptDraw.swift",
             "Present/WatchDraw.swift", "Present/TimerDraw.swift",              "Present/ProjectOpenDraw.swift",
             "Present/SiteOpenDraw.swift", "Present/TranslationDraw.swift", "Present/AppLaunchDraw.swift",
             "Present/MediaDraw.swift", "Present/ResearchStartDraw.swift", "Present/AppCloseDraw.swift",
             "Present/TerminalOpenDraw.swift", "Present/SpotifyPlayDraw.swift", "Present/BeamerDraw.swift", "Present/FileFoundDraw.swift", "Present/ShortcutDraw.swift", "Present/ApprovalDraw.swift", "Present/ChoiceDraw.swift", "Present/StopAllDraw.swift", "Present/AgentNoteDraw.swift", "Present/ScreenSightDraw.swift", "Present/AnswerFailDraw.swift", "Present/HearDraw.swift", "Present/ThinkingDraw.swift", "Present/ActionMissDraw.swift", "Present/ControlOffDraw.swift", "Present/VolumeBlockDraw.swift", "Present/FullerAnswerDraw.swift", "Present/TimerFinishedDraw.swift", "Present/LockFailDraw.swift", "Present/DriveAccessDraw.swift", "Present/CalendarAccessDraw.swift", "Present/LeftAloneDraw.swift", "Present/ProjectMissDraw.swift", "Present/TourFailDraw.swift", "Present/ShellBlockDraw.swift", "Present/TodoMissDraw.swift", "Present/RunUnclearDraw.swift", "Present/LinkMissDraw.swift", "Present/StepMissDraw.swift", "Present/TypeSkipDraw.swift", "Present/SendSkipDraw.swift", "Present/PageStaleDraw.swift", "Present/StepLimitDraw.swift", "Present/LoopStopDraw.swift", "Present/UnsureStopDraw.swift", "Present/BadPlanDraw.swift", "Present/StuckDraw.swift", "Present/TourDoneDraw.swift", "Present/SecretFieldDraw.swift", "Present/VoiceOverDraw.swift", "Present/ReportSavedDraw.swift", "Present/MemoryUnchangedDraw.swift", "Present/NoAIDraw.swift", "Present/ResearchAskDraw.swift", "Present/EarlyStopDraw.swift", "Present/TourStopDraw.swift", "Present/NotReadyDraw.swift", "Present/TabOpenDraw.swift", "Present/AgentOffDraw.swift", "Present/DeclinedStopDraw.swift", "Present/MemoryUnreadDraw.swift", "Present/BrowserSetupDraw.swift", "Present/NoGoalDraw.swift", "Present/ClickLeftDraw.swift", "Present/TabHistoryDraw.swift", "Present/UnusableStepsDraw.swift", "Present/BeamerMissDraw.swift", "Present/CalendarFailDraw.swift", "Present/PageUntouchedDraw.swift", "Present/PointSecretDraw.swift", "Present/ReportMissDraw.swift", "Present/ScreenStaleDraw.swift", "Present/TodoDoneDraw.swift", "Present/VaultMissDraw.swift", "Present/EndpointMissDraw.swift", "Present/ScrollRangeDraw.swift", "Present/PageListDraw.swift", "Present/SwitchReadDraw.swift", "Present/ForgetAskDraw.swift", "Present/BrowserStoppedDraw.swift", "Present/KeyUnknownDraw.swift", "Present/FindMissDraw.swift", "Present/FolderMissDraw.swift", "Present/PolyglotOffDraw.swift", "Present/WentAwayDraw.swift", "Present/ClaudeToolDraw.swift", "Present/CantDirectDraw.swift", "Present/WindowMissDraw.swift", "Present/SpotifyPressDraw.swift", "Present/MenuMissDraw.swift", "Present/AskLeftDraw.swift", "Present/DocumentMissDraw.swift", "Present/PageBlockDraw.swift", "Present/TabMissDraw.swift", "Present/AssistantMissDraw.swift", "Present/NoTabDraw.swift", "Present/DocumentGoneDraw.swift", "Present/PageTargetDraw.swift", "Present/NoFieldDraw.swift", "Present/ClickOffDraw.swift", "Present/ClickMissDraw.swift", "Present/ElementMissDraw.swift", "Present/ChoiceMissDraw.swift", "Present/NotFieldDraw.swift", "Present/MissingPieceDraw.swift", "Present/FieldMissDraw.swift", "Present/NoTimerDraw.swift", "Present/ForgetMissDraw.swift", "Present/ForgotDraw.swift", "Present/ResearchBusyDraw.swift", "Present/DriveBusyDraw.swift", "Present/PresentStepsDraw.swift", "Present/NowPlayingDraw.swift", "Present/FocusSessionDraw.swift", "Present/WeatherDraw.swift", "Present/KeepAwakeDraw.swift", "Present/BatteryDraw.swift", "Present/ReminderDraw.swift", "Present/MeetingDraw.swift", "Present/NextEventDraw.swift", "Present/ClockDraw.swift", "Present/CityTimeDraw.swift", "Present/CountdownDraw.swift", "Present/DateDraw.swift", "Present/NoteDraw.swift", "Present/AgentStatusDraw.swift", "Present/TimerLeftDraw.swift", "Present/NextReminderDraw.swift", "Present/AlertStatusDraw.swift", "Present/TodoCountDraw.swift", "Present/VolumeLevelDraw.swift", "Present/BrightnessLevelDraw.swift", "Present/AgendaDraw.swift", "Present/ShelfDraw.swift", "Desk/FileShelfName.swift", "Present/RainDraw.swift", "Present/WeekDraw.swift", "Present/ClipboardCountDraw.swift", "Present/FrontAppDraw.swift", "Present/CapsLockDraw.swift", "Present/FocusRoundsDraw.swift", "Present/DictationWordsDraw.swift", "Present/RecordingStatusDraw.swift", "Present/DarkModeDraw.swift", "Present/TilingStatusDraw.swift", "Present/ScreenCountDraw.swift", "Present/EarbudsStatusDraw.swift", "Present/UsageTodayDraw.swift", "Present/PrompterDraw.swift", "Present/LidStatusDraw.swift", "Present/OutputDraw.swift", "Present/DictationLiveDraw.swift", "Present/PolyglotStatusDraw.swift", "Present/ChatCountDraw.swift", "Present/HeatDraw.swift", "Present/HeyZeusDraw.swift", "Present/FaceDraw.swift", "Present/FaceAuthDraw.swift", "Present/BeamerPlaceDraw.swift", "Present/VoiceChoiceDraw.swift", "Present/LicenseDraw.swift", "Present/ScreenRecordingDraw.swift", "Present/DriveAutonomyDraw.swift", "Present/NotchPlaceDraw.swift", "Present/PointingKeysDraw.swift", "Present/ChatShortcutDraw.swift", "Present/ProviderDraw.swift", "Present/MusicSourceDraw.swift", "Present/CardStyleDraw.swift", "Present/PointerBuddyDraw.swift", "Present/NotchOpenDraw.swift", "Present/HaloLightDraw.swift", "Present/HomeCardsDraw.swift", "Present/NotchLightsDraw.swift", "Present/TopBarTabsDraw.swift", "Present/CueSoundsDraw.swift", "Present/DictationSetupDraw.swift", "Present/VoiceCuesDraw.swift", "Present/DayToDayDraw.swift", "Present/PrompterSetupDraw.swift", "Present/BrowserAgentDraw.swift", "Present/PolyglotSetupDraw.swift", "Present/KeepAwakeSetupDraw.swift", "Present/FlingSetupDraw.swift", "Present/TilingSetupDraw.swift", "Present/CodingSetupDraw.swift", "Present/NotifySetupDraw.swift", "Present/ReceiveSetupDraw.swift", "Present/BeamerSetupDraw.swift", "Present/CaptionSetupDraw.swift", "Present/SoundEventsDraw.swift", "Present/OtherAppsDraw.swift", "Present/HomeStylesDraw.swift", "Present/WeatherPlaceDraw.swift", "Present/InsomniaSetupDraw.swift", "Present/DictationModeDraw.swift", "Present/VoiceGlowDraw.swift", "Present/DictationRecordDraw.swift", "Present/AgentNudgeDraw.swift", "Present/HomeFrameDraw.swift", "Present/ScreenCornerDraw.swift", "Present/NotchCloseDraw.swift", "Present/EverydayLightsDraw.swift", "Present/HaloArmDraw.swift", "Present/MusicLightsDraw.swift", "Present/RunningCardDraw.swift", "Present/VoiceStyleDraw.swift", "Present/LockChimeDraw.swift", "Present/FacePresenceSetDraw.swift", "Present/ResearchSetupDraw.swift", "Present/ScribeSetupDraw.swift", "Present/LanguagePackDraw.swift", "Present/SpeakerSetupDraw.swift", "Present/AccessSetDraw.swift", "Present/ExtraSoundsDraw.swift", "Present/HudExtrasDraw.swift", "Present/WavesSetupDraw.swift", "Present/NotchlessDraw.swift", "Present/HomeBackdropDraw.swift", "Present/DictationSoundDraw.swift", "Present/DictationKeepDraw.swift", "Present/GrantSetDraw.swift", "Present/JevSetupDraw.swift", "Present/PickerSetupDraw.swift", "Present/DefaultAgentDraw.swift", "Present/LocalAccessDraw.swift", "Present/FastPathDraw.swift", "Present/FlickSetupDraw.swift", "Present/HaloEntranceDraw.swift", "Present/TalkMicDraw.swift", "Present/ExplainSetupDraw.swift", "Present/ProactiveSetupDraw.swift", "Present/ScriptSetupDraw.swift", "Present/OfferSetupDraw.swift", "Present/ShareSetupDraw.swift", "Present/KeywordSetupDraw.swift", "Present/BannerSetupDraw.swift", "Present/FeedbackSetupDraw.swift", "Present/DictateSwitchDraw.swift", "Present/ArrivalLightsDraw.swift", "Present/HaloWashDraw.swift", "Present/BandSetupDraw.swift", "Present/HaloMeasureDraw.swift", "Present/TilingGapDraw.swift", "Present/HotspotSetupDraw.swift", "Present/HomeLaterDraw.swift", "Present/VoiceKeyDraw.swift", "Present/UpdateSetupDraw.swift", "Present/VoiceTuneDraw.swift", "Present/DictateHearDraw.swift", "Present/CommandSetupDraw.swift", "Present/NotchFitDraw.swift", "Present/QuietSetupDraw.swift", "Present/FreezeSetupDraw.swift", "Present/AskWordsDraw.swift", "Present/LeftOutDraw.swift", "Present/SeparateBrowserDraw.swift", "Present/VocabSetupDraw.swift", "Present/ExplainHearDraw.swift", "Present/PointTrailDraw.swift", "Present/TalkSightDraw.swift", "Present/DrawnSizeDraw.swift", "Present/PointRouteDraw.swift", "Present/CompanionDraw.swift", "Present/GatewayDraw.swift", "Present/ChatModelDraw.swift", "Present/KokoroSetupDraw.swift", "Present/CloudVoiceDraw.swift", "Present/FlingPeerDraw.swift", "Present/VisualReadyDraw.swift", "Present/ShowMeDraw.swift", "Present/LivesDraw.swift", "Present/TalkHoldDraw.swift", "Present/ExtraKeyDraw.swift", "Present/TodoSetupDraw.swift", "Present/BrainSetupDraw.swift", "Present/AgentFinishDraw.swift", "Present/ExtraOfferDraw.swift", "Present/HookShowDraw.swift", "Present/RecordlyExportDraw.swift", "Present/PasteSetupDraw.swift", "Present/PolyglotChordDraw.swift", "Present/AwakeHoldDraw.swift", "Present/LiveTouchDraw.swift", "Present/PointerGlideDraw.swift", "Present/RoutineListDraw.swift", "Present/RecordlyCaptureDraw.swift", "Present/AnswerPathDraw.swift", "Present/AskFinishDraw.swift", "Present/ShareSeenDraw.swift", "Present/ModelCapDraw.swift", "Present/FocusLengthDraw.swift", "Present/PlaybackModeDraw.swift", "Present/ReminderListDraw.swift", "Present/ClipboardFilterDraw.swift", "Present/ChromeLinkDraw.swift", "Present/MemoryLearnDraw.swift", "Present/ChatHubDraw.swift", "Present/CalendarPageDraw.swift", "Present/ShelfStackDraw.swift", "Present/OpenPageDraw.swift", "Present/TodoShownDraw.swift", "Present/FocusClockDraw.swift", "Present/QuickTodoDraw.swift", "Present/PrompterRollDraw.swift", "Present/FlingNearbyDraw.swift", "Present/PrompterWindowDraw.swift", "Present/TeachYouDraw.swift", "Present/ChatPaneDraw.swift", "Present/LyricShowDraw.swift", "Present/UsageMeterDraw.swift", "Present/PolyglotBarDraw.swift", "Present/ExtraModeDraw.swift", "Present/StickyBoardDraw.swift", "Present/BandLiveDraw.swift", "Present/MusicHoldDraw.swift", "Present/AlertMirrorDraw.swift", "Present/ChimeLoudDraw.swift", "Present/ClipSearchDraw.swift", "Present/RecordlyScreenDraw.swift", "Present/CalendarGridDraw.swift", "Present/WavesLiveDraw.swift", "Present/LearnedBoardDraw.swift", "Present/ChatSearchDraw.swift", "Present/WeatherPageDraw.swift", "Present/HomeNoteDraw.swift", "Present/AgentWorkDraw.swift", "Present/DictationListDraw.swift", "Present/TodoLineDraw.swift", "Present/MeetingListDraw.swift", "Present/TileLayoutDraw.swift", "Present/AwakeRunDraw.swift", "Present/DayEventsDraw.swift", "Present/ReminderCountDraw.swift", "Present/ShelfMediaDraw.swift", "Present/PairListDraw.swift", "Present/RoutineHistoryDraw.swift", "Present/ClipKindsDraw.swift", "Present/AlertGroupsDraw.swift", "Present/MemoryPagesDraw.swift", "Present/RecordlyButtonDraw.swift", "Present/NewChatFormDraw.swift", "Present/UsageCardsDraw.swift", "Present/FolderScopeDraw.swift", "Present/SessionReplyDraw.swift", "Present/TrackPlaceDraw.swift", "Present/MeetingNotesDraw.swift", "Present/WorldClockCardDraw.swift", "Present/NotchShapeDraw.swift", "Present/BrainTodayDraw.swift", "Present/ClipTextDraw.swift", "Present/CalendarSideDraw.swift", "Present/ScribeNoticeDraw.swift", "Present/TodayListDraw.swift", "Present/WeatherAirDraw.swift", "Present/AgentListDraw.swift", "Present/DictationShownDraw.swift", "Present/ScriptPreviewDraw.swift", "Present/AgendaCardDraw.swift", "Present/HourStripDraw.swift", "Present/FocusRingDraw.swift", "Present/WeekStripDraw.swift", "Present/MusicButtonsDraw.swift", "Present/DayRowDraw.swift", "Present/UpNextDraw.swift", "Present/MonthCardDraw.swift", "Present/ShelfGridDraw.swift", "Present/TodoMicDraw.swift", "Present/SourceChipDraw.swift", "Present/ReminderLineDraw.swift", "Present/FeelsCardDraw.swift", "Present/NextCardDraw.swift", "Present/RecordlyClockDraw.swift", "Present/ScribeEndDraw.swift", "Present/WindCardDraw.swift", "Present/ClockCardDraw.swift", "Present/MusicCardDraw.swift", "Present/FocusCardDraw.swift", "Present/SummaryCardDraw.swift", "Present/BatteryCardDraw.swift", "Present/CountCardDraw.swift", "Present/AgentCardDraw.swift", "Present/ApprovalCardDraw.swift", "Present/ZoneDayDraw.swift", "Present/CalendarAddDraw.swift", "Present/TodoNoticeDraw.swift", "Present/ScribeStageDraw.swift", "Present/ClosedWingDraw.swift", "Present/RecordlyBannerDraw.swift", "Present/ShelfDropDraw.swift", "Present/ChatLineDraw.swift", "Present/TabRowDraw.swift", "Present/DictationChipDraw.swift", "Present/WavesHintDraw.swift", "Present/RecordlyChipDraw.swift", "Present/PolyglotBannerDraw.swift", "Present/AwakeMenuDraw.swift", "Present/ChatLinkDraw.swift", "Present/TilingAccessDraw.swift", "Present/ScribeLineDraw.swift", "Present/AwakeStatusDraw.swift", "Present/RoutineWhenDraw.swift", "Present/MemoryBannerDraw.swift", "Present/BandShapeDraw.swift", "Present/ContinuityButtonDraw.swift", "Present/RecordlyClipDraw.swift", "Present/ClipboardPageDraw.swift", "Present/VolumeMarkDraw.swift", "Present/PrompterPlayDraw.swift", "Present/FocusButtonDraw.swift", "Present/MemoryReviewDraw.swift", "Present/AlertButtonDraw.swift", "Present/RoutineEngineDraw.swift", "Present/AwakeSideDraw.swift", "Present/RecordlyNewDraw.swift", "Present/ScribeSpeakerDraw.swift", "Present/MusicOpenDraw.swift", "Present/ShelfSendDraw.swift", "Present/ClipboardPinDraw.swift", "Present/TodoClearDraw.swift", "Present/PrompterMoveDraw.swift", "Present/ScribeButtonDraw.swift", "Present/DictationCopyDraw.swift", "Present/FocusChipDraw.swift", "Present/TilingPauseDraw.swift", "Present/ChatMenuDraw.swift", "Present/ShelfGroupDraw.swift", "Present/BandRowDraw.swift", "Present/PrompterStartDraw.swift", "Present/ScribeDeleteDraw.swift", "Present/FlingStripDraw.swift", "Present/ScribeInputDraw.swift", "Present/ReminderButtonDraw.swift", "Present/ChatBarDraw.swift", "Present/NotchAlertDraw.swift", "Present/PrompterSlidesDraw.swift", "Present/ModeButtonDraw.swift", "Present/HomeStripDraw.swift", "Present/ReceiptButtonDraw.swift", "Present/TodoRowDraw.swift", "Present/CalendarJoinDraw.swift", "Present/TilingKeyDraw.swift", "Present/RecordlyGoDraw.swift", "Present/ShelfBrainDraw.swift", "Present/MusicScrubDraw.swift", "Present/MuteButtonDraw.swift", "Present/ChatBubbleDraw.swift", "Present/MeetingCopyDraw.swift", "Present/SessionSendDraw.swift", "Present/PolyglotButtonDraw.swift", "Present/HomeEditDraw.swift", "Present/PackButtonDraw.swift", "Present/PrompterNoteDraw.swift", "Present/RuleButtonDraw.swift", "Present/LicenseButtonDraw.swift", "Present/BandStopDraw.swift", "Present/ChatFixDraw.swift", "Present/VoiceDesignDraw.swift", "Present/BrowserButtonDraw.swift", "Present/AccountButtonDraw.swift", "Present/HotspotButtonDraw.swift", "Present/VoiceTryDraw.swift", "Present/BeamerPauseDraw.swift", "Present/CloudKeyDraw.swift", "Present/SpeechKeyDraw.swift", "Present/ModeWriteDraw.swift", "Present/PolyglotAppDraw.swift", "Present/LabsButtonDraw.swift", "Present/VocabButtonDraw.swift", "Present/MicTestDraw.swift", "Present/NetButtonDraw.swift", "Present/PermButtonDraw.swift", "Present/BeatButtonDraw.swift", "Present/EnrollButtonDraw.swift", "Present/LaunchButtonDraw.swift", "Present/HintButtonDraw.swift", "Present/StickyButtonDraw.swift", "Present/CatalogButtonDraw.swift", "Present/RetryButtonDraw.swift", "Present/RunButtonDraw.swift", "Present/MeetButtonDraw.swift", "Present/FlatButtonDraw.swift", "Present/FolderButtonDraw.swift", "Present/HistButtonDraw.swift", "Present/WindowButtonDraw.swift", "Present/ClipButtonDraw.swift", "Present/DropButtonDraw.swift", "Present/BeamButtonDraw.swift", "Present/BellButtonDraw.swift", "Present/AppsButtonDraw.swift", "Present/UndoButtonDraw.swift", "Present/SeatButtonDraw.swift", "Present/MarkButtonDraw.swift", "Present/SceneButtonDraw.swift", "Present/NameButtonDraw.swift", "Present/ExtButtonDraw.swift", "Present/JoinButtonDraw.swift", "Present/HearButtonDraw.swift", "Present/PanelButtonDraw.swift", "Present/AddButtonDraw.swift", "Present/CardButtonDraw.swift", "Present/SideButtonDraw.swift", "Present/ConfirmButtonDraw.swift", "Present/NotesButtonDraw.swift", "Present/PageButtonDraw.swift", "Present/ShotButtonDraw.swift", "Present/MemoryButtonDraw.swift", "Present/BlockButtonDraw.swift", "Present/CamButtonDraw.swift", "Present/EventButtonDraw.swift", "Present/AssignButtonDraw.swift", "Present/TabButtonDraw.swift", "Present/LoopButtonDraw.swift", "Present/TeachButtonDraw.swift", "Present/KeepButtonDraw.swift", "Present/LogButtonDraw.swift", "Present/DayButtonDraw.swift", "Present/DrawButtonDraw.swift", "Present/JevButtonDraw.swift", "Present/YouButtonDraw.swift", "Present/ModelButtonDraw.swift", "Present/WakeButtonDraw.swift", "Present/WipeButtonDraw.swift", "Present/JevKeyDraw.swift", "Present/VaultButtonDraw.swift", "Present/LimitButtonDraw.swift", "Present/ChimeButtonDraw.swift", "Present/AddRoutineDraw.swift", "Present/UseButtonDraw.swift", "Present/SizeButtonDraw.swift", "Present/NoteButtonDraw.swift", "Present/AboutButtonDraw.swift", "Present/EngineButtonDraw.swift", "Present/WikiButtonDraw.swift", "Present/ModeRowDraw.swift", "Present/NoticeButtonDraw.swift", "Present/MemoryBarDraw.swift", "Present/TalkButtonDraw.swift", "Present/ConnButtonDraw.swift", "Present/VaultSendDraw.swift", "Present/AllowRowDraw.swift", "Present/LookButtonDraw.swift", "Present/DateAllowDraw.swift", "Present/CuePlayDraw.swift", "Present/DiskAllowDraw.swift", "Present/AgentPickDraw.swift", "Present/VerdictButtonDraw.swift", "Present/HomeCardDraw.swift", "Present/AgentRowDraw.swift", "Present/PaceButtonDraw.swift", "Present/GraphButtonDraw.swift", "Present/LlmButtonDraw.swift", "Present/InstallButtonDraw.swift", "Present/ForgetButtonDraw.swift", "Present/HookButtonDraw.swift", "Present/ExportChipDraw.swift", "Present/DeskButtonDraw.swift", "Present/LangButtonDraw.swift", "Present/MacButtonDraw.swift", "Present/TwinButtonDraw.swift", "Present/DirectButtonDraw.swift", "Present/ScriptButtonDraw.swift", "Present/RelateButtonDraw.swift", "Present/OrbitButtonDraw.swift", "Present/ResetButtonDraw.swift", "Present/SourceButtonDraw.swift", "Present/WarnButtonDraw.swift", "Present/ProbeButtonDraw.swift", "Present/KokoroButtonDraw.swift", "Present/GearButtonDraw.swift", "Present/WordButtonDraw.swift", "Present/LearnUndoDraw.swift", "Present/HoldButtonDraw.swift", "Present/PastButtonDraw.swift", "Present/MurmurButtonDraw.swift", "Present/PitchButtonDraw.swift", "Present/RestartButtonDraw.swift", "Present/SealButtonDraw.swift", "Present/PopButtonDraw.swift", "Present/DoseButtonDraw.swift", "Present/BinButtonDraw.swift",
             "Explanation/ExplanationEquationGeometryBox.swift", "Explanation/ExplanationEquationGeometry.swift",
             "Present/DailyPagePickup.swift"),
        tests("ExplainShowcaseTests", "DailyPagePickupTests", "ExplainOverlayCaptureTests", "ResearchSourceDrawTests", "LocalAnswerDrawTests", "TodoListDrawTests",
              "CalendarEventDrawTests", "AgentStartDrawTests", "TodayBoardDrawTests", "RoutineSavedDrawTests",
              "MemoryKeptDrawTests", "WatchDrawTests", "TimerDrawTests", "ProjectOpenDrawTests",
              "SiteOpenDrawTests", "TranslationDrawTests", "AppLaunchDrawTests", "MediaDrawTests",
              "ResearchStartDrawTests", "AppCloseDrawTests", "TerminalOpenDrawTests", "SpotifyPlayDrawTests", "BeamerDrawTests", "FileFoundDrawTests", "ShortcutDrawTests", "ApprovalDrawTests", "ChoiceDrawTests", "StopAllDrawTests", "AgentNoteDrawTests", "ScreenSightDrawTests", "AnswerFailDrawTests", "HearDrawTests", "ThinkingDrawTests", "ActionMissDrawTests", "ControlOffDrawTests", "VolumeBlockDrawTests", "FullerAnswerDrawTests", "TimerFinishedDrawTests", "LockFailDrawTests", "DriveAccessDrawTests", "CalendarAccessDrawTests", "LeftAloneDrawTests", "ProjectMissDrawTests", "TourFailDrawTests", "ShellBlockDrawTests", "TodoMissDrawTests", "RunUnclearDrawTests", "LinkMissDrawTests", "StepMissDrawTests", "TypeSkipDrawTests", "SendSkipDrawTests", "PageStaleDrawTests", "StepLimitDrawTests", "LoopStopDrawTests", "UnsureStopDrawTests", "BadPlanDrawTests", "StuckDrawTests", "TourDoneDrawTests", "SecretFieldDrawTests", "VoiceOverDrawTests", "ReportSavedDrawTests", "MemoryUnchangedDrawTests", "NoAIDrawTests", "ResearchAskDrawTests", "EarlyStopDrawTests", "TourStopDrawTests", "NotReadyDrawTests", "TabOpenDrawTests", "AgentOffDrawTests", "DeclinedStopDrawTests", "MemoryUnreadDrawTests", "BrowserSetupDrawTests", "NoGoalDrawTests", "ClickLeftDrawTests", "TabHistoryDrawTests", "UnusableStepsDrawTests", "BeamerMissDrawTests", "CalendarFailDrawTests", "PageUntouchedDrawTests", "PointSecretDrawTests", "ReportMissDrawTests", "ScreenStaleDrawTests", "TodoDoneDrawTests", "VaultMissDrawTests", "EndpointMissDrawTests", "ScrollRangeDrawTests", "PageListDrawTests", "SwitchReadDrawTests", "ForgetAskDrawTests", "BrowserStoppedDrawTests", "KeyUnknownDrawTests", "FindMissDrawTests", "FolderMissDrawTests", "PolyglotOffDrawTests", "WentAwayDrawTests", "ClaudeToolDrawTests", "CantDirectDrawTests", "WindowMissDrawTests", "SpotifyPressDrawTests", "MenuMissDrawTests", "AskLeftDrawTests", "DocumentMissDrawTests", "PageBlockDrawTests", "TabMissDrawTests", "AssistantMissDrawTests", "NoTabDrawTests", "DocumentGoneDrawTests", "PageTargetDrawTests", "NoFieldDrawTests", "ClickOffDrawTests", "ClickMissDrawTests", "ElementMissDrawTests", "ChoiceMissDrawTests", "NotFieldDrawTests", "MissingPieceDrawTests", "FieldMissDrawTests", "NoTimerDrawTests", "ForgetMissDrawTests", "ForgotDrawTests", "ResearchBusyDrawTests", "DriveBusyDrawTests", "PresentStepsDrawTests", "NowPlayingDrawTests", "FocusSessionDrawTests", "WeatherDrawTests", "KeepAwakeDrawTests", "BatteryDrawTests", "ReminderDrawTests", "MeetingDrawTests", "NextEventDrawTests", "ClockDrawTests", "CityTimeDrawTests", "CountdownDrawTests", "DateDrawTests", "NoteDrawTests", "AgentStatusDrawTests", "TimerLeftDrawTests", "NextReminderDrawTests", "AlertStatusDrawTests", "TodoCountDrawTests", "VolumeLevelDrawTests", "BrightnessLevelDrawTests", "AgendaDrawTests", "ShelfDrawTests", "FileShelfNameTests", "RainDrawTests", "WeekDrawTests", "ClipboardCountDrawTests", "FrontAppDrawTests", "CapsLockDrawTests", "FocusRoundsDrawTests", "DictationWordsDrawTests", "RecordingStatusDrawTests", "DarkModeDrawTests", "TilingStatusDrawTests", "ScreenCountDrawTests", "EarbudsStatusDrawTests", "UsageTodayDrawTests", "PrompterDrawTests", "LidStatusDrawTests", "OutputDrawTests", "DictationLiveDrawTests", "PolyglotStatusDrawTests", "ChatCountDrawTests", "HeatDrawTests", "HeyZeusDrawTests", "FaceDrawTests", "FaceAuthDrawTests", "BeamerPlaceDrawTests", "VoiceChoiceDrawTests", "LicenseDrawTests", "ScreenRecordingDrawTests", "DriveAutonomyDrawTests", "NotchPlaceDrawTests", "PointingKeysDrawTests", "ChatShortcutDrawTests", "ProviderDrawTests", "MusicSourceDrawTests", "CardStyleDrawTests", "PointerBuddyDrawTests", "NotchOpenDrawTests", "HaloLightDrawTests", "HomeCardsDrawTests", "NotchLightsDrawTests", "TopBarTabsDrawTests", "CueSoundsDrawTests", "DictationSetupDrawTests", "VoiceCuesDrawTests", "DayToDayDrawTests", "PrompterSetupDrawTests", "BrowserAgentDrawTests", "PolyglotSetupDrawTests", "KeepAwakeSetupDrawTests", "FlingSetupDrawTests", "TilingSetupDrawTests", "CodingSetupDrawTests", "NotifySetupDrawTests", "ReceiveSetupDrawTests", "BeamerSetupDrawTests", "CaptionSetupDrawTests", "SoundEventsDrawTests", "OtherAppsDrawTests", "HomeStylesDrawTests", "WeatherPlaceDrawTests", "InsomniaSetupDrawTests", "DictationModeDrawTests", "VoiceGlowDrawTests", "DictationRecordDrawTests", "AgentNudgeDrawTests", "HomeFrameDrawTests", "ScreenCornerDrawTests", "NotchCloseDrawTests", "EverydayLightsDrawTests", "HaloArmDrawTests", "MusicLightsDrawTests", "RunningCardDrawTests", "VoiceStyleDrawTests", "LockChimeDrawTests", "FacePresenceSetDrawTests", "ResearchSetupDrawTests", "ScribeSetupDrawTests", "LanguagePackDrawTests", "SpeakerSetupDrawTests", "AccessSetDrawTests", "ExtraSoundsDrawTests", "HudExtrasDrawTests", "WavesSetupDrawTests", "NotchlessDrawTests", "HomeBackdropDrawTests", "DictationSoundDrawTests", "DictationKeepDrawTests", "GrantSetDrawTests", "JevSetupDrawTests", "PickerSetupDrawTests", "DefaultAgentDrawTests", "LocalAccessDrawTests", "FastPathDrawTests", "FlickSetupDrawTests", "HaloEntranceDrawTests", "TalkMicDrawTests", "ExplainSetupDrawTests", "ProactiveSetupDrawTests", "ScriptSetupDrawTests", "OfferSetupDrawTests", "ShareSetupDrawTests", "KeywordSetupDrawTests", "BannerSetupDrawTests", "FeedbackSetupDrawTests", "DictateSwitchDrawTests", "ArrivalLightsDrawTests", "HaloWashDrawTests", "BandSetupDrawTests", "HaloMeasureDrawTests", "TilingGapDrawTests", "HotspotSetupDrawTests", "HomeLaterDrawTests", "VoiceKeyDrawTests", "UpdateSetupDrawTests", "VoiceTuneDrawTests", "DictateHearDrawTests", "CommandSetupDrawTests", "NotchFitDrawTests", "QuietSetupDrawTests", "FreezeSetupDrawTests", "AskWordsDrawTests", "LeftOutDrawTests", "SeparateBrowserDrawTests", "VocabSetupDrawTests", "ExplainHearDrawTests", "PointTrailDrawTests", "TalkSightDrawTests", "DrawnSizeDrawTests", "PointRouteDrawTests", "CompanionDrawTests", "GatewayDrawTests", "ChatModelDrawTests", "KokoroSetupDrawTests", "CloudVoiceDrawTests", "FlingPeerDrawTests", "VisualReadyDrawTests", "ShowMeDrawTests", "LivesDrawTests", "TalkHoldDrawTests", "ExtraKeyDrawTests", "TodoSetupDrawTests", "BrainSetupDrawTests", "AgentFinishDrawTests", "ExtraOfferDrawTests", "HookShowDrawTests", "RecordlyExportDrawTests", "PasteSetupDrawTests", "PolyglotChordDrawTests", "AwakeHoldDrawTests", "LiveTouchDrawTests", "PointerGlideDrawTests", "RoutineListDrawTests", "RecordlyCaptureDrawTests", "AnswerPathDrawTests", "AskFinishDrawTests", "ShareSeenDrawTests", "ModelCapDrawTests", "FocusLengthDrawTests", "PlaybackModeDrawTests", "ReminderListDrawTests", "ClipboardFilterDrawTests", "ChromeLinkDrawTests", "MemoryLearnDrawTests", "ChatHubDrawTests", "CalendarPageDrawTests", "ShelfStackDrawTests", "OpenPageDrawTests", "TodoShownDrawTests", "FocusClockDrawTests", "QuickTodoDrawTests", "PrompterRollDrawTests", "FlingNearbyDrawTests", "PrompterWindowDrawTests", "TeachYouDrawTests", "ChatPaneDrawTests", "LyricShowDrawTests", "UsageMeterDrawTests", "PolyglotBarDrawTests", "ExtraModeDrawTests", "StickyBoardDrawTests", "BandLiveDrawTests", "MusicHoldDrawTests", "AlertMirrorDrawTests", "ChimeLoudDrawTests", "ClipSearchDrawTests", "RecordlyScreenDrawTests", "CalendarGridDrawTests", "WavesLiveDrawTests", "LearnedBoardDrawTests", "ChatSearchDrawTests", "WeatherPageDrawTests", "HomeNoteDrawTests", "AgentWorkDrawTests", "DictationListDrawTests", "TodoLineDrawTests", "MeetingListDrawTests", "TileLayoutDrawTests", "AwakeRunDrawTests", "DayEventsDrawTests", "ReminderCountDrawTests", "ShelfMediaDrawTests", "PairListDrawTests", "RoutineHistoryDrawTests", "ClipKindsDrawTests", "AlertGroupsDrawTests", "MemoryPagesDrawTests", "RecordlyButtonDrawTests", "NewChatFormDrawTests", "UsageCardsDrawTests", "FolderScopeDrawTests", "SessionReplyDrawTests", "TrackPlaceDrawTests", "MeetingNotesDrawTests", "WorldClockCardDrawTests", "NotchShapeDrawTests", "BrainTodayDrawTests", "ClipTextDrawTests", "CalendarSideDrawTests", "ScribeNoticeDrawTests", "TodayListDrawTests", "WeatherAirDrawTests", "AgentListDrawTests", "DictationShownDrawTests", "ScriptPreviewDrawTests", "AgendaCardDrawTests", "HourStripDrawTests", "FocusRingDrawTests", "WeekStripDrawTests", "MusicButtonsDrawTests", "DayRowDrawTests", "UpNextDrawTests", "MonthCardDrawTests", "ShelfGridDrawTests", "TodoMicDrawTests", "SourceChipDrawTests", "ReminderLineDrawTests", "FeelsCardDrawTests", "NextCardDrawTests", "RecordlyClockDrawTests", "ScribeEndDrawTests", "WindCardDrawTests", "ClockCardDrawTests", "MusicCardDrawTests", "FocusCardDrawTests", "SummaryCardDrawTests", "BatteryCardDrawTests", "CountCardDrawTests", "AgentCardDrawTests", "ApprovalCardDrawTests", "ZoneDayDrawTests", "CalendarAddDrawTests", "TodoNoticeDrawTests", "ScribeStageDrawTests", "ClosedWingDrawTests", "RecordlyBannerDrawTests", "ShelfDropDrawTests", "ChatLineDrawTests", "TabRowDrawTests", "DictationChipDrawTests", "WavesHintDrawTests", "RecordlyChipDrawTests", "PolyglotBannerDrawTests", "AwakeMenuDrawTests", "ChatLinkDrawTests", "TilingAccessDrawTests", "ScribeLineDrawTests", "AwakeStatusDrawTests", "RoutineWhenDrawTests", "MemoryBannerDrawTests", "BandShapeDrawTests", "ContinuityButtonDrawTests", "RecordlyClipDrawTests", "ClipboardPageDrawTests", "VolumeMarkDrawTests", "PrompterPlayDrawTests", "FocusButtonDrawTests", "MemoryReviewDrawTests", "AlertButtonDrawTests", "RoutineEngineDrawTests", "AwakeSideDrawTests", "RecordlyNewDrawTests", "ScribeSpeakerDrawTests", "MusicOpenDrawTests", "ShelfSendDrawTests", "ClipboardPinDrawTests", "TodoClearDrawTests", "PrompterMoveDrawTests", "ScribeButtonDrawTests", "DictationCopyDrawTests", "FocusChipDrawTests", "TilingPauseDrawTests", "ChatMenuDrawTests", "ShelfGroupDrawTests", "BandRowDrawTests", "PrompterStartDrawTests", "ScribeDeleteDrawTests", "FlingStripDrawTests", "ScribeInputDrawTests", "ReminderButtonDrawTests", "ChatBarDrawTests", "NotchAlertDrawTests", "PrompterSlidesDrawTests", "ModeButtonDrawTests", "HomeStripDrawTests", "ReceiptButtonDrawTests", "TodoRowDrawTests", "CalendarJoinDrawTests", "TilingKeyDrawTests", "RecordlyGoDrawTests", "ShelfBrainDrawTests", "MusicScrubDrawTests", "MuteButtonDrawTests", "ChatBubbleDrawTests", "MeetingCopyDrawTests", "SessionSendDrawTests", "PolyglotButtonDrawTests", "HomeEditDrawTests", "PackButtonDrawTests", "PrompterNoteDrawTests", "RuleButtonDrawTests", "LicenseButtonDrawTests", "BandStopDrawTests", "ChatFixDrawTests", "VoiceDesignDrawTests", "BrowserButtonDrawTests", "AccountButtonDrawTests", "HotspotButtonDrawTests", "VoiceTryDrawTests", "BeamerPauseDrawTests", "CloudKeyDrawTests", "SpeechKeyDrawTests", "ModeWriteDrawTests", "PolyglotAppDrawTests", "LabsButtonDrawTests", "VocabButtonDrawTests", "MicTestDrawTests", "NetButtonDrawTests", "PermButtonDrawTests", "BeatButtonDrawTests", "EnrollButtonDrawTests", "LaunchButtonDrawTests", "HintButtonDrawTests", "StickyButtonDrawTests", "CatalogButtonDrawTests", "RetryButtonDrawTests", "RunButtonDrawTests", "MeetButtonDrawTests", "FlatButtonDrawTests", "FolderButtonDrawTests", "HistButtonDrawTests", "WindowButtonDrawTests", "ClipButtonDrawTests", "DropButtonDrawTests", "BeamButtonDrawTests", "BellButtonDrawTests", "AppsButtonDrawTests", "UndoButtonDrawTests", "SeatButtonDrawTests", "MarkButtonDrawTests", "SceneButtonDrawTests", "NameButtonDrawTests", "ExtButtonDrawTests", "JoinButtonDrawTests", "HearButtonDrawTests", "PanelButtonDrawTests", "AddButtonDrawTests", "CardButtonDrawTests", "SideButtonDrawTests", "ConfirmButtonDrawTests", "NotesButtonDrawTests", "PageButtonDrawTests", "ShotButtonDrawTests", "MemoryButtonDrawTests", "BlockButtonDrawTests", "CamButtonDrawTests", "EventButtonDrawTests", "AssignButtonDrawTests", "TabButtonDrawTests", "LoopButtonDrawTests", "TeachButtonDrawTests", "KeepButtonDrawTests", "LogButtonDrawTests", "DayButtonDrawTests", "DrawButtonDrawTests", "JevButtonDrawTests", "YouButtonDrawTests", "ModelButtonDrawTests", "WakeButtonDrawTests", "WipeButtonDrawTests", "JevKeyDrawTests", "VaultButtonDrawTests", "LimitButtonDrawTests", "ChimeButtonDrawTests", "AddRoutineDrawTests", "UseButtonDrawTests", "SizeButtonDrawTests", "NoteButtonDrawTests", "AboutButtonDrawTests", "EngineButtonDrawTests", "WikiButtonDrawTests", "ModeRowDrawTests", "NoticeButtonDrawTests", "MemoryBarDrawTests", "TalkButtonDrawTests", "ConnButtonDrawTests", "VaultSendDrawTests", "AllowRowDrawTests", "LookButtonDrawTests", "DateAllowDrawTests", "CuePlayDrawTests", "DiskAllowDrawTests", "AgentPickDrawTests", "VerdictButtonDrawTests", "HomeCardDrawTests", "AgentRowDrawTests", "PaceButtonDrawTests", "GraphButtonDrawTests", "LlmButtonDrawTests", "InstallButtonDrawTests", "ForgetButtonDrawTests", "HookButtonDrawTests", "ExportChipDrawTests", "DeskButtonDrawTests", "LangButtonDrawTests", "MacButtonDrawTests", "TwinButtonDrawTests", "DirectButtonDrawTests", "ScriptButtonDrawTests", "RelateButtonDrawTests", "OrbitButtonDrawTests", "ResetButtonDrawTests", "SourceButtonDrawTests", "WarnButtonDrawTests", "ProbeButtonDrawTests", "KokoroButtonDrawTests", "GearButtonDrawTests", "WordButtonDrawTests", "LearnUndoDrawTests", "HoldButtonDrawTests", "PastButtonDrawTests", "MurmurButtonDrawTests", "PitchButtonDrawTests", "RestartButtonDrawTests", "SealButtonDrawTests", "PopButtonDrawTests", "DoseButtonDrawTests", "BinButtonDrawTests"),
    ),
    "recordly-geometry": (
        core("BuddyVisibility.swift", "Present/CompanionMotionBox.swift", "Recordly/RecordlyCursorFollowPath.swift", "Recordly/RecordlyCursorSmoother.swift",
             "Recordly/RecordlyCursorLog.swift", "Recordly/RecordlyZoomRegions.swift", "Recordly/RecordlyExportPlan.swift",
             "Recordly/RecordlyExportSettings.swift", "Recordly/RecordlyExportFormatBox.swift",
             "Recordly/RecordlyEditOps.swift", "Recordly/RecordlyMonitorPreview.swift",
             "Present/CoordinateMapper.swift", "Overlay/GuidanceCoordinateContract.swift",
             "TopBar/MotionTokens.swift", "TopBar/GlanceTopBar.swift",
             "TopBar/TopBarHeaderChrome.swift", "TopBar/SettingsWindowPlacement.swift",
             "TopBar/SurfaceAffordance.swift"),
        tests("RecordlyCursorFollowTests", "RecordlyExportPlanTests", "Wave4RecordlyEditTests",
              "RecordlyMonitorPreviewTests", "TopBarHeaderChromeTests", "SurfaceAffordanceTests",
              "RecordlyHardeningTests"),
    ),
    "pointing": (
        core("Explanation/ExplanationProtocol.swift", "Explanation/ExplanationReducer.swift",
             "Explanation/ExplanationModel3D.swift", "Explanation/ExplanationModelReducer.swift",
             "Explanation/ExplanationModelWire.swift", "Explanation/ExplanationRecipes.swift",
             "Explanation/ExplanationModelMotion.swift",
             "Explanation/ExplanationStream.swift", "Explanation/ExplanationCompletionStream.swift",
             "Explanation/ExplanationAnthropicStream.swift", "Explanation/ExplanationCoordinates.swift",
             "Explanation/ExplanationChartMath.swift", "Pointing/PointingCardAnchors.swift", "Shortcut.swift", "Present/SpatialTrail.swift", "Present/CoordinateMapper.swift",
             "BuddyVisibility.swift", "Present/CompanionMotion.swift", "Present/CompanionMotionBox.swift",
             "Present/CompanionPointing.swift",
             "KeyFacts.swift", "Pointing/PointingKeyGesture.swift", "Pointing/PointingSession.swift",
             "Pointing/PointerGuidePlan.swift", "Pointing/PointerGuideCaption.swift",
             "Pointing/PointingProposal.swift", "Pointing/PointingActionTools.swift",
             "Pointing/PointingActionToolsBox.swift", "Mac/DrivePlan.swift", "Mac/MacActionNumbers.swift",
             "Mac/AXSnapshot.swift", "Mac/AXSnapshotBox.swift", "Mac/AXSnapshotRefBox.swift", "JSONValue.swift", "Pointing/PointingTrace.swift",
             "Pointing/PointingContext.swift", "Pointing/PointingSceneResolver.swift",
             "Pointing/PointingProviderSelection.swift", "Pointing/PointingSpeechAlignment.swift",
             "ChatHotkey.swift", "Pointing/PointingStrokeTargeting.swift", "Pointing/PointingDeixis.swift",
             "Pointing/PointingStaleTarget.swift", "Pointing/PointingShortcutConflicts.swift", "Pointing/ShowMeKey.swift",
             "Pointing/PointingInkTrail.swift", "Pointing/PointingInkTrailBox.swift", "Pointing/PointingInkVariant.swift", "Pointing/PointingTraceSpans.swift",
             "Pointing/MarkLayout.swift", "Present/PlayDemoScript.swift", "Present/PresentCard.swift",
             "Pointing/SpokenPointingAsk.swift", "Pointing/PointingRingFallback.swift"),
        tests("PointingKeyGestureTests", "PointingSessionTests", "PointerGuidePlanTests",
              "PointerGuideCaptionTests", "PointingProposalValidationTests", "PointingProposalOfferTests",
              "PointingTraceTests", "PointingCoordinateTests",
              "ExplanationProtocolV2Tests", "ExplanationProtocolV3Tests", "PointingCardAnchorsTests", "PointingProviderTests", "PointingStrokeTargetingTests", "PointingDeixisTests",
              "PointingStaleTargetTests", "ShortcutConflictsPointingTests", "PointingInkTrailTests", "PointingInkVariantTests",
              "PointingTraceSpansTests", "PointingRobustnessTests", "PointingOverlayGeometryTests", "ShowMeKeyTests",
              "MarkLayoutTests", "PlayDemoScriptTests", "PresentCardShownTests", "SpokenPointingAskTests",
              "PointingWave3Tests"),
    ),
    "right-option-hold": (
        core("Shortcut.swift", "ChatHotkey.swift", "VoiceKey.swift", "Voice/RightOptionHold.swift", "Voice/TalkHold.swift"),
        tests("RightOptionHoldTests", "TalkHoldTests"),
    ),
    "buddy": (
        core("BuddyVisibility.swift", "Present/CompanionPointing.swift", "Present/CompanionMotion.swift", "Present/CompanionMotionBox.swift", "Present/CoordinateMapper.swift",
             "Companion/PostTaskStatusClear.swift", "Companion/MicIndicator.swift"),
        tests("CompanionPointingTests", "CompanionMotionTests", "PostTaskStatusClearTests", "MicIndicatorTests"),
    ),
    "agent-choice-dismiss": (
        core("AgentChoiceDismiss.swift", "PeerQuestionAnswerBox.swift", "JSONValue.swift", "FacePresence/FaceTemplateProof.swift",
             "Earbuds/EarbudsCuePolicy.swift", "Earbuds/EarbudsCuePolicyBox.swift",
             "Earbuds/EarbudsBattery.swift", "Earbuds/EarbudsDisplay.swift", "Earbuds/EarbudsNotchCue.swift",
             "BrowserAgent/WebAddress.swift", "BrowserAgent/BrowserAgentStepBeat.swift",
             "FacePresence/SpoofCuesBox.swift", "FacePresence/SpoofCues.swift", "FacePresence/FaceMatch.swift",
             "FacePresence/EnrollmentPlan.swift", "FacePresence/EnrollmentCoach.swift"),
        tests("AgentChoiceDismissTests", "FaceTemplateProofTests", "EarbudsCuePolicyTests", "EarbudsCuePolicyBoxTests",
              "EarbudsModeSpeechTests", "BrowserWebURLTests", "BrowserAgentStepBeatTests", "EarbudsNotchCueTests", "FaceMatchCeilingTests",
              "EnrollmentCoachTests", "WebAddressHardeningTests"),
    ),
    "wiki-relationships": (
        core("MeetingCopilot.swift", "Scribe/ScribeCapture.swift", "Scribe/ScribeNotes.swift", "Scribe/ScribeNotesLineBox.swift",
             "Scribe/ScribeTranscript.swift", "Scribe/ScribeSourceLabelBox.swift", "Scribe/ScribeSpeakerBookModel.swift",
             "Scribe/ScribeBindNameBox.swift", "Scribe/ScribeConfirmedNameBox.swift", "Scribe/ScribeSession.swift", "Scribe/ScribeRecapNavigation.swift",
             "Wiki/WikiPage.swift", "Wiki/WikiCompiler.swift", "Wiki/WikiCompilerBox.swift", "Wiki/SensitiveInfoScanner.swift", "Wiki/WikiRelationships.swift", "Wiki/WikiGraph.swift"),
        tests("WikiRelationshipsTests", "ScribeRecapNavigationTests", "WikiGraphTests"),
    ),
    # Egress scrub: pure Foundation. The request choke point and its tests (BrainRequestEgressTests) need Brain.swift
    # and run in the complete ZeusCoreTests module instead.
    "egress-scrub": (
        core("Security/SecretPatterns.swift", "Security/EgressScrubber.swift", "Security/UntrustedEnvelope.swift",
             "Security/EgressLedger.swift"),
        tests("EgressScrubberTests", "UntrustedEnvelopeTests", "EgressHardeningTests"),
    ),
    # The filter maths takes its lock from the Apple SDK, so this group runs on an Apple platform only.
    "equaliser": (
        core("Audio/EqualiserTypes.swift", "Audio/EqualiserModel.swift", "Audio/EqualiserDSP.swift",
             "Audio/EqualiserCardRules.swift", "Audio/EqualiserPolicy.swift", "Audio/EqualiserLifecycle.swift", "Audio/Spectrum.swift",
             "MeetingCopilot.swift", "Scribe/ScribeCapture.swift", "Scribe/ScribeNotes.swift", "Scribe/ScribeNotesLineBox.swift",
             "Scribe/ScribeTranscript.swift", "Scribe/ScribeSourceLabelBox.swift", "Scribe/ScribeSpeakerBookModel.swift",
             "Scribe/ScribeBindNameBox.swift", "Scribe/ScribeConfirmedNameBox.swift", "Scribe/ScribeSession.swift",
             "Scribe/ScribeLiveLogic.swift", "Intent/WakePhrase.swift",
             "Intent/Utterance.swift", "Dictation/TranscriptionEngine.swift", "ZeusPaths.swift"),
        tests("EqualiserTypesTests", "EqualiserModelTests", "EqualiserDSPTests", "EqualiserCardRulesTests",
              "EqualiserPolicyTests", "EqualiserLifecycleTests", "EqualiserConsentTests"),
    ),
    # Foundation only. The desk decides volume, route and mute words. The writer talks to a port.
    # It does not open a device. The notch rows take their words from the readout.
    "sound-desk": (
        core("TopBar/SoundDesk.swift", "TopBar/SoundDeskWriter.swift"),
        tests("SoundDeskTests", "SoundDeskWriterTests"),
    ),
    # Foundation only. Three meter rows from a reading. No sample, graph, fan or network.
    "machine-glance": (
        core("MenuBar/MenuBarMeters.swift", "TopBar/MachineGlance.swift"),
        tests("MachineGlanceTests"),
    ),
    # Foundation only. The desk decides per-display level and shade. It does not read a screen.
    "display-desk": (
        core("TopBar/DisplayDesk.swift"),
        tests("DisplayDeskTests"),
    ),
    # Foundation only. Words for a supplied color. No screen read.
    "color-words": (
        core("TopBar/ColorWords.swift"),
        tests("ColorWordsTests"),
    ),
    "chimes": (
        core("Chime/ChimeSession.swift", "Chime/ChimeSettings.swift", "Chime/ChimeFilePathBox.swift",
             "Chime/ChimeSoundResolver.swift", "Chime/ChimeTone.swift", "Chime/ChimeFileAccess.swift", "Chime/FinishChimeGate.swift"),
        tests("ChimeTests", "FinishChimeGateTests"),
    ),
    # Foundation only. Snippets and link cleaning. No pasteboard and no network.
    "text-tools": (
        core("TopBar/SnippetDesk.swift", "TopBar/LinkClean.swift"),
        tests("SnippetDeskTests", "LinkCleanTests"),
    ),
    # Command-hold Murmur cue: keep the Classic stereo image, trim the pad, and drop DC bias.
    "murmur-listen": (
        core("DictationBehavior.swift", "Dictation/DictationFlow.swift", "Dictation/MurmurHoldCue.swift",
             "Dictation/MurmurHoldPolish.swift", "Sound/DictationCue.swift", "Sound/SoundCatalog.swift",
             "Voice/TalkHold.swift"),
        tests("MurmurHoldPolishTests", "TalkHoldTests"),
        ["Sources/Zeus/Sounds/StartClassic.m4a", "Sources/Zeus/Sounds/StopClassic.m4a"],
    ),
    # Foundation only. Pure utility policies (equaliser boost persistence, clipboard auto-clear,
    # window fill toggle, music blocker, sleep bluetooth, display DDC/shade, telemetry alerts,
    # command bar, dock, mouse, finder, maintenance).
    "mac-utilities": (
        core("Shortcut.swift",
             "Audio/EqualiserTypes.swift", "Audio/EqualiserModel.swift", "TopBar/SoundDesk.swift",
             "Tiling/TileAction.swift", "Tiling/TileKeybind.swift", "Tiling/TileConfig.swift",
             "Tiling/TileTree.swift", "Tiling/TileFrames.swift", "Tiling/TileDisplay.swift",
             "Tiling/TileOps.swift", "Tiling/WindowFillPolicy.swift",
             "TopBar/DisplayDesk.swift", "TopBar/DisplayDeskShadePolicy.swift", "TopBar/LinkClean.swift",
             "TopBar/ClipboardAutoClear.swift", "TopBar/MusicLaunchBlocker.swift",
             "Insomnia/SleepBluetoothPolicy.swift", "TopBar/FanControlPolicy.swift",
             "TopBar/SystemTelemetryAlerts.swift", "TopBar/KeepAwakeTriggersPolicy.swift",
             "Permissions/PermissionAuditPolicy.swift",
             "TopBar/CommandBarEngine.swift", "TopBar/QuickUtilitiesCore.swift",
             "TopBar/DockUtilityPolicy.swift", "TopBar/MouseUtilityTransform.swift",
             "TopBar/KeyboardUtilityPolicies.swift", "TopBar/WindowUtilitiesPolicies.swift",
             "TopBar/FinderUtility.swift", "TopBar/MaintenanceModels.swift",
             "TopBar/AudioPriorityPolicy.swift",
             "TopBar/WallpaperPolicy.swift", "TopBar/ConnectedDevicesPolicy.swift",
             "TopBar/NotchWaveBPolicies.swift", "TopBar/UtilityHubPolicy.swift",
             "TopBar/Wave3UtilitiesPolicies.swift", "UsageLimits.swift",
             "TopBar/ColorWords.swift", "TopBar/CaptureEditorPolicy.swift", "TopBar/MediaToolsPolicy.swift"),
        tests("Wave4UtilitiesTests", "Wave5UtilitiesTests", "Wave1RustUtilitiesTests", "Wave2UtilitiesTests", "Wave3UtilitiesTests", "Wave4CaptureMediaTests", "Wave5AppManagementTests", "WaveBUtilitiesTests", "TilingGeometryHardeningTests"),
    ),
    # Foundation + POSIX socket/MCP framing. Pure CLI parsing, CLIGate rules, MCP JSON-RPC 2.0 server,
    # Gemini CLI settings.json MCP registration, and ~/.gemini/.env key parsing.
    "pocket-jarvis": (
        core("ZeusCommand.swift", "ZeusCommandBox.swift", "DebugAudioPath.swift", "DebugAudioPathBox.swift",
             "DebugSubcommandCatalog.swift", "CLIGate.swift", "PeerBinaryRule.swift", "PeerCredentials.swift",
             "PeerSigning.swift", "UnixSocket.swift", "ZeusPaths.swift", "Keychain/KeychainStore.swift",
             "JSONValue.swift", "BrowserAgent/BrowserUseProtocol.swift", "MCP/ZeusControlMCP.swift",
             "HookEnvelope.swift", "AgentHooks.swift", "AgentHealth.swift", "AgentHealthBox.swift",
             "AgentCards.swift", "AgentCardsBox.swift", "CompletionSummaryBox.swift", "ClientInputPolicy.swift",
             "Terminal/TerminalLaunch.swift", "Terminal/TerminalLaunchBox.swift", "Terminal/ShellQuote.swift",
             "Intent/AppMatcher.swift", "UsageLimits.swift", "ModelRouter.swift", "ModelCap.swift",
             "Connections/AnyLLMEndpointPolicy.swift", "Brain/OpenAICompat.swift", "Brain/OpenAICompatLineBox.swift",
             "Connections/AIProviders.swift", "Connections/AIConnectFlow.swift"),
        tests("CLIGateTests", "GeminiPocketJarvisTests"),
    ),
    # Foundation only. Screenshot walkthrough verification, synthetic AX and UI-state observations,
    # approval gates, scene snapshots, and the memory, job, and routine records.
    # No overlay, capture, microphone, network, live Accessibility, or Totos run.
    "assistant-guidance": (
        core("Walkthrough/WalkthroughMachine.swift", "Walkthrough/WalkthroughAXVerifier.swift",
             "Walkthrough/WalkthroughAXVerifiedAdvance.swift",
             "Walkthrough/WalkthroughPaths.swift", "TopBar/GlanceTopBar.swift", "TopBar/MotionTokens.swift",
             "Policy/PolicyEngine.swift", "Policy/ApprovalLedger.swift",
             "Persistence/SceneSnapshotStore.swift", "Persistence/AssistantMemoryGate.swift",
             "Persistence/AssistantJobLedger.swift", "Persistence/AssistantRoutineGate.swift",
             "Persistence/GuidancePrivacyLog.swift",
             "UserMemory.swift", "Intent/Utterance.swift", "Intent/WakePhrase.swift", "ZeusPaths.swift"),
        tests("WalkthroughMachineTests", "WalkthroughAXVerifierTests", "WalkthroughAXVerifiedAdvanceTests", "WalkthroughPathTests", "PolicyEngineTests", "SceneSnapshotStoreTests",
              "AssistantRecordsTests", "AssistantLedgerHardeningTests"),
    ),
    # HeyClicky-like delivery record: matrix, budgets, parity refusal, and the clock seam.
    # Pull 947's voice-visual package and pull 949's guidance package landed on main.
    # Each stays in its own group. This package does not copy them. The other sibling protocol files stay out.
    "assistant-delivery": (
        core("Explanation/FixturePlaybackClock.swift",
             "Assistant/AssistantProductFlags.swift", "Assistant/AssistantClockBridge.swift",
             "Assistant/AssistantTimingBudget.swift", "Assistant/AssistantParityStudy.swift",
             "Assistant/AssistantBuildingBlocks.swift", "Assistant/AssistantPhasePlan.swift",
             "Assistant/AssistantProductMatrix.swift", "Assistant/AssistantProductMatrixDocument.swift",
             "Assistant/AssistantMeasurementHook.swift", "Assistant/AssistantDeliveryHarness.swift"),
        tests("AssistantDeliveryHarnessTests"),
    ),
    # Weather page facts and the Home agenda list. Foundation only. No fetch and no notch window.
    "weather-agenda-bar": (
        core("TopBar/Weather.swift", "TopBar/WeatherAgendaBarLayout.swift"),
        tests("WeatherAgendaBarLayoutTests"),
    ),
    # Voice ID: the voiceprint, the threshold and verdict, the speech-seconds gate and the enrolment plan, plus how a
    # verdict reaches a spoken approval. Foundation only. Synthetic vectors and generated tones: no model, no microphone.
    "voice-id": (
        core("VoiceID/VoicePrint.swift", "VoiceID/VoiceIDPolicy.swift", "VoiceID/SpeechSeconds.swift",
             "VoiceID/VoiceEnrollmentPlan.swift", "VoiceID/VoiceIDTrim.swift", "Approval/SpokenApprovalCapture.swift",
             "Approval/SpokenApprovalCaptureBox.swift"),
        tests("VoiceIDTests", "VoiceIDHardeningTests", "SpokenApprovalCaptureTests", "SpokenApprovalCaptureBoxTests"),
    ),
    # Foundation only. The approval gate for Touch ID, Optic ID, or Apple Watch. No LocalAuthentication sheet,
    # no camera, no password, and no stored biometric.
    "biometric-approval": (
        core("BiometricApproval/BiometricApproval.swift"),
        tests("BiometricApprovalTests"),
    ),
    # Local-first System One decision router, Kev endpoint/sidecar planner, Jev budget guard, and Ollama fallback.
    # Foundation + FoundationNetworking only; uses synthetic transports and in-memory stores.
    "decision": (
        core("Decision/SystemOne.swift", "Decision/JevBudget.swift", "Decision/DecisionProvider.swift",
             "Decision/OllamaDecision.swift", "Decision/KevDecision.swift",
             "Connections/AnyLLMEndpointPolicy.swift", "Keychain/KeychainStore.swift", "ZeusPaths.swift",
             "Security/SecretPatterns.swift", "Security/EgressScrubber.swift", "Security/EgressLedger.swift"),
        tests("DecisionTests", "KevDecisionTests", "DecisionHardeningTests"),
    ),
    # Optional: the Linux Foundation replaceItemAt limitation affects persistence tests here.
    "wiki": (
        core("MeetingCopilot.swift", "ZeusPaths.swift", "Scribe/ScribeCapture.swift", "Scribe/ScribeNotes.swift", "Scribe/ScribeNotesLineBox.swift",
             "Scribe/ScribeTranscript.swift", "Scribe/ScribeSourceLabelBox.swift", "Scribe/ScribeSpeakerBookModel.swift",
             "Scribe/ScribeBindNameBox.swift", "Scribe/ScribeConfirmedNameBox.swift", "Wiki/WikiPage.swift", "Wiki/WikiCompiler.swift", "Wiki/WikiCompilerBox.swift",
             "Wiki/WikiStore.swift", "Wiki/SensitiveInfoScanner.swift", "DatedAside.swift"),
        tests("WikiTests"),
    ),
}

# Darwin only, and not default groups: these files use CoreGraphics transforms and CryptoKit, which a Linux host does
# not have, so the feature map's portable checks (which list GROUPS only) never select them. On a Mac they run the pure
# face presence rules in a small package of their own, without the app, a camera or the Keychain.
DARWIN_GROUPS = {
    "face-presence": (
        core("FacePresence/LandmarkMath.swift", "FacePresence/LandmarkMathBox.swift",
             "FacePresence/FaceSelection.swift", "FacePresence/FaceSelectionBox.swift",
             "FacePresence/SpoofCues.swift", "FacePresence/SpoofCuesBox.swift",
             "FacePresence/FaceMatch.swift", "FacePresence/EnrollmentPlan.swift", "FacePresence/PresenceSampler.swift",
             "FacePresence/FaceVault.swift", "FacePresence/FacePresenceMachine.swift", "FacePresence/FacePresenceStatus.swift"),
        tests("LandmarkMathTests", "FaceSelectionTests", "SpoofCuesTests", "FaceMatchTests", "EnrollmentPlanTests",
              "PresenceSamplerTests", "FaceVaultTests", "FacePresenceMachineTests", "FacePresenceStatusTests"),
    ),
}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def section(path, start, end=None):
    """Copy exact declaration bytes; fail visibly if a boundary becomes ambiguous."""
    data = (REPO / path).read_bytes()
    text = data.decode("utf-8")
    if text.count(start) != 1 or (end is not None and text.count(end) != 1):
        raise ValueError(f"Extraction boundary missing or ambiguous in {path}")
    first = text.index(start)
    last = text.index(end, first) if end else len(text)
    content = text[first:last]
    evidence = {"source": path, "source_sha256": digest(data), "start": start,
                "end_exclusive": end or "EOF", "excerpt_sha256": digest(content.encode())}
    return content, evidence


def write_excerpts(root, group, manifest):
    pieces = []
    if group == "scribe":
        path = CORE + "Scribe/ScribeLiveLogic.swift"
        for start, end in [
            ("public enum ScribeAudioMath {", "// MARK: - Streaming resampler"),
            ("// MARK: - Call-app identification", "// MARK: - Recap notes, cloud disclosure, system-audio stall"),
            ("// MARK: - Mute evidence (fail closed)", "// MARK: - Mute evidence timeline"),
        ]:
            text, evidence = section(path, start, end)
            pieces.append(text)
            manifest["excerpts"].append(evidence)
        # The meeting-start rules read two Settings helpers; the whole file needs types this group does not carry.
        text, evidence = section(CORE + "FeatureSettings.swift", "public enum FeatureSettings {", "    // MARK: Fast path")
        pieces.append(text + "}\n")
        manifest["excerpts"].append(evidence)
        text, evidence = section(TESTS + "ScribeLiveLogicTests.swift",
                                 "    @Test func freshEvidenceIsServedAndExpiredEvidenceIsUnknown()",
                                 "    // MARK: Evidence coverage")
        manifest["excerpts"].append(evidence)
        (root / TESTS / "PortableMuteTests.swift").write_text(
            'import Foundation\nimport Testing\n@testable import ZeusCore\n'
            '@Suite("Scribe mute portable excerpts")\nstruct PortableMuteTests {\n' + text + "\n}\n")
    elif group in ("wiki", "wiki-relationships", "wiki-export"):
        text, evidence = section(CORE + "Scribe/ScribeLiveLogic.swift", "public struct ScribeMeetingRecord:",
                                 "public enum ScribeMeetingStoreError:")
        pieces.append(text)
        manifest["excerpts"].append(evidence)
        if group == "wiki-export":
            text, evidence = section(CORE + "Research/ResearchReport.swift", '    public static let vaultFolder = "ZEUS/Research"',
                                    '    /// Where the report goes:')
            pieces.append("public enum ResearchReport {\n" + text + "\n}")
            manifest["excerpts"].append(evidence)
            text, evidence = section("Sources/Zeus/Wiki/WikiMCPExport.swift",
                                     "extension MCPStdioClient: WikiExportToolClient {", "/// One user-opened selection/review transaction.")
            target = root / "Sources/MCPTransportValidation/MemoryMCPConformance.swift"
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text("import Foundation\nimport ZeusCore\n" + text)
            manifest["excerpts"].append(evidence)
    elif group == "presentation":
        for path, start, end in [
            (CORE + "ZeusTag.swift", "public struct PointTarget:", "public struct HighlightTarget:"),
            (CORE + "Present/DrawingScene.swift", "public struct MathLayout:", None),
            (CORE + "Mac/AXSnapshot.swift", "public struct AXRef:", "/// What the frontmost window looked like"),
        ]:
            text, evidence = section(path, start, end)
            pieces.append(text)
            manifest["excerpts"].append(evidence)
    elif group == "recordly-geometry":
        text, evidence = section(CORE + "Present/CompanionMotion.swift", "public struct CompanionSpring:",
                                 "/// One frame of a flight.")
        pieces.append(text)
        manifest["excerpts"].append(evidence)
        text, evidence = section(CORE + "Present/CompanionMotion.swift", "private extension CGPoint {",
                                 "private extension CompanionFlight {")
        pieces.append(text)
        manifest["excerpts"].append(evidence)
    elif group == "assistant-guidance":
        # WakePhrase calls ScribeCallDetection.appBundleID. The rest of that file is the scribe session.
        text, evidence = section(CORE + "Scribe/ScribeLiveLogic.swift", "public enum ScribeCallDetection {",
                                 "    public static func isBrowser(_ bundleID: String) -> Bool {")
        pieces.append(text + "}\n")
        manifest["excerpts"].append(evidence)
    if pieces:
        imports = ["Foundation"]
        # These exact declarations use CoreGraphics extensions on Apple SDKs.
        # Linux Foundation provides the geometry values without that module.
        if group in {"presentation", "recordly-geometry"} and manifest["platform"] == "darwin":
            imports.append("CoreGraphics")
        manifest["excerpt_imports"] = imports
        (root / CORE / "PortableExcerpts.swift").write_text("".join(f"import {name}\n" for name in imports) + "\n" + "\n".join(pieces))


def prepare(output, group, *, platform_name=None):
    if platform_name is None:
        if sys.platform.startswith("linux"):
            platform_name = "linux"
        elif sys.platform == "win32":
            platform_name = "win32"
        else:
            platform_name = sys.platform
    if platform_name not in {"linux", "darwin", "win32"}:
        raise ValueError("Portable recipe supports only linux, darwin, or win32")
    if platform_name == "win32" and group not in WINDOWS_BUILD_GROUPS:
        raise ValueError(
            f"{group} is not in the Windows build. The macOS app target and the other portable groups stay off this package."
        )
    if group in DARWIN_GROUPS and platform_name != "darwin":
        raise ValueError(f"The {group} group uses CoreGraphics and CryptoKit and runs on darwin only")
    definition = GROUPS[group] if group in GROUPS else DARWIN_GROUPS[group]
    root = output / group
    (root / CORE).mkdir(parents=True)
    (root / TESTS).mkdir(parents=True)
    manifest = {"group": group, "repository": str(REPO), "platform": platform_name, "scope": "Synthetic portable subset; no native app validation",
                "files": [], "excerpts": []}
    max_mtime_ns = Path(__file__).stat().st_mtime_ns
    for source in sum(definition, []):
        src_path = REPO / source
        data = src_path.read_bytes()
        src_mtime_ns = src_path.stat().st_mtime_ns
        if src_mtime_ns > max_mtime_ns:
            max_mtime_ns = src_mtime_ns
        target = root / source
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        os.utime(target, ns=(src_mtime_ns, src_mtime_ns))
        manifest["files"].append({"source": source, "sha256": digest(data)})
    write_excerpts(root, group, manifest)
    for excerpt in manifest["excerpts"]:
        exc_path = REPO / excerpt["source"]
        exc_mtime_ns = exc_path.stat().st_mtime_ns
        if exc_mtime_ns > max_mtime_ns:
            max_mtime_ns = exc_mtime_ns
    generated_files = [
        root / CORE / "PortableExcerpts.swift",
        root / TESTS / "PortableMuteTests.swift",
        root / "Sources/MCPTransportValidation/MemoryMCPConformance.swift",
    ]
    compatibility = group in ("recordly-geometry", "buddy", "pointing", "scribe", "agent-choice-dismiss", "composer-outline", "assistant-guidance") and platform_name == "linux"
    extra_target = ''
    products = ''
    core_dependencies = '[]'
    test_dependencies = '["ZeusCore"]'
    test_settings = ''
    if group == "bridge-transport":
        products = 'products: [.executable(name: "zeus-bridge", targets: ["zeus-bridge"])], '
        extra_target = '    .executableTarget(name: "zeus-bridge", dependencies: ["ZeusCore"]),\n'
    elif group == "wiki-export":
        wrapper = root / "Sources/zeus-memory-helper/main.swift"
        wrapper.parent.mkdir(parents=True)
        wrapper.write_text('import Foundation\nimport ZeusCore\nexit(WikiExportMCPCommand.run(Array(CommandLine.arguments.dropFirst())))\n')
        generated_files.append(wrapper)
        extra_target = ('    .executableTarget(name: "zeus-memory-helper", dependencies: ["ZeusCore"]),\n'
                        '    .target(name: "MCPTransportValidation", dependencies: ["ZeusCore"]),\n')
        for source, target in [
            ("Sources/Zeus/BrowserAgent/MCPStdioClient.swift", "Sources/MCPTransportValidation/MCPStdioClient.swift"),
            ("Sources/Zeus/BrowserAgent/MCPPipeIO.swift", "Sources/MCPTransportValidation/MCPPipeIO.swift"),
            ("Tests/ZeusAppTests/MemoryMCPTransportTests.swift", TESTS + "MemoryMCPTransportTests.swift"),
        ]:
            src_path = REPO / source
            data = src_path.read_bytes()
            src_mtime_ns = src_path.stat().st_mtime_ns
            if src_mtime_ns > max_mtime_ns:
                max_mtime_ns = src_mtime_ns
            destination = root / target
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(data)
            os.utime(destination, ns=(src_mtime_ns, src_mtime_ns))
            manifest["files"].append({"source": source, "sha256": digest(data), "target": target})
        test_dependencies = '["ZeusCore", "MCPTransportValidation"]'
        test_settings = ', swiftSettings: [.define("ZEUS_PORTABLE_MCP")]'
        manifest["executable_wrapper"] = "Exact production WikiExportMCPCommand.run; wrapper only forwards arguments. No app control, capture or vault discovery."
    if compatibility:
        # Linux Foundation exports these value types; this supplies the import name only.
        # It supplies no capture, drawing, coordinate conversion, or business implementation.
        shim = root / "Sources/CoreGraphics/FoundationGeometry.swift"
        shim.parent.mkdir(parents=True)
        shim.write_text("@_exported import Foundation\n")
        generated_files.append(shim)
        manifest["compatibility"] = "Linux-only CoreGraphics module reexports Foundation geometry value types. Not Apple CoreGraphics validation."
        extra_target = '    .target(name: "CoreGraphics"),\n'
        core_dependencies = '["CoreGraphics"]'
    # SwiftPM has no Windows platform enum. A macOS-only platforms list does not
    # build on Windows. Linux and Mac packages keep the production floor.
    platforms = "" if platform_name == "win32" else 'platforms: [.macOS("14.2")], '
    if platform_name == "win32":
        manifest["package_platforms"] = (
            "omitted: SwiftPM has no Windows platform enum. A macOS-only platforms list does not build on Windows. "
            "This validation package is not the macOS app target."
        )
    package_swift = root / "Package.swift"
    package_swift.write_text(
        '// swift-tools-version: 6.0\nimport PackageDescription\n'
        'let package = Package(name: "ZeusPortableValidation", '
        + platforms + products + 'targets: [\n'
        + extra_target + f'    .target(name: "ZeusCore", dependencies: {core_dependencies}),\n'
        +
        f'    .testTarget(name: "ZeusCoreTests", dependencies: {test_dependencies}{test_settings})\n])\n')
    generated_files.append(package_swift)
    for gen in generated_files:
        if gen.is_file():
            os.utime(gen, ns=(max_mtime_ns, max_mtime_ns))
    (root / "validation-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    return root


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--group", action="append", choices=[*GROUPS, *DARWIN_GROUPS],
                        help="Repeat to select groups. Default: all except wiki and the darwin-only groups.")
    parser.add_argument("--output", type=Path, help="New output directory; existing paths are never overwritten.")
    parser.add_argument("--run", action="store_true", help="Run swift test in each generated package and retain logs.")
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    if args.output:
        output = args.output.expanduser().absolute()
        output.mkdir(parents=True, exist_ok=False)
    else:
        output = Path(tempfile.mkdtemp(prefix="zeus-portable-"))
    if sys.platform == "win32" and not args.group:
        groups = list(WINDOWS_BUILD_GROUPS)
    else:
        groups = list(dict.fromkeys(args.group or [name for name in GROUPS if name != "wiki"]))
    results = []
    for group in groups:
        root = prepare(output, group)
        print(f"Prepared {group}: {root}", flush=True)
        if args.run:
            sys.path.insert(0, str(REPO / "qa/closed-loop"))
            from contracts import Invalid, read_swift_testing_xunit, swift_structured_results, swift_testing_xunit_path
            xunit = root / "results.xml"
            command = ["swift", "test", "--package-path", str(root), "--jobs", str(args.jobs),
                       "--xunit-output", str(xunit)]
            log = root / "test.log"
            with log.open("w") as stream:
                result = subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT, check=False)
            structured = swift_testing_xunit_path(xunit)
            row = {"group": group, "command": command, "exit_code": result.returncode, "log": str(log),
                   "results": str(structured)}
            try:
                count, suites, functions = swift_structured_results(
                    read_swift_testing_xunit(structured), result.returncode, log.read_text())
                row.update(tests=count, suites=suites, passed_functions=functions)
            except (Invalid, OSError) as error:
                row["structured_error"] = str(error)
                if row["exit_code"] == 0:
                    row["exit_code"] = 1
            results.append(row)
            print(f"{group}: exit {row['exit_code']}; {log}", flush=True)
    if results:
        (output / "results.json").write_text(json.dumps(results, indent=2) + "\n")
    raise SystemExit(1 if any(row["exit_code"] for row in results) else 0)


if __name__ == "__main__":
    main()
