import Testing
import MetalUICore
import MetalUILayout
@testable import MetalUI

// Parity with SwiftUI for `ScrollView { page }.frame(maxHeight: H).fixedSize(horizontal: false, vertical: true)`, the idiom
// for a page as tall as its content up to a cap that scrolls past it (peer app MetalCreator).
//
// **What these tests are against.** `docs/probes/swiftui-fixed-size-scroll.swift` (arm names `A1`..`A6`), whose header holds
// the recorded output: a 400x600 hosting container, frames read from the NSScrollView in the container's space, y from
// the top. Each arm here lays out the same tree under a 400x600 `Frame` and reads the scroller's viewport (the scroll
// region's bounds) and the content's bounds. A test that disagrees with SwiftUI is `.disabled("divergence: ...")` with the
// measured MetalUI value in its reason, never weakened.

@MainActor
private final class BoundsLog {
    var bounds: [String: Bounds<Pixels>] = [:]
}

/// A leaf answering `clamp(proposal ?? ideal, min, max)` per axis and recording its bounds.
private struct Page: ProposalElement {
    let name: String
    let height: Double
    let log: BoundsLog

    func requestProposalLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (ProposalNodeID, Void) {
        let height = self.height
        let node = pass.requestNativeLeaf { proposal in
            // `Color.blue.frame(height:)`: the proposed width (10 when nil), a fixed height.
            LayoutMeasurement(size: SizeD(width: proposal.width ?? 10, height: height))
        }
        return (node, ())
    }

    func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Void, pass: inout PrepaintPass) {
        log.bounds[name] = bounds
    }

    func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Void, prepaint: inout Void,
               pass: inout PaintPass) {}
}

private struct Rect: Equatable, CustomStringConvertible {
    var x: Float, y: Float, width: Float, height: Float
    init(_ b: Bounds<Pixels>) {
        x = b.origin.x.value; y = b.origin.y.value; width = b.size.width.value; height = b.size.height.value
    }
    init(_ x: Float, _ y: Float, _ width: Float, _ height: Float) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    var description: String { "(\(x), \(y), \(width) x \(height))" }
}

private let cap = Pixels(300)

/// Lays `make` out in a 400x600 frame; the scroller's viewport, and the page's bounds when it recorded them.
@MainActor
private func layout<Root: Element>(_ make: (BoundsLog) -> Root) throws -> (viewport: Rect, page: Rect?) {
    let log = BoundsLog()
    let frame = Frame(contentSize: Size(width: Pixels(400), height: Pixels(600)), scaleFactor: 1)
    var root = make(log)
    frame.render(&root)
    let region = try #require(frame.scrollRegions.first, "no scroll region registered")
    return (Rect(region.bounds), log.bounds["page"].map(Rect.init))
}

@MainActor
private func idiom(_ h: Double, _ log: BoundsLog) -> some ProposalElement {
    ProposalScrollView(.vertical) { Page(name: "page", height: h, log: log) }
        .frame(maxHeight: cap).fixedSize(horizontal: false, vertical: true)
}

@Suite("fixedSize scroll parity (SwiftUI probe swiftui-fixed-size-scroll.swift)")
@MainActor
struct FixedSizeScrollParityTests {
    /// A1: 120 pt page alone: 120 tall, centred (y 240), not at the top.
    @Test func a1ShortPageAloneIsContentTallAndCentred() throws {
        let r = try layout { idiom(120, $0) }
        #expect(r.viewport == Rect(0, 240, 400, 120), "viewport \(r.viewport)")
        #expect(r.page == Rect(0, 240, 400, 120), "page \(String(describing: r.page))")
    }

    /// A2: 900 pt page alone: capped at 300 (y 150), 900 of document, 600 of scroll. The page's own bounds are the
    /// document: SwiftUI's document view is 900 tall inside the 300 clip, so the page sits at the clip's top (y 150).
    @Test
    func a2TallPageAloneIsCappedAndScrolls() throws {
        let r = try layout { idiom(900, $0) }
        #expect(r.viewport == Rect(0, 150, 400, 300), "viewport \(r.viewport)")
        #expect(r.page == Rect(0, 150, 400, 900), "page \(String(describing: r.page))")
    }

    /// A3: in `VStack(spacing: 0) { Text("header"); idiom; Spacer() }` the scroller sits under the 16 pt header.
    @Test func a3ShortPageInAStackSitsUnderTheHeader() throws {
        let r = try layout { log in
            VStack(spacing: Pixels(0)) { ProposalText("header"); idiom(120, log); Spacer() }
        }
        #expect(r.viewport == Rect(0, 16, 400, 120), "viewport \(r.viewport)")
    }

    @Test
    func a3TallPageInAStackIsCappedUnderTheHeader() throws {
        let r = try layout { log in
            VStack(spacing: Pixels(0)) { ProposalText("header"); idiom(900, log); Spacer() }
        }
        #expect(r.viewport == Rect(0, 16, 400, 300), "viewport \(r.viewport)")
        #expect(r.page?.height == 900, "page \(String(describing: r.page))")
    }

    /// A4 (control, no `fixedSize`): the scroller takes the proposal up to the cap, so a 120 pt page gets 300.
    @Test func a4WithoutFixedSizeTheScrollerTakesTheCap() throws {
        let alone = try layout { log in
            ProposalScrollView(.vertical) { Page(name: "page", height: 120, log: log) }.frame(maxHeight: cap)
        }
        #expect(alone.viewport == Rect(0, 150, 400, 300), "alone, 120: \(alone.viewport)")
        #expect(alone.page == Rect(0, 150, 400, 120), "alone, 120 page: \(String(describing: alone.page))")
        let tall = try layout { log in
            ProposalScrollView(.vertical) { Page(name: "page", height: 900, log: log) }.frame(maxHeight: cap)
        }
        #expect(tall.viewport == Rect(0, 150, 400, 300), "alone, 900: \(tall.viewport)")
        let stacked = try layout { log in
            VStack(spacing: Pixels(0)) {
                ProposalText("header")
                ProposalScrollView(.vertical) { Page(name: "page", height: 120, log: log) }.frame(maxHeight: cap)
                Spacer()
            }
        }
        #expect(stacked.viewport == Rect(0, 16, 400, 300), "stacked, 120: \(stacked.viewport)")
    }

