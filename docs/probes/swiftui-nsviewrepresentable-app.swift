// SwiftUI probe APP (self-driving, no input needed): `NSViewRepresentable` lifecycle, update frequency, sizing,
// dismantle timing, hidden semantics and the context. Native view hosting, ruling `NV-A`..`NV-C`, `NV-J`, `NV-K`
// (design: docs/superpowers/specs/2026-12-07-native-view-hosting-design.md, section 7; record 488).
// Arms run here: R0 order, R1 update frequency, R2 sizing, R3 dismantle timing, R4 hidden, R11 context.
// NOT run here (need a key window, real hover or real pointer input, which this probe never sends): R1's real hover
// (a sibling `@State` change stands in for it), R5 clip/effects, R6 z-order, R7 hit-testing, R8 Tab and click focus,
// R9 key equivalents, R10 accessibility, R12 scroll chaining, R13/R14 geometry and live resize (human check `NVH`).
//
// BUILD AND RUN (a window opens for about 25 seconds, one per arm, and the app quits by itself):
//   xcrun swiftc -parse-as-library docs/probes/swiftui-nsviewrepresentable-app.swift -o <dir>/nvrep && <dir>/nvrep
// Output is "<arm>.<n> <event>", one per line on stdout. Two runs gave identical output (diff empty).
//
// RECORDED OUTPUT (macOS 27.2, arm64; trimmed of frame, moveTo, makeCoordinator and most sizeThatFits lines; run the app
// for the full 700 lines). Run 1 == run 2 (diff empty).
// --- R0
// R0.21 totals: A.coordinator=1 A.make=1 A.update=1 A.fits=11
// R0.22 -- closing the window, then dropping its hosting view
// R0.23 after close alone: dismantles=0
// R0.25 A dismantleNSView superview=true window=false
// R0.27 after the hosting view is released: dismantles=1
// --- R1
// R1.35 parent @State not read by the representables: P.update=1 S.update=0 D.update=0 V.update=0 E.update=0 Q.update=0
// R1.36 unrelated sibling state (stands in for hover): P.update=0 S.update=0 D.update=0 V.update=0 E.update=0 Q.update=0
// R1.37 a value the representables read changes: P.update=1 S.update=1 D.update=1 V.update=0 E.update=1 Q.update=1
// R1.38 isEnabled false: P.update=0 S.update=0 D.update=0 V.update=0 E.update=0 Q.update=0
// R1.39 isEnabled true: P.update=0 S.update=0 D.update=0 V.update=0 E.update=0 Q.update=0
// R1.45 colorScheme dark: P.update=0 S.update=0 D.update=0 V.update=1 E.update=0 Q.update=0
// R1.51 colorScheme light: P.update=0 S.update=0 D.update=0 V.update=1 E.update=0 Q.update=0
// R1.52 window resize: P.update=0 S.update=0 D.update=0 V.update=0 E.update=0 Q.update=0
// --- R2
// R2.01 case fits fixed, plain
// R2.13 F final frame=100x50 origin=0,0
// R2.14 case fits fixed, .frame(200x100)
// R2.26 F final frame=100x50 origin=0,0
// R2.27 case fits fixed, HStack with Text
// R2.43 F final frame=100x50 origin=0,0
// R2.44 case fits fixed, .fixedSize()
// R2.56 F final frame=100x50 origin=0,0
// R2.57 case fits echo, plain
// R2.69 F final frame=400x300 origin=0,0
// R2.70 case fits echo, .frame(200x100)
// R2.82 F final frame=200x100 origin=0,0
// R2.83 case fits echo, .fixedSize()
// R2.95 F final frame=77x33 origin=0,0
// R2.96 case intrinsic 120x40, plain
// R2.108 I final frame=400x300 origin=0,0
// R2.109 case intrinsic 120x40, .frame(300x200)
// R2.121 I final frame=300x200 origin=0,0
// R2.122 case intrinsic 120x40, .frame(50x20)
// R2.134 I final frame=120x40 origin=0,0
// R2.161 case intrinsic 120x40, HStack with Text
// R2.175 I final frame=385x300 origin=0,0
// R2.176 case intrinsic 120x40, .fixedSize()
// R2.188 I final frame=120x40 origin=0,0
// R2.189 case intrinsic 120x40, ScrollView
// R2.201 I final frame=400x40 origin=0,0
// R2.202 case intrinsic width 120 only, plain
// R2.214 I final frame=400x300 origin=0,0
// R2.215 case intrinsic width 120 only, .fixedSize()
// R2.226 I final frame=120x0 origin=0,0
// R2.392 case no intrinsic, plain
// R2.404 N final frame=400x300 origin=0,0
// R2.405 case no intrinsic, .frame(300x200)
// R2.417 N final frame=300x200 origin=0,0
// R2.418 case no intrinsic, .fixedSize()
// R2.428 N final frame=0x0 origin=0,0
// R2.429 case no intrinsic, HStack with Text
// R2.443 N final frame=385x300 origin=0,0
// R2.444 case no intrinsic, VStack with Text
// R2.458 N final frame=400x279.5 origin=0,0
// R2.459 case no intrinsic, ScrollView
// R2.470 N final frame=400x0 origin=0,0
// R2.471 case no intrinsic, ScrollView with frame(height: 80)
// R2.483 N final frame=400x80 origin=0,0
// R2.484 case invalidateIntrinsicContentSize (hugging 1000, compression 1000)
// R2.488 V before frame=120x40
// R2.489 V after invalidate frame=200x60
// --- R3
// R3.02 A makeNSView superview=false window=false scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=false
// R3.05 A updateNSView superview=true window=false read=0 scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=false
// R3.07 B0 makeNSView superview=false window=false scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=false
// R3.10 B0 updateNSView superview=true window=false read=0 scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=false
// R3.13 B onAppear gen=0
// R3.14 A onAppear
// R3.25 -- if removal of A
// R3.26 A updateNSView superview=true window=true read=0 scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=false
// R3.27 A dismantleNSView superview=true window=true
// R3.28 A onDisappear
// R3.31 -- .id change of B
// R3.32 B0 updateNSView superview=true window=true read=0 scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=false
// R3.34 B1 makeNSView superview=false window=false scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=true
// R3.37 B1 updateNSView superview=true window=false read=0 scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=true
// R3.39 B0 dismantleNSView superview=true window=true
// R3.47 -- window close
// R3.48 after close alone: A.dismantle=2 B1.dismantle=0
// R3.50 B onDisappear
// R3.51 B1 dismantleNSView superview=true window=false
// R3.53 after the hosting view is released: B1.dismantle=1
// R3.54 -- LazyVStack scroll off
// R3.56 L makeNSView superview=false window=false scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=true
// R3.59 L updateNSView superview=true window=false read=0 scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=true
// R3.66 L onDisappear
// R3.67 after scroll: L.make=1 L.dismantle=0
// R3.68 L after scroll off: superview=true window=true hidden=false
// R3.69 -- LazyVStack scroll back
// R3.70 after scroll back: L.make=0 L.dismantle=0
// R3.72 L dismantleNSView superview=true window=false
// R3.74 after the lazy window is released: L.dismantle=1
// --- R4
// R4.12 H initial inWindow=true frame=100x40 view{hidden=false alpha=1} super1{hidden=false alpha=1} super2{hidden=false alpha=1}
// R4.13 Z initial inWindow=true frame=100x40 view{hidden=false alpha=1} super1{hidden=false alpha=1} super2{hidden=false alpha=1}
// R4.14 O initial inWindow=true frame=100x40 view{hidden=false alpha=1} super1{hidden=false alpha=1} super2{hidden=false alpha=1}
// R4.15 X initial inWindow=false frame=0x0 view{hidden=false alpha=1} super1{hidden=false alpha=1}
// R4.16 H after toggle inWindow=true frame=100x40 view{hidden=false alpha=1} super1{hidden=false alpha=0} super2{hidden=false alpha=1}
// R4.17 Z after toggle inWindow=true frame=0x40 view{hidden=false alpha=1} super1{hidden=false alpha=1} super2{hidden=false alpha=1}
// R4.18 O after toggle inWindow=true frame=100x40 view{hidden=false alpha=1} super1{hidden=false alpha=0.5} super2{hidden=false alpha=1}
// R4.19 X after toggle inWindow=false frame=0x0 view{hidden=false alpha=1} super1{hidden=false alpha=1}
// R4.20 H make=0 dismantle=0
// R4.21 Z make=1 dismantle=0
// R4.22 O make=1 dismantle=0
// R4.23 X make=1 dismantle=0
// --- R11
// R11.02 C makeNSView superview=false window=false scheme=dark enabled=false dir=rtl font=set anim=false noAnim=false
// R11.05 C updateNSView superview=true window=false read=0 scheme=dark enabled=false dir=rtl font=set anim=false noAnim=false
// R11.07 W makeNSView superview=false window=false scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=false
// R11.10 W updateNSView superview=true window=false read=0 scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=false
// R11.21 -- withAnimation read change
// R11.22 W updateNSView superview=true window=true read=1 scheme=dark enabled=true dir=ltr font=nil anim=true noAnim=false
// R11.23 -- plain read change
// R11.24 W updateNSView superview=true window=true read=2 scheme=dark enabled=true dir=ltr font=nil anim=false noAnim=false
// R11.25 -- withAnimation frame change
// R11.26 W frame width after animated change: last=300 distinctWidthsSeen>2=true final=300
// R2 sweep: intrinsic 120x40 in .frame(300x200), by content-hugging priority: 1000->120x40 1->300x200 249->300x200 250->300x200 251->300x200 255->300x200 260->300x200 265->120x40 270->120x40 275->120x40 300->120x40 400->120x40 500->120x40 749->120x40 750->120x40 751->120x40 999->120x40 1000->120x40
// R2 sweep: intrinsic 120x40 in .frame(50x20), by compression-resistance priority: 1->50x20 1->50x20 249->50x20 250->50x20 500->50x20 600->50x20 700->50x20 725->50x20 730->50x20 735->50x20 740->50x20 745->120x40 749->120x40 750->120x40 751->120x40 999->120x40 1000->120x40
//
// FINDINGS (what the rulings rest on; each line is read off the output above):
//  R0  order: makeCoordinator, makeNSView (no superview, no window; the environment is already there), then ONE
//      updateNSView (superview set, window not yet). sizeThatFits is asked with the proposal, 0x0 (minimum), infxinf
//      (maximum) and nilxnil (ideal). A window close alone dismantles nothing; the hosting view's release does.
//  R1  updateNSView runs after make, then only when the representable VALUE changed (a field-wise comparison, no
//      Equatable needed: S, D, E and Q all stayed at 0 for a parent re-render, a sibling's state, a resize) or an
//      @Environment the representable DECLARES changed (V: colorScheme 1 and 1). P re-ran on every parent re-render
//      because its fields (an enum holding a CGSize, optionals) cannot be compared. isEnabled and colorScheme without
//      a declared @Environment cause no update (D: .disabled toggled, 0 updates; the context still reads them).
//  R2  a non-nil sizeThatFits answer is the size, whatever the proposal. Without one, per axis: a noIntrinsicMetric axis
//      takes the proposal (0 on a nil proposal, .fixedSize gave 0x0); an intrinsic axis takes the proposal when the
//      content-hugging priority is 260 or less (default 250: it stretches, 400x300 in a 400x300 frame) and the
//      intrinsic size from 265 up; below the intrinsic size it takes the proposal when the compression priority is
//      740 or less and keeps the intrinsic size from 745 up (default 750: 50x20 -> 120x40); a nil proposal gives the
//      intrinsic size (.fixedSize 120x40, a ScrollView's height 40). invalidateIntrinsicContentSize re-measures (frame
//      120x40 -> 200x60; sizeThatFits asked once more). The bands 261..264 and 741..744 are unmeasured.
//  R3  `if` removal: updateNSView (the parent re-rendered), then dismantleNSView with the view STILL in its superview
//      and window, then onDisappear. `.id` change: the new view is made and updated BEFORE the old one is dismantled
//      (old still in its window), and the new one reaches the window after. Release of the hosting view: dismantle with
//      a superview and no window. LazyVStack scroll-off fired onDisappear and did not dismantle (the view stayed in its
//      window; scroll-back made nothing new).
//  R4  .opacity(0) and .opacity(0.5): the view stays in the window, its own alpha 1 and isHidden false, a wrapper
//      SUPERVIEW carries the alpha (0, 0.5); .frame(width: 0): kept, in the window, frame 0x40, no dismantle;
//      .hidden(): made and updated, in a superview, never in a window, frame 0x0, no dismantle.
//  R11 the context carries the environment in make and in update (colorScheme, isEnabled false under .disabled,
//      layoutDirection rtl, font set); transaction.animation is set in an update under withAnimation and nil under a
//      plain change; a frame change under withAnimation animates the NSView's frame (several widths, ending 300).
import SwiftUI
import AppKit

