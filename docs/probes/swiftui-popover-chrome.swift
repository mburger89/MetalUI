import AppKit
import SwiftUI

// SwiftUI probe: what padding and corner radius a macOS `.popover` gives its content, and whether
// `presentationCornerRadius(_:)`, `presentationBackground` or `presentationCompactAdaptation` change either
// (Bismuth request, record 532).
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc -swift-version 5 docs/probes/swiftui-popover-chrome.swift -o /tmp/popover-chrome
//   /tmp/popover-chrome /tmp/popover-chrome-out     # optional: a folder for the window captures
//
// THE INSTRUMENT. A window hosts a button with `.popover(isPresented:arrowEdge: .bottom)`. The content is a 100 x 50
// `Color.red`, which reports its frame and safe area. After opening, the `_NSPopoverWindow` is found and printed: its
// size, `NSPopover.contentSize`, the content view's frame and every view's frame, layer corner radius and mask. The
// window is captured by id (`screencapture -x -o -a -l`, attached windows left out) and the capture's two bottom corners are read: the run of pixels
// with alpha under 128 on the diagonal (d), on the bottom row and on the right column. The arrow is on the top edge, so
// the bottom corners are the panel's own. H0, H1 capture a `.sheet`'s window the same way. POSITIVE CONTROL: E0, `.padding(20)` inside the content, grows the popover
// window by 40 on each axis, so the size instrument sees padding.
//
// RECORDED OUTPUT (2026-12-25, macOS 27.3.1, compiled with -swift-version 5, screen unlocked, run twice, stdout
// byte-identical, exit 0; the view tree and `contentSize` are kept for A0 only, every arm printed the same shape):
//
//   === A0 bare
//     popover window size=(126.0, 76.0)
//     NSPopover.contentSize=(126.0, 76.0) contentView=(0.0, 0.0, 126.0, 76.0)
//     content frame(global)=(13.0, 13.0, 100.0, 50.0) safeArea=(t 13.0, l 13.0, b 13.0, r 13.0)
//     NSPopoverFrame frame=(0.0, 0.0, 126.0, 76.0) masksToBounds material=0
//       NSGlassView frame=(0.0, 0.0, 126.0, 76.0)
//         ContentHolderView frame=(0.0, 0.0, 126.0, 76.0)
//         _NSCoreHostingView frame=(0.0, 0.0, 126.0, 76.0)
//       PopoverHostingView frame=(0.0, 0.0, 126.0, 76.0)
//     image=126x76 panel x=13...112 bottom=62 diagonal BL=6 BR=6 rowInsetsFromBottom=[18, 13, 11, 9, 7, 6, 5, 4, 4, 3, 2, 2, 2, 1, 1, 1, 1, 0]
//   === E0 .padding(20) in content
//     popover window size=(166.0, 116.0)
//     content frame(global)=(33.0, 33.0, 100.0, 50.0) safeArea=(t 0.0, l 0.0, b 0.0, r 0.0)
//     NSPopoverFrame frame=(0.0, 0.0, 166.0, 116.0) masksToBounds material=0
//     image=166x116 panel x=13...152 bottom=102 diagonal BL=6 BR=6 rowInsetsFromBottom=[22, 14, 11, 9, 8, 7, 6, 5, 4, 3, 3, 2, 2, 2, 1, 1, 1, 1]
//   === B0 presentationCornerRadius(40)
//     popover window size=(126.0, 76.0)
//     content frame(global)=(13.0, 13.0, 100.0, 50.0) safeArea=(t 13.0, l 13.0, b 13.0, r 13.0)
//     NSPopoverFrame frame=(0.0, 0.0, 126.0, 76.0) masksToBounds material=0
//     image=126x76 panel x=13...112 bottom=62 diagonal BL=6 BR=6 rowInsetsFromBottom=[18, 13, 11, 9, 7, 6, 5, 4, 4, 3, 2, 2, 2, 1, 1, 1, 1, 0]
//   === B1 presentationCornerRadius(0)
//     popover window size=(126.0, 76.0)
//     content frame(global)=(13.0, 13.0, 100.0, 50.0) safeArea=(t 13.0, l 13.0, b 13.0, r 13.0)
//     NSPopoverFrame frame=(0.0, 0.0, 126.0, 76.0) masksToBounds material=0
//     image=126x76 panel x=13...112 bottom=62 diagonal BL=6 BR=6 rowInsetsFromBottom=[18, 13, 11, 9, 7, 6, 5, 4, 4, 3, 2, 2, 2, 1, 1, 1, 1, 0]
//   === B2 presentationCornerRadius(40), 200x100 content
//     popover window size=(226.0, 126.0)
//     NSPopoverFrame frame=(0.0, 0.0, 226.0, 126.0) masksToBounds material=0
//     image=226x126 panel x=13...212 bottom=112 diagonal BL=6 BR=6 rowInsetsFromBottom=[18, 13, 11, 9, 7, 6, 5, 4, 4, 3, 2, 2, 2, 1, 1, 1, 1, 1]
//   === B3 no radius, 200x100 content
//     popover window size=(226.0, 126.0)
//     NSPopoverFrame frame=(0.0, 0.0, 226.0, 126.0) masksToBounds material=0
//     image=226x126 panel x=13...212 bottom=112 diagonal BL=6 BR=6 rowInsetsFromBottom=[18, 13, 11, 9, 7, 6, 5, 4, 4, 3, 2, 2, 2, 1, 1, 1, 1, 1]
//   === C0 presentationBackground(.green)
//     popover window size=(166.0, 116.0)
//     content frame(global)=(33.0, 33.0, 100.0, 50.0) safeArea=(t 0.0, l 0.0, b 0.0, r 0.0)
//     NSPopoverFrame frame=(0.0, 0.0, 166.0, 116.0) masksToBounds material=0
//     image=166x116 panel x=13...152 bottom=102 diagonal BL=6 BR=6 rowInsetsFromBottom=[18, 13, 11, 9, 7, 6, 5, 4, 4, 3, 2, 2, 2, 1, 1, 1, 1, 1]
//   === C1 presentationBackground(.green) + radius 40
//     popover window size=(166.0, 116.0)
//     content frame(global)=(33.0, 33.0, 100.0, 50.0) safeArea=(t 0.0, l 0.0, b 0.0, r 0.0)
//     NSPopoverFrame frame=(0.0, 0.0, 166.0, 116.0) masksToBounds material=0
//     image=166x116 panel x=13...152 bottom=102 diagonal BL=6 BR=6 rowInsetsFromBottom=[18, 13, 11, 9, 7, 6, 5, 4, 4, 3, 2, 2, 2, 1, 1, 1, 1, 1]
//   === H0 sheet, 200x100
//     sheet window SheetPresentationWindow size=(200.0, 100.0)
//     image=200x100 panel x=0...199 bottom=99 diagonal BL=5 BR=5 rowInsetsFromBottom=[15, 10, 8, 6, 5, 4, 3, 3, 2, 2, 1, 1, 1, 1, 1, 0, 0, 0]
//   === H1 sheet, 200x100, radius 40
//     sheet window SheetPresentationWindow size=(200.0, 100.0)
//     image=200x100 panel x=0...199 bottom=99 diagonal BL=5 BR=5 rowInsetsFromBottom=[15, 10, 8, 6, 5, 4, 3, 3, 2, 2, 1, 1, 1, 1, 1, 0, 0, 0]
//   === D0 presentationCompactAdaptation(.popover)
//     popover window size=(126.0, 76.0)
//     content frame(global)=(13.0, 13.0, 100.0, 50.0) safeArea=(t 13.0, l 13.0, b 13.0, r 13.0)
//     NSPopoverFrame frame=(0.0, 0.0, 126.0, 76.0) masksToBounds material=0
//     image=126x76 panel x=13...112 bottom=62 diagonal BL=6 BR=6 rowInsetsFromBottom=[18, 13, 11, 9, 7, 6, 5, 4, 4, 3, 2, 2, 2, 1, 1, 1, 1, 0]
//   === F0 .ignoresSafeArea() on content
//     popover window size=(126.0, 76.0)
//     content frame(global)=(0.0, 0.0, 100.0, 50.0) safeArea=(t 0.0, l 0.0, b 0.0, r 0.0)
//     NSPopoverFrame frame=(0.0, 0.0, 126.0, 76.0) masksToBounds material=0
//     image=126x76 panel x=13...112 bottom=62 diagonal BL=6 BR=6 rowInsetsFromBottom=[22, 14, 11, 9, 8, 7, 6, 5, 4, 3, 3, 2, 2, 1, 1, 1, 1, 0]
//   === F1 .padding(-7) on content
//     popover window size=(112.0, 62.0)
//     content frame(global)=(6.0, 6.0, 100.0, 50.0) safeArea=(t 6.0, l 6.0, b 6.0, r 6.0)
//     NSPopoverFrame frame=(0.0, 0.0, 112.0, 62.0) masksToBounds material=0
//     image=112x62 panel x=13...98 bottom=48 diagonal BL=5 BR=5 rowInsetsFromBottom=[15, 10, 8, 7, 5, 5, 4, 3, 2, 2, 1, 1, 1, 0, 0, 0, 0, 0]
//   === G0 green, 200x100
//     popover window size=(226.0, 126.0)
//     NSPopoverFrame frame=(0.0, 0.0, 226.0, 126.0) masksToBounds material=0
//     image=226x126 panel x=13...212 bottom=112 diagonal BL=6 BR=6 rowInsetsFromBottom=[18, 13, 11, 9, 7, 6, 5, 4, 4, 3, 2, 2, 2, 1, 1, 1, 1, 1]
//   === G1 green, 200x100, radius 40
//     popover window size=(226.0, 126.0)
//     NSPopoverFrame frame=(0.0, 0.0, 226.0, 126.0) masksToBounds material=0
//     image=226x126 panel x=13...212 bottom=112 diagonal BL=6 BR=6 rowInsetsFromBottom=[18, 13, 11, 9, 7, 6, 5, 4, 4, 3, 2, 2, 2, 1, 1, 1, 1, 1]
//   === G2 green, 200x100, radius 0
//     popover window size=(226.0, 126.0)
//     NSPopoverFrame frame=(0.0, 0.0, 226.0, 126.0) masksToBounds material=0
//     image=226x126 panel x=13...212 bottom=112 diagonal BL=6 BR=6 rowInsetsFromBottom=[18, 13, 11, 9, 7, 6, 5, 4, 4, 3, 2, 2, 2, 1, 1, 1, 1, 1]
//
// READING. The popover window is the content plus 26 on each axis in every arm, and the 13 on each side is the safe area
// the arrow needs on any edge, not padding: in the capture the panel is inset 13 from the window and is exactly the
// content's size (A0: panel x=13...112 for a 100-wide content), so a macOS popover adds NO padding to its content. The
// content is clipped to the panel's rounded corners (A0.png): diagonal inset 6 and a long tail, a continuous corner of
// about 20 pt (read off the capture, not from a layer: `layer.cornerRadius` is 0). `.padding(20)` adds 40 (E0, the
// control). `presentationCornerRadius(40)` and `(0)` change nothing (B0..B3; G0, G1, G2 captures byte-identical), and
// nothing on a sheet either (H0, H1 byte-identical). `presentationBackground` keeps the shape (C0, C1, G0);
// `presentationCompactAdaptation(.popover)` changes nothing (D0). `.padding(-7)` shrinks the panel by 14 (F1): the
// panel follows the content's size whatever it is. MetalUI: record 532.

