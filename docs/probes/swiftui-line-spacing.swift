// SwiftUI probe: `.lineSpacing(_:)` (Bismuth gap, record 535).
//
// HOW TO RUN (compiled form, SA-O), from the repository root:
//
//   xcrun swiftc docs/probes/swiftui-line-spacing.swift -o /tmp/line-spacing && /tmp/line-spacing
//
// INSTRUMENTS. Sizes and baselines: a one-child `Layout` reading `sizeThatFits` and `dimensions(in:)` inside an
// `NSHostingView` (`displayScale` set in the environment). Drawn line tops: `ImageRenderer` at scale 2 on white,
// the first device row of every run of inked rows. `TextEditor`: the `NSTextView` inside an ordered-front window,
// `firstRect(forCharacterRange:)` per line and the text view's `defaultParagraphStyle`.
//
// POSITIVE CONTROL: P2 (spacing 10 moves the second line's ink by 10 against spacing 0).
//
// RECORDED: the block at the foot of this file (macOS 27.3.1, two identical runs).

import AppKit
import SwiftUI

nonisolated(unsafe) var log: [String: String] = [:]

struct Measure: Layout {
    let key: String
    let proposal: ProposedViewSize
    func sizeThatFits(proposal _: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let s = subviews[0].sizeThatFits(proposal)
        let d = subviews[0].dimensions(in: proposal)
        log[key] = "size=\(f(s.width))x\(f(s.height)) first=\(f(d[.firstTextBaseline])) last=\(f(d[.lastTextBaseline]))"
        return s
    }
    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: proposal)
    }
}

func f(_ v: CGFloat) -> String {
    let r = (v * 1000).rounded() / 1000
    return r == r.rounded() ? String(Int(r)) : String(Double(r))
}

@MainActor func m(_ view: some View, width: CGFloat? = nil, height: CGFloat? = nil, scale: CGFloat = 2) -> String {
    log["k"] = nil
    let host = NSHostingView(rootView: Measure(key: "k", proposal: .init(width: width, height: height)) { view }
        .environment(\.displayScale, scale))
    _ = host.fittingSize
    return log["k"] ?? "not measured"
}

/// Device rows (scale 2) where each run of inked rows starts, and where the last ink ends.
@MainActor func inkTops(_ view: some View, width: CGFloat = 200, height: CGFloat = 200) -> String {
    let r = ImageRenderer(content: view.frame(width: width, height: height, alignment: .topLeading)
        .background(Color.white).environment(\.colorScheme, .light))
    r.scale = 2
    guard let cg = r.cgImage else { return "no image" }
    let w = cg.width, h = cg.height
    var b = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &b, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    var tops: [String] = [], lefts: [Int] = [], inked = false, minX = Int.max, end = 0
    for y in 0..<h {
        var x0 = Int.max
        for x in 0..<w where b[(y * w + x) * 4] < 160 { x0 = x; break }
        if x0 != Int.max {
            if !inked { tops.append("\(y)"); inked = true; minX = x0 } else { minX = min(minX, x0) }
            end = y + 1
        } else if inked { inked = false; lefts.append(minX) }
    }
    if inked { lefts.append(minX) }
    return "tops=[\(tops.joined(separator: ","))] lefts=\(lefts) end=\(end)"
}

struct Reader: View {
    @Environment(\.lineSpacing) var value
    let tag: String
    var body: some View { let _ = (log[tag] = f(value)); return Color.clear.frame(width: 1, height: 1) }
}

let para = "The quick brown fox jumps over the lazy dog and keeps on running far away."
let ab = "HHH\nHHH\nHHH"

