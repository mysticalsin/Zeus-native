#!/usr/bin/env python3
"""One table, two outputs: teardown/glance-settings-inventory.md and Sources/Zeus/App/SettingsCatalog.swift.
the reference app labels come from studying a reference app (its fr/es Localizable.strings keys, Info.plist, binary
strings and settings icon names). Only option names and behaviour are recorded, never code or assets.
Usage: gen-settings-catalog.py <repo> <inventory.md>"""
import sys, json

# section, group, glance option, glance control, glance default, what it does,
# zeus before (has/partial/missing), zeus id, zeus kind, choices, zeus default, state, note
# state: live (wired here), custom (hand-built row already wired), stub (stored + labelled, TODO), excluded
R = []
def o(*a): R.append(a)

S='general'
o(S,'Your defaults','Language','menu','System language','Pins the app language instead of following macOS.','missing','general.language','choice',['System language','English'],'System language','stub','ZEUS copy is English only today. TODO: localize, then honour the pin.')
o(S,'Your defaults','Window appearance (System, Light, Dark)','segmented','System','Theme for Settings and the welcome guide.','missing','general.windowTheme','choice',['System','Light','Dark'],'Dark','stub','Glass is drawn dark only. TODO: light glass palette.')
o(S,'Your defaults','Default agent for new chats','menu','Claude Code','Agent used when you start a new chat from the notch.','missing','general.defaultAgent','choice',['Claude Code','Codex'],'Claude Code','live','Pre-selects the agent in Chat > New chat; falls back to the first offered agent.')
o(S,'Your defaults','Show the notch on (Built-in display, Display with the pointer, All displays)','menu','Built-in display','Which screens carry the notch.','missing','notch.displays','choice',['Built-in display','Display with the pointer','All displays'],'Built-in display','live','Rebuilds the notch windows; lock, wake and Space changes re-raise them.')
o(S,'Day to day','Launch at login','toggle','on','Starts the app when you log in.','missing','general.launchAtLogin','toggle',[],'true','live','SMAppService, bundled app only.')
o(S,'Day to day','Keep the Mac awake while agents work','toggle','off','Blocks idle sleep while an agent runs; the screen can still lock.','missing','general.keepAwake','toggle',[],'false','live','Power assertion held only while a session is working.')
o(S,'Day to day','Keep the display awake while music plays','toggle','-','Holds the display on only while the source shown in the notch is playing. Stops on low battery or heat.','missing','keepAwake.whileMusic','toggle',[],'false','live','M4. Display assertion with a two minute lease, renewed each minute, held only while a track plays (20 second grace). Uses the Keep awake battery floor and heat rule. Separate from sessions and the Home cup.')
o(S,'Day to day','Welcome back recap (Recap and return)','toggle','on','After 10 minutes or more away, the notch shows what agents finished, failed or are waiting on, and Zeus says one line about it when voice answers are on.','missing','general.welcomeBack','toggle',[],'true','live','Away is system idle time (no keys or mouse). Only agent events since you left are listed; waiting ones only while still waiting.')
o(S,'Day to day','Meeting mode (discreet during calls and screen sharing)','toggle','on','When another app uses the mic or camera, or the display is mirrored: leave captures, mute sounds, hide details.','partial','general.meetingMode','toggle',[],'true','live','Detects the mic in use by another app and mirrored displays. Camera detection TODO.')
o(S,'Day to day','Show in screen sharing','toggle','-','','missing','general.showInScreenSharing','toggle',[],'false','live','N1. Every Zeus window uses the shared sharing helper.')
o(S,'Guided setup','Run setup again','button','-','Replays the first-run guide.','has','general.runSetup','action',[],'','custom','')
o(S,'Updates','Check for updates automatically','toggle','on','','missing','about.autoUpdate','toggle',[],'false','live','N6. Polls the feed URL when set.')
o(S,'Updates','Update feed URL','text','-','','missing','about.updateFeedURL','text',[],'','live','N6. JSON feed with version and downloadURL; empty means off.')
o(S,'Updates','Check for updates','button','-','Checks now.','missing','about.checkNow','action',[],'','stub','Same as above.')

