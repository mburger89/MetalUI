import Testing
import MetalUICore
import MetalUIScene
import MetalUITesting
import MetalUITestSupport
@testable import MetalUI

// What a `CM-A` mask scope and the scene's sort cost per leaf (`CM-K`, record 478). A tab strip's fade mask over 14 tabs cost 4.6k
// allocations more than the colour strips it replaces: each leaf made for the scope was walked through the paint scopes with an
// array for its depth, every leaf had a mark inserted and taken away again, the group's painted bounds were read by `for` loops,
// and the standard sort over a scene's six per-kind runs allocated seven times an element in a debug build.

#if canImport(Darwin)  // `countAllocatedBytes` exists only on Darwin (`PA-J`)
private let tint = Color(Hsla(h: 0.6, s: 0.8, l: 0.5, a: 1))

/// 40 rows of text over a 300 x 600 window, clipped to an ellipse (a mask scope round every leaf) or not.
@MainActor private func rows() -> some Element & ProposalElementGroup {
    VStack(spacing: Pixels(0)) {
        ForEach(0..<40, id: \.self) { index in
            HStack(spacing: Pixels(4)) {
                tint.frame(width: Pixels(10), height: Pixels(10))
                Text("row \(index)")
            }
        }
    }
}

@MainActor private func window(masked: Bool) throws -> TestWindow {
    let size = Size(width: Pixels(300), height: Pixels(600))
    return masked ? try TestWindow(size: size) { rows().clipShape(Ellipse()) } : try TestWindow(size: size) { rows() }
}

@MainActor private func idleFrame(_ w: TestWindow) throws -> (requests: Int, allocations: Int, masked: Int) {
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    w.resetFrameWork()
    let seen = try #require(countAllocatedBytes { w.window.setNeedsRedraw(); w.tick() })
    return (w.lastFrameWork.elementRequests, seen.allocations, w.lastFrameWork.groupsMasked)
}

/// The scene a frame ends in, two kinds interleaved (the shape of every real frame): 29 rects and 159 glyphs, each in draw order
/// within its kind, so the run merge applies; allocations of `finalize()`.
@Test func aSceneOfTwoInterleavedKindsFinalizesWithoutSortingAllocations() throws {
    func glyph(_ x: Float) -> MUIGlyph {
        MUIGlyph(bounds: MUIBounds(origin: MUIPoint(x: x, y: 0), size: MUISize(width: 8, height: 12)),
                 atlasBounds: MUIBounds(origin: MUIPoint(x: 0, y: 0), size: MUISize(width: 8, height: 12)),
                 contentMask: MUIBounds(origin: MUIPoint(x: 0, y: 0), size: MUISize(width: 1000, height: 1000)),
                 maskCornerRadii: MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0),
                 color: MUIHsla(h: 0, s: 0, l: 1, a: 1), order: 0, transform: 0)
    }
    func rect(_ x: Float) -> MUIRect {
        MUIRect(bounds: MUIBounds(origin: MUIPoint(x: x, y: 0), size: MUISize(width: 10, height: 10)),
                contentMask: MUIBounds(origin: MUIPoint(x: 0, y: 0), size: MUISize(width: 1000, height: 1000)),
                maskCornerRadii: MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0),
                background: MUIHsla(h: 0, s: 0, l: 0.5, a: 1), borderColor: MUIHsla(h: 0, s: 0, l: 0, a: 0),
                cornerRadii: MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0),
                borderWidths: MUIEdges(top: 0, right: 0, bottom: 0, left: 0), order: 0, shape: 0)
    }
    var scene = Scene()
    var id: Float = 0
    for index in 0..<188 {
        id += 1
        if index.isMultiple(of: 6) { scene.insert(rect(id)) } else { scene.insert(glyph(id)) }
    }
    var counted = scene
    let seen = try #require(countAllocatedBytes { counted.finalize() })
    #expect(counted.rects.count == 32 && counted.glyphs.count == 156)
    #expect(counted.rects.map(\.bounds.origin.x) == counted.rects.map(\.bounds.origin.x).sorted(), "rects keep their order")
    #expect(counted.glyphs.map(\.bounds.origin.x) == counted.glyphs.map(\.bounds.origin.x).sorted(), "glyphs keep their order")
    // Measured 118 with the merge; the sort made 1,380 here (about 1,400 at the same shape in a tab strip, record 478).
    #expect(seen.allocations <= 150, "finalize allocated \(seen.allocations)")
}

/// A frame whose 40 rows sit inside a mask scope costs at most what the same rows cost with the scope's group plus a bounded
/// amount of its own, and asks the same element requests.
@MainActor @Test func aMaskScopeCostsItsLeavesNoWalkAndNoMark() throws {
    let plain = try idleFrame(try window(masked: false))
    let masked = try idleFrame(try window(masked: true))
    print("CM-K mask scope cost (requests, allocations, groups): plain \(plain), masked \(masked)")
    #expect(plain.masked == 0 && masked.masked == 1)
    #expect(masked.requests == plain.requests + 1, "the clip is the one extra element: \(masked.requests) over \(plain.requests)")
    // Measured 9,646 plain and 10,684 masked (record 473's walk, marks and sort: about 14,100); the masked frame is the plain one plus
    // the group's own work, a quarter of an allocation more per leaf than the group needs.
    #expect(masked.allocations <= plain.allocations + 1_100, "masked \(masked.allocations) over plain \(plain.allocations)")
}
#endif
