import Cocoa

// ===========================================================================
// TouchBarBridge
//
// All the private/undocumented Touch Bar plumbing lives here, isolated from
// the app logic, so building bigger customisations later means writing normal
// AppKit code and never touching dlsym again.
//
// Two separate mechanisms, and it matters which you use:
//
//  1. CONTROL STRIP ITEM  -- NSTouchBarItem.addSystemTrayItem(_:)
//     A permanent slot next to brightness/volume. Always visible, but the
//     system clamps its width hard. Good for ONE small indicator or a button
//     that opens something bigger. Do not try to fit real content here.
//
//  2. SYSTEM MODAL BAR    -- NSTouchBar.presentSystemModalTouchBar(...)
//     Takes over the ENTIRE Touch Bar, system-wide, regardless of which app
//     is frontmost. Full ~1000pt width, unlimited items, normal AppKit
//     layout. THIS is where real customisation goes.
//
// Verified present on macOS 27.0.1 (26A434).
// ===========================================================================

enum TouchBarBridge {

    // MARK: - DFRFoundation

    private static let dfr = dlopen(
        "/System/Library/PrivateFrameworks/DFRFoundation.framework/Versions/A/DFRFoundation",
        RTLD_NOW)

    private typealias SetPresenceFn = @convention(c) (NSString, Bool) -> Void
    private typealias SetCloseBoxFn = @convention(c) (Bool) -> Void

    static var isAvailable: Bool { dfr != nil }

    /// Report which pieces of the private surface exist on this macOS build.
    static func capabilities() -> [String: Bool] {
        var caps: [String: Bool] = [:]
        caps["DFRFoundation"] = dfr != nil
        if let h = dfr {
            caps["setControlStripPresence"] = dlsym(h, "DFRElementSetControlStripPresenceForIdentifier") != nil
            caps["setCloseBox"] = dlsym(h, "DFRSystemModalShowsCloseBoxWhenFrontMost") != nil
        }
        let item: AnyObject = NSTouchBarItem.self
        caps["addSystemTrayItem"] = item.responds(to: NSSelectorFromString("addSystemTrayItem:"))
        let bar: AnyObject = NSTouchBar.self
        caps["presentSystemModal"] = bar.responds(to: selPresent)
        caps["dismissSystemModal"] = bar.responds(to: selDismiss)
        caps["minimizeSystemModal"] = bar.responds(to: selMinimize)
        return caps
    }

    // MARK: - 1. Control Strip

    /// Pin a (necessarily small) item permanently into the Control Strip.
    @discardableResult
    static func addToControlStrip(_ item: NSTouchBarItem) -> Bool {
        let sel = NSSelectorFromString("addSystemTrayItem:")
        let cls: AnyObject = NSTouchBarItem.self
        guard cls.responds(to: sel) else { return false }
        _ = cls.perform(sel, with: item)
        return setControlStripPresence(item.identifier, visible: true)
    }

    @discardableResult
    static func setControlStripPresence(_ id: NSTouchBarItem.Identifier, visible: Bool) -> Bool {
        guard let h = dfr,
              let sym = dlsym(h, "DFRElementSetControlStripPresenceForIdentifier") else { return false }
        unsafeBitCast(sym, to: SetPresenceFn.self)(id.rawValue as NSString, visible)
        return true
    }

    /// Whether the system draws an [x] close box on a presented modal bar.
    static func showsCloseBox(_ flag: Bool) {
        guard let h = dfr,
              let sym = dlsym(h, "DFRSystemModalShowsCloseBoxWhenFrontMost") else { return }
        unsafeBitCast(sym, to: SetCloseBoxFn.self)(flag)
    }

    // MARK: - 2. System modal (full width) -- the real canvas

    private static let selPresent  = NSSelectorFromString("presentSystemModalTouchBar:placement:systemTrayItemIdentifier:")
    private static let selDismiss  = NSSelectorFromString("dismissSystemModalTouchBar:")
    private static let selMinimize = NSSelectorFromString("minimizeSystemModalTouchBar:")

    /// Take over the whole Touch Bar. `trayItem` is the Control Strip item it
    /// visually springs from (so the system animates it correctly).
    @discardableResult
    static func presentFullBar(_ touchBar: NSTouchBar,
                               from trayItem: NSTouchBarItem.Identifier,
                               placement: Int64 = 1) -> Bool {
        let cls: AnyClass = NSTouchBar.self
        guard let m = class_getClassMethod(cls, selPresent) else { return false }
        typealias Fn = @convention(c) (AnyClass, Selector, NSTouchBar, Int64, NSString) -> Void
        let fn = unsafeBitCast(method_getImplementation(m), to: Fn.self)
        fn(cls, selPresent, touchBar, placement, trayItem.rawValue as NSString)
        return true
    }

    /// Close the full bar and return to the normal Control Strip.
    @discardableResult
    static func dismissFullBar(_ touchBar: NSTouchBar) -> Bool {
        let cls: AnyObject = NSTouchBar.self
        guard cls.responds(to: selDismiss) else { return false }
        _ = cls.perform(selDismiss, with: touchBar)
        return true
    }

    /// Collapse the full bar back down to its Control Strip representation.
    @discardableResult
    static func minimizeFullBar(_ touchBar: NSTouchBar) -> Bool {
        let cls: AnyObject = NSTouchBar.self
        guard cls.responds(to: selMinimize) else { return false }
        _ = cls.perform(selMinimize, with: touchBar)
        return true
    }
}
