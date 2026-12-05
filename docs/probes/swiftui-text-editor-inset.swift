// SwiftUI probe: where a `TextEditor`'s first glyph and caret sit relative to its frame, and what
// `.contentMargins`, `.padding` and `.scrollContentBackground(.hidden)` do to that (record 468,
// `MD-AA`; divergence 133, the `ED` arms of swiftui-field-chrome.swift measured the view properties
// only, this measures the placement).
//
// QUESTIONS. For a 200x80 `TextEditor` holding "Wg\nsecond line" (and an empty one):
// - G: the first glyph's left and top edge, in the editor's own frame (points, top-left origin), read
//   two ways that must agree: `NSTextView.firstRect(forCharacterRange:)` (AppKit's own answer, to the
//   window and then the host) and the first non-background pixel of a `cacheDisplay` bitmap of the host
//   (text drawn black on the white fill, light appearance).
// - C: where the caret sits in an empty editor (`firstRect(forCharacterRange: {0,0})`).
// - W: the text container's wrapping width (`NSTextView.textContainer.size.width`, line fragment
//   padding), the text view's frame and the scroll view's `contentInsets` / `documentVisibleRect`.
// - F: the text view's font (the "12 pt" claim of divergence 133).
// Arms: E0 default; E1 `.contentMargins(10, for: .scrollContent)`; E2 `.contentMargins(10)` (no
// placement); E3 `.contentMargins(10, for: .scrollIndicators)`; E4 `.contentMargins(.horizontal, 20, for:
// .scrollContent)` and E5 `.contentMargins(.vertical, 7, for: .scrollContent)`; E6 `.padding(10)` before the
// frame; E7 `.scrollContentBackground(.hidden)`; E8 `.textEditorStyle(.plain)`; E9 `.font(.system(size: 13))`.
//
// POSITIVE CONTROL. E1's margin (10) moves the glyph by exactly 10 against E0 if the instrument reads
// placement at all; SEPARATING ARM E6 (padding outside the frame) vs E1 (margin inside the scroller).
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc docs/probes/swiftui-text-editor-inset.swift -o /tmp/ed-inset && /tmp/ed-inset
//
// RECORDED: the block at the foot of this file.

import AppKit
import SwiftUI

@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func f(_ v: CGFloat) -> String {
    let r = (v * 100).rounded() / 100
    return r == r.rounded() ? "\(Int(r))" : String(format: "%.2f", Double(r))
}
func f(_ r: CGRect) -> String { "(\(f(r.minX)), \(f(r.minY)), \(f(r.width)), \(f(r.height)))" }
func f(_ i: NSEdgeInsets) -> String { "t\(f(i.top)) l\(f(i.left)) b\(f(i.bottom)) r\(f(i.right))" }

var windows: [NSWindow] = []
@MainActor func host<V: View>(_ v: V, size: CGSize) -> NSHostingView<V> {
    let w = NSWindow(contentRect: NSRect(x: 100, y: 100, width: size.width, height: size.height),
                     styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.appearance = NSAppearance(named: .aqua)
    let h = NSHostingView(rootView: v)
    h.sizingOptions = []
    w.contentView = h
    w.setContentSize(size)
    w.orderFrontRegardless()
    h.layoutSubtreeIfNeeded()
    spin(0.5)
    windows.append(w)
    return h
}
func walk<T: NSView>(_ v: NSView, _ type: T.Type) -> [T] {
    var out: [T] = []
    if let t = v as? T { out.append(t) }
    for s in v.subviews { out += walk(s, type) }
    return out
}

/// A character range's rect in the HOST's top-left coordinates.
@MainActor func rect(_ t: NSTextView, _ h: NSView, _ r: NSRange) -> CGRect {
    let screen = t.firstRect(forCharacterRange: r, actualRange: nil)
    guard let w = t.window else { return .zero }
    let inWindow = w.convertFromScreen(screen)
    let inHost = h.convert(inWindow, from: nil)
    return h.isFlipped ? inHost : CGRect(x: inHost.minX, y: h.bounds.height - inHost.maxY,
                                          width: inHost.width, height: inHost.height)
}

/// The first non-white pixel (device pixels / scale = points), scanning the host bitmap inside `frame`.
@MainActor func firstInk(_ h: NSView, frame: CGRect) -> String {
    guard let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) else { return "no rep" }
    h.cacheDisplay(in: h.bounds, to: rep)
    let s = CGFloat(rep.pixelsWide) / h.bounds.width
    var minX = Int.max, minY = Int.max
    let x0 = Int((frame.minX * s).rounded()), x1 = Int((frame.maxX * s).rounded())
    let y0 = Int((frame.minY * s).rounded()), y1 = Int((frame.maxY * s).rounded())
    for y in y0..<y1 { for x in x0..<x1 {
        var px = [Int](repeating: 0, count: 4)
        rep.getPixel(&px, atX: x, y: y)
        if px[0] < 128 && px[1] < 128 && px[2] < 128 { minX = min(minX, x); minY = min(minY, y) }
    } }
    if minX == Int.max { return "no ink" }
    return "ink left=\(f(CGFloat(minX) / s - frame.minX)) top=\(f(CGFloat(minY) / s - frame.minY)) scale=\(f(s))"
}

