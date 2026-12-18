#if canImport(UIKit)
import UIKit
import MetalUICore
import MetalUIPlatform

// iOS stage 4, Task 8 (`UV-F`): text navigation. The focused field's object is the `UITextInput` view itself, so VoiceOver's character,
// word and line movement, its selection and its edit rotor are UIKit's own; an unfocused editor answers `UIAccessibilityReadingContent`
// from the core's client. Nothing here runs while no client is there: the view's overrides are asked only by a reader, and the
// closure to the client is called only by one.

// MARK: The focused field

/// The text input view, vended as the element of the field that has the focus. Every property is read afresh from the plain element the
/// map stands for, so the label, hint, value, traits, frame and container are the element's; the view adds the `UITextInput` side.
extension UIKitTextInputView {
    /// The plain element for the key the view stands for now, nil while the view is not the focused field's object (then it is no element).
    private var standIn: UIKitAccessibilityElement? {
        guard let bridge = host?.accessibilityBridge, let key = bridge.vendedKey(of: self) else { return nil }
        return bridge.element(for: key)
    }

    override var isAccessibilityElement: Bool {
        get { standIn != nil }
        set {}
    }

    override var accessibilityLabel: String? {
        get { standIn?.accessibilityLabel }
        set {}
    }

    override var accessibilityValue: String? {
        get { standIn?.accessibilityValue }
        set {}
    }

    override var accessibilityHint: String? {
        get { standIn?.accessibilityHint }
        set {}
    }

    override var accessibilityIdentifier: String? {
        get { standIn?.accessibilityIdentifier }
        set {}
    }

    override var accessibilityTraits: UIAccessibilityTraits {
        get { standIn?.accessibilityTraits ?? [] }
        set {}
    }

    override var accessibilityFrame: CGRect {
        get { standIn?.accessibilityFrame ?? .zero }
        set {}
    }

    override var accessibilityActivationPoint: CGPoint {
        get { standIn?.accessibilityActivationPoint ?? .zero }
        set {}
    }

    override var accessibilityRespondsToUserInteraction: Bool {
        get { standIn?.accessibilityRespondsToUserInteraction ?? false }
        set {}
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get { standIn?.accessibilityCustomActions }
        set {}
    }

    override func accessibilityActivate() -> Bool { standIn?.accessibilityActivate() ?? false }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        standIn?.accessibilityScroll(direction) ?? false
    }

    override func accessibilityPerformEscape() -> Bool { standIn?.accessibilityPerformEscape() ?? false }

    /// VoiceOver's cursor arrived: the same as for the element, except that a keyboard that is up leaves the reveal to stage 2's.
    override func accessibilityElementDidBecomeFocused() { standIn?.accessibilityElementDidBecomeFocused() }
}

// MARK: An unfocused editor

/// The lines of a client's text, in order, as UTF-16 ranges. A line ends at a newline or where the client's line does; a text that ends
/// in a newline has an empty last line. The walk always advances, so a client that answers an empty or backward range cannot loop it.
@MainActor enum UIKitTextLines {
    /// The most lines asked of a client in one call: a runaway text is cut, not walked to its end.
    static let limit = 100_000

    static func lines(of client: any TextInputClient) -> [Range<Int>] {
        let length = client.length
        guard length > 0 else { return [0..<0] }
        var lines: [Range<Int>] = []
        var offset = 0
        while lines.count < limit {
            let found = client.lineRange(containing: offset)
            let end = min(max(found.upperBound, offset), length)
            lines.append(offset..<end)
            if end >= length {
                if client.text(in: (length - 1)..<length) == "\n", end > offset { lines.append(length..<length) }
                break
            }
            var next = end
            if client.text(in: end..<(end + 1)) == "\n" { next = end + 1 }
            offset = max(next, offset + 1)
        }
        return lines
    }

    /// The index of the line holding `offset`: the last line that starts at or before it.
    static func index(of offset: Int, in lines: [Range<Int>]) -> Int {
        lines.lastIndex { $0.lowerBound <= offset } ?? 0
    }
}

/// An unfocused editor (`TextEditor`, a multi-line field): VoiceOver reads it by line through `UIAccessibilityReadingContent`, asked of
/// the core's client for the node and never of a view. A secure field is never given the client: its content is its bullets.
final class UIKitAccessibilityTextAreaElement: UIKitAccessibilityElement, UIAccessibilityReadingContent {
    /// The core's client for this node, nil for a secure field and when the core has none.
    private var client: (any TextInputClient)? {
        guard !isDetached, let bridge, let item, !item.traits.contains(.secureTextEntry) else { return nil }
        return bridge.onTextClient?(key.id)
    }

    /// What a secure field reads: its bullets from the map, never the client's text.
    private var bullets: String? {
        guard item?.traits.contains(.secureTextEntry) == true, case .text(let text)? = item?.value else { return nil }
        return text
    }

    func accessibilityLineNumber(for point: CGPoint) -> Int {
        guard let client, let bridge else { return 0 }
        let local = bridge.windowPoint(fromScreen: point)
        let offset = client.closestOffset(to: Point(x: Pixels(Float(local.x)), y: Pixels(Float(local.y))))
        return UIKitTextLines.index(of: offset, in: UIKitTextLines.lines(of: client))
    }

    func accessibilityContent(forLineNumber lineNumber: Int) -> String? {
        if let bullets { return lineNumber == 0 ? bullets : nil }
        guard let client else { return nil }
        let lines = UIKitTextLines.lines(of: client)
        guard lines.indices.contains(lineNumber) else { return nil }
        return client.text(in: lines[lineNumber])
    }

    func accessibilityFrame(forLineNumber lineNumber: Int) -> CGRect {
        guard let bridge else { return .zero }
        guard let client else { return accessibilityFrame }
        let lines = UIKitTextLines.lines(of: client)
        guard lines.indices.contains(lineNumber) else { return .zero }
        let rect = client.boundingRect(for: lines[lineNumber])
        return bridge.screenRect(fromWindow: CGRect(x: CGFloat(rect.origin.x.value), y: CGFloat(rect.origin.y.value),
                                                    width: CGFloat(rect.size.width.value), height: CGFloat(rect.size.height.value)))
    }

    func accessibilityPageContent() -> String? {
        if let bullets { return bullets }
        guard let client else { return nil }
        return client.text(in: 0..<client.length)
    }
}
#endif