@MainActor func spin(_ s: Double = 1.2) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory()

final class Model: ObservableObject { @Published var shown = false }
final class Report: @unchecked Sendable { var content = CGRect.zero; var safe = EdgeInsets() }
let report = Report()

struct Content: View {
    var body: some View {
        Color.red.frame(width: 100, height: 50)
            .background(GeometryReader { g -> Color in
                report.content = g.frame(in: .global); report.safe = g.safeAreaInsets; return .clear
            })
    }
}

struct SheetHost<P: View>: View {
    @ObservedObject var m: Model
    let sheet: () -> P
    var body: some View {
        Button("Anchor") {}.sheet(isPresented: $m.shown) { sheet() }.frame(width: 300, height: 200)
    }
}

@MainActor func sheetArm<P: View>(_ name: String, _ sheet: @escaping () -> P) {
    let m = Model()
    let w = NSWindow(contentRect: NSRect(x: 300, y: 500, width: 300, height: 200), styleMask: [.titled],
                     backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.contentView = NSHostingView(rootView: SheetHost(m: m, sheet: sheet))
    w.orderFrontRegardless(); w.makeKey(); spin(0.5)
    m.shown = true; spin(1.5)
    print("=== \(name)")
    if let sw = w.attachedSheet {
        print("  sheet window \("\(type(of: sw))") size=\(sw.frame.size)")
        let path = "\(out)/\(name.prefix(2)).png"
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-a", "-l", "\(sw.windowNumber)", path]
        try! p.run(); p.waitUntilExit()
        print("  \(corners(path))")
    } else { print("  no sheet window") }
    m.shown = false; spin(0.8); w.orderOut(nil); spin(0.3)
}

struct Host<P: View>: View {
    @ObservedObject var m: Model
    let popover: () -> P
    var body: some View {
        Button("Anchor") {}
            .popover(isPresented: $m.shown, arrowEdge: .bottom) { popover() }
            .frame(width: 300, height: 200)
    }
}

@MainActor func dump(_ v: NSView, _ d: Int) {
    let name = "\(type(of: v))".components(separatedBy: "<").first!
    var s = String(repeating: "  ", count: d) + "\(name) frame=\(v.frame)"
    if let l = v.layer {
        if l.cornerRadius != 0 { s += " layer.cornerRadius=\(l.cornerRadius) curve=\(l.cornerCurve.rawValue)" }
        if l.masksToBounds { s += " masksToBounds" }
        if l.mask != nil { s += " mask=\(type(of: l.mask!))" }
    }
    if let e = v as? NSVisualEffectView { s += " material=\(e.material.rawValue)" }
    print(s)
    if d < 4 { for k in v.subviews { dump(k, d + 1) } }
}

func corners(_ path: String) -> String {
    guard let image = NSImage(contentsOfFile: path), let data = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: data) else { return "no capture" }
    let w = rep.pixelsWide, h = rep.pixelsHigh
    func alpha(_ x: Int, _ y: Int) -> Bool { (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 }
    var minX = w, maxX = -1, maxY = -1
    for y in 0..<h { for x in 0..<w where alpha(x, y) { minX = min(minX, x); maxX = max(maxX, x); maxY = max(maxY, y) } }
    guard maxX >= 0 else { return "empty capture \(w)x\(h)" }
    func run(_ start: (Int, Int), _ step: (Int, Int)) -> Int {
        var (x, y) = start; var n = 0
        while x >= 0, x < w, y >= 0, y < h, !alpha(x, y) { x += step.0; y += step.1; n += 1 }
        return n
    }
    var rows: [Int] = []
    for k in 0..<18 where maxY - k >= 0 { rows.append(run((minX, maxY - k), (1, 0))) }
    return "image=\(w)x\(h) panel x=\(minX)...\(maxX) bottom=\(maxY) diagonal BL=\(run((minX, maxY), (1, -1))) "
        + "BR=\(run((maxX, maxY), (-1, -1))) rowInsetsFromBottom=\(rows)"
}

@MainActor func arm<P: View>(_ name: String, _ popover: @escaping () -> P) {
    let m = Model()
    let w = NSWindow(contentRect: NSRect(x: 300, y: 500, width: 300, height: 200), styleMask: [.titled],
                     backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.contentView = NSHostingView(rootView: Host(m: m, popover: popover))
    w.orderFrontRegardless(); w.makeKey(); spin(0.5)
    report.content = .zero; report.safe = EdgeInsets()
    m.shown = true; spin(1.5)
    print("=== \(name)")
    if let pw = NSApp.windows.first(where: { "\(type(of: $0))".contains("Popover") && $0.isVisible }) {
        print("  popover window size=\(pw.frame.size)")
        if let pop = pw.value(forKey: "_popover") as? NSPopover {
            print("  NSPopover.contentSize=\(pop.contentSize) contentView=\(pop.contentViewController!.view.frame)")
        }
        if report.content != .zero { print("  content frame(global)=\(report.content) safeArea=(t \(report.safe.top), l \(report.safe.leading), "
            + "b \(report.safe.bottom), r \(report.safe.trailing))") }
        dump(pw.contentView!.superview ?? pw.contentView!, 1)
        let path = "\(out)/\(name.prefix(2)).png"
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-a", "-l", "\(pw.windowNumber)", path]
        try! p.run(); p.waitUntilExit()
        print("  \(corners(path))")
    } else { print("  no popover window") }
    m.shown = false; spin(0.8); w.orderOut(nil); spin(0.3)
}

MainActor.assumeIsolated {
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
arm("A0 bare") { Content() }
arm("E0 .padding(20) in content") { Content().padding(20) }
arm("B0 presentationCornerRadius(40)") { Content().presentationCornerRadius(40) }
arm("B1 presentationCornerRadius(0)") { Content().presentationCornerRadius(0) }
arm("B2 presentationCornerRadius(40), 200x100 content") { Color.red.frame(width: 200, height: 100).presentationCornerRadius(40) }
arm("B3 no radius, 200x100 content") { Color.red.frame(width: 200, height: 100) }
arm("C0 presentationBackground(.green)") { Content().padding(20).presentationBackground(.green) }
arm("C1 presentationBackground(.green) + radius 40") {
    Content().padding(20).presentationBackground(.green).presentationCornerRadius(40)
}
sheetArm("H0 sheet, 200x100") { Color.green.frame(width: 200, height: 100) }
sheetArm("H1 sheet, 200x100, radius 40") { Color.green.frame(width: 200, height: 100).presentationCornerRadius(40) }
arm("D0 presentationCompactAdaptation(.popover)") { Content().presentationCompactAdaptation(.popover) }
arm("F0 .ignoresSafeArea() on content") { Content().ignoresSafeArea() }
arm("F1 .padding(-7) on content") { Content().padding(-7) }
arm("G0 green, 200x100") { Color.clear.frame(width: 200, height: 100).presentationBackground(.green) }
arm("G1 green, 200x100, radius 40") {
    Color.clear.frame(width: 200, height: 100).presentationBackground(.green).presentationCornerRadius(40)
}
arm("G2 green, 200x100, radius 0") {
    Color.clear.frame(width: 200, height: 100).presentationBackground(.green).presentationCornerRadius(0)
}
}
