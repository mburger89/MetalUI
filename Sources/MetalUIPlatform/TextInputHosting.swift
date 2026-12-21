import MetalUICore

// The seam between `Window` and a platform that shows a system keyboard for MetalUI's own text (iOS stage 2, `UT-A`, record 521;
// spec `docs/superpowers/specs/2026-12-17-ios-stage2-text-input.md` §3.1): `package`, beside `PlatformWindow` and not in it, as
// `NativeViewHosting` is. `Window` asks `platformWindow as? any TextInputHosting` once; AppKit and SDL do not conform.

package enum TextInputKind: Sendable { case field, verticalField, editor, secure, code, external, joined }
package enum TextInputDirection: Sendable { case left, right, up, down }
package enum TextInputCommand: Sendable { case cut, copy, paste, select, selectAll, undo, redo }
package struct TextInputChange: OptionSet, Sendable {
    package let rawValue: Int
    package init(rawValue: Int) { self.rawValue = rawValue }
    package static let text = TextInputChange(rawValue: 1 << 0)
    package static let selection = TextInputChange(rawValue: 1 << 1)
    package static let marked = TextInputChange(rawValue: 1 << 2)
    package static let geometry = TextInputChange(rawValue: 1 << 3)
    package static let traits = TextInputChange(rawValue: 1 << 4)
}

/// A place in a document that survives an edit elsewhere or a change of the shown fields. Plain clients use `member: nil`.
package struct TextInputAnchor: Hashable {
    package var member: AnyHashable?
    package var offset: Int
    package init(member: AnyHashable?, offset: Int) {
        self.member = member
        self.offset = offset
    }
}

package struct TextInputSelectionRect: Equatable, Sendable {
    package var rect: Bounds<Pixels>
    package var containsStart: Bool
    package var containsEnd: Bool
    package var isRightToLeft: Bool
    package init(rect: Bounds<Pixels>, containsStart: Bool, containsEnd: Bool, isRightToLeft: Bool) {
        self.rect = rect
        self.containsStart = containsStart
        self.containsEnd = containsEnd
        self.isRightToLeft = isRightToLeft
    }
}

package struct KeyboardOverlap: Equatable, Sendable {
    /// From the window's bottom edge, the home-indicator area included; 0 when hidden.
    package var height: Pixels
    package var isMoving: Bool
    package init(height: Pixels, isMoving: Bool) {
        self.height = height
        self.isMoving = isMoving
    }
}

/// The focused text as one document. All offsets are UTF-16 offsets into the text as displayed (marked text included). All
/// points and rects are window points. Out-of-range arguments are clamped, never trapped.
@MainActor package protocol TextInputClient: AnyObject {
    var elementID: AccessibilityNodeID { get }
    var kind: TextInputKind { get }
    var traits: TextInputTraits { get }
    var length: Int { get }
    func text(in range: Range<Int>) -> String
    var selection: Range<Int> { get }
    var markedRange: Range<Int>? { get }
    func setSelection(_ range: Range<Int>)
    func insertText(_ text: String)
    func deleteBackward()
    func replace(_ range: Range<Int>, with text: String)
    func setMarkedText(_ text: String, selected: Range<Int>)
    func unmarkText()
    func anchor(at offset: Int) -> TextInputAnchor
    func offset(of anchor: TextInputAnchor) -> Int
    /// The text's visible rect after every clip; nil when none of it shows.
    var visibleBounds: Bounds<Pixels>? { get }
    /// Whether the text is the topmost thing at `point`.
    func owns(_ point: Point<Pixels>) -> Bool
    func caretRect(at offset: Int) -> Bounds<Pixels>
    func selectionRects(for range: Range<Int>) -> [TextInputSelectionRect]
    func boundingRect(for range: Range<Int>) -> Bounds<Pixels>
    func closestOffset(to point: Point<Pixels>) -> Int
    func offset(from offset: Int, moving direction: TextInputDirection, by count: Int) -> Int
    func characterRange(containing offset: Int) -> Range<Int>
    func lineRange(containing offset: Int) -> Range<Int>
    func canPerform(_ command: TextInputCommand) -> Bool
    func perform(_ command: TextInputCommand)
    /// The keyboard was dismissed by its own key: the text gives up focus.
    func endEditing()
}

extension TextInputClient {   // anchors of a plain document
    package func anchor(at offset: Int) -> TextInputAnchor { TextInputAnchor(member: nil, offset: offset) }
    package func offset(of anchor: TextInputAnchor) -> Int { min(max(anchor.offset, 0), length) }
}

/// The window's platform side: takes a client, hears that it changed, reports the keyboard's height.
@MainActor package protocol TextInputHosting: AnyObject {
    var hostsTextInput: Bool { get }
    func setTextInputClient(_ client: (any TextInputClient)?)
    /// The client changed for a reason other than a call the host itself made.
    func textInputClientDidChange(_ change: TextInputChange)
    var keyboardOverlap: KeyboardOverlap { get }
    var onKeyboardOverlapChange: (() -> Void)? { get set }
}