S='appearance'
o(S,'Find your look','Card style (Classic, Glass, Physical, Liquid Glass, Dashboard, Dashboard B)','picture cards','Glass','Look of the permission, running and finished cards.','partial','appearance.cardStyle','choice',['Liquid Glass','Glass','Classic','Physical','Dashboard','Dashboard B'],'Liquid Glass','live','')
o(S,'Find your look','Home style (Device, Borderless, Borderless colour)','picture cards','Device','Frame of the Home band.','missing','appearance.homeStyle','choice',['Device','Borderless','Borderless colour'],'Device','live','')
o(S,'Find your look','Customize Physical (Home and card finishes)','menus','-','Separate finishes for Home and cards in the Physical theme.','missing','appearance.physicalFinish','choice',['Same all','Separate'],'Same all','live','')
o(S,'Home','Home slot 1','menu','-','The widget in the first Home card.','missing','home.widget.1','choice',['Music', 'Focus', 'Weather', 'Calendar', 'Clock', 'World clock', 'Month', 'Agenda', 'Countdown', 'Note', 'Battery', 'Agents'],'Music','live','Click a card in Customize Home, or pick here. Defaults are today\'s Music, Focus, Weather and Calendar.')
o(S,'Home','Home slot 2','menu','-','The widget in the second Home card.','missing','home.widget.2','choice',['Music', 'Focus', 'Weather', 'Calendar', 'Clock', 'World clock', 'Month', 'Agenda', 'Countdown', 'Note', 'Battery', 'Agents'],'Focus','live','Click a card in Customize Home, or pick here. Defaults are today\'s Music, Focus, Weather and Calendar.')
o(S,'Home','Home slot 3','menu','-','The widget in the third Home card.','missing','home.widget.3','choice',['Music', 'Focus', 'Weather', 'Calendar', 'Clock', 'World clock', 'Month', 'Agenda', 'Countdown', 'Note', 'Battery', 'Agents'],'Weather','live','Click a card in Customize Home, or pick here. Defaults are today\'s Music, Focus, Weather and Calendar.')
o(S,'Home','Home slot 4','menu','-','The widget in the fourth Home card.','missing','home.widget.4','choice',['Music', 'Focus', 'Weather', 'Calendar', 'Clock', 'World clock', 'Month', 'Agenda', 'Countdown', 'Note', 'Battery', 'Agents'],'Calendar','live','Click a card in Customize Home, or pick here. Defaults are today\'s Music, Focus, Weather and Calendar.')
o(S,'Home','Clock style','menu','-','Analog, digital, elastic or blue halo.','missing','home.variant.clock','choice',['Analog','Digital','Elastic','Blue halo'],'Analog','live','Home Clock widget.')
o(S,'Home','Music style','menu','-','Art, disc, cassette, wave or synced lyrics.','missing','home.variant.music','choice',['Art','Disc','Cassette','Wave','Lyrics'],'Art','live','Home Music widget.')
o(S,'Home','Weather style','menu','-','Summary, hourly curve, days, feels like or wind.','missing','home.variant.weather','choice',['Summary','Hourly curve','Days','Feels like','Wind'],'Summary','live','Home Weather widget.')
o(S,'Home','Calendar style','menu','-','Next event, month, week or agenda.','missing','home.variant.calendar','choice',['Next event','Month','Week','Agenda'],'Next event','live','Home Calendar widget.')
o(S,'Home','Home backdrop','picture cards','-','A quiet drawing behind the Home cards. Moves only while Home is open, and holds still with Reduce Motion.','missing','home.backdrop','choice',['None', 'Aurora', 'Fluted glass', 'Halftone', 'Ripple', 'Marble', 'Watercolor', 'Terrazzo', 'Sunset', 'Caustics', 'Cosmos', 'Low-poly', 'Matcha'],'None','live','Twelve procedural backdrops drawn in SwiftUI.')
o(S,'Home','World clock cities','text','-','Time zone names, separated by commas.','missing','home.worldClock.zones','text',[],'Europe/London, America/New_York, Asia/Tokyo','live','Home World clock widget.')
o(S,'Home','Countdown title','text','-','What the Countdown widget counts down to.','missing','home.countdown.title','text',[],'','live','Home Countdown widget.')
o(S,'Home','Countdown date','text','-','A day as 2026-12-25.','missing','home.countdown.date','text',[],'','live','Home Countdown widget.')
o(S,'Agent cards','Running card (Wave, Essentials)','segmented','Wave','Layout of the running-agent preview.','missing','appearance.runningCard','choice',['Wave','Essentials'],'Wave','live','Wave shows activity bars; Essentials keeps the compact status row.')
o(S,'Agents','Agent status icon (Glyphs, Lumi, Lumi Pixel, Creatures)','picture cards','Glyphs','Symbol or a character for each agent state.','partial','avatar.alwaysInNotch','toggle',[],'true','custom','ZEUS answer: the Mini ZEUS mascot (13 states) on General.')
o(S,'Notch behavior','Hide the notch automatically','toggle','on','Closes when the pointer leaves.','partial','notch.autoHide','toggle',[],'true','live','Off: it stays open until the shortcut or a click elsewhere.')
o(S,'Notch behavior','Delay before closing','menu','Short','How long it waits after the pointer leaves.','missing','notch.closeDelay','choice',['Instantly','0.5 s','1 s','2 s'],'0.5 s','live','the reference app closes about 0.53 s after the pointer leaves (private reference notes).')
o(S,'Notch behavior','Hover delay','menu','On hover','How quickly hovering opens it.','partial','notch.openDelay','choice',['Fast','Normal','Relaxed'],'Normal','live','0.1 s, 0.25 s or 0.6 s.')
o(S,'Notch behavior','Open the notch on','menu','-','Hover opens it after the delay. Click opens it only when you click the notch.','missing','notch.openTrigger','choice',['Hover','Click'],'Hover','live','S1. Click opens the panel from the closed notch or a peek, from the hardware notch, or on a display without one from the pill grown 12 pt each side, or from the rectangle of the drawn shape; hover never opens it.')
o(S,'Displays without a notch','Shape (Pill, Notch)','segmented','Pill','The closed notch on a display without one: the slim pill, or a notch shape you size yourself.','missing','notch.shapeWithoutNotch','choice',['Pill','Notch'],'Pill','live','D3. One shape for every such display. Notch makes the closed window take clicks over its own shape, so an import can never select it.')
o(S,'Displays without a notch','Width','slider','185 pt','Width of the drawn notch, shown while calibrating.','missing','notch.drawnWidth','slider',[140,280,5],'185','live','D3. Points, 140 to 280 in steps of 5. Never wider than a quarter of the display.')
o(S,'Displays without a notch','Height','slider','32 pt','Height of the drawn notch, shown while calibrating.','missing','notch.drawnHeight','slider',[30,44,1],'32','live','D3. Points, 30 to 44 in steps of 1. Never under 30 because the closed wings are laid out for that bar.')
o(S,'Displays without a notch','Position','slider','Centre','Where the drawn notch sits sideways, shown while calibrating.','missing','notch.drawnOffset','slider',[-400,400,5],'0','live','D4. Points, minus 400 to 400 in steps of 5; below 0 is left. The drawn shape only: the hardware notch and the pill stay centred. Never further than the open panel leaves room for on the display.')
o(S,'Notch behavior','Show Zeus next to cursor','toggle','off','When summoned, Zeus anchors beside the mouse pointer instead of the notch.','missing','presence.nearCursor','toggle',[],'true','live','P0 item I. Offset 18 pt right and down from the pointer, clamped and flipped at screen edges, multi-display aware, 60 fps with a light spring; off keeps the notch/top-bar placement. Also in the menu bar menu and `zeus debug presence`.')
o(S,'Halo','Halo style','menu','Classic halo','The closed-notch glow while an agent works or needs you. One setting: the notch, Settings and the welcome guide all read it.','partial','halo.style','choice',['classic', 'pixelated', 'rayons', 'prisme', 'nimbus', 'lumiere', 'volumetric', 'bioluminescent', 'aurora', 'storm', 'off'],'classic','custom','Stable ids; titles come from ZeusCore.HaloStyle. Replaces the old topBar.halo key (migrated at launch).')
o(S,'Halo','Halo entrance','menu','Sweep','Animation as the halo lights up.','partial','halo.entrance','choice',['sweep', 'trace', 'blast', 'whiteFlash', 'hueSlide', 'hybrid', 'deflagration', 'shockwave', 'supernova', 'strobe', 'bigBang', 'ondulation', 'shimmer'],'sweep','custom','Stable ids; titles come from ZeusCore.HaloEntrance. Each has its own choreography.')
o(S,'Halo','Entrance intensity','slider','100 %','Strength of the entrance.','missing','halo.intensity','slider',[50,150,10],'100','live','Controls the halo entrance effects and live preview.')
o(S,'Halo','Entrance speed','slider','100 %','Speed of the entrance.','missing','halo.speed','slider',[50,200,10],'100','live','Scales the closed-notch entrance duration from 50 to 200 %.')
o(S,'Halo','Match the halo colour to the wallpaper','toggle','on','Blends with white on light wallpapers.','partial','halo.wallpaper','toggle',[],'true','live','Samples the wallpaper under the notch and blends the halo toward white as it gets lighter.')
o(S,'Halo','Halo arm width (Narrow, Medium, Wide, Extra wide)','segmented','Medium','76, 130, 220 or 440 pt each side.','missing','halo.armWidth','choice',['Narrow','Medium','Wide','Extra wide'],'Medium','live','Controls the closed-notch halo reach and live preview.')
o(S,'Halo','Light thickness','slider','100 %','100 to 200 %.','missing','halo.thickness','slider',[100,200,10],'100','live','Controls the closed-notch halo and live preview.')
o(S,'Halo','Island background (Black, Transparent)','segmented','-','Black keeps the closed island pitch black with its outline and glow. Transparent draws only the mascot and the wing text: no body, outline or glow, and the hardware notch stays black by itself. The open panel is always black.','missing','notch.background','choice',['Black','Transparent'],'Black','live','Zeus addition. Closed island only.')
o(S,'Halo','Light wave to the screen edges','toggle','on','A wave of light crosses the screen on agent events.','partial','halo.edgeWave','toggle',[],'true','live','A click-through overlay on every Space, left out of captures; fronts run round the screen edge.')
o(S,'Everyday lights','Light wave while music plays','toggle','on','Artwork-tinted wave on the closed notch.','has','topBar.musicWings','toggle',[],'true','custom','')
o(S,'Everyday lights','Progress outline on the music preview','toggle','on','Outline empties as the track plays.','missing','lights.musicProgress','toggle',[],'true','live','Tracks media progress around the music wings.')
o(S,'Everyday lights','Light lyrics word by word','toggle','on','Each word lights as it is sung. Word timing is estimated from the line timing.','missing','lyrics.wordByWord','toggle',[],'true','live','Zeus addition. Estimated word timing in the lyric views. Off lights the whole line at once.')
o(S,'Everyday lights','React to real sound (live spectrum)','toggle','off','The music light follows the sound your Mac is playing.','missing','lights.liveSpectrum','toggle',[],'false','live','CoreAudio process tap of system output, listen only. Asks for System Audio Recording once, when this is turned on or the Waves tab opens. Runs only while music plays.')
o(S,'Everyday lights','Waves style (Bars, Wave, Mirror)','segmented','Bars','How the Waves tab draws the spectrum.','missing','waves.style','choice',['Bars','Wave','Mirror'],'Bars','live','Zeus addition. The Waves tab is off by default; add it in Settings > Appearance > Top bar tabs.')
o(S,'Everyday lights','Waves sensitivity','slider','100 %','How strongly the bars react to quiet sound.','missing','waves.sensitivity','slider',[50,200,10],'100','live','Zeus addition. A gain on the live band levels.')
o(S,'Everyday lights','Light sweep on copy','toggle','on','Confirms a copy was caught.','partial','lights.copy','toggle',[],'true','live','Gates the copy cue.')
o(S,'Everyday lights','Intake light when files land','toggle','on','Glow when files land on the shelf.','partial','lights.shelf','toggle',[],'true','live','Gates the shelf cue.')
o(S,'Everyday lights','Case-key lights (Caps Lock and Shift)','toggle','on','Caps Lock flashes the outline.','partial','lights.capsLock','toggle',[],'true','live','Caps Lock flash and the Shift-held-alone crest, both live (Shift needs Accessibility access).')
o(S,'Everyday lights','Shortcut peeks (cut, undo, save, print...)','toggle','on','Shows cards for command shortcuts. Requires Accessibility access.','missing','lights.shortcutPeeks','toggle',[],'false','live','Key monitoring waits until Accessibility access is granted in Settings > Permissions.')
o(S,'Everyday lights','Green gauge when plugged in','toggle','on','Charge level outline on power changes.','partial','lights.battery','toggle',[],'true','live','Gates charging and low-battery cues.')
o(S,'Everyday lights','Volume HUD in the notch','toggle','off','Level glow and wings when output volume changes.','live','lights.hud.volume','toggle',[],'false','live','CoreAudio listener; no permission needed.')
o(S,'Everyday lights','Brightness HUD in the notch','toggle','on','Level glow when built-in brightness changes.','live','lights.hud.brightness','toggle',[],'true','live','DisplayServices polling; keys accelerate when Accessibility is on.')
o(S,'Everyday lights','Keyboard backlight HUD','toggle','on','Level glow when keyboard illumination changes.','live','lights.hud.keyboard','toggle',[],'true','live','Skipped on Macs without a backlight.')
o(S,'Everyday lights','Mute pulse in the notch','toggle','on','Dim slash pulse when output is muted.','live','lights.hud.mute','toggle',[],'true','live','')
o(S,'Everyday lights','Replace macOS volume and brightness HUD','toggle','off','Needs Accessibility in Settings > Permissions. Without it, both HUDs can show.','live','lights.hud.replaceSystem','toggle',[],'false','live','CGEventTap consumes media keys when trusted.')
o(S,'Everyday lights','Screen-edge glow on volume, brightness and keyboard-backlight HUDs','toggle','on','A glow runs around every screen edge and joins the notch, filled to the level.','missing','lights.hud.screenEdge','toggle',[],'true','live','P0 item G. Click-through overlay above the menu bar on every display; fades in 120 ms, holds, fades out after about 1.2 s idle; respects Reduce Motion and Reduce Transparency.')
o(S,'Everyday lights','Ignore mic conflicts (debug)','toggle','-','For QA environments where Core Audio keeps reporting a stale recorder.','has','wake.ignoreMicConflicts','toggle',[],'false','stub','Item 6 (Hey Zeus). Never shown. Read only in DEBUG builds (WakeWordController); release builds always keep the call guard.')
o(S,'Everyday lights','Incoming rain alert','toggle','on','"Rain in X min" pill before a shower.','partial','lights.rain','toggle',[],'true','live','Uses hourly forecast timing; suppresses repeat alerts for three hours after a shower starts.')
o(S,'Everyday lights','Timer light gauge','toggle','on','Outline counts down a focus session.','partial','lights.timer','toggle',[],'true','live','Gates the closed focus wings.')
o(S,'Everyday lights','Purple glow while the mic listens','toggle','on','Glows with your voice during a spoken answer.','partial','lights.micGlow','toggle',[],'true','live','Gates the mic-listening glow while Zeus speaks.')
o(S,'Everyday lights','Glow when a reminder is added','toggle','on','Blue crests after you add a reminder.','missing','lights.reminderGlow','toggle',[],'true','live','Fires when ZEUS saves a reminder.')
o(S,'Everyday lights','Glow when an event is added','toggle','on','Cyan ribbon after you add an event.','partial','lights.eventGlow','toggle',[],'true','live','Fires when ZEUS adds an event: the Calendar page quick-add, or "add lunch with Ana tomorrow at 1 pm".')
o(S,'Everyday lights','Glow when AirDrop arrives','toggle','off','Blue intake glow and drops the file on the shelf.','missing','lights.airDrop','toggle',[],'false','live','Gated by Downloads folder access.')
o(S,'Everyday lights','Glow when a Fling arrives','toggle','-','Glow and a short cue when files arrive from another Mac with Fling.','missing','lights.fling','toggle',[],'true','live','Zeus addition. Gates the Fling arrival cue and glow. Also on the Shelf page.')
o(S,'Everyday lights','Screenshot cue','toggle','off','Camera cue and shelf drop for new screenshots.','missing','lights.screenshot','toggle',[],'false','live','Gated by Desktop folder access.')
o(S,'Music','Show music from','menu','-','Any player shows what started playing last.','missing','music.follow','choice',['Any player','Music','Spotify'],'Any player','live','A1. Any player shows the source that started playing last. Music or Spotify shows only that player, or nothing; commands go to it too. An unknown stored value counts as Any player.')
o(S,'Screen','Round the bottom screen corners','toggle','off','Rounds the two bottom corners of a notched display to match the top. Click-through.','missing','screen.roundBottomCorners','toggle',[],'false','live','Zeus addition. Two small black click-through windows per notched display, on every Space, left out of captures; rebuilt when the screen changes.')
o(S,'Screen','Corner size','segmented','Medium','How large the rounded corners are.','missing','screen.cornerRadius','choice',['Small','Medium','Large'],'Medium','live','Zeus addition. Small is 8 pt, Medium 12 pt, Large 18 pt.')