@MainActor func arms() {
    let spacings: [CGFloat] = [0, 4, 10, 2.5, 2.3, -4, -100]
    print("--- P pitch and height (13 pt system, three hard lines)")
    for s in spacings {
        print("  P1 spacing \(f(s)) @2: \(m(Text(ab).lineSpacing(s)))  @1: \(m(Text(ab).lineSpacing(s), scale: 1))")
        print("  P2 spacing \(f(s)) ink: \(inkTops(Text(ab).lineSpacing(s)))")
    }
    print("--- S single line, empty, blank lines, trailing break")
    for s in [CGFloat(0), 10] {
        print("  S1 \"Hi\" \(f(s)): \(m(Text("Hi").lineSpacing(s)))")
        print("  S2 \"\" \(f(s)): \(m(Text("").lineSpacing(s)))")
        print("  S3 \"A\\n\\nB\" \(f(s)): \(m(Text("A\n\nB").lineSpacing(s)))")
        print("  S4 \"A\\n\" \(f(s)): \(m(Text("A\n").lineSpacing(s)))")
        print("  S5 wrapped para w100 \(f(s)): \(m(Text(para).lineSpacing(s), width: 100))")
        print("  S6 para w100 size 14 \(f(s)): \(m(Text(para).font(.system(size: 14)).lineSpacing(s), width: 100))")
        print("  S7 Noto 17 three lines \(f(s)): \(m(Text(ab).font(.custom("Noto Sans", size: 17)).lineSpacing(s)))")
    }
    print("--- C concatenation and interpolation, mixed sizes")
    let c = Text("Aaa\n").font(.system(size: 13)) + Text("Big\n").font(.system(size: 26)) + Text("ccc")
    for s in [CGFloat(0), 10] {
        print("  C1 mixed \(f(s)): \(m(c.lineSpacing(s))) \(inkTops(c.lineSpacing(s)))")
    }
    print("--- E environment")
    print("  E1 VStack{Text;Text}.lineSpacing(10), spacing 0: \(m(VStack(spacing: 0) { Text(ab); Text(ab) }.lineSpacing(10)))")
    print("  E2 inner wins: VStack{Text.lineSpacing(0)}.lineSpacing(10): \(m(VStack { Text(ab).lineSpacing(0) }.lineSpacing(10)))")
    print("  E3 outer written last on one Text: \(m(Text(ab).lineSpacing(2).lineSpacing(10)))")
    _ = m(VStack { Reader(tag: "d") })
    _ = m(VStack { Reader(tag: "n") }.lineSpacing(-4))
    _ = m(VStack { Reader(tag: "p") }.lineSpacing(6))
    _ = m(VStack { Reader(tag: "w") }.environment(\.lineSpacing, -4))
    print("  E4 reader default=\(log["d"] ?? "-") after -4: \(log["n"] ?? "-") after 6: \(log["p"] ?? "-") environment(-4): \(log["w"] ?? "-")")
    print("  E5 environment(\\.lineSpacing, -4): \(m(Text(ab).environment(\.lineSpacing, -4)))")
    print("  E6 Button{Text two lines}: 0 \(m(Button(ab) {})) 10 \(m(Button(ab) {}.lineSpacing(10)))")
    print("--- L lineLimit, reservesSpace, height proposal, truncation")
    for s in [CGFloat(0), 10] {
        print("  L1 para w100 limit 2 \(f(s)): \(m(Text(para).lineLimit(2).lineSpacing(s), width: 100))")
        print("  L2 \"Hi\" limit 3 reservesSpace \(f(s)): \(m(Text("Hi").lineLimit(3, reservesSpace: true).lineSpacing(s), width: 100))")
        print("  L3 \"Hi\" limit 2...3 \(f(s)): \(m(Text("Hi").lineLimit(2...3).lineSpacing(s), width: 100))")
        print("  L4 \"\" limit 2 reserves \(f(s)): \(m(Text("").lineLimit(2, reservesSpace: true).lineSpacing(s), width: 100))")
    }
    for h in [CGFloat(16), 31, 32, 41, 42, 48, 67, 68] {
        print("  L5 para 100x\(f(h)) spacing 0: \(m(Text(para), width: 100, height: h))  spacing 10: \(m(Text(para).lineSpacing(10), width: 100, height: h))")
    }
    print("  L6 para w100 limit 2 spacing -4: \(m(Text(para).lineLimit(2).lineSpacing(-4), width: 100))")
    print("--- A alignment")
    for a in [TextAlignment.leading, .center, .trailing] {
        let t = Text("HHHHHH\nHH").multilineTextAlignment(a)
        print("  A1 \(a) 0: \(inkTops(t)) 10: \(inkTops(t.lineSpacing(10)))")
    }
    print("--- F font leading")
    for (name, font) in [("body", Font.body), ("tight", Font.body.leading(.tight)), ("loose", Font.body.leading(.loose))] {
        print("  F1 \(name) 0: \(m(Text(ab).font(font))) 10: \(m(Text(ab).font(font).lineSpacing(10)))")
    }
    print("--- B Label, TextField, stacks")
    for s in [CGFloat(0), 10] {
        print("  B1 Label two-line title \(f(s)): \(m(Label(ab, systemImage: "star").lineSpacing(s)))")
        print("  B2 TextField vertical w100 \(f(s)): \(m(TextField("p", text: .constant(para), axis: .vertical).lineSpacing(s), width: 100))")
        print("  B3 TextField vertical three hard lines \(f(s)): \(m(TextField("p", text: .constant(ab), axis: .vertical).lineSpacing(s), width: 100))")
        print("  B4 TextField vertical 1 line \(f(s)): \(m(TextField("p", text: .constant("x"), axis: .vertical).lineSpacing(s), width: 100))")
        print("  B5 TextField single \(f(s)): \(m(TextField("p", text: .constant("x")).lineSpacing(s), width: 100))")
        print("  B6 TextEditor fitting \(f(s)): \(m(TextEditor(text: .constant(ab)).lineSpacing(s), width: 100))")
        print("  B7 HStack firstTextBaseline \(f(s)): \(m(HStack(alignment: .firstTextBaseline, spacing: 0) { Text("x"); Text(ab).lineSpacing(s) }))")
        print("  B8 HStack lastTextBaseline \(f(s)): \(m(HStack(alignment: .lastTextBaseline, spacing: 0) { Text("x"); Text(ab).lineSpacing(s) }))")
        print("  B9 VStack default spacing Text/Color \(f(s)): \(m(VStack { Text("x").lineSpacing(s); Color.red.frame(width: 4, height: 4) }))")
    }
}

