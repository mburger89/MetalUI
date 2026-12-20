#if os(iOS)
import Observation
import Testing
@testable import MetalUI
import UIKit
@testable import MetalUIUIKit

// `UIViewRepresentable` (ruling `UR-A`, `UR-B`, `UR-C`, record 521 (provisional)): the public protocol and its context over a real
// `UIKitWindow`. Before the UIKit host (stage 5 lane L2) the window does not conform to `NativeViewHosting`, so a hosted element
// takes the non-hosting fallback (`NV-J`): made, updated, measured and dismantled, never attached. That is what these tests read,
// through the public API and the rig only. SwiftUI's side is `docs/probes/swiftui-ios-uiviewrepresentable.swift` (`IR0`..`IR7`).

private let phone = CGSize(width: 390, height: 844)

/// What the representables log, in order.
@MainActor private final class Log {
    var lines: [String] = []
    var dismantled = 0
    var updateColorScheme: [ColorScheme] = []
    var updateAnimated: [Bool] = []
    /// The contexts the last updates received, so a test can call `animate` outside the update.
    var contexts: [UIViewRepresentableContext<Plain>] = []
    func count(_ line: String) -> Int { lines.filter { $0 == line }.count }
}

@Observable @MainActor private final class Model {
    var n = 0
    var show = true
    var gen = 0
    var dark = false
}

@MainActor private final class RepresentableProbeView: UIView {
    var intrinsic = CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
    override var intrinsicContentSize: CGSize { intrinsic }
}

/// A representable that is not `Equatable`: its update runs on every build.
private struct Plain: UIViewRepresentable {
    let log: Log
    var tag = 0
    var intrinsic = CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
    var hugging: UILayoutPriority = .defaultLow
    /// Vertical hugging; required, so a tall proposal does not stretch the height and only the width axis is read.
    var huggingVertical: UILayoutPriority = .required
    var compression: UILayoutPriority = .required - 1

    func makeCoordinator() -> Int { log.lines.append("makeCoordinator"); return 7 }
    func makeUIView(context: Context) -> RepresentableProbeView {
        log.lines.append("makeUIView \(context.coordinator)")
        let view = RepresentableProbeView()
        view.intrinsic = intrinsic
        view.setContentHuggingPriority(hugging, for: .horizontal)
        view.setContentHuggingPriority(huggingVertical, for: .vertical)
        view.setContentCompressionResistancePriority(compression, for: .horizontal)
        return view
    }
    func updateUIView(_ uiView: RepresentableProbeView, context: Context) {
        log.lines.append("updateUIView \(tag)")
        log.updateColorScheme.append(context.environment.colorScheme)
        log.updateAnimated.append(context.transaction.animation != nil)
        log.contexts.append(context)
    }
    static func dismantleUIView(_ uiView: RepresentableProbeView, coordinator: Int) { coordinator == 7 ? () : () }
    func sizeThatFits(_ proposal: ProposedSize, uiView: RepresentableProbeView, context: Context) -> CGSize? {
        log.lines.append("sizeThatFits")
        return nil
    }
}

/// The same, `Equatable` on `tag` alone: its update is skipped while the tag stands.
private struct Eq: UIViewRepresentable, @MainActor Equatable {
    let log: Log
    var tag = 0
    nonisolated static func == (a: Eq, b: Eq) -> Bool { a.tag == b.tag }
    func makeUIView(context: Context) -> RepresentableProbeView { log.lines.append("makeUIView"); return RepresentableProbeView() }
    func updateUIView(_ uiView: RepresentableProbeView, context: Context) { log.lines.append("updateUIView \(tag)") }
}