S='notifications'
o(S,'Agent notifications','Permission requests','toggle','on','Alert when an agent asks.','has','notify.approvals','toggle',[],'true','custom','')
o(S,'Agent notifications','Finished tasks','toggle','on','Alert when an agent finishes.','has','notify.agentDone','toggle',[],'true','custom','')
o(S,'Agent notifications','Errors and stuck agents','toggle','on','Alert when an agent fails or stalls.','missing','notify.errors','toggle',[],'true','live','Failed (Claude Code StopFailure, Codex error) and stalled agents get a red or amber halo and card; with this on they also send a macOS notification (when macOS allows ZEUS notifications) and a notch cue.')
o(S,'Agent notifications','Call an agent stalled after','menu','5 min','A working agent with no events for this long turns amber.','missing','notify.stallMinutes','choice',['2 min','5 min','10 min','15 min'],'5 min','live','Checked every 20 seconds.')
o(S,'System alerts','Show system notifications (app alerts in macOS)','toggle','on','ZEUS sends focused macOS banners while the notch is closed.','missing','notify.system','toggle',[],'false','live','Permission is requested only when you turn this on.')
o(S,'Other apps','Show notifications from other apps in the notch','toggle','off','Reads the local Notification Center store (Full Disk Access).','missing','notify.mirror','toggle',[],'false','custom','Open question Q4, labelled Coming.')
o(S,'Other apps','Replace system banners','toggle','off','Dismisses the macOS banner once shown in the notch.','missing','notify.replaceBanners','toggle',[],'false','live','Experimental auto-dismiss with Accessibility, gated per app.')
o(S,'Other apps','Auto-dismiss apps','text','','Apps whose system banners are auto-dismissed.','missing','notify.dismissApps','text',[],'','live','Bundle ids, comma separated.')
o(S,'Other apps','Muted apps (Unmute)','list','empty','Apps whose notifications are hidden.','missing','notify.mutedApps','text',[],'','custom','Bundle ids, comma separated; the Settings card lists apps seen in Notification Center with Mute and Unmute.')
o(S,'Other apps','Peek new notifications under the notch','toggle','on','A slim line for about four seconds; click opens the app.','missing','notify.peek','toggle',[],'true','live','Needs the mirror above.')
o(S,'Other apps','Show details in the peek','toggle','on','Off shows only the app name. Meeting mode hides details regardless.','missing','notify.peekDetails','toggle',[],'true','live','')

S='sounds'
o(S,'Sound feedback','Sound feedback','toggle','on','Master switch for every cue.','has','sound.on','toggle',[],'true','custom','')
o(S,'Sound categories','Run start sound (style + preview)','menu + play','Classic','When an agent starts.','missing','sound.startStyle','choice',['Off','Classic','Spaceship Futuristic','Mystery Game','Tap'],'Classic','live','Zeus synthesized sounds (tools/sounds/make_sounds.py).')
o(S,'Sound categories','Requests sound (style + preview)','menu + play','Classic','When an agent needs you.','partial','sound.approvalStyle','choice',['Off','Classic','Notebook','Game Alert','Weard Permission','Weard 2 Permission','Short Warning'],'Classic','live','')
o(S,'Sound categories','Your answer sound (style + preview)','menu + play','Futuristic 1','When you approve or deny.','missing','sound.answerStyle','choice',['Off','Futuristic 1','Futuristic 2'],'Futuristic 1','live','')
o(S,'Sound categories','Completion chime (style + preview)','menu + play','Success','When a task completes.','partial','sound.doneStyle','choice',['Off','Success','Gentle','Spark'],'Success','live','')
o(S,'Sound categories','Dictation sounds','toggle','on','Cue when recording starts and ends.','has','dictation.sounds','toggle',[],'true','custom','')
o(S,'Sound categories','Timer alarms','toggle','on','Sound when a focus round ends.','missing','sound.timer','toggle',[],'true','live','')
o(S,'Sound categories','Chime when an agent starts working','toggle','off','Off by default; busy sessions start often.','missing','sound.agentStart','toggle',[],'false','live','Plays the Run start sound when a session begins working. Completion chimes only play after 20 seconds of work, and agent chimes are limited to one every 3 seconds.')
o(S,'Sound categories','Ambient loop while an agent works','toggle','off','A quiet looping sound under a running agent.','missing','sound.runningLoop','toggle',[],'false','live','Zeus addition. Plays the bundled running loop at half volume while any agent is working; fades out when none is.')
o(S,'Sound categories','Failure sound','toggle','on','A short sound when an agent turn fails.','missing','sound.failure','toggle',[],'true','live','Plays the Failure sound when a session turns red (rate limit, auth or API error).')
o(S,'Lock and wake','Lock and wake chimes','toggle','on','A short chime when the Mac locks or sleeps, and another when it wakes.','missing','chime.lockWake','toggle',[],'true','live','Zeus addition. On by default. One original chime per lock or wake. A file you choose is read from disk and is not copied into the app.')
o(S,'Lock and wake','Chime volume','slider','-','How loud the lock and wake chimes are. The Mac output volume still applies.','missing','chime.lockWake.volume','slider',[0,100,5],'70','live','Zeus addition. 0 to 100. The system output volume is left as it is.')
o(S,'Lock and wake','Lock chime file','file','-','A sound file on this Mac for lock or sleep. Empty uses the built-in chime.','missing','chime.lockWake.closePath','text',[],'','custom','Zeus addition. Chosen with Choose sound. The file is not copied into the app. An import never sets this path, and an export leaves it out.')
o(S,'Lock and wake','Wake chime file','file','-','A sound file on this Mac for wake or unlock. Empty uses the built-in chime.','missing','chime.lockWake.openPath','text',[],'','custom','Zeus addition. Chosen with Choose sound. The file is not copied into the app. An import never sets this path, and an export leaves it out.')
o(S,'Per-app sound','Shape sound per app','toggle','off','Taps only the apps you shape, with System Audio Recording. Off removes every tap.','missing','audio.equaliser','toggle',[],'false','custom','Zeus addition. Off by default. Only this switch can raise the System Audio Recording prompt.')

S='voice'
o(S,'Voice answer','Listen for approval keywords','toggle','off','Say a keyword to answer a permission card. The microphone opens only while a card is waiting. Off until you turn it on.','partial','voice.answers','toggle',[],'false','live','Opt-in: it opens the microphone. ZEUS also answers out loud (Answers card).')
o(S,'Voice answer','Speak replies','toggle','-','Zeus reads answers aloud with the Ultron voice.','missing','voice.speakReplies','toggle',[],'true','live','')
o(S,'Your keywords','Approve keywords','text','ok, yes','Comma separated; the last word counts.','missing','voice.approveWords','text',[],'ok, yes, approve, allow','live','')
o(S,'Your keywords','Deny keywords','text','no','Comma separated.','missing','voice.denyWords','text',[],'no, deny, stop','live','')
o(S,'Your keywords','Open the app keywords','text','open','Comma separated.','missing','voice.openWords','text',[],'open, show me','live','')
o(S,'Your keywords','Reset the default words','button','-','Restores the keywords.','missing','voice.resetWords','action',[],'','live','')

S='dictation'
o(S,'Local dictation','Enable local dictation','toggle','off','Dictate into any text field.','has','dictation.enabled','toggle',[],'true','custom','')
o(S,'Local dictation','On-device model (download, repair, status)','status + button','Not installed','630 MB model for private transcription.','partial','dictation.model','status',[],'','live','ZEUS uses Apple on-device speech: no download.')
o(S,'Your shortcut','Dictation shortcut (Fn, modifier, pair)','recorder','Fn','Key to hold or press.','has','dictation.key','choice',[],'','custom','')
o(S,'Your shortcut','Shortcut behavior (Hold to speak, Press to start and stop)','segmented','Hold to speak','How the key works.','partial','dictation.behavior','choice',['Hold to speak','Press to start and stop'],'Hold to speak','live','Press toggles recording when dictation has a dedicated key; the shared talk key keeps hold/double-tap behavior.')
o(S,'Language and feedback','Dictation language (Automatic + list)','menu','Automatic','Language to transcribe.','partial','dictation.language','choice',['Automatic','English (US)','English (UK)','Portuguese (Brazil)','French','Spanish','German','Persian'],'Automatic','live','Selected locale is passed to Apple Speech and Whisper; Parakeet uses a script hint where supported.')
o(S,'Language and feedback','Play dictation sounds','toggle','on','Start and stop cues.','has','dictation.sounds','toggle',[],'true','custom','Same switch as Sounds.')
o(S,'History','Dictation history (search, clear)','list','on','Saved only on this Mac.','has','dictation.keepDays','status',[],'','custom','')
o(S,'History','Copy last dictation','button','-','Copies the last result.','missing','dictation.copyLast','action',[],'','live','')
o(S,'History','Third-party licenses','button','-','Model licences.','missing','dictation.licenses','action',[],'','live','Apple speech: no third-party model. Opens About.')

S='shortcuts'
o(S,'Global shortcut','Open the agent picker (Control Option Space)','toggle','on','Arrows pick a session, Return opens, Esc closes.','partial','shortcut.openNotch','choice',[],'','custom','ZEUS: a preset menu for opening the notch.')
o('shortcuts','Global shortcut','Open the chat window','menu','-','Opens the chat window from any app.','missing','chat.hotkey','choice',['Off','Control-Option-Space','Option-Space','Option-Shift-Space','Command-Shift-Space','Control-Option-C'],'Control-Option-C','custom','Carbon hot key; an explicit choice is kept.')
o(S,'Answer from the keyboard','Answer permissions from the keyboard (Control Option Y, N, O)','toggle','on','Approve, deny or open, live only while a request waits.','missing','shortcut.answerKeys','toggle',[],'true','live','Registered only while a card is waiting.')

S='integrations'
o(S,'Available apps','Offer Claude Code for new chats','toggle','on','Shows it in New chat.','missing','integrations.offerClaude','toggle',[],'true','live','Chat > New chat lists Claude Code only when on.')
o(S,'Available apps','Offer Codex for new chats','toggle','on','Shows it in New chat.','missing','integrations.offerCodex','toggle',[],'true','live','Chat > New chat lists Codex only when on.')
o(S,'Connections','Claude Code connection (connect, repair, check again)','status + buttons','auto','Hooks for activity and approvals.','has','integrations.claude','status',[],'','custom','')
o(S,'Connections','Codex connection (connect, validate, repair)','status + buttons','-','Activity follows local logs; the hook adds immediate approvals.','missing','integrations.codex','status',[],'','live','Hook installation is managed under General > Other agents.')
o(S,'Connections','Antigravity (event-driven plugin)','status','auto','Native plugin, no polling.','missing','integrations.antigravity','status',[],'','live','Detects the app. TODO: plugin.')

S='permissions'
o(S,'Access status','Accessibility','status + button','-','Shortcuts, keys and agent actions.','has','perm.accessibility','status',[],'','custom','')
o(S,'Access status','Location','status + button','-','Local weather and rain alerts.','missing','perm.location','status',[],'','live','ZEUS uses a typed city, so this stays optional.')
o(S,'Access status','Calendar','status + button','-','Events and video calls.','partial','perm.calendar','status',[],'','live','')
o(S,'Access status','Reminders','status + button','-','Read, create and complete tasks.','partial','perm.reminders','status',[],'','live','')
o(S,'Access status','Notifications (app alerts)','status + button','-','Agent banners.','missing','perm.notifications','status',[],'','live','')
o(S,'Access status','Full Disk Access','status + button','-','Notifications from other apps.','missing','perm.fullDisk','status',[],'','live','Only needed for the mirror (Q4).')
o(S,'Access status','Mic and speech recognition','status + button','-','Voice answers and interview.','has','perm.mic','status',[],'','custom','')
o(S,'Access status','Screen and system audio','status + button','-','Interview transcription.','has','perm.screen','status',[],'','custom','')
o(S,'Access status','Media control (automation per app)','status','asked when needed','Music, Spotify and browsers ask on first use.','missing','perm.automation','status',[],'','live','')
o(S,'Trusted chats','Trusted chats (stop trusting, clear all)','list + buttons','none','Chats auto-approved except sensitive commands, cleared on quit.','missing','perm.trustedChats','status',[],'','custom','Allow this whole chat on an approval card; high-risk commands still ask. Memory only.')

