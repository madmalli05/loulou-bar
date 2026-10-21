import Cocoa
import CoreAudio

// ===========================================================================
// Media awareness -- so the moon can step aside when space runs out.
//
// The moon and Apple's Now Playing widget share ONE Control Strip slot --
// they never appear together. While media plays they contend for it, every
// hand-over makes the frontmost app re-lay-out its Touch Bar, and Safari
// intermittently gets that wrong: the tab scrubber collapses to a sliver
// next to empty space. It is NOT a width overflow -- moon + media + a full
// tab scrubber fit fine when the layout settles correctly. So while a
// browser is frontmost and audio is playing, the moon gives the slot up
// entirely, and takes it back once the audio has stopped.
//
// PUBLIC APIs only: CoreAudio's "is the output device running anywhere" and
// NSWorkspace's frontmost app. No MediaRemote, and nothing that polls
// ControlStrip -- v1.2 showed that re-asserting the slot on a timer fights
// Apple's Now Playing widget and breaks Safari.
// ===========================================================================

enum Media {

    /// True if any process is currently doing output on the default device.
    static func isAudioPlaying() -> Bool {
        var dev = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                         &addr, 0, nil, &size, &dev) == noErr,
              dev != 0 else { return false }

        var running: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        addr.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &running) == noErr
        else { return false }
        return running != 0
    }

    /// Browsers whose Touch Bar grows a media scrubber when a page plays.
    private static let browsers: Set<String> = [
        "com.apple.Safari",
        "com.apple.SafariTechnologyPreview",
        "com.google.Chrome",
        "org.mozilla.firefox",
        "company.thebrowser.Browser",   // Arc
        "com.microsoft.edgemac",
        "com.brave.Browser"
    ]

    static func frontmostIsBrowser() -> Bool {
        guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        return browsers.contains(id)
    }
}