/// A representable that counts its dismantles.
private struct Counted: UIViewRepresentable {
    let log: Log
    var name = "a"
    final class Box { let log: Log; init(_ log: Log) { self.log = log } }
    func makeCoordinator() -> Box { Box(log) }
    func makeUIView(context: Context) -> RepresentableProbeView { log.lines.append("make \(name)"); return RepresentableProbeView() }
    func updateUIView(_ uiView: RepresentableProbeView, context: Context) {}
    static func dismantleUIView(_ uiView: RepresentableProbeView, coordinator: Box) { coordinator.log.dismantled += 1; coordinator.log.lines.append("dismantle") }
}

@MainActor private func draw(_ rig: UIKitTestSupport.AppRig, frames: Int = 3) {
    for _ in 0..<frames {
        rig.window.setNeedsRedraw()
        rig.window.drawFrameIfNeeded()
    }
}

@MainActor private func rig(@ElementBuilder _ content: @escaping @MainActor () -> some ElementGroup) throws -> UIKitTestSupport.AppRig {
    try UIKitTestSupport.app(points: phone, scale: 2) {
        ZStack(alignment: .topLeading) { content() }
            .frame(width: Pixels(300), height: Pixels(400), alignment: .topLeading)
    }
}

/// The size an element was laid out at, read through `onGeometryChange` (the view is never attached before the UIKit host).
@MainActor private final class Sizes { var value: [Float] = [] }

@Suite @MainActor struct UIViewRepresentableTests {
    // MARK: Lifecycle (probe `IR0`)

    /// **`IR0`, SwiftUI's order (Q1).** One frame: the coordinator, the view, one update, then the measurement.
    /// Mutation: the driver's `sizeThatFits` also runs `updateUIView` first (an update out of order, a second one in the log).
    @Test func aUIViewIsMadeThenUpdatedOnceAndMeasuredAfter() throws {
        let log = Log()
        let r = try rig { Plain(log: log) }
        draw(r, frames: 1)
        #expect(Array(log.lines.prefix(4)) == ["makeCoordinator", "makeUIView 7", "updateUIView 0", "sizeThatFits"], "\(log.lines)")
        draw(r)
        #expect(log.count("makeUIView 7") == 1 && log.count("makeCoordinator") == 1, "no second make while the element stays")
    }

    // MARK: Update frequency (`IR1`)

    /// **`IR1`, `NV-B`.** An `Equatable` representable is updated while its value changes and not otherwise.
    /// Mutation: `isUpToDate` answering `false` always (the equal builds update again).
    @Test func anEquatableRepresentableSkipsAnUpdateWhileEqual() throws {
        let log = Log()
        let model = Model()
        let r = try rig { Eq(log: log, tag: model.n / 2) }
        draw(r, frames: 6)
        let settled = log.count("updateUIView 0")
        draw(r, frames: 3)
        #expect(log.count("updateUIView 0") == settled, "no update while the value stands: \(log.lines)")
        model.n = 1; draw(r)
        #expect(log.count("updateUIView 0") == settled, "a parent write that leaves the value equal runs no update: \(log.lines)")
        model.n = 2; draw(r)
        #expect(log.count("updateUIView 1") == 1 && log.count("makeUIView") == 1, "\(log.lines)")
    }

    /// **`IR1`, `NV-B` (Q1's bump).** A value that is not `Equatable` counts as changed: a parent `@State` write updates it again.
    /// Mutation: none beyond the first test's (this one holds under `isUpToDate` returning `false`; it reddens when it returns `true`).
    @Test func aNonEquatableOneUpdatesOnEveryBuild() throws {
        let log = Log()
        let model = Model()
        let r = try rig { Plain(log: log, tag: 1); Text("bump \(model.n)") }
        draw(r)
        let before = log.count("updateUIView 1")
        #expect(before >= 1)
        model.n += 1; draw(r, frames: 1)
        #expect(log.count("updateUIView 1") > before, "an update ran again with an unchanged, non-Equatable value: \(log.lines)")
        #expect(log.count("makeUIView 7") == 1)
    }

    // MARK: Dismantle (`IR3`, Q1 to Q2)

