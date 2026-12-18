/// The side of the content a client asks to see (`UV-D`), in window directions.
package enum AccessibilityScrollSide: Sendable { case below, above, right, left }

/// What a touch accessibility client asks of the core's scrollers (`UV-D`).
package enum AccessibilityScrollRequest: Equatable {
    case reveal(AccessibilityNodeID)
    /// nil: no node, the topmost scroller at the window's centre.
    case page(AccessibilityNodeID?, AccessibilityScrollSide)
}

/// Where the scroller is after a scroll, in points along its axis.
package struct AccessibilityScrollStatus: Equatable, Sendable {
    package var offset: Double, viewport: Double, content: Double
    package init(offset: Double, viewport: Double, content: Double) {
        self.offset = offset
        self.viewport = viewport
        self.content = content
    }
    /// 1-based: `offset / viewport` rounded, plus one; the end is the last page.
    package var page: Int {
        guard viewport > 0 else { return 1 }
        if offset + viewport >= content { return pageCount }
        return min(pageCount, Int((offset / viewport).rounded()) + 1)
    }
    /// `content / viewport` rounded up, at least 1.
    package var pageCount: Int {
        guard viewport > 0 else { return 1 }
        return max(1, Int((content / viewport).rounded(.up)))
    }
}

/// A platform window whose clients scroll through the core. Desktop windows do not conform, so nothing runs there.
@MainActor package protocol AccessibilityScrollHosting: AnyObject {
    /// nil: nothing moved.
    var onAccessibilityScroll: ((AccessibilityScrollRequest) -> AccessibilityScrollStatus?)? { get set }
    /// The core's client for a text node, focused or not, so an unfocused editor can be read by line (`UV-F`). nil: not a text node.
    var onAccessibilityTextClient: ((AccessibilityNodeID) -> (any TextInputClient)?)? { get set }
}
