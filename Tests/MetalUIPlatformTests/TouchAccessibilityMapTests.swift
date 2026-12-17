import Testing
@testable import MetalUIPlatform

@Suite struct TouchAccessibilityMapTests {
    /// **The page count rounds up and the end is the last page (`UV-D`).** Mutation: round the page count down (the 1000 / 400 case
    /// becomes 2 pages).
    @Test func thePageCountRoundsUpAndTheEndIsTheLastPage() {
        for (status, page, count) in [
            (AccessibilityScrollStatus(offset: 0, viewport: 400, content: 1000), 1, 3),
            (AccessibilityScrollStatus(offset: 400, viewport: 400, content: 1000), 2, 3),
            (AccessibilityScrollStatus(offset: 600, viewport: 400, content: 1000), 3, 3),
            (AccessibilityScrollStatus(offset: 0, viewport: 0, content: 0), 1, 1)
        ] {
            #expect(status.page == page, "page of \(status)")
            #expect(status.pageCount == count, "count of \(status)")
        }
    }
}
