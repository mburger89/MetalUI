// SwiftUI probe: styles inside a Markdown link (Bismuth gap G7, ruling in
// docs/superpowers/2026-11-07-block-markdown-decisions.md). Does `Text(try AttributedString(markdown:))` keep code and
// bold inside a link; what does SwiftUI draw, click and publish when an `AttributedString` does carry both?
//
// HOW TO RUN, from the repository root:
//
//   xcrun swiftc -swift-version 6 docs/probes/swiftui-markdown-link-styles.swift -o /tmp/mls-probe
//   /tmp/mls-probe > /tmp/mls-1.txt; /tmp/mls-probe > /tmp/mls-2.txt; cmp /tmp/mls-1.txt /tmp/mls-2.txt
//
// INSTRUMENTS: `swiftui-rich-text.swift`'s RENDER/identify (ImageRenderer at scale 2, "≡ X" is 0 px against X) and
// `swiftui-text-links.swift`'s window, events and accessibility reading. Every OpenURLAction returns `.handled`, so
// nothing is opened.
//
// RECORDED 2026-12-29 (compiled form, run twice, byte-identical):
//
//     --- F: what Foundation parses
//       F1 .full [`a/b.txt`](x:y) -> ["a/b.txt" intent=- link=x:y]
//       F1 .inlineOnly [`a/b.txt`](x:y) -> ["a/b.txt" intent=- link=x:y]
//       F2 .full [a **b** c](x:y) -> ["a b c" intent=- link=x:y]
//       F2 .inlineOnly [a **b** c](x:y) -> ["a b c" intent=- link=x:y]
//       F3 control .full `c` **b** -> ["c" intent=4 link=-] [" " intent=- link=-] ["b" intent=2 link=-]
//       F3 control .inlineOnly `c` **b** -> ["c" intent=4 link=-] [" " intent=- link=-] ["b" intent=2 link=-]
//       F4 .full [*i* ~~s~~ x](x:y) -> ["i s x" intent=- link=x:y]
//       F4 .inlineOnly [*i* ~~s~~ x](x:y) -> ["i s x" intent=- link=x:y]
//     --- R: what SwiftUI draws
//       P0 mono vs plain: 1077 px; bold b: 244 px
//       R1 Text(md .full code) no exact match  [mono accent:1105 plain accent:2 mono black:1177]
//       R1i Text(md .inlineOnly code) ≡ plain accent  [mono accent:1105 plain accent:0 mono black:1177]
//       R2 Text(md .full bold) ≡ plain accent  [bold middle accent:237 plain accent:0]
//       R2i Text(md .inlineOnly bold) ≡ plain accent  [bold middle accent:237 plain accent:0]
//       R3 Text(literal code) ≡ plain accent  [mono accent:1105 plain accent:0 mono black:1177]
//       R4 Text(literal bold) ≡ plain accent  [bold middle accent:237 plain accent:0]
//       H1 Text(built link+code) ≡ mono accent  [mono accent:0 plain accent:1105 mono black:802]
//       H2 Text(built link, bold middle) ≡ bold middle accent  [bold middle accent:0 plain accent:237]
//     --- AX: links and clicks (left, middle, right of the whole link)
//       A1 one plain run (control): links=1,label=a b c value=nil x=0.0 w=31.0,open x:y,open x:y,open x:y
//       A2 bold middle: links=1,label=a b c value=nil x=0.0 w=32.0,open x:y,open x:y,open x:y
//       A3 code middle: links=1,label=run a/b.txt now value=nil x=0.0 w=116.0,open x:y,open x:y,open x:y
//       A4 two appended pieces with the same URL: links=1,label=aaaabbbb value=nil x=0.0 w=66.0,open x:y,open x:y,open x:y
//
// READING. `AttributedString(markdown:)` (either syntax) and a literal drop code, bold, italic and strikethrough inside
// a link (F1, F2, F4, R1i..R4; R1's 2 px is the `.full` presentation intent's, not code: mono differs by 1105). An
// `AttributedString` that does carry both is drawn with them, in the link colour, code monospaced with no background
// (H1, H2), and publishes ONE link element with the whole text, clickable on every piece (A2..A4; A4: two adjacent
// appended pieces with one URL are one link too).