struct Editor<M: View>: View {
    let text: String
    let wrap: (AnyView) -> M
    var body: some View { wrap(AnyView(TextEditor(text: .constant(text)))) }
}

@MainActor func arm<V: View>(_ name: String, text: String = "Wg\nsecond line", _ v: V) {
    let size = CGSize(width: 260, height: 140)
    let h = host(v.frame(width: 260, height: 140, alignment: .topLeading), size: size)
    guard let s = walk(h, NSScrollView.self).first, let t = walk(h, NSTextView.self).first else {
        print("\(name): no scroll/text view"); return
    }
    let sf = h.convert(s.bounds, from: s)
    let sfTop = h.isFlipped ? sf : CGRect(x: sf.minX, y: h.bounds.height - sf.maxY, width: sf.width, height: sf.height)
    let g = rect(t, h, NSRange(location: 0, length: min(1, (t.string as NSString).length)))
    let rel = CGRect(x: g.minX - sfTop.minX, y: g.minY - sfTop.minY, width: g.width, height: g.height)
    print("\(name): editor=\(f(sfTop)) firstRect(rel to editor)=\(f(rel)) \(firstInk(h, frame: sfTop))")
    print("    text frame=\(f(t.frame)) container w=\(f(t.textContainer?.size.width ?? -1)) "
          + "inset=\(f(t.textContainerInset.width))x\(f(t.textContainerInset.height)) "
          + "padding=\(f(t.textContainer?.lineFragmentPadding ?? -1)) font=\(f(t.font?.pointSize ?? -1)) "
          + "contentInsets=\(f(s.contentInsets)) scrollerInsets=\(f(s.scrollerInsets)) "
          + "visible=\(f(s.documentVisibleRect)) autoAdj=\(s.automaticallyAdjustsContentInsets)")
}

@MainActor func run() {
    NSApplication.shared.setActivationPolicy(.accessory)
    let t = "Wg\nsecond line"
    arm("E0 default", TextEditor(text: .constant(t)))
    arm("E1 contentMargins(10, .scrollContent)", TextEditor(text: .constant(t)).contentMargins(10, for: .scrollContent))
    arm("E2 contentMargins(10)", TextEditor(text: .constant(t)).contentMargins(10))
    arm("E3 contentMargins(10, .scrollIndicators)", TextEditor(text: .constant(t)).contentMargins(10, for: .scrollIndicators))
    arm("E4 contentMargins(.horizontal, 20, .scrollContent)",
        TextEditor(text: .constant(t)).contentMargins(.horizontal, 20, for: .scrollContent))
    arm("E5 contentMargins(.vertical, 7, .scrollContent)",
        TextEditor(text: .constant(t)).contentMargins(.vertical, 7, for: .scrollContent))
    arm("E6 padding(10) outside", TextEditor(text: .constant(t)).padding(10))
    arm("E7 scrollContentBackground(.hidden)", TextEditor(text: .constant(t)).scrollContentBackground(.hidden))
    arm("E8 textEditorStyle(.plain)", TextEditor(text: .constant(t)).textEditorStyle(.plain))
    arm("E9 font 13", TextEditor(text: .constant(t)).font(.system(size: 13)))
    arm("C0 empty default (caret)", TextEditor(text: .constant("")))
    arm("C1 empty contentMargins(10, .scrollContent)", TextEditor(text: .constant("")).contentMargins(10, for: .scrollContent))
    arm("W0 long line wraps", TextEditor(text: .constant(String(repeating: "word ", count: 30))))
    arm("W1 long line, contentMargins(.horizontal, 20, .scrollContent)",
        TextEditor(text: .constant(String(repeating: "word ", count: 30))).contentMargins(.horizontal, 20, for: .scrollContent))
}

MainActor.assumeIsolated { run() }

