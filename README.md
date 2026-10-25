# LoulouBar

Custom Touch Bar for a MacBook Pro 13" M1 (A2338), macOS 27.

## Build & install
    cd ~/Documents/loulou/LoulouBar-source
    bash build.sh                       # needs Xcode Command Line Tools
    cp -R LoulouBar.app /Applications/

Runs at login via ~/Library/LaunchAgents/ca.loulou.touchbar.plist
Args: --placement 0 --greet-seconds 6   (add --fast to test the pomodoro in seconds)

## Files
    src/TouchBarBridge.swift   all private-API plumbing, isolated
    src/main.swift             modes, layout, greeting
    src/Pomodoro.swift         engine + the strip-as-progress-bar view
    src/Power.swift            battery + mains transition logging
    src/Deadlines.swift        30-day horizon + file watcher
    src/Clinical.swift         dose aid + lab reference
    src/ECG.swift              the heartbeat greeting
    src/Log.swift              ~/Library/Logs/LoulouBar.log
    src/BugMark.swift          the 🐞 bug mark: the block it writes to the log (pure, tested by tools/preview/bugmark.swift)
    src/Sky.swift              two-city sky: Beirut + Montreal, real sun/moon, tap for times
    src/GlobeBar.swift         the greeting by the hour, and the 🌍 bar's compact-or-classic fit (pure, tools/preview/globe.swift)
    src/Mascot.swift           the mascot's drawing (a coffee mug; the v1.9 heart is behind MascotArt.style): a pose in, pixels out (no state, no clock)
    src/MascotAnimator.swift   its timeline: event-driven, injectable clock, pausable
    src/Wardrobe.swift         the mug's outfits (MugOutfit, Wardrobe) and their drawing, plus the dress-up sparkles
    src/GameMenu.swift         the 🎮 game menu (tiles), GameKind, Mug Run's ‹ back button
    src/GameHost.swift         BarGame: what the app needs from a full-bar game; which games this build has
    src/GameGerms.swift        Germ Smash (full bar)       src/GameLabSort.swift     Lab Sort (full bar)
    src/GameMemory.swift       Memory Rounds (full bar)
    tools/preview.sh           render a view offscreen before deploying (bash tools/preview.sh sky)

## Data she can edit
    ~/Documents/loulou/deadlines.txt    one per line: YYYY-MM-DD  Title
                                        picked up live, no restart needed
    ~/Documents/loulou/power-log.tsv    auto-written on every mains/battery flip

## Modes
    books     pomodoro, 25/5, trackpad haptics at phase end, a mascot riding the fill
    calendar  deadline horizon, 30-day axis, tap cycles the label
    pill      weight slider + dose readout (STUDY AID ONLY - not a clinical tool)
    tube      lab reference scrubber, lookup only
    globe     greeting, power, two-city sky (tap: Two Cities); compact when it fits beside her Control Strip, else classic

## Bug marks (🐞): Layal marks a moment, Ahmad reads it
What she does: when something goes wrong (or is great), she swipes the mode slide to its end and taps 🐞, the
last cell after 🧠. The cell shows a green ✓ over "Wosel" for 1.5 s (and the trackpad taps if a finger is resting on
it: the haptics need one), and that is all: her mode, her bar and the selection stay exactly as they were. (The
slide only: the old `--classic-modes` row has no 🐞.)

Finding the marks, over SSH:

    grep "BUG MARK" -A 20 ~/Library/Logs/LoulouBar.log            # each mark and what came just before it
    sed -n '/BUG MARK #3 /,/end of bug mark #3$/p' ~/Library/Logs/LoulouBar.log   # all of mark #3
    defaults read ca.loulou.touchbar bugMarks.count               # how many she has made, ever

