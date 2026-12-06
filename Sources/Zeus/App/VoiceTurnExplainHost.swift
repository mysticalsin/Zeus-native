import AppKit
import ZeusCore

/// Common contract shared by ZeusCore's visual explain-card plans so `VoiceTurnController`
/// drives all 585 card animations through one generic presentation host instead of 585 copies.
protocol ExplainDrawPlan: Sendable {
    var draw: TalkDraw { get }
    var schedule: ExplainBeatSchedule { get }
    func guideBolt(at elapsed: TimeInterval) -> TalkDraw.Point?
    func boltCaption(at elapsed: TimeInterval) -> String
}

struct ExplainAskRoute {
    let match: (String) -> Bool
    let answer: @MainActor (VoiceTurnController, Bool) -> TurnResult
}

@MainActor
extension VoiceTurnController {
    /// Draws any `ExplainDrawPlan` on the display under the pointer and steps through its beats.
    func showExplainPlan<Plan: ExplainDrawPlan>(
        _ plan: Plan,
        speak: Bool,
        showStepCaptions: Bool = true,
        afterFirstBeat: (@MainActor () -> Void)? = nil
    ) {
        clearDrawingForNewTurn()
        let shot = illustrationShot()
        let draw = ExplainShowcase.scaled(plan.draw, toWidth: shot.pixelWidth, toHeight: shot.pixelHeight)
        let token = UUID()
        guard presenter.begin(draw, shot: shot, token: token) else {
            afterFirstBeat?()
            return
        }
        drawActive = true
        explainBegan = Date()
        let beats = plan.schedule.indexes
        if let first = beats.first { presenter.reveal(sentence: first, token: token) }
        flyExplainPlan(plan, at: 0, shot: shot)
        if let afterFirstBeat {
            afterFirstBeat()
            buddy.showCaption(plan.boltCaption(at: 0))
        }
        explainReveal = Task { @MainActor [weak self] in
            for (offset, beat) in beats.dropFirst().enumerated() {
                try? await Task.sleep(for: .seconds(ExplainBeatSchedule.gap))
                guard let self, !Task.isCancelled else { return }
                self.presenter.reveal(sentence: beat, token: token)
                let elapsed = Double(offset + 1) * ExplainBeatSchedule.gap
                self.flyExplainPlan(plan, at: elapsed, shot: shot)
                if showStepCaptions {
                    self.buddy.showCaption(plan.boltCaption(at: elapsed))
                }
            }
            guard let self, !Task.isCancelled else { return }
            await self.finishExplainDrawing(token: token, speak: speak)
        }
    }

    /// Draws a plan and speaks (or captions) a single line, matching the research/watch card path.
    func showExplainPlan<Plan: ExplainDrawPlan>(
        _ plan: Plan,
        line: String,
        speak: Bool,
        hideCaptionWhenSilent: Bool = false
    ) {
        showExplainPlan(plan, speak: speak) {
            if speak {
                self.say(line)
            } else if hideCaptionWhenSilent {
                self.buddy.showCaption(line)
                self.buddy.hideCaption()
            }
        }
    }

    /// Sends the companion bolt to the plan's guide point for the given elapsed beat time.
    func flyExplainPlan<Plan: ExplainDrawPlan>(_ plan: Plan, at elapsed: TimeInterval, shot: ScreenShot) {
        guard let bolt = plan.guideBolt(at: elapsed) else { return }
        buddy.flight(to: boltScreen(bolt, shot: shot), label: plan.boltCaption(at: elapsed))
    }

    /// Music and voice cards. Later beats wait for a sample boundary.
    /// The 0.7 s explain gap does not reveal them.
    @discardableResult
    func deliverCardPlayhead<Plan: ExplainDrawPlan>(
        _ plan: Plan,
        kind: TTSCardKind,
        line: String,
        title: String,
        speak: Bool
    ) -> TurnResult {
        buddy.idle()
        showCardPlayhead(plan, kind: kind, line: line, title: title, speak: speak)
        if speak { say(line) } else { buddy.showCaption(line); buddy.hideCaption() }
        if let sync = cardPlayhead {
            buddy.showCaption(TTSCardPlayheadSync.caption(draw: plan.draw, revealed: sync.revealedBeats(), title: title))
        }
        return TurnResult(spoken: line)
    }

