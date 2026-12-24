# a reference app settings inventory

Source: a reference app (build 26) from app-71mb.dmg, studied on the box: the fr and es `Localizable.strings` (1,644 keys; the en table is intentionally empty because the English copy lives in code), `Info.plist` usage strings, `strings` on the binary (defaults keys such as `notchpilot.lyrics.enabled`, `notchpilot.notifications.replaceSystem`, `notchpilot.notifications.mutedApps`, `haloStyle`, `cardStyle`, `avatarStyle`, `haloThickness`, `armWidthSetting`, `rainAlertEnabledKey`, `focusMinutes`, `keepAwake`, `inMeeting`) and the 14 `settings-glass-*` sidebar icon names. No code or assets were copied; Zeus draws its own UI and uses macOS system sounds.

Sidebar (the reference app order): General, Appearance, Notifications, Sounds, Voice, Dictation, Shortcut, Integrations, Permissions, Privacy, Interview, iPhone, Diagnostics, License. The Assistant (ChatGPT sign-in) strings exist but have no sidebar icon in 0.3.1.

**Coverage:** 396 of 396 the reference app options are in Zeus Settings with a matching control (100% of all, 100% of the 396 in scope). 385 are wired to real behaviour (97%). 11 are labelled stubs with a TODO. 0 are excluded.

**Before this round:** has 19, partial 27, missing 345.

Status key: **live** wired this round, **custom** an existing hand-built Zeus row, **stub** stored, exported and labelled "Coming" with a TODO, **excluded** not built on purpose.


## General

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Your defaults | Language | menu | System language | Pins the app language instead of following macOS. | missing | stub | `general.language` | ZEUS copy is English only today. TODO: localize, then honour the pin. |
| Your defaults | Window appearance (System, Light, Dark) | segmented | System | Theme for Settings and the welcome guide. | missing | live | `general.windowTheme` | Drives WindowGlassPalette across Settings and the welcome guide. |
| Your defaults | Default agent for new chats | menu | Claude Code | Agent used when you start a new chat from the notch. | missing | live | `general.defaultAgent` | Pre-selects the agent in Chat > New chat; falls back to the first offered agent. |
| Your defaults | Show the notch on (Built-in display, Display with the pointer, All displays) | menu | Built-in display | Which screens carry the notch. | missing | live | `notch.displays` | Rebuilds the notch windows; lock, wake and Space changes re-raise them. |
| Day to day | Launch at login | toggle | on | Starts the app when you log in. | missing | live | `general.launchAtLogin` | SMAppService, bundled app only. |
| Day to day | Keep the Mac awake while agents work | toggle | off | Blocks idle sleep while an agent runs; the screen can still lock. | missing | live | `general.keepAwake` | Power assertion held only while a session is working. |
| Day to day | Keep the display awake while music plays | toggle | - | Holds the display on only while the source shown in the notch is playing. Stops on low battery or heat. | missing | live | `keepAwake.whileMusic` | M4. Display assertion with a two minute lease, renewed each minute, held only while a track plays (20 second grace). Uses the Keep awake battery floor and heat rule. Separate from sessions and the Home cup. |
| Day to day | Welcome back recap (Recap and return) | toggle | on | After 10 minutes or more away, the notch shows what agents finished, failed or are waiting on, and Zeus says one line about it when voice answers are on. | missing | live | `general.welcomeBack` | Away is system idle time (no keys or mouse). Only agent events since you left are listed; waiting ones only while still waiting. |
| Day to day | Meeting mode (discreet during calls and screen sharing) | toggle | on | When another app uses the mic or camera, or the display is mirrored: leave captures, mute sounds, hide details. | partial | live | `general.meetingMode` | Detects the mic in use by another app and mirrored displays. Camera detection TODO. |
| Day to day | Show in screen sharing | toggle | - |  | missing | live | `general.showInScreenSharing` | N1. Every Zeus window uses the shared sharing helper. |
| Guided setup | Run setup again | button | - | Replays the first-run guide. | has | custom | `general.runSetup` |  |
| Updates | Check for updates automatically | toggle | on |  | missing | live | `about.autoUpdate` | N6. Polls the feed URL when set. |
| Updates | Update feed URL | text | - |  | missing | live | `about.updateFeedURL` | N6. JSON feed with version and downloadURL; empty means off. |
| Updates | Check for updates | button | - | Checks now. | missing | live | `about.checkNow` | N6. Triggers UpdateCoordinator.shared.refreshBadge() from Settings > About. |

