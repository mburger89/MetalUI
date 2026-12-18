import Testing
import Foundation
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import MetalUIPlatform
@testable import MetalUI

// What the iOS button looks cost a desktop window (`UC-F`, spec §2.3): nothing. The literals were measured on this branch's
// base `d4d9ee3f` (before `Button.requestLayout` read `usesTouchStyles`) with `SWIFT_DETERMINISTIC_HASHING=1`.

private struct Counts: Equatable, CustomStringConvertible {
    var requests = 0, allocations = 0
    var description: String { "requests \(requests), allocations \(allocations)" }
}

private struct Wash: ButtonStyle {
    func makeBody(configuration: Configuration) -> some ElementGroup { configuration.label.padding(4) }
}

/// A button of every look, a role, a disabled one and a custom style.
@MainActor private func buttonTree() -> some Element {
    VStack(spacing: 0) {
        Button("Automatic") {}
        Button("Bordered") {}.buttonStyle(.bordered)
        Button("Prominent") {}.buttonStyle(.borderedProminent)
        Button("Borderless") {}.buttonStyle(.borderless)
        Button("Plain") {}.buttonStyle(.plain)
        Button("Link") {}.buttonStyle(.link)
        Button("Destructive", role: .destructive) {}
        Button("Disabled") {}.disabled(true)
        Button("Small") {}.controlSize(.small)
        Button("Custom") {}.buttonStyle(Wash())
    }
}

@MainActor private func idleFrame() throws -> Counts {
    let w = try TestWindow(size: Size(width: Pixels(300), height: Pixels(500))) { buttonTree() }
    defer { withExtendedLifetime(w) {} }
    for _ in 0..<5 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.advance(by: 0.05) })
    return Counts(requests: w.lastFrameWork.elementRequests, allocations: allocations)
}

/// **The desktop twin**: ten buttons in a window with no touch traits ask the requests and allocate what they did before
/// `Button` read the idiom. Mutation: resolve `.automatic` to the touch look whatever the idiom (the sizes and the count move).
@MainActor @Test func theDesktopButtonsCostWhatTheyDid() throws {
    let idle = try idleFrame()
    #expect(idle.requests == 31, "base d4d9ee3f: 31: \(idle)")
    #expect(idle.allocations <= 4194, "base d4d9ee3f: 4194: \(idle)")
}