    /// Draws the title beat now. A later card appears from `noteCardBoundary`.
    func showCardPlayhead<Plan: ExplainDrawPlan>(
        _ plan: Plan,
        kind: TTSCardKind,
        line: String,
        title: String,
        speak: Bool
    ) {
        clearDrawingForNewTurn()
        guard let sync = try? TTSCardPlayhead(
            kind: kind, spoken: line, indexes: plan.schedule.indexes,
            marks: [], audibleSamples: nil) else { return }
        let shot = illustrationShot()
        let draw = ExplainShowcase.scaled(plan.draw, toWidth: shot.pixelWidth, toHeight: shot.pixelHeight)
        let token = UUID()
        guard presenter.begin(draw, shot: shot, token: token) else { return }
        drawActive = true
        explainBegan = Date()
        cardPlayhead = sync
        cardDraw = plan.draw
        cardTitle = title
        cardToken = token
        cardShot = shot
        let revealed = sync.revealedBeats()
        for beat in revealed { presenter.reveal(sentence: beat, token: token) }
        if let bolt = TTSCardPlayheadSync.bolt(draw: plan.draw, revealed: revealed) {
            buddy.flight(
                to: boltScreen(bolt, shot: shot),
                label: TTSCardPlayheadSync.caption(draw: plan.draw, revealed: revealed, title: title))
        }
        explainReveal = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.finishExplainDrawing(token: token, speak: speak)
        }
    }

    /// Applies one speech boundary to the open music or voice card.
    /// A stale epoch, a pause, or a sample past the audible length leaves the cards where they are.
    func noteCardBoundary(beat: Int, sample: Int, source: TTSCardTimingSource) {
        guard var sync = cardPlayhead, let token = cardToken, let shot = cardShot, let draw = cardDraw else { return }
        let boundary = TTSCardBoundary(beat: beat, sample: sample, source: source, epoch: sync.epoch)
        guard sync.apply(boundary) else { return }
        cardPlayhead = sync
        let revealed = sync.revealedBeats()
        for beat in revealed { presenter.reveal(sentence: beat, token: token) }
        let caption = TTSCardPlayheadSync.caption(draw: draw, revealed: revealed, title: cardTitle)
        if let bolt = TTSCardPlayheadSync.bolt(draw: draw, revealed: revealed) {
            buddy.flight(to: boltScreen(bolt, shot: shot), label: caption)
        }
        buddy.showCaption(caption)
    }

    /// Standard delivery for explain cards: idle buddy, draw beats, speak/caption, then set beat-0 caption.
    @discardableResult
    func deliverExplainPlan<Plan: ExplainDrawPlan>(_ plan: Plan, line: String, speak: Bool) -> TurnResult {
        buddy.idle()
        showExplainPlan(plan, speak: speak)
        if speak { say(line) } else { buddy.showCaption(line); buddy.hideCaption() }
        buddy.showCaption(plan.boltCaption(at: 0))
        return TurnResult(spoken: line)
    }

    func answerExplainAsk(in routes: [ExplainAskRoute], transcript: String, speak: Bool) -> TurnResult? {
        for route in routes where route.match(transcript) {
            let result = route.answer(self, speak)
            remember(transcript, result.spoken)
            return result
        }
        return nil
    }

    func answerExplainAskIf(
        _ match: (String) -> Bool,
        transcript: String,
        speak: Bool,
        answer: @MainActor (VoiceTurnController, Bool) -> TurnResult
    ) -> TurnResult? {
        guard match(transcript) else { return nil }
        let result = answer(self, speak)
        remember(transcript, result.spoken)
        return result
    }

    static let explainAskRoutesGroup1: [ExplainAskRoute] = [
        ExplainAskRoute(match: NowPlayingAsk.matches, answer: { $0.answerNowPlaying(speak: $1) }),
        ExplainAskRoute(match: WeatherAsk.matches, answer: { $0.answerWeather(speak: $1) }),
        ExplainAskRoute(match: BatteryAsk.matches, answer: { $0.answerBattery(speak: $1) }),
        ExplainAskRoute(match: NextEventAsk.matches, answer: { $0.answerNextEvent(speak: $1) }),
    ]

    static let explainAskRoutesGroup3: [ExplainAskRoute] = [
        ExplainAskRoute(match: CountdownAsk.matches, answer: { $0.answerCountdown(speak: $1) }),
        ExplainAskRoute(match: DateAsk.matches, answer: { $0.answerDate(speak: $1) }),
        ExplainAskRoute(match: NoteAsk.matches, answer: { $0.answerNote(speak: $1) }),
        ExplainAskRoute(match: AgentStatusAsk.matches, answer: { $0.answerAgents(speak: $1) }),
        ExplainAskRoute(match: TimerLeftAsk.matches, answer: { $0.answerTimeLeft(speak: $1) }),
        ExplainAskRoute(match: NextReminderAsk.matches, answer: { $0.answerNextReminder(speak: $1) }),
        ExplainAskRoute(match: AlertStatusAsk.matches, answer: { $0.answerAlerts(speak: $1) }),
        ExplainAskRoute(match: TodoCountAsk.matches, answer: { $0.answerTodoCount(speak: $1) }),
        ExplainAskRoute(match: VolumeLevelAsk.matches, answer: { $0.answerVolume(speak: $1) }),
        ExplainAskRoute(match: BrightnessLevelAsk.matches, answer: { $0.answerBrightness(speak: $1) }),
        ExplainAskRoute(match: AgendaAsk.matches, answer: { $0.answerAgenda(speak: $1) }),
        ExplainAskRoute(match: ShelfAsk.matches, answer: { $0.answerShelf(speak: $1) }),
        ExplainAskRoute(match: RainAsk.matches, answer: { $0.answerRain(speak: $1) }),
        ExplainAskRoute(match: WeekAsk.matches, answer: { $0.answerWeek(speak: $1) }),
        ExplainAskRoute(match: ClipboardCountAsk.matches, answer: { $0.answerClipboard(speak: $1) }),
        ExplainAskRoute(match: FrontAppAsk.matches, answer: { $0.answerFront(speak: $1) }),
        ExplainAskRoute(match: CapsLockAsk.matches, answer: { $0.answerCaps(speak: $1) }),
        ExplainAskRoute(match: FocusRoundsAsk.matches, answer: { $0.answerRounds(speak: $1) }),
        ExplainAskRoute(match: DictationWordsAsk.matches, answer: { $0.answerWords(speak: $1) }),
    ]

    static let explainAskRoutesGroup4: [ExplainAskRoute] = [
        ExplainAskRoute(match: DarkModeAsk.matches, answer: { $0.answerDarkMode(speak: $1) }),
        ExplainAskRoute(match: TilingStatusAsk.matches, answer: { $0.answerTiling(speak: $1) }),
        ExplainAskRoute(match: ScreenCountAsk.matches, answer: { $0.answerScreens(speak: $1) }),
        ExplainAskRoute(match: EarbudsStatusAsk.matches, answer: { $0.answerEarbuds(speak: $1) }),
        ExplainAskRoute(match: UsageTodayAsk.matches, answer: { $0.answerUsage(speak: $1) }),
    ]

    static let explainAskRoutesGroup5: [ExplainAskRoute] = [
        ExplainAskRoute(match: LidStatusAsk.matches, answer: { $0.answerLid(speak: $1) }),
        ExplainAskRoute(match: OutputAsk.matches, answer: { $0.answerOutput(speak: $1) }),
        ExplainAskRoute(match: DictationLiveAsk.matches, answer: { $0.answerDictation(speak: $1) }),
        ExplainAskRoute(match: PolyglotStatusAsk.matches, answer: { $0.answerPolyglot(speak: $1) }),
    ]

    static let explainAskRoutesGroup6: [ExplainAskRoute] = [
        ExplainAskRoute(match: HeatAsk.matches, answer: { $0.answerHeat(speak: $1) }),
        ExplainAskRoute(match: HeyZeusAsk.matches, answer: { $0.answerHeyZeus(speak: $1) }),
        ExplainAskRoute(match: FaceAsk.matches, answer: { $0.answerFace(speak: $1) }),
        ExplainAskRoute(match: BeamerPlaceAsk.matches, answer: { $0.answerBeamerPlace(speak: $1) }),
        ExplainAskRoute(match: VoiceChoiceAsk.matches, answer: { $0.answerVoiceChoice(speak: $1) }),
        ExplainAskRoute(match: LicenseAsk.matches, answer: { $0.answerLicense(speak: $1) }),
        ExplainAskRoute(match: ScreenRecordingAsk.matches, answer: { $0.answerScreenRecording(speak: $1) }),
        ExplainAskRoute(match: DriveAutonomyAsk.matches, answer: { $0.answerDriveAutonomy(speak: $1) }),
        ExplainAskRoute(match: NotchPlaceAsk.matches, answer: { $0.answerNotchPlace(speak: $1) }),
        ExplainAskRoute(match: PointingKeysAsk.matches, answer: { $0.answerPointingKeys(speak: $1) }),
        ExplainAskRoute(match: ChatShortcutAsk.matches, answer: { $0.answerChatShortcut(speak: $1) }),
        ExplainAskRoute(match: ProviderAsk.matches, answer: { $0.answerProvider(speak: $1) }),
        ExplainAskRoute(match: MusicSourceAsk.matches, answer: { $0.answerMusicSource(speak: $1) }),
        ExplainAskRoute(match: CardStyleAsk.matches, answer: { $0.answerCardStyle(speak: $1) }),
        ExplainAskRoute(match: PointerBuddyAsk.matches, answer: { $0.answerPointerBuddy(speak: $1) }),
        ExplainAskRoute(match: NotchOpenAsk.matches, answer: { $0.answerNotchOpen(speak: $1) }),
        ExplainAskRoute(match: HaloLightAsk.matches, answer: { $0.answerHaloLight(speak: $1) }),
        ExplainAskRoute(match: HomeCardsAsk.matches, answer: { $0.answerHomeCards(speak: $1) }),
        ExplainAskRoute(match: NotchLightsAsk.matches, answer: { $0.answerNotchLights(speak: $1) }),
        ExplainAskRoute(match: TopBarTabsAsk.matches, answer: { $0.answerTopBarTabs(speak: $1) }),
        ExplainAskRoute(match: CueSoundsAsk.matches, answer: { $0.answerCueSounds(speak: $1) }),
        ExplainAskRoute(match: DictationSetupAsk.matches, answer: { $0.answerDictationSetup(speak: $1) }),
        ExplainAskRoute(match: VoiceCuesAsk.matches, answer: { $0.answerVoiceCues(speak: $1) }),
        ExplainAskRoute(match: DayToDayAsk.matches, answer: { $0.answerDayToDay(speak: $1) }),
        ExplainAskRoute(match: PrompterSetupAsk.matches, answer: { $0.answerPrompterSetup(speak: $1) }),
        ExplainAskRoute(match: BrowserAgentAsk.matches, answer: { $0.answerBrowserAgent(speak: $1) }),
        ExplainAskRoute(match: PolyglotSetupAsk.matches, answer: { $0.answerPolyglotSetup(speak: $1) }),
        ExplainAskRoute(match: KeepAwakeSetupAsk.matches, answer: { $0.answerKeepAwakeSetup(speak: $1) }),
        ExplainAskRoute(match: FlingSetupAsk.matches, answer: { $0.answerFlingSetup(speak: $1) }),
        ExplainAskRoute(match: TilingSetupAsk.matches, answer: { $0.answerTilingSetup(speak: $1) }),
        ExplainAskRoute(match: CodingSetupAsk.matches, answer: { $0.answerCodingSetup(speak: $1) }),
        ExplainAskRoute(match: NotifySetupAsk.matches, answer: { $0.answerNotifySetup(speak: $1) }),
        ExplainAskRoute(match: ReceiveSetupAsk.matches, answer: { $0.answerReceiveSetup(speak: $1) }),
        ExplainAskRoute(match: BeamerSetupAsk.matches, answer: { $0.answerBeamerSetup(speak: $1) }),
        ExplainAskRoute(match: CaptionSetupAsk.matches, answer: { $0.answerCaptionSetup(speak: $1) }),
        ExplainAskRoute(match: SoundEventsAsk.matches, answer: { $0.answerSoundEvents(speak: $1) }),
        ExplainAskRoute(match: OtherAppsAsk.matches, answer: { $0.answerOtherApps(speak: $1) }),
        ExplainAskRoute(match: HomeStylesAsk.matches, answer: { $0.answerHomeStyles(speak: $1) }),
        ExplainAskRoute(match: WeatherPlaceAsk.matches, answer: { $0.answerWeatherPlace(speak: $1) }),
        ExplainAskRoute(match: InsomniaSetupAsk.matches, answer: { $0.answerInsomniaSetup(speak: $1) }),
        ExplainAskRoute(match: DictationModeAsk.matches, answer: { $0.answerDictationMode(speak: $1) }),
        ExplainAskRoute(match: VoiceGlowAsk.matches, answer: { $0.answerVoiceGlow(speak: $1) }),
        ExplainAskRoute(match: DictationRecordAsk.matches, answer: { $0.answerDictationRecord(speak: $1) }),
        ExplainAskRoute(match: AgentNudgeAsk.matches, answer: { $0.answerAgentNudge(speak: $1) }),
        ExplainAskRoute(match: HomeFrameAsk.matches, answer: { $0.answerHomeFrame(speak: $1) }),
        ExplainAskRoute(match: ScreenCornerAsk.matches, answer: { $0.answerScreenCorners(speak: $1) }),
        ExplainAskRoute(match: NotchCloseAsk.matches, answer: { $0.answerNotchClose(speak: $1) }),
        ExplainAskRoute(match: EverydayLightsAsk.matches, answer: { $0.answerEverydayLights(speak: $1) }),
        ExplainAskRoute(match: HaloArmAsk.matches, answer: { $0.answerHaloArm(speak: $1) }),
        ExplainAskRoute(match: MusicLightsAsk.matches, answer: { $0.answerMusicLights(speak: $1) }),
        ExplainAskRoute(match: RunningCardAsk.matches, answer: { $0.answerRunningCard(speak: $1) }),
        ExplainAskRoute(match: VoiceStyleAsk.matches, answer: { $0.answerVoiceStyle(speak: $1) }),
        ExplainAskRoute(match: LockChimeAsk.matches, answer: { $0.answerLockChimes(speak: $1) }),
        ExplainAskRoute(match: FacePresenceSetAsk.matches, answer: { $0.answerFacePresenceSet(speak: $1) }),
        ExplainAskRoute(match: ResearchSetupAsk.matches, answer: { $0.answerResearchSetup(speak: $1) }),
        ExplainAskRoute(match: ScribeSetupAsk.matches, answer: { $0.answerScribeSetup(speak: $1) }),
        ExplainAskRoute(match: LanguagePackAsk.matches, answer: { $0.answerLanguagePacks(speak: $1) }),
        ExplainAskRoute(match: SpeakerSetupAsk.matches, answer: { $0.answerSpeakerSetup(speak: $1) }),
        ExplainAskRoute(match: AccessSetAsk.matches, answer: { $0.answerAccessSet(speak: $1) }),
        ExplainAskRoute(match: ExtraSoundsAsk.matches, answer: { $0.answerExtraSounds(speak: $1) }),
        ExplainAskRoute(match: HudExtrasAsk.matches, answer: { $0.answerHudExtras(speak: $1) }),
        ExplainAskRoute(match: WavesSetupAsk.matches, answer: { $0.answerWavesSetup(speak: $1) }),
        ExplainAskRoute(match: NotchlessAsk.matches, answer: { $0.answerNotchless(speak: $1) }),
        ExplainAskRoute(match: HomeBackdropAsk.matches, answer: { $0.answerHomeBackdrop(speak: $1) }),
        ExplainAskRoute(match: DictationSoundAsk.matches, answer: { $0.answerDictationSound(speak: $1) }),
        ExplainAskRoute(match: DictationKeepAsk.matches, answer: { $0.answerDictationKeep(speak: $1) }),
        ExplainAskRoute(match: GrantSetAsk.matches, answer: { $0.answerGrantSet(speak: $1) }),
        ExplainAskRoute(match: JevSetupAsk.matches, answer: { $0.answerJevSetup(speak: $1) }),
        ExplainAskRoute(match: PickerSetupAsk.matches, answer: { $0.answerPickerSetup(speak: $1) }),
        ExplainAskRoute(match: DefaultAgentAsk.matches, answer: { $0.answerDefaultAgent(speak: $1) }),
        ExplainAskRoute(match: LocalAccessAsk.matches, answer: { $0.answerLocalAccess(speak: $1) }),
        ExplainAskRoute(match: FastPathAsk.matches, answer: { $0.answerFastPath(speak: $1) }),
        ExplainAskRoute(match: FlickSetupAsk.matches, answer: { $0.answerFlickSetup(speak: $1) }),
        ExplainAskRoute(match: HaloEntranceAsk.matches, answer: { $0.answerHaloEntrance(speak: $1) }),
        ExplainAskRoute(match: TalkMicAsk.matches, answer: { $0.answerTalkMic(speak: $1) }),
        ExplainAskRoute(match: ExplainSetupAsk.matches, answer: { $0.answerExplainSetup(speak: $1) }),
        ExplainAskRoute(match: ProactiveSetupAsk.matches, answer: { $0.answerProactiveSetup(speak: $1) }),
        ExplainAskRoute(match: ScriptSetupAsk.matches, answer: { $0.answerScriptSetup(speak: $1) }),
        ExplainAskRoute(match: OfferSetupAsk.matches, answer: { $0.answerOfferSetup(speak: $1) }),
        ExplainAskRoute(match: ShareSetupAsk.matches, answer: { $0.answerShareSetup(speak: $1) }),
        ExplainAskRoute(match: KeywordSetupAsk.matches, answer: { $0.answerKeywordSetup(speak: $1) }),
        ExplainAskRoute(match: BannerSetupAsk.matches, answer: { $0.answerBannerSetup(speak: $1) }),
        ExplainAskRoute(match: FeedbackSetupAsk.matches, answer: { $0.answerFeedbackSetup(speak: $1) }),
        ExplainAskRoute(match: DictateSwitchAsk.matches, answer: { $0.answerDictateSwitch(speak: $1) }),
        ExplainAskRoute(match: ArrivalLightsAsk.matches, answer: { $0.answerArrivalLights(speak: $1) }),
        ExplainAskRoute(match: HaloWashAsk.matches, answer: { $0.answerHaloWash(speak: $1) }),
        ExplainAskRoute(match: BandSetupAsk.matches, answer: { $0.answerBandSetup(speak: $1) }),
        ExplainAskRoute(match: HaloMeasureAsk.matches, answer: { $0.answerHaloMeasure(speak: $1) }),
        ExplainAskRoute(match: TilingGapAsk.matches, answer: { $0.answerTilingGaps(speak: $1) }),
        ExplainAskRoute(match: HotspotSetupAsk.matches, answer: { $0.answerHotspotSetup(speak: $1) }),
        ExplainAskRoute(match: HomeLaterAsk.matches, answer: { $0.answerHomeLater(speak: $1) }),
        ExplainAskRoute(match: VoiceKeyAsk.matches, answer: { $0.answerVoiceKeys(speak: $1) }),
        ExplainAskRoute(match: UpdateSetupAsk.matches, answer: { $0.answerUpdateSetup(speak: $1) }),
        ExplainAskRoute(match: VoiceTuneAsk.matches, answer: { $0.answerVoiceTune(speak: $1) }),
        ExplainAskRoute(match: DictateHearAsk.matches, answer: { $0.answerDictateHear(speak: $1) }),
        ExplainAskRoute(match: CommandSetupAsk.matches, answer: { $0.answerCommandSetup(speak: $1) }),
        ExplainAskRoute(match: NotchFitAsk.matches, answer: { $0.answerNotchFit(speak: $1) }),
        ExplainAskRoute(match: QuietSetupAsk.matches, answer: { $0.answerQuietSetup(speak: $1) }),
        ExplainAskRoute(match: FreezeSetupAsk.matches, answer: { $0.answerFreezeSetup(speak: $1) }),
        ExplainAskRoute(match: AskWordsAsk.matches, answer: { $0.answerAskWords(speak: $1) }),
        ExplainAskRoute(match: LeftOutAsk.matches, answer: { $0.answerLeftOut(speak: $1) }),
        ExplainAskRoute(match: SeparateBrowserAsk.matches, answer: { $0.answerSeparateBrowser(speak: $1) }),
        ExplainAskRoute(match: VocabSetupAsk.matches, answer: { $0.answerVocabSetup(speak: $1) }),
        ExplainAskRoute(match: ExplainHearAsk.matches, answer: { $0.answerExplainHear(speak: $1) }),
        ExplainAskRoute(match: PointTrailAsk.matches, answer: { $0.answerPointTrail(speak: $1) }),
        ExplainAskRoute(match: TalkSightAsk.matches, answer: { $0.answerTalkSight(speak: $1) }),
        ExplainAskRoute(match: DrawnSizeAsk.matches, answer: { $0.answerDrawnSize(speak: $1) }),
        ExplainAskRoute(match: PointRouteAsk.matches, answer: { $0.answerPointRoute(speak: $1) }),
        ExplainAskRoute(match: CompanionAsk.matches, answer: { $0.answerCompanion(speak: $1) }),
        ExplainAskRoute(match: GatewayAsk.matches, answer: { $0.answerGateway(speak: $1) }),
        ExplainAskRoute(match: ChatModelAsk.matches, answer: { $0.answerChatModel(speak: $1) }),
        ExplainAskRoute(match: KokoroSetupAsk.matches, answer: { $0.answerKokoroSetup(speak: $1) }),
        ExplainAskRoute(match: CloudVoiceAsk.matches, answer: { $0.answerCloudVoice(speak: $1) }),
        ExplainAskRoute(match: FlingPeerAsk.matches, answer: { $0.answerFlingPeers(speak: $1) }),
        ExplainAskRoute(match: VisualReadyAsk.matches, answer: { $0.answerVisualReady(speak: $1) }),
        ExplainAskRoute(match: ShowMeAsk.matches, answer: { $0.answerShowMe(speak: $1) }),
        ExplainAskRoute(match: LivesAsk.matches, answer: { $0.answerLives(speak: $1) }),
        ExplainAskRoute(match: TalkHoldAsk.matches, answer: { $0.answerTalkHold(speak: $1) }),
        ExplainAskRoute(match: ExtraKeyAsk.matches, answer: { $0.answerExtraKey(speak: $1) }),
        ExplainAskRoute(match: TodoSetupAsk.matches, answer: { $0.answerTodoSetup(speak: $1) }),
        ExplainAskRoute(match: BrainSetupAsk.matches, answer: { $0.answerBrainSetup(speak: $1) }),
        ExplainAskRoute(match: AgentFinishAsk.matches, answer: { $0.answerAgentFinish(speak: $1) }),
        ExplainAskRoute(match: ExtraOfferAsk.matches, answer: { $0.answerExtraOffer(speak: $1) }),
        ExplainAskRoute(match: HookShowAsk.matches, answer: { $0.answerHookShow(speak: $1) }),
        ExplainAskRoute(match: RecordlyExportAsk.matches, answer: { $0.answerRecordlyExport(speak: $1) }),
        ExplainAskRoute(match: PasteSetupAsk.matches, answer: { $0.answerPasteSetup(speak: $1) }),
        ExplainAskRoute(match: PolyglotChordAsk.matches, answer: { $0.answerPolyglotChord(speak: $1) }),
        ExplainAskRoute(match: AwakeHoldAsk.matches, answer: { $0.answerAwakeHold(speak: $1) }),
        ExplainAskRoute(match: LiveTouchAsk.matches, answer: { $0.answerLiveTouch(speak: $1) }),
        ExplainAskRoute(match: PointerGlideAsk.matches, answer: { $0.answerPointerGlide(speak: $1) }),
        ExplainAskRoute(match: RoutineListAsk.matches, answer: { $0.answerRoutineList(speak: $1) }),
        ExplainAskRoute(match: RecordlyCaptureAsk.matches, answer: { $0.answerRecordlyCapture(speak: $1) }),
        ExplainAskRoute(match: AnswerPathAsk.matches, answer: { $0.answerAnswerPath(speak: $1) }),
        ExplainAskRoute(match: AskFinishAsk.matches, answer: { $0.answerAskFinish(speak: $1) }),
        ExplainAskRoute(match: ShareSeenAsk.matches, answer: { $0.answerShareSeen(speak: $1) }),
        ExplainAskRoute(match: ModelCapAsk.matches, answer: { $0.answerModelCap(speak: $1) }),
        ExplainAskRoute(match: FocusLengthAsk.matches, answer: { $0.answerFocusLength(speak: $1) }),
        ExplainAskRoute(match: PlaybackModeAsk.matches, answer: { $0.answerPlaybackMode(speak: $1) }),
        ExplainAskRoute(match: ReminderListAsk.matches, answer: { $0.answerReminderList(speak: $1) }),
        ExplainAskRoute(match: ClipboardFilterAsk.matches, answer: { $0.answerClipboardFilter(speak: $1) }),
        ExplainAskRoute(match: ChromeLinkAsk.matches, answer: { $0.answerChromeLink(speak: $1) }),
        ExplainAskRoute(match: MemoryLearnAsk.matches, answer: { $0.answerMemoryLearn(speak: $1) }),
        ExplainAskRoute(match: ChatHubAsk.matches, answer: { $0.answerChatHub(speak: $1) }),
        ExplainAskRoute(match: CalendarPageAsk.matches, answer: { $0.answerCalendarPage(speak: $1) }),
        ExplainAskRoute(match: ShelfStackAsk.matches, answer: { $0.answerShelfStacks(speak: $1) }),
        ExplainAskRoute(match: OpenPageAsk.matches, answer: { $0.answerOpenPage(speak: $1) }),
        ExplainAskRoute(match: TodoShownAsk.matches, answer: { $0.answerTodoShown(speak: $1) }),
        ExplainAskRoute(match: FocusClockAsk.matches, answer: { $0.answerFocusClock(speak: $1) }),
        ExplainAskRoute(match: QuickTodoAsk.matches, answer: { $0.answerQuickTodo(speak: $1) }),
        ExplainAskRoute(match: PrompterRollAsk.matches, answer: { $0.answerPrompterRoll(speak: $1) }),
        ExplainAskRoute(match: FlingNearbyAsk.matches, answer: { $0.answerFlingNearby(speak: $1) }),
        ExplainAskRoute(match: PrompterWindowAsk.matches, answer: { $0.answerPrompterWindow(speak: $1) }),
        ExplainAskRoute(match: TeachYouAsk.matches, answer: { $0.answerTeachYou(speak: $1) }),
        ExplainAskRoute(match: ChatPaneAsk.matches, answer: { $0.answerChatPane(speak: $1) }),
        ExplainAskRoute(match: LyricShowAsk.matches, answer: { $0.answerLyricShow(speak: $1) }),
        ExplainAskRoute(match: UsageMeterAsk.matches, answer: { $0.answerUsageMeter(speak: $1) }),
        ExplainAskRoute(match: PolyglotBarAsk.matches, answer: { $0.answerPolyglotBar(speak: $1) }),
        ExplainAskRoute(match: ExtraModeAsk.matches, answer: { $0.answerExtraMode(speak: $1) }),
        ExplainAskRoute(match: StickyBoardAsk.matches, answer: { $0.answerStickyBoard(speak: $1) }),
        ExplainAskRoute(match: BandLiveAsk.matches, answer: { $0.answerBandLive(speak: $1) }),
        ExplainAskRoute(match: MusicHoldAsk.matches, answer: { $0.answerMusicHold(speak: $1) }),
        ExplainAskRoute(match: AlertMirrorAsk.matches, answer: { $0.answerAlertMirror(speak: $1) }),
        ExplainAskRoute(match: ChimeLoudAsk.matches, answer: { $0.answerChimeLoud(speak: $1) }),
        ExplainAskRoute(match: ClipSearchAsk.matches, answer: { $0.answerClipSearch(speak: $1) }),
        ExplainAskRoute(match: RecordlyScreenAsk.matches, answer: { $0.answerRecordlyScreen(speak: $1) }),
        ExplainAskRoute(match: CalendarGridAsk.matches, answer: { $0.answerCalendarGrid(speak: $1) }),
        ExplainAskRoute(match: WavesLiveAsk.matches, answer: { $0.answerWavesLive(speak: $1) }),
        ExplainAskRoute(match: LearnedBoardAsk.matches, answer: { $0.answerLearnedBoard(speak: $1) }),
        ExplainAskRoute(match: ChatSearchAsk.matches, answer: { $0.answerChatSearch(speak: $1) }),
        ExplainAskRoute(match: WeatherPageAsk.matches, answer: { $0.answerWeatherPage(speak: $1) }),
        ExplainAskRoute(match: HomeNoteAsk.matches, answer: { $0.answerHomeNote(speak: $1) }),
        ExplainAskRoute(match: AgentWorkAsk.matches, answer: { $0.answerAgentWork(speak: $1) }),
        ExplainAskRoute(match: DictationListAsk.matches, answer: { $0.answerDictationList(speak: $1) }),
        ExplainAskRoute(match: TodoLineAsk.matches, answer: { $0.answerTodoLine(speak: $1) }),
        ExplainAskRoute(match: MeetingListAsk.matches, answer: { $0.answerMeetingList(speak: $1) }),
        ExplainAskRoute(match: TileLayoutAsk.matches, answer: { $0.answerTileLayout(speak: $1) }),
        ExplainAskRoute(match: AwakeRunAsk.matches, answer: { $0.answerAwakeRun(speak: $1) }),
        ExplainAskRoute(match: DayEventsAsk.matches, answer: { $0.answerDayEvents(speak: $1) }),
        ExplainAskRoute(match: ReminderCountAsk.matches, answer: { $0.answerReminderCount(speak: $1) }),
        ExplainAskRoute(match: ShelfMediaAsk.matches, answer: { $0.answerShelfMedia(speak: $1) }),
        ExplainAskRoute(match: PairListAsk.matches, answer: { $0.answerPairList(speak: $1) }),
        ExplainAskRoute(match: RoutineHistoryAsk.matches, answer: { $0.answerRoutineHistory(speak: $1) }),
        ExplainAskRoute(match: ClipKindsAsk.matches, answer: { $0.answerClipKinds(speak: $1) }),
        ExplainAskRoute(match: AlertGroupsAsk.matches, answer: { $0.answerAlertGroups(speak: $1) }),
        ExplainAskRoute(match: MemoryPagesAsk.matches, answer: { $0.answerMemoryPages(speak: $1) }),
        ExplainAskRoute(match: RecordlyButtonAsk.matches, answer: { $0.answerRecordlyButton(speak: $1) }),
        ExplainAskRoute(match: NewChatFormAsk.matches, answer: { $0.answerNewChatForm(speak: $1) }),
        ExplainAskRoute(match: UsageCardsAsk.matches, answer: { $0.answerUsageCards(speak: $1) }),
        ExplainAskRoute(match: FolderScopeAsk.matches, answer: { $0.answerFolderScope(speak: $1) }),
        ExplainAskRoute(match: SessionReplyAsk.matches, answer: { $0.answerSessionReply(speak: $1) }),
        ExplainAskRoute(match: TrackPlaceAsk.matches, answer: { $0.answerTrackPlace(speak: $1) }),
        ExplainAskRoute(match: MeetingNotesAsk.matches, answer: { $0.answerMeetingNotes(speak: $1) }),
        ExplainAskRoute(match: WorldClockCardAsk.matches, answer: { $0.answerWorldClockCard(speak: $1) }),
        ExplainAskRoute(match: NotchShapeAsk.matches, answer: { $0.answerNotchShape(speak: $1) }),
        ExplainAskRoute(match: BrainTodayAsk.matches, answer: { $0.answerBrainToday(speak: $1) }),
        ExplainAskRoute(match: ClipTextAsk.matches, answer: { $0.answerClipText(speak: $1) }),
        ExplainAskRoute(match: CalendarSideAsk.matches, answer: { $0.answerCalendarSide(speak: $1) }),
        ExplainAskRoute(match: ScribeNoticeAsk.matches, answer: { $0.answerScribeNotice(speak: $1) }),
        ExplainAskRoute(match: TodayListAsk.matches, answer: { $0.answerTodayList(speak: $1) }),
        ExplainAskRoute(match: WeatherAirAsk.matches, answer: { $0.answerWeatherAir(speak: $1) }),
        ExplainAskRoute(match: AgentListAsk.matches, answer: { $0.answerAgentList(speak: $1) }),
        ExplainAskRoute(match: DictationShownAsk.matches, answer: { $0.answerDictationShown(speak: $1) }),
        ExplainAskRoute(match: ScriptPreviewAsk.matches, answer: { $0.answerScriptPreview(speak: $1) }),
        ExplainAskRoute(match: AgendaCardAsk.matches, answer: { $0.answerAgendaCard(speak: $1) }),
        ExplainAskRoute(match: HourStripAsk.matches, answer: { $0.answerHourStrip(speak: $1) }),
        ExplainAskRoute(match: FocusRingAsk.matches, answer: { $0.answerFocusRing(speak: $1) }),
        ExplainAskRoute(match: WeekStripAsk.matches, answer: { $0.answerWeekStrip(speak: $1) }),
        ExplainAskRoute(match: MusicButtonsAsk.matches, answer: { $0.answerMusicButtons(speak: $1) }),
        ExplainAskRoute(match: DayRowAsk.matches, answer: { $0.answerDayRow(speak: $1) }),
        ExplainAskRoute(match: UpNextAsk.matches, answer: { $0.answerUpNext(speak: $1) }),
        ExplainAskRoute(match: MonthCardAsk.matches, answer: { $0.answerMonthCard(speak: $1) }),
        ExplainAskRoute(match: ShelfGridAsk.matches, answer: { $0.answerShelfGrid(speak: $1) }),
        ExplainAskRoute(match: TodoMicAsk.matches, answer: { $0.answerTodoMic(speak: $1) }),
        ExplainAskRoute(match: SourceChipAsk.matches, answer: { $0.answerSourceChips(speak: $1) }),
        ExplainAskRoute(match: ReminderLineAsk.matches, answer: { $0.answerReminderLine(speak: $1) }),
        ExplainAskRoute(match: FeelsCardAsk.matches, answer: { $0.answerFeelsCard(speak: $1) }),
        ExplainAskRoute(match: NextCardAsk.matches, answer: { $0.answerNextCard(speak: $1) }),
        ExplainAskRoute(match: RecordlyClockAsk.matches, answer: { $0.answerRecordlyClock(speak: $1) }),
        ExplainAskRoute(match: ScribeEndAsk.matches, answer: { $0.answerScribeEnd(speak: $1) }),
        ExplainAskRoute(match: WindCardAsk.matches, answer: { $0.answerWindCard(speak: $1) }),
        ExplainAskRoute(match: ClockCardAsk.matches, answer: { $0.answerClockCard(speak: $1) }),
        ExplainAskRoute(match: MusicCardAsk.matches, answer: { $0.answerMusicCard(speak: $1) }),
        ExplainAskRoute(match: FocusCardAsk.matches, answer: { $0.answerFocusCard(speak: $1) }),
        ExplainAskRoute(match: SummaryCardAsk.matches, answer: { $0.answerSummaryCard(speak: $1) }),
        ExplainAskRoute(match: BatteryCardAsk.matches, answer: { $0.answerBatteryCard(speak: $1) }),
        ExplainAskRoute(match: CountCardAsk.matches, answer: { $0.answerCountCard(speak: $1) }),
        ExplainAskRoute(match: AgentCardAsk.matches, answer: { $0.answerAgentCard(speak: $1) }),
        ExplainAskRoute(match: ApprovalCardAsk.matches, answer: { $0.answerApprovalCard(speak: $1) }),
        ExplainAskRoute(match: ZoneDayAsk.matches, answer: { $0.answerZoneDay(speak: $1) }),
        ExplainAskRoute(match: CalendarAddAsk.matches, answer: { $0.answerCalendarAdd(speak: $1) }),
        ExplainAskRoute(match: TodoNoticeAsk.matches, answer: { $0.answerTodoNotice(speak: $1) }),
        ExplainAskRoute(match: ScribeStageAsk.matches, answer: { $0.answerScribeStage(speak: $1) }),
        ExplainAskRoute(match: ClosedWingAsk.matches, answer: { $0.answerClosedWings(speak: $1) }),
        ExplainAskRoute(match: RecordlyBannerAsk.matches, answer: { $0.answerRecordlyBanner(speak: $1) }),
        ExplainAskRoute(match: ShelfDropAsk.matches, answer: { $0.answerShelfDrop(speak: $1) }),
        ExplainAskRoute(match: ChatLineAsk.matches, answer: { $0.answerChatLine(speak: $1) }),
        ExplainAskRoute(match: TabRowAsk.matches, answer: { $0.answerTabRow(speak: $1) }),
        ExplainAskRoute(match: DictationChipAsk.matches, answer: { $0.answerDictationChip(speak: $1) }),
        ExplainAskRoute(match: WavesHintAsk.matches, answer: { $0.answerWavesHint(speak: $1) }),
        ExplainAskRoute(match: RecordlyChipAsk.matches, answer: { $0.answerRecordlyChips(speak: $1) }),
        ExplainAskRoute(match: PolyglotBannerAsk.matches, answer: { $0.answerPolyglotBanner(speak: $1) }),
        ExplainAskRoute(match: AwakeMenuAsk.matches, answer: { $0.answerAwakeMenu(speak: $1) }),
        ExplainAskRoute(match: ChatLinkAsk.matches, answer: { $0.answerChatLink(speak: $1) }),
        ExplainAskRoute(match: TilingAccessAsk.matches, answer: { $0.answerTilingAccess(speak: $1) }),
        ExplainAskRoute(match: ScribeLineAsk.matches, answer: { $0.answerScribeLine(speak: $1) }),
        ExplainAskRoute(match: AwakeStatusAsk.matches, answer: { $0.answerAwakeStatus(speak: $1) }),
        ExplainAskRoute(match: RoutineWhenAsk.matches, answer: { $0.answerRoutineWhen(speak: $1) }),
        ExplainAskRoute(match: MemoryBannerAsk.matches, answer: { $0.answerMemoryBanner(speak: $1) }),
        ExplainAskRoute(match: BandShapeAsk.matches, answer: { $0.answerBandShape(speak: $1) }),
        ExplainAskRoute(match: ContinuityButtonAsk.matches, answer: { $0.answerContinuityButtons(speak: $1) }),
        ExplainAskRoute(match: RecordlyClipAsk.matches, answer: { $0.answerRecordlyClip(speak: $1) }),
        ExplainAskRoute(match: ClipboardPageAsk.matches, answer: { $0.answerClipboardPage(speak: $1) }),
        ExplainAskRoute(match: VolumeMarkAsk.matches, answer: { $0.answerVolumeMark(speak: $1) }),
        ExplainAskRoute(match: PrompterPlayAsk.matches, answer: { $0.answerPrompterPlay(speak: $1) }),
        ExplainAskRoute(match: FocusButtonAsk.matches, answer: { $0.answerFocusButtons(speak: $1) }),
        ExplainAskRoute(match: MemoryReviewAsk.matches, answer: { $0.answerMemoryReview(speak: $1) }),
        ExplainAskRoute(match: AlertButtonAsk.matches, answer: { $0.answerAlertButtons(speak: $1) }),
        ExplainAskRoute(match: RoutineEngineAsk.matches, answer: { $0.answerRoutineEngine(speak: $1) }),
        ExplainAskRoute(match: AwakeSideAsk.matches, answer: { $0.answerAwakeSide(speak: $1) }),
        ExplainAskRoute(match: RecordlyNewAsk.matches, answer: { $0.answerRecordlyNew(speak: $1) }),
        ExplainAskRoute(match: ScribeSpeakerAsk.matches, answer: { $0.answerScribeSpeakers(speak: $1) }),
        ExplainAskRoute(match: MusicOpenAsk.matches, answer: { $0.answerMusicOpen(speak: $1) }),
        ExplainAskRoute(match: ShelfSendAsk.matches, answer: { $0.answerShelfSend(speak: $1) }),
        ExplainAskRoute(match: ClipboardPinAsk.matches, answer: { $0.answerClipboardPin(speak: $1) }),
        ExplainAskRoute(match: TodoClearAsk.matches, answer: { $0.answerTodoClear(speak: $1) }),
        ExplainAskRoute(match: PrompterMoveAsk.matches, answer: { $0.answerPrompterMove(speak: $1) }),
        ExplainAskRoute(match: ScribeButtonAsk.matches, answer: { $0.answerScribeButtons(speak: $1) }),
        ExplainAskRoute(match: DictationCopyAsk.matches, answer: { $0.answerDictationCopy(speak: $1) }),
        ExplainAskRoute(match: FocusChipAsk.matches, answer: { $0.answerFocusChips(speak: $1) }),
        ExplainAskRoute(match: TilingPauseAsk.matches, answer: { $0.answerTilingPause(speak: $1) }),
        ExplainAskRoute(match: ChatMenuAsk.matches, answer: { $0.answerChatMenu(speak: $1) }),
        ExplainAskRoute(match: ShelfGroupAsk.matches, answer: { $0.answerShelfGroup(speak: $1) }),
        ExplainAskRoute(match: BandRowAsk.matches, answer: { $0.answerBandRows(speak: $1) }),
        ExplainAskRoute(match: PrompterStartAsk.matches, answer: { $0.answerPrompterStart(speak: $1) }),
        ExplainAskRoute(match: ScribeDeleteAsk.matches, answer: { $0.answerScribeDelete(speak: $1) }),
        ExplainAskRoute(match: FlingStripAsk.matches, answer: { $0.answerFlingStrip(speak: $1) }),
        ExplainAskRoute(match: ScribeInputAsk.matches, answer: { $0.answerScribeInput(speak: $1) }),
        ExplainAskRoute(match: ReminderButtonAsk.matches, answer: { $0.answerReminderButtons(speak: $1) }),
        ExplainAskRoute(match: ChatBarAsk.matches, answer: { $0.answerChatBar(speak: $1) }),
        ExplainAskRoute(match: NotchAlertAsk.matches, answer: { $0.answerNotchAlert(speak: $1) }),
        ExplainAskRoute(match: PrompterSlidesAsk.matches, answer: { $0.answerPrompterSlides(speak: $1) }),
        ExplainAskRoute(match: ModeButtonAsk.matches, answer: { $0.answerModeButtons(speak: $1) }),
        ExplainAskRoute(match: HomeStripAsk.matches, answer: { $0.answerHomeStrip(speak: $1) }),
        ExplainAskRoute(match: ReceiptButtonAsk.matches, answer: { $0.answerReceiptButton(speak: $1) }),
        ExplainAskRoute(match: TodoRowAsk.matches, answer: { $0.answerTodoRow(speak: $1) }),
        ExplainAskRoute(match: CalendarJoinAsk.matches, answer: { $0.answerCalendarJoin(speak: $1) }),
        ExplainAskRoute(match: TilingKeyAsk.matches, answer: { $0.answerTilingKeys(speak: $1) }),
        ExplainAskRoute(match: RecordlyGoAsk.matches, answer: { $0.answerRecordlyGo(speak: $1) }),
        ExplainAskRoute(match: ShelfBrainAsk.matches, answer: { $0.answerShelfBrain(speak: $1) }),
        ExplainAskRoute(match: MusicScrubAsk.matches, answer: { $0.answerMusicScrub(speak: $1) }),
        ExplainAskRoute(match: MuteButtonAsk.matches, answer: { $0.answerMuteButtons(speak: $1) }),
        ExplainAskRoute(match: ChatBubbleAsk.matches, answer: { $0.answerChatBubble(speak: $1) }),
        ExplainAskRoute(match: MeetingCopyAsk.matches, answer: { $0.answerMeetingCopy(speak: $1) }),
        ExplainAskRoute(match: SessionSendAsk.matches, answer: { $0.answerSessionSend(speak: $1) }),
        ExplainAskRoute(match: PolyglotButtonAsk.matches, answer: { $0.answerPolyglotButtons(speak: $1) }),
        ExplainAskRoute(match: HomeEditAsk.matches, answer: { $0.answerHomeEdit(speak: $1) }),
        ExplainAskRoute(match: PackButtonAsk.matches, answer: { $0.answerPackButtons(speak: $1) }),
        ExplainAskRoute(match: PrompterNoteAsk.matches, answer: { $0.answerPrompterNotes(speak: $1) }),
        ExplainAskRoute(match: RuleButtonAsk.matches, answer: { $0.answerRuleButtons(speak: $1) }),
        ExplainAskRoute(match: LicenseButtonAsk.matches, answer: { $0.answerLicenseButtons(speak: $1) }),
        ExplainAskRoute(match: BandStopAsk.matches, answer: { $0.answerBandStop(speak: $1) }),
        ExplainAskRoute(match: ChatFixAsk.matches, answer: { $0.answerChatFix(speak: $1) }),
        ExplainAskRoute(match: VoiceDesignAsk.matches, answer: { $0.answerVoiceDesign(speak: $1) }),
        ExplainAskRoute(match: BrowserButtonAsk.matches, answer: { $0.answerBrowserButton(speak: $1) }),
        ExplainAskRoute(match: AccountButtonAsk.matches, answer: { $0.answerAccountButtons(speak: $1) }),
        ExplainAskRoute(match: HotspotButtonAsk.matches, answer: { $0.answerHotspotButtons(speak: $1) }),
        ExplainAskRoute(match: VoiceTryAsk.matches, answer: { $0.answerVoiceTry(speak: $1) }),
        ExplainAskRoute(match: BeamerPauseAsk.matches, answer: { $0.answerBeamerPause(speak: $1) }),
        ExplainAskRoute(match: CloudKeyAsk.matches, answer: { $0.answerCloudKeys(speak: $1) }),
        ExplainAskRoute(match: SpeechKeyAsk.matches, answer: { $0.answerSpeechKey(speak: $1) }),
        ExplainAskRoute(match: ModeWriteAsk.matches, answer: { $0.answerModeWrite(speak: $1) }),
        ExplainAskRoute(match: PolyglotAppAsk.matches, answer: { $0.answerPolyglotApp(speak: $1) }),
        ExplainAskRoute(match: LabsButtonAsk.matches, answer: { $0.answerLabsButtons(speak: $1) }),
        ExplainAskRoute(match: VocabButtonAsk.matches, answer: { $0.answerVocabButtons(speak: $1) }),
        ExplainAskRoute(match: MicTestAsk.matches, answer: { $0.answerMicTest(speak: $1) }),
        ExplainAskRoute(match: NetButtonAsk.matches, answer: { $0.answerNetButtons(speak: $1) }),
        ExplainAskRoute(match: PermButtonAsk.matches, answer: { $0.answerPermButtons(speak: $1) }),
        ExplainAskRoute(match: BeatButtonAsk.matches, answer: { $0.answerBeatButtons(speak: $1) }),
        ExplainAskRoute(match: EnrollButtonAsk.matches, answer: { $0.answerEnrollButtons(speak: $1) }),
        ExplainAskRoute(match: LaunchButtonAsk.matches, answer: { $0.answerLaunchButtons(speak: $1) }),
        ExplainAskRoute(match: HintButtonAsk.matches, answer: { $0.answerHintButtons(speak: $1) }),
        ExplainAskRoute(match: StickyButtonAsk.matches, answer: { $0.answerStickyButtons(speak: $1) }),
        ExplainAskRoute(match: CatalogButtonAsk.matches, answer: { $0.answerCatalogButtons(speak: $1) }),
        ExplainAskRoute(match: RetryButtonAsk.matches, answer: { $0.answerRetryButtons(speak: $1) }),
        ExplainAskRoute(match: RunButtonAsk.matches, answer: { $0.answerRunButtons(speak: $1) }),
        ExplainAskRoute(match: MeetButtonAsk.matches, answer: { $0.answerMeetButtons(speak: $1) }),
        ExplainAskRoute(match: FlatButtonAsk.matches, answer: { $0.answerFlatButtons(speak: $1) }),
        ExplainAskRoute(match: FolderButtonAsk.matches, answer: { $0.answerFolderButtons(speak: $1) }),
        ExplainAskRoute(match: HistButtonAsk.matches, answer: { $0.answerHistButtons(speak: $1) }),
        ExplainAskRoute(match: WindowButtonAsk.matches, answer: { $0.answerWindowButtons(speak: $1) }),
        ExplainAskRoute(match: ClipButtonAsk.matches, answer: { $0.answerClipButtons(speak: $1) }),
        ExplainAskRoute(match: DropButtonAsk.matches, answer: { $0.answerDropButtons(speak: $1) }),
        ExplainAskRoute(match: BeamButtonAsk.matches, answer: { $0.answerBeamButtons(speak: $1) }),
        ExplainAskRoute(match: BellButtonAsk.matches, answer: { $0.answerBellButtons(speak: $1) }),
        ExplainAskRoute(match: AppsButtonAsk.matches, answer: { $0.answerAppsButtons(speak: $1) }),
        ExplainAskRoute(match: UndoButtonAsk.matches, answer: { $0.answerUndoButtons(speak: $1) }),
        ExplainAskRoute(match: SeatButtonAsk.matches, answer: { $0.answerSeatButtons(speak: $1) }),
        ExplainAskRoute(match: MarkButtonAsk.matches, answer: { $0.answerMarkButtons(speak: $1) }),
        ExplainAskRoute(match: SceneButtonAsk.matches, answer: { $0.answerSceneButtons(speak: $1) }),
        ExplainAskRoute(match: NameButtonAsk.matches, answer: { $0.answerNameButtons(speak: $1) }),
        ExplainAskRoute(match: ExtButtonAsk.matches, answer: { $0.answerExtButtons(speak: $1) }),
        ExplainAskRoute(match: JoinButtonAsk.matches, answer: { $0.answerJoinButtons(speak: $1) }),
        ExplainAskRoute(match: HearButtonAsk.matches, answer: { $0.answerHearButtons(speak: $1) }),
        ExplainAskRoute(match: PanelButtonAsk.matches, answer: { $0.answerPanelButtons(speak: $1) }),
        ExplainAskRoute(match: AddButtonAsk.matches, answer: { $0.answerAddButtons(speak: $1) }),
        ExplainAskRoute(match: CardButtonAsk.matches, answer: { $0.answerCardButtons(speak: $1) }),
        ExplainAskRoute(match: SideButtonAsk.matches, answer: { $0.answerSideButtons(speak: $1) }),
        ExplainAskRoute(match: ConfirmButtonAsk.matches, answer: { $0.answerConfirmButtons(speak: $1) }),
        ExplainAskRoute(match: NotesButtonAsk.matches, answer: { $0.answerNotesButtons(speak: $1) }),
        ExplainAskRoute(match: PageButtonAsk.matches, answer: { $0.answerPageButtons(speak: $1) }),
        ExplainAskRoute(match: ShotButtonAsk.matches, answer: { $0.answerShotButtons(speak: $1) }),
        ExplainAskRoute(match: MemoryButtonAsk.matches, answer: { $0.answerMemoryButtons(speak: $1) }),
        ExplainAskRoute(match: BlockButtonAsk.matches, answer: { $0.answerBlockButtons(speak: $1) }),
        ExplainAskRoute(match: CamButtonAsk.matches, answer: { $0.answerCamButtons(speak: $1) }),
        ExplainAskRoute(match: EventButtonAsk.matches, answer: { $0.answerEventButtons(speak: $1) }),
        ExplainAskRoute(match: AssignButtonAsk.matches, answer: { $0.answerAssignButtons(speak: $1) }),
        ExplainAskRoute(match: TabButtonAsk.matches, answer: { $0.answerTabButtons(speak: $1) }),
        ExplainAskRoute(match: LoopButtonAsk.matches, answer: { $0.answerLoopButtons(speak: $1) }),
        ExplainAskRoute(match: TeachButtonAsk.matches, answer: { $0.answerTeachButtons(speak: $1) }),
        ExplainAskRoute(match: KeepButtonAsk.matches, answer: { $0.answerKeepButtons(speak: $1) }),
        ExplainAskRoute(match: LogButtonAsk.matches, answer: { $0.answerLogButtons(speak: $1) }),
        ExplainAskRoute(match: DayButtonAsk.matches, answer: { $0.answerDayButtons(speak: $1) }),
        ExplainAskRoute(match: DrawButtonAsk.matches, answer: { $0.answerDrawButtons(speak: $1) }),
        ExplainAskRoute(match: JevButtonAsk.matches, answer: { $0.answerJevButtons(speak: $1) }),
        ExplainAskRoute(match: YouButtonAsk.matches, answer: { $0.answerYouButtons(speak: $1) }),
        ExplainAskRoute(match: ModelButtonAsk.matches, answer: { $0.answerModelButtons(speak: $1) }),
        ExplainAskRoute(match: WakeButtonAsk.matches, answer: { $0.answerWakeButtons(speak: $1) }),
        ExplainAskRoute(match: WipeButtonAsk.matches, answer: { $0.answerWipeButtons(speak: $1) }),
        ExplainAskRoute(match: JevKeyAsk.matches, answer: { $0.answerJevKeyButtons(speak: $1) }),
        ExplainAskRoute(match: VaultButtonAsk.matches, answer: { $0.answerVaultButtons(speak: $1) }),
        ExplainAskRoute(match: LimitButtonAsk.matches, answer: { $0.answerLimitButtons(speak: $1) }),
        ExplainAskRoute(match: ChimeButtonAsk.matches, answer: { $0.answerChimeButtons(speak: $1) }),
        ExplainAskRoute(match: AddRoutineAsk.matches, answer: { $0.answerAddRoutineButtons(speak: $1) }),
        ExplainAskRoute(match: UseButtonAsk.matches, answer: { $0.answerUseButtons(speak: $1) }),
        ExplainAskRoute(match: SizeButtonAsk.matches, answer: { $0.answerSizeButtons(speak: $1) }),
        ExplainAskRoute(match: NoteButtonAsk.matches, answer: { $0.answerNoteButtons(speak: $1) }),
        ExplainAskRoute(match: AboutButtonAsk.matches, answer: { $0.answerAboutButtons(speak: $1) }),
        ExplainAskRoute(match: EngineButtonAsk.matches, answer: { $0.answerEngineButtons(speak: $1) }),
        ExplainAskRoute(match: WikiButtonAsk.matches, answer: { $0.answerWikiButtons(speak: $1) }),
        ExplainAskRoute(match: ModeRowAsk.matches, answer: { $0.answerModeRows(speak: $1) }),
        ExplainAskRoute(match: NoticeButtonAsk.matches, answer: { $0.answerNoticeButtons(speak: $1) }),
        ExplainAskRoute(match: MemoryBarAsk.matches, answer: { $0.answerMemoryBar(speak: $1) }),
        ExplainAskRoute(match: TalkButtonAsk.matches, answer: { $0.answerTalkButtons(speak: $1) }),
        ExplainAskRoute(match: ConnButtonAsk.matches, answer: { $0.answerConnButtons(speak: $1) }),
        ExplainAskRoute(match: VaultSendAsk.matches, answer: { $0.answerVaultSend(speak: $1) }),
        ExplainAskRoute(match: AllowRowAsk.matches, answer: { $0.answerAllowRows(speak: $1) }),
        ExplainAskRoute(match: LookButtonAsk.matches, answer: { $0.answerLookButtons(speak: $1) }),
        ExplainAskRoute(match: DateAllowAsk.matches, answer: { $0.answerDateButtons(speak: $1) }),
        ExplainAskRoute(match: CuePlayAsk.matches, answer: { $0.answerCuePlay(speak: $1) }),
        ExplainAskRoute(match: DiskAllowAsk.matches, answer: { $0.answerDiskButtons(speak: $1) }),
        ExplainAskRoute(match: AgentPickAsk.matches, answer: { $0.answerAgentButtons(speak: $1) }),
        ExplainAskRoute(match: VerdictButtonAsk.matches, answer: { $0.answerVerdictButtons(speak: $1) }),
        ExplainAskRoute(match: HomeCardAsk.matches, answer: { $0.answerHomeCardButtons(speak: $1) }),
        ExplainAskRoute(match: AgentRowAsk.matches, answer: { $0.answerAgentRows(speak: $1) }),
        ExplainAskRoute(match: PaceButtonAsk.matches, answer: { $0.answerPaceButtons(speak: $1) }),
        ExplainAskRoute(match: GraphButtonAsk.matches, answer: { $0.answerGraphButtons(speak: $1) }),
        ExplainAskRoute(match: LlmButtonAsk.matches, answer: { $0.answerLlmButtons(speak: $1) }),
        ExplainAskRoute(match: InstallButtonAsk.matches, answer: { $0.answerInstallButtons(speak: $1) }),
        ExplainAskRoute(match: ForgetButtonAsk.matches, answer: { $0.answerForgetButtons(speak: $1) }),
        ExplainAskRoute(match: HookButtonAsk.matches, answer: { $0.answerHookButtons(speak: $1) }),
        ExplainAskRoute(match: ExportChipAsk.matches, answer: { $0.answerExportChips(speak: $1) }),
        ExplainAskRoute(match: DeskButtonAsk.matches, answer: { $0.answerDeskButtons(speak: $1) }),
        ExplainAskRoute(match: LangButtonAsk.matches, answer: { $0.answerLangButtons(speak: $1) }),
        ExplainAskRoute(match: MacButtonAsk.matches, answer: { $0.answerMacButtons(speak: $1) }),
        ExplainAskRoute(match: TwinButtonAsk.matches, answer: { $0.answerTwinButtons(speak: $1) }),
        ExplainAskRoute(match: DirectButtonAsk.matches, answer: { $0.answerDirectButtons(speak: $1) }),
        ExplainAskRoute(match: ScriptButtonAsk.matches, answer: { $0.answerScriptButtons(speak: $1) }),
        ExplainAskRoute(match: RelateButtonAsk.matches, answer: { $0.answerRelateButtons(speak: $1) }),
        ExplainAskRoute(match: OrbitButtonAsk.matches, answer: { $0.answerOrbitButtons(speak: $1) }),
        ExplainAskRoute(match: ResetButtonAsk.matches, answer: { $0.answerResetButtons(speak: $1) }),
        ExplainAskRoute(match: SourceButtonAsk.matches, answer: { $0.answerSourceButtons(speak: $1) }),
        ExplainAskRoute(match: WarnButtonAsk.matches, answer: { $0.answerWarnButtons(speak: $1) }),
        ExplainAskRoute(match: ProbeButtonAsk.matches, answer: { $0.answerProbeButtons(speak: $1) }),
        ExplainAskRoute(match: KokoroButtonAsk.matches, answer: { $0.answerKokoroButtons(speak: $1) }),
        ExplainAskRoute(match: GearButtonAsk.matches, answer: { $0.answerGearButtons(speak: $1) }),
        ExplainAskRoute(match: WordButtonAsk.matches, answer: { $0.answerWordButtons(speak: $1) }),
        ExplainAskRoute(match: LearnUndoAsk.matches, answer: { $0.answerLearnUndo(speak: $1) }),
        ExplainAskRoute(match: HoldButtonAsk.matches, answer: { $0.answerHoldButtons(speak: $1) }),
        ExplainAskRoute(match: PastButtonAsk.matches, answer: { $0.answerPastButtons(speak: $1) }),
        ExplainAskRoute(match: MurmurButtonAsk.matches, answer: { $0.answerMurmurButtons(speak: $1) }),
        ExplainAskRoute(match: PitchButtonAsk.matches, answer: { $0.answerPitchButtons(speak: $1) }),
        ExplainAskRoute(match: RestartButtonAsk.matches, answer: { $0.answerRestartButtons(speak: $1) }),
        ExplainAskRoute(match: SealButtonAsk.matches, answer: { $0.answerSealButtons(speak: $1) }),
        ExplainAskRoute(match: PopButtonAsk.matches, answer: { $0.answerPopButtons(speak: $1) }),
        ExplainAskRoute(match: DoseButtonAsk.matches, answer: { $0.answerDoseButtons(speak: $1) }),
        ExplainAskRoute(match: BinButtonAsk.matches, answer: { $0.answerBinButtons(speak: $1) }),
    ]
}

