import Testing
import Foundation
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import MetalUIPlatform
@testable import MetalUI

// What the iOS picker looks cost a desktop window (`UC-K`, spec §2.3): nothing. The literals were measured on this branch's
// base `e12574e6` (before `Picker` and `PickerMenuLabel` read `usesTouchStyles`) with `SWIFT_DETERMINISTIC_HASHING=1`.

private struct Counts: Equatable, CustomStringConvertible {
    var requests = 0, allocations = 0, rects = 0
    var description: String { "requests \(requests), allocations \(allocations), rects \(rects)" }
}

/// A segmented, a menu, a radio-group and a labels-hidden segmented picker.
@MainActor private func pickerTree() -> some Element {
    VStack(alignment: .leading, spacing: Pixels(8)) {
        Picker("Mode", selection: .constant(2)) { Text("One").tag(1); Text("Two").tag(2); Text("Three").tag(3) }
            .pickerStyle(.segmented)
        Picker("Colour", selection: .constant(2)) { Text("Red").tag(1); Text("Green").tag(2) }.pickerStyle(.menu)
        Picker("Size", selection: .constant(1)) { Text("Small").tag(1); Text("Large").tag(2) }.pickerStyle(.radioGroup)
        Picker("Hidden", selection: .constant(3)) { Text("One").tag(1); Text("Two").tag(2); Text("Three").tag(3) }
            .pickerStyle(.segmented).labelsHidden()
    }
}

@MainActor private func idleFrame() throws -> Counts {
    let w = try TestWindow(size: Size(width: Pixels(300), height: Pixels(500))) { pickerTree() }
    defer { withExtendedLifetime(w) {} }
    for _ in 0..<5 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.advance(by: 0.05) })
    return Counts(requests: w.lastFrameWork.elementRequests, allocations: allocations, rects: w.allRects.count)
}

/// **The desktop twin**: the four pickers in a window with no touch traits ask the requests and allocate what they did before
/// `Picker` read the idiom. Mutation: make the desktop menu label take the touch branch (the requests and rects move). The desktop's track colour is
/// pinned by `theThumbIsInsetTwo`, not here (the same rect count and allocations).
@MainActor @Test func theDesktopPickersCostWhatTheyDid() throws {
    let idle = try idleFrame()
    #expect(idle.requests == 41, "base e12574e6: 41: \(idle)")
    #expect(idle.allocations <= 6780, "base e12574e6: 6780: \(idle)")
    #expect(idle.rects == 11, "the desktop pickers keep their chrome: \(idle)")
}
