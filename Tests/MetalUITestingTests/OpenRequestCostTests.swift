import Foundation
@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 550 (`AS-Z`): `.onOpenRequest` adds nothing to a frame that `.onOpenURL` does not. A page without the new
// modifier asks the element requests master asked (pinned below, measured on master's sources) and `.onOpenRequest`
// costs no more than `.onOpenURL` in the same process. No absolute allocation pin: those differ by host.

private struct PlainRows: Component {
    var content: some ElementGroup {
        VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { Text("row \($0)").frame(height: Pixels(20)) } }
    }
}

private struct URLRows: Component {
    var content: some ElementGroup {
        VStack(spacing: Pixels(0)) {
            ForEach(0..<30, id: \.self) { Text("row \($0)").frame(height: Pixels(20)).onOpenURL { _ in } }
        }
    }
}

private struct OpenRequestRows: Component {
    var content: some ElementGroup {
        VStack(spacing: Pixels(0)) {
            ForEach(0..<30, id: \.self) { Text("row \($0)").frame(height: Pixels(20)).onOpenRequest { _ in } }
        }
    }
}

private struct FrameCost {
    var requests = 0, allocations = Int.max
}

#if canImport(Darwin)
/// The least allocations of three fresh windows' settled idle redraw, and its element requests.
@MainActor private func cost<Page: ElementGroup>(_ page: @escaping @MainActor () -> Page) async throws -> FrameCost {
    var least = FrameCost()
    for _ in 0..<3 {
        let w = try harnessWindow(size: sz(200, 200)) { VStack(spacing: Pixels(0)) { page() } }
        try await w.runUntilIdle()
        for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
        w.window.setNeedsRedraw()
        least.allocations = min(least.allocations, try #require(countAllocations { w.tick() }))
        least.requests = w.lastFrameWork.elementRequests
    }
    return least
}
#endif

@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds twice"))
@MainActor func aPageWithoutAnOpenRequestHandlerCostsWhatItDid() async throws {
    #if canImport(Darwin)
    _ = try await cost { PlainRows() }  // warm the process's one-time caches
    _ = try await cost { URLRows() }
    _ = try await cost { OpenRequestRows() }
    let plain = try await cost { PlainRows() }
    let url = try await cost { URLRows() }
    let request = try await cost { OpenRequestRows() }
    print("AS-Z cost: plain \(plain), onOpenURL \(url), onOpenRequest \(request)")
    #expect(plain.requests == 61 && url.requests == 61, "master's: \(plain), \(url)")
    #expect(request.requests == 61, "\(request)")
    #expect(request.allocations <= url.allocations, "\(request) against \(url)")
    #endif
}