// MARK: - Logging

@MainActor enum Log {
    static var seq = 0
    static var arm = ""
    static var muted = false
    static func begin(_ name: String) { arm = name; seq = 0; print("--- \(name)") }
    static func p(_ text: String) {
        if muted { return }
        seq += 1
        print("\(arm).\(seq < 10 ? "0" : "")\(seq) \(text)")
    }
}

@MainActor enum Registry {
    static var views: [String: LogView] = [:]
    static var counts: [String: Int] = [:]
    static func bump(_ key: String) { counts[key, default: 0] += 1 }
    static func take(_ key: String) -> Int { let c = counts[key, default: 0]; counts[key] = 0; return c }
}

func fmt(_ s: CGSize) -> String { "\(fm(s.width))x\(fm(s.height))" }
func fm(_ v: CGFloat) -> String { v.isFinite ? String(format: "%g", Double(v)) : "inf" }
func fmtP(_ p: ProposedViewSize) -> String {
    func one(_ v: CGFloat?) -> String { v.map { fm($0) } ?? "nil" }
    return "\(one(p.width))x\(one(p.height))"
}

final class LogView: NSView {
    let name: String
    var intrinsic = NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    var logFrames = true
    init(tag: String) { self.name = tag; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { intrinsic }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if logFrames { MainActor.assumeIsolated { Log.p("\(name) setFrameSize \(fmt(newSize))") } }
    }
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        MainActor.assumeIsolated { Log.p("\(name) moveToSuperview \(superview == nil ? "nil" : "set")") }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        MainActor.assumeIsolated { Log.p("\(name) moveToWindow \(window == nil ? "nil" : "set")") }
    }
    override var isHidden: Bool { didSet { MainActor.assumeIsolated { Log.p("\(name) isHidden=\(isHidden)") } } }
    override var alphaValue: CGFloat { didSet { MainActor.assumeIsolated { Log.p("\(name) alphaValue=\(fm(alphaValue))") } } }
    override func layout() { super.layout(); MainActor.assumeIsolated { Registry.bump("\(name).layout") } }
}