import SwiftUI
import AppKit

final class FirstMouseHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}

enum Log {
    nonisolated(unsafe) static var lines: [String] = []
    static func add(_ s: String) { lines.append(s) }
    static func take() -> String {
        defer { lines = [] }
        return lines.isEmpty ? "-" : lines.joined(separator: ",")
    }
}

@MainActor func spin(_ s: Double = 0.15) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

/// The action every arm installs: logs the URL and swallows it (never `.systemAction`).
let logging = OpenURLAction { url in Log.add("open \(url.absoluteString)"); return .handled }

@MainActor func makeWindow<V: View>(_ view: V, size: CGFloat = 200) -> NSWindow {
    let w = KeyWindow(contentRect: CGRect(x: 200, y: 200, width: size, height: size),
                      styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let host = FirstMouseHost(rootView: view.environment(\.openURL, logging))
    w.contentView = host
    host.layoutSubtreeIfNeeded()
    w.makeKeyAndOrderFront(nil)
    spin(0.3)
    return w
}

@MainActor func mouse(_ w: NSWindow, _ t: NSEvent.EventType, _ p: CGPoint, count: Int = 1) {
    let pressure: Float = (t == .leftMouseUp || t == .rightMouseUp) ? 0 : 1
    let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: w.windowNumber, context: nil, eventNumber: 0,
                               clickCount: count, pressure: pressure)!
    w.sendEvent(e)
}

@MainActor func click(_ w: NSWindow, at p: CGPoint) {
    mouse(w, .leftMouseDown, p); spin(0.05); mouse(w, .leftMouseUp, p); spin()
}

@MainActor func doubleClick(_ w: NSWindow, at p: CGPoint) {
    mouse(w, .leftMouseDown, p, count: 1); spin(0.02); mouse(w, .leftMouseUp, p, count: 1); spin(0.02)
    mouse(w, .leftMouseDown, p, count: 2); spin(0.02); mouse(w, .leftMouseUp, p, count: 2); spin()
}

@MainActor func rightClick(_ w: NSWindow, at p: CGPoint) {
    mouse(w, .rightMouseDown, p); spin(0.05); mouse(w, .rightMouseUp, p); spin()
}

@MainActor func press(_ w: NSWindow, _ down: CGPoint, release up: CGPoint) {
    mouse(w, .leftMouseDown, down); spin(0.05)
    if down != up { mouse(w, .leftMouseDragged, up); spin(0.05) }
    mouse(w, .leftMouseUp, up); spin()
}

// MARK: - Accessibility reading (the new-style protocol methods, through the runtime)

@MainActor func kv(_ o: NSObject, _ k: String) -> String {
    guard o.responds(to: Selector(k)) else { return "(no \(k))" }
    return String(describing: o.value(forKey: k) ?? "nil")
}

@MainActor func axChildren(_ o: NSObject) -> [NSObject] {
    guard o.responds(to: Selector("accessibilityChildren")) else { return [] }
    return ((o.value(forKey: "accessibilityChildren") as? [Any]) ?? []).compactMap { $0 as? NSObject }
}

@MainActor func axLinks(_ w: NSWindow) -> [NSObject] {
    @MainActor func walk(_ o: NSObject) -> [NSObject] {
        var found: [NSObject] = []
        if kv(o, "accessibilityRole") == "AXLink" { found.append(o) }
        for c in axChildren(o) { found += walk(c) }
        return found
    }
    return walk(w.contentView!)
}

