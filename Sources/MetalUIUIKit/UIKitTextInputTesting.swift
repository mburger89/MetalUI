#if canImport(UIKit)
import UIKit
import MetalUICore
import MetalUIPlatform

/// A test seam: the iOSDemo tests are another package and cannot name the `package` text-input types, so they drive the view through
/// a `String`-backed client declared here, in a fixed grid (10 x 20 points a character, a line each `\n`). Nothing in the backend uses it.
@MainActor
final class UIKitFakeTextClient: TextInputClient {
    enum Kind { case field, verticalField, editor, secure, code, external, joined }

    var fakeKind = Kind.field
    var keyboard = KeyboardType.default
    var submit: SubmitLabel?
    var capitalization: TextInputAutocapitalization?
    var correctionDisabled: Bool?
    var secure = false
    var plain = false
    var spellCheckingOff = false
    var smartQuotesOff = false
    var smartDashesOff = false
    var smartInsertDeleteOff = false
    var inlinePredictionOff = false
    var tint: Hsla?
    /// The text's top-left corner in window points.
    var origin = Point(x: Pixels(20), y: Pixels(100))
    /// The visible rectangle; nil hides the text.
    var visible: Bounds<Pixels>? = Bounds(origin: Point(x: Pixels(20), y: Pixels(100)), size: Size(width: Pixels(300), height: Pixels(60)))
    /// Overrides `owns`; nil answers "inside `visible`".
    var ownsOverride: ((Point<Pixels>) -> Bool)?
    var canUndoNow = false
    var canRedoNow = false
    /// Every call UIKit made, in order, as a short text.
    var log: [String] = []
    private(set) var units: [UInt16]
    private(set) var selection: Range<Int> = 0..<0
    private(set) var markedRange: Range<Int>?

    init(_ text: String = "", caret: Int? = nil) {
        units = Array(text.utf16)
        let at = caret ?? units.count
        selection = at..<at
    }

    var string: String { String(decoding: units, as: UTF16.self) }

    func select(_ range: Range<Int>) { selection = range }

    // MARK: TextInputClient

    /// The tree node the client is for (`elementID`).
    var nodeName = "fake"
    var elementID: AccessibilityNodeID { AccessibilityNodeID(nodeName) }
    var kind: TextInputKind {
        switch fakeKind {
        case .field: .field
        case .verticalField: .verticalField
        case .editor: .editor
        case .secure: .secure
        case .code: .code
        case .external: .external
        case .joined: .joined
        }
    }
    var traits: TextInputTraits {
        var traits = TextInputTraits()
        traits.keyboardType = keyboard
        traits.submitLabel = submit
        traits.autocapitalization = capitalization
        traits.autocorrectionDisabled = correctionDisabled
        traits.isSecure = secure
        traits.isPlain = plain
        traits.spellCheckingDisabled = spellCheckingOff
        traits.smartQuotesDisabled = smartQuotesOff
        traits.smartDashesDisabled = smartDashesOff
        traits.smartInsertDeleteDisabled = smartInsertDeleteOff
        traits.inlinePredictionDisabled = inlinePredictionOff
        traits.tint = tint
        return traits
    }
    var length: Int { units.count }
    func text(in range: Range<Int>) -> String {
        let r = clamp(range)
        return String(decoding: units[r], as: UTF16.self)
    }
    func setSelection(_ range: Range<Int>) { log.append("setSelection(\(range))"); selection = clamp(range) }
    func insertText(_ text: String) {
        log.append("insertText(\(text.debugDescription))")
        splice(markedRange ?? selection, text)
        markedRange = nil
    }
    func deleteBackward() {
        log.append("deleteBackward")
        if !selection.isEmpty { splice(selection, "") } else if selection.lowerBound > 0 {
            splice((selection.lowerBound - 1)..<selection.lowerBound, "")
        }
    }
    func replace(_ range: Range<Int>, with text: String) {
        log.append("replace(\(range), \(text.debugDescription))")
        splice(clamp(range), text)
    }
    func setMarkedText(_ text: String, selected: Range<Int>) {
        log.append("setMarkedText(\(text.debugDescription), \(selected))")
        let at = markedRange ?? selection
        splice(at, text)
        markedRange = at.lowerBound..<(at.lowerBound + text.utf16.count)
        let start = at.lowerBound + min(selected.lowerBound, text.utf16.count)
        selection = start..<min(start + selected.count, units.count)
    }
    func unmarkText() { log.append("unmarkText"); markedRange = nil }
    var visibleBounds: Bounds<Pixels>? { visible }
    func owns(_ point: Point<Pixels>) -> Bool {
        if let ownsOverride { return ownsOverride(point) }
        guard let visible else { return false }
        return point.x.value >= visible.origin.x.value && point.x.value < visible.origin.x.value + visible.size.width.value
            && point.y.value >= visible.origin.y.value && point.y.value < visible.origin.y.value + visible.size.height.value
    }
    func caretRect(at offset: Int) -> Bounds<Pixels> {
        let (line, column) = place(offset)
        return rect(line: line, from: column, to: column, width: 2)
    }
    func selectionRects(for range: Range<Int>) -> [TextInputSelectionRect] {
        let r = clamp(range)
        guard !r.isEmpty else { return [] }
        let start = place(r.lowerBound), end = place(r.upperBound)
        return (start.line...end.line).map { line in
            let from = line == start.line ? start.column : 0
            let to = line == end.line ? end.column : lineLength(line)
            return TextInputSelectionRect(rect: rect(line: line, from: from, to: to, width: 0), containsStart: line == start.line,
                                          containsEnd: line == end.line, isRightToLeft: false)
        }
    }
    func boundingRect(for range: Range<Int>) -> Bounds<Pixels> {
        let r = clamp(range)
        let rects = selectionRects(for: r)
        guard let first = rects.first else { return caretRect(at: r.lowerBound) }
        return rects.dropFirst().reduce(first.rect) { union($0, $1.rect) }
    }
    func closestOffset(to point: Point<Pixels>) -> Int {
        let line = max(0, min(lines.count - 1, Int(((point.y.value - origin.y.value) / 20).rounded(.down))))
        let column = max(0, min(lineLength(line), Int(((point.x.value - origin.x.value) / 10).rounded())))
        return lineStart(line) + column
    }
    func offset(from offset: Int, moving direction: TextInputDirection, by count: Int) -> Int {
        switch direction {
        case .left: return max(0, offset - count)
        case .right: return min(length, offset + count)
        case .up, .down:
            let (line, column) = place(offset)
            let target = max(0, min(lines.count - 1, line + (direction == .down ? count : -count)))
            return lineStart(target) + min(column, lineLength(target))
        }
    }
    func characterRange(containing offset: Int) -> Range<Int> {
        let o = min(max(offset, 0), length)
        return o..<min(o + 1, length)
    }
    func lineRange(containing offset: Int) -> Range<Int> {
        let (line, _) = place(offset)
        return lineStart(line)..<(lineStart(line) + lineLength(line))
    }
    func canPerform(_ command: TextInputCommand) -> Bool {
        switch command {
        case .cut, .copy: !selection.isEmpty
        case .paste, .select, .selectAll: true
        case .undo: canUndoNow
        case .redo: canRedoNow
        }
    }
    func perform(_ command: TextInputCommand) { log.append("perform(\(command))") }
    func endEditing() { log.append("endEditing") }

