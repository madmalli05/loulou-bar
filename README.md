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

## Data she can edit
    ~/Documents/loulou/deadlines.txt    one per line: YYYY-MM-DD  Title
                                        picked up live, no restart needed
    ~/Documents/loulou/power-log.tsv    auto-written on every mains/battery flip

## Modes
    books     pomodoro, 25/5, trackpad haptics at phase end
    calendar  deadline horizon, 30-day axis, tap cycles the label
    pill      weight slider + dose readout (STUDY AID ONLY - not a clinical tool)
    tube      lab reference scrubber, lookup only
    globe     power, clock, greeting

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
  - Known trade-off: the Control Strip pill costs the frontmost app ~45pt, which
    can squeeze Safari's tab scrubber when a media player is also showing.
  - Do NOT call Process.waitUntilExit() (or anything else that spins the run
    loop) on the main thread while a bar is being presented. AppKit's Touch Bar
    code runs re-entrantly and aborts with "collection mutated while being
    enumerated". Read the battery via IOKit, not pmset.
  - The X at the esc position is drawn by macOS. The app is never told when it
    is pressed, so never trust isPresented to mean "our bar is on screen".
  - Restarting ControlStrip immediately before launching the app makes the
    app's first Touch Bar call block for ~30s. A normal deploy does not need
    it: the SIGTERM handler releases the Control Strip slot cleanly.
  - ~/Library/Logs/LoulouBar.log records launch, bar open/close and moon
    shown/hidden. Read it before guessing from photos.
  - 'shutdown stall' reports after a restart are normal macOS behaviour: they
    list whatever was still running 2s in (DriverKit drivers, duetexpertd).
    Decode with:  spindump -i <file> -o out.txt

## Uninstall
    bash ~/Documents/loulou/uninstall-touchbar.sh          # dry run
    bash ~/Documents/loulou/uninstall-touchbar.sh --yes    # actually remove