final class Coord { let tag: String; init(_ t: String) { tag = t } }

enum Fits { case none, fixed(CGSize), echo }

struct Rep: NSViewRepresentable {
    var tag: String
    var read = 0
    var intrinsic: NSSize? = nil
    var fits: Fits = .none
    var hugging: NSLayoutConstraint.Priority? = nil
    var compression: NSLayoutConstraint.Priority? = nil
    var logSizes = true
    var logFits = true

    func makeCoordinator() -> Coord { Log.p("\(tag) makeCoordinator"); Registry.bump("\(tag).coordinator"); return Coord(tag) }

    func makeNSView(context: Context) -> LogView {
        let v = LogView(tag: tag)
        v.logFrames = logSizes
        if let intrinsic { v.intrinsic = intrinsic }
        if let hugging { v.setContentHuggingPriority(hugging, for: .horizontal); v.setContentHuggingPriority(hugging, for: .vertical) }
        if let compression {
            v.setContentCompressionResistancePriority(compression, for: .horizontal)
            v.setContentCompressionResistancePriority(compression, for: .vertical)
        }
        Registry.views[tag] = v
        Registry.bump("\(tag).make")
        if logSizes { Log.p("\(tag) makeNSView superview=\(v.superview != nil) window=\(v.window != nil) \(envLine(context))") }
        return v
    }