## Appearance

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Find your look | Card style (Classic, Glass, Physical, Liquid Glass, Dashboard, Dashboard B) | picture cards | Glass | Look of the permission, running and finished cards. | partial | live | `appearance.cardStyle` |  |
| Find your look | Home style (Device, Borderless, Borderless colour) | picture cards | Device | Frame of the Home band. | missing | live | `appearance.homeStyle` |  |
| Find your look | Customize Physical (Home and card finishes) | menus | - | Separate finishes for Home and cards in the Physical theme. | missing | live | `appearance.physicalFinish` |  |
| Home | Home slot 1 | menu | - | The widget in the first Home card. | missing | live | `home.widget.1` | Click a card in Customize Home, or pick here. Defaults are today's Music, Focus, Weather and Calendar. |
| Home | Home slot 2 | menu | - | The widget in the second Home card. | missing | live | `home.widget.2` | Click a card in Customize Home, or pick here. Defaults are today's Music, Focus, Weather and Calendar. |
| Home | Home slot 3 | menu | - | The widget in the third Home card. | missing | live | `home.widget.3` | Click a card in Customize Home, or pick here. Defaults are today's Music, Focus, Weather and Calendar. |
| Home | Home slot 4 | menu | - | The widget in the fourth Home card. | missing | live | `home.widget.4` | Click a card in Customize Home, or pick here. Defaults are today's Music, Focus, Weather and Calendar. |
| Home | Clock style | menu | - | Analog, digital, elastic or blue halo. | missing | live | `home.variant.clock` | Home Clock widget. |
| Home | Music style | menu | - | Art, disc, cassette, wave or synced lyrics. | missing | live | `home.variant.music` | Home Music widget. |
| Home | Weather style | menu | - | Summary, hourly curve, days, feels like or wind. | missing | live | `home.variant.weather` | Home Weather widget. |
| Home | Calendar style | menu | - | Next event, month, week or agenda. | missing | live | `home.variant.calendar` | Home Calendar widget. |
| Home | Home backdrop | picture cards | - | A quiet drawing behind the Home cards. Moves only while Home is open, and holds still with Reduce Motion. | missing | live | `home.backdrop` | Twelve procedural backdrops drawn in SwiftUI. |
| Home | World clock cities | text | - | Time zone names, separated by commas. | missing | live | `home.worldClock.zones` | Home World clock widget. |
| Home | Countdown title | text | - | What the Countdown widget counts down to. | missing | live | `home.countdown.title` | Home Countdown widget. |
| Home | Countdown date | text | - | A day as 2026-12-25. | missing | live | `home.countdown.date` | Home Countdown widget. |
| Agent cards | Running card (Wave, Essentials) | segmented | Wave | Layout of the running-agent preview. | missing | live | `appearance.runningCard` | Wave shows activity bars; Essentials keeps the compact status row. |
| Agents | Agent status icon (Glyphs, Lumi, Lumi Pixel, Creatures) | picture cards | Glyphs | Symbol or a character for each agent state. | partial | custom | `avatar.alwaysInNotch` | ZEUS answer: the Mini ZEUS mascot (13 states) on General. |
| Notch behavior | Hide the notch automatically | toggle | on | Closes when the pointer leaves. | partial | live | `notch.autoHide` | Off: it stays open until the shortcut or a click elsewhere. |
| Notch behavior | Delay before closing | menu | Short | How long it waits after the pointer leaves. | missing | live | `notch.closeDelay` | the reference app closes about 0.53 s after the pointer leaves (private reference notes). |
| Notch behavior | Hover delay | menu | On hover | How quickly hovering opens it. | partial | live | `notch.openDelay` | 0.1 s, 0.25 s or 0.6 s. |
| Notch behavior | Open the notch on | menu | - | Hover opens it after the delay. Click opens it only when you click the notch. | missing | live | `notch.openTrigger` | S1. Click opens the panel from the closed notch or a peek, from the hardware notch, or on a display without one from the pill grown 12 pt each side, or from the rectangle of the drawn shape; hover never opens it. |
| Displays without a notch | Shape (Pill, Notch) | segmented | Pill | The closed notch on a display without one: the slim pill, or a notch shape you size yourself. | missing | live | `notch.shapeWithoutNotch` | D3. One shape for every such display. Notch makes the closed window take clicks over its own shape, so an import can never select it. |
| Displays without a notch | Width | slider | 185 pt | Width of the drawn notch, shown while calibrating. | missing | live | `notch.drawnWidth` | D3. Points, 140 to 280 in steps of 5. Never wider than a quarter of the display. |
| Displays without a notch | Height | slider | 32 pt | Height of the drawn notch, shown while calibrating. | missing | live | `notch.drawnHeight` | D3. Points, 30 to 44 in steps of 1. Never under 30 because the closed wings are laid out for that bar. |
| Displays without a notch | Position | slider | Centre | Where the drawn notch sits sideways, shown while calibrating. | missing | live | `notch.drawnOffset` | D4. Points, minus 400 to 400 in steps of 5; below 0 is left. The drawn shape only: the hardware notch and the pill stay centred. Never further than the open panel leaves room for on the display. |
| Notch behavior | Show the dictation recorder next to the pointer | toggle | off | The dictation recorder appears beside the mouse pointer instead of at the notch. | missing | live | `presence.nearCursor` | P0 item I. Offset 18 pt right and down from the pointer, clamped and flipped at screen edges, multi-display aware, 60 fps with a light spring; off keeps the notch/top-bar placement. Also in the menu bar menu and `zeus debug presence`. |
| Halo | Halo style | menu | Classic halo | The closed-notch glow while an agent works or needs you. One setting: the notch, Settings and the welcome guide all read it. | partial | custom | `halo.style` | Stable ids; titles come from ZeusCore.HaloStyle. Replaces the old topBar.halo key (migrated at launch). |
| Halo | Halo entrance | menu | Sweep | Animation as the halo lights up. | partial | custom | `halo.entrance` | Stable ids; titles come from ZeusCore.HaloEntrance. Each has its own choreography. |
| Halo | Entrance intensity | slider | 100 % | Strength of the entrance. | missing | live | `halo.intensity` | Controls the halo entrance effects and live preview. |
| Halo | Entrance speed | slider | 100 % | Speed of the entrance. | missing | live | `halo.speed` | Scales the closed-notch entrance duration from 50 to 200 %. |
| Halo | Match the halo colour to the wallpaper | toggle | on | Blends with white on light wallpapers. | partial | live | `halo.wallpaper` | Samples the wallpaper under the notch and blends the halo toward white as it gets lighter. |
| Halo | Halo arm width (Narrow, Medium, Wide, Extra wide) | segmented | Medium | 76, 130, 220 or 440 pt each side. | missing | live | `halo.armWidth` | Controls the closed-notch halo reach and live preview. |
| Halo | Light thickness | slider | 100 % | 100 to 200 %. | missing | live | `halo.thickness` | Controls the closed-notch halo and live preview. |
| Halo | Island background (Black, Transparent) | segmented | - | Black keeps the closed island pitch black with its outline and glow. Transparent draws only the mascot and the wing text: no body, outline or glow, and the hardware notch stays black by itself. The open panel is always black. | missing | live | `notch.background` | Zeus addition. Closed island only. |
| Halo | Light wave to the screen edges | toggle | on | A wave of light crosses the screen on agent events. | partial | live | `halo.edgeWave` | A click-through overlay on every Space, left out of captures; fronts run round the screen edge. |
| Everyday lights | Light wave while music plays | toggle | on | Artwork-tinted wave on the closed notch. | has | custom | `topBar.musicWings` |  |
| Everyday lights | Progress outline on the music preview | toggle | on | Outline empties as the track plays. | missing | live | `lights.musicProgress` | Tracks media progress around the music wings. |
| Everyday lights | Light lyrics word by word | toggle | on | Each word lights as it is sung. Word timing is estimated from the line timing. | missing | live | `lyrics.wordByWord` | Zeus addition. Estimated word timing in the lyric views. Off lights the whole line at once. |
| Everyday lights | React to real sound (live spectrum) | toggle | off | The music light follows the sound your Mac is playing. | missing | live | `lights.liveSpectrum` | CoreAudio process tap of system output, listen only. Asks for System Audio Recording once, when this is turned on or the Waves tab opens. Runs only while music plays. |
| Everyday lights | Waves style (Bars, Wave, Mirror) | segmented | Bars | How the Waves tab draws the spectrum. | missing | live | `waves.style` | Zeus addition. The Waves tab is off by default; add it in Settings > Appearance > Top bar tabs. |
| Everyday lights | Waves sensitivity | slider | 100 % | How strongly the bars react to quiet sound. | missing | live | `waves.sensitivity` | Zeus addition. A gain on the live band levels. |
| Everyday lights | Light sweep on copy | toggle | on | Confirms a copy was caught. | partial | live | `lights.copy` | Gates the copy cue. |
| Everyday lights | Intake light when files land | toggle | on | Glow when files land on the shelf. | partial | live | `lights.shelf` | Gates the shelf cue. |
| Everyday lights | Case-key lights (Caps Lock and Shift) | toggle | on | Caps Lock flashes the outline. | partial | live | `lights.capsLock` | Caps Lock flash and the Shift-held-alone crest, both live (Shift needs Accessibility access). |
| Everyday lights | Shortcut peeks (cut, undo, save, print...) | toggle | on | Shows cards for command shortcuts. Requires Accessibility access. | missing | live | `lights.shortcutPeeks` | Key monitoring waits until Accessibility access is granted in Settings > Permissions. |
| Everyday lights | Green gauge when plugged in | toggle | on | Charge level outline on power changes. | partial | live | `lights.battery` | Gates charging and low-battery cues. |
| Everyday lights | Volume HUD in the notch | toggle | off | Level glow and wings when output volume changes. | live | stub | `lights.hud.volume` | Retired. A volume change does not open a notch HUD. |
| Everyday lights | Brightness HUD in the notch | toggle | on | Level glow when built-in brightness changes. | live | live | `lights.hud.brightness` | DisplayServices polling; keys accelerate when Accessibility is on. |
| Everyday lights | Keyboard backlight HUD | toggle | on | Level glow when keyboard illumination changes. | live | live | `lights.hud.keyboard` | Skipped on Macs without a backlight. |
| Everyday lights | Mute pulse in the notch | toggle | on | Dim slash pulse when output is muted. | live | stub | `lights.hud.mute` | Retired with the notch volume HUD. |
| Everyday lights | Replace macOS volume and brightness HUD | toggle | off | Needs Accessibility in Settings > Permissions. Without it, both HUDs can show. | live | live | `lights.hud.replaceSystem` | CGEventTap consumes media keys when trusted. |
| Everyday lights | Screen-edge glow on brightness and keyboard-backlight HUDs | toggle | on | A glow runs around every screen edge and joins the notch, filled to the level. | missing | live | `lights.hud.screenEdge` | P0 item G. Click-through overlay above the menu bar on every display; fades in 120 ms, holds, fades out after about 1.2 s idle; respects Reduce Motion and Reduce Transparency. Volume does not light it. |
| Everyday lights | Ignore mic conflicts (debug) | toggle | - | For QA environments where Core Audio keeps reporting a stale recorder. | has | stub | `wake.ignoreMicConflicts` | Item 6 (Hey Zeus). Never shown. Read only in DEBUG builds (WakeWordController); release builds always keep the call guard. |
| Everyday lights | Incoming rain alert | toggle | on | "Rain in X min" pill before a shower. | partial | live | `lights.rain` | Uses hourly forecast timing; suppresses repeat alerts for three hours after a shower starts. |
| Everyday lights | Timer light gauge | toggle | on | Outline counts down a focus session. | partial | live | `lights.timer` | Gates the closed focus wings. |
| Everyday lights | Purple glow while the mic listens | toggle | on | Glows with your voice during a spoken answer. | partial | live | `lights.micGlow` | Gates the mic-listening glow while Zeus speaks. |
| Everyday lights | Glow when a reminder is added | toggle | on | Blue crests after you add a reminder. | missing | live | `lights.reminderGlow` | Fires when ZEUS saves a reminder. |
| Everyday lights | Glow when an event is added | toggle | on | Cyan ribbon after you add an event. | partial | live | `lights.eventGlow` | Fires when ZEUS adds an event: the Calendar page quick-add, or "add lunch with Ana tomorrow at 1 pm". |
| Everyday lights | Glow when AirDrop arrives | toggle | off | Blue intake glow and drops the file on the shelf. | missing | live | `lights.airDrop` | Gated by Downloads folder access. |
| Everyday lights | Glow when a Fling arrives | toggle | - | Glow and a short cue when files arrive from another Mac with Fling. | missing | live | `lights.fling` | Zeus addition. Gates the Fling arrival cue and glow. Also on the Shelf page. |
| Everyday lights | Screenshot cue | toggle | off | Camera cue and shelf drop for new screenshots. | missing | live | `lights.screenshot` | Gated by Desktop folder access. |
| Everyday lights | Earbuds in the notch | toggle | off | Shows connected Bluetooth earbuds and battery levels in the notch. Off until you turn it on. | missing | live | `lights.earbuds` | Zeus addition (docs/NOTCH-EARBUDS-PLAN.md). Off by default and never turned on by an import. Never prompts at launch. |
| Everyday lights | System Focus in the notch | toggle | off | Shows the active macOS Focus mode in the notch when Full Disk Access is granted. Off until you turn it on. | missing | live | `lights.focus` | Zeus addition. Off by default and never turned on by an import. Read-only and fails closed without Full Disk Access. |
| Music | Show music from | menu | - | Any player shows what started playing last. | missing | live | `music.follow` | A1. Any player shows the source that started playing last. Music or Spotify shows only that player, or nothing; commands go to it too. An unknown stored value counts as Any player. |
| Music | Keep music wings after pause | menu | - | How long the closed music wings stay up after playback pauses. | missing | live | `lights.musicWingsHold` | Zeus addition. Driven by MusicWingsHold state machine. |
| Music | Listening mode on the Music page | toggle | off | Shows noise cancelling and transparency controls for supported Bluetooth earbuds on the Music page. Off until you turn it on. | missing | live | `earbuds.listeningMode` | Zeus addition (docs/NOTCH-EARBUDS-PLAN.md). Off by default and never turned on by an import. Core Audio route gated by verified release floor. |
| Lock screen | Show Zeus on the lock screen | toggle | off | Displays the quiet clock and optional now-playing surface while this Mac is locked on supported macOS versions. Off until you turn it on. | missing | live | `lockScreen.enabled` | Zeus addition. Off by default and never turned on by an import. Fails closed on untested macOS releases. |
| Lock screen | Show track details on the lock screen | toggle | off | Includes song title and artist on the lock screen when details are not hidden. Off until you turn it on. | missing | live | `lockScreen.showTrackDetails` | Zeus addition. Off by default and never turned on by an import. |
| Lock screen | Show lyrics on the lock screen | toggle | off | Shows synced lyric lines on the lock screen when Synced lyrics is also on. Off until you turn it on. | missing | live | `lockScreen.lyrics` | Zeus addition. Off by default and never turned on by an import. |
| Screen | Round the bottom screen corners | toggle | off | Rounds the two bottom corners of a notched display to match the top. Click-through. | missing | live | `screen.roundBottomCorners` | Zeus addition. Two small black click-through windows per notched display, on every Space, left out of captures; rebuilt when the screen changes. |
| Screen | Corner size | segmented | Medium | How large the rounded corners are. | missing | live | `screen.cornerRadius` | Zeus addition. Small is 8 pt, Medium 12 pt, Large 18 pt. |

## Notifications

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Agent notifications | Permission requests | toggle | on | Alert when an agent asks. | has | custom | `notify.approvals` |  |
| Agent notifications | Finished tasks | toggle | on | Alert when an agent finishes. | has | custom | `notify.agentDone` |  |
| Agent notifications | Errors and stuck agents | toggle | on | Alert when an agent fails or stalls. | missing | live | `notify.errors` | Failed (Claude Code StopFailure, Codex error) and stalled agents get a red or amber halo and card; with this on they also send a macOS notification (when macOS allows ZEUS notifications) and a notch cue. |
| Agent notifications | Call an agent stalled after | menu | 5 min | A working agent with no events for this long turns amber. | missing | live | `notify.stallMinutes` | Checked every 20 seconds. |
| System alerts | Show system notifications (app alerts in macOS) | toggle | on | ZEUS sends focused macOS banners while the notch is closed. | missing | live | `notify.system` | Permission is requested only when you turn this on. |
| Other apps | Show notifications from other apps in the notch | toggle | off | Reads the local Notification Center store (Full Disk Access). | missing | custom | `notify.mirror` | Open question Q4, labelled Coming. |
| Other apps | Replace system banners | toggle | off | Dismisses the macOS banner once shown in the notch. | missing | live | `notify.replaceBanners` | Experimental auto-dismiss with Accessibility, gated per app. |
| Other apps | Auto-dismiss apps | text |  | Apps whose system banners are auto-dismissed. | missing | live | `notify.dismissApps` | Bundle ids, comma separated. |
| Other apps | Muted apps (Unmute) | list | empty | Apps whose notifications are hidden. | missing | custom | `notify.mutedApps` | Bundle ids, comma separated; the Settings card lists apps seen in Notification Center with Mute and Unmute. |
| Other apps | Peek new notifications under the notch | toggle | on | A slim line for about four seconds; click opens the app. | missing | live | `notify.peek` | Needs the mirror above. |
| Other apps | Show details in the peek | toggle | on | Off shows only the app name. Meeting mode hides details regardless. | missing | live | `notify.peekDetails` |  |

