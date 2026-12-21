import Testing
import Foundation
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import MetalUIPlatform
@testable import MetalUI

// What the iOS text styles cost a desktop window (`UC-C`, spec §2.3): nothing. The literals were measured on this branch's
// base `d4d9ee3f` (before `resolveTextStyle` read `usesTouchStyles`) with `SWIFT_DETERMINISTIC_HASHING=1`.

private struct Counts: Equatable, CustomStringConvertible {
    var requests = 0, allocations = 0
    var description: String { "requests \(requests), allocations \(allocations)" }
}

@MainActor private func textTree() -> some Element {
    VStack(spacing: 0) {
        Text("Large title").font(.largeTitle)
        Text("Headline").font(.headline)
        Text("Body")
        Text("Caption").font(.caption).foregroundStyle(.secondary)
        Text("Sized").font(.system(size: 12))
        Text("Small").controlSize(.small)
    }
}

/// An idle frame of a window over `textTree()`: five redraws, then one redraw's element requests and allocations.
@MainActor private func idleFrame(dynamicTypeSize: DynamicTypeSize? = nil) throws -> Counts {
    let w = try TestWindow(size: Size(width: Pixels(300), height: Pixels(300))) { textTree() }
    defer { withExtendedLifetime(w) {} }
    if let dynamicTypeSize { w.window.environment.dynamicTypeSize = dynamicTypeSize }
    for _ in 0..<5 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.advance(by: 0.05) })
    return Counts(requests: w.lastFrameWork.elementRequests, allocations: allocations)
}

/// **The desktop twin**: a window with no touch traits asks the requests and allocates what it did before text read the
/// environment's idiom, and its `dynamicTypeSize` changes nothing. Mutation: resolve the touch font whatever the idiom.
@MainActor @Test func theDesktopTextCostsWhatItDid() throws {
    let idle = try idleFrame()
    let sized = try idleFrame(dynamicTypeSize: .accessibility3)
    #expect(idle == sized, "a desktop window ignores dynamicTypeSize: \(idle) against \(sized)")
    #expect(idle.requests == 6, "master's 6: \(idle)")
    #expect(idle.allocations <= 967, "master's 967: \(idle)")
}
