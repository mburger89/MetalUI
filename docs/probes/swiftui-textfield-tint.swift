// SwiftUI probe: what does `.tint(_:)` (and `.accentColor(_:)`) do to the caret, the selection highlight and the
// focus ring of a focused `TextField` (rounded border, `.plain`, vertical) and `TextEditor`, in the key and a non-key
// window, light and dark? (record 541)
//
// Arms: A no tint, B .tint(#BD93F9), C .accentColor(#BD93F9), D .tint(.yellow), E .tint(#BD93F9) with a green
// foregroundStyle, F a green foregroundStyle and no tint. Each control is made first responder in turn; the probe
// prints what AppKit was given (`insertionPointColor`, the insertion indicator's colour, `selectedTextAttributes`) and
// the pixels of a window capture: inside the selection (the text is "MMM" then spaces, all selected) and the caret
// (collapsed at offset 6, the insertion indicator held visible, not blinking).
//
// Compiled form (SA-O), needs an unlocked screen; the driver launches it as a bundle so its window can be key:
//
//   xcrun swiftc docs/probes/swiftui-textfield-tint.swift -o /tmp/tt-probe && zsh docs/probes/swiftui-textfield-tint.sh /tmp/tt-probe /tmp/ttw
//
// RECORDED OUTPUT: the block at the end of this file. Colours from AppKit are converted to sRGB; pixels are read from
// the capture and converted to sRGB.

import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

let lilac = Color(.sRGB, red: 0xBD / 255.0, green: 0x93 / 255.0, blue: 0xF9 / 255.0)
let green = Color(.sRGB, red: 0, green: 0.6, blue: 0)
let sample = "MMM            "

struct Arm { var name: String; var tint: Color? = nil; var accent: Color? = nil; var fore: Color? = nil }
let arms = [Arm(name: "A none"), Arm(name: "B tint lilac", tint: lilac), Arm(name: "C accentColor lilac", accent: lilac),
            Arm(name: "D tint yellow", tint: .yellow), Arm(name: "E tint lilac, green text", tint: lilac, fore: green),
            Arm(name: "F green text", fore: green)]
let kinds = ["rounded", "plain", "vertical", "editor"]

struct Control: View {
    let arm: Arm
    let kind: String
    @State private var text = sample
    var base: some View {
        Group {
            switch kind {
            case "rounded": TextField("", text: $text).textFieldStyle(.roundedBorder)
            case "plain": TextField("", text: $text).textFieldStyle(.plain)
            case "vertical": TextField("", text: $text, axis: .vertical).textFieldStyle(.roundedBorder)
            default: TextEditor(text: $text)
            }
        }
        .frame(width: 160, height: 24)
    }
    var body: some View {
        Group {
            if let fore = arm.fore { base.foregroundStyle(fore) } else { base }
        }
        .tint(arm.tint).accentColor(arm.accent)
    }
}

struct One: View {
    let arm: Arm
    let kind: String
    var body: some View { Control(arm: arm, kind: kind).padding(20) }
}

func hex(_ c: NSColor?) -> String {
    guard let s = c?.usingColorSpace(.sRGB) else { return "nil" }
    func b(_ v: CGFloat) -> Int { Int((v * 255).rounded()) }
    let a = s.alphaComponent < 0.999 ? String(format: " a=%.2f", s.alphaComponent) : ""
    return String(format: "#%02X%02X%02X", b(s.redComponent), b(s.greenComponent), b(s.blueComponent)) + a
}

func find<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
    var out: [T] = []
    if let v = view as? T { out.append(v) }
    for s in view.subviews { out += find(type, in: s) }
    return out
}

