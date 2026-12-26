// SwiftUI probe: what does `.tint(_:)` do to a segmented `Picker`'s selected segment and to an on `.checkbox`
// `Toggle`'s box and mark? (record 533; extends `swiftui-checkbox-checkmark.swift` C1-C4, which measured the default
// accent only). Six rows, each a segmented Picker (A/B/C, A selected) beside an on checkbox:
//   T1 no tint   T2 .tint(.purple)   T3 .tint(#BD93F9)   T4 .tint(.yellow)   T5 .accentColor(#BD93F9)
//   N1 a bare NSSegmentedControl with selectedSegmentBezelColor = #BD93F9 (AppKit's own knob), no checkbox.
// A reference swatch (a plain Rectangle of the row's colour) starts each row. A second set of rows, `sweep` (a last
// argument to the driver), tints with 26 colours to find where the selected label and the mark stop being white.
// Each in light and dark, window key and not key. Compiled form (SA-O), needs an unlocked screen:
//
//   xcrun swiftc docs/probes/swiftui-control-tint.swift -o /tmp/ct-probe && zsh docs/probes/swiftui-control-tint.sh /tmp/ct-probe /tmp/ctw
//
// `show` opens the window; `read` analyses the `screencapture -l` of it. 1x: one pixel a point.
// RECORDED OUTPUT: the block at the end of this file. Captured values are in the display's colour space, not sRGB
// (the swatch column reads #BD93F9 as #CAA9FA): compare them with the swatch, or convert to sRGB first.

import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

func rgb(_ v: Int) -> Color { Color(.sRGB, red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255) }
let lilac = rgb(0xBD93F9)
let contentWidth = 280

/// One row: how its tint is written, and the colour of the reference swatch beside it (read back to show what an
/// unshaded fill of that colour captures as).
struct Arm { var name: String; var tint: Color?; var accent: Color? = nil; var bezel = false }

/// The default rows, and `sweep`: many tints, to find where the label and mark stop being white.
let sweep = CommandLine.arguments.last == "sweep"
let greys = [0x505050, 0x707070, 0x808080, 0x909090, 0xA0A0A0, 0xB0B0B0, 0xC0C0C0, 0xD0D0D0, 0xE0E0E0]
let hexes = [0xBD93F9, 0xD0B0FF, 0xFF79C6, 0x50FA7B, 0x8BE9FD, 0xF1FA8C]
let systems: [(String, Color)] = [("red", Color.red), ("orange", Color.orange), ("yellow", Color.yellow),
                                  ("green", Color.green), ("mint", Color.mint), ("teal", Color.teal), ("cyan", Color.cyan),
                                  ("blue", Color.blue), ("indigo", Color.indigo), ("pink", Color.pink), ("brown", Color.brown)]
let defaults: [Arm] = [Arm(name: "T1 none", tint: nil), Arm(name: "T2 purple", tint: Color.purple),
                       Arm(name: "T3 #BD93F9", tint: lilac), Arm(name: "T4 yellow", tint: Color.yellow),
                       Arm(name: "T5 accentColor", tint: nil, accent: lilac),
                       Arm(name: "N1 AppKit bezel", tint: nil, bezel: true)]
let swept: [Arm] = (greys + hexes).map { Arm(name: String(format: "S #%06X", $0), tint: rgb($0)) }
    + systems.map { Arm(name: "S .\($0.0)", tint: $0.1) }
let arms: [Arm] = sweep ? swept : defaults
let rowHeight = sweep ? 28 : 40

struct Bezel: NSViewRepresentable {
    func makeNSView(context: Context) -> NSSegmentedControl {
        let s = NSSegmentedControl(labels: ["A", "B", "C"], trackingMode: .selectOne, target: nil, action: nil)
        s.selectedSegment = 0
        s.selectedSegmentBezelColor = NSColor(srgbRed: 0xBD / 255.0, green: 0x93 / 255.0, blue: 0xF9 / 255.0, alpha: 1)
        return s
    }
    func updateNSView(_ view: NSSegmentedControl, context: Context) {}
}

struct Controls: View {
    var arm: Arm
    var body: some View {
        if arm.bezel {
            Bezel().frame(width: 100).frame(width: CGFloat(contentWidth), height: CGFloat(rowHeight))
        } else {
            HStack(spacing: 20) {
                Rectangle().fill(arm.tint ?? arm.accent ?? .accentColor).frame(width: 16, height: 16)
                Picker("", selection: .constant(0)) { Text("A").tag(0); Text("B").tag(1); Text("C").tag(2) }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                Toggle("", isOn: .constant(true)).toggleStyle(.checkbox).labelsHidden()
            }
            .tint(arm.tint).accentColor(arm.accent)
            .frame(width: CGFloat(contentWidth), height: CGFloat(rowHeight))
        }
    }
}

