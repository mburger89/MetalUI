import Foundation
import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// `LI-I` (record 548): the refusal is one scheme test inside the default action, run on a click. A frame pays nothing:
// element requests are pinned at master's number (read on master's sources before the change), and the frame allocates
// no more than a **same-process control**, the same linked page under an app-written `.systemAction` action.

private struct LinkedPage: Component {
    var content: some ElementGroup {
        VStack(spacing: Pixels(2)) {
            ForEach(0..<20, id: \.self) { index in
                Text(linkedText("row \(index) ", "docs", "https://x.org/\(index)")).frame(height: Pixels(14))
            }
        }
    }
}

#if canImport(Darwin)
/// The least allocations of an idle redraw over three fresh windows.
@MainActor private func idleCost<Root: ElementGroup>(_ page: @escaping @MainActor () -> Root) async throws
    -> (requests: Int, allocations: Int) {
    var requests = 0, least = Int.max
    for _ in 0..<3 {
        let w = try harnessWindow(size: sz(200, 340)) { VStack(spacing: Pixels(0)) { page() } }
        try await w.runUntilIdle()
        for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
        w.window.setNeedsRedraw()
        least = min(least, try #require(countAllocations { w.tick() }))
        requests = w.lastFrameWork.elementRequests
    }
    return (requests, least)
}
#endif

@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"))
@MainActor func refusingFileURLsAddsNothingToALinkedFrame() async throws {
    #if canImport(Darwin)
    let action = OpenURLAction { _ in .systemAction }
    _ = try await idleCost { LinkedPage() }  // warm the process's one-time caches
    _ = try await idleCost { LinkedPage().environment(\.openURL, action) }
    let control = try await idleCost { LinkedPage().environment(\.openURL, action) }
    let plain = try await idleCost { LinkedPage() }
    print("LI-I cost: control \(control), default \(plain)")
    #expect(plain.requests == 41 && control.requests == 41, "master's, read on master's sources: \(plain)")
    #expect(plain.allocations <= control.allocations, "\(plain) against \(control)")
    #endif
}