## Sounds

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Sound feedback | Sound feedback | toggle | on | Master switch for every cue. | has | custom | `sound.on` |  |
| Sound categories | Run start sound (style + preview) | menu + play | Classic | When an agent starts. | missing | live | `sound.startStyle` | Zeus synthesized sounds (tools/sounds/make_sounds.py). |
| Sound categories | Requests sound (style + preview) | menu + play | Classic | When an agent needs you. | partial | live | `sound.approvalStyle` |  |
| Sound categories | Your answer sound (style + preview) | menu + play | Futuristic 1 | When you approve or deny. | missing | live | `sound.answerStyle` |  |
| Sound categories | Completion chime (style + preview) | menu + play | Success | When a task completes. | partial | live | `sound.doneStyle` |  |
| Sound categories | Dictation sounds | toggle | on | Cue when recording starts and ends. | has | custom | `dictation.sounds` |  |
| Sound categories | Timer alarms | toggle | on | Sound when a focus round ends. | missing | live | `sound.timer` |  |
| Sound categories | Chime when an agent starts working | toggle | off | Off by default; busy sessions start often. | missing | live | `sound.agentStart` | Plays the Run start sound when a session begins working. Completion chimes only play after 20 seconds of work, and agent chimes are limited to one every 3 seconds. |
| Sound categories | Ambient loop while an agent works | toggle | off | A quiet looping sound under a running agent. | missing | live | `sound.runningLoop` | Zeus addition. Plays the bundled running loop at half volume while any agent is working; fades out when none is. |
| Sound categories | Failure sound | toggle | on | A short sound when an agent turn fails. | missing | live | `sound.failure` | Plays the Failure sound when a session turns red (rate limit, auth or API error). |
| Lock and wake | Lock and wake chimes | toggle | on | A short chime when the Mac locks or sleeps, and another when it wakes. | missing | live | `chime.lockWake` | Zeus addition. On by default. One original chime per lock or wake. A file you choose is read from disk and is not copied into the app. |
| Lock and wake | Chime volume | slider | - | How loud the lock and wake chimes are. The Mac output volume still applies. | missing | live | `chime.lockWake.volume` | Zeus addition. 0 to 100. The system output volume is left as it is. |
| Lock and wake | Lock chime file | file | - | A sound file on this Mac for lock or sleep. Empty uses the built-in chime. | missing | custom | `chime.lockWake.closePath` | Zeus addition. Chosen with Choose sound. The file is not copied into the app. An import never sets this path, and an export leaves it out. |
| Lock and wake | Wake chime file | file | - | A sound file on this Mac for wake or unlock. Empty uses the built-in chime. | missing | custom | `chime.lockWake.openPath` | Zeus addition. Chosen with Choose sound. The file is not copied into the app. An import never sets this path, and an export leaves it out. |
| Per-app sound | Shape sound per app | toggle | off | Taps only the apps you shape, with System Audio Recording. Off removes every tap. | missing | custom | `audio.equaliser` | Zeus addition. Off by default. Only this switch can raise the System Audio Recording prompt. |

## Voice

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Voice answer | Listen for approval keywords | toggle | off | Say a keyword to answer a permission card. The microphone opens only while a card is waiting. Off until you turn it on. | partial | live | `voice.answers` | Opt-in: it opens the microphone. ZEUS also answers out loud (Answers card). |
| Voice answer | Speak replies | toggle | - | Zeus reads answers aloud with the Ultron voice. | missing | live | `voice.speakReplies` |  |
| Visualize lessons | Lesson presentation (Hologram, Studio) | segmented | - | Where a narrated lesson plays: floating on the desktop with no frame, or in the framed Studio window. | missing | live | `visualize.presentation` | Read when a lesson starts; the Studio button on the hologram switches mid-lesson. |
| Visualize lessons | Lesson labels | toggle | - | Show short labels on the parts while a lesson explains them. | missing | live | `visualize.lessonLabels` | Read when a part is revealed. |
| Your keywords | Approve keywords | text | ok, yes | Comma separated; the last word counts. | missing | live | `voice.approveWords` |  |
| Your keywords | Deny keywords | text | no | Comma separated. | missing | live | `voice.denyWords` |  |
| Your keywords | Open the app keywords | text | open | Comma separated. | missing | live | `voice.openWords` |  |
| Your keywords | Reset the default words | button | - | Restores the keywords. | missing | live | `voice.resetWords` |  |

## Dictation

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Local dictation | Enable local dictation | toggle | off | Dictate into any text field. | has | custom | `dictation.enabled` |  |
| Local dictation | On-device model (download, repair, status) | status + button | Not installed | 630 MB model for private transcription. | partial | live | `dictation.model` | ZEUS uses Apple on-device speech: no download. |
| Your shortcut | Dictation shortcut (Fn, modifier, pair) | recorder | Fn | Key to hold or press. | has | custom | `dictation.key` |  |
| Your shortcut | Shortcut behavior (Hold to speak, Press to start and stop) | segmented | Hold to speak | How the key works. | partial | live | `dictation.behavior` | Press toggles recording when dictation has a dedicated key; the shared talk key keeps hold/double-tap behavior. |
| Language and feedback | Dictation language (Automatic + list) | menu | Automatic | Language to transcribe. | partial | live | `dictation.language` | Selected locale is passed to Apple Speech and Whisper; Parakeet uses a script hint where supported. |
| Language and feedback | Play dictation sounds | toggle | on | Start and stop cues. | has | custom | `dictation.sounds` | Same switch as Sounds. |
| History | Dictation history (search, clear) | list | on | Saved only on this Mac. | has | custom | `dictation.keepDays` |  |
| History | Copy last dictation | button | - | Copies the last result. | missing | live | `dictation.copyLast` |  |
| History | Third-party licenses | button | - | Model licences. | missing | live | `dictation.licenses` | Apple speech: no third-party model. Opens About. |

## Shortcut

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Global shortcut | Open the agent picker (Control Option Space) | toggle | on | Arrows pick a session, Return opens, Esc closes. | partial | custom | `shortcut.openNotch` | ZEUS: a preset menu for opening the notch. |
| Global shortcut | Open the chat window | menu | - | Opens the chat window from any app. | missing | custom | `chat.hotkey` | Carbon hot key; an explicit choice is kept. |
| Answer from the keyboard | Answer permissions from the keyboard (Control Option Y, N, O) | toggle | on | Approve, deny or open, live only while a request waits. | missing | live | `shortcut.answerKeys` | Registered only while a card is waiting. |

## Integrations

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Available apps | Offer Claude Code for new chats | toggle | on | Shows it in New chat. | missing | live | `integrations.offerClaude` | Chat > New chat lists Claude Code only when on. |
| Available apps | Offer Codex for new chats | toggle | on | Shows it in New chat. | missing | live | `integrations.offerCodex` | Chat > New chat lists Codex only when on. |
| Connections | Claude Code connection (connect, repair, check again) | status + buttons | auto | Hooks for activity and approvals. | has | custom | `integrations.claude` |  |
| Connections | Codex connection (connect, validate, repair) | status + buttons | - | Activity follows local logs; the hook adds immediate approvals. | missing | live | `integrations.codex` | Hook installation is managed under General > Other agents. |
| Connections | Antigravity (event-driven plugin) | status | auto | Native plugin, no polling. | missing | live | `integrations.antigravity` | Detects the app. TODO: plugin. |

## Permissions

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Access status | Accessibility | status + button | - | Shortcuts, keys and agent actions. | has | custom | `perm.accessibility` |  |
| Access status | Location | status + button | - | Local weather and rain alerts. | missing | live | `perm.location` | ZEUS uses a typed city, so this stays optional. |
| Access status | Calendar | status + button | - | Events and video calls. | partial | live | `perm.calendar` |  |
| Access status | Reminders | status + button | - | Read, create and complete tasks. | partial | live | `perm.reminders` |  |
| Access status | Notifications (app alerts) | status + button | - | Agent banners. | missing | live | `perm.notifications` |  |
| Access status | Full Disk Access | status + button | - | Notifications from other apps. | missing | live | `perm.fullDisk` | Only needed for the mirror (Q4). |
| Access status | Mic and speech recognition | status + button | - | Voice answers and interview. | has | custom | `perm.mic` |  |
| Access status | Screen and system audio | status + button | - | Interview transcription. | has | custom | `perm.screen` |  |
| Access status | Media control (automation per app) | status | asked when needed | Music, Spotify and browsers ask on first use. | missing | live | `perm.automation` |  |
| Trusted chats | Trusted chats (stop trusting, clear all) | list + buttons | none | Chats auto-approved except sensitive commands, cleared on quit. | missing | custom | `perm.trustedChats` | Allow this whole chat on an approval card; high-risk commands still ask. Memory only. |

## Privacy

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Notification details | Show project and command details | toggle | on | Off hides commands and project names outside the notch. | missing | live | `privacy.details` | Off, or Meeting mode active: approval cards hide the command. |
| Usage data | Help improve (anonymous usage counts) | toggle | on | Daily anonymous counts. | has | live | `privacy.analytics` | ZEUS sends nothing; shown as a fact, not a switch. |
| Music metadata | Synced lyrics (LRCLIB) | toggle | off | Sends title and artist to lrclib.net. | missing | live | `privacy.lyrics` | Fetches time-synced lyrics from lrclib.net (title, artist, album, duration; no key), cached on disk. Lyrics button on the Music page and a Lyrics Home music style. Off by default as it sends data. |
| Music metadata | Show media playing in Chrome | toggle | off | Reads title, artist and position from Chrome tabs through the Zeus extension. | missing | live | `music.browserMedia` | A3. Chrome tab media through the Zeus extension and bridge, shown like any source. Off by default and never turned on by an import. Covers load from the page's own image link and are not saved; calls, private windows and pages written to disk are never read. |
| Music metadata | Chrome extension needs a reload | status | - | Press Reload on the Zeus card in Chrome's extensions page. | missing | custom | `music.browserMediaStatus` | A3. Present only while Chrome runs with a Zeus extension older than 0.5.0. Its button opens chrome://extensions in the running Chrome, never starts it. |
| Face presence | Face presence | toggle | - | Locks the Mac when no enrolled face has been seen for the time you pick. Off until you turn it on. | missing | live | `face.presence` | Zeus addition (docs/FACE-PRESENCE-PLAN.md). The camera opens only after the switch is on, and stops on lock, sleep and switch off. Zeus never unlocks the Mac, never types a login password and keeps no image. An import never turns it on. |
| Approvals | Touch ID for approvals | toggle | off | Confirms an approval with Touch ID or Apple Watch. Off until you turn it on. | missing | live | `privacy.biometricApproval` | Zeus addition. macOS has no Face ID. Zeus cannot unlock the login screen. Touch ID or Apple Watch confirms through the system sheet. Zeus does not keep a password, a fingerprint, or a face. An import never turns it on. A camera reading cannot approve. |
| Face presence | Lock after absent for | menu | - | How long no enrolled face may be missing before the Mac locks. | missing | live | `face.lockAfter` | Zeus addition. Counted from the last time an enrolled face was seen. |
| Face presence | Status | status | - |  | missing | custom | `face.status` | Zeus addition. Hand-built row on the card: one word and a symbol, with the time left while away. |
| Access | Open Accessibility settings | button | - | Jumps to System Settings. | has | live | `privacy.openAccessibility` |  |