/// Asks the driver for a capture of the window and waits for it.
@MainActor func capture(_ window: NSWindow, dir: String, name: String) -> NSBitmapImageRep? {
    let request = dir + "/request", done = dir + "/done"
    try? FileManager.default.removeItem(atPath: done)
    try! "\(window.windowNumber) \(name)".write(toFile: request, atomically: true, encoding: .utf8)
    for _ in 0..<200 {
        spin(0.05)
        if FileManager.default.fileExists(atPath: done) {
            return (try? Data(contentsOf: URL(fileURLWithPath: "\(dir)/\(name).png"))).flatMap { NSBitmapImageRep(data: $0) }
        }
    }
    return nil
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
func densest(_ rep: NSBitmapImageRep, _ r: CGRect, from fill: Px) -> Px {
    var best = (0, fill)
    for y in Int(r.minY)..<Int(r.maxY) { for x in Int(r.minX)..<Int(r.maxX) {
        let p = px(rep, x, y); let d = dist(p, fill); if d > best.0 { best = (d, p) } } }
    return best.1
}

@MainActor func run(dark: Bool, key: Bool, dir: String) {
    let other = NSWindow(contentRect: NSRect(x: 600, y: 100, width: 100, height: 100), styleMask: [.titled],
                         backing: .buffered, defer: false)
    for (i, arm) in arms.enumerated() {
        for kind in kinds {
            let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 200, height: 64), styleMask: [.titled],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let host = NSHostingView(rootView: One(arm: arm, kind: kind))
            window.contentView = host
            window.makeKeyAndOrderFront(nil)
            spin(0.3)
            let fields = find(NSTextField.self, in: host)
            let views = find(NSTextView.self, in: host)
            if let f = fields.first { window.makeFirstResponder(f) } else if let v = views.first { window.makeFirstResponder(v) }
            if !key { other.makeKeyAndOrderFront(nil); window.order(.above, relativeTo: other.windowNumber) }
            spin(0.4)
            guard let editor = window.firstResponder as? NSTextView else {
                print("\(arm.name) \(kind): first responder is \(String(describing: window.firstResponder))"); window.close(); continue
            }
            editor.setSelectedRange(NSRange(location: 0, length: (sample as NSString).length))
            spin(0.3)
            let attributes = editor.selectedTextAttributes
            var given = ""
            editor.effectiveAppearance.performAsCurrentDrawingAppearance {
                given = "insertionPoint \(hex(editor.insertionPointColor)) selectionBg \(hex(attributes[.backgroundColor] as? NSColor))"
                    + " selectionFg \(hex(attributes[.foregroundColor] as? NSColor))"
            }
            let title = window.frame.height - window.contentLayoutRect.height
            let inWindow = editor.convert(editor.visibleRect, to: nil)
            let area = CGRect(x: inWindow.minX, y: title + (window.contentLayoutRect.height - inWindow.maxY),
                              width: inWindow.width, height: inWindow.height).integral
            var line = "\(arm.name) | \(kind) | key=\(window.isKeyWindow) | \(given)"
            if let rep = capture(window, dir: dir, name: "\(i)-\(kind)-sel") {
                // The editor's one line is at the top of its frame; a field's is centred.
                let y = kind == "editor" ? Int(area.minY) + 8 : Int(area.midY)
                line += " | px selection \(px(rep, Int(area.minX) + Int(area.width * 0.3) + 10, y).hex)"
                line += " text \(densest(rep, CGRect(x: area.minX + 2, y: area.minY + 2, width: 24, height: area.height - 4), from: px(rep, Int(area.minX) + 45, y)).hex)"
                // The focus ring: just outside the control's frame (20 points of padding around 160 x 24).
                line += " ring \(px(rep, 100, Int(title) + 19).hex)"
            }
            editor.setSelectedRange(NSRange(location: 6, length: 0))
            editor.updateInsertionPointStateAndRestartTimer(true)
            spin(0.3)
            let indicators = find(NSTextInsertionIndicator.self, in: host.superview ?? host)
            // What AppKit would show (0 automatic, 1 hidden, 2 visible), before the probe holds it visible.
            let modes = indicators.map { String($0.displayMode.rawValue) }.joined(separator: ",")
            if key { for indicator in indicators { indicator.displayMode = .visible } }
            var colours = ""
            editor.effectiveAppearance.performAsCurrentDrawingAppearance {
                colours = indicators.map { hex($0.color) }.joined(separator: ",")
            }
            line += " | indicator [\(colours)] mode [\(modes)]"
            if let rep = capture(window, dir: dir, name: "\(i)-\(kind)-caret") {
                // The caret: the column right of the three letters, among blank spaces, furthest from the background.
                let right = CGRect(x: area.minX + 39, y: area.minY + 3, width: 30,
                                   height: kind == "editor" ? 11 : area.height - 6)
                let bg = px(rep, Int(area.maxX) - 6, kind == "editor" ? Int(area.minY) + 8 : Int(area.midY))
                line += " px bg \(bg.hex) caret \(densest(rep, right, from: bg).hex)"
            }
            print(line)
            window.close()
            other.orderOut(nil)
        }
    }
}

