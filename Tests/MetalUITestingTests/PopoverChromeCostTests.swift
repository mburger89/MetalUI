@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Foundation
import Testing

// The cost of an open popover that sets its panel's shape (`MN-AZ`, record 532): the same element requests as a
// plain open popover (12, `PopoverChainCostTests`) and no more allocations than a same-process popover carrying two
// `.presentationBackground` scopes, which writes the same number of preferences. A popover without the modifiers is
// pinned by `aSinglePopoverCostsWhatItDid`, unchanged.

#if canImport(Darwin)
@MainActor private func openFrame<P: ElementGroup>(_ content: @escaping @MainActor () -> P) throws
    -> (requests: Int, allocations: Int) {
    let binding = Binding(get: { true }, set: { (_: Bool) in })
    let w = try TestWindow(size: Size(width: Pixels(400), height: Pixels(400))) {
        Column {
            Box().frame(width: Pixels(1), height: Pixels(190))
            Row {
                Box().frame(width: Pixels(150), height: Pixels(1))
                Box().frame(width: Pixels(100), height: Pixels(50)).popover(isPresented: binding) { content() }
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
@Test func anOpenPopoverWithItsShapeSetCostsNoMoreThanAPresentationBackground() throws {
    let control = try openFrame {
        Box().frame(width: Pixels(60), height: Pixels(30))
            .presentationBackground(Color.red).presentationBackground(Color.red)
    }
    let shaped = try openFrame {
        Box().frame(width: Pixels(60), height: Pixels(30))
            .popoverContentPadding(6).presentationCornerRadius(14)
    }
    print("MN-AZ cost control: requests \(control.requests) allocations \(control.allocations)")
    print("MN-AZ cost shaped: requests \(shaped.requests) allocations \(shaped.allocations)")
    #expect(control.requests == 12, "\(control.requests)")
    #expect(shaped.requests == 12, "\(shaped.requests)")
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(shaped.allocations <= control.allocations, "\(shaped.allocations) against \(control.allocations)")
    }
}
#endif