    /// **Q1→Q2.** An `if` removes the element: dismantled once, and a view that comes back is a new one.
    /// Mutation: the driver's `dismantle` closure does nothing (`{ _, _ in }`).
    @Test func aRemovedRepresentableIsDismantledOnce() throws {
        let log = Log()
        let model = Model()
        let r = try rig { if model.show { Counted(log: log) } }
        draw(r)
        #expect(log.dismantled == 0)
        model.show = false; draw(r)
        #expect(log.dismantled == 1, "\(log.lines)")
        draw(r)
        #expect(log.dismantled == 1, "once")
        model.show = true; draw(r)
        #expect(log.count("make a") == 2, "a view that comes back is a new one: \(log.lines)")
    }

    /// **Q1→Q2, `NV-B`.** A changed `.id` makes the new view before it dismantles the old one.
    /// Mutation: the same `dismantleUIView` mutation as above (the old view is never dismantled).
    @Test func aChangedIDMakesTheNewViewBeforeDismantlingTheOld() throws {
        let log = Log()
        let model = Model()
        let r = try rig { Counted(log: log, name: "g\(model.gen)").id("g\(model.gen)") }
        draw(r)
        model.gen = 1; draw(r)
        let made = try #require(log.lines.firstIndex(of: "make g1"))
        let dismantled = try #require(log.lines.firstIndex(of: "dismantle"))
        #expect(made < dismantled, "\(log.lines)")
        #expect(log.dismantled == 1)
    }

    // MARK: Sizing (`IR2`, `NV-C`, `UR-C`)

    /// **`IR2`, `IR4` (`UR-C`).** A view with intrinsic 120 x 40 in a 300-wide `VStack`: 300 x 40 at hugging 250, 265 and 749 (it
    /// stretches), 120 wide at 750; compression 750 holds under a 50-wide frame and 745 shrinks; `.frame(width: 0)` overflows; a view with no intrinsic size takes the proposal, and 0 x 0 under `.fixedSize()`.
    /// Mutation: the driver's `intrinsics` reads `UIView.layoutFittingCompressedSize` instead of `intrinsicContentSize`; iOS using
    /// the macOS thresholds 263 and 743 (hugging 265 keeps, compression 745 holds).
    @Test func theIntrinsicSizeAndPrioritiesLayItOut() throws {
        func size(_ rep: Plain, fixedSize: Bool = false, frameWidth: Double? = nil) throws -> [Float] {
            let sizes = Sizes()
            let r = try UIKitTestSupport.app(points: phone, scale: 2) {
                ZStack(alignment: .topLeading) {
                    VStack(spacing: Pixels(0)) {
                        if let frameWidth {
                            rep.onGeometryChange(for: [Float].self, of: { [$0.size.width.value, $0.size.height.value] }) { sizes.value = $0 }
                                .frame(width: Pixels(Float(frameWidth)), alignment: .topLeading)
                        } else if fixedSize {
                            rep.fixedSize().onGeometryChange(for: [Float].self, of: { [$0.size.width.value, $0.size.height.value] }) { sizes.value = $0 }
                        } else {
                            rep.onGeometryChange(for: [Float].self, of: { [$0.size.width.value, $0.size.height.value] }) { sizes.value = $0 }
                        }
                    }
                    .frame(width: Pixels(300), alignment: .topLeading)
                }
                .frame(width: Pixels(300), height: Pixels(400), alignment: .topLeading)
            }
            draw(r)
            return sizes.value
        }
        let log = Log()
        let intrinsic = CGSize(width: 120, height: 40)
        let stretched = try size(Plain(log: log, intrinsic: intrinsic, hugging: UILayoutPriority(250)))
        #expect(stretched == [300, 40], "hugging 250 stretches: \(stretched)")
        // iOS (`UR-C`, probe `IR2`): hugging 749 fills, 750 keeps; the macOS thresholds (263) would keep at 265 and 300.
        #expect(try size(Plain(log: log, intrinsic: intrinsic, hugging: UILayoutPriority(265)))[0] == 300, "hugging 265 fills on iOS")
        #expect(try size(Plain(log: log, intrinsic: intrinsic, hugging: UILayoutPriority(749)))[0] == 300, "hugging 749 fills")
        #expect(try size(Plain(log: log, intrinsic: intrinsic, hugging: UILayoutPriority(750))) == [120, 40], "hugging 750 keeps its size")
        // Compression under a 50-wide proposal: 750 holds, 745 shrinks (`IR2`); a zero-wide frame leaves the view 120 wide (`IR4`).
        let held = try size(Plain(log: log, intrinsic: intrinsic, compression: UILayoutPriority(750)), frameWidth: 50)
        #expect(held[0] == 120, "compression 750 holds the intrinsic width: \(held)")
        let shrunk = try size(Plain(log: log, intrinsic: intrinsic, compression: UILayoutPriority(745)), frameWidth: 50)
        #expect(shrunk[0] == 50, "compression 745 shrinks to the proposal: \(shrunk)")
        let zero = try size(Plain(log: log, intrinsic: intrinsic, compression: UILayoutPriority(750)), frameWidth: 0)
        #expect(zero[0] == 120, ".frame(width: 0) leaves a 750-compression view at its intrinsic width: \(zero)")
        #expect(try size(Plain(log: log, intrinsic: intrinsic), fixedSize: true) == [120, 40])
        #expect(try size(Plain(log: log)) [0] == 300, "no intrinsic size takes the proposal")
        #expect(try size(Plain(log: log), fixedSize: true) == [0, 0], "no intrinsic size under `.fixedSize()` is 0 x 0")
    }