    // MARK: The grid

    private var lines: [Range<Int>] {
        var result: [Range<Int>] = [], start = 0
        for (i, unit) in units.enumerated() where unit == 10 { result.append(start..<i); start = i + 1 }
        result.append(start..<units.count)
        return result
    }
    private func lineStart(_ line: Int) -> Int { lines[line].lowerBound }
    private func lineLength(_ line: Int) -> Int { lines[line].count }
    private func place(_ offset: Int) -> (line: Int, column: Int) {
        let o = min(max(offset, 0), length)
        for (i, range) in lines.enumerated().reversed() where o >= range.lowerBound { return (i, o - range.lowerBound) }
        return (0, 0)
    }
    private func rect(line: Int, from: Int, to: Int, width: Float) -> Bounds<Pixels> {
        Bounds(origin: Point(x: Pixels(origin.x.value + Float(from) * 10), y: Pixels(origin.y.value + Float(line) * 20)),
               size: Size(width: Pixels(width > 0 ? width : Float(to - from) * 10), height: Pixels(20)))
    }
    private func union(_ a: Bounds<Pixels>, _ b: Bounds<Pixels>) -> Bounds<Pixels> {
        let x0 = min(a.origin.x.value, b.origin.x.value), y0 = min(a.origin.y.value, b.origin.y.value)
        let x1 = max(a.origin.x.value + a.size.width.value, b.origin.x.value + b.size.width.value)
        let y1 = max(a.origin.y.value + a.size.height.value, b.origin.y.value + b.size.height.value)
        return Bounds(origin: Point(x: Pixels(x0), y: Pixels(y0)), size: Size(width: Pixels(x1 - x0), height: Pixels(y1 - y0)))
    }
    private func clamp(_ range: Range<Int>) -> Range<Int> {
        let a = min(max(range.lowerBound, 0), length), b = min(max(range.upperBound, 0), length)
        return a..<max(a, b)
    }
    private func splice(_ range: Range<Int>, _ text: String) {
        let r = clamp(range)
        units.replaceSubrange(r, with: Array(text.utf16))
        let caret = r.lowerBound + text.utf16.count
        selection = caret..<caret
    }
}

/// What `TextInputChange` holds, as plain flags.
struct UIKitTestChange: OptionSet {
    let rawValue: Int
    static let text = UIKitTestChange(rawValue: 1)
    static let selection = UIKitTestChange(rawValue: 2)
    static let marked = UIKitTestChange(rawValue: 4)
    static let geometry = UIKitTestChange(rawValue: 8)
    static let traits = UIKitTestChange(rawValue: 16)

    fileprivate var resolved: TextInputChange {
        var change: TextInputChange = []
        if contains(.text) { change.insert(.text) }
        if contains(.selection) { change.insert(.selection) }
        if contains(.marked) { change.insert(.marked) }
        if contains(.geometry) { change.insert(.geometry) }
        if contains(.traits) { change.insert(.traits) }
        return change
    }
}

extension UIKitWindow {
    /// Gives the window a fake client through the same entry the core uses.
    func setTestClient(_ client: UIKitFakeTextClient?) { setTextInputClient(client) }

    /// The keyboard's overlap as plain values.
    var testKeyboardOverlap: (height: Float, isMoving: Bool) { (keyboardOverlap.height.value, keyboardOverlap.isMoving) }

    func testClientDidChange(_ change: UIKitTestChange) { textInputClientDidChange(change.resolved) }
}

extension UIKitTextInputView {
    var testClient: UIKitFakeTextClient? { client as? UIKitFakeTextClient }
}
#endif
