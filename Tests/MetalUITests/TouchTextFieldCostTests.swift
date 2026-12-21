import Testing
import Foundation
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import MetalUIPlatform
@testable import MetalUI

// What the iOS field chrome costs a desktop window (`UC-G`, spec §2.3): nothing. The literals were measured on this branch's
// base `2d9ab9c9` (before `TextField` read `usesTouchStyles`) with `SWIFT_DETERMINISTIC_HASHING=1`.

private struct Counts: Equatable, CustomStringConvertible {
    var requests = 0, allocations = 0, rects = 0
    var description: String { "requests \(requests), allocations \(allocations), rects \(rects)" }
}

/// An automatic, a plain, a rounded-border, a secure and a vertical field, each with an identifier.
@MainActor private func fieldTree() -> some Element {
    VStack(spacing: 4) {
        TextField("Automatic", text: .constant("Hello")).accessibilityIdentifier("f0")
        TextField("Plain", text: .constant("Hello")).textFieldStyle(.plain).accessibilityIdentifier("f1")
        TextField("Rounded", text: .constant("Hello")).textFieldStyle(.roundedBorder).accessibilityIdentifier("f2")
        SecureField("Secure", text: .constant("Hello")).textFieldStyle(.roundedBorder).accessibilityIdentifier("f3")
        TextField("Vertical", text: .constant("Hello"), axis: .vertical).textFieldStyle(.roundedBorder).accessibilityIdentifier("f4")
    }
}

/// An idle frame, or with field `focus` focused first: five redraws, then one redraw's requests and allocations.
@MainActor private func frame(focus: Int? = nil) throws -> Counts {
    let w = try TestWindow(size: Size(width: Pixels(300), height: Pixels(400))) { fieldTree() }
    defer { withExtendedLifetime(w) {} }
    if let focus { try w.click(w.element(identifier: "f\(focus)")) }
    for _ in 0..<5 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.advance(by: 0.05) })
    return Counts(requests: w.lastFrameWork.elementRequests, allocations: allocations, rects: w.allRects.count)
}

/// **The desktop twin**: five fields (automatic, plain, rounded, secure, vertical) in a window with no touch traits ask the
/// requests, allocate and draw what they did before `TextField` read the idiom, idle and with each focused (base `2d9ab9c9`).
/// Mutations: make `resolvedStyle` read `.plain` for an automatic field whatever the idiom (the rects fall); draw the touch
/// radius or drop the ring whatever the idiom (the focused rects fall); add an allocation to `chromeInsets` (the ceilings).
@MainActor @Test func theDesktopFieldsCostWhatTheyDid() throws {
    let idle = try frame()
    #expect(idle.requests == 5 && idle.rects == 4 && idle.allocations <= 1135, "base 5 / 1135 / 4: \(idle)")
    let allocations = [1186, 1174, 1185, 1185, 1190], rects = [6, 5, 6, 6, 6]
    for index in 0..<5 {
        let focused = try frame(focus: index)
        #expect(focused.requests == 5 && focused.rects == rects[index] && focused.allocations <= allocations[index],
                "base 5 / \(allocations[index]) / \(rects[index]), field \(index): \(focused)")
    }
}