A mark is ONE block in the log: "BUG MARK #n" and the app version, then her mode, what the bar is showing now
(the mode bar, the game menu, Mug Run...), the frontmost app's name, how long ago her last three Touch Bar
touches BEFORE the 🐞 tap ended (the newest is often her swipe to the 🐞), how long since her last key and her
last pointer move/click/scroll (not the system's idle time: the tap itself resets that), battery % and charging,
display awake or asleep, the Mac's time since boot (and how much of it awake) and the app's since launch, both
by the wall clock (nights asleep count), and what the bar showed in the last 3 minutes (at most 40 entries,
newest first, each "N s ago": bar opened / closed, mode switches, moments, games and the idle screen starting
and ending, in the log's own words), then "end of bug mark #n". The history is kept in memory only (nothing is
written until she taps). Nothing personal is recorded: no window titles, URLs, typed text, file names or
contacts; the front app's NAME is the only thing about what she is doing. The log is still deleted at launch
once it passes ~200 KB, so read marks soon after.

## Hard-won notes
  - Custom NSViews do NOT receive Touch Bar taps. Subclass NSButton.
  - NSSegmentedControl: .separated renders emoji; .roundRect at 32pt clips
    them to invisible while leaving hit areas live.
  - Do NOT hide the tray item while the full bar is presented -- it is the
    anchor passed to presentSystemModalTouchBar and hiding it tears the whole
    presentation down.
  - Use minimizeSystemModalTouchBar to close, never dismiss -- dismiss destroys
    the Control Strip item too.
  - NSSliderTouchBarItem sizes itself around its label, so a label that grows
    (e.g. "99 kg" -> "101 kg") pushes neighbouring items off the bar. Pad with
    figure spaces (U+2007).
  - placement 0 keeps the Control Strip alive; placement 1 takes the whole bar.
  - Safari's Touch Bar tab strip collapses during video -- and that is Safari's
    own behaviour, NOT caused by LoulouBar. Reproduced with LoulouBar fully
    stopped (2026-10-20, macOS 27.0.1). When the ACTIVE tab has media (YouTube,
    and Tripadvisor too -- its page carries an animated banner), Safari swaps
    in a media layout and shrinks the tab strip to a single thumbnail that
    ignores taps; with a media-free tab active (Facebook, Wikipedia, Yelp) the
    full strip works, even while a video plays in another tab. Workaround: switch tabs from the keyboard
    (ctrl-tab, cmd-shift-[ and cmd-shift-]) or click another tab first.
    History: v1.4/v1.5 hid the moon during browser audio on the theory that it
    was a width overflow, then slot contention. Both were wrong (earlier photos
    were confounded by which tab happened to be active). Removed in v1.6; do not
    re-add -- recover it from tags v1.4/v1.5 if ever needed.
  - Apple's Now Playing item shares the moon's single Control Strip slot and
    takes it while media plays and Safari is not showing its own media layout
    (on a media-free Safari tab, or in any other app, e.g. Notes). v1.7 claims
    the slot back ONCE whenever a non-Safari app comes to the front (never on a
    timer, never while Safari is in front). Confirmed on her Mac 2026-10-20: the
    moon returns at once in Notes while a video plays, so hide-then-show was not
    needed. While Safari is in front the moon can still be displaced (accepted;
    switching to any other app brings it back).
  - An NSScrubberTextItemView's label needs its cell's size (the text plus ~7 pt of the label's own insets) inside
    its 38 pt field (a 40 pt cell): "✓ noted" on one line measured 33 pt of text at 8 pt and still drew "✓ not…" ("✓ no…" at 8.5).
    The 🐞 cell's flash ("Wosel" since it stopped saying "noted": 31.7 pt of its 38 pt field) is two lines (a ✓ over
    the word); tools/preview/bugmark.swift checks cellSize, not the text.
  - Do NOT call Process.waitUntilExit() (or anything else that spins the run
    loop) on the main thread while a bar is being presented. AppKit's Touch Bar
    code runs re-entrantly and aborts with "collection mutated while being
    enumerated". Read the battery via IOKit, not pmset.
  - The X at the esc position is drawn by macOS. The app is never told when it
    is pressed, so never trust isPresented to mean "our bar is on screen".
  - RULE: never touch ~/Documents on the main thread. macOS asks "LoulouBar
    would like to access files in your Documents folder" the first time a build
    reads it, and asks AGAIN for every new build (each is a new ad-hoc-signed
    app). Until someone clicks Allow, open() blocks. v1.5-v1.7 did the read in
    AppDelegate.init(), so the whole launch froze behind the prompt: 5-45s of
    no moon, no greeting (this was the "~30s" first mistaken for a ControlStrip
    restart; a relaunch of the same build was instant). Since v1.7.1 all
    ~/Documents access (deadlines.txt read + watch, power-log.tsv) runs on
    background queues: the moon and greeting appear at once, and the horizon /
    power log simply wait for Allow. Someone should still click it after each
    deploy. Diagnose a hang with `sample <pid> 1` over ssh: a main thread
    parked in open() is this. No ControlStrip restart is needed to deploy: the
    SIGTERM handler releases the slot cleanly.
  - ~/Library/Logs/LoulouBar.log records launch, bar open/close and moon
    shown/hidden. Read it before guessing from photos.
  - 'shutdown stall' reports after a restart are normal macOS behaviour: they
    list whatever was still running 2s in (DriverKit drivers, duetexpertd).
    Decode with:  spindump -i <file> -o out.txt
  - NSButton-based custom views are TOP-DOWN on the real bar: isFlipped is true by
    default, and the Touch Bar host draws that way. Geometry written bottom-up
    (y grows upward) comes out upside down: v1.8's sky shipped with the sea and
    skyline at the top and the flags at the bottom. Either write top-down, or flip
    into your own space as SkyView.draw does. ALWAYS preview with
    `bash tools/preview.sh <name>`: it renders through a bottom-up AND a top-down
    host and compares every pixel. The first sky harness only drew bottom-up,
    which is exactly why it looked right in the stills and wrong on the bar.
  - The mascot has no frame loop. Blinks, glances and the nap's Z are scheduled
    events; only a hop, a confetti burst and a dash across the bar run at 30fps.
    It PAUSES (no timers, no redraws) whenever its bar is not on screen: the app
    calls syncMascot() on open, close and mode change. tools/preview/mascot.swift
    simulates the whole timeline in virtual time and fails if it gets busy.
  - The pomodoro bar is only 28pt tall, so nothing in it may be tall: a hop is
    3pt and the head still has to clear the top edge. `tools/preview.sh mascot`
    measures the highest painted pixel at the hop apex for every mood (the shipped
    v1.9 heart is -0.5pt there for a single frame; the mug is +0.5pt).
  - Picking a mascot: it has to be a FILLED, chunky shape (the face needs room, and
    it must read at ~20pt tall on a 2x display). A stethoscope was tried in v1.10
    and dropped: faithfully drawn it is mostly thin tube (Apple's own stethoscope
    emoji at 20pt is a thin line drawing), and the chunky version needed a ~25pt-wide
    U + tube loop + disc. A first attempt with a disc and two short ear tubes read
    as an alien sprout, not a stethoscope: the recognisable part is the big U with
    ear tips and the tube winding down to the disc. The mug (filled, steam, handle,
    face on the cup) reads instantly. Switch with MascotArt.style = .heart / .mug;
    MASCOT_STYLE=heart bash tools/preview.sh mascot proves the heart is unchanged
    (the character sheet must be pixel-identical to v1.9's).
    Preview clipped to the real view bounds, or confetti and heads that are cut
    off in the real bar look fine in the still.
  - The greeting has two styles (src/ECG.swift). WELCOME: seven lub-dub beats in 7 s,
    a lighter trackpad tap on each dub. DEFIB: after 3+ hours away (system sleep,
    screen sleep or lock, whichever came first; decided once, only while the display
    is on, so a dark wake cannot spend it) the line goes flat, fibrillates, "Clear!"
    charges from white to amber, a white flash, a shock spike and a double thump, then
    the rhythm and the greeting return (13.5 s: 1.5x its natural 9 s, because 1x was too quick to take in).
    Once the sweep finishes (either style) the mug pops in at the right end of the strip
    (its own 52pt zone, so the trace and the beat schedule are untouched), hops, waves
    about three times and stands smiling until the bar closes. Replaying with
    `--defib --greet-slow 2.5` and reading the log should show: Clear! on screen, shock,
    flash drawn, greeting: mug appears, and the real strip width. Test without waiting: launch with
    `--defib` (first greeting is the defibrillator) or `--away-seconds 20` (shut the lid
    for 20+ s). `--always-defib` makes EVERY greeting the defibrillator (demos). `bash tools/preview.sh ecg out.png` renders both styles and writes
    animated GIFs. The haptics only fire if a finger is on the trackpad.
  - The bar's items are created LAZILY, after greet() has already asked for the bar, so
    ecgView does not exist yet when greet() runs (or is a stale one from the last bar).
    v1.11's defibrillator never ran on the real bar because makeItem started the animation
    itself with the default style and overwrote greet()'s play(.defib); the offscreen stills
    could not show that, it is wiring. Now greet() only sets `greetStyle`, makeItem is the
    single place that starts playback, and it stops the previous view first (a stale view
    kept pulsing, which would have doubled the haptics). The defib phases write log lines
    ("Clear! on screen", "shock", "flash drawn"): after any change, replay with
    `--defib --greet-slow 2.5` and READ THE LOG, since the Touch Bar cannot be screenshotted
    over ssh (screencapture -b returns black).
  - The 🌍 bar's power readout is a patient monitor (src/PowerView.swift): a sweeping ECG whose
    rhythm is the battery (mains: calm sinus; charging: paced, blue spike; battery: faster as it
    drains, amber from 34%, red and wide from 14%, fibrillation at 5% and below), the number and
    runtime beside it (runtime in white, 10.5pt: Ahmad wanted it easier to read), and a red OFF GRID
    flash with the trace gone flat when mains drops while the bar is open (logged as "mains lost").
    132pt wide, never wider than the old text (up to 135pt): the bar has overflowed before. It runs
    only while the globe bar is on screen (syncMascot pauses it). `--fake-battery 12` shows any
    battery level on the real bar without draining it. `bash tools/preview.sh power out.png` renders
    every state, the real bar around it, and an animated tour. COMPACT (`compact`, 100 pt, the crowded globe bar's):
    only the trace narrows (26 pt, its 52 columns with it) and sweeps at 20 pt/s instead of 38 so it still shows
    1.1 s (more than a beat at 62 bpm); every readout keeps its font and place (the widest, "199 wpm", ends at
    98.9 of 100 pt) and CODE BLUE goes on two lines over the trace. The 132 pt tile is pixel-identical to before.
  - The Control Strip pill can be a small doctor instead of the emoji (src/Doctor.swift draws her,
    src/DoctorPill.swift directs and hosts her). PHASE 1 (v1.14): only with `--doctor-reel`, which plays
    every activity on a loop (wave, walk, stand, study, patient, coffee, rest, cheer, sleep, ~54 s a
    round); without the flag the pill is the emoji exactly as before. She is a brunette with long hair
    and a ponytail; her window shows the time of day. The pill is always on screen, so there is no
    frame loop: ticks are scheduled per activity (walk 10/s, study 5/s...) and nothing runs while
    the display is asleep. The log records `doctor pill draws at W x H pt` (the real size the bar
    gives her) and each activity change. `bash tools/preview.sh doctor out.png` renders everything
    and runs the director in virtual time. PHASE 2 (after Ahmad approves): map her to the app's
    state (focus -> study, break -> coffee, session end -> cheer, wake/unlock/greeting -> wave,
    low battery -> sleepy, night -> sleep, otherwise wander) and make her the default.
  - PHASE 2 (v1.15, `--doctor-live`): the doctor chooses what to do from what is happening. Priority:
    wake/unlock/greeting -> wave; session finished -> cheer; focus running -> study; break -> coffee by
    the wall; unplugged at 15% or less -> resting, sleepy; night (23:00-05:00) -> asleep in bed;
    otherwise a weighted pick where study (34) and patient (42) dominate (the rest: wander 9, coffee 7,
    rest 5, stand 3): measured in simulation as ~78% of her time and ~80% of her activities.
    She walks between scenes (a short commute at 10pt/s) so nothing jumps, and a higher-priority
    change cuts the current scene short, starting from where she actually is. Test flags:
    `--fast` (25 s focus, 10 s break), `--fake-battery 12`, `--fake-hour 2` (night). On her Mac:
    `bash ~/Documents/loulou/doctor-live.sh [fast|lowbattery|night]`. Still off by default (no
    flag = the emoji pill) until Ahmad approves it; then flip the default.
    DEFAULT SINCE v1.16: the doctor in live mode needs no flag at all (the login agent's arguments
    are unchanged). `--emoji-pill` brings the old emoji back, `--doctor-reel` plays the reel;
    `--doctor-live` is accepted and ignored. To get the emoji pill for good, roll back:
    `bash ~/Documents/loulou/rollback.sh 1.15` (the doctor is flag-only there, so the emoji is the default).
  - MUG RUN (src/MugRun.swift, v1.17, `--game`): a sixth mode (🎮) in the mode switcher, hidden unless
    launched with `--game` (off by default until Ahmad has played it on the real bar). An endless runner:
    tap to hop pills, syringes, ECG spikes; a mosquito overhead means DON'T hop; faster and denser over
    the first minute; close calls make the mug gasp; milestone every 100 points; the best score is kept
    (UserDefaults `mugRunBest`, never ~/Documents). MugRunEngine is pure logic with an injectable random
    source; MugRunView is the NSButton (hop on touch-down via mouseDown, with the button action as the
    fallback and a 0.5 s de-dupe; the 60 fps timer is in the .common run-loop modes because a button's
    touch tracking would otherwise freeze a default-mode timer; it runs only while a run is on, and the
    whole view is paused when the bar is closed or another mode shows). `bash tools/preview.sh mugrun`
    PROVES it: collisions, the timing slack (worst +-121 ms at the start, wider at speed: the hop is a
    floaty 0.46 s because a first draft with 0.33 s left +-45 ms, which no finger can hit), that a PERFECT
    player never meets an impossible level (40 levels x 240 s), that a human-like player (+-55 ms,
    2% lapses) survives 79% of the first 15 s and 8% of two minutes, the frame cost (~1.3% of a core
    at 60 fps, only while playing), both hosts, stills and a GIF. On her Mac:
    `bash ~/Documents/loulou/mug-run.sh` starts a test instance with the game; `normal-mode.sh` undoes it.
  - The mode switcher as a SLIDE (src/ModeScrubber.swift, v1.18, `--scroll-modes`): six fixed 38pt cells
    (228pt) crowded every bar, so it can be a 190pt NSScrubber window onto the modes (152pt was too narrow on the real bar) (the same technique as
    the labs scrubber, proven on her bar): flick to slide, tap to choose, an edge fade says there is more.
    `Mode` lives in src/Mode.swift so the preview tools (which compile everything but main.swift) see it.
  - THE DNA HELIX IDLE SCREEN (src/Helix.swift, v1.18, `--idle-helix`, `--idle-seconds N`, default 45): leave
    the open bar untouched (no session or run going) and it settles into a slowly turning double helix; a tap
    REPLICATES it (a fork runs along; behind it two daughter molecules, each one old strand and one new,
    lighter one: semi-conservative), then the bar wakes to where she was. A turning helix looks exactly like
    the same helix sliding, so while it only turns it is drawn ONCE into an image that slides (0.2 ms a
    frame, ~0.6% of a core at 30 fps (15 fps looked a little laggy on the real bar); drawing it every frame cost 3.6 ms); only the 4.6 s replication is
    drawn in full (~15% of a core while it plays). The base-pair sequence repeats every 16 rungs so the
    strip tiles. Every touch on the bar resets the idle clock, and it NEVER pops a bar back up: besides
    isPresented (stale when the system closes the bar) it requires NSTouchBar.isVisible, and logs
    "idle: held back" when that stops it. `bash tools/preview.sh helix` checks cost, both hosts, and that
    the slid image is the same picture as the full drawing (exact at t = 0, nowhere near a flipped one).
  - DEFAULT SINCE v1.19 (Ahmad's go after trying both on the real bar): the mode slide (190pt) and the helix
    idle screen (45 s untouched). `--classic-modes` brings back the old switcher, `--no-idle-helix` turns the
    helix off; `--idle-seconds N` still changes the wait. Real-bar log evidence from the test: the strip and the
    game got their full widths, the helix appeared and woke as designed, and "idle: held back" fired whenever
    the bar had already been put away.
  - THE LAB RANGE QUIZ (src/Quiz.swift, default since v1.21; `--no-quiz` hides it): a 7th mode (🧠). Ahmad may later send her own notes to turn into a question set (QuizEngine takes any list of LabValue). A lab comes up with
    its units; three ranges to choose (the real one + two decoys made from it: scaled, shifted, or ANOTHER lab's
    real range when it could genuinely be confused: same units, same number format, within 2x, e.g. Na's 135–145
    for Cl, glucose's 3.9–5.6 for K; a first draft offered 22–28 for K, a give-away the harness caught). Right:
    green tick, streak (flame from 3); wrong: red cross, shake, and the real range stays up 2 s. Tap the card to
    skip. Best streak in UserDefaults `quizBestStreak`. The answers are an NSSegmentedControl (proven taps); the
    board animates only during feedback. `bash tools/preview.sh quiz` checks 5,000 questions, scoring, stills.
    Mode indices: the classic switcher now maps through visibleModes (a hidden middle mode used to shift them).
  - THE MUG WARDROBE (src/Wardrobe.swift, default since v1.23; `--no-wardrobe` turns it off): tap the MUG on the pomodoro bar
    (within 15pt of its middle) and it hops into its next outfit: study glasses, pink headphones, a pink scrub cap
    with hearts, surgeon (teal cap + mask), a raspberry stethoscope, a graduation cap ("Dr. Loulou"), back to just
    coffee. The new outfit goes on at the top of the hop, five sparkles pop and fade (~1 s of frames, then the
    usual event-driven quiet), the idle bar says the outfit's name for 1.6 s. A tap anywhere else starts or stops a
    session exactly as before. Remembered in UserDefaults `mugOutfit`; the greeting's mug and the Mug Run runner
    wear it too. Hats cover the cup (no steam). Every outfit stays inside the plain mug's steam envelope (measured
    in all three places); with no outfit every mug picture is pixel-identical to v1.21 (greeting and game GIFs
    included). Where a tap landed: the press position if the bar reports mouseDown, else the release event; the
    log says which ("wardrobe: tap at x=..., press|release" / "pomodoro tap at x=..."). REAL-BAR ANSWER (v1.22 test,
    13 taps): every tap carried its position, and always on the RELEASE (NSApp.currentEvent in the button's action);
    "press" never appeared, so an NSButton subclass on the Touch Bar does not get a usable mouseDown here (which also
    means Mug Run's hop arrives on the release, through its action fallback). Mug taps landed at x 11-19 with the mug
    at 12-16; bar taps at 114/222/263 started and stopped focus as before. The stethoscope is the hard one at 20pt (the heart's v1.9 attempt
    looked like an alien sprout): nothing sticks up, the tube goes round the back of the rim, a big chest piece.
    `bash tools/preview.sh wardrobe` renders every outfit x mood, the bar at real pixels, greeting + game, a GIF.
  - SIGNING (2026-10-21, ships with v1.24): builds are signed with a fixed self-signed identity ("LoulouBar
    Signing", SHA-1 4D6CDD60...638D, kept in its own keychain on Ahmad's Mac: ~/Library/Keychains/
    loulou-signing.keychain-db, passwords in ~/.config/loulou-signing). An ad-hoc signature changes with every
    build, so macOS treated each update as a new app and asked for Documents again; now the designated
    requirement (identifier + certificate) is the same for every build and permissions survive updates. The first
    signed build asks once more. build.sh falls back to ad-hoc (with a warning) on a Mac without that keychain;
    losing the keychain only means one more round of permission prompts.
  - NOTES FROM AHMAD (default since v1.25; `--no-notes` turns it off): he edits a SECRET gist
    (https://gist.github.com/madmalli05/a46d6f9a6da622f6b61ed8f70d57a541, file loulou-note.txt; lines starting
    with # are instructions to him). NoteFetcher (src/NoteFetcher.swift) fetches it at launch, wake, unlock and
    every minute while the screen is on, with a unique query so GitHub's 5-min cache is skipped (ETag, so an
    unchanged note is an empty 304; a request cut off by sleep is superseded after 15 s), keeps the last note offline, cuts it to 140 characters at a word. A note is "pending"
    for its first 3 showings or 48 h. greet() adds "💌  Ahmad: <note>" to the greeting's message phase
    (ECGGreetingView.messages: the line crossfades in on a heartbeat after the greeting; a long one slides at
    50 pt/s; holdTime covers it). It counts as SHOWN only when its line is really on screen (onMessagesShown), so
    a greeting tapped away during its sweep does not use it up. Lines are drawn whole (not letter by letter), so
    Arabic joins and runs right to left; a mostly right-to-left line starts at its right end.
    Until a greeting has shown it, the doctor carries a pink envelope and holds it up now and then; tapping her then
    plays the note on its own (the .headsUp style: one quick sweep and the line) and opens her bar after.
    The wake fetch usually loses the race with the wake greeting, so a note that lands within 2 min after a
    greeting that went without it plays at once the same way (or right after the greeting, if it is still up).
    endGreeting() only closes a bar that is still visible (after the system's X it just clears the flags).
    The log says 'note: new (N chars, hash)', 'note: shown n of 3', 'note: shown on its own', never the text. Do
    not test with --fake-note on her Mac: a simulated note is stored like a real one and would greet her later.
  - KEYBOARD INTERACTION (default since v1.27; `--no-keys` turns it off; granting Input Monitoring makes macOS
    Quit & Reopen the app without its arguments, so a test flag is lost then): KeyWatch (src/KeyWatch.swift) is a listen-only
    CGEventTap on the main run loop; Input Monitoring is asked once (IOHIDRequestAccess), then rechecked every 60 s
    so it starts without a relaunch (macOS may still want one: 'keys: event tap refused' once in the log). Password
    fields switch on secure input and the tap gets nothing. Only kinds of keys and the typing rhythm are used:
    nothing typed is kept or logged. main.swift: keyPressed() sends text keys to the doctor (keyPulse; she sits at
    her desk typing while a key came in the last 4 s), to the battery monitor (a blip per key, shaped by kind:
    letter QRS, space P wave, enter big beat, backspace upside down, digit spike; '⌨ N wpm' replaces the runtime
    while she types) and, during a focus session, to the mug (steam puffs; fire while a >=37 wpm streak of 12 s lasts;
    wink on cmd-C; a mini-mug pops out on cmd-V; shouting eyes while caps lock is on, applied only when it changes).
    typingRhythm(): a backspace burst (4 in 1.5 s) -> the doctor facepalms and the mug winces; a long message sent
    (Enter after 40+ keys) -> her thumbs-up and a paper plane; cmd-S -> a green 'saved' tick. Log: 'keys: watching',
    'keys: on fire at N wpm', 'keys: backspace burst', 'keys: long message sent', 'keys: caps lock on/off'.
    `--fake-typing N` types at N wpm for 30 s, 10 s after launch, through the real path.
  - MODE TRANSITION (default since v1.29, `--no-transition` turns it off; Ahmad picked the NEURON over the ECG
    sweep): switching modes shows, for 0.32 s (0.4 s was 20% too slow for him) in the content area (the mode slide and the close box stay put), an action potential
    jumping node to node along a myelinated axon and bursting at a synapse (vesicles pop, transmitter crosses the
    cleft, the receiving cell lights up), then the new mode appears. ModeTransitionView (src/ModeTransition.swift)
    is ONE persistent view started from selectMode, never from makeItem, so its completion always comes. A second
    switch within 1 s goes straight there; it never plays over the greeting or the helix; openBar/closeBar cancel
    it; the mode views stay paused while it covers them. Log per switch: 'transition: neuron study -> life' and
    'transition: neuron done, N frames drawn at W x H pt' (N ~23 = seen; 0 = never reached the screen). Real-bar
    risk to watch: the items are swapped twice within a third of a second. `--transition-style ecg`,
    `--transition-slow N`, `--transition-demo` (opens the bar 15 s after launch and switches modes by itself).
    v1.28 asked for 560 pt and drew 0 FRAMES on the real bar: the Touch Bar silently leaves out an item that does not
    fit. Her bar has 430 pt between the mode slide and the close box; the app measures that room when a mode bar
    opens (log 'bar room: N pt') and sizes the transition to it (402 pt there).
  - THE 🌍 BAR'S FIT (src/GlobeBar.swift). Since Ahmad added a screenshot button to her Control Strip the room is
    346 pt and the classic globe bar (greeting, small space, monitor 132, small space, sky 100) lost the sky. So it
    tries its luck COMPACT first: no small spaces between the three, the monitor at 100 pt, the sky at 72 pt (its
    tiles follow its width; the sun's arc is never taller than a half circle so it passes under the flags). 0.6 s
    after the globe bar goes up (and when the hour changes its greeting) it checks that the greeting, the monitor and
    the sky each have a window and their width, and logs ONE line: 'globe bar: compact, all on the bar (greeting N pt,
    monitor N pt, sky N pt; gaps N/N pt; room N pt)', or 'globe bar: compact did not fit (room N pt, '<greeting>'):
    sky NOT on the bar; back to the classic layout', or 'globe bar: classic, ...'. A reading it cannot trust is never
    a verdict: a bar caught mid-layout (the room outside 250-800 pt, or views in their window with no frame yet), a
    mode slide and close box that are not this bar's yet, none of the three made yet, views made for the other
    layout, or a failure on a bar the system no longer shows (NSTouchBar.isVisible: she pressed the system X). It logs
    'globe bar: <layout>, not checked yet (<why>, room N pt); again in 2 s', looks once more 2 s later, and after
    that only logs ('not checked (...); left as it is'): nothing remembered, nothing rebuilt. A compact failure is
    remembered in UserDefaults under 'globeCompactFailed.<room>.<greeting>' (the room read at that check) and the bar
    is rebuilt classic ONCE, only while the globe bar is still what she is looking at and the system still shows it;
    the rebuilt bar is never rebuilt again, and that greeting in that room is classic from then on (no loop, no
    flicker); another room or greeting tries compact again. Tapping 🌍 again on the globe bar after the decision
    changed (a new hour's greeting) builds a fresh bar ('globe bar: 🌍 again, now compact (was classic): a fresh
    bar'). Forget them all: `defaults read ca.loulou.touchbar | grep globeCompactFailed`, then
    `defaults delete ca.loulou.touchbar "<key>"`: the next 🌍 bar tries compact again, no relaunch needed (the
    decision reads UserDefaults only).
    The greeting (Greeting.text, also the heartbeat greeting's): 5-12 "☀️  Sabaho Loulou", 12-18 "👋  Hey Loulou",
    18-23 "🌙  Bonsoir, Loulou", 23-5 "✨  Still up, Loulou?"; `--fake-hour N` sets its clock. `--open-globe`: 10 s
    after launch, the pill and then 🌍, as if she chose it (with `--fake-hour 9 / 13 / 19 / 2`, each greeting).
    `bash tools/preview.sh globe` proves the decision and the fallback; `power` and `sky` render the compact views.
  - HEADPHONES (default since v1.31; `--no-headphones` turns it off; proven with AirPods Pro on her Mac): AudioWatch (src/AudioWatch.swift) follows the default sound
    output with CoreAudio property listeners (no permission, no polling): Bluetooth or wired headphones = on (a
    Bluetooth speaker / soundbar / HomePod / TV does not count). Then the pomodoro mug hops into BLACK over-ears
    (like her Sony WH-CH720N) with sparkles, layered over glasses / scrub caps / surgeon / stethoscope and replacing
    the graduation cap or the pink pair while they are on; her saved outfit is never changed. The doctor wears them
    in every scene, and so do the greeting's mug and the Mug Run mug (Wardrobe.headphones). Log: 'audio: output
    <name> (<kind>) -> headphones on', 'headphones: on/off'. `--fake-headphones` toggles them every 20 s.
  - COFFEE-CUP FORTUNE (v1.32; SHELVED since v1.33: in every build, switched OFF; Ahmad loved it but is not sure
    yet). ON: `bash ~/Documents/loulou/fortune-on.sh` on her Mac (defaults write ca.loulou.touchbar featureFortune
    -bool YES + restart, no rebuild); OFF again: fortune-off.sh. The launch log says 'shelved features: fortune ON/off'.
    A Lebanese fenjen reading. When a focus session ends
    the bar says "☕ Tap the mug for your fortune" for 4 s; her FIRST tap on the mug in that break turns it over onto
    a saucer ("☕ Reading your cup…", hats pop off), it comes back up with sparkles and the label reads one of 86
    fortunes for 6 s (src/Fortune.swift: 42 first, then 44 more at Ahmad's request, 'keep it Lebanese': the white
    cup, the L in the grounds, Fairuz, the moteur, the Corniche, Raouche, Baalbek, Sannine, Jbeil, Faraya, Teta's
    tabbouleh...). Shuffled deck in UserDefaults `mugFortuneDeck`: no repeats until all are read, across relaunches.
    Later taps in the same break change the outfit. Every fortune is measured to fit beside the mug (288 pt).
    Log: 'fortune: tap at x=... -> reading #n' (the number, not the text).
  - THE DISCO EASTER EGG (default since v1.35; `--no-disco` turns it off): five quick taps on the MUG, the secret button (the last
    taps within 2 s; the first four dress it up as usual, the fifth starts the show and gives back the outfit it had)
    take over the WHOLE Touch Bar. NOT the doctor pill: v1.34 counted taps on her, but her first tap opens the bar
    and the next ones never reach her (Ahmad, on the real bar). The bar is
    presented with placement 1, so the Control Strip steps aside for the 13 s show (src/Disco.swift): a disco (mirror
    ball, lasers from both corners, LED equalisers at both ends, the mug in shades and the doctor, now on the main bar
    with a party hat, DoctorArt.drawDancer), then the beat changes to a DABKE in warm wedding lights (the doctor leads
    twirling a handkerchief, the mug and five wardrobe mugs come in from the left holding hands: step, step, kick,
    STOMP with a floor flash and dust), then fireworks all along the bar. Ahmad's message, in his Lebanese Arabizi:
    "Aywaaa la2ayte l kabse l serriye 🔒" (the disco, then again over the fireworks). Haptics on the downbeats and
    stomps. Then her mode's bar comes back with the Control Strip (placement 0), unless the system's X put it away.
    WIDTH: it starts at 572 pt (known to fit) or the width that fitted last time (UserDefaults discoWidth), then
    fitDisco widens it to the bar's measured width; if it stops drawing after that (an item too wide is silently left
    out), it goes straight back and logs it. Log: 'disco: five taps', 'disco: on the bar at N pt; the bar is W pt
    wide', 'disco: widened to N pt' / 'too wide', 'disco: done, N frames drawn at W pt', 'disco: over, back to <mode>';
    the trigger logs 'disco: five taps on the mug at x=...'.
    `--disco-now` starts the show 15 s after launch (log-only check).
  - THE DOCTOR BOPS (default since v1.37; `--no-bop` turns it off): while sound plays, the doctor bops with little music notes
    (standing; nodding over her book when studying; swaying with her coffee on a break; not while treating a patient;
    music at night keeps her up). AudioWatch.soundPlaying: the default output 'running somewhere', debounced (on after
    1.5 s, off 3 s after it stops); an app holding the output open while silent can keep her going a little.
    Log: 'audio: sound playing/stopped'. `--fake-sound` pretends sound plays from launch.
  - THE GAMES (default since v1.39; `--no-games` brings back Mug Run alone): the 🎮 mode opens on a GAME MENU (a row of tiles: best score or NEW, a
    brighter rim on the last one played; no timer). Mug Run plays in place with a ‹ item beside it. Germ Smash, Lab Sort
    and Memory take over the WHOLE bar like the disco (placement 1, kFullGameItem) through the BarGame protocol
    (paused, onExit, onTouch, onHaptic, framesDrawn), starting at the disco's saved width (UserDefaults discoWidth, 988 pt
    on her bar) and checked by framesDrawn (fitFullGame). Each has a ‹ in its first 28 pt back to the menu; a greeting, a
    tap on the pill (the system put the bar away) or the system's X (checkFullGame on the 1 s tick, isVisible) also end
    it; a full-bar game never goes idle into the helix and never gets a note on top. Saved: game.<name>.best,
    game.labsort.level/.solved/.best/.board, game.opened.<name>, game.last. `--games-demo` opens every game once by
    itself 15 s after launch (log only). A fourth, Heartbeat (a rhythm game), was tried in v1.38 and dropped (v1.38.1):
    it froze her bar, see the note below; Ahmad did not like it anyway.
  - A FULL-BAR GAME THAT CANNOT TAKE TAPS STRANDS HER (v1.38's Heartbeat): at placement 1 the pill is hidden, so a game
    whose ‹ does nothing leaves only the lid. Its button had NO ACTION: the app built it with `HeartbeatView()`, which
    ran the plain init() every NSButton inherits instead of its own `convenience init(defaults: = .standard)` (Swift
    prefers an exact match to an initializer that needs a default argument), so none of its setup ran: no target, no
    action, still the system's bordered button. Every tap pressed it (the system log shows 'sendActionFrom:' 31 times
    and the delivery 'sendAction:' never) and did nothing. Its preview built it with `defaults:` and never saw it.
    Rules now: give a view a designated init or an explicit `convenience init()`; build views in previews exactly as
    the app does; the app refuses a game view that `gameWiringProblem` (GameHost.swift) finds unwired, and the menu's
    preview checks every game through makeView(). To find this kind of thing on her Mac: `/usr/bin/log show
    --predicate 'process == "LoulouBar" AND eventMessage BEGINSWITH "sendAction"'` (zsh has its own `log`).
  - MOMENTS, EXPLORE, AMBULANCE DASH AND THE FAMILY (default since v1.44; `--no-moments`, `--no-explore`,
    `--no-ambulance`, `--no-family` turn each off). Moments (Moments.swift, MomentTriggers.swift): a few seconds on the
    whole bar for Ahmad's plane note, her screenshots, the charger, 100%, <7% (the cable), secret words, special days,
    and with the family: Sunday lunch (Sun 13:00-14:30), the dabke (her 4th pomodoro of the day), good night
    (22:30-23:30), the mountain trip (Fri 18:00-20:00); lunch and the trip flow into their game when they end on their
    own. Never while anyone touches the bar (BarTouchWatch, MultitouchSupport contact frames), on a call, on the lock
    screen or over something she is using. Explore (✨): Anatomy, Piano, Breathe, Two Cities. The family (FamilyArt.swift:
    Baba, Mama, Ahmad, Loulou, Yasso) adds Coffee Rush, Manakish, Family Photo, Lunch and Mountains to 🎮 (the menu
    slides when crowded). THE IDLE SCREEN with the family rotates house / hospital / house / hospital / helix (the
    house and hospital on the whole bar, the helix beside the Control Strip); a long press pins one (UserDefaults
    idleScreen.kind). It comes after 45 s with nobody touching the Touch Bar WHATEVER is on it (Chrome's video controls
    included: those used to own the bar and the idle never came); a tap gives the bar back to what was there.
    `--fake-hour N` sets the doctor's, the house's and the hospital's clocks (and the greeting's). All animation is 60 fps only while
    something moves, and every cached image is at 2x or more whatever the context reports (v1.41.1's Two Cities was
    pixelated on the real bar because its caches took the 1x a Touch Bar context reports).
  - Going back: every build is archived on her Mac. `bash ~/Documents/loulou/rollback.sh 1.10`
    reinstalls v1.10 (exercised for real on 2026-10-21); with no argument it lists versions.
  - To test the pomodoro quickly without touching the login agent: unload it,
    `open -n -a /Applications/LoulouBar.app --args --placement 0 --greet-seconds 6 --fast`
    (25s focus, 10s break). Restore with pkill -x LoulouBar and launchctl load.
    A reboot also restores normal mode, because the agent's plist is unchanged.

## Self-updates (src/Updater.swift)
Her Mac updates itself from this repo's GitHub Releases, so finished releases reach her in Beirut without ssh
(Tailscale is for tests and debugging). Only her login agent checks and installs (launchd sets
XPC_SERVICE_NAME=ca.loulou.touchbar); a test run started with `open -n -a ... --args ...` never does. A test run of a
version that was just installed does prove it healthy, though (see Health). Every new version is watched for 24 h of
awake time by a separate launchd job, the watchdog, which puts the previous version back if it does not prove itself
in its first 10 minutes or crash-loops after that. That job is registered once, while the laptop is still with Ahmad
(see "The update safety net"), so macOS never shows Layal a Background Items notice when an update goes in.

  - **When**: 2 min after launch, every 3 h, and after a wake if the last check was over 30 min ago. All network,
    file, unpacking, signature and launchctl work is on a private queue; never the main thread.
  - **Check**: `GET /repos/madmalli05/loulou-bar/releases/latest` (drafts and prereleases never come back from it).
    The tag must be `vX.Y[.Z[.W]]` and newer than what runs, and not in `update.badVersions`. The release needs
    exactly `LoulouBar-v<ver>.tar.gz` (50 MB max) and `LoulouBar-v<ver>.tar.gz.sha256`. Both are downloaded into a
    fresh `download-<uuid>` folder in `~/Library/Application Support/LoulouBar/update/`; the token goes only to
    api.github.com, never to the storage host GitHub redirects to.
  - **Verify**: complete download (the size GitHub announced); SHA-256; gzip only, unpacked by `gzip -dc` and cut off
    past 200 MB, then a plain tar whose first entry is LoulouBar.app (tar would otherwise take any compressor under
    `-xzf` and write without limit: a few KB of bzip2 can fill the disk); tar into a fresh `extract-<uuid>` folder
    gives exactly one real `LoulouBar.app`; its signature satisfies
    `identifier "ca.loulou.touchbar" and certificate root = H"4d6cdd...638d"` (Ahmad's identity, build.sh); its sealed
    Info.plist says ca.loulou.touchbar at exactly that version (an old build relabeled as new fails). Work folders are
    always removed, whatever modes tar gave them. A copy goes to `~/Documents/loulou/releases/` so rollback.sh keeps
    working. Log: `update: v<ver> downloaded and verified`. An upload that fails verification is remembered in
    `update.rejected` (`<ver>:<asset id>`) and not downloaded again until Ahmad uploads a new file (a cut connection
    or a full disk is not remembered: it is tried again at the next check).
  - **Staged is not installed yet**: the staged copy (`update/staged/`, with its `release.json`) goes in only while a
    check in this run says it is still exactly the latest release (same version, same upload). Pull the release
    (delete it, or make it a prerelease), re-upload a fixed file, or mark the version bad, and the staged copy is
    dropped at the next check; a 404 (no release at all) drops it too. A copy staged before a restart waits for a check.
  - **Install, at a quiet moment**: nothing running (greeting, disco, moment, full-bar game, Mug Run run, mode switch,
    pomodoro), no camera on, Touch Bar untouched for 10 min, nobody at the Mac for 5 min (or the display asleep), on
    the charger or above 20%, and the watchdog's job loaded (see the safety net). Then: verify the staged copy again,
    write `state.json` (the new version, the previous one and an id for this install: all the watchdog reads), write
    the watchdog's script (`update/watchdog.sh`: always the installing version's code, never the new version's), restart
    the watchdog (`launchctl kickstart -k gui/<uid>/ca.loulou.touchbar.update-watchdog`; a watch of an earlier install
    ends there) and wait until it is actually running (it touches `update/watchdog-up-<ver>` within 15 s; launchd can
    accept a job it never runs: no swap without it), swap the new app into
    `/Applications/LoulouBar.app` atomically (renamex_np RENAME_SWAP: the app is never missing, even on a power cut),
    keep the old one in `update/previous/` (the backup before it is only deleted once the new backup is in place), log
    `update: installed v<ver>, restarting` and exit; launchd starts the new one. A version that fails to install 3
    times (an hour apart) is left alone until a newer release (`update.installFailures`).
  - **The update safety net (one permanent login item)**: the watchdog is one launchd job,
    `~/Library/LaunchAgents/ca.loulou.touchbar.update-watchdog.plist`, byte for byte the same for every version: no
    per-install arguments (it reads `update/state.json`), RunAtLoad (a watch resumes after a reboot), not KeepAlive,
    its program `/bin/bash -p` on `update/watchdog.sh`, its output in `update/watchdog.log`, and LoulouBar named in
    `AssociatedBundleIdentifiers`. Nothing in her session's environment changes what it does (`launchctl setenv`
    reaches every job): `-p` makes bash ignore BASH_ENV, shell functions and SHELLOPTS from the environment, and the
    script takes no path, tool or timing from it (only tools/preview/updater.swift can, by passing `--harness`, which
    launchd never does). At every launch her login agent makes sure of it (off the main thread): it writes the plist
    only if it is missing or its bytes differ (an identical one is never rewritten: that could bring the notice back)
    and bootstraps the job only if `launchctl print` says it is not loaded. At every login it runs once and, with
    nothing to watch, exits at once.
    What Layal sees, once: when the job is first registered, macOS shows a "Background Items Added" notification, and
    System Settings > General > Login Items & Extensions lists the item under "Allow in the Background". macOS ties a
    legacy job to the app named in `AssociatedBundleIdentifiers` only when the job's program and the app share a
    signing team, and /bin/bash (Apple's) and Ahmad's self-signed app (no Team ID) never do: it will most likely be
    listed as **"bash"** (perhaps "from an unidentified developer"), not under LoulouBar, which looks like something to
    switch off. Not checked on a real Mac yet: see the actual notification and entry when you register it (below).
    That happens when Ahmad deploys this version, while the laptop is still with him, and never again with an update.
    Tell her (and whoever helps her tidy her Mac) that this item is LoulouBar's update safety net: leave it on.
    Switched off, it cannot be loaded: the app logs `update: the update safety net is off (Login Items?), updates are
    paused` once per launch, keeps checking and downloading, installs nothing (no failed attempts counted) and never
    touches her running app. Nothing on her screen says so: check from afar (the list below). Switched back on, the
    next check says `the update safety net is back on` and updates resume. If launchd instead keeps listing it but
    never starts it, nothing goes in either: the install's 15 s handshake fails (that does count as a failed attempt,
    3 at most).
  - **Health**: the new version skips the launch greeting (her bar should not greet her out of nowhere), and after
    120 s of awake time with a working main thread writes `update/healthy-<ver>` (`update: v<ver> healthy`). Any run
    of that version does it, a test run with `open -n` included, so testing the new version by hand in the first
    10 minutes does not get it rolled back.
  - **How long a new version is watched: 24 h of awake time after the install** (sleep does not count: the watchdog
    counts its own naps, which stop while the Mac sleeps). First 10 min awake: it looks for the healthy marker every
    5 s; none by then means a rollback. After that, until 24 h awake: one `launchctl print gui/<uid>/ca.loulou.touchbar`
    every 30 s and nothing else (its `runs = N` and its `last exit code = ...` or `last terminating signal = ...`).
  - **What counts as a crash loop**: 5 or more abnormal exits of her login agent within 10 min of awake time. Abnormal:
    killed by a signal other than SIGTERM or SIGKILL (a crash: segmentation fault, abort, a Swift trap) or a non-zero
    exit code; KeepAlive restarts a crashing app every ~10 s, so each look sees the new starts since the last one and
    counts them all when the last exit was a crash. Never counted: exit 0 (the SIGTERM handler, its own restart for an
    update), SIGTERM or SIGKILL (pkill, the deploy scripts, launchctl unload), the agent not loaded or loaded again
    (its run count starts over), and anything in launchctl print's output it cannot read (said once in watchdog.log):
    a false alarm would blacklist a good version for good.
  - **A reboot or a logout in the middle**: the watchdog saves its progress (awake seconds, crash times, which install
    and which copy of the app) to `update/watch-progress` every minute, and RunAtLoad resumes it at the next login. A
    reboot within the first 10 min gives the new version its 10 min again (it needs 120 s of running to prove itself).
    At the end of the 24 h it disarms: `state.json`, `watch-progress` and the marker go; `update/previous/` stays as
    the one manual backup. A newer install during the 24 h simply replaces `state.json` and restarts the watchdog for
    the newer version. The app never deletes those files while a watch may need them.
  - **Rollback (automatic)**: no healthy marker in time, or a crash loop: it checks the kept previous app first
    (`codesign --verify --deep --strict` against Ahmad's requirement, the one every download is held to, and its
    version: a damaged copy, or anything in `previous/` that Ahmad did not sign, is never swapped in; `previous/` and
    `state.json` are only files in her Library), then, right before it stops anything, looks once more that the
    installed app is still exactly the copy it is watching and `state.json` still names this install (an ssh deploy
    landing in those seconds, or a newer install: it stands down without touching anything), and that the login agent
    is still loaded (unloaded meanwhile to test by hand: hands off, as below). Then it unloads the agent, kills
    LoulouBar (SIGKILL if a hung main thread ignored the SIGTERM), swaps the previous app back, `codesign --verify`s it
    against the same requirement, adds the bad version to `update.badVersions` (never installed again), restarts
    ControlStrip (the killed version never released its Control Strip item, as in rollback.sh), appends
    `update: v<ver> not healthy after 10 min awake, rolled back to v<prev>` or `update: v<ver> crash-looped after it
    was healthy (5 crashes within 10 min awake), rolled back to v<prev>` to the app log, loads the agent again and
    disarms. It leaves everything alone if the installed app changes under it (an ssh deploy, even a rebuild of the
    same version), or if the login agent is not loaded when it decides (someone testing by hand; both looked at again
    right before it stops the agent). Not covered: a version that crashes only after its 24 h, or less often than
    5 times in 10 min, is not rolled back automatically: use rollback.sh.

Register the safety net (once, Ahmad, while the laptop is still with you): deploy this version over ssh the usual way.
Its first launch as her login agent writes the watchdog's plist and loads the job, and macOS shows "Background Items
Added" once: be at her Mac, see what the notification and the Login Items entry actually say (most likely "bash", see
the safety net above), and show her: it is LoulouBar's, leave it on. If it does say "bash", decide whether that is
acceptable before the laptop ships. Then check it is loaded:

    launchctl print gui/$(id -u)/ca.loulou.touchbar.update-watchdog | grep -E '^\s(state|runs|last exit code) ='
        # loaded: "state = not running", "runs = 1" (or more), "last exit code = 0" (it ran at load, found nothing
        # to watch). "Could not find service" (exit 113) means not loaded: look in Login Items, then pkill -x LoulouBar.
    grep 'safety net' ~/Library/Logs/LoulouBar.log
        # "update: the update safety net: its plist written, its launchd job loaded (...)" once; never "is off"
    sfltool dumpbtm 2>/dev/null | grep -B8 -A6 update-watchdog
        # how macOS lists it (no sudo needed): "Name:" is what Login Items shows, "Disposition: [enabled, ...]" on
    codesign --verify --deep --strict -R '=identifier "ca.loulou.touchbar" and certificate root = H"4d6cdd609a0571520edb643aac8f41d42d76638d"' /Applications/LoulouBar.app && echo signed by Ahmad
        # the app you deploy becomes the kept copy at the first update, and a rollback puts back only Ahmad's own build

Install the token (once, Ahmad, while her Mac is reachable). Create a **fine-grained** personal access token on
GitHub: Repository access "Only select repositories" -> `madmalli05/loulou-bar`; Repository permissions -> Contents:
**Read-only** (Metadata read-only comes with it); nothing else. Give it the longest expiry GitHub offers and put the
expiry date in your calendar: when it expires her Mac stops updating, and the only sign is one line in her log
(`GitHub refused the token`). Then run this, paste the token, press Enter, then Ctrl-D:

    ssh layalmalli@Layals-MacBook-Pro.local 'umask 077; mkdir -p "$HOME/Library/Application Support/LoulouBar"; cat > "$HOME/Library/Application Support/LoulouBar/github-token"'

That name only resolves on the same network. To renew it once she is in Beirut, run the same thing over Tailscale,
with her Mac's Tailscale name in place of `Layals-MacBook-Pro.local` (for example `ssh layalmalli@<her-tailscale-name> '...'`).

The app refuses a token file that is missing, not hers, a symlink, or readable by anyone else (mode must be 600 or
400), says so once in the log, and does not check. The token is never logged and never put in a URL.

Publish (on Ahmad's Mac, canonical checkout, branch main, clean tree, VERSION already bumped and committed):

    bash tools/release.sh 1.45 "What's new, in a line"              # builds, verifies, tags v1.45, publishes
    bash tools/release.sh 1.45 "..." --dry-run                      # everything but the tag and the release
    bash tools/release.sh 1.45.1 "try this first" --prerelease      # a prerelease: never reaches her Mac

It refuses a version not greater than the latest tag, a VERSION file that disagrees, a dirty tree, another branch,
and a build not signed by Ahmad's identity (build.sh's ad-hoc fallback on another Mac), and checks the tarball the way
her Mac will. Outputs `LoulouBar-v<ver>.tar.gz` and `.sha256` in the repo root (git-ignored). A release goes out within
~3 h of her Mac being awake, at the next quiet moment. To pull a release that has not gone in yet, delete it or make it
a prerelease: a staged copy is dropped at her next check.

On her Mac (over Tailscale):

    defaults write ca.loulou.touchbar updatesPaused -bool YES      # stop checks and installs; NO resumes them at the
                                                                   # next check (no restart needed)
    defaults write ca.loulou.touchbar update.fastOnce -bool YES    # test hook, one shot: at the next launch, check
                                                                   # after 15 s and install as soon as nothing runs
                                                                   # (only for what that first check finds)
    pkill -x LoulouBar                                             # restart the app (KeepAlive starts it again)
    defaults delete ca.loulou.touchbar update.badVersions          # forget versions the watchdog rolled back
    defaults delete ca.loulou.touchbar update.rejected             # try a refused upload again
    defaults delete ca.loulou.touchbar update.installFailures      # try a version that failed to install again
    grep ' update: ' ~/Library/Logs/LoulouBar.log                  # what the updater did
    cat ~/Library/Application\ Support/LoulouBar/update/watchdog.log   # what the watchdog did
    cat ~/Library/Application\ Support/LoulouBar/update/state.json     # what it is watching (no file: nothing)
    launchctl print gui/$(id -u)/ca.loulou.touchbar.update-watchdog | grep -E '^\s(state|runs|last exit code) ='
    grep 'update safety net' ~/Library/Logs/LoulouBar.log | tail -1   # "is off (Login Items?), updates are paused": she
                                                                   # switched it off in Login Items (nothing on her
                                                                   # screen says so); on again there, updates resume
                                                                   # at the next check
    sfltool dumpbtm 2>/dev/null | grep -B8 -A6 update-watchdog     # its Login Items entry: Disposition [enabled, ...]
                                                                   # on, [disabled, ...] switched off
    bash ~/Documents/loulou/rollback.sh 1.44                       # manual rollback still works (pause first, or
                                                                   # the next check reinstalls the latest)

Manual work in the 24 h after an install: a test run of the new version proves it healthy; unloading the agent,
pkill and the deploy scripts never count as crashes; and the watchdog stands down if the app is replaced or the agent
is unloaded when it decides (both looked at again right before it would stop the agent). To be sure, stand the watch
down first (it stops at its next look, within 30 s; leave the job itself alone: the app would only register it again
at its next launch):

    rm -f ~/Library/Application\ Support/LoulouBar/update/state.json

Test the rollback on her Mac once, before relying on it (it has only run against shims): publish a throwaway release
(say v1.45.1 of the same code), then over Tailscale

    defaults write ca.loulou.touchbar update.failHealthOnce -bool YES   # one shot: the next just-installed version
    defaults write ca.loulou.touchbar update.fastOnce -bool YES         # will NOT report healthy
    pkill -x LoulouBar

It installs within a minute, never reports healthy, and ~10 min later the watchdog puts the previous version back
(`rolled back to v...` in the app log; the bar and its Control Strip working). Then
`defaults delete ca.loulou.touchbar update.badVersions` and publish the next real release above the throwaway one.
The crash-loop half has run against launchctl print's real layout (checked on Ahmad's Mac) but only through shims.

`--no-update` in the agent's arguments also turns checks off. The health check of a just-installed version runs
even when paused, so a pause never makes the watchdog roll back a good version, and the safety net is made sure of
at every launch either way (a watch may be running).

## Uninstall
It unloads the login agent first, then boots out and removes the update watchdog's job, then the app and its data.
    bash ~/Documents/loulou/uninstall-touchbar.sh          # dry run
    bash ~/Documents/loulou/uninstall-touchbar.sh --yes    # actually remove