    func updateNSView(_ v: LogView, context: Context) {
        Registry.bump("\(tag).update")
        if logSizes { Log.p("\(tag) updateNSView superview=\(v.superview != nil) window=\(v.window != nil) read=\(read) \(envLine(context))") }
    }

    static func dismantleNSView(_ v: LogView, coordinator: Coord) {
        Registry.bump("\(v.name).dismantle")
        Log.p("\(v.name) dismantleNSView superview=\(v.superview != nil) window=\(v.window != nil)")
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LogView, context: Context) -> CGSize? {
        Registry.bump("\(tag).fits")
        let answer: CGSize?
        switch fits {
        case .none: answer = nil
        case .fixed(let s): answer = s
        case .echo:
            func axis(_ v: CGFloat?, _ d: CGFloat) -> CGFloat { guard let v else { return d }; return v.isFinite ? v : 500 }
            answer = CGSize(width: axis(proposal.width, 77), height: axis(proposal.height, 33))
        }
        if logSizes && logFits { Log.p("\(tag) sizeThatFits proposal=\(fmtP(proposal)) -> \(answer.map(fmt) ?? "nil")") }
        return answer
    }

    func envLine(_ c: Context) -> String {
        let e = c.environment
        return "scheme=\(e.colorScheme == .dark ? "dark" : "light") enabled=\(e.isEnabled) dir=\(e.layoutDirection == .rightToLeft ? "rtl" : "ltr") font=\(e.font == nil ? "nil" : "set") anim=\(c.transaction.animation != nil) noAnim=\(c.transaction.disablesAnimations)"
    }
}