struct Rows: View {
    var body: some View {
        VStack(spacing: 0) { ForEach(Array(arms.indices), id: \.self) { Controls(arm: arms[$0]) } }
    }
}

struct Px { var r: Int, g: Int, b: Int
    var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
}
func px(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> Px {
    let c = rep.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
    return Px(r: Int((c.redComponent * 255).rounded()), g: Int((c.greenComponent * 255).rounded()),
              b: Int((c.blueComponent * 255).rounded()))
}
func dist(_ a: Px, _ b: Px) -> Int { abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) }
/// The pixel of `xs` x `ys` furthest from `fill`: a label's or a mark's ink.
func densest(_ rep: NSBitmapImageRep, _ xs: ClosedRange<Int>, _ ys: ClosedRange<Int>, from fill: Px) -> Px {
    var best = (0, fill)
    for y in ys { for x in xs { let p = px(rep, x, y); let d = dist(p, fill); if d > best.0 { best = (d, p) } } }
    return best.1
}

@MainActor func show(dark: Bool, key: Bool, file: String) {
    let size = NSRect(x: 100, y: 100, width: contentWidth, height: rowHeight * arms.count)
    let window = NSWindow(contentRect: size, styleMask: [.titled], backing: .buffered, defer: false)
    let other = NSWindow(contentRect: NSRect(x: 600, y: 100, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let host = NSHostingView(rootView: Rows())
    host.frame = NSRect(x: 0, y: 0, width: size.width, height: size.height)
    window.contentView = host
    other.orderFront(nil)
    if key { window.makeKeyAndOrderFront(nil) } else { window.orderFront(nil); other.makeKeyAndOrderFront(nil) }
    spin(1.0)
    print("setup: key=\(window.isKeyWindow) appActive=\(NSApp.isActive)")
    try! String(window.windowNumber).write(toFile: file, atomically: true, encoding: .utf8)
    spin(4.0)
}

/// The accent-filled segment and the box of each row are found by scanning, not assumed: the picker is as wide as
/// its labels and centred.
@MainActor func measure(_ rep: NSBitmapImageRep, dark: Bool, key: Bool) {
    let title = rep.pixelsHigh - rowHeight * arms.count
    let bg = px(rep, 3, title + 3)
    print("== \(dark ? "dark" : "light"), window \(key ? "key" : "not key"): image \(rep.pixelsWide)x\(rep.pixelsHigh), title \(title), background \(bg.hex)")
    for (i, arm) in arms.enumerated() {
        let mid = title + rowHeight * i + rowHeight / 2
        /// The runs of non-background pixels along `y`, as x ranges (gaps under 8 joined).
        func runs(_ y: Int) -> [ClosedRange<Int>] {
            var out: [ClosedRange<Int>] = []
            for x in 2..<(rep.pixelsWide - 2) where dist(px(rep, x, y), bg) > 6 {
                if let last = out.last, x - last.upperBound <= 8 { out[out.count - 1] = last.lowerBound...x } else { out.append(x...x) }
            }
            return out
        }
        let found = runs(mid - 6)
        guard let picker = found.max(by: { $0.count < $1.count }) else { print("\(arm.name): nothing found"); continue }
        let third = picker.count / 3
        let selected = px(rep, picker.lowerBound + 5, mid), unselected = px(rep, picker.lowerBound + third + 5, mid)
        func ink(_ segment: Int, _ fill: Px) -> Px {
            let centre = picker.lowerBound + third * segment + third / 2
            return densest(rep, (centre - 6)...(centre + 6), (mid - 6)...(mid + 6), from: fill)
        }
        var line = "\(arm.name): selected \(selected.hex) text \(ink(0, selected).hex); unselected \(unselected.hex) text \(ink(1, unselected).hex)"
        if !arm.bezel, let box = found.last, box != picker, let swatch = found.first {
            var minY = 999, maxY = -1
            for y in (mid - 10)...(mid + 10) where dist(px(rep, box.lowerBound + box.count / 2, y), bg) > 6 { minY = min(minY, y); maxY = max(maxY, y) }
            let fill = px(rep, box.lowerBound + 3, minY + 3)
            let mark = densest(rep, (box.lowerBound + 3)...(box.upperBound - 3), (minY + 3)...(maxY - 3), from: fill)
            line += "; box \(box.count)x\(maxY - minY + 1) fill \(fill.hex) mark \(mark.hex); swatch \(px(rep, swatch.lowerBound + swatch.count / 2, mid).hex)"
        }
        print(line)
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
        measure(NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: args[2])))!, dark: args[3] == "dark", key: args[4] == "key")
    }
}

