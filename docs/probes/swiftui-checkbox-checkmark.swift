// SwiftUI probe: how does the macOS checkbox `Toggle` draw its box and its checkmark? (record 466, ruling `BY-Q`).
// Alloy's Settings page showed MetalUI's on checkbox as a bare accent square. This probe hosts four `.checkbox`
// toggles (off, on, on-disabled, off-disabled) with `.labelsHidden()` in an `NSHostingView`, captures the window at 1x
// (`cacheDisplay` of a hosting view comes back blank), and reads pixels: the box's extent, its fill, its border, and the checkmark as a coverage grid.
//
// HOW TO RUN (compiled form, SA-O; needs an unlocked screen, appkit-screen-lock-state.swift). The probe has two modes
// (`show` opens the window; `read` analyses a capture) and the driver runs both, because an app started by `open`
// cannot capture itself and a plain command-line process is never the active app:
//
//   xcrun swiftc docs/probes/swiftui-checkbox-checkmark.swift -o /tmp/cb-probe && zsh docs/probes/swiftui-checkbox-checkmark.sh /tmp/cb-probe /tmp/cbw
//
// ARMS (each: light and dark, window key and window not key).
//   C1  the box's pixel extent (left, top, width, height) in the hosted view.
//   C2  the fill colour of the box interior (a pixel the mark does not touch), the border colour (the box's edge
//       midpoint), and the outside background, for off and on, enabled and disabled.
//   C3  the box as a grid, one digit per pixel: luminance / 28 (0 black, 9 white).
//   C4  the checkmark's ink: the bounding box of the pixels that differ from the fill, and its colour at the densest pixel.
//
// RECORDED OUTPUT: the block at the end of this file.

import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

struct Row: View {
    var body: some View {
        HStack(spacing: 20) {
            Toggle("", isOn: .constant(false)).labelsHidden()
            Toggle("", isOn: .constant(true)).labelsHidden()
            Toggle("", isOn: .constant(true)).labelsHidden().disabled(true)
            Toggle("", isOn: .constant(false)).labelsHidden().disabled(true)
        }
        .toggleStyle(.checkbox)
        .padding(20)
    }
}

struct Px { var r: Int, g: Int, b: Int
    var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
}

/// `cacheDisplay` of a hosting view comes back blank, and an app started by `open` may not capture itself, so the
/// probe has two modes: `show <light|dark> <key|notkey> <file>` opens the window and writes its number to <file>,
/// then waits; the driver script (below) runs `screencapture -x -o -l <number> out.png` from the shell and the
/// analysis mode, `read <png> <key|notkey>`, prints the arms. Capture is at 1x: one image pixel per point; the
/// title bar is the image's top 28 pixels.
func loadImage(_ path: String) -> NSBitmapImageRep { NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: path)))! }
func px(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> Px {
    let c = rep.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
    return Px(r: Int((c.redComponent * 255).rounded()), g: Int((c.greenComponent * 255).rounded()),
              b: Int((c.blueComponent * 255).rounded()))
}
func dist(_ a: Px, _ b: Px) -> Int { abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) }