struct SimpleRep: NSViewRepresentable {
    var tag: String
    var read = 0
    func makeNSView(context: Context) -> LogView { let v = LogView(tag: tag); Registry.views[tag] = v; Registry.bump("\(tag).make"); return v }
    func updateNSView(_ v: LogView, context: Context) { Registry.bump("\(tag).update") }
}

struct EnvRep: NSViewRepresentable {
    var tag: String
    @Environment(\.colorScheme) var scheme
    func makeNSView(context: Context) -> LogView { let v = LogView(tag: tag); Registry.views[tag] = v; Registry.bump("\(tag).make"); return v }
    func updateNSView(_ v: LogView, context: Context) { Registry.bump("\(tag).update") }
}

struct EqRep: NSViewRepresentable, Equatable {
    var tag: String
    var read = 0
    func makeNSView(context: Context) -> LogView { let v = LogView(tag: tag); Registry.views[tag] = v; Registry.bump("\(tag).make"); return v }
    func updateNSView(_ v: LogView, context: Context) { Registry.bump("\(tag).update") }
}

// MARK: - Model and views

@MainActor final class Model: ObservableObject {
    @Published var read = 0
    @Published var unread = 0
    @Published var disabled = false
    @Published var show = true
    @Published var gen = 0
    @Published var hide = false
    @Published var wide = false
    @Published var opacityZero = false
    @Published var zeroWidth = false
}

@MainActor final class Model2: ObservableObject { @Published var sibling = 0 }

struct Sib: View {
    @ObservedObject var m2: Model2
    var body: some View { Text("sib \(m2.sibling)") }
}

struct R1Root: View {
    @ObservedObject var m: Model
    let m2: Model2
    var body: some View {
        VStack {
            Text("unread \(m.unread)")
            Sib(m2: m2)
            HStack {
                Rep(tag: "P", read: m.read, logSizes: false).frame(width: 60, height: 40)
                SimpleRep(tag: "S", read: m.read).frame(width: 60, height: 40)
                SimpleRep(tag: "D", read: m.read).frame(width: 60, height: 40).disabled(m.disabled)
                EnvRep(tag: "V").frame(width: 60, height: 40)
                EqRep(tag: "E", read: m.read).frame(width: 60, height: 40)
                EqRep(tag: "Q", read: m.read).equatable().frame(width: 60, height: 40)
            }
        }.frame(width: 440, height: 300)
    }
}

@MainActor func makeWindow(_ view: AnyView, size: NSSize = NSSize(width: 400, height: 300)) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable],
                     backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.contentView = NSHostingView(rootView: view)
    w.setFrameTopLeftPoint(NSPoint(x: 20, y: NSScreen.main!.frame.height - 40))
    w.orderFront(nil)
    return w
}

/// Closes `w` and drops its hosting view, so SwiftUI tears the hierarchy down (closing alone does not).
@MainActor func release(_ w: NSWindow, muted: Bool = true) async {
    let was = Log.muted
    Log.muted = muted
    w.close(); await settle(150)
    w.contentView = nil; await settle(150)
    Log.muted = was
}

@MainActor func settle(_ ms: UInt64 = 300) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }

@MainActor func report(_ label: String, _ keys: [String]) {
    let parts = keys.map { "\($0)=\(Registry.take($0))" }
    Log.p("\(label): " + parts.joined(separator: " "))
}

// MARK: - Arms

@MainActor func armR0() async {
    Log.begin("R0")
    let w = makeWindow(AnyView(Rep(tag: "A", fits: .fixed(CGSize(width: 100, height: 50)))))
    await settle()
    report("totals", ["A.coordinator", "A.make", "A.update", "A.fits"])
    Log.p("-- closing the window, then dropping its hosting view")
    w.close(); await settle()
    Log.p("after close alone: dismantles=\(Registry.counts["A.dismantle", default: 0])")
    w.contentView = nil; await settle()
    Log.p("after the hosting view is released: dismantles=\(Registry.counts["A.dismantle", default: 0])")
}

@MainActor func armR1() async {
    Log.begin("R1")
    let m = Model(), m2 = Model2()
    let w = makeWindow(AnyView(R1Root(m: m, m2: m2)), size: NSSize(width: 440, height: 300))
    w.appearance = NSAppearance(named: .aqua)
    await settle()
    let keys = ["P.update", "S.update", "D.update", "V.update", "E.update", "Q.update"]
    report("initial incl. the switch to aqua (P Rep with sizeThatFits, S plain, D plain+.disabled, V reads @Environment, E Equatable, Q .equatable())", keys + ["P.make"]); _ = keys
    m.unread += 1; await settle()
    report("parent @State not read by the representables", keys)
    m2.sibling += 1; await settle()
    report("unrelated sibling state (stands in for hover)", keys)
    m.read += 1; await settle()
    report("a value the representables read changes", keys)
    m.disabled = true; await settle()
    report("isEnabled false", keys)
    m.disabled = false; await settle()
    report("isEnabled true", keys)
    w.appearance = NSAppearance(named: .darkAqua); await settle()
    report("colorScheme dark", keys)
    w.appearance = NSAppearance(named: .aqua); await settle()
    report("colorScheme light", keys)
    w.setContentSize(NSSize(width: 480, height: 330)); await settle()
    report("window resize", keys)
    await release(w)
}

