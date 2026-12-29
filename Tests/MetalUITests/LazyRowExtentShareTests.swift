@testable import MetalUI
import Testing

/// `FS-AC`, record 537: a lazy container's line index adds the unmeasured lines' share as a whole number of points, so
/// a change of the mean moves a line by whole points; `List(_:rowContent:)`'s index keeps the plain sum.
@Test func aLazyIndexAddsItsUnmeasuredShareInWholePointsAndAListsDoesNot() {
    for whole in [true, false] {
        let index = RowExtentIndex<Int>(count: 10, declaredEstimate: nil)
        index.wholeUnmeasured = whole
        index.record(10.3, at: 5, id: 5)
        // Line 5 is the only measured one, so the mean is 10.3: two unmeasured lines before line 2 are 20.6.
        #expect(index.offset(of: 2) == (whole ? 21 : 20.6))
        #expect(abs((index.offset(of: 7) - index.offset(of: 6)) - (whole ? 10 : 10.3)) < 1e-9)
        // The line holding a point is the one whose span, by the same offsets, holds it.
        for line in 0..<10 {
            #expect(index.index(containing: index.offset(of: line) + 0.05) == line, "whole \(whole) line \(line)")
            if line > 0 { #expect(index.index(containing: index.offset(of: line) - 0.05) == line - 1, "whole \(whole) before \(line)") }
        }
    }
}
