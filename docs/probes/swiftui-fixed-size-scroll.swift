// SwiftUI probe: `ScrollView { page }.frame(maxHeight: H).fixedSize(horizontal: false, vertical: true)`, the idiom for a
// page as tall as its content up to a cap, scrolling past it (peer app MetalCreator). Arms A1..A6 below.
//
// HOW TO RUN (Apple's toolchain; needs a window server):
//
//   /usr/bin/swift docs/probes/swiftui-fixed-size-scroll.swift 2>&1 | grep '^[A-Z][0-9]'
//
// Instrument: an NSHostingView (400x600 content) in a borderless NSWindow; the NSScrollView is found in the hierarchy and
// its frame read in the hosting view's space, y measured from the TOP (flipped when the hosting view is not). `doc` is the
// document view's height, `clip` the clip view's height, `max` is documentView.height - clip.height (what scrolls).
//
// RECORDED OUTPUT (macOS 27.2.1, 2026-11-29, 1x display; swift-driver version: 1.168.6 Apple Swift version 6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1); run three times, stdout byte-identical).
// WHOLE STDOUT (after the grep; the compiler's own noise on stderr dropped):
//
//   A1  120pt page, alone      container=400.0x600.0 scroll origin=(0.0, 240.0) size=400.0x120.0 doc=120.0 clip=120.0 max=0.0
//   A2  900pt page, alone      container=400.0x600.0 scroll origin=(0.0, 150.0) size=400.0x300.0 doc=900.0 clip=300.0 max=600.0
//   A3a 120pt in VStack        container=400.0x600.0 scroll origin=(0.0, 16.0) size=400.0x120.0 doc=120.0 clip=120.0 max=0.0
//   A3b 900pt in VStack        container=400.0x600.0 scroll origin=(0.0, 16.0) size=400.0x300.0 doc=900.0 clip=300.0 max=600.0
//   A4a 120pt NO fixedSize     container=400.0x600.0 scroll origin=(0.0, 150.0) size=400.0x300.0 doc=120.0 clip=300.0 max=0.0
//   A4b 900pt NO fixedSize     container=400.0x600.0 scroll origin=(0.0, 150.0) size=400.0x300.0 doc=900.0 clip=300.0 max=600.0
//   A4c 120pt VStack NO fixed  container=400.0x600.0 scroll origin=(0.0, 16.0) size=400.0x300.0 doc=120.0 clip=300.0 max=0.0
//   A4d 900pt VStack NO fixed  container=400.0x600.0 scroll origin=(0.0, 16.0) size=400.0x300.0 doc=900.0 clip=300.0 max=600.0
//   A5a 120pt fixed->frame     container=400.0x600.0 scroll origin=(0.0, 240.0) size=400.0x120.0 doc=120.0 clip=120.0 max=0.0
//   A5b 900pt fixed->frame     container=400.0x600.0 scroll origin=(0.0, -150.0) size=400.0x900.0 doc=900.0 clip=900.0 max=0.0
//   A6a wrapped text, idiom    container=400.0x600.0 scroll origin=(100.0, 220.0) size=200.0x160.0 doc=160.0 clip=160.0 max=0.0
//   A6b wrapped, 100pt wide ctl container=400.0x600.0 scroll origin=(150.0, 150.0) size=100.0x300.0 doc=320.0 clip=300.0 max=20.0
//   A6c wrapped, fill width 200 container=400.0x600.0 scroll origin=(100.0, 220.0) size=200.0x160.0 doc=160.0 clip=160.0 max=0.0
//   A6d wrapped, fill width 400 container=400.0x600.0 scroll origin=(0.0, 260.0) size=400.0x80.0 doc=80.0 clip=80.0 max=0.0
//
// Instrument note: `h.sizingOptions = []` is needed. With the default options the NSHostingView resizes its window to a
// `fixedSize` view's ideal size, so the container read 400x120 instead of 400x600 (first run, discarded).
//
// READINGS (container 400x600, y from the top, H = 300):
//   A1  120 pt page, idiom: the scroller is 120 tall (content), CENTRED vertically (y 240 = (600-120)/2), not at the top.
//   A2  900 pt page, idiom: 300 tall at y 150 (centred), doc 900, clip 300, so 600 points scroll. Capped, and it scrolls.
//   A3  in VStack(0){Text header; idiom; Spacer}: the scroller is directly under the 16 pt header (y 16, no centring: the
//       stack gives the idiom its ideal height and the Spacer takes the rest); 120 page -> 120 tall, 900 page -> 300 tall.
//   A4  control, no fixedSize: 300 tall in every arm, even for the 120 pt page (doc 120 in a 300 clip). Alone it is
//       centred (y 150), in the stack at y 16. This is what fixedSize changes: A1/A3a (120) against A4a/A4c (300).
//   A5  fixedSize BEFORE frame(maxHeight:): the cap is lost. 120 -> 120 tall (y 240); 900 -> 900 tall at y -150 (clip 900,
//       nothing scrolls, it overflows the container both ways). The frame then reports 300 and centres the 900 child.
//   A6  a wrapped Text at width 200 (A6a): the scroller is 200x160, so the height follows the wrapped text (10 lines of 16),
//       centred at (100, 220). A6c/A6d: with the width framed OUTSIDE (200, 400) the Text wraps to 160 and 80 and the
//       scroller follows, so the proposal's width reaches the content before the height is answered. A6b (control): at 100
//       wide the text wraps to 320, past the cap, and the scroller is 300 with 20 points to scroll.
//
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
var windows: [NSWindow] = []