S='privacy'
o(S,'Notification details','Show project and command details','toggle','on','Off hides commands and project names outside the notch.','missing','privacy.details','toggle',[],'true','live','Off, or Meeting mode active: approval cards hide the command.')
o(S,'Usage data','Help improve (anonymous usage counts)','toggle','on','Daily anonymous counts.','has','privacy.analytics','status',[],'','live','ZEUS sends nothing; shown as a fact, not a switch.')
o(S,'Music metadata','Synced lyrics (LRCLIB)','toggle','off','Sends title and artist to lrclib.net.','missing','privacy.lyrics','toggle',[],'false','live','Fetches time-synced lyrics from lrclib.net (title, artist, album, duration; no key), cached on disk. Lyrics button on the Music page and a Lyrics Home music style. Off by default as it sends data.')
o(S,'Music metadata','Show media playing in Chrome','toggle','off','Reads title, artist and position from Chrome tabs through the Zeus extension.','missing','music.browserMedia','toggle',[],'false','live','A3. Chrome tab media through the Zeus extension and bridge, shown like any source. Off by default and never turned on by an import. Covers load from the page\'s own image link and are not saved; calls, private windows and pages written to disk are never read.')
o(S,'Music metadata','Chrome extension needs a reload','status','-','Press Reload on the Zeus card in Chrome\'s extensions page.','missing','music.browserMediaStatus','status',[],'','custom','A3. Present only while Chrome runs with a Zeus extension older than 0.5.0. Its button opens chrome://extensions in the running Chrome, never starts it.')
o(S,'Face presence','Face presence','toggle','-','Locks the Mac when no enrolled face has been seen for the time you pick. Off until you turn it on.','missing','face.presence','toggle',[],'false','live','Zeus addition (docs/FACE-PRESENCE-PLAN.md). The camera opens only after the switch is on, and stops on lock, sleep and switch off. Zeus never unlocks the Mac, never types a login password and keeps no image. An import never turns it on.')
o(S,'Face presence','Lock after absent for','menu','-','How long no enrolled face may be missing before the Mac locks.','missing','face.lockAfter','choice',['30 seconds','1 minute','2 minutes','5 minutes','10 minutes'],'2 minutes','live','Zeus addition. Counted from the last time an enrolled face was seen.')
o(S,'Face presence','Status','status','-','','missing','face.status','status',[],'','custom','Zeus addition. Hand-built row on the card: one word and a symbol, with the time left while away.')
o(S,'Access','Open Accessibility settings','button','-','Jumps to System Settings.','has','privacy.openAccessibility','action',[],'','live','')

S='interview'
o(S,'AI provider','Provider and model','menus','-','Which AI writes the suggestions.','missing','interview.provider','choice',['Claude (local CLI)','None'],'Claude (local CLI)','stub','Copilot is Q3. No keys stored by ZEUS.')
o(S,'AI provider','API key (save, delete, test the connection)','field + buttons','-','Key in the keychain.','missing','interview.key','status',[],'','stub','ZEUS needs no key: it uses the CLIs on this Mac.')
o(S,'Candidate context','Candidate context','text','empty','CV, role, strengths for tailored answers.','missing','interview.context','text',[],'','stub','Stored locally for Q3.')
o(S,'Candidate context','Offer a suggestion automatically','toggle','off','Suggests without asking.','missing','interview.autoSuggest','toggle',[],'false','stub','Q3.')
o(S,"Interviewer's voice",'Capture and transcribe system audio (Deepgram)','toggle + key','off','Cloud transcription of the other person.','missing','interview.systemAudio','toggle',[],'false','stub','Q3. Would be on-device in ZEUS.')
o(S,'Screen sharing','Hide from screen sharing','toggle','auto in meetings','Leaves shares and recordings.','has','interview.hide','toggle',[],'false','custom','')

S='iPhone'
o(S,'Pairing','Connect an iPhone (pairing code, new code, disconnect)','QR + buttons','-','End-to-end encrypted pairing.','missing','iphone.pair','status',[],'','custom','Stub with design note: needs the iPhone app (Q6).')
o(S,'While agents work','Keep the Mac from sleeping','toggle','off','Same as General.','missing','general.keepAwake','toggle',[],'false','custom','Shares the General switch.')
o(S,'Local connection','Restart the local connection','button','-','Restarts the relay.','missing','iphone.restart','action',[],'','stub','Q6.')

S='diagnostics'
o(S,'Status','Connection status (Connected, Offline)','status','-','Daemon reachable.','has','diag.socket','status',[],'','custom','')
o(S,'Status','Tracked agents','list','-','Agents that sent events.','missing','diag.agents','status',[],'','live','')
o(S,'Logs','Flight recorder: the last 2,000 app events','list','-','Voice steps, notch cues, agent events and errors, kept in memory with secrets removed.','missing','diag.logs','status',[],'','custom','Zeus addition. Filter by kind, copy the log.')
o(S,'Logs','Export diagnostics','button','-','A zip of the logs, a settings snapshot with secrets masked and the app version, saved to the Desktop or a chosen folder.','missing','diag.export','action',[],'','custom','Written by ZeusCore.DiagnosticsExporter (ditto).')
o(S,'Recovery','Restart the daemon','button','-','Running tasks stay in their apps.','missing','diag.restart','action',[],'','live','Restarts the agent socket.')

S='license'
o(S,'License','Activate a license, key, buy, trial status','field + buttons','trial','Paid licence.','missing','license','status',[],'','custom','Trial countdown, offline Ed25519 key check, Keychain, deactivate to move Macs. No payment provider; gating off (Entitlements).')

S='assistant'
o(S,'Visual explanation','Enable visual explanations','toggle','off','Explain and edit diagrams in Chat with optional on-device narration. No capture starts automatically.','missing','explanation.enabled','toggle',[],'false','live','Native opt-in Chat surface; requires an explicitly configured Any LLM endpoint. Physical-device acceptance remains pending.')
o(S,'Visual explanation','Spoken request shortcut','menu','Command-Shift-Space','Active only inside the visual explanation window. Hold the native Speak control for push-to-talk.','missing','explanation.shortcut','choice',['Command-Shift-Space','Command-Shift-V'],'Command-Shift-Space','live','No global keyboard monitoring or Accessibility permission is required for this shortcut.')
o(S,'Desktop pointing','Enable desktop pointing','toggle','on','Hold the pointing keys, ask about what is under your pointer, and Zeus rings it and answers aloud. Nothing is captured until you hold the keys.','missing','pointing.enabled','toggle',[],'true','live','On by default (owner decision, docs/FIRST-RUN-DEFAULTS.md). Needs your own Input Monitoring or Accessibility grant to see the keys, and Screen Recording to place marks. Zeus never prompts for these.')
o(S,'Desktop pointing','Pointing keys','menu','Control-Option','Control-Option is also the Talk to Zeus key: one hold is one Zeus turn that speaks in the Zeus voice and can point at the screen. Pick Right Option or Fn for a separate pointing turn that draws while held.','missing','pointing.shortcut','choice',['Control-Option','Right Option','Fn (Globe)'],'Control-Option','live','One hold, one turn (docs/VOICE-KEY.md). Control and Option is VoiceOver\'s modifier: while VoiceOver is on, Talk to Zeus moves to Option + Command and pointing on Control-Option pauses.')
o(S,'Desktop pointing','Draw while held','toggle','on','While you hold the pointing keys, your pointer leaves a trail on the screen and Zeus sees it. Clicks always reach your apps. Off: no trail is drawn; Zeus still follows the pointer.','missing','pointing.drawWhileHeld','toggle',[],'true','live','Owner decision 2026-11-10. Drawing needs no Screen Recording permission; the ink is a Zeus overlay that is removed when you let go.')
o(S,'Desktop pointing','Send a screenshot with each question','toggle','off','Off: Zeus asks the model using only what is under your pointer. On: the display under your pointer is sent to the provider you picked, once per question, and never saved.','missing','pointing.sendScreenshot','toggle',[],'false','live','Separate consent from the macOS Screen Recording permission.')
o(S,'Desktop pointing','Provider','menu','Auto','Auto uses the first provider with a saved key that responds, preferring the fastest it has measured this session.','missing','pointing.provider','choice',['Auto','Anthropic + ElevenLabs','OpenAI','Zeus setup'],'Auto','live','Keys come from the Keychain only. Latency numbers stay in memory.')
o(S,'Desktop pointing','Double-tap Control to type a question','toggle','off','Two quick taps on Control open a small box to type a question about what is under your pointer. Off by default.','missing','pointing.textEntry','toggle',[],'false','live','macOS Dictation can also use "Press Control key twice" (System Settings, Keyboard). If both are on, both fire. Turn one off.')
o(S,'Desktop pointing','Use Fn+Control for dictation','toggle','off','Sets the dictation key to Fn+Control. Turning it off puts your previous dictation key back.','missing','pointing.dictationFnControl','toggle',[],'false','live','Off by default. Fn (Globe) alone is used by macOS for emoji and Dictation; check System Settings, Keyboard.')
o(S,'Account','ChatGPT account, model, reasoning effort, speed','sign-in + menus','-','Assistant on your ChatGPT plan.','missing','assistant.provider','choice',['Claude CLI','OpenAI','Anthropic'],'Claude CLI','custom','Bring your own key (OpenAI, Anthropic, ElevenLabs) in the Keychain, model picker. ChatGPT sign-in is Coming: needs an OAuth backend.')
o(S,'Model','Model','menu','-','Selected chat model for the chosen provider.','missing','assistant.model','choice',[],'Claude Code default','custom','Provider-specific model picker on the Assistant settings page.')
o(S,'Behaviour','Double Command replies, Right Command hold to speak','toggles','-','Drafts a reply from the conversation.','partial','assistant.doubleCommand','toggle',[],'false','stub','Hold-to-speak is the ZEUS talk key. Reply drafting TODO with the chat on devon/claude.')


S='integrations'
o(S,'Beamer','Beamer: start when Zeus starts','toggle','-','Opens Beamer hidden in the menu bar when Zeus starts.','missing','beamer.autoStart','toggle',[],'false','live','Zeus addition. Beamer\'s own start-at-login switch is inside Beamer.')
o(S,'Beamer','Beamer: light the notch when control crosses','toggle','-','A Zeus cue when your keyboard and mouse move to another machine.','missing','beamer.cue','toggle',[],'true','live','Zeus addition. Reads Beamer\'s menu bar status (Accessibility).')