MainActor.assumeIsolated {
    let args = CommandLine.arguments
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    spin(0.8)
    print("== \(args[1]), window \(args[2]): appActive=\(NSApp.isActive)")
    run(dark: args[1] == "dark", key: args[2] == "key", dir: args[3])
    try! "".write(toFile: args[3] + "/finished", atomically: true, encoding: .utf8)
}

// RECORDED OUTPUT (macOS 27.3, 1x, 2026-12-28). Pixels are as captured (display colour space).
//
// KEY WINDOW: one run with the screen unlocked (appActive=true). That run used an earlier version of this probe whose
// pixel sample for the editor's selection fell below its one line, and whose `.plain` caret sample touched the "MMM"
// glyphs (those two pixel columns read the background or the text colour there; zoomed captures show a tinted caret).
// The colours AppKit reports (`insertionPoint`, `selectionBg`) are the measurement; all three runs agree on them.
//
// == light, window key: appActive=true
// A none | rounded | key=true | insertionPoint #007AFF selectionBg #B3D7FF selectionFg nil | px selection #BFDFFF text #242C34 ring #88B9F3 | indicator [#007AFF] px bg #FFFFFF caret #0091FF
// A none | plain | key=true | insertionPoint #007AFF selectionBg #B3D7FF selectionFg nil | px selection #BFDFFF text #242C34 ring #FFFFFF | indicator [#007AFF] px bg #FFFFFF caret #343434
// A none | vertical | key=true | insertionPoint #007AFF selectionBg #B3D7FF selectionFg nil | px selection #BFDFFF text #242C34 ring #88B9F3 | indicator [#007AFF] px bg #FFFFFF caret #0091FF
// A none | editor | key=true | insertionPoint #007AFF selectionBg #B3D7FF selectionFg nil | px selection #FFFFFF text #000000 ring #FFFFFF | indicator [#007AFF] px bg #FFFFFF caret #0091FF
// B tint lilac | rounded | key=true | insertionPoint #BD93F9 selectionBg #EBDFFD selectionFg nil | px selection #EFE6FD text #302E34 ring #88B9F3 | indicator [#BD93F9] px bg #FFFFFF caret #CAA9FA
// B tint lilac | plain | key=true | insertionPoint #BD93F9 selectionBg #EBDFFD selectionFg nil | px selection #EFE6FD text #302E34 ring #FFFFFF | indicator [#BD93F9] px bg #FFFFFF caret #343434
// B tint lilac | vertical | key=true | insertionPoint #BD93F9 selectionBg #EBDFFD selectionFg nil | px selection #EFE6FD text #302E34 ring #88B9F3 | indicator [#BD93F9] px bg #FFFFFF caret #CAA9FA
// B tint lilac | editor | key=true | insertionPoint #BD93F9 selectionBg #EBDFFD selectionFg nil | px selection #FFFFFF text #000000 ring #FFFFFF | indicator [#BD93F9] px bg #FFFFFF caret #CAA9FA
// C accentColor lilac | rounded | key=true | insertionPoint #BD93F9 selectionBg #EBDFFD selectionFg nil | px selection #EFE6FD text #302E34 ring #88B9F3 | indicator [#BD93F9] px bg #FFFFFF caret #CAA9FA
// C accentColor lilac | plain | key=true | insertionPoint #BD93F9 selectionBg #EBDFFD selectionFg nil | px selection #EFE6FD text #302E34 ring #FFFFFF | indicator [#BD93F9] px bg #FFFFFF caret #343434
// C accentColor lilac | vertical | key=true | insertionPoint #BD93F9 selectionBg #EBDFFD selectionFg nil | px selection #EFE6FD text #302E34 ring #88B9F3 | indicator [#BD93F9] px bg #FFFFFF caret #CAA9FA
// C accentColor lilac | editor | key=true | insertionPoint #BD93F9 selectionBg #EBDFFD selectionFg nil | px selection #FFFFFF text #000000 ring #FFFFFF | indicator [#BD93F9] px bg #FFFFFF caret #CAA9FA
// D tint yellow | rounded | key=true | insertionPoint #FFCC00 selectionBg #FFF0B3 selectionFg nil | px selection #FFF2C0 text #343124 ring #88B9F3 | indicator [#FFCC00] px bg #FFFFFF caret #FFD300
// D tint yellow | plain | key=true | insertionPoint #FFCC00 selectionBg #FFF0B3 selectionFg nil | px selection #FFF2C0 text #343124 ring #FFFFFF | indicator [#FFCC00] px bg #FFFFFF caret #343434
// D tint yellow | vertical | key=true | insertionPoint #FFCC00 selectionBg #FFF0B3 selectionFg nil | px selection #FFF2C0 text #343124 ring #88B9F3 | indicator [#FFCC00] px bg #FFFFFF caret #FFD300
// D tint yellow | editor | key=true | insertionPoint #FFCC00 selectionBg #FFF0B3 selectionFg nil | px selection #FFFFFF text #000000 ring #FFFFFF | indicator [#FFCC00] px bg #FFFFFF caret #FFD300
// E tint lilac, green text | rounded | key=true | insertionPoint #BD93F9 selectionBg #EBDFFD selectionFg nil | px selection #EFE6FD text #00A500 ring #88B9F3 | indicator [#BD93F9] px bg #FFFFFF caret #CAA9FA
// E tint lilac, green text | plain | key=true | insertionPoint #BD93F9 selectionBg #EBDFFD selectionFg nil | px selection #EFE6FD text #00A500 ring #FFFFFF | indicator [#BD93F9] px bg #FFFFFF caret #00A500
// E tint lilac, green text | vertical | key=true | insertionPoint #BD93F9 selectionBg #EBDFFD selectionFg nil | px selection #EFE6FD text #00A500 ring #88B9F3 | indicator [#BD93F9] px bg #FFFFFF caret #CAA9FA
// E tint lilac, green text | editor | key=true | insertionPoint #BD93F9 selectionBg #EBDFFD selectionFg nil | px selection #FFFFFF text #00A500 ring #FFFFFF | indicator [#BD93F9] px bg #FFFFFF caret #CAA9FA
// F green text | rounded | key=true | insertionPoint #007AFF selectionBg #B3D7FF selectionFg nil | px selection #BFDFFF text #00A500 ring #88B9F3 | indicator [#007AFF] px bg #FFFFFF caret #0091FF
// F green text | plain | key=true | insertionPoint #007AFF selectionBg #B3D7FF selectionFg nil | px selection #BFDFFF text #00A500 ring #FFFFFF | indicator [#007AFF] px bg #FFFFFF caret #00A500
// F green text | vertical | key=true | insertionPoint #007AFF selectionBg #B3D7FF selectionFg nil | px selection #BFDFFF text #00A500 ring #88B9F3 | indicator [#007AFF] px bg #FFFFFF caret #0091FF
// F green text | editor | key=true | insertionPoint #007AFF selectionBg #B3D7FF selectionFg nil | px selection #FFFFFF text #00A500 ring #FFFFFF | indicator [#007AFF] px bg #FFFFFF caret #0091FF
// == dark, window key: appActive=true
// A none | rounded | key=true | insertionPoint #007AFF selectionBg #3F638B selectionFg nil | px selection #4F779D text #E8ECF1 ring #2C80A6 | indicator [#007AFF] px bg #202020 caret #0091FF
// A none | plain | key=true | insertionPoint #007AFF selectionBg #3F638B selectionFg nil | px selection #4F779D text #E8ECF1 ring #302F2D | indicator [#007AFF] px bg #302F2D caret #E4E4E4
// A none | vertical | key=true | insertionPoint #007AFF selectionBg #3F638B selectionFg nil | px selection #4F779D text #E8ECF1 ring #2C80A6 | indicator [#007AFF] px bg #202020 caret #0091FF
// A none | editor | key=true | insertionPoint #007AFF selectionBg #3F638B selectionFg nil | px selection #282828 text #FFFFFF ring #302F2D | indicator [#007AFF] px bg #282828 caret #0091FF
// B tint lilac | rounded | key=true | insertionPoint #BD93F9 selectionBg #776B89 selectionFg nil | px selection #8A809B text #EEEDF1 ring #2C80A6 | indicator [#BD93F9] px bg #202020 caret #CAA9FA
// B tint lilac | plain | key=true | insertionPoint #BD93F9 selectionBg #776B89 selectionFg nil | px selection #8A809B text #EEEDF1 ring #302F2D | indicator [#BD93F9] px bg #302F2D caret #E4E4E4
// B tint lilac | vertical | key=true | insertionPoint #BD93F9 selectionBg #776B89 selectionFg nil | px selection #8A809B text #EEEDF1 ring #2C80A6 | indicator [#BD93F9] px bg #202020 caret #CAA9FA
// B tint lilac | editor | key=true | insertionPoint #BD93F9 selectionBg #776B89 selectionFg nil | px selection #282828 text #FFFFFF ring #302F2D | indicator [#BD93F9] px bg #282828 caret #CAA9FA
// C accentColor lilac | rounded | key=true | insertionPoint #BD93F9 selectionBg #776B89 selectionFg nil | px selection #8A809B text #EEEDF1 ring #2C80A6 | indicator [#BD93F9] px bg #202020 caret #CAA9FA
// C accentColor lilac | plain | key=true | insertionPoint #BD93F9 selectionBg #776B89 selectionFg nil | px selection #8A809B text #EEEDF1 ring #302F2D | indicator [#BD93F9] px bg #302F2D caret #E4E4E4
// C accentColor lilac | vertical | key=true | insertionPoint #BD93F9 selectionBg #776B89 selectionFg nil | px selection #8A809B text #EEEDF1 ring #2C80A6 | indicator [#BD93F9] px bg #202020 caret #CAA9FA
// C accentColor lilac | editor | key=true | insertionPoint #BD93F9 selectionBg #776B89 selectionFg nil | px selection #282828 text #FFFFFF ring #302F2D | indicator [#BD93F9] px bg #282828 caret #CAA9FA
// D tint yellow | rounded | key=true | insertionPoint #FFD600 selectionBg #8B7F3F selectionFg nil | px selection #9D9050 text #F1EFE8 ring #2C80A6 | indicator [#FFD600] px bg #202020 caret #FFDB00
// D tint yellow | plain | key=true | insertionPoint #FFD600 selectionBg #8B7F3F selectionFg nil | px selection #9D9050 text #F1EFE8 ring #302F2D | indicator [#FFD600] px bg #302F2D caret #E4E4E4
// D tint yellow | vertical | key=true | insertionPoint #FFD600 selectionBg #8B7F3F selectionFg nil | px selection #9D9050 text #F1EFE8 ring #2C80A6 | indicator [#FFD600] px bg #202020 caret #FFDB00
// D tint yellow | editor | key=true | insertionPoint #FFD600 selectionBg #8B7F3F selectionFg nil | px selection #282828 text #FFFFFF ring #302F2D | indicator [#FFD600] px bg #282828 caret #FFDB00
// E tint lilac, green text | rounded | key=true | insertionPoint #BD93F9 selectionBg #776B89 selectionFg nil | px selection #8A809B text #00A500 ring #2C80A6 | indicator [#BD93F9] px bg #202020 caret #CAA9FA
// E tint lilac, green text | plain | key=true | insertionPoint #BD93F9 selectionBg #776B89 selectionFg nil | px selection #8A809B text #00A500 ring #302F2D | indicator [#BD93F9] px bg #302F2D caret #CAA9FA
// E tint lilac, green text | vertical | key=true | insertionPoint #BD93F9 selectionBg #776B89 selectionFg nil | px selection #8A809B text #00A500 ring #2C80A6 | indicator [#BD93F9] px bg #202020 caret #CAA9FA
// E tint lilac, green text | editor | key=true | insertionPoint #BD93F9 selectionBg #776B89 selectionFg nil | px selection #282828 text #8A809B ring #302F2D | indicator [#BD93F9] px bg #282828 caret #CAA9FA
// F green text | rounded | key=true | insertionPoint #007AFF selectionBg #3F638B selectionFg nil | px selection #4F779D text #00A500 ring #2C80A6 | indicator [#007AFF] px bg #202020 caret #0091FF
// F green text | plain | key=true | insertionPoint #007AFF selectionBg #3F638B selectionFg nil | px selection #4F779D text #00A500 ring #302F2D | indicator [#007AFF] px bg #302F2D caret #0091FF
// F green text | vertical | key=true | insertionPoint #007AFF selectionBg #3F638B selectionFg nil | px selection #4F779D text #00A500 ring #2C80A6 | indicator [#007AFF] px bg #202020 caret #0091FF
// F green text | editor | key=true | insertionPoint #007AFF selectionBg #3F638B selectionFg nil | px selection #282828 text #4F779D ring #302F2D | indicator [#007AFF] px bg #282828 caret #0091FF
//
// NOT KEY: the current probe, two runs, identical (`cmp`). The screen had locked, so no window could become key
// (appActive=false in all four modes); every window reads as below. Light, then dark, arms A and D; B, C, E and F
// read the same selection pixel and no indicator. The `.editor` rows settle it: no insertion indicator, so no caret,
// and the same neutral selection (#E3E3E3 light, #585858 dark, the system's unemphasized #DCDCDC / #464646).
//
// == light, window notkey: appActive=false
// A none | rounded | key=false | insertionPoint #007AFF selectionBg #B3D7FF selectionFg nil | px selection #E3E3E3 text #2D2D2D ring #EFEFEF | indicator [] mode [] px bg #FFFFFF caret #FFFFFF
// A none | plain | key=false | insertionPoint #007AFF selectionBg #B3D7FF selectionFg nil | px selection #E3E3E3 text #2D2D2D ring #FFFFFF | indicator [] mode [] px bg #FFFFFF caret #FFFFFF
// A none | vertical | key=false | insertionPoint #007AFF selectionBg #B3D7FF selectionFg nil | px selection #E3E3E3 text #2D2D2D ring #EFEFEF | indicator [] mode [] px bg #FFFFFF caret #FFFFFF
// A none | editor | key=false | insertionPoint #007AFF selectionBg #B3D7FF selectionFg nil | px selection #E3E3E3 text #000000 ring #FFFFFF | indicator [] mode [] px bg #FFFFFF caret #FFFFFF
// D tint yellow | rounded | key=false | insertionPoint #FFCC00 selectionBg #FFF0B3 selectionFg nil | px selection #E3E3E3 text #2D2D2D ring #EFEFEF | indicator [] mode [] px bg #FFFFFF caret #FFFFFF
// D tint yellow | plain | key=false | insertionPoint #FFCC00 selectionBg #FFF0B3 selectionFg nil | px selection #E3E3E3 text #2D2D2D ring #FFFFFF | indicator [] mode [] px bg #FFFFFF caret #FFFFFF
// D tint yellow | vertical | key=false | insertionPoint #FFCC00 selectionBg #FFF0B3 selectionFg nil | px selection #E3E3E3 text #2D2D2D ring #EFEFEF | indicator [] mode [] px bg #FFFFFF caret #FFFFFF
// D tint yellow | editor | key=false | insertionPoint #FFCC00 selectionBg #FFF0B3 selectionFg nil | px selection #E3E3E3 text #000000 ring #FFFFFF | indicator [] mode [] px bg #FFFFFF caret #FFFFFF
// == dark, window notkey: appActive=false
// A none | rounded | key=false | insertionPoint #007AFF selectionBg #3F638B selectionFg nil | px selection #585858 text #E9E9E9 ring #3C3B3B | indicator [] mode [] px bg #202020 caret #202020
// A none | plain | key=false | insertionPoint #007AFF selectionBg #3F638B selectionFg nil | px selection #585858 text #E9E9E9 ring #302F2F | indicator [] mode [] px bg #302F2F caret #302F2F
// A none | vertical | key=false | insertionPoint #007AFF selectionBg #3F638B selectionFg nil | px selection #585858 text #E9E9E9 ring #3C3B3B | indicator [] mode [] px bg #202020 caret #202020
// A none | editor | key=false | insertionPoint #007AFF selectionBg #3F638B selectionFg nil | px selection #585858 text #FFFFFF ring #302F2F | indicator [] mode [] px bg #282828 caret #282828
// D tint yellow | rounded | key=false | insertionPoint #FFD600 selectionBg #8B7F3F selectionFg nil | px selection #585858 text #E9E9E9 ring #3C3B3B | indicator [] mode [] px bg #202020 caret #202020
// D tint yellow | plain | key=false | insertionPoint #FFD600 selectionBg #8B7F3F selectionFg nil | px selection #585858 text #E9E9E9 ring #302F2F | indicator [] mode [] px bg #302F2F caret #302F2F
// D tint yellow | vertical | key=false | insertionPoint #FFD600 selectionBg #8B7F3F selectionFg nil | px selection #585858 text #E9E9E9 ring #3C3B3B | indicator [] mode [] px bg #202020 caret #202020
// D tint yellow | editor | key=false | insertionPoint #FFD600 selectionBg #8B7F3F selectionFg nil | px selection #585858 text #FFFFFF ring #302F2F | indicator [] mode [] px bg #282828 caret #282828
