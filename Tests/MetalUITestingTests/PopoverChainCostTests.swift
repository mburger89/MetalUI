@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Foundation
import Testing

// The cost of a window with no popover, one closed popover and one open popover (`MN-AX`, record 485): the same fixture
// measured on master `4694a3f5` under `SWIFT_DETERMINISTIC_HASHING=1`, so the chained-popover change (an overload set and a
// pass behind `lastOpenPopovers.count > 1`) is shown to cost a single-popover app nothing. Master: none 7 requests / 492
// allocations, closed 7 / 498, open 12 / 851 (one idle redraw frame).

#if canImport(Darwin)
enum PopoverState { case none, closed, open }

@MainActor private final class CostFlag { var shown = false }

@MainActor private func idleFrame(_ state: PopoverState) throws -> (requests: Int, allocations: Int) {
    let flag = CostFlag()
    flag.shown = state == .open
    let binding = Binding(get: { flag.shown }, set: { flag.shown = $0 })
    let w = try TestWindow(size: Size(width: Pixels(400), height: Pixels(400))) {
        Column {
            Box().frame(width: Pixels(1), height: Pixels(190))
            Row {
                Box().frame(width: Pixels(150), height: Pixels(1))
                if state == .none {
                    Box().frame(width: Pixels(100), height: Pixels(50))
                } else {
                    Box().frame(width: Pixels(100), height: Pixels(50))
                        .popover(isPresented: binding) { Box().frame(width: Pixels(60), height: Pixels(30)) }
                }
            }
        }
    }
    defer { withExtendedLifetime(w) {} }
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    var frame = 0
    let counted = countAllocations { w.window.setNeedsRedraw(); w.advance(by: 0.05); frame = w.lastFrameWork.elementRequests }
    return (frame, counted ?? Int.max)
}

@MainActor
@Test(arguments: [("none", PopoverState.none, 7, 492), ("closed", .closed, 7, 498), ("open", .open, 12, 851)])
func aSinglePopoverCostsWhatItDid(name: String, state: PopoverState, requests: Int, allocations: Int) throws {
    let (r, a) = try idleFrame(state)
    print("MN-AX cost \(name): requests \(r) allocations \(a)")
    #expect(r == requests, "\(name) requests \(r)")
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(a <= allocations, "\(name) allocations \(a)")
    }
}
#endif