struct Scene2: View {
    let content: AnyView
    var body: some View { content.frame(width: 400, height: 300) }
}

@MainActor func runCase(_ name: String, tags: [String], _ content: AnyView, extra: (() async -> Void)? = nil) async {
    Log.p("case \(name)")
    let w = makeWindow(AnyView(Scene2(content: content)))
    await settle()
    for t in tags { if let v = Registry.views[t] { Log.p("\(t) final frame=\(fmt(v.frame.size)) origin=\(fm(v.frame.origin.x)),\(fm(v.frame.origin.y))") } }
    if let extra { await extra() }
    await release(w)
    Registry.views.removeAll()
}

@MainActor func armR2() async {
    Log.begin("R2")
    let fixed = Fits.fixed(CGSize(width: 100, height: 50))
    await runCase("fits fixed, plain", tags: ["F"], AnyView(Rep(tag: "F", fits: fixed)))
    await runCase("fits fixed, .frame(200x100)", tags: ["F"], AnyView(Rep(tag: "F", fits: fixed).frame(width: 200, height: 100)))
    await runCase("fits fixed, HStack with Text", tags: ["F"], AnyView(HStack { Rep(tag: "F", fits: fixed); Text("x") }))
    await runCase("fits fixed, .fixedSize()", tags: ["F"], AnyView(Rep(tag: "F", fits: fixed).fixedSize()))
    await runCase("fits echo, plain", tags: ["F"], AnyView(Rep(tag: "F", fits: .echo)))
    await runCase("fits echo, .frame(200x100)", tags: ["F"], AnyView(Rep(tag: "F", fits: .echo).frame(width: 200, height: 100)))
    await runCase("fits echo, .fixedSize()", tags: ["F"], AnyView(Rep(tag: "F", fits: .echo).fixedSize()))
    let ints = NSSize(width: 120, height: 40)
    await runCase("intrinsic 120x40, plain", tags: ["I"], AnyView(Rep(tag: "I", intrinsic: ints)))
    await runCase("intrinsic 120x40, .frame(300x200)", tags: ["I"], AnyView(Rep(tag: "I", intrinsic: ints).frame(width: 300, height: 200)))
    await runCase("intrinsic 120x40, .frame(50x20)", tags: ["I"], AnyView(Rep(tag: "I", intrinsic: ints).frame(width: 50, height: 20)))
    await runCase("intrinsic 120x40, hugging 1000, .frame(300x200)", tags: ["I"],
                  AnyView(Rep(tag: "I", intrinsic: ints, hugging: NSLayoutConstraint.Priority(1000)).frame(width: 300, height: 200)))
    await runCase("intrinsic 120x40, compression 1, .frame(50x20)", tags: ["I"],
                  AnyView(Rep(tag: "I", intrinsic: ints, compression: NSLayoutConstraint.Priority(1)).frame(width: 50, height: 20)))
    await runCase("intrinsic 120x40, HStack with Text", tags: ["I"], AnyView(HStack { Rep(tag: "I", intrinsic: ints); Text("x") }))
    await runCase("intrinsic 120x40, .fixedSize()", tags: ["I"], AnyView(Rep(tag: "I", intrinsic: ints).fixedSize()))
    await runCase("intrinsic 120x40, ScrollView", tags: ["I"], AnyView(ScrollView { Rep(tag: "I", intrinsic: ints) }))
    let wideOnly = NSSize(width: 120, height: NSView.noIntrinsicMetric)
    await runCase("intrinsic width 120 only, plain", tags: ["I"], AnyView(Rep(tag: "I", intrinsic: wideOnly)))
    await runCase("intrinsic width 120 only, .fixedSize()", tags: ["I"], AnyView(Rep(tag: "I", intrinsic: wideOnly).fixedSize()))
    for p in [1, 249, 250, 251, 255, 260, 265, 270, 275, 300, 400, 500, 749, 750, 751, 999, 1000] {
        await runCase("intrinsic 120x40, hugging \(p), .frame(300x200)", tags: ["I"],
                      AnyView(Rep(tag: "I", intrinsic: ints, hugging: NSLayoutConstraint.Priority(Float(p)), logSizes: false).frame(width: 300, height: 200)))
    }
    for p in [1, 249, 250, 500, 600, 700, 725, 730, 735, 740, 745, 749, 750, 751, 999, 1000] {
        await runCase("intrinsic 120x40, compression \(p), .frame(50x20)", tags: ["I"],
                      AnyView(Rep(tag: "I", intrinsic: ints, compression: NSLayoutConstraint.Priority(Float(p)), logSizes: false).frame(width: 50, height: 20)))
    }
    await runCase("no intrinsic, plain", tags: ["N"], AnyView(Rep(tag: "N")))
    await runCase("no intrinsic, .frame(300x200)", tags: ["N"], AnyView(Rep(tag: "N").frame(width: 300, height: 200)))
    await runCase("no intrinsic, .fixedSize()", tags: ["N"], AnyView(Rep(tag: "N").fixedSize()))
    await runCase("no intrinsic, HStack with Text", tags: ["N"], AnyView(HStack { Rep(tag: "N"); Text("x") }))
    await runCase("no intrinsic, VStack with Text", tags: ["N"], AnyView(VStack { Rep(tag: "N"); Text("x") }))
    await runCase("no intrinsic, ScrollView", tags: ["N"], AnyView(ScrollView { Rep(tag: "N") }))
    await runCase("no intrinsic, ScrollView with frame(height: 80)", tags: ["N"], AnyView(ScrollView { Rep(tag: "N").frame(height: 80) }))
    // invalidateIntrinsicContentSize re-measures?
    Log.p("case invalidateIntrinsicContentSize (hugging 1000, compression 1000)")
    let w = makeWindow(AnyView(Scene2(content: AnyView(Rep(tag: "V", intrinsic: ints, hugging: NSLayoutConstraint.Priority(1000),
                                                          compression: NSLayoutConstraint.Priority(1000), logSizes: false)))))
    await settle()
    let v = Registry.views["V"]!
    Log.p("V before frame=\(fmt(v.frame.size))")
    v.intrinsic = NSSize(width: 200, height: 60)
    v.invalidateIntrinsicContentSize(); await settle()
    Log.p("V after invalidate frame=\(fmt(v.frame.size))")
    await release(w)
    Registry.views.removeAll()
    Log.p("case invalidate with sizeThatFits")
    let w3 = makeWindow(AnyView(Scene2(content: AnyView(Rep(tag: "V", fits: .fixed(CGSize(width: 100, height: 50)), logSizes: false)))))
    await settle()
    _ = Registry.take("V.fits")
    Registry.views["V"]!.invalidateIntrinsicContentSize(); await settle()
    Log.p("V sizeThatFits calls after invalidate=\(Registry.take("V.fits"))")
    await release(w3)
}