var windows: [NSWindow] = []
@MainActor func editor(_ s: CGFloat) {
    let size = CGSize(width: 260, height: 160)
    let w = NSWindow(contentRect: NSRect(origin: .init(x: 100, y: 100), size: size), styleMask: [.titled],
                     backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: TextEditor(text: .constant("aaa\nbbb\nccc")).font(.system(size: 13)).lineSpacing(s)
        .frame(width: 260, height: 160))
    h.sizingOptions = []
    w.contentView = h
    w.setContentSize(size)
    w.orderFrontRegardless()
    h.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    windows.append(w)
    func find(_ v: NSView) -> NSTextView? { (v as? NSTextView) ?? v.subviews.lazy.compactMap(find).first }
    guard let t = find(h) else { print("  T \(f(s)): no text view"); return }
    var rects: [String] = []
    for i in [0, 4, 8] {
        let r = t.firstRect(forCharacterRange: NSRange(location: i, length: 1), actualRange: nil)
        let p = h.convert(w.convertFromScreen(r), from: nil)
        rects.append("y=\(f(h.isFlipped ? p.minY : h.bounds.height - p.maxY)) h=\(f(p.height))")
    }
    print("  T TextEditor spacing \(f(s)): \(rects) paragraphStyle.lineSpacing=\(f(t.defaultParagraphStyle?.lineSpacing ?? -1))")
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    arms()
    print("--- T TextEditor")
    editor(0)
    editor(10)
    editor(-4)
    for w in windows { w.orderOut(nil) }
}