// RECORDED (macOS 27.2, 1x display, light, two identical runs; `ink` is the first dark pixel of the bitmap, which
// reads the window background when the fill is hidden — E7, E8 — so only `firstRect` counts there):
//   E0 default: editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 11.33, 12) ink left=5 top=0 scale=1
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t0 l0 b0 r0 visible=(0, 0, 260, 140) autoAdj=true
//   E1 contentMargins(10, .scrollContent): editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 11.33, 12) ink left=5 top=0 scale=1
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t-10 l-10 b-10 r-10 visible=(0, 0, 260, 140) autoAdj=true
//   E2 contentMargins(10): editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 11.33, 12) ink left=5 top=0 scale=1
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t0 l0 b0 r0 visible=(0, 0, 260, 140) autoAdj=true
//   E3 contentMargins(10, .scrollIndicators): editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 11.33, 12) ink left=5 top=0 scale=1
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t10 l10 b10 r10 visible=(0, 0, 260, 140) autoAdj=true
//   E4 contentMargins(.horizontal, 20, .scrollContent): editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 11.33, 12) ink left=5 top=0 scale=1
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t0 l-20 b0 r-20 visible=(0, 0, 260, 140) autoAdj=true
//   E5 contentMargins(.vertical, 7, .scrollContent): editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 11.33, 12) ink left=5 top=0 scale=1
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t-7 l0 b-7 r0 visible=(0, 0, 260, 140) autoAdj=true
//   E6 padding(10) outside: editor=(10, 10, 240, 120) firstRect(rel to editor)=(5, 0, 11.33, 12) ink left=5 top=0 scale=1
//       text frame=(0, 0, 240, 120) container w=240 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t0 l0 b0 r0 visible=(0, 0, 240, 120) autoAdj=true
//   E7 scrollContentBackground(.hidden): editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 11.33, 12) ink left=0 top=0 scale=1
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t0 l0 b0 r0 visible=(0, 0, 260, 140) autoAdj=true
//   E8 textEditorStyle(.plain): editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 11.33, 12) ink left=0 top=0 scale=1
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t0 l0 b0 r0 visible=(0, 0, 260, 140) autoAdj=true
//   E9 font 13: editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 12.19, 16) ink left=6 top=4 scale=1
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=13 contentInsets=t0 l0 b0 r0 scrollerInsets=t0 l0 b0 r0 visible=(0, 0, 260, 140) autoAdj=true
//   C0 empty default (caret): editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 0, 12) no ink
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t0 l0 b0 r0 visible=(0, 0, 260, 140) autoAdj=true
//   C1 empty contentMargins(10, .scrollContent): editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 0, 12) no ink
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t-10 l-10 b-10 r-10 visible=(0, 0, 260, 140) autoAdj=true
//   W0 long line wraps: editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 8.67, 12) ink left=5 top=0 scale=1
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t0 l0 b0 r0 visible=(0, 0, 260, 140) autoAdj=true
//   W1 long line, contentMargins(.horizontal, 20, .scrollContent): editor=(0, 0, 260, 140) firstRect(rel to editor)=(5, 0, 8.67, 12) ink left=5 top=0 scale=1
//       text frame=(0, 0, 260, 134) container w=260 inset=0x0 padding=5 font=12 contentInsets=t0 l0 b0 r0 scrollerInsets=t0 l-20 b0 r-20 visible=(0, 0, 260, 140) autoAdj=true
//
// READING.
// - G/E0: the first glyph sits at (5, 0) in the editor's frame — 5 points of line fragment padding, no vertical
//   inset — by both instruments (firstRect and the ink pixel). Text container inset 0x0, padding 5, font 12 (F).
// - E1..E5: `.contentMargins` changes `scrollerInsets` of the NSScrollView (negative for `.scrollContent`, positive
//   for `.scrollIndicators`) and nothing else: the text frame, the container width, the glyph at (5, 0) and the
//   wrapped width are those of E0. SwiftUI's `TextEditor` does not inset its text for `contentMargins`.
// - E6: a `.padding(10)` outside the frame moves the whole editor (fill included); inside the editor the glyph is
//   again at (5, 0).
// - E7/E8: hiding the background or `.plain` changes no placement.
// - E9: a 13 pt font puts the caret/line at (5, 0) too, 16 high (12 pt: 12 high).
// - C0/C1: an empty editor's caret is at (5, 0), height 12; C1 as E1.
// - W0/W1: the container is the editor's full width (260) whatever the margins; wrapping is by the container's
//   width less 2 x 5 padding.
