#if canImport(MetalUIAppKit)
import AppKit
import Foundation
import MetalUI
import MetalUICore
import MetalUITesting
import Testing

// `NSViewRepresentable` itself (`NV-A`, `NV-C`, record 488): a real `NSView` hosted by the headless platform. The lifecycle and
// the registry are `NativeViewHostingTests`' (over a fake view); this file pins what is AppKit's: the public protocol's
// inference, the context, the `NSView` intrinsic size and priorities, and the coordinator.

@MainActor private final class NSLog {
    var lines: [String] = []
    var dismantledID: Int?
}

@MainActor private final class ProbeView: NSView {
    var intrinsic = NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    override var intrinsicContentSize: NSSize { intrinsic }
}

private struct ProbeRep: NSViewRepresentable, @MainActor Equatable {
    final class Coordinator { let id: Int; let log: NSLog; init(_ id: Int, _ log: NSLog) { self.id = id; self.log = log } }
    let log: NSLog
    var intrinsic = NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    var hugging: NSLayoutConstraint.Priority = .defaultLow
    var answer: CGSize?

    nonisolated static func == (a: ProbeRep, b: ProbeRep) -> Bool { a.intrinsic == b.intrinsic && a.hugging == b.hugging && a.answer == b.answer }

    func makeCoordinator() -> Coordinator { log.lines.append("coordinator"); return Coordinator(42, log) }
    func makeNSView(context: Context) -> ProbeView {
        log.lines.append("make coordinator=\(context.coordinator.id) enabled=\(context.environment.isEnabled)")
        let view = ProbeView()
        view.intrinsic = intrinsic
        view.setContentHuggingPriority(hugging, for: .horizontal)
        view.setContentHuggingPriority(hugging, for: .vertical)
        return view
    }
    func updateNSView(_ nsView: ProbeView, context: Context) { log.lines.append("update") }
    static func dismantleNSView(_ nsView: ProbeView, coordinator: Coordinator) { coordinator.log.dismantledID = coordinator.id }
    func sizeThatFits(_ proposal: ProposedSize, nsView: ProbeView, context: Context) -> CGSize? { answer }
}

@MainActor private func probeWindow(fixedSize: Bool = false, _ rep: @escaping @MainActor () -> ProbeRep) throws -> TestWindow {
    let w = try harnessWindow(size: sz(400, 300)) {
        ZStack(alignment: .topLeading) {
            if fixedSize { rep().fixedSize() } else { rep().frame(width: Pixels(300), height: Pixels(200)) }
        }.frame(width: Pixels(400), height: Pixels(300), alignment: .topLeading)
    }
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

/// The protocol infers (`LayoutState`, `PrepaintState`), the hooks run in SwiftUI's order with a context, and the view is a real
/// `NSView` the platform attached. Mutation: the context's coordinator replaced by a fresh one per call (`id` differs).
@Test @MainActor func anNSViewRepresentableRunsItsHooksInOrderWithAContext() throws {
    let log = NSLog()
    let w = try probeWindow { ProbeRep(log: log) }
    #expect(log.lines == ["coordinator", "make coordinator=42 enabled=true", "update"], "\(log.lines)")
    #expect(w.attachedNativeViews.values.first is ProbeView)
    w.close()
    #expect(log.dismantledID == 42, "dismantleNSView got the coordinator makeCoordinator made")
}

/// `NSView.intrinsicContentSize` and the hugging priority size the view (`NV-C`, probe R2): no intrinsic size fills the frame,
/// a default intrinsic one stretches, a hugging one keeps its size, `sizeThatFits` is the answer.
/// Mutation: `noIntrinsicMetric` read as a size of -1 (0 wide), or the priority ignored.
@Test @MainActor func anNSViewIsSizedByItsIntrinsicSizeAndPriorities() throws {
    func size(_ rep: ProbeRep, _ log: NSLog, fixedSize: Bool = false) throws -> [Float] {
        let w = try probeWindow(fixedSize: fixedSize) { rep }
        let p = try #require(w.nativeViewPlacements.first)
        return [p.frame.size.width.value, p.frame.size.height.value]
    }
    let log = NSLog()
    #expect(try size(ProbeRep(log: log), log) == [300, 200], "no intrinsic size: the frame")
    #expect(try size(ProbeRep(log: log, intrinsic: NSSize(width: 80, height: 20)), log) == [300, 200], "hugging 250 stretches")
    #expect(try size(ProbeRep(log: log, intrinsic: NSSize(width: 80, height: 20), hugging: .required), log) == [80, 20])
    #expect(try size(ProbeRep(log: log), log, fixedSize: true) == [0, 0], "`.fixedSize()` of a view with no intrinsic size is 0x0 (probe R2)")
    #expect(try size(ProbeRep(log: log, intrinsic: NSSize(width: 80, height: 20)), log, fixedSize: true) == [80, 20])
    #expect(try size(ProbeRep(log: log, intrinsic: NSSize(width: 80, height: 20), answer: CGSize(width: 10, height: 11)), log) == [10, 11])
}
#endif
