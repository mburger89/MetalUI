#if canImport(UIKit)
import UIKit
import MetalUICore
import MetalUIPlatform

/// The one view that adopts `UITextInput` for the focused text (`UT-B`, iOS stage 2, record 520).
///
/// It is a transparent subview of the host view that covers the focused text's visible rectangle and draws nothing: MetalUI draws the
/// text and the selection fill, UIKit the caret, the handles, the loupe, the edit menu and the correction highlight (`UT-C`). It is
/// first responder while any text is focused, and when focus moves to another field it changes its document inside the will and did
/// calls (spec L7), so the keyboard stays. Every `UITextInput` member maps onto the `TextInputClient`; positions carry the client's
/// anchors.
@MainActor
final class UIKitTextInputView: UIView, UITextInput {
    /// The focused text, or nil between two focuses (then the view waits one main-loop turn before it resigns).
    private(set) var client: (any TextInputClient)?
    /// The host view this one sits in: window points are its coordinates, and the text view's frame is the client's visible rect.
    private(set) weak var host: UIKitHostView?
    /// The interaction that gives the caret, the handles, the loupe and the edit menu; nil for a terminal.
    private(set) var interaction: UITextInteraction?
    private let undo = UIKitTextUndoManager()

    /// Whether the app is in the foreground; a test replaces it.
    var isForeground: @MainActor () -> Bool = { true }
    /// Whether a system picker or alert is presented over the window; a test replaces it.
    var isCovered: @MainActor () -> Bool = { false }
    /// How many times UIKit resigned this view; a test reads it.
    private(set) var resignCount = 0
    /// How many times the view told its client to end editing.
    private(set) var endEditingCount = 0

    private var resignGeneration = 0
    private var isChangingClient = false
    private var isResigningOnRequest = false
    private var appliedTraits: TextInputTraits?
    private var reacquireTimer: Timer?
    private var wantsFirstResponder = false

    // MARK: Set up

    init(host: UIKitHostView) {
        self.host = host
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = nil
        clipsToBounds = false
        isAccessibilityElement = false   // stage 4 turns it on for the focused field's node
        undo.client = { [weak self] in self?.client }
    }

    required init?(coder: NSCoder) { fatalError() }

    isolated deinit { reacquireTimer?.invalidate() }

    // MARK: The client

    /// Swaps the document (spec L7): the will calls, the swap, the did calls, the new frame, `reloadInputViews()` only when the keyboard
    /// traits differ. A nil client resigns on the next main-loop turn unless a client has come by then.
    func setClient(_ new: (any TextInputClient)?) {
        resignGeneration += 1
        if let old = client, let new, old === new { return }
        if client == nil, new == nil { scheduleResign(); return }
        isChangingClient = true
        defer { isChangingClient = false }
        inputDelegate?.textWillChange(self)
        inputDelegate?.selectionWillChange(self)
        client = new
        inputDelegate?.selectionDidChange(self)
        inputDelegate?.textDidChange(self)
        updateInteraction()
        updateFrame()
        let traits = new?.traits
        let traitsDiffer = traits != appliedTraits
        if let traits { apply(traits) }
        if new == nil {
            scheduleResign()
        } else {
            wantsFirstResponder = false
            reacquireTimer?.invalidate()
            if !isFirstResponder { _ = becomeFirstResponder() }
            if traitsDiffer, isFirstResponder { reloadInputViews() }
        }
        displayInteraction?.setNeedsSelectionUpdate()
    }

    /// The client changed for a reason other than a call UIKit made (`TextInputHosting.textInputClientDidChange`).
    func clientDidChange(_ change: TextInputChange) {
        guard client != nil else { return }
        if change.contains(.text) || change.contains(.marked) { inputDelegate?.textWillChange(self); inputDelegate?.textDidChange(self) }
        if change.contains(.selection) || change.contains(.marked) {
            inputDelegate?.selectionWillChange(self)
            inputDelegate?.selectionDidChange(self)
        }
        if change.contains(.traits), let traits = client?.traits {
            let differs = traits != appliedTraits
            apply(traits)
            if differs, isFirstResponder { reloadInputViews() }
        }
        if change.contains(.geometry) || !change.isDisjoint(with: [.text, .selection, .marked]) {
            updateFrame()
            displayInteraction?.setNeedsSelectionUpdate()
        }
    }