## Interview

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| AI provider | Provider and model | menus | - | Which AI writes the suggestions. | missing | stub | `interview.provider` | Copilot is Q3. No keys stored by ZEUS. |
| AI provider | API key (save, delete, test the connection) | field + buttons | - | Key in the keychain. | missing | stub | `interview.key` | ZEUS needs no key: it uses the CLIs on this Mac. |
| Candidate context | Candidate context | text | empty | CV, role, strengths for tailored answers. | missing | stub | `interview.context` | Stored locally for Q3. |
| Candidate context | Offer a suggestion automatically | toggle | off | Suggests without asking. | missing | stub | `interview.autoSuggest` | Q3. |
| Interviewer's voice | Capture and transcribe system audio (Deepgram) | toggle + key | off | Cloud transcription of the other person. | missing | stub | `interview.systemAudio` | Q3. Would be on-device in ZEUS. |
| Screen sharing | Hide from screen sharing | toggle | auto in meetings | Leaves shares and recordings. | has | custom | `interview.hide` |  |

## iPhone

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Pairing | Connect an iPhone (pairing code, new code, disconnect) | QR + buttons | - | End-to-end encrypted pairing. | missing | custom | `iphone.pair` | Stub with design note: needs the iPhone app (Q6). |
| While agents work | Keep the Mac from sleeping | toggle | off | Same as General. | missing | custom | `general.keepAwake` | Shares the General switch. |
| Local connection | Restart the local connection | button | - | Restarts the relay. | missing | stub | `iphone.restart` | Q6. |

## Diagnostics

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Status | Connection status (Connected, Offline) | status | - | Daemon reachable. | has | custom | `diag.socket` |  |
| Status | Tracked agents | list | - | Agents that sent events. | missing | live | `diag.agents` |  |
| Logs | Flight recorder: the last 2,000 app events | list | - | Voice steps, notch cues, agent events and errors, kept in memory with secrets removed. | missing | custom | `diag.logs` | Zeus addition. Filter by kind, copy the log. |
| Logs | Export diagnostics | button | - | A zip of the logs, a settings snapshot with secrets masked and the app version, saved to the Desktop or a chosen folder. | missing | custom | `diag.export` | Written by ZeusCore.DiagnosticsExporter (ditto). |
| Recovery | Restart the daemon | button | - | Running tasks stay in their apps. | missing | live | `diag.restart` | Restarts the agent socket. |

## License

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| License | Activate a license, key, buy, trial status | field + buttons | trial | Paid licence. | missing | custom | `license` | Trial countdown, offline Ed25519 key check, Keychain, deactivate to move Macs. No payment provider; gating off (Entitlements). |

## Assistant

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Visual explanation | Enable visual explanations | toggle | off | Explain and edit diagrams in Chat with optional on-device narration. No capture starts automatically. | missing | live | `explanation.enabled` | Native opt-in Chat surface; requires an explicitly configured Any LLM endpoint. Physical-device acceptance remains pending. |
| Visual explanation | Spoken request shortcut | menu | Command-Shift-Space | Active only inside the visual explanation window. Hold the native Speak control for push-to-talk. | missing | live | `explanation.shortcut` | No global keyboard monitoring or Accessibility permission is required for this shortcut. |
| Visual explanation | Local-only mode | toggle | off | Allows only local loopback model endpoints for visual explanations and desktop pointing. | missing | live | `explanation.localOnly` | Refuses non-loopback endpoints when enabled; off by default. |
| Desktop pointing | Enable desktop pointing | toggle | on | Hold the pointing keys, ask about what is under your pointer, and Zeus rings it and answers aloud. Nothing is captured until you hold the keys. | missing | live | `pointing.enabled` | On by default (owner decision, docs/FIRST-RUN-DEFAULTS.md). Needs your own Input Monitoring or Accessibility grant to see the keys, and Screen Recording to place marks. Zeus never prompts for these. |
| Desktop pointing | Pointing keys | menu | Control-Option | Control-Option is also the Talk to Zeus key: one hold is one Zeus turn that speaks in the Zeus voice and can point at the screen. Pick Right Option or Fn for a separate pointing turn that draws while held. | missing | live | `pointing.shortcut` | One hold, one turn (docs/VOICE-KEY.md). Control and Option is VoiceOver's modifier: while VoiceOver is on, Talk to Zeus moves to Option + Command and pointing on Control-Option pauses. |
| Desktop pointing | Draw while held | toggle | on | While you hold the pointing keys, your pointer leaves a trail on the screen and Zeus sees it. Clicks always reach your apps. Off: no trail is drawn; Zeus still follows the pointer. | missing | live | `pointing.drawWhileHeld` | Owner decision 2026-11-10. Drawing needs no Screen Recording permission; the ink is a Zeus overlay that is removed when you let go. |
| Desktop pointing | Send a screenshot with each question | toggle | off | Off: Zeus asks the model using only what is under your pointer. On: the display under your pointer is sent to the provider you picked, once per question, and never saved. | missing | live | `pointing.sendScreenshot` | Separate consent from the macOS Screen Recording permission. |
| Desktop pointing | Provider | menu | Auto | Auto uses the first provider with a saved key that responds, preferring the fastest it has measured this session. | missing | live | `pointing.provider` | Keys come from the Keychain only. Latency numbers stay in memory. |
| Desktop pointing | Double-tap Control to type a question | toggle | off | Two quick taps on Control open a small box to type a question about what is under your pointer. Off by default. | missing | live | `pointing.textEntry` | macOS Dictation can also use "Press Control key twice" (System Settings, Keyboard). If both are on, both fire. Turn one off. |
| Desktop pointing | Use Fn+Control for dictation | toggle | off | Sets the dictation key to Fn+Control. Turning it off puts your previous dictation key back. | missing | live | `pointing.dictationFnControl` | Off by default. Fn (Globe) alone is used by macOS for emoji and Dictation; check System Settings, Keyboard. |
| Desktop pointing | Keep pointing snapshots in memory | toggle | off | Keeps up to three recent pointing snapshots in RAM for ten minutes. Cleared on quit or switch off. | missing | live | `pointing.memory.enabled` | Backed by ZeusCore.PointingSessionMemory; RAM only, never written to disk. |
| Desktop pointing | Screen annotation overlay | toggle | off | Allows Zeus to draw temporary callout annotations on screen when you ask. | missing | live | `annotate.enabled` | Opt-in gate for AnnotationController; off by default. |
| Account | ChatGPT account, model, reasoning effort, speed | sign-in + menus | - | Assistant on your ChatGPT plan. | missing | custom | `assistant.provider` | Bring your own key (OpenAI, Anthropic, ElevenLabs) in the Keychain, model picker. ChatGPT sign-in is Coming: needs an OAuth backend. |
| Model | Model | menu | - | Selected chat model for the chosen provider. | missing | custom | `assistant.model` | Provider-specific model picker on the Assistant settings page. |
| Behaviour | Double Command replies, Right Command hold to speak | toggles | - | Drafts a reply from the conversation. | partial | stub | `assistant.doubleCommand` | Hold-to-speak is the ZEUS talk key. Reply drafting TODO with the chat on devon/claude. |

## Integrations

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Beamer | Beamer: start when Zeus starts | toggle | - | Opens Beamer hidden in the menu bar when Zeus starts. | missing | live | `beamer.autoStart` | Zeus addition. Beamer's own start-at-login switch is inside Beamer. |
| Beamer | Beamer: light the notch when control crosses | toggle | - | A Zeus cue when your keyboard and mouse move to another machine. | missing | live | `beamer.cue` | Zeus addition. Reads Beamer's menu bar status (Accessibility). |

## Voice

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Fast path | Fast path (instant commands) | toggle | - | Simple commands run the moment you finish speaking; off sends everything to the AI. | missing | live | `fastPath.enabled` | Zeus addition. Jev is on the Engine page. |
| Hey Zeus | Listen for "Hey Zeus" | toggle | - | Say it, then your request. Off until you turn it on. | missing | custom | `voice.heyZeus` | Zeus addition. Hand-built card on Voice. Stored under wake.enabled (default off). |
| Voice ID | Only answer to my voice | toggle | - | Hey Zeus and spoken approvals answer to your enrolled voice. It is a filter, not a lock. Off until you turn it on and enroll. | missing | custom | `voiceid.enabled` | Zeus addition (OpenUltron port U1). Hand-built card on Voice. The voiceprint stays on this Mac. An import never turns it on. |
| Talk to Zeus | Talk shortcut | recorder | - | Hold Control + Option, or Control + Option + Space, to talk, let go to send. Point at something while you hold and Zeus sees what you mean. | missing | custom | `voice.talkKey` | Zeus addition. Recorder on Shortcuts. Earlier auto-written defaults move to Control + Option once; a key you record is kept. |
| Talk to Zeus | Second talk key | recorder | - | Hold Right Option alone to talk, let go to send. Double-tap to keep listening. Turn it off or record another key. | missing | custom | `voice.secondTalkKey` | Zeus addition. Recorder on Shortcuts. Stored under talk.secondShortcut only when you record or turn it off. The default gives way to a key you chose for pointing, dictation or Polyglot, and to Chat on Option-Space. |
| Talk to Zeus | Microphone | menu | - | What Zeus listens on when you talk. Automatic uses the system input, so a connected headset wins. This Mac’s microphone keeps a Bluetooth headset from switching mode. Dictation has its own. | missing | custom | `talk.microphone` | Zeus addition. Pop-up on Voice, next to the talk key. A specific input is stored as device:<uid> on this Mac and is not exported or imported. |
| Talk to Zeus | Let Zeus see my screen when I talk | toggle | on | On: each question goes to Claude with a screenshot of every display, so Zeus can see what you see. Off: Zeus answers without looking. Needs the macOS Screen Recording permission and your Claude login. The screenshot is never saved. | missing | live | `talk.seeScreen` | Separate from drawing. Without the permission Zeus says so once per launch and never prompts mid-turn. |
| Talk to Zeus | Draw on the screen while Zeus answers | toggle | off | Off: nothing is drawn. On: Zeus can ring, arrow or label what it talks about as it says it, and the question carries one screenshot of the display under your pointer even if seeing your screen is off. Marks go a few seconds after the answer and the screenshot is never saved. | missing | live | `talk.drawOnScreen` | Separate consent from the macOS Screen Recording permission. Needs your Claude login. |
| Voice | Personality (Ultron or Plain) and Design voice | menu | - | How Zeus sounds and what it calls itself. | missing | custom | `voice.personality` | Zeus addition. Voice page. |
| Dictation | Murmure speech engines | menu | - | Which speech recognition writes your words. | missing | custom | `dictation.engine` | Zeus addition. Murmure page. |