extension AboutButtonDraw: ExplainDrawPlan {}
extension AccessSetDraw: ExplainDrawPlan {}
extension AccountButtonDraw: ExplainDrawPlan {}
extension ActionMissDraw: ExplainDrawPlan {}
extension AddButtonDraw: ExplainDrawPlan {}
extension AddRoutineDraw: ExplainDrawPlan {}
extension AgendaCardDraw: ExplainDrawPlan {}
extension AgendaDraw: ExplainDrawPlan {}
extension AgentCardDraw: ExplainDrawPlan {}
extension AgentFinishDraw: ExplainDrawPlan {}
extension AgentListDraw: ExplainDrawPlan {}
extension AgentNoteDraw: ExplainDrawPlan {}
extension AgentNudgeDraw: ExplainDrawPlan {}
extension AgentOffDraw: ExplainDrawPlan {}
extension AgentPickDraw: ExplainDrawPlan {}
extension AgentRowDraw: ExplainDrawPlan {}
extension AgentStartDraw: ExplainDrawPlan {}
extension AgentStatusDraw: ExplainDrawPlan {}
extension AgentWorkDraw: ExplainDrawPlan {}
extension AlertButtonDraw: ExplainDrawPlan {}
extension AlertGroupsDraw: ExplainDrawPlan {}
extension AlertMirrorDraw: ExplainDrawPlan {}
extension AlertStatusDraw: ExplainDrawPlan {}
extension AllowRowDraw: ExplainDrawPlan {}
extension AnswerFailDraw: ExplainDrawPlan {}
extension AnswerPathDraw: ExplainDrawPlan {}
extension AppCloseDraw: ExplainDrawPlan {}
extension AppLaunchDraw: ExplainDrawPlan {}
extension ApprovalCardDraw: ExplainDrawPlan {}
extension ApprovalDraw: ExplainDrawPlan {}
extension AppsButtonDraw: ExplainDrawPlan {}
extension ArrivalLightsDraw: ExplainDrawPlan {}
extension AskFinishDraw: ExplainDrawPlan {}
extension AskLeftDraw: ExplainDrawPlan {}
extension AskWordsDraw: ExplainDrawPlan {}
extension AssignButtonDraw: ExplainDrawPlan {}
extension AssistantMissDraw: ExplainDrawPlan {}
extension AwakeHoldDraw: ExplainDrawPlan {}
extension AwakeMenuDraw: ExplainDrawPlan {}
extension AwakeRunDraw: ExplainDrawPlan {}
extension AwakeSideDraw: ExplainDrawPlan {}
extension AwakeStatusDraw: ExplainDrawPlan {}
extension BadPlanDraw: ExplainDrawPlan {}
extension BandLiveDraw: ExplainDrawPlan {}
extension BandRowDraw: ExplainDrawPlan {}
extension BandSetupDraw: ExplainDrawPlan {}
extension BandShapeDraw: ExplainDrawPlan {}
extension BandStopDraw: ExplainDrawPlan {}
extension BannerSetupDraw: ExplainDrawPlan {}
extension BatteryCardDraw: ExplainDrawPlan {}
extension BatteryDraw: ExplainDrawPlan {}
extension BeamButtonDraw: ExplainDrawPlan {}
extension BeamerDraw: ExplainDrawPlan {}
extension BeamerMissDraw: ExplainDrawPlan {}
extension BeamerPauseDraw: ExplainDrawPlan {}
extension BeamerPlaceDraw: ExplainDrawPlan {}
extension BeamerSetupDraw: ExplainDrawPlan {}
extension BeatButtonDraw: ExplainDrawPlan {}
extension BellButtonDraw: ExplainDrawPlan {}
extension BinButtonDraw: ExplainDrawPlan {}
extension BlockButtonDraw: ExplainDrawPlan {}
extension BrainSetupDraw: ExplainDrawPlan {}
extension BrainTodayDraw: ExplainDrawPlan {}
extension BrightnessLevelDraw: ExplainDrawPlan {}
extension BrowserAgentDraw: ExplainDrawPlan {}
extension BrowserButtonDraw: ExplainDrawPlan {}
extension BrowserSetupDraw: ExplainDrawPlan {}
extension BrowserStoppedDraw: ExplainDrawPlan {}
extension CalendarAccessDraw: ExplainDrawPlan {}
extension CalendarAddDraw: ExplainDrawPlan {}
extension CalendarEventDraw: ExplainDrawPlan {}
extension CalendarFailDraw: ExplainDrawPlan {}
extension CalendarGridDraw: ExplainDrawPlan {}
extension CalendarJoinDraw: ExplainDrawPlan {}
extension CalendarPageDraw: ExplainDrawPlan {}
extension CalendarSideDraw: ExplainDrawPlan {}
extension CamButtonDraw: ExplainDrawPlan {}
extension CantDirectDraw: ExplainDrawPlan {}
extension CapsLockDraw: ExplainDrawPlan {}
extension CaptionSetupDraw: ExplainDrawPlan {}
extension CardButtonDraw: ExplainDrawPlan {}
extension CardStyleDraw: ExplainDrawPlan {}
extension CatalogButtonDraw: ExplainDrawPlan {}
extension ChatBarDraw: ExplainDrawPlan {}
extension ChatBubbleDraw: ExplainDrawPlan {}
extension ChatCountDraw: ExplainDrawPlan {}
extension ChatFixDraw: ExplainDrawPlan {}
extension ChatHubDraw: ExplainDrawPlan {}
extension ChatLineDraw: ExplainDrawPlan {}
extension ChatLinkDraw: ExplainDrawPlan {}
extension ChatMenuDraw: ExplainDrawPlan {}
extension ChatModelDraw: ExplainDrawPlan {}
extension ChatPaneDraw: ExplainDrawPlan {}
extension ChatSearchDraw: ExplainDrawPlan {}
extension ChatShortcutDraw: ExplainDrawPlan {}
extension ChimeButtonDraw: ExplainDrawPlan {}
extension ChimeLoudDraw: ExplainDrawPlan {}
extension ChoiceDraw: ExplainDrawPlan {}
extension ChoiceMissDraw: ExplainDrawPlan {}
extension ChromeLinkDraw: ExplainDrawPlan {}
extension CityTimeDraw: ExplainDrawPlan {}
extension ClaudeToolDraw: ExplainDrawPlan {}
extension ClickLeftDraw: ExplainDrawPlan {}
extension ClickMissDraw: ExplainDrawPlan {}
extension ClickOffDraw: ExplainDrawPlan {}
extension ClipButtonDraw: ExplainDrawPlan {}
extension ClipKindsDraw: ExplainDrawPlan {}
extension ClipSearchDraw: ExplainDrawPlan {}
extension ClipTextDraw: ExplainDrawPlan {}
extension ClipboardCountDraw: ExplainDrawPlan {}
extension ClipboardFilterDraw: ExplainDrawPlan {}
extension ClipboardPageDraw: ExplainDrawPlan {}
extension ClipboardPinDraw: ExplainDrawPlan {}
extension ClockCardDraw: ExplainDrawPlan {}
extension ClockDraw: ExplainDrawPlan {}
extension ClosedWingDraw: ExplainDrawPlan {}
extension CloudKeyDraw: ExplainDrawPlan {}
extension CloudVoiceDraw: ExplainDrawPlan {}
extension CodingSetupDraw: ExplainDrawPlan {}
extension CommandSetupDraw: ExplainDrawPlan {}
extension CompanionDraw: ExplainDrawPlan {}
extension ConfirmButtonDraw: ExplainDrawPlan {}
extension ConnButtonDraw: ExplainDrawPlan {}
extension ContinuityButtonDraw: ExplainDrawPlan {}
extension ControlOffDraw: ExplainDrawPlan {}
extension CountCardDraw: ExplainDrawPlan {}
extension CountdownDraw: ExplainDrawPlan {}
extension CuePlayDraw: ExplainDrawPlan {}
extension CueSoundsDraw: ExplainDrawPlan {}
extension DarkModeDraw: ExplainDrawPlan {}
extension DateAllowDraw: ExplainDrawPlan {}
extension DateDraw: ExplainDrawPlan {}
extension DayButtonDraw: ExplainDrawPlan {}
extension DayEventsDraw: ExplainDrawPlan {}
extension DayRowDraw: ExplainDrawPlan {}
extension DayToDayDraw: ExplainDrawPlan {}
extension DeclinedStopDraw: ExplainDrawPlan {}
extension DefaultAgentDraw: ExplainDrawPlan {}
extension DeskButtonDraw: ExplainDrawPlan {}
extension DictateHearDraw: ExplainDrawPlan {}
extension DictateSwitchDraw: ExplainDrawPlan {}
extension DictationChipDraw: ExplainDrawPlan {}
extension DictationCopyDraw: ExplainDrawPlan {}
extension DictationKeepDraw: ExplainDrawPlan {}
extension DictationListDraw: ExplainDrawPlan {}
extension DictationLiveDraw: ExplainDrawPlan {}
extension DictationModeDraw: ExplainDrawPlan {}
extension DictationRecordDraw: ExplainDrawPlan {}
extension DictationSetupDraw: ExplainDrawPlan {}
extension DictationShownDraw: ExplainDrawPlan {}
extension DictationSoundDraw: ExplainDrawPlan {}
extension DictationWordsDraw: ExplainDrawPlan {}
extension DirectButtonDraw: ExplainDrawPlan {}
extension DiskAllowDraw: ExplainDrawPlan {}
extension DocumentGoneDraw: ExplainDrawPlan {}
extension DocumentMissDraw: ExplainDrawPlan {}
extension DoseButtonDraw: ExplainDrawPlan {}
extension DrawButtonDraw: ExplainDrawPlan {}
extension DrawnSizeDraw: ExplainDrawPlan {}
extension DriveAccessDraw: ExplainDrawPlan {}
extension DriveAutonomyDraw: ExplainDrawPlan {}
extension DriveBusyDraw: ExplainDrawPlan {}
extension DropButtonDraw: ExplainDrawPlan {}
extension EarbudsStatusDraw: ExplainDrawPlan {}
extension EarlyStopDraw: ExplainDrawPlan {}
extension ElementMissDraw: ExplainDrawPlan {}
extension EndpointMissDraw: ExplainDrawPlan {}
extension EngineButtonDraw: ExplainDrawPlan {}
extension EnrollButtonDraw: ExplainDrawPlan {}
extension EventButtonDraw: ExplainDrawPlan {}
extension EverydayLightsDraw: ExplainDrawPlan {}
extension ExplainHearDraw: ExplainDrawPlan {}
extension ExplainSetupDraw: ExplainDrawPlan {}
extension ExportChipDraw: ExplainDrawPlan {}
extension ExtButtonDraw: ExplainDrawPlan {}
extension ExtraKeyDraw: ExplainDrawPlan {}
extension ExtraModeDraw: ExplainDrawPlan {}
extension ExtraOfferDraw: ExplainDrawPlan {}
extension ExtraSoundsDraw: ExplainDrawPlan {}
extension FaceDraw: ExplainDrawPlan {}
extension FacePresenceSetDraw: ExplainDrawPlan {}
extension FastPathDraw: ExplainDrawPlan {}
extension FeedbackSetupDraw: ExplainDrawPlan {}
extension FeelsCardDraw: ExplainDrawPlan {}
extension FieldMissDraw: ExplainDrawPlan {}
extension FileFoundDraw: ExplainDrawPlan {}
extension FindMissDraw: ExplainDrawPlan {}
extension FlatButtonDraw: ExplainDrawPlan {}
extension FlickSetupDraw: ExplainDrawPlan {}
extension FlingNearbyDraw: ExplainDrawPlan {}
extension FlingPeerDraw: ExplainDrawPlan {}
extension FlingSetupDraw: ExplainDrawPlan {}
extension FlingStripDraw: ExplainDrawPlan {}
extension FocusButtonDraw: ExplainDrawPlan {}
extension FocusCardDraw: ExplainDrawPlan {}
extension FocusChipDraw: ExplainDrawPlan {}
extension FocusClockDraw: ExplainDrawPlan {}
extension FocusLengthDraw: ExplainDrawPlan {}
extension FocusRingDraw: ExplainDrawPlan {}
extension FocusRoundsDraw: ExplainDrawPlan {}
extension FocusSessionDraw: ExplainDrawPlan {}
extension FolderButtonDraw: ExplainDrawPlan {}
extension FolderMissDraw: ExplainDrawPlan {}
extension FolderScopeDraw: ExplainDrawPlan {}
extension ForgetAskDraw: ExplainDrawPlan {}
extension ForgetButtonDraw: ExplainDrawPlan {}
extension ForgetMissDraw: ExplainDrawPlan {}
extension ForgotDraw: ExplainDrawPlan {}
extension FreezeSetupDraw: ExplainDrawPlan {}
extension FrontAppDraw: ExplainDrawPlan {}
extension FullerAnswerDraw: ExplainDrawPlan {}
extension GatewayDraw: ExplainDrawPlan {}
extension GearButtonDraw: ExplainDrawPlan {}
extension GrantSetDraw: ExplainDrawPlan {}
extension GraphButtonDraw: ExplainDrawPlan {}
extension HaloArmDraw: ExplainDrawPlan {}
extension HaloEntranceDraw: ExplainDrawPlan {}
extension HaloLightDraw: ExplainDrawPlan {}
extension HaloMeasureDraw: ExplainDrawPlan {}
extension HaloWashDraw: ExplainDrawPlan {}
extension HearButtonDraw: ExplainDrawPlan {}
extension HearDraw: ExplainDrawPlan {}
extension HeatDraw: ExplainDrawPlan {}
extension HeyZeusDraw: ExplainDrawPlan {}
extension HintButtonDraw: ExplainDrawPlan {}
extension HistButtonDraw: ExplainDrawPlan {}
extension HoldButtonDraw: ExplainDrawPlan {}
extension HomeBackdropDraw: ExplainDrawPlan {}
extension HomeCardDraw: ExplainDrawPlan {}
extension HomeCardsDraw: ExplainDrawPlan {}
extension HomeEditDraw: ExplainDrawPlan {}
extension HomeFrameDraw: ExplainDrawPlan {}
extension HomeLaterDraw: ExplainDrawPlan {}
extension HomeNoteDraw: ExplainDrawPlan {}
extension HomeStripDraw: ExplainDrawPlan {}
extension HomeStylesDraw: ExplainDrawPlan {}
extension HookButtonDraw: ExplainDrawPlan {}
extension HookShowDraw: ExplainDrawPlan {}
extension HotspotButtonDraw: ExplainDrawPlan {}
extension HotspotSetupDraw: ExplainDrawPlan {}
extension HourStripDraw: ExplainDrawPlan {}
extension HudExtrasDraw: ExplainDrawPlan {}
extension InsomniaSetupDraw: ExplainDrawPlan {}
extension InstallButtonDraw: ExplainDrawPlan {}
extension JevButtonDraw: ExplainDrawPlan {}
extension JevKeyDraw: ExplainDrawPlan {}
extension JevSetupDraw: ExplainDrawPlan {}
extension JoinButtonDraw: ExplainDrawPlan {}
extension KeepAwakeDraw: ExplainDrawPlan {}
extension KeepAwakeSetupDraw: ExplainDrawPlan {}
extension KeepButtonDraw: ExplainDrawPlan {}
extension KeyUnknownDraw: ExplainDrawPlan {}
extension KeywordSetupDraw: ExplainDrawPlan {}
extension KokoroButtonDraw: ExplainDrawPlan {}
extension KokoroSetupDraw: ExplainDrawPlan {}
extension LabsButtonDraw: ExplainDrawPlan {}
extension LangButtonDraw: ExplainDrawPlan {}
extension LanguagePackDraw: ExplainDrawPlan {}
extension LaunchButtonDraw: ExplainDrawPlan {}
extension LearnUndoDraw: ExplainDrawPlan {}
extension LearnedBoardDraw: ExplainDrawPlan {}
extension LeftAloneDraw: ExplainDrawPlan {}
extension LeftOutDraw: ExplainDrawPlan {}
extension LicenseButtonDraw: ExplainDrawPlan {}
extension LicenseDraw: ExplainDrawPlan {}
extension LidStatusDraw: ExplainDrawPlan {}
extension LimitButtonDraw: ExplainDrawPlan {}
extension LinkMissDraw: ExplainDrawPlan {}
extension LiveTouchDraw: ExplainDrawPlan {}
extension LivesDraw: ExplainDrawPlan {}
extension LlmButtonDraw: ExplainDrawPlan {}
extension LocalAccessDraw: ExplainDrawPlan {}
extension LockChimeDraw: ExplainDrawPlan {}
extension LockFailDraw: ExplainDrawPlan {}
extension LogButtonDraw: ExplainDrawPlan {}
extension LookButtonDraw: ExplainDrawPlan {}
extension LoopButtonDraw: ExplainDrawPlan {}
extension LoopStopDraw: ExplainDrawPlan {}
extension LyricShowDraw: ExplainDrawPlan {}
extension MacButtonDraw: ExplainDrawPlan {}
extension MarkButtonDraw: ExplainDrawPlan {}
extension MediaDraw: ExplainDrawPlan {}
extension MeetButtonDraw: ExplainDrawPlan {}
extension MeetingCopyDraw: ExplainDrawPlan {}
extension MeetingDraw: ExplainDrawPlan {}
extension MeetingListDraw: ExplainDrawPlan {}
extension MeetingNotesDraw: ExplainDrawPlan {}
extension MemoryBannerDraw: ExplainDrawPlan {}
extension MemoryBarDraw: ExplainDrawPlan {}
extension MemoryButtonDraw: ExplainDrawPlan {}
extension MemoryKeptDraw: ExplainDrawPlan {}
extension MemoryLearnDraw: ExplainDrawPlan {}
extension MemoryPagesDraw: ExplainDrawPlan {}
extension MemoryReviewDraw: ExplainDrawPlan {}
extension MemoryUnchangedDraw: ExplainDrawPlan {}
extension MemoryUnreadDraw: ExplainDrawPlan {}
extension MenuMissDraw: ExplainDrawPlan {}
extension MicTestDraw: ExplainDrawPlan {}
extension MissingPieceDraw: ExplainDrawPlan {}
extension ModeButtonDraw: ExplainDrawPlan {}
extension ModeRowDraw: ExplainDrawPlan {}
extension ModeWriteDraw: ExplainDrawPlan {}
extension ModelButtonDraw: ExplainDrawPlan {}
extension ModelCapDraw: ExplainDrawPlan {}
extension MonthCardDraw: ExplainDrawPlan {}
extension MurmurButtonDraw: ExplainDrawPlan {}
extension MusicButtonsDraw: ExplainDrawPlan {}
extension MusicCardDraw: ExplainDrawPlan {}
extension MusicHoldDraw: ExplainDrawPlan {}
extension MusicLightsDraw: ExplainDrawPlan {}
extension MusicOpenDraw: ExplainDrawPlan {}
extension MusicScrubDraw: ExplainDrawPlan {}
extension MusicSourceDraw: ExplainDrawPlan {}
extension MuteButtonDraw: ExplainDrawPlan {}
extension NameButtonDraw: ExplainDrawPlan {}
extension NetButtonDraw: ExplainDrawPlan {}
extension NewChatFormDraw: ExplainDrawPlan {}
extension NextCardDraw: ExplainDrawPlan {}
extension NextEventDraw: ExplainDrawPlan {}
extension NextReminderDraw: ExplainDrawPlan {}
extension NoAIDraw: ExplainDrawPlan {}
extension NoFieldDraw: ExplainDrawPlan {}
extension NoGoalDraw: ExplainDrawPlan {}
extension NoTabDraw: ExplainDrawPlan {}
extension NoTimerDraw: ExplainDrawPlan {}
extension NotFieldDraw: ExplainDrawPlan {}
extension NotReadyDraw: ExplainDrawPlan {}
extension NotchAlertDraw: ExplainDrawPlan {}
extension NotchCloseDraw: ExplainDrawPlan {}
extension NotchFitDraw: ExplainDrawPlan {}
extension NotchLightsDraw: ExplainDrawPlan {}
extension NotchOpenDraw: ExplainDrawPlan {}
extension NotchPlaceDraw: ExplainDrawPlan {}
extension NotchShapeDraw: ExplainDrawPlan {}
extension NotchlessDraw: ExplainDrawPlan {}
extension NoteButtonDraw: ExplainDrawPlan {}
extension NoteDraw: ExplainDrawPlan {}
extension NotesButtonDraw: ExplainDrawPlan {}
extension NoticeButtonDraw: ExplainDrawPlan {}
extension NotifySetupDraw: ExplainDrawPlan {}
extension NowPlayingDraw: ExplainDrawPlan {}
extension OfferSetupDraw: ExplainDrawPlan {}
extension OpenPageDraw: ExplainDrawPlan {}
extension OrbitButtonDraw: ExplainDrawPlan {}
extension OtherAppsDraw: ExplainDrawPlan {}
extension OutputDraw: ExplainDrawPlan {}
extension PaceButtonDraw: ExplainDrawPlan {}
extension PackButtonDraw: ExplainDrawPlan {}
extension PageBlockDraw: ExplainDrawPlan {}
extension PageButtonDraw: ExplainDrawPlan {}
extension PageListDraw: ExplainDrawPlan {}
extension PageStaleDraw: ExplainDrawPlan {}
extension PageTargetDraw: ExplainDrawPlan {}
extension PageUntouchedDraw: ExplainDrawPlan {}
extension PairListDraw: ExplainDrawPlan {}
extension PanelButtonDraw: ExplainDrawPlan {}
extension PastButtonDraw: ExplainDrawPlan {}
extension PasteSetupDraw: ExplainDrawPlan {}
extension PermButtonDraw: ExplainDrawPlan {}
extension PickerSetupDraw: ExplainDrawPlan {}
extension PitchButtonDraw: ExplainDrawPlan {}
extension PlaybackModeDraw: ExplainDrawPlan {}
extension PointRouteDraw: ExplainDrawPlan {}
extension PointSecretDraw: ExplainDrawPlan {}
extension PointTrailDraw: ExplainDrawPlan {}
extension PointerBuddyDraw: ExplainDrawPlan {}
extension PointerGlideDraw: ExplainDrawPlan {}
extension PointingKeysDraw: ExplainDrawPlan {}
extension PolyglotAppDraw: ExplainDrawPlan {}
extension PolyglotBannerDraw: ExplainDrawPlan {}
extension PolyglotBarDraw: ExplainDrawPlan {}
extension PolyglotButtonDraw: ExplainDrawPlan {}
extension PolyglotChordDraw: ExplainDrawPlan {}
extension PolyglotOffDraw: ExplainDrawPlan {}
extension PolyglotSetupDraw: ExplainDrawPlan {}
extension PolyglotStatusDraw: ExplainDrawPlan {}
extension PopButtonDraw: ExplainDrawPlan {}
extension PresentStepsDraw: ExplainDrawPlan {}
extension ProactiveSetupDraw: ExplainDrawPlan {}
extension ProbeButtonDraw: ExplainDrawPlan {}
extension ProjectMissDraw: ExplainDrawPlan {}
extension ProjectOpenDraw: ExplainDrawPlan {}
extension PrompterDraw: ExplainDrawPlan {}
extension PrompterMoveDraw: ExplainDrawPlan {}
extension PrompterNoteDraw: ExplainDrawPlan {}
extension PrompterPlayDraw: ExplainDrawPlan {}
extension PrompterRollDraw: ExplainDrawPlan {}
extension PrompterSetupDraw: ExplainDrawPlan {}
extension PrompterSlidesDraw: ExplainDrawPlan {}
extension PrompterStartDraw: ExplainDrawPlan {}
extension PrompterWindowDraw: ExplainDrawPlan {}
extension ProviderDraw: ExplainDrawPlan {}
extension QuickTodoDraw: ExplainDrawPlan {}
extension QuietSetupDraw: ExplainDrawPlan {}
extension RainDraw: ExplainDrawPlan {}
extension ReceiptButtonDraw: ExplainDrawPlan {}
extension ReceiveSetupDraw: ExplainDrawPlan {}
extension RecordingStatusDraw: ExplainDrawPlan {}
extension RecordlyBannerDraw: ExplainDrawPlan {}
extension RecordlyButtonDraw: ExplainDrawPlan {}
extension RecordlyCaptureDraw: ExplainDrawPlan {}
extension RecordlyChipDraw: ExplainDrawPlan {}
extension RecordlyClipDraw: ExplainDrawPlan {}
extension RecordlyClockDraw: ExplainDrawPlan {}
extension RecordlyExportDraw: ExplainDrawPlan {}
extension RecordlyGoDraw: ExplainDrawPlan {}
extension RecordlyNewDraw: ExplainDrawPlan {}
extension RecordlyScreenDraw: ExplainDrawPlan {}
extension RelateButtonDraw: ExplainDrawPlan {}
extension ReminderButtonDraw: ExplainDrawPlan {}
extension ReminderCountDraw: ExplainDrawPlan {}
extension ReminderDraw: ExplainDrawPlan {}
extension ReminderLineDraw: ExplainDrawPlan {}
extension ReminderListDraw: ExplainDrawPlan {}
extension ReportMissDraw: ExplainDrawPlan {}
extension ReportSavedDraw: ExplainDrawPlan {}
extension ResearchAskDraw: ExplainDrawPlan {}
extension ResearchBusyDraw: ExplainDrawPlan {}
extension ResearchSetupDraw: ExplainDrawPlan {}
extension ResearchSourceDraw: ExplainDrawPlan {}
extension ResearchStartDraw: ExplainDrawPlan {}
extension ResetButtonDraw: ExplainDrawPlan {}
extension RestartButtonDraw: ExplainDrawPlan {}
extension RetryButtonDraw: ExplainDrawPlan {}
extension RoutineEngineDraw: ExplainDrawPlan {}
extension RoutineHistoryDraw: ExplainDrawPlan {}
extension RoutineListDraw: ExplainDrawPlan {}
extension RoutineSavedDraw: ExplainDrawPlan {}
extension RoutineWhenDraw: ExplainDrawPlan {}
extension RuleButtonDraw: ExplainDrawPlan {}
extension RunButtonDraw: ExplainDrawPlan {}
extension RunUnclearDraw: ExplainDrawPlan {}
extension RunningCardDraw: ExplainDrawPlan {}
extension SceneButtonDraw: ExplainDrawPlan {}
extension ScreenCornerDraw: ExplainDrawPlan {}
extension ScreenCountDraw: ExplainDrawPlan {}
extension ScreenRecordingDraw: ExplainDrawPlan {}
extension ScreenSightDraw: ExplainDrawPlan {}
extension ScreenStaleDraw: ExplainDrawPlan {}
extension ScribeButtonDraw: ExplainDrawPlan {}
extension ScribeDeleteDraw: ExplainDrawPlan {}
extension ScribeEndDraw: ExplainDrawPlan {}
extension ScribeInputDraw: ExplainDrawPlan {}
extension ScribeLineDraw: ExplainDrawPlan {}
extension ScribeNoticeDraw: ExplainDrawPlan {}
extension ScribeSetupDraw: ExplainDrawPlan {}
extension ScribeSpeakerDraw: ExplainDrawPlan {}
extension ScribeStageDraw: ExplainDrawPlan {}
extension ScriptButtonDraw: ExplainDrawPlan {}
extension ScriptPreviewDraw: ExplainDrawPlan {}
extension ScriptSetupDraw: ExplainDrawPlan {}
extension ScrollRangeDraw: ExplainDrawPlan {}
extension SealButtonDraw: ExplainDrawPlan {}
extension SeatButtonDraw: ExplainDrawPlan {}
extension SecretFieldDraw: ExplainDrawPlan {}
extension SendSkipDraw: ExplainDrawPlan {}
extension SeparateBrowserDraw: ExplainDrawPlan {}
extension SessionReplyDraw: ExplainDrawPlan {}
extension SessionSendDraw: ExplainDrawPlan {}
extension ShareSeenDraw: ExplainDrawPlan {}
extension ShareSetupDraw: ExplainDrawPlan {}
extension ShelfBrainDraw: ExplainDrawPlan {}
extension ShelfDraw: ExplainDrawPlan {}
extension ShelfDropDraw: ExplainDrawPlan {}
extension ShelfGridDraw: ExplainDrawPlan {}
extension ShelfGroupDraw: ExplainDrawPlan {}
extension ShelfMediaDraw: ExplainDrawPlan {}
extension ShelfSendDraw: ExplainDrawPlan {}
extension ShelfStackDraw: ExplainDrawPlan {}
extension ShellBlockDraw: ExplainDrawPlan {}
extension ShortcutDraw: ExplainDrawPlan {}
extension ShotButtonDraw: ExplainDrawPlan {}
extension ShowMeDraw: ExplainDrawPlan {}
extension SideButtonDraw: ExplainDrawPlan {}
extension SiteOpenDraw: ExplainDrawPlan {}
extension SizeButtonDraw: ExplainDrawPlan {}
extension SoundEventsDraw: ExplainDrawPlan {}
extension SourceButtonDraw: ExplainDrawPlan {}
extension SourceChipDraw: ExplainDrawPlan {}
extension SpeakerSetupDraw: ExplainDrawPlan {}
extension SpeechKeyDraw: ExplainDrawPlan {}
extension SpotifyPlayDraw: ExplainDrawPlan {}
extension SpotifyPressDraw: ExplainDrawPlan {}
extension StepLimitDraw: ExplainDrawPlan {}
extension StepMissDraw: ExplainDrawPlan {}
extension StickyBoardDraw: ExplainDrawPlan {}
extension StickyButtonDraw: ExplainDrawPlan {}
extension StopAllDraw: ExplainDrawPlan {}
extension StuckDraw: ExplainDrawPlan {}
extension SummaryCardDraw: ExplainDrawPlan {}
extension SwitchReadDraw: ExplainDrawPlan {}
extension TabButtonDraw: ExplainDrawPlan {}
extension TabHistoryDraw: ExplainDrawPlan {}
extension TabMissDraw: ExplainDrawPlan {}
extension TabOpenDraw: ExplainDrawPlan {}
extension TabRowDraw: ExplainDrawPlan {}
extension TalkButtonDraw: ExplainDrawPlan {}
extension TalkHoldDraw: ExplainDrawPlan {}
extension TalkMicDraw: ExplainDrawPlan {}
extension TalkSightDraw: ExplainDrawPlan {}
extension TeachButtonDraw: ExplainDrawPlan {}
extension TeachYouDraw: ExplainDrawPlan {}
extension TerminalOpenDraw: ExplainDrawPlan {}
extension ThinkingDraw: ExplainDrawPlan {}
extension TileLayoutDraw: ExplainDrawPlan {}
extension TilingAccessDraw: ExplainDrawPlan {}
extension TilingGapDraw: ExplainDrawPlan {}
extension TilingKeyDraw: ExplainDrawPlan {}
extension TilingPauseDraw: ExplainDrawPlan {}
extension TilingSetupDraw: ExplainDrawPlan {}
extension TilingStatusDraw: ExplainDrawPlan {}
extension TimerDraw: ExplainDrawPlan {}
extension TimerFinishedDraw: ExplainDrawPlan {}
extension TimerLeftDraw: ExplainDrawPlan {}
extension TodayBoardDraw: ExplainDrawPlan {}
extension TodayListDraw: ExplainDrawPlan {}
extension TodoClearDraw: ExplainDrawPlan {}
extension TodoCountDraw: ExplainDrawPlan {}
extension TodoDoneDraw: ExplainDrawPlan {}
extension TodoLineDraw: ExplainDrawPlan {}
extension TodoListDraw: ExplainDrawPlan {}
extension TodoMicDraw: ExplainDrawPlan {}
extension TodoMissDraw: ExplainDrawPlan {}
extension TodoNoticeDraw: ExplainDrawPlan {}
extension TodoRowDraw: ExplainDrawPlan {}
extension TodoSetupDraw: ExplainDrawPlan {}
extension TodoShownDraw: ExplainDrawPlan {}
extension TopBarTabsDraw: ExplainDrawPlan {}
extension TourDoneDraw: ExplainDrawPlan {}
extension TourFailDraw: ExplainDrawPlan {}
extension TourStopDraw: ExplainDrawPlan {}
extension TrackPlaceDraw: ExplainDrawPlan {}
extension TranslationDraw: ExplainDrawPlan {}
extension TwinButtonDraw: ExplainDrawPlan {}
extension TypeSkipDraw: ExplainDrawPlan {}
extension UndoButtonDraw: ExplainDrawPlan {}
extension UnsureStopDraw: ExplainDrawPlan {}
extension UnusableStepsDraw: ExplainDrawPlan {}
extension UpNextDraw: ExplainDrawPlan {}
extension UpdateSetupDraw: ExplainDrawPlan {}
extension UsageCardsDraw: ExplainDrawPlan {}
extension UsageMeterDraw: ExplainDrawPlan {}
extension UsageTodayDraw: ExplainDrawPlan {}
extension UseButtonDraw: ExplainDrawPlan {}
extension VaultButtonDraw: ExplainDrawPlan {}
extension VaultMissDraw: ExplainDrawPlan {}
extension VaultSendDraw: ExplainDrawPlan {}
extension VerdictButtonDraw: ExplainDrawPlan {}
extension VisualReadyDraw: ExplainDrawPlan {}
extension VocabButtonDraw: ExplainDrawPlan {}
extension VocabSetupDraw: ExplainDrawPlan {}
extension VoiceChoiceDraw: ExplainDrawPlan {}
extension VoiceCuesDraw: ExplainDrawPlan {}
extension VoiceDesignDraw: ExplainDrawPlan {}
extension VoiceGlowDraw: ExplainDrawPlan {}
extension VoiceKeyDraw: ExplainDrawPlan {}
extension VoiceOverDraw: ExplainDrawPlan {}
extension VoiceStyleDraw: ExplainDrawPlan {}
extension VoiceTryDraw: ExplainDrawPlan {}
extension VoiceTuneDraw: ExplainDrawPlan {}
extension VolumeBlockDraw: ExplainDrawPlan {}
extension VolumeLevelDraw: ExplainDrawPlan {}
extension VolumeMarkDraw: ExplainDrawPlan {}
extension WakeButtonDraw: ExplainDrawPlan {}
extension WarnButtonDraw: ExplainDrawPlan {}
extension WatchDraw: ExplainDrawPlan {}
extension WavesHintDraw: ExplainDrawPlan {}
extension WavesLiveDraw: ExplainDrawPlan {}
extension WavesSetupDraw: ExplainDrawPlan {}
extension WeatherAirDraw: ExplainDrawPlan {}
extension WeatherDraw: ExplainDrawPlan {}
extension WeatherPageDraw: ExplainDrawPlan {}
extension WeatherPlaceDraw: ExplainDrawPlan {}
extension WeekDraw: ExplainDrawPlan {}
extension WeekStripDraw: ExplainDrawPlan {}
extension WentAwayDraw: ExplainDrawPlan {}
extension WikiButtonDraw: ExplainDrawPlan {}
extension WindCardDraw: ExplainDrawPlan {}
extension WindowButtonDraw: ExplainDrawPlan {}
extension WindowMissDraw: ExplainDrawPlan {}
extension WipeButtonDraw: ExplainDrawPlan {}
extension WordButtonDraw: ExplainDrawPlan {}
extension WorldClockCardDraw: ExplainDrawPlan {}
extension YouButtonDraw: ExplainDrawPlan {}
extension ZoneDayDraw: ExplainDrawPlan {}