struct R3Root: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack {
            if m.show {
                Rep(tag: "A").frame(width: 100, height: 50)
                    .onAppear { Log.p("A onAppear") }
                    .onDisappear { Log.p("A onDisappear") }
            }
            Rep(tag: m.gen == 0 ? "B0" : "B1").id(m.gen).frame(width: 100, height: 50)
                .onAppear { Log.p("B onAppear gen=\(m.gen)") }
                .onDisappear { Log.p("B onDisappear") }
        }.frame(width: 400, height: 300)
    }
}

struct R3Lazy: View {
    @ObservedObject var m: Model
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(0..<200, id: \.self) { i in
                        if i == 0 { Rep(tag: "L").frame(height: 40).onDisappear { Log.p("L onDisappear") } }
                        else { Text("row \(i)").frame(height: 40) }
                    }
                }
            }
            .onChange(of: m.gen) { _, _ in proxy.scrollTo(150, anchor: .top) }
        }.frame(width: 400, height: 300)
    }
}

@MainActor func armR3() async {
    Log.begin("R3")
    let m = Model()
    let w = makeWindow(AnyView(R3Root(m: m)))
    await settle()
    Log.p("-- if removal of A")
    m.show = false; await settle()
    Log.p("-- .id change of B")
    m.gen = 1; await settle()
    Log.p("-- window close")
    w.close(); await settle()
    Log.p("after close alone: A.dismantle=\(Registry.counts["A.dismantle", default: 0]) B1.dismantle=\(Registry.counts["B1.dismantle", default: 0])")
    w.contentView = nil; await settle()
    Log.p("after the hosting view is released: B1.dismantle=\(Registry.counts["B1.dismantle", default: 0])")
    Log.p("-- LazyVStack scroll off")
    let m2 = Model()
    let w2 = makeWindow(AnyView(R3Lazy(m: m2)))
    await settle()
    m2.gen = 1; await settle(500)
    report("after scroll", ["L.make", "L.dismantle"])
    if let l = Registry.views["L"] { Log.p("L after scroll off: superview=\(l.superview != nil) window=\(l.window != nil) hidden=\(l.isHidden)") }
    Log.p("-- LazyVStack scroll back")
    m2.gen = 2; await settle(500)
    report("after scroll back", ["L.make", "L.dismantle"])
    await release(w2, muted: false)
    report("after the lazy window is released", ["L.dismantle"])
}

