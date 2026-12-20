import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// iOS stage 5, task L3 (`UR-F`, the core side): the touch seam a platform's hosted views use to let MetalUI's scrollers take a
// touch (`NativeTouchHosting`), read through the headless recorder. SwiftUI's side is the stage 5 probes (`UT*`).

private struct NativeTouchCostFixture: Component {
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

@MainActor private func nativeTouchMeasure(_ w: TestWindow, _ body: () -> Void) throws -> (requests: Int, allocations: Int) {
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { body() })
    #else
    body()
    #endif
    return (w.lastFrameWork.elementRequests, allocations)
}

/// **A touch window with no hosted view costs what it did.** Measured on the base commit `adab4638a` (the spec and plan commit on
/// `09d82f6bd`) before this lane's first change, `SWIFT_DETERMINISTIC_HASHING=1`, third window of three: 45 element requests for the tap and for the drag's last frame, 4063 allocations for the tap and 13784 for the drag (7 frames). A
/// `tap` on "Go" and a 120-point scroll drag (`touchDown`, 5 `touchMove`, `touchUp`) through the harness touch verbs; the
/// request count is the last frame's. Mutation: `isNative` an optional class property allocated per session.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice")) @MainActor
func aTouchWindowWithNoHostedViewCostsWhatItDid() throws {
    var measured: [(tap: (requests: Int, allocations: Int), drag: (requests: Int, allocations: Int))] = []
    for _ in 0..<3 {
        let log = HarnessLog()
        let w = try harnessWindow(size: sz(200, 200)) { VStack(spacing: 0) { NativeTouchCostFixture(log: log) } }
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        let go = try w.element(label: "Go").frame
        let goPoint = pt(go.origin.x.value + go.size.width.value / 2, go.origin.y.value + go.size.height.value / 2)
        let tap = try nativeTouchMeasure(w) { w.tap(at: goPoint) }
        #expect(log.entries == ["go"])
        let start = pt(100, 150)
        let drag = try nativeTouchMeasure(w) {
            w.touchDown(at: start)
            for step in 1...5 { w.touchMove(to: pt(100, 150 - Float(step) * 24)) }
            w.touchUp(at: pt(100, 30))
        }
        measured.append((tap, drag))
    }
    let last = measured[2]
    #expect(last.tap.requests == 45 && last.drag.requests == 45, "requests \(last)")
    #if canImport(Darwin)
    #expect(last.tap.allocations <= 4063, "tap allocations \(last.tap.allocations)")
    #expect(last.drag.allocations <= 13784, "drag allocations \(last.drag.allocations)")
    #endif
}