## Keep awake

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Insomnia | Insomnia (lid-closed mode) | toggle | - | Keep agents working with the lid closed. | missing | custom | `insomnia.lidClosed` | Zeus addition. Insomnia page. |

## Prompter

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Teleprompter | Follow my presentation | toggle | - | Opens the prompter when a slideshow starts. | missing | custom | `prompter.followPresentation` | Zeus addition. Features page; stored under the prompter key. |
| Teleprompter | Advance slides when I finish their notes | toggle | - | Voice-follow moves to the next slide. | missing | custom | `prompter.followAdvances` | Zeus addition. Features page. |
| Teleprompter | Hide the prompter from screen sharing | toggle | - | You see it; shares do not. | missing | custom | `prompterWindow.private` | Zeus addition. Features page. |

## Agents

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Browser agent | Let Zeus work in Chrome | toggle | - | Web tasks, step by step, with a card you can stop. | missing | live | `browserAgent.enabled` | Zeus addition. |
| Browser agent | Most steps per task | menu | - | Where a web task stops and tells you. | missing | live | `browserAgent.maxSteps` | Zeus addition. |
| Browser agent | Always ask before | text | - | Extra words that always show an approval card. | missing | live | `browserAgent.alwaysAsk` | Zeus addition. Added to the built-in list (buy, send, delete, post...). |
| Browser agent | Browser for the agent | menu | - | Your own Chrome through the ZEUS extension, or a separate browser (browser-use) with its own profile. | missing | live | `browserAgent.backend` | Zeus addition. The separate one needs the Set up button once; `zeus browse --separate` forces it for one task. |
| Browser agent | Allowed sites (separate browser) | text | - | Sites the separate browser may open, separated by commas. Empty means any site. | missing | live | `browserAgent.allowedDomains` | Zeus addition. Passed to browser-use as BROWSER_USE_ALLOWED_DOMAINS and checked before every open. |
| Browser agent | Mode | menu | - | Auto reads questions in Ask mode and acts when you ask for a change. Leading /ask, /act, /dev or /plan overrides one task. | missing | live | `browserAgent.mode` | Zeus addition. Enforced in Swift code inside BrowserAgentLoop before any step executes. |
| Browser agent | Plan before acting | toggle | - | Drafts a short step plan and waits for your approval card before clicking or typing. | missing | live | `browserAgent.planBeforeAct` | Zeus addition. Off by default; /plan or --plan enables it for one task. |
| Browser agent | Scheduled page watches | toggle | - | Opt-in HTTPS checks on saved pages, alerting in the notch when a condition matches. Off until you turn it on. | missing | live | `browserAgent.watchesEnabled` | Zeus addition. Off by default and never enabled by an import. Uses ephemeral HTTPS-only no-redirect fetches capped at 256 KB. |
| Scribe | When a meeting starts | menu | - | Off, ask first, or start notes on its own when a call or calendar meeting begins. | missing | live | `scribe.autoStart` | Zeus addition. Settings > Features > Scribe, one segmented row. Choosing Start automatically is the opt-in: it stamps scribe.autoStart.optInAt and asks macOS for Microphone once if it never asked. Any other choice, a section reset or an import withdraws it, and an import never selects it. Automatic start also needs Microphone allowed and one earlier recording on this Mac; otherwise Zeus asks. The detector never prompts for permission. |
| Coding | Default coding agent | menu | - | Claude Code, Codex, Gemini or Cursor Agent. | missing | custom | `code.tool` | Zeus addition. Stored under the code.tool key. |
| Coding | Terminal app | menu | - | Automatic, Ghostty, iTerm, Warp or Terminal. | missing | custom | `code.terminal` | Zeus addition. Stored under the code.terminal key. |
| Research | Research depth | menu | - | Quick or Deep when you do not say deep research. | missing | live | `research.depth` | Zeus addition. |
| Research | Save reports in | text | - | A folder for research reports. | missing | live | `research.folder` | Zeus addition. Empty keeps the second brain, else Documents/Zeus Research. |
| Models | Models Zeus uses (read-only) | status | - | Which model each engine uses, never above Haiku or Sonnet. | missing | custom | `models.caps` | Zeus addition. Read-only display of ModelCap. |
| Drive | When Zeus may drive your Mac | menu | - | How much Zeus may do on its own on your Mac. | missing | custom | `privacy.driveAutonomy` | Zeus addition. Privacy page; stored under drive.autonomy. |
| Drive | Move the system pointer | toggle | - | Drive mode may glide and click with CGEvent when Accessibility cannot. | missing | live | `present.physicalPointer` | L5. Off by default. Key present.physicalPointer. |

## Tiling

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Arrange | Arrange my windows from the keyboard | toggle | - | Snaps the windows on each screen into a tidy grid, and keys move focus, swap windows and flip a split. Off until you turn it on. | missing | live | `tiling.enabled` | Zeus addition. Off by default, and a settings import never turns it on. It reads the frames of other apps' windows and moves them with Accessibility; no window title or content is read or stored. |
| Arrange | Tiling keys | menu | - | The keys you hold with a letter or an arrow to move, swap and resize windows. Control-Option is also Talk to Zeus and pointing, and VoiceOver uses it, so Zeus asks you to pick another pair when they clash. | missing | live | `tiling.keyBase` | Zeus addition. An unknown stored choice reads as Control-Option-Command. |
| Layout | Gap between windows | slider | - | Space between two tiled windows, in points. | missing | live | `tiling.innerGap` | Zeus addition. Whole points; the engine keeps it between 0 and 64. |
| Layout | Gap to the screen edge | slider | - | Space between the tiled windows and the edge of the screen, in points. | missing | live | `tiling.outerGap` | Zeus addition. Whole points; the engine keeps it between 0 and 64. |
| Layout | Default split | slider | - | How much of a slot the window already there keeps when a new window joins it. | missing | live | `tiling.splitRatio` | Zeus addition. A percentage; the engine keeps it between 15 and 85. |
| Focus | Ring the focused window | toggle | - | Draws a thin ring around the window the tiling keys act on. | missing | live | `tiling.focusBorder` | Zeus addition. Applies while tiling is on. |
| Left out | Apps Zeus never tiles | text | - | Bundle ids, separated by commas. Their windows are left where they are. | missing | live | `tiling.excludedApps` | Zeus addition. Bundle ids, comma separated; case is kept. |

## Shelf

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Fling | Send and receive with nearby Macs | toggle | - | Lets this Mac send files to other Macs running Zeus and receive files from them. Off until you turn it on. Turning it on makes macOS ask once for Local Network access. | missing | live | `fling.enabled` | Zeus addition. Opt-in, and a settings import never turns it on. Nothing listens or advertises while it is off. Also the Turn on button on the Shelf. |
| Fling | Receive while the notch is closed | toggle | - | Keeps receiving from paired Macs when the notch is not open. | missing | live | `fling.receiveInBackground` | Zeus addition. Applies once Fling is on. |
| Fling | Name shown to nearby Macs | text | - | Leave empty to use this Mac's name. | missing | live | `fling.deviceName` | Zeus addition. Shown to Macs that are not paired yet; a paired Mac keeps the name it had when you paired. |
| Fling | Who can see this Mac | segmented | - | Everyone nearby shows this Mac to nearby Macs running Zeus. Paired only shows it to Macs you already paired and closes the pairing door. Off hides it and stops receiving. | missing | live | `fling.visibility` | Zeus addition. Paired only advertises an id and nothing else. |
| Fling | Accept from paired Macs without asking | toggle | - | A paired Mac can send without a prompt each time. Turn off to be asked for every stack. | missing | live | `fling.autoAcceptPaired` | Zeus addition. A Mac that is not paired is never accepted this way. |
| Fling | Where arrivals go | segmented | - | Downloads folder, the clipboard, or ask each time. | missing | live | `fling.saveMode` | Zeus addition. Without Downloads access, files go to a private inbox and the Shelf says so. |
| Fling | Show arrivals as floating papers | toggle | - | Each arrival floats on screen as a small paper you can drag out or close. Closing one never removes it from the Shelf. | missing | live | `fling.papers` | Zeus addition. Off by default. |
| Fling | Flick sensitivity | segmented | - | How fast a drag must be to count as a flick toward a nearby Mac. | missing | live | `fling.flickSensitivity` | Zeus addition. 1800, 1200 or 800 points per second over the last 80 ms. |
| Fling | Open received links in the browser | toggle | - | A link from a paired Mac opens in your browser when it arrives. Only http and https links. | missing | live | `fling.openLinks` | Zeus addition. A link from a Mac that is not paired is kept as a file and never opened. |
| Fling | Paired Macs | button | - | The Macs you paired. Remove one and it must pair again before it can send. | missing | custom | `fling.pairedMacs` | Zeus addition. Hand-built list on the Shelf page; Remove deletes the key from the Keychain. |