@MainActor func show(dark: Bool, key: Bool, file: String) {
    let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 300, height: 80), styleMask: [.titled], backing: .buffered, defer: false)
    let other = NSWindow(contentRect: NSRect(x: 500, y: 100, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let host = NSHostingView(rootView: Row())
    host.frame = NSRect(x: 0, y: 0, width: 300, height: 80)
    window.contentView = host
    other.orderFront(nil)
    if key { window.makeKeyAndOrderFront(nil) } else { window.orderFront(nil); other.makeKeyAndOrderFront(nil) }
    spin(1.0)
    print("setup: key=\(window.isKeyWindow) appActive=\(NSApp.isActive)")
    try! String(window.windowNumber).write(toFile: file, atomically: true, encoding: .utf8)
    spin(4.0)
}

@MainActor func measure(_ rep: NSBitmapImageRep, dark: Bool, key: Bool) {
    let w = rep.pixelsWide, h = rep.pixelsHigh
    let bg = px(rep, 4, h - 6)
    print("== \(dark ? "dark" : "light"), window \(key ? "key" : "not key"): view \(w)x\(h), background \(bg.hex)")
    // The four boxes sit at view x 20 + 36 i, 16 points apart in the capture (a 14-point box with 1 point around it).
    // Find each one's ink extent by scanning a 22x22 window around the expected place for pixels off the background.
    let names = ["off", "on", "on-disabled", "off-disabled"]
    for i in 0..<4 {
        let ex = 20 + 36 * i - 3, ey = 49
        var minX = 99, maxX = -1, minY = 99, maxY = -1
        for y in ey..<(ey + 22) { for x in ex..<(ex + 22) where dist(px(rep, x, y), bg) > 4 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) } }
        let bx = minX, by = minY, bw = maxX - minX + 1, bh = maxY - minY + 1
        let mid = bx + bw / 2, midY = by + bh / 2
        print("C1 \(names[i]): ink extent x \(bx - 20 - 36 * i)..\(maxX - 20 - 36 * i) (view), width \(bw), height \(bh)")
        print("C2 \(names[i]): top-edge \(px(rep, mid, by).hex), 1 in \(px(rep, mid, by + 1).hex), 2 in \(px(rep, mid, by + 2).hex), "
              + "interior corner \(px(rep, bx + 3, by + 3).hex), left-edge \(px(rep, bx, midY).hex), outside \(bg.hex)")
        if i == 1 || i == 2 || (i == 0 && key) {
            let fill = px(rep, bx + 3, by + 3)
            print("C3 \(names[i]) grid: digit = luminance/28, rows top to bottom")
            for y in by...(by + bh - 1) {
                var line = ""
                for x in bx...(bx + bw - 1) { let p = px(rep, x, y); line += String(min(9, (p.r + p.g + p.b) / 3 / 28)) }
                print("   " + line)
            }
            var best = (0, fill); var cx0 = 99, cx1 = -1, cy0 = 99, cy1 = -1
            for y in (by + 3)..<(by + bh - 3) { for x in (bx + 3)..<(bx + bw - 3) {
                let p = px(rep, x, y); let d = dist(p, fill)
                if d > 60 { cx0 = min(cx0, x - bx); cx1 = max(cx1, x - bx); cy0 = min(cy0, y - by); cy1 = max(cy1, y - by) }
                if d > best.0 { best = (d, p) } } }
            print("C4 \(names[i]): fill \(fill.hex); mark x \(cx0)...\(cx1), y \(cy0)...\(cy1) (box-relative), densest \(best.1.hex)")
        }
    }
}

MainActor.assumeIsolated {
    let args = CommandLine.arguments
    if args[1] == "show" {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        spin(0.5)
        show(dark: args[2] == "dark", key: args[3] == "key", file: args[4])
    } else {
        measure(loadImage(args[2]), dark: args[3] == "dark", key: args[4] == "key")
    }
}