// RECORDED OUTPUT (macOS 27.2, 1x, 2026-12-25; two runs of the driver, identical). Pixel values are as captured
// (the display's colour space: the swatch column reads #BD93F9 as #CAA9FA); converted to sRGB with
// `sips --matchTo "sRGB Profile.icc"` the swatches read their nominal values. The segmented picker is as wide as its
// labels (about 102 pt), centred. Default rows, all four states:
//
// == light key: setup: key=true appActive=true
// == light, window key: image 280x272, title 32, background #FFFFFF
// T1 none: selected #008EFB text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #008EFB mark #FFFFFF; swatch #0091FF
// T2 purple: selected #D351E1 text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #D351E1 mark #FFFFFF; swatch #D753E6
// T3 #BD93F9: selected #C6A5F6 text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #C6A5F6 mark #FFFFFF; swatch #CAA9FA
// T4 yellow: selected #FBCF00 text #000000; unselected #F0F0F0 text #303030; box 16x16 fill #FBCF00 mark #000000; swatch #FFD300
// T5 accentColor: selected #008EFB text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #C6A5F6 mark #FFFFFF; swatch #CAA9FA
// N1 AppKit bezel: selected #C6A5F6 text #FFFFFF; unselected #F0F0F0 text #303030
// == light notkey: setup: key=false appActive=true
// == light, window not key: image 280x272, title 32, background #FFFFFF
// T1 none: selected #D8D8D8 text #2B2B2B; unselected #F0F0F0 text #303030; box 16x16 fill #E2E2E2 mark #2C2C2C; swatch #0091FF
// T2 purple: selected #D8D8D8 text #2B2B2B; unselected #F0F0F0 text #303030; box 16x16 fill #E2E2E2 mark #2C2C2C; swatch #D753E6
// T3 #BD93F9: selected #D8D8D8 text #2B2B2B; unselected #F0F0F0 text #303030; box 16x16 fill #E2E2E2 mark #2C2C2C; swatch #CAA9FA
// T4 yellow: selected #D8D8D8 text #2B2B2B; unselected #F0F0F0 text #303030; box 16x16 fill #E2E2E2 mark #2C2C2C; swatch #FFD300
// T5 accentColor: selected #D8D8D8 text #2B2B2B; unselected #F0F0F0 text #303030; box 16x16 fill #E2E2E2 mark #2C2C2C; swatch #CAA9FA
// N1 AppKit bezel: selected #D8D8D8 text #2B2B2B; unselected #F0F0F0 text #303030
// == dark key: setup: key=true appActive=true
// == dark, window key: image 280x272, title 32, background #302F2D
// T1 none: selected #0094FF text #FFFFFF; unselected #444241 text #E6E6E6; box 16x16 fill #0094FF mark #FFFFFF; swatch #0091FF
// T2 purple: selected #E55DF5 text #FFFFFF; unselected #444241 text #E6E6E6; box 16x16 fill #E55DF5 mark #FFFFFF; swatch #E458F5
// T3 #BD93F9: selected #CBABFA text #FFFFFF; unselected #444241 text #E6E6E6; box 16x16 fill #CBABFA mark #FFFFFF; swatch #CAA9FA
// T4 yellow: selected #FFDC00 text #000000; unselected #444241 text #E6E6E6; box 16x16 fill #FFDC00 mark #000000; swatch #FFDB00
// T5 accentColor: selected #0094FF text #FFFFFF; unselected #444241 text #E6E6E6; box 16x16 fill #CBABFA mark #FFFFFF; swatch #CAA9FA
// N1 AppKit bezel: selected #CBABFA text #FFFFFF; unselected #444241 text #E6E6E6
// == dark notkey: setup: key=false appActive=true
// == dark, window not key: image 280x272, title 32, background #302F2D
// T1 none: selected #61605E text #E9E9E9; unselected #444241 text #E6E6E6; box 16x16 fill #545452 mark #E8E8E8; swatch #0091FF
// T2 purple: selected #61605E text #E9E9E9; unselected #444241 text #E6E6E6; box 16x16 fill #545452 mark #E8E8E8; swatch #E458F5
// T3 #BD93F9: selected #61605E text #E9E9E9; unselected #444241 text #E6E6E6; box 16x16 fill #545452 mark #E8E8E8; swatch #CAA9FA
// T4 yellow: selected #61605E text #E9E9E9; unselected #444241 text #E6E6E6; box 16x16 fill #545452 mark #E8E8E8; swatch #FFDB00
// T5 accentColor: selected #61605E text #E9E9E9; unselected #444241 text #E6E6E6; box 16x16 fill #545452 mark #E8E8E8; swatch #CAA9FA
// N1 AppKit bezel: selected #61605E text #E9E9E9; unselected #444241 text #E6E6E6
//
// `sweep`, the two key-window states (every row of the two non-key states is the same grey pill and box):
//
// == light key: setup: key=true appActive=true
// == light, window key: image 280x760, title 32, background #FFFFFF
// S #505050: selected #676767 text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #676767 mark #FFFFFF; swatch #636363
// S #707070: selected #808080 text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #808080 mark #FFFFFF; swatch #838383
// S #808080: selected #909090 text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #909090 mark #FFFFFF; swatch #929292
// S #909090: selected #9E9E9E text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #9E9E9E mark #FFFFFF; swatch #A1A1A1
// S #A0A0A0: selected #ACACAC text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #ACACAC mark #FFFFFF; swatch #B0B0B0
// S #B0B0B0: selected #BABABA text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #BABABA mark #FFFFFF; swatch #BEBEBE
// S #C0C0C0: selected #C7C7C7 text #000000; unselected #F0F0F0 text #303030; box 16x16 fill #C7C7C7 mark #000000; swatch #CBCBCB
// S #D0D0D0: selected #D5D5D5 text #000000; unselected #F0F0F0 text #303030; box 16x16 fill #D5D5D5 mark #000000; swatch #D9D9D9
// S #E0E0E0: selected #E1E1E1 text #000000; unselected #F0F0F0 text #303030; box 16x16 fill #E1E1E1 mark #000000; swatch #E6E6E6
// S #BD93F9: selected #C6A5F6 text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #C6A5F6 mark #FFFFFF; swatch #CAA9FA
// S #D0B0FF: selected #D5BDFA text #000000; unselected #F0F0F0 text #303030; box 16x16 fill #D5BDFA mark #000000; swatch #DAC1FF
// S #FF79C6: selected #FC8FCC text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #FC8FCC mark #FFFFFF; swatch #FF92D0
// S #50FA7B: selected #58F28B text #000000; unselected #F0F0F0 text #303030; box 16x16 fill #58F28B mark #000000; swatch #5AF78E
// S #8BE9FD: selected #96E8F9 text #000000; unselected #F0F0F0 text #303030; box 16x16 fill #96E8F9 mark #000000; swatch #9AEDFE
// S #F1FA8C: selected #EFF499 text #000000; unselected #F0F0F0 text #303030; box 16x16 fill #EFF499 mark #000000; swatch #F4F99D
// S .red: selected #FD4F4B text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #FD4F4B mark #FFFFFF; swatch #FF524C
// S .orange: selected #FC9B32 text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #FC9B32 mark #FFFFFF; swatch #FF9F33
// S .yellow: selected #FBCF00 text #000000; unselected #F0F0F0 text #303030; box 16x16 fill #FBCF00 mark #000000; swatch #FFD300
// S .green: selected #39C96A text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #39C96A mark #FFFFFF; swatch #3ACD6C
// S .mint: selected #00CCBC text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #00CCBC mark #FFFFFF; swatch #00D0C0
// S .teal: selected #00C8D5 text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #00C8D5 mark #FFFFFF; swatch #00CDD9
// S .cyan: selected #00C7E8 text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #00C7E8 mark #FFFFFF; swatch #00CBED
// S .blue: selected #009AFB text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #009AFB mark #FFFFFF; swatch #009DFF
// S .indigo: selected #736FF3 text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #736FF3 mark #FFFFFF; swatch #7571F7
// S .pink: selected #FD4765 text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #FD4765 mark #FFFFFF; swatch #FF4868
// S .brown: selected #B88F6F text #FFFFFF; unselected #F0F0F0 text #303030; box 16x16 fill #B88F6F mark #FFFFFF; swatch #BB9171
// == dark key: setup: key=true appActive=true
// == dark, window key: image 280x760, title 32, background #31302D
// S #505050: selected #676767 text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #676767 mark #FFFFFF; swatch #636363
// S #707070: selected #868686 text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #868686 mark #FFFFFF; swatch #838383
// S #808080: selected #959595 text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #959595 mark #FFFFFF; swatch #929292
// S #909090: selected #A4A4A4 text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #A4A4A4 mark #FFFFFF; swatch #A1A1A1
// S #A0A0A0: selected #B1B1B1 text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #B1B1B1 mark #FFFFFF; swatch #B0B0B0
// S #B0B0B0: selected #BFBFBF text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #BFBFBF mark #FFFFFF; swatch #BEBEBE
// S #C0C0C0: selected #CCCCCC text #000000; unselected #454441 text #E6E6E6; box 16x16 fill #CCCCCC mark #000000; swatch #CBCBCB
// S #D0D0D0: selected #DADADA text #000000; unselected #454441 text #E6E6E6; box 16x16 fill #DADADA mark #000000; swatch #D9D9D9
// S #E0E0E0: selected #E7E7E7 text #000000; unselected #454441 text #E6E6E6; box 16x16 fill #E7E7E7 mark #000000; swatch #E6E6E6
// S #BD93F9: selected #CBABFA text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #CBABFA mark #FFFFFF; swatch #CAA9FA
// S #D0B0FF: selected #DAC2FF text #000000; unselected #454441 text #E6E6E6; box 16x16 fill #DAC2FF mark #000000; swatch #DAC1FF
// S #FF79C6: selected #FF95D1 text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #FF95D1 mark #FFFFFF; swatch #FF92D0
// S #50FA7B: selected #5FF790 text #000000; unselected #454441 text #E6E6E6; box 16x16 fill #5FF790 mark #000000; swatch #5AF78E
// S #8BE9FD: selected #9DEDFE text #000000; unselected #454441 text #E6E6E6; box 16x16 fill #9DEDFE mark #000000; swatch #9AEDFE
// S #F1FA8C: selected #F4F9A0 text #000000; unselected #454441 text #E6E6E6; box 16x16 fill #F4F9A0 mark #000000; swatch #F4F99D
// S .red: selected #FF5F5B text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #FF5F5B mark #FFFFFF; swatch #FF5B56
// S .orange: selected #FFA644 text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #FFA644 mark #FFFFFF; swatch #FFA33D
// S .yellow: selected #FFDC00 text #000000; unselected #454441 text #E6E6E6; box 16x16 fill #FFDC00 mark #000000; swatch #FFDB00
// S .green: selected #3AD66F text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #3AD66F mark #FFFFFF; swatch #32D56B
// S .mint: selected #00DFCF text #000000; unselected #454441 text #E6E6E6; box 16x16 fill #00DFCF mark #000000; swatch #00DFCE
// S .teal: selected #00DAE7 text #000000; unselected #454441 text #E6E6E6; box 16x16 fill #00DAE7 mark #000000; swatch #00D9E6
// S .cyan: selected #4BDCFE text #000000; unselected #454441 text #E6E6E6; box 16x16 fill #4BDCFE mark #000000; swatch #44DBFE
// S .blue: selected #00A7FF text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #00A7FF mark #FFFFFF; swatch #00A5FF
// S .indigo: selected #8397FF text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #8397FF mark #FFFFFF; swatch #8094FF
// S .pink: selected #FF5776 text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #FF5776 mark #FFFFFF; swatch #FF5272
// S .brown: selected #C69E7D text #FFFFFF; unselected #454441 text #E6E6E6; box 16x16 fill #C69E7D mark #FFFFFF; swatch #C59C79
//
// READING. In the key window the selected segment is filled with the tint (`.tint`; the system accent when none) and
// its label is #FFFFFF or #000000; `.accentColor(_:)` reaches the checkbox but NOT the picker. Not key: a grey pill
// (#D8D8D8 light, #61605E dark) for every tint. The box fill equals the pill fill; the mark and the label turn black
// together. In sRGB, the WCAG relative luminance of the tint separates all 52 key-window rows: white up to 0.469
// (dark .green #30D158), black from 0.515 (dark .teal #00D2E0). #BD93F9 is 0.385: SwiftUI draws it WHITE (2.4:1).