## Agents

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Utilities | Auto-clear clipboard | toggle | - | Clears the system pasteboard after the chosen time if nothing newer was copied. Off until turned on. | missing | live | `clipboard.autoClear` | Zeus addition. ChangeCount-safe auto-clear; off by default and never enabled by import. |
| Utilities | Clear clipboard after | menu | - | How long a copied item stays on the pasteboard while auto-clear is on. | missing | live | `clipboard.autoClearMinutes` | Zeus addition. Applies only while clipboard.autoClear is on. |
| Utilities | Clean tracking parameters on paste | toggle | - | Strips utm and click-tracking query fields from http and https links when copying plain text. | missing | live | `clipboard.cleanLinks` | Zeus addition. Off by default. |
| Utilities | Clipboard ignored apps | text | - | Comma-separated app names or bundle IDs excluded from clipboard history capture. | missing | live | `clipboard.ignoredApps` | Zeus addition. |
| Utilities | Lower speaker volume when headphones unplug | toggle | - | Drops Mac speaker volume to your chosen ceiling when headphones disconnect. | missing | live | `audio.headphoneQuiet` | Zeus addition. Off by default. |
| Utilities | Speaker ceiling after headphone unplug | menu | - | Maximum speaker volume applied when headphones disconnect while audio.headphoneQuiet is on. | missing | live | `audio.headphoneQuietLevel` | Zeus addition. |
| Utilities | Automatic audio device priority | toggle | - | Automatically switches default output and input to your highest-priority connected audio device. | missing | live | `audio.priorityEnabled` | Zeus addition. Off by default; never enabled by import. |
| Utilities | Audio output priority order | text | - | Newline-separated preferred audio output device names or UIDs in priority order. | missing | live | `audio.outputPriority` | Zeus addition. |
| Utilities | Audio input priority order | text | - | Newline-separated preferred audio input device names or UIDs in priority order. | missing | live | `audio.inputPriority` | Zeus addition. |
| Utilities | Preferred microphone input UID | text | - | Machine-local Core Audio UID of the pinned preferred microphone input. | missing | live | `audio.preferredInputUID` | Zeus addition. Machine-local; never imported. |
| Utilities | Block accidental Apple Music launches | toggle | - | Stops media keys and Bluetooth devices from auto-launching Apple Music when no player is running. | missing | live | `music.blockAutoLaunch` | Zeus addition. Off by default; includes timed escape hatch. |
| Utilities | Only block Apple Music after a media key | toggle | - | Allows manual Finder or Dock launches of Apple Music while blocking launches triggered right after a media key. | missing | live | `music.blockMediaKeyOnly` | Zeus addition. Off by default. |
| Utilities | Turn Bluetooth off during sleep | toggle | - | Powers Bluetooth off when sleeping and restores it on wake; stays on in clamshell mode with Bluetooth input. | missing | live | `bluetooth.offDuringSleep` | Zeus addition. Off by default; clamshell HID guarded. |
| Utilities | Brightness keys follow pointer display | toggle | - | Steps hardware brightness on the display under the pointer using DisplayServices or DDC/CI. | missing | live | `display.cursorKeys` | Zeus addition. Off by default. |
| Utilities | Fine half-step brightness | toggle | - | Uses 1/32 steps instead of 1/16 steps when adjusting pointer-display brightness. | missing | live | `display.halfStepBrightness` | Zeus addition. Off by default. |
| Utilities | Brightness key step size | menu | - | Step size applied per brightness key press on the pointer display. | missing | live | `display.brightnessStep` | Zeus addition. |
| Utilities | XDR extra brightness headroom | toggle | - | Unlocks extra EDR brightness headroom on Liquid Retina XDR panels and automatically steps down under heat or sleep. | missing | live | `display.xdrHeadroom` | Zeus addition. Off by default; thermal safety guarded. |
| Utilities | XDR brightness boost level | menu | - | Target EDR headroom factor when XDR extra brightness is enabled on an XDR panel. | missing | live | `display.xdrBoostLevel` | Zeus addition. |
| Utilities | Fan control and temperature curves | toggle | - | Controls fan speed using manual RPM or a temperature curve via an opt-in helper; auto-restores macOS fan control on quit, sleep, or high temperature. | missing | live | `fan.controlEnabled` | Zeus addition. Off by default; opt-in helper only. |
| Utilities | Fan control mode | menu | - | Whether fans follow macOS Auto, manual RPM, or a temperature curve. | missing | live | `fan.mode` | Zeus addition. |
| Utilities | Fan temperature curve preset | menu | - | Built-in or custom temperature-to-RPM curve preset used in curve mode. | missing | live | `fan.curvePreset` | Zeus addition. |
| Utilities | Manual fan target RPM | menu | - | Target fan speed used in Manual RPM mode, clamped to hardware min/max. | missing | live | `fan.manualRPM` | Zeus addition. |
| Utilities | Custom fan curve points | text | - | Comma-separated temperature:percent pairs (for example 45:0,65:35,80:75,90:100) used when curve preset is Custom. | missing | live | `fan.customCurvePoints` | Zeus addition. |
| Utilities | Per-fan manual RPM overrides | text | - | Optional comma-separated fanIndex:rpm pairs (for example 0:3200,1:2800) used in Manual RPM mode. | missing | live | `fan.perFanManualRPM` | Zeus addition. |
| Utilities | Fan thermal safety limit | menu | - | Temperature at which Zeus immediately releases fans back to macOS automatic control. | missing | live | `fan.safetyCutoffC` | Zeus addition. |
| Utilities | Keep awake while selected apps run | toggle | - | Automatically prevents idle sleep while any listed app is running. | missing | live | `keepAwake.onSelectedApps` | Zeus addition. Off by default; respects battery and thermal guards. |
| Utilities | Keep-awake trigger apps | text | - | Comma-separated app names or bundle IDs that hold the Mac awake while running. | missing | live | `keepAwake.triggerApps` | Zeus addition. |
| Utilities | Keep awake while on AC power | toggle | - | Automatically prevents idle sleep while connected to AC power. | missing | live | `keepAwake.onACPower` | Zeus addition. Off by default. |
| Utilities | Keep awake while external display connected | toggle | - | Automatically prevents idle sleep while an external display is attached. | missing | live | `keepAwake.onExternalDisplay` | Zeus addition. Off by default. |
| Utilities | Dock window previews | toggle | - | Shows a clickable window strip when hovering a running app on the Dock. | missing | live | `dock.preview` | Zeus addition. Off by default; needs Accessibility. |
| Utilities | Dock icon click and scroll actions | toggle | - | Click active Dock icons to hide, minimize, or cycle windows; middle-click quits; scroll minimizes or raises. | missing | live | `dock.clickActions` | Zeus addition. Off by default; needs Accessibility. |
| Utilities | Active Dock icon click action | menu | - | What clicking the frontmost app icon on the Dock does while Dock click actions are on. | missing | live | `dock.clickMode` | Zeus addition. Applies while dock.clickActions is on. |
| Utilities | App and window switcher HUD | toggle | - | Enables the searchable app and window switcher overlay with display filters and optional live previews. | missing | live | `windows.appSwitcher` | Zeus addition. Off by default; uses live previews only when Screen Recording is already granted. |
| Utilities | Compact App Switcher layout | toggle | - | Uses a compact icon-only strip in the App and Window Switcher without thumbnails. | missing | live | `windows.appSwitcherCompact` | Zeus addition. |
| Utilities | Screen-edge drag to snap | toggle | - | Shows a snap preview when dragging a window to a screen edge or corner and snaps on release. | missing | live | `windows.edgeSnap` | Zeus addition. Off by default; needs Accessibility. |
| Utilities | Modifier-drag window move and resize | toggle | - | Hold the chosen modifier pair to drag-move a window or add Shift to drag-resize it. | missing | live | `windows.modifierDrag` | Zeus addition. Off by default; needs Accessibility. |
| Utilities | Modifier-drag key pair | menu | - | Modifier key pair held while dragging to move or resize any window. | missing | live | `windows.modifierDragKey` | Zeus addition. |
| Utilities | Green button fills screen without new Space | toggle | - | Clicking a window green button fills the current display instead of creating a new Space. Option-click keeps native fullscreen. | missing | live | `windows.greenButtonMaximize` | Zeus addition. Off by default; needs Accessibility. |
| Utilities | Fixed Space order | toggle | - | Stops macOS from rearranging Spaces by recent use and restores your previous setting when turned off. | missing | live | `windows.fixedSpaceOrder` | Zeus addition. Off by default; saves and restores com.apple.dock mru-spaces. |
| Utilities | Focus follows mouse | toggle | - | Brings the window under the pointer forward after the chosen pause. | missing | live | `windows.focusFollowsMouse` | Zeus addition. Off by default; needs Accessibility. |
| Utilities | Focus follows mouse pause | menu | - | How long the pointer rests on a window before raising it. | missing | live | `windows.focusDelayMs` | Zeus addition. Applies while windows.focusFollowsMouse is on. |
| Utilities | Quit selected apps when last window closes | toggle | - | Quits the apps listed below once their last standard window closes. | missing | live | `windows.quitOnClose` | Zeus addition. Off by default; never quits system apps or Zeus. |
| Utilities | Apps to quit on last window close | text | - | Comma-separated app names or bundle IDs that quit when their last window closes. | missing | live | `windows.quitOnCloseApps` | Zeus addition. Applies while windows.quitOnClose is on. |
| Utilities | Quit and close protection | toggle | - | Prevents accidental Cmd+Q or Cmd+W with a hold, double press, or extra modifier. | missing | live | `windows.quitProtection` | Zeus addition. Off by default; needs Accessibility. |
| Utilities | Protect shortcuts | menu | - | Choose whether to guard Cmd+Q alone or both Cmd+Q and Cmd+W. | missing | live | `windows.quitProtectionScope` | Zeus addition. Applies while windows.quitProtection is on. |
| Utilities | Quit protection method | menu | - | Require holding the shortcut, pressing twice, or adding Option. | missing | live | `windows.quitProtectionMode` | Zeus addition. Applies while windows.quitProtection is on. |
| Utilities | Protected apps (blank for all) | text | - | Optional comma-separated app names or bundle IDs to guard; leave blank to guard all regular apps. | missing | live | `windows.quitProtectionApps` | Zeus addition. Applies while windows.quitProtection is on. |
| Utilities | Reverse external mouse scroll wheel | toggle | - | Flips notched external mouse vertical wheel direction while keeping trackpad gestures native. | missing | live | `mouse.reverseWheel` | Zeus addition. Off by default; dedicated event tap thread. |
| Utilities | Reverse external mouse horizontal scroll | toggle | - | Flips external mouse horizontal scroll independently of the trackpad. | missing | live | `mouse.reverseHorizontal` | Zeus addition. Off by default. |
| Utilities | External mouse scroll speed | menu | - | Independent scroll distance multiplier for external mouse wheels, even when smooth scrolling is off. | missing | live | `mouse.scrollSpeed` | Zeus addition. |
| Utilities | Smooth external mouse wheel | toggle | - | Smooths notched external mouse wheel stepping while leaving trackpad native. | missing | live | `mouse.smoothScroll` | Zeus addition. Off by default. |
| Utilities | Smooth scroll speed | menu | - | Scroll distance multiplier when smooth scrolling is on. | missing | live | `mouse.smoothSpeed` | Zeus addition. Applies while mouse.smoothScroll is on. |
| Utilities | Smooth scroll response | menu | - | How quickly smooth scroll settles after each wheel tick. | missing | live | `mouse.smoothResponse` | Zeus addition. Applies while mouse.smoothScroll is on. |
| Utilities | Linear mouse scrolling | toggle | - | Scrolls a fixed number of lines per mouse wheel notch regardless of spin speed. | missing | live | `mouse.linearScroll` | Zeus addition. Off by default. |
| Utilities | Lines per linear wheel notch | menu | - | Constant line step applied to each mouse wheel notch when linear scrolling is on. | missing | live | `mouse.linearScrollLines` | Zeus addition. Applies while mouse.linearScroll is on. |
| Utilities | Scroll sideways while holding a key | menu | - | Turns vertical mouse wheel movement into horizontal scroll while holding the chosen modifier. | missing | live | `mouse.sidewaysModifier` | Zeus addition. Off by default. |
| Utilities | Modifier + Scroll to zoom | toggle | - | Hold the chosen modifier key and scroll to zoom in or out across apps. | missing | live | `mouse.scrollZoom` | Zeus addition. Off by default; never enabled by import. |
| Utilities | Scroll zoom modifier key | menu | - | Modifier key held while scrolling to zoom when scroll zoom is enabled. | missing | live | `mouse.scrollZoomModifier` | Zeus addition. |
| Utilities | Linear mouse acceleration | toggle | - | Disables mouse pointer acceleration and restores your previous macOS setting when turned off. | missing | live | `mouse.linearAccel` | Zeus addition. Off by default; persists saved value. |
| Utilities | Mouse side buttons for Back and Forward | toggle | - | Maps external mouse buttons 3 and 4 to Command+[ and Command+]. | missing | live | `mouse.sideButtons` | Zeus addition. Off by default. |
| Utilities | Custom mouse button shortcuts | toggle | - | Assigns custom actions or keyboard shortcuts to extra mouse buttons 3, 4, and 5 and tilt wheels. | missing | live | `mouse.buttonShortcuts` | Zeus addition. Off by default. |
| Utilities | Mouse button 3 action | menu | - | Action triggered by extra mouse button 3. | missing | live | `mouse.button3Action` | Zeus addition. |
| Utilities | Mouse button 3 custom shortcut | text | - | Keyboard shortcut (for example Command-Shift-T) sent when Mouse button 3 is set to Custom Shortcut. | missing | live | `mouse.button3Shortcut` | Zeus addition. |
| Utilities | Mouse button 4 action | menu | - | Action triggered by extra mouse button 4. | missing | live | `mouse.button4Action` | Zeus addition. |
| Utilities | Mouse button 4 custom shortcut | text | - | Keyboard shortcut sent when Mouse button 4 is set to Custom Shortcut. | missing | live | `mouse.button4Shortcut` | Zeus addition. |
| Utilities | Mouse button 5 action | menu | - | Action triggered by extra mouse button 5. | missing | live | `mouse.button5Action` | Zeus addition. |
| Utilities | Mouse button 5 custom shortcut | text | - | Keyboard shortcut sent when Mouse button 5 is set to Custom Shortcut. | missing | live | `mouse.button5Shortcut` | Zeus addition. |
| Utilities | Mouse side-wheel left action | menu | - | Action triggered when tilting an external mouse wheel left while custom mouse button shortcuts are on. | missing | live | `mouse.sideWheelLeftAction` | Zeus addition. |
| Utilities | Mouse side-wheel right action | menu | - | Action triggered when tilting an external mouse wheel right while custom mouse button shortcuts are on. | missing | live | `mouse.sideWheelRightAction` | Zeus addition. |
| Utilities | Mouse button-drag gestures for Spaces and Mission Control | toggle | - | Hold an extra mouse button and drag left or right to switch Spaces, up for Mission Control, down for App Expose. | missing | live | `mouse.buttonDragGestures` | Zeus addition. Off by default. |
| Utilities | Three-finger trackpad press or tap as middle click | toggle | - | Turns a three-finger trackpad press, drag, or quick tap into a middle click. | missing | live | `mouse.threeFingerMiddleClick` | Zeus addition. Off by default; dynamic MultitouchSupport bridge. |
| Utilities | Debounce unintended mouse clicks | toggle | - | Drops accidental rapid clicks from worn mouse buttons without delaying normal clicks. | missing | live | `mouse.debounce` | Zeus addition. Off by default; multi-button filter. |
| Utilities | Mouse debounce window | menu | - | Bounce window used to filter rapid duplicate mouse clicks. | missing | live | `mouse.debounceMs` | Zeus addition. |
| Utilities | Apps to leave alone for mouse enhancements | text | - | Comma-separated app names or bundle IDs excluded from Zeus mouse enhancements. | missing | live | `mouse.excludedApps` | Zeus addition. |
| Utilities | Keyboard chatter debounce | toggle | - | Filters unintended repeated key presses from worn switches while keeping OS key repeat intact. | missing | live | `keyboard.debounce` | Zeus addition. Off by default; needs Accessibility. |
| Utilities | Key debounce window | menu | - | Minimum interval before a physical repeat of the same key is accepted. | missing | live | `keyboard.debounceMs` | Zeus addition. |
| Utilities | Super key (Hyper modifier and tap action) | toggle | - | Turns Caps Lock or a right-side modifier into Control+Option+Shift+Command on hold, with a separate tap action. | missing | live | `keyboard.superKey` | Zeus addition. Off by default; needs Accessibility. |
| Utilities | Super key trigger | menu | - | Which physical key acts as the Super key. | missing | live | `keyboard.superKeyTrigger` | Zeus addition. |
| Utilities | Super key tap action | menu | - | Action triggered when tapping the Super key without another key. | missing | live | `keyboard.superKeyTap` | Zeus addition. |
| Utilities | Super key tap custom shortcut | text | - | Keyboard shortcut (for example Command-Space) fired when Super key tap action is Custom Shortcut. | missing | live | `keyboard.superKeyTapShortcut` | Zeus addition. |
| Utilities | Super key app exclusions | text | - | Comma-separated app names or bundle IDs where Super key passes through untouched. | missing | live | `keyboard.superKeyExcludedApps` | Zeus addition. |
| Utilities | Auto-expand typed text snippets | toggle | - | Expands saved snippet triggers automatically as you type outside password fields. | missing | live | `snippets.autoExpand` | Zeus addition. Off by default; AX secure-field guarded. |
| Utilities | Finder cut and paste | toggle | - | Rewrites Command+X and Command+V in Finder file lists into Move, leaving text fields untouched. | missing | live | `finder.cutPaste` | Zeus addition. Off by default; AX text-field safe. |
| Utilities | Finder F2 rename | toggle | - | Pressing F2 on a selected item in Finder starts inline rename while leaving text fields untouched. | missing | live | `finder.f2Rename` | Zeus addition. Off by default. |
| Utilities | Paste copied image as PNG in Finder | toggle | - | Pressing Command+V in Finder when an image is on the clipboard saves it as a timestamped PNG in the active folder. | missing | live | `finder.pasteImageAsPNG` | Zeus addition. Off by default. |
| Utilities | Finder New File templates | toggle | - | Creates new files from built-in or custom templates in the active Finder folder via shortcut, Command Bar, or Quick Panel. | missing | live | `finder.newFile` | Zeus addition. Off by default; never enabled by import. |
| Utilities | Default Finder New File template | menu | - | Template pre-selected when creating a new file in Finder. | missing | live | `finder.newFileDefaultTemplate` | Zeus addition. |
| Utilities | Disk image (.dmg) install action on Shelf | toggle | - | Enables the explicit Install app from DMG action on Shelf disk images with rollback preservation. | missing | live | `finder.dmgInstall` | Zeus addition. Off by default. |
| Utilities | Watch mounted disk images (.dmg) for install | toggle | - | Offers one-click install with rollback when a disk image containing an app is mounted; respects .zeus-no-install and asks before trashing untagged images outside Downloads. | missing | live | `finder.dmgAutoWatch` | Zeus addition. Off by default. |
| Utilities | Clear clipboard on sleep | toggle | - | Clears the system pasteboard automatically when the Mac goes to sleep. | missing | live | `clipboard.clearOnSleep` | Zeus addition. Off by default. |
| Utilities | Clear clipboard on screen lock | toggle | - | Clears the system pasteboard automatically when the screen locks. | missing | live | `clipboard.clearOnLock` | Zeus addition. Off by default. |
| Utilities | Clean tracking URLs automatically on copy | toggle | - | Automatically strips ad and analytics tracking parameters and unwraps click-tracker redirects when copying an http or https link. | missing | live | `clipboard.autoCleanURLs` | Zeus addition. Off by default. |
| Utilities | Persist text clipboard history locally | toggle | - | Saves non-concealed text, file, and link clipboard entries locally on this Mac with owner-only file permissions. | missing | live | `clipboard.persistHistory` | Zeus addition. Off by default. |
| Utilities | Near-cursor floating Drop Shelf | toggle | - | Enables the floating near-cursor drop tray for files, parked text, and clean links with Share menu support. | missing | live | `shelf.nearCursorTray` | Zeus addition. Off by default. |
| Utilities | Quick Panel favorites palette | toggle | - | Enables the floating Quick Panel palette for instant 1-8 utility launches. | missing | live | `quickPanel.enabled` | Zeus addition. Off by default. |
| Utilities | Radial menu profile | menu | - | Chooses the action set and nested submenus shown in the pointer-centered Radial menu. | missing | live | `utilities.radialProfile` | Zeus addition. |
| Utilities | Wallpaper Manager | toggle | - | Enables local folder wallpapers, per-display scaling, timed rotation, and light/dark wallpaper pairing. | missing | live | `wallpaper.enabled` | Zeus addition. Off by default; never enabled by import. |
| Utilities | Wallpaper library folder | text | - | Machine-local folder scanned for desktop wallpapers. Never imported from settings files. | missing | live | `wallpaper.folderPath` | Zeus addition. Never imported. |
| Utilities | Wallpaper scaling | menu | - | How wallpapers are fitted onto each display. | missing | live | `wallpaper.scaling` | Zeus addition. |
| Utilities | Wallpaper rotation interval | menu | - | How often Zeus cycles to the next wallpaper in the library folder. | missing | live | `wallpaper.rotationInterval` | Zeus addition. |
| Utilities | Light appearance wallpaper path | text | - | Optional machine-local wallpaper applied automatically in macOS Light Mode. Never imported. | missing | live | `wallpaper.lightImagePath` | Zeus addition. Never imported. |
| Utilities | Dark appearance wallpaper path | text | - | Optional machine-local wallpaper applied automatically in macOS Dark Mode. Never imported. | missing | live | `wallpaper.darkImagePath` | Zeus addition. Never imported. |
| Utilities | Cleaning lock overlay style | menu | - | Chooses whether Cleaning Lock covers screens in opaque black or shows a compact floating indicator while locking input. | missing | live | `cleaning.overlayStyle` | Zeus addition. |
| Utilities | Quit All excluded apps | text | - | Comma-separated app names or bundle identifiers kept open when running Quit All. | missing | live | `utilities.quitExcludedApps` | Zeus addition. |
| Utilities | Recent Downloads strip in Notch Shelf | toggle | - | Shows recent files from ~/Downloads inside the Notch Shelf tab for quick drag, share, or reveal. | missing | live | `notch.downloadsSection` | Zeus addition. Off by default. |
| Utilities | Custom Downloads folder for Notch | text | - | Optional machine-local downloads folder path watched instead of ~/Downloads. Never imported. | missing | live | `notch.downloadsFolder` | Zeus addition. Never imported. |
| Utilities | Camera mirror shortcut in Notch Shelf | toggle | - | Shows a one-click camera mirror button in the Notch Shelf tab without opening the camera until clicked. | missing | live | `notch.embeddedCamera` | Zeus addition. Off by default. |
| Utilities | Notch scroll and swipe gestures | toggle | - | Lets trackpad swipes over the Notch open or close the panel and switch tabs or tracks. | missing | live | `notch.gestures` | Zeus addition. Off by default; never enabled by import. |
| Utilities | Notch screen region watch | toggle | - | Enables user-selected screen-region watching with change, settle, text, and numeric alerts in the Notch. | missing | live | `notch.watchRegion` | Zeus addition. Off by default; never enabled by import. |
| Utilities | Bluetooth accessory low-battery alert | menu | - | Raises a Notch alert when a connected Bluetooth keyboard, mouse, trackpad, or headset drops to or below this battery percentage. | missing | live | `notch.accessoryLowBattery` | Zeus addition. |
| Utilities | Extra Codex home directories | text | - | Colon- or comma-separated extra CODEX_HOME folders scanned locally for multi-account usage and banked resets. | missing | live | `usage.extraCodexHomes` | Zeus addition. |
| Utilities | Machine load, GPU, fan, memory, disk, and network alerts | toggle | - | Raises notch alerts on sustained high CPU/GPU load, memory pressure, low disk space, high fan speed, heat, or lost network. | missing | live | `machine.alerts` | Zeus addition. Off by default. |
| Utilities | CPU alert threshold | menu | - | Sustained CPU utilization percentage that triggers a high-CPU alert. | missing | live | `machine.alertCPUThreshold` | Zeus addition. |
| Utilities | GPU alert threshold | menu | - | Sustained GPU utilization percentage that triggers a high-GPU alert. | missing | live | `machine.alertGPUThreshold` | Zeus addition. |
| Utilities | Memory pressure alert threshold | menu | - | Sustained memory utilization percentage that triggers a memory pressure alert. | missing | live | `machine.alertMemoryThreshold` | Zeus addition. |
| Utilities | Temperature alert threshold | menu | - | Sustained hardware temperature that triggers a thermal alert. | missing | live | `machine.alertTempThreshold` | Zeus addition. |
| Utilities | Battery temperature alert threshold | menu | - | Battery temperature that triggers a warm-battery alert. | missing | live | `machine.alertBatteryTempThreshold` | Zeus addition. |
| Utilities | Low disk space alert threshold | menu | - | Minimum free root-volume disk space before raising a low-disk alert. | missing | live | `machine.alertDiskLowGB` | Zeus addition. |
| Utilities | Excluded disk volumes | text | - | Comma-separated mounted volume names or paths hidden from the Machine multi-volume disk readout. | missing | live | `machine.excludedDiskVolumes` | Zeus addition. |
| Utilities | Camera preview window | toggle | - | Opens the live camera mirror preview. Off at launch; asks macOS for Camera only after you turn it on. | missing | live | `camera.preview` | Zeus addition. Off by default and never enabled by import. |
| Utilities | Upload captures to your own expiring-link endpoint | toggle | - | Enables explicit upload of edited screenshots and exported recordings to your own HTTPS S3, R2, or custom endpoint. Zero built-in cloud uploads. | missing | live | `capture.expiringLink.enabled` | Zeus addition. Off by default; never enabled by import. |
| Utilities | Expiring-link upload endpoint (HTTPS) | text | - | Your own HTTPS presigned S3/R2 or custom upload endpoint URL. Never imported from settings files. | missing | live | `capture.expiringLink.endpointURL` | Zeus addition. Never imported. |
| Utilities | Expiring-link upload HTTP method | menu | - | HTTP method used when uploading to your configured endpoint. | missing | live | `capture.expiringLink.method` | Zeus addition. |
| Utilities | Expiring-link public base URL (optional HTTPS) | text | - | Optional HTTPS public base URL joined with the uploaded filename when your endpoint returns no JSON url field. | missing | live | `capture.expiringLink.publicBaseURL` | Zeus addition. Never imported. |
| Utilities | Cleaner reminder | toggle | - | Shows an occasional local reminder to review old caches, logs, and orphaned containers in App Management. Off by default; never runs cleanup automatically. | missing | live | `utils.cleaner.reminder` | Zeus addition. Off by default; never enabled by import. |
| Utilities | Cleaner reminder schedule | menu | - | How often to show the local Cleaner reminder when turned on. | missing | live | `utils.cleaner.reminderInterval` | Zeus addition. |

