// SwiftUI probe: the colours of a segmented `Picker`'s trough and of a `Slider`'s knob and track, light and dark,
// window key and not key (Bismuth gaps 11 and 12, record 539). Each control is drawn over several backgrounds, so a
// translucent trough shows as such: the window's own, #FFFFFF, #000000 and MetalUI's dark surface #161C2E.
// A #808080 swatch starts every row to check the colour-space conversion. Needs an unlocked screen:
//
//   xcrun swiftc docs/probes/swiftui-control-chrome.swift -o /tmp/cc-probe && zsh docs/probes/swiftui-control-chrome.sh /tmp/cc-probe /tmp/ccw
//
// Rows are 40 pt tall and 300 wide, the control 210 wide from x=60 (1x: one pixel a point). Printed per row: the
// run-length row of pixels through the middle (`x0-x1:#RRGGBB`) and columns at chosen x, the image converted to sRGB.
// RECORDED OUTPUT: the block at the end of this file.

import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func rgb(_ v: Int) -> Color { Color(.sRGB, red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255) }

let width = 300, rowHeight = 40
struct Arm { var name: String; var background: Int?; var slider: Bool; var disabled = false; var tint: Color? = nil }
let backgrounds: [(String, Int?)] = [("window", nil), ("#FFFFFF", 0xFFFFFF), ("#000000", 0), ("#161C2E", 0x161C2E), ("#808080", 0x808080)]
let arms: [Arm] = backgrounds.map { Arm(name: "picker on \($0.0)", background: $0.1, slider: false) }
    + backgrounds.map { Arm(name: "slider on \($0.0)", background: $0.1, slider: true) }
    + [Arm(name: "slider .tint(.purple)", background: nil, slider: true, tint: .purple),
       Arm(name: "slider disabled", background: nil, slider: true, disabled: true)]

struct Row: View {
    var arm: Arm
    var body: some View {
        ZStack(alignment: .leading) {
            if let background = arm.background { rgb(background) } else { Color.clear }
            Rectangle().fill(rgb(0x808080)).frame(width: 16, height: 16).offset(x: 10)
            Group {
                if arm.slider {
                    Slider(value: .constant(0.5))
                } else {
                    Picker("", selection: .constant(0)) { Text("A").tag(0); Text("B").tag(1); Text("C").tag(2) }
                        .pickerStyle(.segmented).labelsHidden()
                }
            }
            .tint(arm.tint).disabled(arm.disabled)
            .frame(width: 210).offset(x: 60)
        }
        .frame(width: CGFloat(width), height: CGFloat(rowHeight))
    }
}
struct Rows: View {
    var body: some View { VStack(spacing: 0) { ForEach(Array(arms.indices), id: \.self) { Row(arm: arms[$0]) } } }
}

struct Px: Equatable { var r: Int, g: Int, b: Int
    var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
}
func px(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> Px {
    let c = rep.colorAt(x: x, y: y)!
    var v = [CGFloat](repeating: 0, count: c.numberOfComponents)
    c.getComponents(&v)     // the file is already sRGB (sips); read the stored components
    return Px(r: Int((v[0] * 255).rounded()), g: Int((v[1] * 255).rounded()), b: Int((v[2] * 255).rounded()))
}
func rle(_ range: Range<Int>, _ pixel: (Int) -> Px) -> String {
    var out: [(Int, Int, Px)] = []
    for i in range {
        let p = pixel(i)
        if let l = out.last, abs(l.2.r - p.r) + abs(l.2.g - p.g) + abs(l.2.b - p.b) <= 2 { out[out.count - 1].1 = i }
        else { out.append((i, i, p)) }
    }
    return out.map { "\($0.0)-\($0.1):\($0.2.hex)" }.joined(separator: " ")
}

@MainActor func show(dark: Bool, key: Bool, file: String) {
    let size = NSRect(x: 100, y: 100, width: width, height: rowHeight * arms.count)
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

@MainActor func measure(_ rep: NSBitmapImageRep) {
    let title = rep.pixelsHigh - rowHeight * arms.count
    print("image \(rep.pixelsWide)x\(rep.pixelsHigh), title \(title)")
    for (i, arm) in arms.enumerated() {
        let top = title + rowHeight * i, mid = top + rowHeight / 2
        print("\(arm.name): swatch \(px(rep, 18, mid).hex)")
        print("  row mid    \(rle(40..<290) { px(rep, $0, mid) })")
        if arm.slider {
            print("  row mid-6  \(rle(40..<290) { px(rep, $0, mid - 6) })")
            for x in [165, 110, 220] { print("  col x=\(x)  \(rle(0..<rowHeight) { px(rep, x, top + $0) })") }
        } else {
            for x in [66, 130, 200] { print("  col x=\(x)  \(rle(0..<rowHeight) { px(rep, x, top + $0) })") }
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
        measure(NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: args[2])))!)
    }
}

// RECORDED OUTPUT (macOS 27.3, 1x 1920x1080, 2026-12-28; two runs of the driver, identical; image converted to sRGB).
// The app was refused activation (`key=false appActive=false` in all four runs), so every run is a NOT-KEY window and
// the `key` and `notkey` rows are identical; record 533's probe has the trough the same key and not key. The knob in a
// key window was not captured here. Rows are summarised from the run-length output (trough = a pixel of an unselected
// segment, thumb = the selected one):
//
//   picker, light: on #FFFFFF trough #ECECEC, thumb #CFCFCF; on #808080 trough #767676; on #161C2E trough #141A2B;
//                  on #000000 invisible (#000000). So the trough is black at about 0.075, translucent.
//   picker, dark:  on the window #242221 trough #343231; on #000000 trough #131313; on #161C2E #282D3E; on #808080
//                  #8A8A8A; on #FFFFFF invisible. White at about 0.075, translucent. 24 pt tall (y 8..31 of 40).
//   slider, light and dark, on every background: knob #FFFFFF, x 155..174 (20 wide), y 12..27 (16 tall), no edge
//                  (one antialiased pixel); light has a soft shadow round it. Disabled and .tint(.purple): knob #FFFFFF.
//   slider track: 6 pt tall (y 17..22). Unfilled: light #E6E6E6 on #FFFFFF, dark #393837 on #242221. Filled (not key):
//                  light #C5C5C5, dark #545453. Disabled: light filled #D6D6D6, dark #474645.