S='voice'
o(S,'Fast path','Fast path (instant commands)','toggle','-','Simple commands run the moment you finish speaking; off sends everything to the AI.','missing','fastPath.enabled','toggle',[],'true','live','Zeus addition. Jev is on the Engine page.')
o(S,'Hey Zeus','Listen for "Hey Zeus"','toggle','-','Say it, then your request. Off until you turn it on.','missing','voice.heyZeus','toggle',[],'false','custom','Zeus addition. Hand-built card on Voice. Stored under wake.enabled (default off).')
o(S,'Talk to Zeus','Talk shortcut','recorder','-','Hold Control + Option, or Control + Option + Space, to talk, let go to send. Point at something while you hold and Zeus sees what you mean.','missing','voice.talkKey','choice',[],'','custom','Zeus addition. Recorder on Shortcuts. Earlier auto-written defaults move to Control + Option once; a key you record is kept.')
o(S,'Talk to Zeus','Second talk key','recorder','-','Hold Right Option alone to talk, let go to send. Double-tap to keep listening. Turn it off or record another key.','missing','voice.secondTalkKey','choice',[],'Right Option','custom','Zeus addition. Recorder on Shortcuts. Stored under talk.secondShortcut only when you record or turn it off. The default gives way to a key you chose for pointing, dictation or Polyglot, and to Chat on Option-Space.')
o(S,'Talk to Zeus','Microphone','menu','-','What Zeus listens on when you talk. Automatic uses the system input, so a connected headset wins. This Mac\u2019s microphone keeps a Bluetooth headset from switching mode. Dictation has its own.','missing','talk.microphone','choice',['Automatic','This Mac\u2019s microphone'],'Automatic','custom','Zeus addition. Pop-up on Voice, next to the talk key. A specific input is stored as device:<uid> on this Mac and is not exported or imported.')
o(S,'Talk to Zeus','Let Zeus see my screen when I talk','toggle','on','On: each question goes to Claude with a screenshot of every display, so Zeus can see what you see. Off: Zeus answers without looking. Needs the macOS Screen Recording permission and your Claude login. The screenshot is never saved.','missing','talk.seeScreen','toggle',[],'true','live','Separate from drawing. Without the permission Zeus says so once per launch and never prompts mid-turn.')
o(S,'Talk to Zeus','Draw on the screen while Zeus answers','toggle','off','Off: nothing is drawn. On: Zeus can ring, arrow or label what it talks about as it says it, and the question carries one screenshot of the display under your pointer even if seeing your screen is off. Marks go a few seconds after the answer and the screenshot is never saved.','missing','talk.drawOnScreen','toggle',[],'false','live','Separate consent from the macOS Screen Recording permission. Needs your Claude login.')
o(S,'Voice','Personality (Ultron or Plain) and Design voice','menu','-','How Zeus sounds and what it calls itself.','missing','voice.personality','choice',['Ultron','Plain'],'Ultron','custom','Zeus addition. Voice page.')
o(S,'Dictation','Murmure speech engines','menu','-','Which speech recognition writes your words.','missing','dictation.engine','choice',[],'','custom','Zeus addition. Murmure page.')

S='keepAwake'
o(S,'Insomnia','Insomnia (lid-closed mode)','toggle','-','Keep agents working with the lid closed.','missing','insomnia.lidClosed','toggle',[],'false','custom','Zeus addition. Insomnia page.')

S='teleprompter'
o(S,'Teleprompter','Follow my presentation','toggle','-','Opens the prompter when a slideshow starts.','missing','prompter.followPresentation','toggle',[],'false','custom','Zeus addition. Features page; stored under the prompter key.')
o(S,'Teleprompter','Advance slides when I finish their notes','toggle','-','Voice-follow moves to the next slide.','missing','prompter.followAdvances','toggle',[],'false','custom','Zeus addition. Features page.')
o(S,'Teleprompter','Hide the prompter from screen sharing','toggle','-','You see it; shares do not.','missing','prompterWindow.private','toggle',[],'true','custom','Zeus addition. Features page.')

S='agents'
o(S,'Browser agent','Let Zeus work in Chrome','toggle','-','Web tasks, step by step, with a card you can stop.','missing','browserAgent.enabled','toggle',[],'true','live','Zeus addition.')
o(S,'Browser agent','Most steps per task','menu','-','Where a web task stops and tells you.','missing','browserAgent.maxSteps','choice',['10','15','25','40','60'],'25','live','Zeus addition.')
o(S,'Browser agent','Always ask before','text','-','Extra words that always show an approval card.','missing','browserAgent.alwaysAsk','text',[],'','live','Zeus addition. Added to the built-in list (buy, send, delete, post...).')
o(S,'Browser agent','Browser for the agent','menu','-','Your own Chrome through the ZEUS extension, or a separate browser (browser-use) with its own profile.','missing','browserAgent.backend','choice',['Your Chrome','Separate browser (browser-use)'],'Your Chrome','live','Zeus addition. The separate one needs the Set up button once; `zeus browse --separate` forces it for one task.')
o(S,'Browser agent','Allowed sites (separate browser)','text','-','Sites the separate browser may open, separated by commas. Empty means any site.','missing','browserAgent.allowedDomains','text',[],'','live','Zeus addition. Passed to browser-use as BROWSER_USE_ALLOWED_DOMAINS and checked before every open.')
o(S,'Scribe','When a meeting starts','menu','-','Off, ask first, or start notes on its own when a call or calendar meeting begins.','missing','scribe.autoStart','choice',['Off','Ask me','Start automatically'],'Ask me','live','Zeus addition. Settings > Features > Scribe, one segmented row. Choosing Start automatically is the opt-in: it stamps scribe.autoStart.optInAt and asks macOS for Microphone once if it never asked. Any other choice, a section reset or an import withdraws it, and an import never selects it. Automatic start also needs Microphone allowed and one earlier recording on this Mac; otherwise Zeus asks. The detector never prompts for permission.')
o(S,'Coding','Default coding agent','menu','-','Claude Code, Codex, Gemini or Cursor Agent.','missing','code.tool','choice',['Claude Code','Codex','Gemini','Cursor Agent'],'Claude Code','custom','Zeus addition. Stored under the code.tool key.')
o(S,'Coding','Terminal app','menu','-','Automatic, Ghostty, iTerm, Warp or Terminal.','missing','code.terminal','choice',['Automatic','Ghostty','iTerm','Warp','Terminal'],'Automatic','custom','Zeus addition. Stored under the code.terminal key.')
o(S,'Research','Research depth','menu','-','Quick or Deep when you do not say deep research.','missing','research.depth','choice',['Quick','Deep'],'Quick','live','Zeus addition.')
o(S,'Research','Save reports in','text','-','A folder for research reports.','missing','research.folder','text',[],'','live','Zeus addition. Empty keeps the second brain, else Documents/Zeus Research.')
o(S,'Models','Models Zeus uses (read-only)','status','-','Which model each engine uses, never above Haiku or Sonnet.','missing','models.caps','status',[],'','custom','Zeus addition. Read-only display of ModelCap.')
o(S,'Drive','When Zeus may drive your Mac','menu','-','How much Zeus may do on its own on your Mac.','missing','privacy.driveAutonomy','choice',['Always ask','Safe steps alone','Trusted'],'Safe steps alone','custom','Zeus addition. Privacy page; stored under drive.autonomy.')
o(S,'Drive','Move the system pointer','toggle','-','Drive mode may glide and click with CGEvent when Accessibility cannot.','missing','present.physicalPointer','toggle',[],'false','live','L5. Off by default. Key present.physicalPointer.')

S='tiling'
o(S,'Arrange','Arrange my windows from the keyboard','toggle','-','Snaps the windows on each screen into a tidy grid, and keys move focus, swap windows and flip a split. Off until you turn it on.','missing','tiling.enabled','toggle',[],'false','live','Zeus addition. Off by default, and a settings import never turns it on. It reads the frames of other apps\' windows and moves them with Accessibility; no window title or content is read or stored.')
o(S,'Arrange','Tiling keys','menu','-','The keys you hold with a letter or an arrow to move, swap and resize windows. Control-Option is also Talk to Zeus and pointing, and VoiceOver uses it, so Zeus asks you to pick another pair when they clash.','missing','tiling.keyBase','choice',['Control-Option','Option-Command','Control-Option-Command'],'Control-Option-Command','live','Zeus addition. An unknown stored choice reads as Control-Option-Command.')
o(S,'Layout','Gap between windows','slider','-','Space between two tiled windows, in points.','missing','tiling.innerGap','slider',[0,64,4],'8','live','Zeus addition. Whole points; the engine keeps it between 0 and 64.')
o(S,'Layout','Gap to the screen edge','slider','-','Space between the tiled windows and the edge of the screen, in points.','missing','tiling.outerGap','slider',[0,64,4],'8','live','Zeus addition. Whole points; the engine keeps it between 0 and 64.')
o(S,'Layout','Default split','slider','-','How much of a slot the window already there keeps when a new window joins it.','missing','tiling.splitRatio','slider',[30,70,5],'50','live','Zeus addition. A percentage; the engine keeps it between 15 and 85.')
o(S,'Focus','Ring the focused window','toggle','-','Draws a thin ring around the window the tiling keys act on.','missing','tiling.focusBorder','toggle',[],'true','live','Zeus addition. Applies while tiling is on.')
o(S,'Left out','Apps Zeus never tiles','text','-','Bundle ids, separated by commas. Their windows are left where they are.','missing','tiling.excludedApps','text',[],'','live','Zeus addition. Bundle ids, comma separated; case is kept.')

S='shelf'
o(S,'Fling','Send and receive with nearby Macs','toggle','-','Lets this Mac send files to other Macs running Zeus and receive files from them. Off until you turn it on. Turning it on makes macOS ask once for Local Network access.','missing','fling.enabled','toggle',[],'false','live','Zeus addition. Opt-in, and a settings import never turns it on. Nothing listens or advertises while it is off. Also the Turn on button on the Shelf.')
o(S,'Fling','Receive while the notch is closed','toggle','-','Keeps receiving from paired Macs when the notch is not open.','missing','fling.receiveInBackground','toggle',[],'true','live','Zeus addition. Applies once Fling is on.')
o(S,'Fling','Name shown to nearby Macs','text','-','Leave empty to use this Mac\'s name.','missing','fling.deviceName','text',[],'','live','Zeus addition. Shown to Macs that are not paired yet; a paired Mac keeps the name it had when you paired.')
o(S,'Fling','Who can see this Mac','segmented','-','Everyone nearby shows this Mac to nearby Macs running Zeus. Paired only shows it to Macs you already paired and closes the pairing door. Off hides it and stops receiving.','missing','fling.visibility','choice',['Everyone nearby','Paired only','Off'],'Everyone nearby','live','Zeus addition. Paired only advertises an id and nothing else.')
o(S,'Fling','Accept from paired Macs without asking','toggle','-','A paired Mac can send without a prompt each time. Turn off to be asked for every stack.','missing','fling.autoAcceptPaired','toggle',[],'true','live','Zeus addition. A Mac that is not paired is never accepted this way.')
o(S,'Fling','Where arrivals go','segmented','-','Downloads folder, the clipboard, or ask each time.','missing','fling.saveMode','choice',['Downloads/Fling','Clipboard','Ask each time'],'Downloads/Fling','live','Zeus addition. Without Downloads access, files go to a private inbox and the Shelf says so.')
o(S,'Fling','Show arrivals as floating papers','toggle','-','Each arrival floats on screen as a small paper you can drag out or close. Closing one never removes it from the Shelf.','missing','fling.papers','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Fling','Flick sensitivity','segmented','-','How fast a drag must be to count as a flick toward a nearby Mac.','missing','fling.flickSensitivity','choice',['Low','Normal','High'],'Normal','live','Zeus addition. 1800, 1200 or 800 points per second over the last 80 ms.')
o(S,'Fling','Open received links in the browser','toggle','-','A link from a paired Mac opens in your browser when it arrives. Only http and https links.','missing','fling.openLinks','toggle',[],'true','live','Zeus addition. A link from a Mac that is not paired is kept as a file and never opened.')
o(S,'Fling','Paired Macs','button','-','The Macs you paired. Remove one and it must pair again before it can send.','missing','fling.pairedMacs','action',[],'','custom','Zeus addition. Hand-built list on the Shelf page; Remove deletes the key from the Keychain.')