    /// **A switch beside a flexible field.** A real `UISwitch` and a `UITextField` in an `HStack` of the demo page's shape: the
    /// switch takes its intrinsic width, and its right edge is the stack's.
    @Test func aSwitchBesideAFieldKeepsItsIntrinsicWidth() throws {
        @MainActor final class Box { var switchSize: [Float] = []; var fieldSize: [Float] = [] }
        struct Sw: UIViewRepresentable {
            func makeUIView(context: Context) -> UISwitch { UISwitch(frame: .zero) }
            func updateUIView(_ v: UISwitch, context: Context) {}
        }
        struct Fd: UIViewRepresentable {
            func makeUIView(context: Context) -> UITextField {
                let f = UITextField(frame: .zero)
                f.borderStyle = .roundedRect
                f.placeholder = "A UITextField"
                return f
            }
            func updateUIView(_ v: UITextField, context: Context) {}
        }
        let box = Box()
        let r = try UIKitTestSupport.app(points: phone, scale: 3) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Pixels(12)) {
                    Text("row")
                    HStack(spacing: Pixels(12)) {
                        Fd().frame(maxWidth: .infinity).frame(height: Pixels(36))
                            .onGeometryChange(for: [Float].self, of: { [$0.size.width.value, $0.size.height.value] }) { box.fieldSize = $0 }
                        Sw().onGeometryChange(for: [Float].self, of: { [$0.size.width.value, $0.size.height.value] }) { box.switchSize = $0 }
                    }
                }
                .padding(Pixels(16))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        draw(r)
        let intrinsic = UISwitch(frame: .zero).intrinsicContentSize
        #expect(box.switchSize.first == Float(intrinsic.width), "switch \(box.switchSize) intrinsic \(intrinsic) field \(box.fieldSize)")
        #expect((box.fieldSize.first ?? 0) + 12 + (box.switchSize.first ?? 0) == 358, "field \(box.fieldSize) switch \(box.switchSize)")
    }

    // MARK: Context (`IR0`)

    /// **The context.** `colorScheme` and a `withAnimation` transaction reach `updateUIView`; a plain update sees no animation.
    /// Mutation: the driver passes `Transaction()` and `EnvironmentValues()` in place of the ones it was handed.
    @Test func theContextCarriesTheEnvironmentAndTheTransaction() throws {
        let log = Log()
        let model = Model()
        let r = try rig { Plain(log: log, tag: model.n).environment(\.colorScheme, model.dark ? .dark : .light) }
        draw(r)
        #expect(log.updateColorScheme.last == .light && log.updateAnimated.last == false)
        model.dark = true; draw(r, frames: 1)
        #expect(log.updateColorScheme.last == .dark, "the environment at the element: \(log.updateColorScheme)")
        withAnimation(.easeInOut(duration: 0.3)) { model.n = 1 }
        draw(r, frames: 1)
        #expect(log.updateAnimated.last == true, "an update made inside withAnimation sees its animation: \(log.updateAnimated)")
        model.n = 2; draw(r, frames: 1)
        #expect(log.updateAnimated.last == false)
    }

    // MARK: `animate(changes:completion:)` (`IR7`)

    /// **No animation, no UIKit animation.** With no animation in the transaction, `animate` runs `changes` and then `completion`
    /// before it returns.
    /// Mutation: `animate` runs `changes` inside `UIView.animate` even with no animation (the completion is not synchronous).
    @Test func animateWithoutAnAnimationRunsTheChangesAtOnce() throws {
        let log = Log()
        let r = try rig { Plain(log: log) }
        draw(r)
        let context = try #require(log.contexts.last)
        var order: [String] = []
        context.animate(changes: { order.append("changes") }, completion: { order.append("completion") })
        #expect(order == ["changes", "completion"], "\(order)")
    }

    /// **The curve mapping.** The three eases and linear map to their UIKit options, a spring to its damping ratio, anything else to
    /// ease-in-out; the duration is the animation's.
    /// Mutation: `.easeInOut` mapped to `.easeIn`.
    @Test func animateMapsAnEaseInOutToTheUIKitCurve() {
        func map(_ animation: Animation) -> (TimeInterval, UIViewAnimationMapping.Curve) {
            let m = UIViewAnimationMapping.uiKitAnimation(for: animation)
            return (m.duration, m.curve)
        }
        #expect(map(.easeInOut(duration: 0.3)) == (0.3, .easeInOut))
        #expect(map(.easeIn(duration: 0.2)) == (0.2, .easeIn))
        #expect(map(.easeOut(duration: 0.1)) == (0.1, .easeOut))
        #expect(map(.linear(duration: 0.4)) == (0.4, .linear))
        #expect(map(.timingCurve(0.1, 0.2, 0.3, 0.4, duration: 0.5)) == (0.5, .easeInOut), "any other curve: ease-in-out")
        let spring = map(.spring(duration: 0.5, bounce: 0.25))
        #expect(spring.0 == 0.5 && spring.1 == .spring(damping: 0.75))
        #expect(map(.spring(duration: 0.5, bounce: -0.5)).1 == .spring(damping: 1), "an overdamped spring is clamped to UIKit's 1")
        #expect(UIViewAnimationMapping.Curve.easeInOut.option == .curveEaseInOut && UIViewAnimationMapping.Curve.linear.option == .curveLinear)
    }

    /// **With an animation, UIKit runs it.** Inside `withAnimation` the changes still run before `animate` returns and the
    /// completion arrives later, from UIKit.
    /// Mutation: `completion` called at once on the animated path as well (the first expectation).
    @Test func animateWithAnAnimationCompletesLater() async throws {
        let log = Log()
        let model = Model()
        let r = try rig { Plain(log: log, tag: model.n) }
        draw(r)
        withAnimation(.easeInOut(duration: 0.05)) { model.n = 1 }
        draw(r, frames: 1)
        let context = try #require(log.contexts.last)
        var order: [String] = []
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            context.animate(changes: { order.append("changes") }, completion: { order.append("completion"); done.resume() })
            #expect(order == ["changes"], "the completion is not synchronous: \(order)")
        }
        #expect(order == ["changes", "completion"])
    }
}
#endif