@MainActor func axFrame(_ o: NSObject) -> CGRect {
    (o.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .zero
}

/// Window-coordinate rect of an accessibility frame (screen coordinates in).
@MainActor func windowRect(_ w: NSWindow, _ screen: CGRect) -> CGRect { w.convertFromScreen(screen) }

/// The centre of the `index`th `AXLink`, in window coordinates, or `nil`.
@MainActor func linkPoint(_ w: NSWindow, _ index: Int = 0, dx: CGFloat = 0, dy: CGFloat = 0) -> CGPoint? {
    let links = axLinks(w)
    guard index < links.count else { return nil }
    let r = windowRect(w, axFrame(links[index]))
    return CGPoint(x: r.midX + dx, y: r.midY + dy)
}

/// A point on the text's line but OFF every link: left of the first link's frame.
@MainActor func offPoint(_ w: NSWindow) -> CGPoint? {
    guard let first = axLinks(w).first else { return nil }
    let r = windowRect(w, axFrame(first))
    return CGPoint(x: Swift.max(r.minX - 12, 1), y: r.midY)
}

@MainActor func arm<V: View>(_ label: String, _ view: V, size: CGFloat = 200, _ act: @MainActor (NSWindow) -> Void) {
    _ = Log.take()
    let w = makeWindow(view, size: size)
    act(w)
    print("  \(label): \(Log.take())")
    w.orderOut(nil)
    w.contentView = nil
}

/// Clicks the link at `index` (`no-link` when the tree has none) and then, if given, `then`.
@MainActor func clickLink(_ w: NSWindow, _ index: Int = 0) {
    guard let p = linkPoint(w, index) else { Log.add("no-link"); return }
    click(w, at: p)
}

typealias Bitmap = (bytes: [UInt8], w: Int, h: Int)
@MainActor func bitmap(_ view: some View) -> Bitmap {
    let r = ImageRenderer(content: view.background(Color.white))
    r.scale = 2
    guard let cg = r.cgImage else { return ([], 0, 0) }
    let w = cg.width, h = cg.height
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (bytes, w, h)
}
@MainActor func differing(_ a: Bitmap, _ b: Bitmap) -> Int {
    guard a.w == b.w, a.h == b.h else { return Int.max }
    var n = 0
    for i in stride(from: 0, to: a.bytes.count, by: 4) where a.bytes[i] != b.bytes[i]
        || a.bytes[i + 1] != b.bytes[i + 1] || a.bytes[i + 2] != b.bytes[i + 2] { n += 1 }
    return n
}
@MainActor func canvas(_ view: some View, width: CGFloat = 300, height: CGFloat = 90) -> some View {
    view.frame(width: width, height: height, alignment: .topLeading)
}
@MainActor func identify(_ target: some View, _ candidates: [(String, AnyView)], width: CGFloat = 300,
              height: CGFloat = 90) -> String {
    let t = bitmap(canvas(target, width: width, height: height))
    var results: [String] = []
    var match: String?
    for (name, view) in candidates {
        let n = differing(t, bitmap(canvas(view, width: width, height: height)))
        if n == 0 && match == nil { match = name }
        results.append("\(name):\(n)")
    }
    return (match.map { "≡ \($0)" } ?? "no exact match") + "  [" + results.joined(separator: " ") + "]"
}
func md(_ s: String, _ inline: Bool = false) -> AttributedString {
    try! AttributedString(markdown: s, options: .init(interpretedSyntax: inline ? .inlineOnlyPreservingWhitespace : .full))
}
func runs(_ a: AttributedString) -> String {
    a.runs.map { r in
        "[\(String(a[r.range].characters).debugDescription) intent=\(r.inlinePresentationIntent.map { "\($0.rawValue)" } ?? "-") link=\(r.link?.absoluteString ?? "-")]"
    }.joined(separator: " ")
}
/// An AttributedString built in code: `parts` under one link, each with its own intent.
func linked(_ parts: [(String, InlinePresentationIntent?)]) -> AttributedString {
    var out = AttributedString()
    for (s, intent) in parts {
        var a = AttributedString(s)
        a.link = URL(string: "x:y")
        a.inlinePresentationIntent = intent
        out += a
    }
    return out
}
struct Subject<V: View>: View {
    let content: V
    var body: some View {
        content.font(.system(size: 14)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
let code = "[`a/b.txt`](x:y)"
let bold = "[a **b** c](x:y)"

@MainActor func parseArms() {
    print("--- F: what Foundation parses")
    for (id, s) in [("F1", code), ("F2", bold), ("F3 control", "`c` **b**"), ("F4", "[*i* ~~s~~ x](x:y)")] {
        print("  \(id) .full \(s) -> \(runs(md(s)))")
        print("  \(id) .inlineOnly \(s) -> \(runs(md(s, true)))")
    }
}

@MainActor func renderArms() {
    print("--- R: what SwiftUI draws")
    let accent = Color.accentColor
    print("  P0 mono vs plain: \(differing(bitmap(canvas(Text(verbatim: "a/b.txt").monospaced())), bitmap(canvas(Text(verbatim: "a/b.txt"))))) px; bold b: \(differing(bitmap(canvas(Text(verbatim: "a ") + Text(verbatim: "b").bold() + Text(verbatim: " c"))), bitmap(canvas(Text(verbatim: "a b c"))))) px")
    let codeCandidates: [(String, AnyView)] = [("mono accent", AnyView(Text(verbatim: "a/b.txt").monospaced().foregroundColor(accent))),
                                               ("plain accent", AnyView(Text(verbatim: "a/b.txt").foregroundColor(accent))),
                                               ("mono black", AnyView(Text(verbatim: "a/b.txt").monospaced()))]
    let boldCandidates: [(String, AnyView)] = [("bold middle accent", AnyView((Text(verbatim: "a ") + Text(verbatim: "b").bold() + Text(verbatim: " c")).foregroundColor(accent))),
                                               ("plain accent", AnyView(Text(verbatim: "a b c").foregroundColor(accent)))]
    print("  R1 Text(md .full code) \(identify(Text(md(code)), codeCandidates))")
    print("  R1i Text(md .inlineOnly code) \(identify(Text(md(code, true)), codeCandidates))")
    print("  R2 Text(md .full bold) \(identify(Text(md(bold)), boldCandidates))")
    print("  R2i Text(md .inlineOnly bold) \(identify(Text(md(bold, true)), boldCandidates))")
    print("  R3 Text(literal code) \(identify(Text("[`a/b.txt`](x:y)"), codeCandidates))")
    print("  R4 Text(literal bold) \(identify(Text("[a **b** c](x:y)"), boldCandidates))")
    print("  H1 Text(built link+code) \(identify(Text(linked([("a/b.txt", .code)])), codeCandidates))")
    print("  H2 Text(built link, bold middle) \(identify(Text(linked([("a ", nil), ("b", .stronglyEmphasized), (" c", nil)])), boldCandidates))")
}

@MainActor func axArm(_ label: String, _ a: AttributedString) {
    arm(label, Subject(content: Text(a))) { w in
        let links = axLinks(w)
        Log.add("links=\(links.count)")
        for l in links {
            let r = windowRect(w, axFrame(l))
            Log.add("label=\(kv(l, "accessibilityLabel")) value=\(kv(l, "accessibilityValue")) x=\(r.minX.rounded()) w=\(r.width.rounded())")
        }
        guard let first = links.first else { return }
        let r = windowRect(w, axFrame(first))
        let lo = links.map { windowRect(w, axFrame($0)).minX }.min()!, hi = links.map { windowRect(w, axFrame($0)).maxX }.max()!
        for x in [lo + 2, (lo + hi) / 2, hi - 2] { click(w, at: CGPoint(x: x, y: r.midY)) }
    }
}

setbuf(stdout, nil)
let app = NSApplication.shared
app.setActivationPolicy(.regular)
NSApp.accessibilitySetValue(true as NSNumber, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
NSApp.accessibilitySetValue(true as NSNumber, forAttribute: NSAccessibility.Attribute(rawValue: "AXManualAccessibility"))
parseArms()
renderArms()
print("--- AX: links and clicks (left, middle, right of the whole link)")
axArm("A1 one plain run (control)", linked([("a b c", nil)]))
axArm("A2 bold middle", linked([("a ", nil), ("b", .stronglyEmphasized), (" c", nil)]))
axArm("A3 code middle", linked([("run ", nil), ("a/b.txt", .code), (" now", nil)]))
var two = linked([("aaaa", nil)]); two += linked([("bbbb", .stronglyEmphasized)])
axArm("A4 two appended pieces with the same URL", two)
