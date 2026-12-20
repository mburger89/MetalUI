import Testing
import Foundation
import Metal
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import MetalUIPlatform
@testable import MetalUI

// What `.quickLookPreview` costs a window that never uses it (ruling `SV-BD`, record 512): master's element requests
// exactly and its allocations (against a same-process control, `reconcilePresentations` with master's scan), over a
// tree with a presentation scope (a closed importer), so every shared path the change touched
// runs: `reconcilePresentations`, the registry, the records.

private func px(_ v: Float) -> Pixels { Pixels(v) }

private struct Counts: Equatable, CustomStringConvertible {
    var requests = 0, allocations = 0
    var description: String { "requests \(requests), allocations \(allocations)" }
}

@MainActor private func closedBinding() -> Binding<Bool> { Binding(get: { false }, set: { _ in }) }

@MainActor private func tree() -> some Element {
    Box {
        Box().frame(width: px(20), height: px(20)).fileImporter(isPresented: closedBinding(),
                                                                allowedContentTypes: [.json]) { _ in }
        Box().frame(width: px(20), height: px(20))
    }
}

#if canImport(Darwin)
@MainActor private func idleFrame(masterScan: Bool) throws -> Counts {
    let w = try TestWindow(size: Size(width: px(200), height: px(200))) { tree() }
    defer { withExtendedLifetime(w) {} }
    w.window.usesMasterScanForTesting = masterScan
    for _ in 0..<5 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.advance(by: 0.05) })
    return Counts(requests: w.lastFrameWork.elementRequests, allocations: allocations)
}

/// An app that never uses the modifier: the idle frame asks the platform for nothing, and costs the control's element
/// requests exactly and no more allocations. Mutation: `reconcileQuickLook` builds an array per frame (`filter`).
@Test @MainActor func aWindowWithNoPreviewCostsWhatItDid() throws {
    let measured = try idleFrame(masterScan: false)
    let control = try idleFrame(masterScan: true)
    #expect(measured.requests == control.requests, "\(measured) against \(control)")
    #expect(measured.allocations <= control.allocations, "\(measured) against \(control)")
    let w = try TestWindow(size: Size(width: px(200), height: px(200))) { tree() }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    #expect(w.platformQuickLookRequests.isEmpty && w.platformQuickLookHides == 0)
}
#endif