// OPEN MEASUREMENT: P2's ink pitch is about 0.5 pt under P1's layout and baseline pitch whenever the spacing is not 0;
// MetalUI follows layout (`TE-AZ`, human check `LSP1`).
//
// RECORDED (macOS 27.3.1, 2026-12-25, two byte-identical runs):
//   --- P pitch and height (13 pt system, three hard lines)
//     P1 spacing 0 @2: size=29x48 first=13 last=45  @1: size=29x48 first=13 last=45
//     P2 spacing 0 ink: tops=[7,39,71] lefts=[2, 2, 2] end=90
//     P1 spacing 4 @2: size=29x56 first=13 last=53  @1: size=29x56 first=13 last=53
//     P2 spacing 4 ink: tops=[7,46,85] lefts=[2, 2, 2] end=104
//     P1 spacing 10 @2: size=29x68 first=13 last=65  @1: size=29x68 first=13 last=65
//     P2 spacing 10 ink: tops=[7,58,109] lefts=[2, 2, 2] end=128
//     P1 spacing 2.5 @2: size=29x53 first=13 last=50  @1: size=29x53 first=13 last=50
//     P2 spacing 2.5 ink: tops=[7,43,79] lefts=[2, 2, 2] end=98
//     P1 spacing 2.3 @2: size=29x53 first=13 last=50  @1: size=29x53 first=13 last=50
//     P2 spacing 2.3 ink: tops=[7,43,78] lefts=[2, 2, 2] end=97
//     P1 spacing -4 @2: size=29x48 first=13 last=45  @1: size=29x48 first=13 last=45
//     P2 spacing -4 ink: tops=[7,38,69] lefts=[2, 2, 2] end=88
//     P1 spacing -100 @2: size=29x48 first=13 last=45  @1: size=29x48 first=13 last=45
//     P2 spacing -100 ink: tops=[7,38,69] lefts=[2, 2, 2] end=88
//   --- S single line, empty, blank lines, trailing break
//     S1 "Hi" 0: size=13x16 first=13 last=13
//     S2 "" 0: size=0x14 first=11 last=11
//     S3 "A\n\nB" 0: size=9x48 first=13 last=45
//     S4 "A\n" 0: size=9x32 first=13 last=29
//     S5 wrapped para w100 0: size=100x96 first=13 last=93
//     S6 para w100 size 14 0: size=99.5x119 first=14 last=116
//     S7 Noto 17 three lines 0: size=37x51 first=13 last=47
//     S1 "Hi" 10: size=13x16 first=13 last=13
//     S2 "" 10: size=0x14 first=11 last=11
//     S3 "A\n\nB" 10: size=9x68 first=13 last=65
//     S4 "A\n" 10: size=9x42 first=13 last=39
//     S5 wrapped para w100 10: size=100x146 first=13 last=143
//     S6 para w100 size 14 10: size=99.5x179 first=14 last=176
//     S7 Noto 17 three lines 10: size=37x71 first=13 last=67
//   --- C concatenation and interpolation, mixed sizes
//     C1 mixed 0: size=36.5x62 first=13 last=59 tops=[7,45,104] lefts=[1, 3, 1] end=118
//     C1 mixed 10: size=36.5x82 first=13 last=79 tops=[7,65,144] lefts=[1, 3, 1] end=158
//   --- E environment
//     E1 VStack{Text;Text}.lineSpacing(10), spacing 0: size=29x136 first=13 last=133
//     E2 inner wins: VStack{Text.lineSpacing(0)}.lineSpacing(10): size=29x48 first=13 last=45
//     E3 outer written last on one Text: size=29x52 first=13 last=49
//     E4 reader default=0 after -4: -4 after 6: 6 environment(-4): -4
//     E5 environment(\.lineSpacing, -4): size=29x48 first=13 last=45
//     E6 Button{Text two lines}: 0 size=63.5x24 first=17 last=17 10 size=63.5x24 first=17 last=17
//   --- L lineLimit, reservesSpace, height proposal, truncation
//     L1 para w100 limit 2 0: size=95.5x32 first=13 last=29
//     L2 "Hi" limit 3 reservesSpace 0: size=13x48 first=13 last=13
//     L3 "Hi" limit 2...3 0: size=13x32 first=13 last=13
//     L4 "" limit 2 reserves 0: size=0x14 first=11 last=11
//     L1 para w100 limit 2 10: size=95.5x42 first=13 last=39
//     L2 "Hi" limit 3 reservesSpace 10: size=13x48 first=13 last=13
//     L3 "Hi" limit 2...3 10: size=13x32 first=13 last=13
//     L4 "" limit 2 reserves 10: size=0x14 first=11 last=11
//     L5 para 100x16 spacing 0: size=93.5x16 first=13 last=13  spacing 10: size=93.5x16 first=13 last=13
//     L5 para 100x31 spacing 0: size=93.5x16 first=13 last=13  spacing 10: size=93.5x16 first=13 last=13
//     L5 para 100x32 spacing 0: size=95.5x32 first=13 last=29  spacing 10: size=93.5x16 first=13 last=13
//     L5 para 100x41 spacing 0: size=95.5x32 first=13 last=29  spacing 10: size=93.5x16 first=13 last=13
//     L5 para 100x42 spacing 0: size=95.5x32 first=13 last=29  spacing 10: size=95.5x42 first=13 last=39
//     L5 para 100x48 spacing 0: size=100x48 first=13 last=45  spacing 10: size=95.5x42 first=13 last=39
//     L5 para 100x67 spacing 0: size=100x64 first=13 last=61  spacing 10: size=95.5x42 first=13 last=39
//     L5 para 100x68 spacing 0: size=100x64 first=13 last=61  spacing 10: size=100x68 first=13 last=65
//     L6 para w100 limit 2 spacing -4: size=95.5x32 first=13 last=29
//   --- A alignment
//     A1 leading 0: tops=[7,39] lefts=[2, 2] end=58 10: tops=[7,58] lefts=[2, 2] end=77
//     A1 center 0: tops=[7,39] lefts=[2, 40] end=58 10: tops=[7,58] lefts=[2, 40] end=77
//     A1 trailing 0: tops=[7,39] lefts=[2, 79] end=58 10: tops=[7,58] lefts=[2, 79] end=77
//   --- F font leading
//     F1 body 0: size=29x48 first=13 last=45 10: size=29x67 first=13 last=64
//     F1 tight 0: size=29x44 first=13 last=41 10: size=29x64 first=13 last=61
//     F1 loose 0: size=29x52 first=13 last=49 10: size=29x67 first=13 last=64
//   --- B Label, TextField, stacks
//     B1 Label two-line title 0: size=53.5x48.58 first=13.5 last=45.58
//     B2 TextField vertical w100 0: size=100x120 first=17 last=113
//     B3 TextField vertical three hard lines 0: size=100x56 first=17 last=49
//     B4 TextField vertical 1 line 0: size=100x24 first=17 last=17
//     B5 TextField single 0: size=100x24 first=17 last=17
//     B6 TextEditor fitting 0: size=100x36 first=0 last=36
//     B7 HStack firstTextBaseline 0: size=36x48 first=13 last=45
//     B8 HStack lastTextBaseline 0: size=36x48 first=13 last=45
//     B9 VStack default spacing Text/Color 0: size=7x28.151 first=13 last=13
//     B1 Label two-line title 10: size=53.5x68.58 first=13.5 last=65.58
//     B2 TextField vertical w100 10: size=100x120 first=17 last=113
//     B3 TextField vertical three hard lines 10: size=100x56 first=17 last=49
//     B4 TextField vertical 1 line 10: size=100x24 first=17 last=17
//     B5 TextField single 10: size=100x24 first=17 last=17
//     B6 TextEditor fitting 10: size=100x56 first=0 last=56
//     B7 HStack firstTextBaseline 10: size=36x68 first=13 last=65
//     B8 HStack lastTextBaseline 10: size=36x68 first=13 last=65
//     B9 VStack default spacing Text/Color 10: size=7x28.151 first=13 last=13
//   --- T TextEditor
//     T TextEditor spacing 0: ["y=0 h=16", "y=16 h=16", "y=32 h=16"] paragraphStyle.lineSpacing=0
//     T TextEditor spacing 10: ["y=0 h=16", "y=26 h=16", "y=52 h=16"] paragraphStyle.lineSpacing=10
//     T TextEditor spacing -4: ["y=0 h=16", "y=12 h=16", "y=28 h=16"] paragraphStyle.lineSpacing=-4