S='agents'
o(S,'Utilities','Auto-clear clipboard','toggle','-','Clears the system pasteboard after the chosen time if nothing newer was copied. Off until turned on.','missing','clipboard.autoClear','toggle',[],'false','live','Zeus addition. ChangeCount-safe auto-clear; off by default and never enabled by import.')
o(S,'Utilities','Clear clipboard after','menu','-','How long a copied item stays on the pasteboard while auto-clear is on.','missing','clipboard.autoClearMinutes','choice',['1 min','5 min','15 min','30 min','1 hour'],'5 min','live','Zeus addition. Applies only while clipboard.autoClear is on.')
o(S,'Utilities','Clean tracking parameters on paste','toggle','-','Strips utm and click-tracking query fields from http and https links when copying plain text.','missing','clipboard.cleanLinks','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Lower speaker volume when headphones unplug','toggle','-','Drops Mac speaker volume to your chosen ceiling when headphones disconnect.','missing','audio.headphoneQuiet','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Speaker ceiling after headphone unplug','menu','-','Maximum speaker volume applied when headphones disconnect while audio.headphoneQuiet is on.','missing','audio.headphoneQuietLevel','choice',['20%','30%','40%','50%'],'40%','live','Zeus addition.')
o(S,'Utilities','Block accidental Apple Music launches','toggle','-','Stops media keys and Bluetooth devices from auto-launching Apple Music when no player is running.','missing','music.blockAutoLaunch','toggle',[],'false','live','Zeus addition. Off by default; includes timed escape hatch.')
o(S,'Utilities','Only block Apple Music after a media key','toggle','-','Allows manual Finder or Dock launches of Apple Music while blocking launches triggered right after a media key.','missing','music.blockMediaKeyOnly','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Turn Bluetooth off during sleep','toggle','-','Powers Bluetooth off when sleeping and restores it on wake; stays on in clamshell mode with Bluetooth input.','missing','bluetooth.offDuringSleep','toggle',[],'false','live','Zeus addition. Off by default; clamshell HID guarded.')
o(S,'Utilities','Brightness keys follow pointer display','toggle','-','Steps hardware brightness on the display under the pointer using DisplayServices or DDC/CI.','missing','display.cursorKeys','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Fine half-step brightness','toggle','-','Uses 1/32 steps instead of 1/16 steps when adjusting pointer-display brightness.','missing','display.halfStepBrightness','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','XDR extra brightness headroom','toggle','-','Unlocks extra EDR brightness headroom on Liquid Retina XDR panels and automatically steps down under heat or sleep.','missing','display.xdrHeadroom','toggle',[],'false','live','Zeus addition. Off by default; thermal safety guarded.')
o(S,'Utilities','Fan control and temperature curves','toggle','-','Controls fan speed using manual RPM or a temperature curve via an opt-in helper; auto-restores macOS fan control on quit, sleep, or high temperature.','missing','fan.controlEnabled','toggle',[],'false','live','Zeus addition. Off by default; opt-in helper only.')
o(S,'Utilities','Fan control mode','menu','-','Whether fans follow macOS Auto, manual RPM, or a temperature curve.','missing','fan.mode','choice',['Auto (macOS)','Manual RPM','Temperature curve'],'Auto (macOS)','live','Zeus addition.')
o(S,'Utilities','Fan temperature curve preset','menu','-','Built-in temperature-to-RPM curve preset used in curve mode.','missing','fan.curvePreset','choice',['Silent','Balanced','Performance'],'Balanced','live','Zeus addition.')
o(S,'Utilities','Manual fan target RPM','menu','-','Target fan speed used in Manual RPM mode, clamped to hardware min/max.','missing','fan.manualRPM','choice',['1500','2200','3000','3800','4500','5500'],'3000','live','Zeus addition.')
o(S,'Utilities','Fan thermal safety limit','menu','-','Temperature at which Zeus immediately releases fans back to macOS automatic control.','missing','fan.safetyCutoffC','choice',['88°C','92°C','95°C','98°C'],'95°C','live','Zeus addition.')
o(S,'Utilities','Keep awake while selected apps run','toggle','-','Automatically prevents idle sleep while any listed app is running.','missing','keepAwake.onSelectedApps','toggle',[],'false','live','Zeus addition. Off by default; respects battery and thermal guards.')
o(S,'Utilities','Keep-awake trigger apps','text','-','Comma-separated app names or bundle IDs that hold the Mac awake while running.','missing','keepAwake.triggerApps','text',[],'','live','Zeus addition.')
o(S,'Utilities','Keep awake while on AC power','toggle','-','Automatically prevents idle sleep while connected to AC power.','missing','keepAwake.onACPower','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Keep awake while external display connected','toggle','-','Automatically prevents idle sleep while an external display is attached.','missing','keepAwake.onExternalDisplay','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Dock window previews','toggle','-','Shows a clickable window strip when hovering a running app on the Dock.','missing','dock.preview','toggle',[],'false','live','Zeus addition. Off by default; needs Accessibility.')
o(S,'Utilities','Dock icon click and scroll actions','toggle','-','Click active Dock icons to hide, minimize, or cycle windows; middle-click quits; scroll minimizes or raises.','missing','dock.clickActions','toggle',[],'false','live','Zeus addition. Off by default; needs Accessibility.')
o(S,'Utilities','Active Dock icon click action','menu','-','What clicking the frontmost app icon on the Dock does while Dock click actions are on.','missing','dock.clickMode','choice',['Hide','Minimize','Cycle windows'],'Hide','live','Zeus addition. Applies while dock.clickActions is on.')
o(S,'Utilities','App and window switcher HUD','toggle','-','Enables the searchable app and window switcher overlay with display filters and optional live previews.','missing','windows.appSwitcher','toggle',[],'false','live','Zeus addition. Off by default; uses live previews only when Screen Recording is already granted.')
o(S,'Utilities','Screen-edge drag to snap','toggle','-','Shows a snap preview when dragging a window to a screen edge or corner and snaps on release.','missing','windows.edgeSnap','toggle',[],'false','live','Zeus addition. Off by default; needs Accessibility.')
o(S,'Utilities','Modifier-drag window move and resize','toggle','-','Hold Control+Option to drag-move a window or Control+Option+Shift to drag-resize it.','missing','windows.modifierDrag','toggle',[],'false','live','Zeus addition. Off by default; needs Accessibility.')
o(S,'Utilities','Green button fills screen without new Space','toggle','-','Clicking a window green button fills the current display instead of creating a new Space. Option-click keeps native fullscreen.','missing','windows.greenButtonMaximize','toggle',[],'false','live','Zeus addition. Off by default; needs Accessibility.')
o(S,'Utilities','Fixed Space order','toggle','-','Stops macOS from rearranging Spaces by recent use and restores your previous setting when turned off.','missing','windows.fixedSpaceOrder','toggle',[],'false','live','Zeus addition. Off by default; saves and restores com.apple.dock mru-spaces.')
o(S,'Utilities','Focus follows mouse','toggle','-','Brings the window under the pointer forward after the chosen pause.','missing','windows.focusFollowsMouse','toggle',[],'false','live','Zeus addition. Off by default; needs Accessibility.')
o(S,'Utilities','Focus follows mouse pause','menu','-','How long the pointer rests on a window before raising it.','missing','windows.focusDelayMs','choice',['100 ms','200 ms','350 ms','500 ms'],'200 ms','live','Zeus addition. Applies while windows.focusFollowsMouse is on.')
o(S,'Utilities','Quit selected apps when last window closes','toggle','-','Quits the apps listed below once their last standard window closes.','missing','windows.quitOnClose','toggle',[],'false','live','Zeus addition. Off by default; never quits system apps or Zeus.')
o(S,'Utilities','Apps to quit on last window close','text','-','Comma-separated app names or bundle IDs that quit when their last window closes.','missing','windows.quitOnCloseApps','text',[],'','live','Zeus addition. Applies while windows.quitOnClose is on.')
o(S,'Utilities','Quit and close protection','toggle','-','Prevents accidental Cmd+Q or Cmd+W with a hold, double press, or extra modifier.','missing','windows.quitProtection','toggle',[],'false','live','Zeus addition. Off by default; needs Accessibility.')
o(S,'Utilities','Protect shortcuts','menu','-','Choose whether to guard Cmd+Q alone or both Cmd+Q and Cmd+W.','missing','windows.quitProtectionScope','choice',['Quit (Cmd+Q)','Quit and Close (Cmd+Q, Cmd+W)'],'Quit (Cmd+Q)','live','Zeus addition. Applies while windows.quitProtection is on.')
o(S,'Utilities','Quit protection method','menu','-','Require holding the shortcut, pressing twice, or adding Option.','missing','windows.quitProtectionMode','choice',['Hold','Double Press','Hold Option'],'Hold','live','Zeus addition. Applies while windows.quitProtection is on.')
o(S,'Utilities','Protected apps (blank for all)','text','-','Optional comma-separated app names or bundle IDs to guard; leave blank to guard all regular apps.','missing','windows.quitProtectionApps','text',[],'','live','Zeus addition. Applies while windows.quitProtection is on.')
o(S,'Utilities','Reverse external mouse scroll wheel','toggle','-','Flips notched external mouse vertical wheel direction while keeping trackpad gestures native.','missing','mouse.reverseWheel','toggle',[],'false','live','Zeus addition. Off by default; dedicated event tap thread.')
o(S,'Utilities','Reverse external mouse horizontal scroll','toggle','-','Flips external mouse horizontal scroll independently of the trackpad.','missing','mouse.reverseHorizontal','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Smooth external mouse wheel','toggle','-','Smooths notched external mouse wheel stepping while leaving trackpad native.','missing','mouse.smoothScroll','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Smooth scroll speed','menu','-','Scroll distance multiplier when smooth scrolling is on.','missing','mouse.smoothSpeed','choice',['0.5x','0.75x','1x','1.5x','2x'],'1x','live','Zeus addition. Applies while mouse.smoothScroll is on.')
o(S,'Utilities','Smooth scroll response','menu','-','How quickly smooth scroll settles after each wheel tick.','missing','mouse.smoothResponse','choice',['Soft','Balanced','Snappy'],'Balanced','live','Zeus addition. Applies while mouse.smoothScroll is on.')
o(S,'Utilities','Linear mouse scrolling','toggle','-','Scrolls a fixed number of lines per mouse wheel notch regardless of spin speed.','missing','mouse.linearScroll','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Lines per linear wheel notch','menu','-','Constant line step applied to each mouse wheel notch when linear scrolling is on.','missing','mouse.linearScrollLines','choice',['2 lines','3 lines','4 lines','5 lines','6 lines','8 lines'],'3 lines','live','Zeus addition. Applies while mouse.linearScroll is on.')
o(S,'Utilities','Scroll sideways while holding a key','menu','-','Turns vertical mouse wheel movement into horizontal scroll while holding the chosen modifier.','missing','mouse.sidewaysModifier','choice',['Off','Shift','Option','Control'],'Off','live','Zeus addition. Off by default.')
o(S,'Utilities','Linear mouse acceleration','toggle','-','Disables mouse pointer acceleration and restores your previous macOS setting when turned off.','missing','mouse.linearAccel','toggle',[],'false','live','Zeus addition. Off by default; persists saved value.')
o(S,'Utilities','Mouse side buttons for Back and Forward','toggle','-','Maps external mouse buttons 3 and 4 to Command+[ and Command+].','missing','mouse.sideButtons','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Custom mouse button shortcuts','toggle','-','Assigns custom actions to extra mouse buttons 3, 4, and 5.','missing','mouse.buttonShortcuts','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Mouse button 3 action','menu','-','Action triggered by extra mouse button 3.','missing','mouse.button3Action','choice',['Back','Forward','Mission Control','App Expose','Previous Space','Next Space','Command Bar','None'],'Back','live','Zeus addition.')
o(S,'Utilities','Mouse button 4 action','menu','-','Action triggered by extra mouse button 4.','missing','mouse.button4Action','choice',['Back','Forward','Mission Control','App Expose','Previous Space','Next Space','Command Bar','None'],'Forward','live','Zeus addition.')
o(S,'Utilities','Mouse button 5 action','menu','-','Action triggered by extra mouse button 5.','missing','mouse.button5Action','choice',['Back','Forward','Mission Control','App Expose','Previous Space','Next Space','Command Bar','None'],'Mission Control','live','Zeus addition.')
o(S,'Utilities','Mouse button-drag gestures for Spaces and Mission Control','toggle','-','Hold an extra mouse button and drag left or right to switch Spaces, up for Mission Control, down for App Expose.','missing','mouse.buttonDragGestures','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Three-finger trackpad press as middle click','toggle','-','Turns a quick three-finger trackpad tap into a middle click.','missing','mouse.threeFingerMiddleClick','toggle',[],'false','live','Zeus addition. Off by default; dynamic MultitouchSupport bridge.')
o(S,'Utilities','Debounce unintended mouse clicks','toggle','-','Drops accidental rapid clicks from worn mouse buttons without delaying normal clicks.','missing','mouse.debounce','toggle',[],'false','live','Zeus addition. Off by default; multi-button filter.')
o(S,'Utilities','Mouse debounce window','menu','-','Bounce window used to filter rapid duplicate mouse clicks.','missing','mouse.debounceMs','choice',['25 ms','45 ms','75 ms','100 ms'],'45 ms','live','Zeus addition.')
o(S,'Utilities','Apps to leave alone for mouse enhancements','text','-','Comma-separated app names or bundle IDs excluded from Zeus mouse enhancements.','missing','mouse.excludedApps','text',[],'','live','Zeus addition.')
o(S,'Utilities','Keyboard chatter debounce','toggle','-','Filters unintended repeated key presses from worn switches while keeping OS key repeat intact.','missing','keyboard.debounce','toggle',[],'false','live','Zeus addition. Off by default; needs Accessibility.')
o(S,'Utilities','Key debounce window','menu','-','Minimum interval before a physical repeat of the same key is accepted.','missing','keyboard.debounceMs','choice',['25 ms','40 ms','60 ms','80 ms'],'40 ms','live','Zeus addition.')
o(S,'Utilities','Super key (Hyper modifier and tap action)','toggle','-','Turns Caps Lock or a right-side modifier into Control+Option+Shift+Command on hold, with a separate tap action.','missing','keyboard.superKey','toggle',[],'false','live','Zeus addition. Off by default; needs Accessibility.')
o(S,'Utilities','Super key trigger','menu','-','Which physical key acts as the Super key.','missing','keyboard.superKeyTrigger','choice',['Caps Lock','Right Option','Right Command'],'Caps Lock','live','Zeus addition.')
o(S,'Utilities','Super key tap action','menu','-','Action triggered when tapping the Super key without another key.','missing','keyboard.superKeyTap','choice',['Escape','Command Bar','Quick Panel','None'],'Escape','live','Zeus addition.')
o(S,'Utilities','Super key app exclusions','text','-','Comma-separated app names or bundle IDs where Super key passes through untouched.','missing','keyboard.superKeyExcludedApps','text',[],'','live','Zeus addition.')
o(S,'Utilities','Auto-expand typed text snippets','toggle','-','Expands saved snippet triggers automatically as you type outside password fields.','missing','snippets.autoExpand','toggle',[],'false','live','Zeus addition. Off by default; AX secure-field guarded.')
o(S,'Utilities','Finder cut and paste','toggle','-','Rewrites Command+X and Command+V in Finder file lists into Move, leaving text fields untouched.','missing','finder.cutPaste','toggle',[],'false','live','Zeus addition. Off by default; AX text-field safe.')
o(S,'Utilities','Finder F2 rename','toggle','-','Pressing F2 on a selected item in Finder starts inline rename while leaving text fields untouched.','missing','finder.f2Rename','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Paste copied image as PNG in Finder','toggle','-','Pressing Command+V in Finder when an image is on the clipboard saves it as a timestamped PNG in the active folder.','missing','finder.pasteImageAsPNG','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Disk image (.dmg) install action on Shelf','toggle','-','Enables the explicit Install app from DMG action on Shelf disk images with rollback preservation.','missing','finder.dmgInstall','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Watch mounted disk images (.dmg) for install','toggle','-','Offers one-click install with rollback when a disk image containing an app is mounted; respects .zeus-no-install and asks before trashing untagged images outside Downloads.','missing','finder.dmgAutoWatch','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Clear clipboard on sleep','toggle','-','Clears the system pasteboard automatically when the Mac goes to sleep.','missing','clipboard.clearOnSleep','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Clear clipboard on screen lock','toggle','-','Clears the system pasteboard automatically when the screen locks.','missing','clipboard.clearOnLock','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Clean tracking URLs automatically on copy','toggle','-','Automatically strips ad and analytics tracking parameters and unwraps click-tracker redirects when copying an http or https link.','missing','clipboard.autoCleanURLs','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Persist text clipboard history locally','toggle','-','Saves non-concealed text and link clipboard entries locally on this Mac with owner-only file permissions.','missing','clipboard.persistHistory','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Near-cursor floating Drop Shelf','toggle','-','Enables the floating near-cursor drop tray for files, parked text, and clean links with Share menu support.','missing','shelf.nearCursorTray','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Quick Panel favorites palette','toggle','-','Enables the floating Quick Panel palette for instant 1-8 utility launches.','missing','quickPanel.enabled','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Radial menu profile','menu','-','Chooses the action set and nested submenus shown in the pointer-centered Radial menu.','missing','utilities.radialProfile','choice',['Essentials','Windowing','Capture & Media'],'Essentials','live','Zeus addition.')
o(S,'Utilities','Cleaning lock overlay style','menu','-','Chooses whether Cleaning Lock covers screens in opaque black or shows a compact floating indicator while locking input.','missing','cleaning.overlayStyle','choice',['Opaque Black','Compact Indicator'],'Opaque Black','live','Zeus addition.')
o(S,'Utilities','Quit All excluded apps','text','-','Comma-separated app names or bundle identifiers kept open when running Quit All.','missing','utilities.quitExcludedApps','text',[],'','live','Zeus addition.')
o(S,'Utilities','Recent Downloads strip in Notch Shelf','toggle','-','Shows recent files from ~/Downloads inside the Notch Shelf tab for quick drag, share, or reveal.','missing','notch.downloadsSection','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Camera mirror shortcut in Notch Shelf','toggle','-','Shows a one-click camera mirror button in the Notch Shelf tab without opening the camera until clicked.','missing','notch.embeddedCamera','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','Extra Codex home directories','text','-','Colon- or comma-separated extra CODEX_HOME folders scanned locally for multi-account usage and banked resets.','missing','usage.extraCodexHomes','text',[],'','live','Zeus addition.')
o(S,'Utilities','Machine load, GPU, fan, memory, disk, and network alerts','toggle','-','Raises notch alerts on sustained high CPU/GPU load, memory pressure, low disk space, high fan speed, heat, or lost network.','missing','machine.alerts','toggle',[],'false','live','Zeus addition. Off by default.')
o(S,'Utilities','CPU alert threshold','menu','-','Sustained CPU utilization percentage that triggers a high-CPU alert.','missing','machine.alertCPUThreshold','choice',['80%','85%','90%','92%','95%'],'92%','live','Zeus addition.')
o(S,'Utilities','Memory pressure alert threshold','menu','-','Sustained memory utilization percentage that triggers a memory pressure alert.','missing','machine.alertMemoryThreshold','choice',['80%','85%','90%','95%'],'90%','live','Zeus addition.')
o(S,'Utilities','Temperature alert threshold','menu','-','Sustained hardware temperature that triggers a thermal alert.','missing','machine.alertTempThreshold','choice',['85°C','90°C','95°C','100°C'],'95°C','live','Zeus addition.')
o(S,'Utilities','Low disk space alert threshold','menu','-','Minimum free root-volume disk space before raising a low-disk alert.','missing','machine.alertDiskLowGB','choice',['5 GB','10 GB','20 GB','50 GB','Off'],'10 GB','live','Zeus addition.')
o(S,'Utilities','Camera preview window','toggle','-','Opens the live camera mirror preview. Off at launch; asks macOS for Camera only after you turn it on.','missing','camera.preview','toggle',[],'false','live','Zeus addition. Off by default and never enabled by import.')
o(S,'Utilities','Upload captures to your own expiring-link endpoint','toggle','-','Enables explicit upload of edited screenshots and exported recordings to your own HTTPS S3, R2, or custom endpoint. Zero built-in cloud uploads.','missing','capture.expiringLink.enabled','toggle',[],'false','live','Zeus addition. Off by default; never enabled by import.')
o(S,'Utilities','Expiring-link upload endpoint (HTTPS)','text','-','Your own HTTPS presigned S3/R2 or custom upload endpoint URL. Never imported from settings files.','missing','capture.expiringLink.endpointURL','text',[],'','live','Zeus addition. Never imported.')
o(S,'Utilities','Expiring-link upload HTTP method','menu','-','HTTP method used when uploading to your configured endpoint.','missing','capture.expiringLink.method','choice',['PUT (Presigned S3/R2)','POST (Custom Endpoint)'],'PUT (Presigned S3/R2)','live','Zeus addition.')
o(S,'Utilities','Expiring-link public base URL (optional HTTPS)','text','-','Optional HTTPS public base URL joined with the uploaded filename when your endpoint returns no JSON url field.','missing','capture.expiringLink.publicBaseURL','text',[],'','live','Zeus addition. Never imported.')

