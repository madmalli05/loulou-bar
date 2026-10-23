import Cocoa
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

// What a frame of each full-bar game really costs the way the bar draws it: the view in a layer-backed window, drawn by
// Core Animation (AppKit records the drawing and plays it into the layer), not into a bitmap the way the stills are.
// Made while chasing v1.38's Heartbeat freeze (it was not the drawing: 3 ms a frame, like the others; its button had
// no action, see gameWiringProblem in GameHost.swift). Kept: a frame cost measured the bar's way.
//   bash tools/preview.sh drawcost /tmp/unused.png

func measure(_ name: String, width: CGFloat = 988, _ make: () -> NSView) {
    let v = make()
    let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: width, height: 30),
                       styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 30))
    root.wantsLayer = true
    win.contentView = root
    v.frame = root.bounds
    root.addSubview(v)
    win.orderFrontRegardless()
    v.needsDisplay = true
    v.displayIfNeeded()
    CATransaction.flush()
    var times: [Double] = []
    for _ in 0..<40 {
        v.needsDisplay = true
        let t0 = CACurrentMediaTime()
        v.displayIfNeeded()
        CATransaction.flush()
        times.append((CACurrentMediaTime() - t0) * 1000)
    }
    times.sort()
    print(String(format: "  %-12@ median %7.2f ms   worst %7.2f ms   (%d frames, layer-backed window, %d pt)",
                 name as NSString, times[times.count / 2], times.last!, times.count, Int(width)))
    win.orderOut(nil)
}

print("one frame through a layer-backed window, title screens:")
measure("Germ Smash") { GermSmashView() }
measure("Lab Sort") { LabSortView() }
measure("Memory") { MemoryView() }
measure("Mug Run", width: 340) { MugRunView() }