    private func scheduleResign() {
        let generation = resignGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self, generation == resignGeneration, client == nil, isFirstResponder else { return }
            isResigningOnRequest = true
            _ = resignFirstResponder()
            isResigningOnRequest = false
        }
    }

    // MARK: Frame and hit testing

    /// How many times `reloadInputViews()` ran; a test reads it.
    private(set) var reloadCount = 0

    override func reloadInputViews() {
        reloadCount += 1
        super.reloadInputViews()
    }

    /// The view covers the text's visible rectangle; with none it keeps first responder at zero size and hides the selection display.
    private func updateFrame() {
        if let bounds = client?.visibleBounds {
            let rect = CGRect(bounds)
            if frame != rect { frame = rect }
            displayInteraction?.isActivated = true
        } else {
            if frame.size != .zero { frame = CGRect(origin: frame.origin, size: .zero) }
            displayInteraction?.isActivated = false
        }
    }

    /// The handles' touch rectangles are padded by this much.
    static let handleSlop: CGFloat = 22

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard let client else { return false }
        let hostPoint = toHost(point)
        if client.visibleBounds != nil, client.owns(Point(x: Pixels(Float(hostPoint.x)), y: Pixels(Float(hostPoint.y)))) { return true }
        return handleRects().contains { $0.insetBy(dx: -Self.handleSlop, dy: -Self.handleSlop).contains(hostPoint) }
    }

    /// The two selection ends' rectangles in host coordinates; none for a caret.
    private func handleRects() -> [CGRect] {
        guard let client, client.visibleBounds != nil else { return [] }
        let selection = client.selection
        guard !selection.isEmpty else { return [] }
        let rects = client.selectionRects(for: selection)
        return [rects.first(where: \.containsStart), rects.last(where: \.containsEnd)].compactMap { $0.map { CGRect($0.rect) } }
    }

    private func toHost(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + frame.origin.x, y: point.y + frame.origin.y) }

    private func toLocal(_ rect: Bounds<Pixels>) -> CGRect {
        let host = CGRect(rect)
        return host.offsetBy(dx: -frame.origin.x, dy: -frame.origin.y)
    }

    // MARK: Hardware keys

    /// The router that decides which presses UIKit gets (`UT-F`); made with the view.
    private(set) lazy var keyRouter: UIKitTextKeyRouter? = host.map { UIKitTextKeyRouter(host: $0) }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard let client, let keyRouter else { super.pressesBegan(presses, with: event); return }
        let rest = keyRouter.began(presses, client: client)
        if !rest.isEmpty { super.pressesBegan(rest, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard let keyRouter else { super.pressesEnded(presses, with: event); return }
        let rest = keyRouter.ended(presses)
        if !rest.isEmpty { super.pressesEnded(rest, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        keyRouter?.cancelled(presses)
        super.pressesCancelled(presses, with: event)
    }

    // MARK: Interaction

    /// The system's selection display, once the interaction has installed it.
    var displayInteraction: UITextSelectionDisplayInteraction? { interactions.lazy.compactMap { $0 as? UITextSelectionDisplayInteraction }.first }

    private func updateInteraction() {
        let wants = client != nil && client?.kind != .external
        if wants, interaction == nil {
            let new = UITextInteraction(for: .editable)
            new.textInput = self
            addInteraction(new)
            interaction = new
        } else if !wants, let interaction, client != nil {
            removeInteraction(interaction)
            self.interaction = nil
        }
        adaptInteraction()
    }

    /// The highlight is replaced with an empty view (spec L2: MetalUI fills the selection, under its glyphs) and the recognizers take only
    /// a finger and a pencil (spec L10: an indirect pointer selects as on the Mac).
    func adaptInteraction() {
        guard interaction != nil else { return }
        if let display = displayInteraction, !(display.highlightView is UIKitEmptyHighlightView) {
            display.highlightView = UIKitEmptyHighlightView()
        }
        let direct = [NSNumber(value: UITouch.TouchType.direct.rawValue), NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        for recognizer in gestureRecognizers ?? [] where recognizer.allowedTouchTypes != direct {
            recognizer.allowedTouchTypes = direct
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        adaptInteraction()
        if client != nil, !isFirstResponder { _ = becomeFirstResponder() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        adaptInteraction()
    }

    // MARK: First responder

    override var canBecomeFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { adaptInteraction() }
        return became
    }

    /// A resign with a live client is the keyboard's own dismissal: the text gives up focus. Not when the app is leaving the
    /// foreground, not while the client changes, and not when a system picker or alert took over: then the view takes the
    /// responder back afterwards.
    override func resignFirstResponder() -> Bool {
        let did = super.resignFirstResponder()
        guard did else { return false }
        resignCount += 1
        guard let client, !isChangingClient, !isResigningOnRequest else { return did }
        if isForeground(), !isCovered(), window?.rootViewController?.presentedViewController == nil {
            endEditingCount += 1
            client.endEditing()
        } else {
            wantsFirstResponder = true
            startReacquireTimer()
        }
        return did
    }

    private func startReacquireTimer() {
        reacquireTimer?.invalidate()
        reacquireTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reacquireIfPossible() }
        }
    }

    /// Takes the responder back once the app is in the foreground again and nothing is presented over the window.
    func reacquireIfPossible() {
        guard wantsFirstResponder else { reacquireTimer?.invalidate(); return }
        guard client != nil, window != nil else { wantsFirstResponder = false; reacquireTimer?.invalidate(); return }
        guard isForeground(), !isCovered(), window?.rootViewController?.presentedViewController == nil else { return }
        wantsFirstResponder = false
        reacquireTimer?.invalidate()
        _ = becomeFirstResponder()
    }

    // MARK: Traits

    var keyboardType: UIKeyboardType = .default
    var returnKeyType: UIReturnKeyType = .default
    var autocapitalizationType: UITextAutocapitalizationType = .sentences
    var autocorrectionType: UITextAutocorrectionType = .default
    var spellCheckingType: UITextSpellCheckingType = .default
    var smartQuotesType: UITextSmartQuotesType = .default
    var smartDashesType: UITextSmartDashesType = .default
    var smartInsertDeleteType: UITextSmartInsertDeleteType = .default
    var inlinePredictionType: UITextInlinePredictionType = .default
    var isSecureTextEntry = false
    var enablesReturnKeyAutomatically = false

    /// What a client's traits set on the view; `nil` is UIKit's own default. A plain text (code) turns correction, spell check, smart
    /// punctuation and capitalization off.
    func apply(_ traits: TextInputTraits) {
        appliedTraits = traits
        keyboardType = Self.keyboardType(traits.keyboardType)
        returnKeyType = traits.submitLabel.map(Self.returnKey) ?? .default
        autocapitalizationType = traits.autocapitalization.map(Self.capitalization) ?? (traits.isPlain ? .none : .sentences)
        // `autocorrectionDisabled` is a tri-state: true is no, false is yes, nil is UIKit's own default (SwiftUI's `autocorrectionDisabled(false)`
        // sets the trait to yes). The flags below are the ones a `SecureField` sets (`IOS-P10`); a plain text turns every one off.
        let noCorrection = traits.isPlain || traits.autocorrectionDisabled == true
        autocorrectionType = noCorrection ? .no : (traits.autocorrectionDisabled == false ? .yes : .default)
        spellCheckingType = noCorrection || traits.spellCheckingDisabled ? .no : .default
        smartQuotesType = traits.isPlain || traits.smartQuotesDisabled ? .no : .default
        smartDashesType = traits.isPlain || traits.smartDashesDisabled ? .no : .default
        smartInsertDeleteType = traits.isPlain || traits.smartInsertDeleteDisabled ? .no : .default
        inlinePredictionType = traits.inlinePredictionDisabled ? .no : .default
        isSecureTextEntry = traits.isSecure
        tintColor = traits.tint.map(UIColor.init(hsla:))
    }

    static func keyboardType(_ type: KeyboardType) -> UIKeyboardType {
        switch type {
        case .default: .default
        case .asciiCapable: .asciiCapable
        case .numbersAndPunctuation: .numbersAndPunctuation
        case .URL: .URL
        case .numberPad: .numberPad
        case .phonePad: .phonePad
        case .namePhonePad: .namePhonePad
        case .emailAddress: .emailAddress
        case .decimalPad: .decimalPad
        case .twitter: .twitter
        case .webSearch: .webSearch
        case .asciiCapableNumberPad: .asciiCapableNumberPad
        }
    }

    static func returnKey(_ label: SubmitLabel) -> UIReturnKeyType {
        switch label.kind {
        case .done: .done
        case .go: .go
        case .send: .send
        case .join: .join
        case .route: .route
        case .search: .search
        case .return: .default
        case .next: .next
        case .continue: .continue
        }
    }

    static func capitalization(_ value: TextInputAutocapitalization) -> UITextAutocapitalizationType {
        switch value.kind {
        case .never: .none
        case .words: .words
        case .sentences: .sentences
        case .characters: .allCharacters
        }
    }

    // MARK: UITextInput: the document

    weak var inputDelegate: (any UITextInputDelegate)?
    var markedTextStyle: [NSAttributedString.Key: Any]?
    var selectionAffinity: UITextStorageDirection = .forward
    lazy var tokenizer: any UITextInputTokenizer = UITextInputStringTokenizer(textInput: self)
    var textInputView: UIView { self }
    override var undoManager: UndoManager? { undo }

    private func position(_ offset: Int) -> UIKitTextPosition {
        let clamped = min(max(offset, 0), client?.length ?? 0)
        return UIKitTextPosition(anchor: client?.anchor(at: clamped) ?? TextInputAnchor(member: nil, offset: clamped))
    }

    private func offset(_ position: UITextPosition) -> Int {
        guard let client, let position = position as? UIKitTextPosition else { return 0 }
        return client.offset(of: position.anchor)
    }

    private func range(_ range: Range<Int>) -> UIKitTextRange { UIKitTextRange(start: position(range.lowerBound), end: position(range.upperBound)) }

    private func offsets(_ range: UITextRange) -> Range<Int> {
        let a = offset(range.start), b = offset(range.end)
        return min(a, b)..<max(a, b)
    }

    var beginningOfDocument: UITextPosition { position(0) }
    var endOfDocument: UITextPosition { position(client?.length ?? 0) }

    var selectedTextRange: UITextRange? {
        get { client.map { range($0.selection) } }
        set {
            guard let client, let newValue else { return }
            client.setSelection(offsets(newValue))
        }
    }

    var markedTextRange: UITextRange? { client?.markedRange.map { range($0) } }

    func text(in range: UITextRange) -> String? { client?.text(in: offsets(range)) }

    func replace(_ range: UITextRange, withText text: String) { client?.replace(offsets(range), with: text) }

    func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        let start = max(selectedRange.location, 0)
        client?.setMarkedText(markedText ?? "", selected: start..<(start + max(selectedRange.length, 0)))
    }

    func unmarkText() { client?.unmarkText() }

    var hasText: Bool { (client?.length ?? 0) > 0 }

    func insertText(_ text: String) { client?.insertText(text) }

    /// Passes through. UIKit's one-character selection before a caret Backspace (spec L5) passes through too; Task 5 undoes it.
    func deleteBackward() { client?.deleteBackward() }

    // MARK: UITextInput: positions

    func textRange(from fromPosition: UITextPosition, to toPosition: UITextPosition) -> UITextRange? {
        let a = offset(fromPosition), b = offset(toPosition)
        return range(min(a, b)..<max(a, b))
    }

    func position(from position: UITextPosition, offset: Int) -> UITextPosition? {
        guard let client else { return nil }
        let from = self.offset(position)
        if offset == 0 { return position }
        let moved = client.offset(from: from, moving: offset > 0 ? .right : .left, by: abs(offset))
        if moved == from { return nil }
        return self.position(moved)
    }

    func position(from position: UITextPosition, in direction: UITextLayoutDirection, offset: Int) -> UITextPosition? {
        guard let client else { return nil }
        let from = self.offset(position)
        if offset == 0 { return position }
        let mapped: TextInputDirection = switch direction {
        case .left: .left
        case .right: .right
        case .up: .up
        case .down: .down
        @unknown default: .right
        }
        let moved = client.offset(from: from, moving: mapped, by: abs(offset))
        return moved == from ? nil : self.position(moved)
    }

    func compare(_ position: UITextPosition, to other: UITextPosition) -> ComparisonResult {
        let a = offset(position), b = offset(other)
        return a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame)
    }

    /// UTF-16 units between two positions: the cheap answer for a document that may be a code file.
    func offset(from: UITextPosition, to toPosition: UITextPosition) -> Int { offset(toPosition) - offset(from) }

    func position(within range: UITextRange, farthestIn direction: UITextLayoutDirection) -> UITextPosition? {
        switch direction {
        case .left, .up: range.start
        case .right, .down: range.end
        @unknown default: range.end
        }
    }

    func characterRange(byExtending position: UITextPosition, in direction: UITextLayoutDirection) -> UITextRange? {
        let at = offset(position)
        switch direction {
        case .left, .up: return range(0..<at)
        case .right, .down: return range(at..<(client?.length ?? 0))
        @unknown default: return range(at..<at)
        }
    }

    func baseWritingDirection(for position: UITextPosition, in direction: UITextStorageDirection) -> NSWritingDirection { .natural }

    func setBaseWritingDirection(_ writingDirection: NSWritingDirection, for range: UITextRange) {}

    // MARK: UITextInput: geometry

    func firstRect(for range: UITextRange) -> CGRect {
        guard let client else { return .zero }
        let span = offsets(range)
        if let first = client.selectionRects(for: span).first { return toLocal(first.rect) }
        return toLocal(client.boundingRect(for: span))
    }

    func caretRect(for position: UITextPosition) -> CGRect {
        guard let client else { return .zero }
        return toLocal(client.caretRect(at: offset(position)))
    }

    func selectionRects(for range: UITextRange) -> [UITextSelectionRect] {
        guard let client else { return [] }
        return client.selectionRects(for: offsets(range)).map {
            UIKitTextSelectionRect(rect: toLocal($0.rect), containsStart: $0.containsStart, containsEnd: $0.containsEnd,
                                   isRightToLeft: $0.isRightToLeft)
        }
    }

    private func closest(to point: CGPoint) -> Int {
        let at = toHost(point)
        return client?.closestOffset(to: Point(x: Pixels(Float(at.x)), y: Pixels(Float(at.y)))) ?? 0
    }

    func closestPosition(to point: CGPoint) -> UITextPosition? { client == nil ? nil : position(closest(to: point)) }

    func closestPosition(to point: CGPoint, within range: UITextRange) -> UITextPosition? {
        guard client != nil else { return nil }
        let span = offsets(range)
        return position(min(max(closest(to: point), span.lowerBound), span.upperBound))
    }

    func characterRange(at point: CGPoint) -> UITextRange? {
        client.map { range($0.characterRange(containing: closest(to: point))) }
    }

    // MARK: The edit menu and the floating cursor

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        guard let client else { return false }
        switch action {
        case #selector(UIResponderStandardEditActions.cut(_:)): return client.canPerform(.cut)
        case #selector(UIResponderStandardEditActions.copy(_:)): return client.canPerform(.copy)
        case #selector(UIResponderStandardEditActions.paste(_:)): return client.canPerform(.paste)
        case #selector(UIResponderStandardEditActions.select(_:)): return client.canPerform(.select)
        case #selector(UIResponderStandardEditActions.selectAll(_:)): return client.canPerform(.selectAll)
        default: return super.canPerformAction(action, withSender: sender)
        }
    }

    override func cut(_ sender: Any?) { client?.perform(.cut) }
    override func copy(_ sender: Any?) { client?.perform(.copy) }
    override func paste(_ sender: Any?) { client?.perform(.paste) }
    override func select(_ sender: Any?) { client?.perform(.select) }
    override func selectAll(_ sender: Any?) { client?.perform(.selectAll) }

    private var floatingStart: CGPoint?
    private var floatingCaret = CGPoint.zero

    /// Holding the space bar moves the caret (spec L9): the caret's rectangle moves by the translation, through `closestOffset`.
    func beginFloatingCursor(at point: CGPoint) {
        guard let client else { return }
        floatingStart = point
        let caret = toLocal(client.caretRect(at: client.selection.upperBound))
        floatingCaret = CGPoint(x: caret.midX, y: caret.midY)
    }

    func updateFloatingCursor(at point: CGPoint) {
        guard let client, let start = floatingStart else { return }
        let target = CGPoint(x: floatingCaret.x + point.x - start.x, y: floatingCaret.y + point.y - start.y)
        let offset = closest(to: target)
        client.setSelection(offset..<offset)
    }

    func endFloatingCursor() { floatingStart = nil }
}

extension CGRect {
    init(_ bounds: Bounds<Pixels>) {
        self.init(x: CGFloat(bounds.origin.x.value), y: CGFloat(bounds.origin.y.value),
                  width: CGFloat(bounds.size.width.value), height: CGFloat(bounds.size.height.value))
    }
}

extension UIColor {
    convenience init(hsla: Hsla) {
        let rgba = hsla.toRgba()
        self.init(red: CGFloat(rgba.r), green: CGFloat(rgba.g), blue: CGFloat(rgba.b), alpha: CGFloat(rgba.a))
    }
}
#endif