S='shortcuts'
o(S,'Utility shortcuts','Take over macOS shortcuts while active','toggle','-','Allows selected Zeus shortcuts marked takeover (such as Command-Tab or Command-Space) to override macOS shortcuts while turned on.','missing','shortcuts.takeoverMacOS','toggle',[],'false','live','Zeus addition. Off by default; releases shortcuts immediately when off.')
o(S,'Utility shortcuts','Command Bar shortcut','menu','-','Global shortcut to open the unified Command Bar.','missing','shortcut.util.commandBar','choice',['Off','Option-Space','Control-Space','Control-Option-K','Command-Space (takeover)'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Quick panel shortcut','menu','-','Global shortcut to open the floating favorite tools Quick panel.','missing','shortcut.util.quickPanel','choice',['Off','Control-Command-V','Option-Command-V'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','App and window switcher shortcut','menu','-','Global shortcut to open the App and Window Switcher HUD.','missing','shortcut.util.appSwitcher','choice',['Off','Option-Tab','Control-Tab','Command-Tab (takeover)'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Cycle audio output shortcut','menu','-','Global shortcut to switch to the next audio output device.','missing','shortcut.util.outputSwitch','choice',['Off','Control-Option-O','Option-Command-O'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Toggle Mic Mute shortcut','menu','-','Global shortcut to toggle confirmed microphone mute.','missing','shortcut.util.micMute','choice',['Off','Control-Option-M','Option-Command-M','Shift-Command-M'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Paste as plain text shortcut','menu','-','Global shortcut to paste clipboard text without formatting while preserving original clipboard content.','missing','shortcut.util.pastePlain','choice',['Off','Option-Shift-Command-V','Control-Shift-V'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Fill window shortcut','menu','-','Global shortcut to fill the front window without creating a new Space.','missing','shortcut.util.fillWindow','choice',['Off','Control-Option-Return','Control-Option-F'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Move window to next display shortcut','menu','-','Global shortcut to move the front window to the next display.','missing','shortcut.util.moveNextDisplay','choice',['Off','Control-Option-Right','Control-Option-Command-Right'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Restore previous window frame shortcut','menu','-','Global shortcut to restore the front window prior size and position.','missing','shortcut.util.restoreWindow','choice',['Off','Control-Option-Delete','Control-Option-R'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Toggle Scratchpad shortcut','menu','-','Global shortcut to show or hide the Scratchpad window.','missing','shortcut.util.scratchpad','choice',['Off','Control-Option-N','Option-Command-N'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Open Radial menu shortcut','menu','-','Global shortcut to open the pointer-centered Radial menu.','missing','shortcut.util.radialMenu','choice',['Off','Control-Option-G','Option-Command-R'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Search snippets shortcut','menu','-','Global shortcut to search and insert a text snippet.','missing','shortcut.util.snippetPicker','choice',['Off','Control-Option-S','Option-Command-S'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Screen capture selector shortcut','menu','-','Global shortcut to open the unified screen capture selector.','missing','shortcut.util.captureSelector','choice',['Off','Control-Shift-4','Shift-Command-4 (takeover)'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Copy text from screen (OCR) shortcut','menu','-','Global shortcut to recognize text from a screen region.','missing','shortcut.util.screenOCR','choice',['Off','Control-Option-T','Shift-Command-2'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Scan QR code shortcut','menu','-','Global shortcut to scan a QR code from the screen.','missing','shortcut.util.qrScan','choice',['Off','Control-Option-Q','Shift-Command-Q'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Pick color shortcut','menu','-','Global shortcut to sample a screen color.','missing','shortcut.util.colorPicker','choice',['Off','Control-Option-C','Shift-Command-C'],'Off','live','Zeus addition.')
o(S,'Utility shortcuts','Toggle Camera preview shortcut','menu','-','Global shortcut to open or close the Camera preview mirror.','missing','shortcut.util.cameraPreview','choice',['Off','Control-Option-P','Option-Command-P'],'Off','live','Zeus addition.')

SECTION_TITLES={'general':'General','appearance':'Appearance','notifications':'Notifications','sounds':'Sounds','voice':'Voice','dictation':'Dictation','shortcuts':'Shortcut','topBar':'Top Bar','integrations':'Integrations','permissions':'Permissions','privacy':'Privacy','interview':'Interview','iPhone':'iPhone','diagnostics':'Diagnostics','about':'About','license':'License','assistant':'Assistant','keepAwake':'Keep awake','teleprompter':'Prompter','agents':'Agents','tiling':'Tiling','shelf':'Shelf'}

def swift_str(s): return json.dumps(s, ensure_ascii=False)

def validate_table():
    """Generation must not turn passive settings into implicit capture or input."""
    by_id = {}
    for row in R:
        if row[11] != 'excluded':
            by_id.setdefault(row[7], row)  # Same first-row-wins rule as write_swift.
    opt_in = ('voice.answers', 'voice.heyZeus', 'wake.ignoreMicConflicts',
              'lights.liveSpectrum', 'audio.equaliser', 'general.showInScreenSharing',
              'present.physicalPointer', 'explanation.enabled',
              'pointing.sendScreenshot', 'pointing.textEntry', 'pointing.dictationFnControl', 'talk.drawOnScreen',
              'face.presence', 'tiling.enabled', 'fling.enabled', 'camera.preview',
              'clipboard.autoClear', 'clipboard.cleanLinks',
              'clipboard.clearOnSleep', 'clipboard.clearOnLock', 'clipboard.autoCleanURLs', 'clipboard.persistHistory',
              'shelf.nearCursorTray', 'quickPanel.enabled',
              'notch.downloadsSection', 'notch.embeddedCamera',
              'audio.headphoneQuiet',
              'music.blockAutoLaunch', 'music.blockMediaKeyOnly', 'bluetooth.offDuringSleep',
              'display.cursorKeys', 'display.halfStepBrightness', 'display.xdrHeadroom',
              'fan.controlEnabled',
              'keepAwake.onSelectedApps', 'keepAwake.onACPower', 'keepAwake.onExternalDisplay',
              'dock.preview', 'dock.clickActions',
              'windows.appSwitcher', 'windows.edgeSnap', 'windows.modifierDrag',
              'windows.greenButtonMaximize', 'windows.fixedSpaceOrder', 'windows.focusFollowsMouse',
              'windows.quitOnClose', 'windows.quitProtection',
              'mouse.reverseWheel', 'mouse.reverseHorizontal', 'mouse.smoothScroll', 'mouse.linearScroll',
              'mouse.linearAccel', 'mouse.sideButtons', 'mouse.buttonShortcuts', 'mouse.buttonDragGestures',
              'mouse.threeFingerMiddleClick', 'mouse.debounce',
              'keyboard.debounce', 'keyboard.superKey', 'snippets.autoExpand', 'shortcuts.takeoverMacOS',
              'finder.cutPaste', 'finder.f2Rename', 'finder.pasteImageAsPNG',
              'finder.dmgInstall', 'finder.dmgAutoWatch',
              'capture.expiringLink.enabled', 'machine.alerts')
    for key in opt_in:
        row = by_id.get(key)
        if row is None or row[8] != 'toggle' or row[10] != 'false':
            raise ValueError(f'{key} must remain an explicit opt-in with a false default')
    if by_id['wake.ignoreMicConflicts'][11] != 'stub':
        raise ValueError('wake.ignoreMicConflicts must remain hidden from release settings')

def write_swift(path):
    validate_table()
    lines=['// Generated by scripts/gen-settings-catalog.py. Edit the table there, then run it again.','// Option names follow a reference app settings (studied, not copied); behaviour is ours.','','enum SettingsCatalog {','    static let all: [SettingOption] = [']
    seen=set()
    for (sec,grp,gl,gc,gd,does,before,zid,kind,choices,zdef,state,note) in R:
        if state=='excluded' or zid in seen: continue
        seen.add(zid)
        rng='nil'; ch='[]'
        if kind=='slider': rng=f'SettingOption.Range(min: {choices[0]}, max: {choices[1]}, step: {choices[2]})'
        elif choices: ch='['+', '.join(swift_str(c) for c in choices)+']'
        title=gl.split(' (')[0] if kind!='choice' or '(' not in gl else gl.split(' (')[0]
        lines.append(f'        SettingOption(id: {swift_str(zid)}, section: .{sec}, group: {swift_str(grp)}, title: {swift_str(title)}, note: {swift_str(does)}, kind: .{kind}, choices: {ch}, range: {rng}, defaultValue: {swift_str(zdef)}, state: .{state}, todo: {swift_str(note)}),')
    lines += ['    ]','}','']
    with open(path, 'w', encoding='utf-8') as output:
        output.write('\n'.join(lines))

def write_md(path):
    validate_table()
    n=len(R); exc=sum(1 for r in R if r[11]=='excluded')
    matched=sum(1 for r in R if r[11] in ('live','custom','stub'))
    live=sum(1 for r in R if r[11] in ('live','custom'))
    before={k:sum(1 for r in R if r[6]==k) for k in ('has','partial','missing')}
    out=['# a reference app settings inventory','',
         'Source: a reference app (build 26) from app-71mb.dmg, studied on the box: the fr and es `Localizable.strings` (1,644 keys; the en table is intentionally empty because the English copy lives in code), `Info.plist` usage strings, `strings` on the binary (defaults keys such as `notchpilot.lyrics.enabled`, `notchpilot.notifications.replaceSystem`, `notchpilot.notifications.mutedApps`, `haloStyle`, `cardStyle`, `avatarStyle`, `haloThickness`, `armWidthSetting`, `rainAlertEnabledKey`, `focusMinutes`, `keepAwake`, `inMeeting`) and the 14 `settings-glass-*` sidebar icon names. No code or assets were copied; Zeus draws its own UI and uses macOS system sounds.','',
         'Sidebar (the reference app order): General, Appearance, Notifications, Sounds, Voice, Dictation, Shortcut, Integrations, Permissions, Privacy, Interview, iPhone, Diagnostics, License. The Assistant (ChatGPT sign-in) strings exist but have no sidebar icon in 0.3.1.','',
         f'**Coverage:** {matched} of {n} the reference app options are in Zeus Settings with a matching control ({matched*100//n}% of all, {matched*100//(n-exc)}% of the {n-exc} in scope). {live} are wired to real behaviour ({live*100//n}%). {matched-live} are labelled stubs with a TODO. {exc} are excluded.','',
         f'**Before this round:** has {before["has"]}, partial {before["partial"]}, missing {before["missing"]}.','',
         'Status key: **live** wired this round, **custom** an existing hand-built Zeus row, **stub** stored, exported and labelled "Coming" with a TODO, **excluded** not built on purpose.','']
    cur=None
    for (sec,grp,gl,gc,gd,does,before_,zid,kind,choices,zdef,state,note) in R:
        if sec!=cur:
            cur=sec; out += ['',f'## {SECTION_TITLES[sec]}','','| Group | Reference option | Control | Reference default | What it does | Zeus before | Zeus now | Zeus id | Note |','|---|---|---|---|---|---|---|---|---|']
        out.append(f'| {grp} | {gl} | {gc} | {gd} | {does} | {before_} | {state} | `{zid}` | {note} |')
    out += ['','## Zeus additions beyond the reference app','','- Search box in the Settings sidebar (every option, section titles and notes; Return opens the first hit).','- Live preview card on Appearance (halo style, arm width, thickness and cues drawn as you change them).','- Reset this section to defaults (header button on every page).','- Export and import all settings as JSON (General).','- Keyboard navigation: Up and Down move between sections, Command F focuses search, Escape clears it.','- Sections the reference app does not have: Top Bar (tab order, weather city and units), the To-do quick-add shortcut, second-brain rows.','']
    with open(path, 'w', encoding='utf-8') as output:
        output.write('\n'.join(out))
    print(f'options {n} matched {matched} live {live} stub {matched-live} excluded {exc}')

if __name__=='__main__':
    write_swift(sys.argv[1]+'/Sources/Zeus/App/SettingsCatalog.swift')
    write_md(sys.argv[2])