    /// A5: `fixedSize` before `frame(maxHeight:)`: the cap does not reach the scroller, which grows to its content.
    @Test func a5FixedSizeBeforeTheFrameGrowsToTheContent() throws {
        let short = try layout { log in
            ProposalScrollView(.vertical) { Page(name: "page", height: 120, log: log) }
                .fixedSize(horizontal: false, vertical: true).frame(maxHeight: cap)
        }
        #expect(short.viewport == Rect(0, 240, 400, 120), "120: \(short.viewport)")
        let tall = try layout { log in
            ProposalScrollView(.vertical) { Page(name: "page", height: 900, log: log) }
                .fixedSize(horizontal: false, vertical: true).frame(maxHeight: cap)
        }
        // The scroll region's bounds are clipped to the 400x600 window (0, 0, 400 x 600); the page fills the 900 pt viewport.
        #expect(tall.page == Rect(0, -150, 400, 900), "900 page: \(String(describing: tall.page))")
    }

    /// A6: a wrapping text at width 200: the height follows the wrapped text (10 lines of 16 = 160), centred.
    @Test func a6WrappedTextHeightFollowsTheWidth() throws {
        let long = String(repeating: "word ", count: 60)
        let r = try layout { _ in
            ProposalScrollView(.vertical) { ProposalText(long).frame(width: Pixels(200)) }
                .frame(maxHeight: cap).fixedSize(horizontal: false, vertical: true)
        }
        #expect(r.viewport == Rect(100, 220, 200, 160), "viewport \(r.viewport)")
        let fill = try layout { _ in
            ProposalScrollView(.vertical) { ProposalText(long) }
                .frame(maxHeight: Pixels(2000)).fixedSize(horizontal: false, vertical: true).frame(width: Pixels(200))
        }
        #expect(fill.viewport == Rect(100, 220, 200, 160), "fill 200: \(fill.viewport)")
    }

    /// A6b: the same at 100 wide wraps to 320, past the cap: SwiftUI clamps the scroller to 300 (document 320).
    @Test
    func a6bWrappedTextPastTheCapIsCapped() throws {
        let long = String(repeating: "word ", count: 60)
        let narrow = try layout { _ in
            ProposalScrollView(.vertical) { ProposalText(long).frame(width: Pixels(100)) }
                .frame(maxHeight: cap).fixedSize(horizontal: false, vertical: true)
        }
        #expect(narrow.viewport == Rect(150, 150, 100, 300), "100 wide: \(narrow.viewport)")
    }
    // MARK: Frames whose child fits, or that are not the measured case, place exactly as before (record 454, `SA-V`)

    /// `SA-V` re-measures only a frame with a maximum, at no proposal, whose child answered more than the frame was placed in.
    /// Each tree here has no such axis, so it places as master's `placeNative` did (these literals were read on master `e9287ba7`,
    /// where this test passes): a fixed height, a minimum alone, a maximum the child fits under, a `maxWidth: .infinity`.
    @Test func framesWhoseChildFitsOrThatAreNotTheMeasuredCasePlaceAsBefore() throws {
        // A fixed height is proposed to the child: the scroller is 300 whatever the page.
        let fixed = try layout { log in
            ProposalScrollView(.vertical) { Page(name: "page", height: 900, log: log) }
                .frame(height: cap).fixedSize(horizontal: false, vertical: true)
        }
        #expect(fixed.viewport == Rect(0, 150, 400, 300), "fixed height: \(fixed.viewport)")
        // A minimum alone has no maximum to clamp: the child keeps its own 900, centred, as it did.
        let minOnly = try layout { log in
            ProposalScrollView(.vertical) { Page(name: "page", height: 900, log: log) }
                .frame(minHeight: cap).fixedSize(horizontal: false, vertical: true)
        }
        #expect(minOnly.page == Rect(0, -150, 400, 900), "min only: \(String(describing: minOnly.page))")
        // A maximum above the page: content-tall, centred (A1 at 120 with the cap 300; here 400).
        let loose = try layout { log in
            ProposalScrollView(.vertical) { Page(name: "page", height: 120, log: log) }
                .frame(maxHeight: Pixels(400)).fixedSize(horizontal: false, vertical: true)
        }
        #expect(loose.viewport == Rect(0, 240, 400, 120), "max above the page: \(loose.viewport)")
        // A page exactly at the maximum is not an overflow.
        let exact = try layout { log in
            ProposalScrollView(.vertical) { Page(name: "page", height: 300, log: log) }
                .frame(maxHeight: cap).fixedSize(horizontal: false, vertical: true)
        }
        #expect(exact.viewport == Rect(0, 150, 400, 300), "page at the maximum: \(exact.viewport)")
        // `maxWidth: .infinity` takes the proposal's width and a content height, with no overflow on either axis.
        let wide = try layout { log in
            ProposalScrollView(.vertical) { Page(name: "page", height: 120, log: log) }.frame(maxWidth: .infinity)
        }
        #expect(wide.page == Rect(0, 0, 400, 120), "maxWidth infinity: \(String(describing: wide.page))")
        // A1 is pinned by `a1ShortPageAloneIsContentTallAndCentred`; the same page with no `fixedSize` reaches the cap in `a4`.
    }
}