// RECORDED OUTPUT (macOS 27.2, 1x display; two runs of the driver below, byte-identical; the driver is
// swiftui-checkbox-checkmark.sh, which launches the compiled probe as a bundle via `open` so the app is active, and
// captures its window with `screencapture -x -o -l`; `light notkey` ran with the app inactive: `setup:` says so).
//
// == light key: setup: key=true appActive=true
// == light, window key: view 164x88, background #FFFFFF
// C1 off: ink extent x 0..15 (view), width 16, height 16
// C2 off: top-edge #EBEBEB, 1 in #EBEBEB, 2 in #EBEBEB, interior corner #EBEBEB, left-edge #EBEBEB, outside #FFFFFF
// C4 off: fill #EBEBEB; mark x 99...-1, y 99...-1 (box-relative), densest #EBEBEB
// C1 on: ink extent x 0..15 (view), width 16, height 16
// C2 on: top-edge #008EFB, 1 in #008EFB, 2 in #008EFB, interior corner #008EFB, left-edge #008EFB, outside #FFFFFF
// C4 on: fill #008EFB; mark x 3...12, y 3...12 (box-relative), densest #FFFFFF
// C1 on-disabled: ink extent x 0..15 (view), width 16, height 16
// C2 on-disabled: top-edge #F1F1F1, 1 in #F0F0F0, 2 in #F0F0F0, interior corner #F0F0F0, left-edge #F1F1F1, outside #FFFFFF
// C4 on-disabled: fill #F0F0F0; mark x 3...12, y 4...12 (box-relative), densest #BDBDBD
// C1 off-disabled: ink extent x -29..15 (view), width 45, height 16
// C2 off-disabled: top-edge #FFFFFF, 1 in #FFFFFF, 2 in #FFFFFF, interior corner #F0F0F0, left-edge #EEEEEE, outside #FFFFFF
// == light notkey: setup: key=false appActive=false
// == light, window not key: view 164x88, background #FFFFFF
// C1 off: ink extent x 0..15 (view), width 16, height 16
// C2 off: top-edge #EBEBEB, 1 in #EBEBEB, 2 in #EBEBEB, interior corner #EBEBEB, left-edge #EBEBEB, outside #FFFFFF
// C1 on: ink extent x 0..15 (view), width 16, height 16
// C2 on: top-edge #E2E2E2, 1 in #E2E2E2, 2 in #E2E2E2, interior corner #E2E2E2, left-edge #E2E2E2, outside #FFFFFF
// C4 on: fill #E2E2E2; mark x 3...12, y 3...12 (box-relative), densest #2C2C2C
// C1 on-disabled: ink extent x 0..15 (view), width 16, height 16
// C2 on-disabled: top-edge #F1F1F1, 1 in #F0F0F0, 2 in #F0F0F0, interior corner #F0F0F0, left-edge #F1F1F1, outside #FFFFFF
// C4 on-disabled: fill #F0F0F0; mark x 3...12, y 4...12 (box-relative), densest #BDBDBD
// C1 off-disabled: ink extent x -29..15 (view), width 45, height 16
// C2 off-disabled: top-edge #FFFFFF, 1 in #FFFFFF, 2 in #FFFFFF, interior corner #F0F0F0, left-edge #EEEEEE, outside #FFFFFF
// == dark key: setup: key=true appActive=true
// == dark, window key: view 164x88, background #292828
// C1 off: ink extent x 0..15 (view), width 16, height 16
// C2 off: top-edge #454444, 1 in #454444, 2 in #454444, interior corner #454444, left-edge #454444, outside #292828
// C4 off: fill #454444; mark x 99...-1, y 99...-1 (box-relative), densest #454444
// C1 on: ink extent x 0..15 (view), width 16, height 16
// C2 on: top-edge #0094FF, 1 in #0094FF, 2 in #0094FF, interior corner #0094FF, left-edge #0094FF, outside #292828
// C4 on: fill #0094FF; mark x 3...12, y 3...12 (box-relative), densest #FFFFFF
// C1 on-disabled: ink extent x 0..15 (view), width 16, height 16
// C2 on-disabled: top-edge #3E3C3C, 1 in #3E3C3C, 2 in #3E3C3C, interior corner #3E3C3C, left-edge #3E3C3C, outside #292828
// C4 on-disabled: fill #3E3C3C; mark x 3...12, y 4...12 (box-relative), densest #757575
// C1 off-disabled: ink extent x -29..15 (view), width 45, height 16
// C2 off-disabled: top-edge #292828, 1 in #292828, 2 in #292828, interior corner #3E3C3C, left-edge #403F3F, outside #292828
// == dark notkey: setup: key=false appActive=true
// == dark, window not key: view 164x88, background #292828
// C1 off: ink extent x 0..15 (view), width 16, height 16
// C2 off: top-edge #454444, 1 in #454444, 2 in #454444, interior corner #454444, left-edge #454444, outside #292828
// C1 on: ink extent x 0..15 (view), width 16, height 16
// C2 on: top-edge #4F4E4E, 1 in #504F4F, 2 in #504F4F, interior corner #504F4F, left-edge #4F4E4E, outside #292828
// C4 on: fill #504F4F; mark x 3...12, y 3...12 (box-relative), densest #E8E7E7
// C1 on-disabled: ink extent x 0..15 (view), width 16, height 16
// C2 on-disabled: top-edge #3E3C3C, 1 in #3E3C3C, 2 in #3E3C3C, interior corner #3E3C3C, left-edge #3E3C3C, outside #292828
// C4 on-disabled: fill #3E3C3C; mark x 3...12, y 4...12 (box-relative), densest #757575
// C1 off-disabled: ink extent x -29..15 (view), width 45, height 16
// C2 off-disabled: top-edge #292828, 1 in #292828, 2 in #292828, interior corner #3E3C3C, left-edge #403F3F, outside #292828
//
// C3, dark, window key, on (digit = luminance / 28; the fill reads 4, white 9):
// C3 on grid: digit = luminance/28, rows top to bottom
//    1134444444444311
//    1344444444444431
//    3444444444444443
//    4444444444454444
//    4444444444697444
//    4444444445897444
//    4444444447984444
//    4445544469954444
//    4448964489744444
//    4447985798444444
//    4444898995444444
//    4444589974444444
//    4444458744444444
//    3444444444444443
//    1344444444444431
//    1134444444444311
//
// READING. The box is 16 x 16 points of flat fill, no border, corner radius about 4: off #EBEBEB (light) / #454444 (dark);
// on, key window: the accent (#008EFB light, #0094FF dark) with a #FFFFFF mark; on, window not key: grey (#E2E2E2 light,
// #504F4F dark) with the primary label colour (#2C2C2C, #E8E7E7); disabled on: #F0F0F0 / #3E3C3C with a dim mark
// (#BDBDBD, #757575). The mark is one stroke through three points, ink x 3...12 and y 3...12 of the box: a short left
// leg down to a low vertex and a long right arm up, round-capped. A least-squares fit of a round-capped stroke to the
// key-window grid (python, in the record) gives, in the 16-point box: (4.05, 8.73) -> (6.81, 11.99) -> (11.69, 4.82),
// width 2.13. Mixed state: not probed (MetalUI has no `Toggle(sources:)`, `BY-` Carried).