@MainActor func firstScrollView(_ v: NSView) -> NSScrollView? {
    if let s = v as? NSScrollView { return s }
    for k in v.subviews { if let f = firstScrollView(k) { return f } }
    return nil
}
func f(_ x: CGFloat) -> String { String(format: "%.1f", Double(x)) }
@MainActor func probe<V: View>(_ name: String, _ v: V) {
    let w = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 400, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: v)
    h.sizingOptions = []   // else the window shrinks to a fixedSize view's ideal size and the container is not 400x600
    w.contentView = h
    w.orderFrontRegardless(); h.layoutSubtreeIfNeeded(); spin(0.4); h.layoutSubtreeIfNeeded()
    windows.append(w)
    guard let sv = firstScrollView(h) else { print("\(name) NO SCROLLVIEW (container \(f(h.bounds.width))x\(f(h.bounds.height)))"); return }
    var r = h.convert(sv.bounds, from: sv)
    if !h.isFlipped { r.origin.y = h.bounds.height - r.maxY }
    let doc = sv.documentView?.frame.height ?? -1
    let clip = sv.contentView.bounds.height
    print("\(name) container=\(f(h.bounds.width))x\(f(h.bounds.height)) scroll origin=(\(f(r.minX)), \(f(r.minY))) size=\(f(r.width))x\(f(r.height)) doc=\(f(doc)) clip=\(f(clip)) max=\(f(max(0, doc - clip)))")
}
func page(_ h: CGFloat) -> some View { Color.blue.frame(height: h) }
func wrapped() -> some View {
    Text(String(repeating: "word ", count: 60)).frame(width: 200)
}
let H: CGFloat = 300
@MainActor func run() {
    // A1 (control: no scroll cap needed vs a taller page A2)
    probe("A1  120pt page, alone     ", ScrollView { page(120) }.frame(maxHeight: H).fixedSize(horizontal: false, vertical: true))
    probe("A2  900pt page, alone     ", ScrollView { page(900) }.frame(maxHeight: H).fixedSize(horizontal: false, vertical: true))
    probe("A3a 120pt in VStack       ", VStack(spacing: 0) { Text("header"); ScrollView { page(120) }.frame(maxHeight: H).fixedSize(horizontal: false, vertical: true); Spacer() })
    probe("A3b 900pt in VStack       ", VStack(spacing: 0) { Text("header"); ScrollView { page(900) }.frame(maxHeight: H).fixedSize(horizontal: false, vertical: true); Spacer() })
    probe("A4a 120pt NO fixedSize    ", ScrollView { page(120) }.frame(maxHeight: H))
    probe("A4b 900pt NO fixedSize    ", ScrollView { page(900) }.frame(maxHeight: H))
    probe("A4c 120pt VStack NO fixed ", VStack(spacing: 0) { Text("header"); ScrollView { page(120) }.frame(maxHeight: H); Spacer() })
    probe("A4d 900pt VStack NO fixed ", VStack(spacing: 0) { Text("header"); ScrollView { page(900) }.frame(maxHeight: H); Spacer() })
    probe("A5a 120pt fixed->frame    ", ScrollView { page(120) }.fixedSize(horizontal: false, vertical: true).frame(maxHeight: H))
    probe("A5b 900pt fixed->frame    ", ScrollView { page(900) }.fixedSize(horizontal: false, vertical: true).frame(maxHeight: H))
    probe("A6a wrapped text, idiom   ", ScrollView { wrapped() }.frame(maxHeight: H).fixedSize(horizontal: false, vertical: true))
    probe("A6b wrapped, 100pt wide ctl", ScrollView { Text(String(repeating: "word ", count: 60)).frame(width: 100) }.frame(maxHeight: H).fixedSize(horizontal: false, vertical: true))
    probe("A6c wrapped, fill width 200", ScrollView { Text(String(repeating: "word ", count: 60)) }.frame(maxHeight: 2000).fixedSize(horizontal: false, vertical: true).frame(width: 200))
    probe("A6d wrapped, fill width 400", ScrollView { Text(String(repeating: "word ", count: 60)) }.frame(maxHeight: 2000).fixedSize(horizontal: false, vertical: true).frame(width: 400))
    spin(0.2)
}
MainActor.assumeIsolated { run() }
