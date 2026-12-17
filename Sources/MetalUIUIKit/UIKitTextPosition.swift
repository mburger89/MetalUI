#if canImport(UIKit)
import UIKit
import MetalUICore
import MetalUIPlatform

/// A place in the focused text, as UIKit holds it (`UT-A`). It carries the client's `TextInputAnchor`, so a position UIKit kept across an
/// edit or a change of the shown fields resolves or clamps and never points elsewhere (spec risk 2).
///
/// **`isEqual` and `hash` are overridden**: without them UIKit underlined all the text after a correction (spec L4).
final class UIKitTextPosition: UITextPosition {
    let anchor: TextInputAnchor

    init(anchor: TextInputAnchor) {
        self.anchor = anchor
        super.init()
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? UIKitTextPosition else { return false }
        return other === self || other.anchor == anchor
    }

    override var hash: Int { anchor.hashValue }
}

/// A range between two `UIKitTextPosition`s; equal when both ends are (spec L4).
final class UIKitTextRange: UITextRange {
    private let startPosition: UIKitTextPosition
    private let endPosition: UIKitTextPosition

    init(start: UIKitTextPosition, end: UIKitTextPosition) {
        startPosition = start
        endPosition = end
        super.init()
    }

    override var start: UITextPosition { startPosition }
    override var end: UITextPosition { endPosition }
    var startAnchor: TextInputAnchor { startPosition.anchor }
    var endAnchor: TextInputAnchor { endPosition.anchor }
    override var isEmpty: Bool { startPosition.anchor == endPosition.anchor }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? UIKitTextRange else { return false }
        return other === self || (other.startPosition.anchor == startPosition.anchor && other.endPosition.anchor == endPosition.anchor)
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(startPosition.anchor)
        hasher.combine(endPosition.anchor)
        return hasher.finalize()
    }
}

/// One line piece of a selection, in the text view's own coordinates.
final class UIKitTextSelectionRect: UITextSelectionRect {
    private let box: CGRect
    private let start: Bool
    private let end: Bool
    private let rightToLeft: Bool

    init(rect: CGRect, containsStart: Bool, containsEnd: Bool, isRightToLeft: Bool) {
        box = rect
        start = containsStart
        end = containsEnd
        rightToLeft = isRightToLeft
        super.init()
    }

    override var rect: CGRect { box }
    override var writingDirection: NSWritingDirection { rightToLeft ? .rightToLeft : .leftToRight }
    override var containsStart: Bool { start }
    override var containsEnd: Bool { end }
    override var isVertical: Bool { false }
}

/// The empty replacement of the interaction's selection highlight (spec L2): MetalUI fills the selection under its glyphs, and UIKit's
/// own lies over them and tints them.
final class UIKitEmptyHighlightView: UIView, UITextSelectionHighlightView {
    var selectionRects: [UITextSelectionRect] {
        get { [] }
        set { _ = newValue }
    }

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = nil
    }

    required init?(coder: NSCoder) { fatalError() }
}
#endif
