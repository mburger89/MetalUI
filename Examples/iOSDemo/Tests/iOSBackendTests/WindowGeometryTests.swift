#if os(iOS)
import Testing
import MetalUI
import UIKit
@testable import MetalUIUIKit

@Suite @MainActor struct WindowGeometryTests {
    @Test func aWindowsSizeAndScaleComeFromItsView() throws {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        #expect(w.contentSize == Size(width: Pixels(390), height: Pixels(844)))
        #expect(w.scaleFactor == 3)
        #expect(w.surface.layer.drawableSize == CGSize(width: 1170, height: 2532))
    }

    @Test func aResizeReportsTheNewSizeOnce() throws {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        var reports: [(Size<Pixels>, Float)] = []
        w.onResize = { size, scale in reports.append((size, scale)) }
        UIKitTestSupport.resize(w, to: CGSize(width: 844, height: 390))
        #expect(reports.count == 1)
        #expect(reports.first?.0 == Size(width: Pixels(844), height: Pixels(390)))
        #expect(reports.first?.1 == 3)
        #expect(w.surface.layer.drawableSize == CGSize(width: 2532, height: 1170))
        // A layout pass that changes nothing reports nothing.
        w.hostView.setNeedsLayout()
        w.hostView.layoutIfNeeded()
        #expect(reports.count == 1)
    }

    /// A size change draws exactly one frame, synchronously inside the layout pass (`UK-A` item 6), and a layout
    /// pass that changes nothing draws none. Mutation: remove the `tick(CACurrentMediaTime())` call from
    /// `UIKitWindow.syncSurfaceGeometry` (the count stays 0 after the resize).
    @Test func aResizeDrawsAFrameSynchronously() throws {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        var draws = 0
        w.startDisplayLink { _ in draws += 1 }
        w.setDisplayLinkPaused(true)   // only the layout pass may draw
        UIKitTestSupport.resize(w, to: CGSize(width: 844, height: 390))
        #expect(draws == 1)
        w.hostView.setNeedsLayout()
        w.hostView.layoutIfNeeded()
        #expect(draws == 1)
    }
}
#endif