struct R4Root: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(spacing: 20) {
            Rep(tag: "H", logSizes: false).frame(width: 100, height: 40).opacity(m.hide ? 0 : 1)
            Rep(tag: "Z", logSizes: false).frame(width: m.zeroWidth ? 0 : 100, height: 40)
            Rep(tag: "O", logSizes: false).frame(width: 100, height: 40).opacity(m.opacityZero ? 0.5 : 1)
            Rep(tag: "X", logSizes: false).frame(width: 100, height: 40).hidden()
        }.frame(width: 400, height: 300)
    }
}

@MainActor func chain(_ v: NSView) -> String {
    var parts: [String] = []
    var cur: NSView? = v
    var depth = 0
    while let c = cur, depth < 3 {
        parts.append("\(c === v ? "view" : "super\(depth)"){hidden=\(c.isHidden) alpha=\(fm(c.alphaValue))}")
        cur = c.superview; depth += 1
    }
    return parts.joined(separator: " ")
}

@MainActor func armR4() async {
    Log.begin("R4")
    let m = Model()
    let w = makeWindow(AnyView(R4Root(m: m)))
    await settle()
    let initial = ["H", "Z", "O", "X"]
    for t in initial { Log.p("\(t) initial inWindow=\(Registry.views[t]?.window != nil) frame=\(Registry.views[t].map { fmt($0.frame.size) } ?? "-") \(Registry.views[t].map(chain) ?? "-")") }
    _ = Registry.take("H.make"); _ = Registry.take("H.dismantle")
    m.hide = true; m.zeroWidth = true; m.opacityZero = true; await settle()
    for t in initial { Log.p("\(t) after toggle inWindow=\(Registry.views[t]?.window != nil) frame=\(Registry.views[t].map { fmt($0.frame.size) } ?? "-") \(Registry.views[t].map(chain) ?? "-")") }
    for t in initial { Log.p("\(t) make=\(Registry.counts["\(t).make", default: 0]) dismantle=\(Registry.counts["\(t).dismantle", default: 0])") }
    await release(w)
}

@MainActor func armR11() async {
    Log.begin("R11")
    let m = Model()
    let root = AnyView(
        VStack {
            Rep(tag: "C", read: 0).frame(width: 100, height: 40)
                .environment(\.layoutDirection, .rightToLeft).font(.title).disabled(true)
                .environment(\.colorScheme, .dark)
            AnimRoot(m: m)
        }.frame(width: 400, height: 300))
    let w = makeWindow(root)
    await settle()
    Log.p("-- withAnimation read change")
    withAnimation(.easeInOut(duration: 0.3)) { m.read += 1 }
    await settle(500)
    Log.p("-- plain read change")
    m.read += 1; await settle()
    Log.p("-- withAnimation frame change")
    Registry.views["W"]?.logFrames = false
    var sizes: [String] = []
    withAnimation(.easeInOut(duration: 0.4)) { m.wide.toggle() }
    for _ in 0..<12 { await settle(50); if let v = Registry.views["W"] { sizes.append(fm(v.frame.size.width)) } }
    let distinct = Set(sizes).count
    Log.p("W frame width after animated change: last=\(sizes.last ?? "-") distinctWidthsSeen>2=\(distinct > 2) final=\(sizes.last ?? "-")")
    await release(w)
}

struct AnimRoot: View {
    @ObservedObject var m: Model
    var body: some View {
        Rep(tag: "W", read: m.read, logFits: false).frame(width: m.wide ? 300 : 100, height: 40)
    }
}

// MARK: - Main

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        Task { @MainActor in
            await armR0()
            await armR1()
            await armR2()
            await armR3()
            await armR4()
            await armR11()
            NSApp.terminate(nil)
        }
    }
}

@main struct Probe {
    static func main() {
        let app = NSApplication.shared
        let d = Delegate()
        app.delegate = d
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
