import Foundation
@testable import MetalUI
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import Testing

// Task 4 (`UK-D`): touch routing adds one optional class reference to `Window` (nil until a touch arrives) and one `handleInput`
// call level. A desktop window, driven by mouse events only, costs what it cost on the base commit `17df5a3a`.

private struct TouchCostFixture: Component {
    let log: HarnessLog
    var content: some ElementGroup {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Button("Go") { log.add("go") }.frame(width: Pixels(100), height: Pixels(30))
                ForEach(Array(1..<20), id: \.self) { i in
                    Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20))
                }
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
}

private let touchCostNote: Comment =
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the allocation counts are not its to read"

@MainActor private func touchCostMeasure(_ w: TestWindow, _ body: () -> Void) throws -> (requests: Int, allocations: Int) {
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { body() })
    #else
    body()
    #endif
    return (w.lastFrameWork.elementRequests, allocations)
}

/// **A window that never sees a touch costs what it did.** Base commit `17df5a3a`, the same fixture and sequence, measured before the
/// change with mouse events only: 45 element requests for an idle frame and for a click on the button (its action ran), 2059 and 2222
/// allocations on the third window of a run (two warm ones first). Master `3e659053` (records 470 to 479 merged) measures the same
/// fixture at 1943 and 2106, 116 fewer on both with the requests unchanged, so the pins follow master. Mutation: a per-event allocation in `handleInput`, or a stored field
/// on `Window` that is not an optional reference.
@Test(.enabled(if: !rsVerifying, touchCostNote)) @MainActor func aDesktopWindowCostsWhatItDidWithTouchRouting() throws {
    var measured: [(idle: (requests: Int, allocations: Int), click: (requests: Int, allocations: Int))] = []
    for _ in 0..<3 {
        let log = HarnessLog()
        let w = try harnessWindow(size: sz(200, 200)) { VStack(spacing: 0) { TouchCostFixture(log: log) } }
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        let idle = try touchCostMeasure(w) { w.window.setNeedsRedraw(); w.tick() }
        let frame = try w.element(label: "Go").frame
        let target = pt(frame.origin.x.value + frame.size.width.value / 2, frame.origin.y.value + frame.size.height.value / 2)
        let click = try touchCostMeasure(w) { w.click(at: target) }
        #expect(log.entries == ["go"])
        measured.append((idle, click))
    }
    let last = measured[2]
    #expect(last.idle.requests == 45 && last.click.requests == 45, "requests \(last)")
    #if canImport(Darwin)
    #expect(last.idle.allocations == 1943, "idle allocations \(last.idle.allocations)")
    #expect(last.click.allocations == 2106, "click allocations \(last.click.allocations)")
    #endif
}