## Shortcut

| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |
|---|---|---|---|---|---|---|---|---|
| Utility shortcuts | Take over macOS shortcuts while active | toggle | - | Allows selected Zeus shortcuts marked takeover (such as Command-Tab or Command-Space) to override macOS shortcuts while turned on. | missing | live | `shortcuts.takeoverMacOS` | Zeus addition. Off by default; releases shortcuts immediately when off. |
| Utility shortcuts | Command Bar shortcut | menu | - | Global shortcut to open the unified Command Bar. | missing | live | `shortcut.util.commandBar` | Zeus addition. |
| Utility shortcuts | Quick panel shortcut | menu | - | Global shortcut to open the floating favorite tools Quick panel. | missing | live | `shortcut.util.quickPanel` | Zeus addition. |
| Utility shortcuts | App and window switcher shortcut | menu | - | Global shortcut to open the App and Window Switcher HUD. | missing | live | `shortcut.util.appSwitcher` | Zeus addition. |
| Utility shortcuts | Cycle audio output shortcut | menu | - | Global shortcut to switch to the next audio output device. | missing | live | `shortcut.util.outputSwitch` | Zeus addition. |
| Utility shortcuts | Toggle Mic Mute shortcut | menu | - | Global shortcut to toggle confirmed microphone mute. | missing | live | `shortcut.util.micMute` | Zeus addition. |
| Utility shortcuts | Paste as plain text shortcut | menu | - | Global shortcut to paste clipboard text without formatting while preserving original clipboard content. | missing | live | `shortcut.util.pastePlain` | Zeus addition. |
| Utility shortcuts | Open Clipboard History shortcut | menu | - | Global shortcut to open the Notch Clipboard History tab. | missing | live | `shortcut.util.clipboardHistory` | Zeus addition. |
| Utility shortcuts | Toggle Floating Drop Shelf shortcut | menu | - | Global shortcut to show or hide the near-cursor floating Drop Shelf. | missing | live | `shortcut.util.floatingShelf` | Zeus addition. |
| Utility shortcuts | New file in Finder shortcut | menu | - | Global shortcut to open the Finder New File template picker for the active Finder folder. | missing | live | `shortcut.util.finderNewFile` | Zeus addition. |
| Utility shortcuts | Cleaning Mode lock shortcut | menu | - | Global shortcut to toggle keyboard and trackpad Cleaning Mode lock. | missing | live | `shortcut.util.cleaningMode` | Zeus addition. |
| Utility shortcuts | Fill window shortcut | menu | - | Global shortcut to fill the front window without creating a new Space. | missing | live | `shortcut.util.fillWindow` | Zeus addition. |
| Utility shortcuts | Snap window left half shortcut | menu | - | Global shortcut to snap the front window to the left half of its display. | missing | live | `shortcut.util.snapLeftHalf` | Zeus addition. |
| Utility shortcuts | Snap window right half shortcut | menu | - | Global shortcut to snap the front window to the right half of its display. | missing | live | `shortcut.util.snapRightHalf` | Zeus addition. |
| Utility shortcuts | Snap window top half shortcut | menu | - | Global shortcut to snap the front window to the top half of its display. | missing | live | `shortcut.util.snapTopHalf` | Zeus addition. |
| Utility shortcuts | Snap window bottom half shortcut | menu | - | Global shortcut to snap the front window to the bottom half of its display. | missing | live | `shortcut.util.snapBottomHalf` | Zeus addition. |
| Utility shortcuts | Center window shortcut | menu | - | Global shortcut to center the front window on its display. | missing | live | `shortcut.util.snapCenter` | Zeus addition. |
| Utility shortcuts | Snap window top-left quarter shortcut | menu | - | Global shortcut to snap the front window to the top-left quarter. | missing | live | `shortcut.util.snapTopLeft` | Zeus addition. |
| Utility shortcuts | Snap window top-right quarter shortcut | menu | - | Global shortcut to snap the front window to the top-right quarter. | missing | live | `shortcut.util.snapTopRight` | Zeus addition. |
| Utility shortcuts | Snap window bottom-left quarter shortcut | menu | - | Global shortcut to snap the front window to the bottom-left quarter. | missing | live | `shortcut.util.snapBottomLeft` | Zeus addition. |
| Utility shortcuts | Snap window bottom-right quarter shortcut | menu | - | Global shortcut to snap the front window to the bottom-right quarter. | missing | live | `shortcut.util.snapBottomRight` | Zeus addition. |
| Utility shortcuts | Snap window left third shortcut | menu | - | Global shortcut to snap the front window to the left third. | missing | live | `shortcut.util.snapLeftThird` | Zeus addition. |
| Utility shortcuts | Snap window center third shortcut | menu | - | Global shortcut to snap the front window to the center third. | missing | live | `shortcut.util.snapCenterThird` | Zeus addition. |
| Utility shortcuts | Snap window right third shortcut | menu | - | Global shortcut to snap the front window to the right third. | missing | live | `shortcut.util.snapRightThird` | Zeus addition. |
| Utility shortcuts | Move window to next display shortcut | menu | - | Global shortcut to move the front window to the next display. | missing | live | `shortcut.util.moveNextDisplay` | Zeus addition. |
| Utility shortcuts | Move window to previous display shortcut | menu | - | Global shortcut to move the front window to the previous display. | missing | live | `shortcut.util.movePrevDisplay` | Zeus addition. |
| Utility shortcuts | Restore previous window frame shortcut | menu | - | Global shortcut to restore the front window prior size and position. | missing | live | `shortcut.util.restoreWindow` | Zeus addition. |
| Utility shortcuts | Toggle Scratchpad shortcut | menu | - | Global shortcut to show or hide the Scratchpad window. | missing | live | `shortcut.util.scratchpad` | Zeus addition. |
| Utility shortcuts | Open Radial menu shortcut | menu | - | Global shortcut to open the pointer-centered Radial menu. | missing | live | `shortcut.util.radialMenu` | Zeus addition. |
| Utility shortcuts | Search snippets shortcut | menu | - | Global shortcut to search and insert a text snippet. | missing | live | `shortcut.util.snippetPicker` | Zeus addition. |
| Utility shortcuts | Screen capture selector shortcut | menu | - | Global shortcut to open the unified screen capture selector. | missing | live | `shortcut.util.captureSelector` | Zeus addition. |
| Utility shortcuts | Copy text from screen (OCR) shortcut | menu | - | Global shortcut to recognize text from a screen region. | missing | live | `shortcut.util.screenOCR` | Zeus addition. |
| Utility shortcuts | Scan QR code shortcut | menu | - | Global shortcut to scan a QR code from the screen. | missing | live | `shortcut.util.qrScan` | Zeus addition. |
| Utility shortcuts | Pick color shortcut | menu | - | Global shortcut to sample a screen color. | missing | live | `shortcut.util.colorPicker` | Zeus addition. |
| Utility shortcuts | Toggle Camera preview shortcut | menu | - | Global shortcut to open or close the Camera preview mirror. | missing | live | `shortcut.util.cameraPreview` | Zeus addition. |

## Zeus additions beyond the reference app

- Search box in the Settings sidebar (every option, section titles and notes; Return opens the first hit).
- Live preview card on Appearance (halo style, arm width, thickness and cues drawn as you change them).
- Reset this section to defaults (header button on every page).
- Export and import all settings as JSON (General).
- Keyboard navigation: Up and Down move between sections, Command F focuses search, Escape clears it.
- Sections the reference app does not have: Top Bar (tab order, weather city and units), the To-do quick-add shortcut, second-brain rows.
