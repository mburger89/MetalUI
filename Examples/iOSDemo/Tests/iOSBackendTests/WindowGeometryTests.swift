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
}
#endif
