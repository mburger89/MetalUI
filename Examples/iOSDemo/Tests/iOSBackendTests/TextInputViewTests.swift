#if os(iOS)
import Testing
import MetalUI
import UIKit
@testable import MetalUIUIKit

/// Records the calls UIKit's input system would hear.
@MainActor private final class RecordingDelegate: NSObject, UITextInputDelegate {
    var calls: [String] = []
    func selectionWillChange(_ textInput: (any UITextInput)?) { calls.append("selectionWillChange") }
    func selectionDidChange(_ textInput: (any UITextInput)?) { calls.append("selectionDidChange") }
    func textWillChange(_ textInput: (any UITextInput)?) { calls.append("textWillChange") }
    func textDidChange(_ textInput: (any UITextInput)?) { calls.append("textDidChange") }
    @available(iOS 18.4, *)
    func conversationContext(_ context: UIConversationContext?, didChange textInput: (any UITextInput)?) {}
}

@MainActor private func hostedWindow() throws -> UIKitWindow {
    let window = try UIKitTestSupport.window(points: CGSize(width: 390, height: 600), scale: 2)
    window.hostView.window?.makeKeyAndVisible()
    return window
}

/// Lets the main queue run one turn.
@MainActor private func turn() async {
    await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
}

private func point(_ x: Float, _ y: Float) -> Point<Pixels> { Point(x: Pixels(x), y: Pixels(y)) }

@MainActor
@Suite struct TextInputViewTests {
    @Test func aCorrectionReplacesTheRangeAndKeepsOneDocument() throws {
        // Spec L3: typing `teh ` arrives as three letters, a replace of the word, then the space.
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("")
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        for letter in ["t", "e", "h"] { view.insertText(letter) }
        let word = try #require(view.textRange(from: view.beginningOfDocument, to: view.endOfDocument))
        view.replace(word, withText: "the")
        view.insertText(" ")
        #expect(client.string == "the ")
        #expect(client.selection == 4..<4)
        #expect(client.log == ["insertText(\"t\")", "insertText(\"e\")", "insertText(\"h\")", "replace(0..<3, \"the\")", "insertText(\" \")"])
        #expect(view.hasText)
    }

    @Test func aCaretBackspaceArrivesAsASelectionThenADelete() throws {
        // Spec L5: Backspace with a caret is `selectedTextRange = (i-1)..<i`, then `deleteBackward()`; at 0 only the delete.
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("abcde")
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        view.selectedTextRange = view.textRange(from: try #require(view.position(from: view.endOfDocument, offset: -1)), to: view.endOfDocument)
        view.deleteBackward()
        #expect(client.log == ["setSelection(4..<5)", "deleteBackward"])
        #expect(client.string == "abcd")
        client.log = []
        client.select(0..<0)
        view.deleteBackward()
        #expect(client.log == ["deleteBackward"])
    }

    @Test func equalAnchorsAreEqualPositions() throws {
        // Spec L4: without `isEqual` and `hash` UIKit underlined all the text after a correction.
        let window = try hostedWindow()
        window.setTestClient(UIKitFakeTextClient("hello"))
        let view = try #require(window.textInputView)
        let a = try #require(view.position(from: view.beginningOfDocument, offset: 2))
        let b = try #require(view.position(from: view.beginningOfDocument, offset: 2))
        let c = try #require(view.position(from: view.beginningOfDocument, offset: 3))
        #expect(a !== b)
        #expect(a.isEqual(b))
        #expect(a.hash == b.hash)
        #expect(!a.isEqual(c))
        #expect(Set([a, b, c]).count == 2)
        let r1 = try #require(view.textRange(from: a, to: c)), r2 = try #require(view.textRange(from: b, to: c))
        #expect(r1.isEqual(r2) && r1.hash == r2.hash)
        #expect(!r1.isEqual(view.textRange(from: a, to: a)))
        #expect(view.textRange(from: a, to: a)?.isEmpty == true)
        // A reversed pair is ordered.
        let reversed = try #require(view.textRange(from: c, to: a))
        #expect(reversed.isEqual(r1))
    }

    @Test func aClientClearedAndSetInOneTickKeepsFirstResponder() async throws {
        // Spec L7: focus that passes through nil between two fields keeps the keyboard.
        let window = try hostedWindow()
        window.setTestClient(UIKitFakeTextClient("a"))
        let view = try #require(window.textInputView)
        #expect(view.isFirstResponder)
        window.setTestClient(nil)
        window.setTestClient(UIKitFakeTextClient("b"))
        await turn()
        await turn()
        #expect(view.isFirstResponder)
        #expect(view.resignCount == 0)
        #expect(view.testClient?.string == "b")
    }

    @Test func aClientClearedForAWholeTurnResigns() async throws {
        let window = try hostedWindow()
        window.setTestClient(UIKitFakeTextClient("a"))
        let view = try #require(window.textInputView)
        window.setTestClient(nil)
        #expect(view.isFirstResponder)   // not at once: the next main-loop turn decides
        await turn()
        #expect(!view.isFirstResponder)
        #expect(view.endEditingCount == 0)   // the window asked for this; the client is not told to end editing
    }

    @Test func switchingClientsChangesTheDocumentInsideTheWillAndDidCalls() throws {
        let window = try hostedWindow()
        window.setTestClient(UIKitFakeTextClient("a"))
        let view = try #require(window.textInputView)
        let delegate = RecordingDelegate()
        view.inputDelegate = delegate
        let other = UIKitFakeTextClient("bcd")
        window.setTestClient(other)
        #expect(delegate.calls == ["textWillChange", "selectionWillChange", "selectionDidChange", "textDidChange"])
        #expect(view.isFirstResponder)
        #expect(view.text(in: try #require(view.textRange(from: view.beginningOfDocument, to: view.endOfDocument))) == "bcd")
        #expect(view.resignCount == 0)
    }

    @Test func reloadInputViewsRunsOnlyWhenTheTraitsDiffer() throws {
        let window = try hostedWindow()
        let first = UIKitFakeTextClient("a")
        first.keyboard = .numberPad
        window.setTestClient(first)
        let view = try #require(window.textInputView)
        #expect(view.keyboardType == .numberPad)
        let before = view.reloadCount
        let same = UIKitFakeTextClient("b")
        same.keyboard = .numberPad
        window.setTestClient(same)
        #expect(view.reloadCount == before)
        let different = UIKitFakeTextClient("c")
        different.keyboard = .emailAddress
        window.setTestClient(different)
        #expect(view.keyboardType == .emailAddress)
        #expect(view.reloadCount == before + 1)
    }

    @Test func theTraitsMapOntoUITextInputTraits() throws {
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("x")
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        // nil is UIKit's own default.
        #expect(view.returnKeyType == .default)
        #expect(view.autocapitalizationType == .sentences)
        #expect(view.autocorrectionType == .default)
        #expect(!view.isSecureTextEntry)
        client.submit = .search
        client.capitalization = .words
        client.correctionDisabled = true
        client.secure = true
        client.tint = .rgb(0xFF0000)
        view.apply(client.traits)
        #expect(view.returnKeyType == .search)
        #expect(view.autocapitalizationType == .words)
        #expect(view.autocorrectionType == .no)
        #expect(view.spellCheckingType == .no)
        #expect(view.isSecureTextEntry)
        #expect(view.tintColor != nil)
        client.correctionDisabled = false
        client.secure = false
        client.plain = true
        client.capitalization = nil
        view.apply(client.traits)
        // Plain (code): no correction, spell check, smart punctuation or capitalization.
        #expect(view.autocorrectionType == .no)
        #expect(view.spellCheckingType == .no)
        #expect(view.smartQuotesType == .no && view.smartDashesType == .no && view.smartInsertDeleteType == .no)
        #expect(view.autocapitalizationType == .none)
    }

    /// **The five flags a `SecureField` sets reach UIKit, each on its own trait, and `autocorrectionDisabled` is a tri-state** (true
    /// no, false yes, nil UIKit's default). Mutations: drop any one of the five lines in `apply` (each reddens its own expectation); map
    /// `autocorrectionDisabled == false` to `.default`.
    @Test func theSecureFlagsAndTheCorrectionTriStateMapOntoUIKit() throws {
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("x")
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        #expect(view.spellCheckingType == .default && view.smartQuotesType == .default && view.smartDashesType == .default)
        #expect(view.smartInsertDeleteType == .default && view.inlinePredictionType == .default)
        client.spellCheckingOff = true
        view.apply(client.traits)
        #expect(view.spellCheckingType == .no && view.smartQuotesType == .default && view.smartDashesType == .default)
        #expect(view.smartInsertDeleteType == .default && view.inlinePredictionType == .default && view.autocorrectionType == .default)
        client.spellCheckingOff = false
        client.smartQuotesOff = true
        view.apply(client.traits)
        #expect(view.smartQuotesType == .no && view.spellCheckingType == .default && view.smartDashesType == .default)
        client.smartQuotesOff = false
        client.smartDashesOff = true
        view.apply(client.traits)
        #expect(view.smartDashesType == .no && view.smartQuotesType == .default && view.smartInsertDeleteType == .default)
        client.smartDashesOff = false
        client.smartInsertDeleteOff = true
        view.apply(client.traits)
        #expect(view.smartInsertDeleteType == .no && view.smartDashesType == .default && view.inlinePredictionType == .default)
        client.smartInsertDeleteOff = false
        client.inlinePredictionOff = true
        view.apply(client.traits)
        #expect(view.inlinePredictionType == .no && view.smartInsertDeleteType == .default)
        client.inlinePredictionOff = false
        view.apply(client.traits)
        #expect(view.inlinePredictionType == .default)
        for (disabled, expected) in [(true, UITextAutocorrectionType.no), (false, .yes), (nil, .default)] as [(Bool?, UITextAutocorrectionType)] {
            client.correctionDisabled = disabled
            view.apply(client.traits)
            #expect(view.autocorrectionType == expected, "autocorrectionDisabled \(String(describing: disabled))")
        }
    }

    @Test func theHighlightIsEmptyAndTheHandlesStay() throws {
        let window = try hostedWindow()
        window.setTestClient(UIKitFakeTextClient("hello world", caret: 0))
        let view = try #require(window.textInputView)
        view.layoutIfNeeded()
        let display = try #require(view.displayInteraction)
        #expect(display.highlightView is UIKitEmptyHighlightView)
        #expect(display.handleViews.count == 2)
        #expect(!(display.handleViews[0] is UIKitEmptyHighlightView))
        // The empty view keeps no rectangles whatever UIKit gives it.
        display.highlightView.selectionRects = [UIKitTextSelectionRect(rect: .init(x: 0, y: 0, width: 5, height: 5), containsStart: true,
                                                                       containsEnd: true, isRightToLeft: false)]
        #expect(display.highlightView.selectionRects.isEmpty)
    }

    @Test func anIndirectPointerIsNotTheInteractions() throws {
        let window = try hostedWindow()
        window.setTestClient(UIKitFakeTextClient("hello"))
        let view = try #require(window.textInputView)
        view.layoutIfNeeded()
        let recognizers = try #require(view.gestureRecognizers)
        #expect(!recognizers.isEmpty)
        let direct = Set([UITouch.TouchType.direct.rawValue, UITouch.TouchType.pencil.rawValue])
        for recognizer in recognizers {
            #expect(Set(recognizer.allowedTouchTypes.map(\.intValue)) == direct, "\(recognizer)")
        }
    }

    @Test func aPointTheClientDoesNotOwnFallsThrough() throws {
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("hello world", caret: 0)
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        window.hostView.layoutIfNeeded()
        let inside = CGPoint(x: 30, y: 110)
        #expect(window.hostView.hitTest(inside, with: nil) === view)
        // A popover over the field: the text is not the topmost thing there.
        client.ownsOverride = { _ in false }
        #expect(window.hostView.hitTest(inside, with: nil) === window.hostView)
        #expect(!view.point(inside: view.convert(inside, from: window.hostView), with: nil))
        // A selection handle still takes a touch up to 22 points outside the text.
        client.ownsOverride = { _ in false }
        client.select(0..<5)
        let end = CGPoint(x: 20 + 50, y: 110)   // the selection's end edge
        #expect(window.hostView.hitTest(CGPoint(x: end.x + 20, y: end.y), with: nil) === view)
        #expect(window.hostView.hitTest(CGPoint(x: end.x + 30, y: end.y), with: nil) === window.hostView)
        // A caret has no handle.
        client.select(5..<5)
        #expect(window.hostView.hitTest(CGPoint(x: end.x + 5, y: end.y), with: nil) === window.hostView)
    }

    @Test func nothingVisibleKeepsFirstResponderAtZeroSize() throws {
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("hello")
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        view.layoutIfNeeded()
        #expect(view.frame == CGRect(x: 20, y: 100, width: 300, height: 60))
        client.visible = nil
        window.testClientDidChange(.geometry)
        #expect(view.frame.size == .zero)
        #expect(view.isFirstResponder)
        #expect(view.displayInteraction?.isActivated == false)
        client.visible = Bounds(origin: point(0, 300), size: Size(width: Pixels(100), height: Pixels(40)))
        window.testClientDidChange(.geometry)
        #expect(view.frame == CGRect(x: 0, y: 300, width: 100, height: 40))
        #expect(view.displayInteraction?.isActivated == true)
    }

    @Test func aTerminalHasNoInteraction() throws {
        let window = try hostedWindow()
        let terminal = UIKitFakeTextClient("")
        terminal.fakeKind = .external
        window.setTestClient(terminal)
        let view = try #require(window.textInputView)
        #expect(view.isFirstResponder)
        #expect(view.interaction == nil)
        #expect(!view.interactions.contains { $0 is UITextInteraction })
        window.setTestClient(UIKitFakeTextClient("field"))
        #expect(view.interaction != nil)
        #expect(view.interactions.contains { $0 is UITextInteraction })
        window.setTestClient(terminal)
        #expect(view.interaction == nil)
    }

    @Test func dismissingTheKeyboardEndsEditingAndBackgroundingDoesNot() throws {
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("hello")
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        #expect(view.resignFirstResponder())   // the keyboard's own dismissal
        #expect(client.log.last == "endEditing")
        #expect(view.endEditingCount == 1)
        // Backgrounding: the app resigns the view and the text keeps focus.
        client.log = []
        _ = view.becomeFirstResponder()
        view.isForeground = { false }
        #expect(view.resignFirstResponder())
        #expect(!client.log.contains("endEditing"))
        #expect(!view.isFirstResponder)
        view.reacquireIfPossible()
        #expect(!view.isFirstResponder)   // still in the background
        view.isForeground = { true }
        view.reacquireIfPossible()
        #expect(view.isFirstResponder)
        #expect(!client.log.contains("endEditing"))
    }

    @Test func anAlertOverTheWindowDoesNotEndEditing() throws {
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("hello")
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        // A presented controller never completes its transition in a test window, so the seam stands for it.
        view.isCovered = { true }
        #expect(view.resignFirstResponder())
        #expect(!client.log.contains("endEditing"))
        view.reacquireIfPossible()
        #expect(!view.isFirstResponder)
        view.isCovered = { false }
        view.reacquireIfPossible()
        #expect(view.isFirstResponder)
    }

    @Test func theUndoManagerAsksTheClient() throws {
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("hello")
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        let manager = try #require(view.undoManager)
        #expect(!manager.canUndo && !manager.canRedo)
        client.canUndoNow = true
        client.canRedoNow = true
        #expect(manager.canUndo && manager.canRedo)
        manager.undo()
        manager.redo()
        #expect(client.log == ["perform(undo)", "perform(redo)"])
    }

    @Test func theEditMenuAsksTheClient() throws {
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("hello", caret: 5)
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        #expect(!view.canPerformAction(#selector(UIResponderStandardEditActions.copy(_:)), withSender: nil))
        #expect(view.canPerformAction(#selector(UIResponderStandardEditActions.paste(_:)), withSender: nil))
        client.select(0..<3)
        #expect(view.canPerformAction(#selector(UIResponderStandardEditActions.cut(_:)), withSender: nil))
        view.cut(nil); view.copy(nil); view.paste(nil); view.select(nil); view.selectAll(nil)
        #expect(client.log == ["perform(cut)", "perform(copy)", "perform(paste)", "perform(select)", "perform(selectAll)"])
    }

    @Test func theClientsChangesReachTheInputDelegate() throws {
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("hello")
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        let delegate = RecordingDelegate()
        view.inputDelegate = delegate
        window.testClientDidChange(.text)
        #expect(delegate.calls == ["textWillChange", "textDidChange"])
        delegate.calls = []
        window.testClientDidChange(.selection)
        #expect(delegate.calls == ["selectionWillChange", "selectionDidChange"])
        delegate.calls = []
        window.testClientDidChange(.geometry)
        #expect(delegate.calls.isEmpty)
        client.origin = point(40, 200)
        client.visible = Bounds(origin: point(40, 200), size: Size(width: Pixels(300), height: Pixels(60)))
        window.testClientDidChange(.geometry)
        #expect(view.frame.origin == CGPoint(x: 40, y: 200))
    }

    @Test func geometryIsAnsweredInTheViewsOwnCoordinates() throws {
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("hello\nworld", caret: 0)
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        // The caret before "w": window point (20, 120), the view's origin is (20, 100).
        let sixth = try #require(view.position(from: view.beginningOfDocument, offset: 6))
        #expect(view.caretRect(for: sixth).origin == CGPoint(x: 0, y: 20))
        let word = try #require(view.textRange(from: sixth, to: view.endOfDocument))
        let rects = view.selectionRects(for: word)
        #expect(rects.count == 1)
        #expect(rects[0].rect == CGRect(x: 0, y: 20, width: 50, height: 20))
        #expect(rects[0].containsStart && rects[0].containsEnd)
        #expect(view.firstRect(for: word) == CGRect(x: 0, y: 20, width: 50, height: 20))
        // A point in the view's space is moved back to window points for the client.
        let close = try #require(view.closestPosition(to: CGPoint(x: 21, y: 25)))
        #expect(view.offset(from: view.beginningOfDocument, to: close) == 6 + 2)
        let character = try #require(view.characterRange(at: CGPoint(x: 1, y: 5)))
        #expect(view.offset(from: view.beginningOfDocument, to: character.start) == 0)
        #expect(view.offset(from: view.beginningOfDocument, to: character.end) == 1)
        #expect(view.compare(sixth, to: view.endOfDocument) == .orderedAscending)
    }

    @Test func theFloatingCursorMovesTheCaretByTheTranslation() throws {
        // Spec L9: the caret's rectangle moves by the finger's translation, through `closestOffset`.
        let window = try hostedWindow()
        let client = UIKitFakeTextClient("hello\nworld", caret: 1)
        window.setTestClient(client)
        let view = try #require(window.textInputView)
        view.beginFloatingCursor(at: CGPoint(x: 100, y: 100))
        view.updateFloatingCursor(at: CGPoint(x: 130, y: 100))   // three characters to the right
        #expect(client.selection == 4..<4)
        view.updateFloatingCursor(at: CGPoint(x: 100, y: 125))   // a line down: the caret's row is the second
        #expect(client.selection == 7..<7)
        view.endFloatingCursor()
        client.log = []
        view.updateFloatingCursor(at: CGPoint(x: 0, y: 0))
        #expect(client.log.isEmpty)
    }

    @Test func aWindowWithNoTextFocusMakesNoViewAndNoTracker() throws {
        // The cost rule: a window that never focuses text has no view, no tracker and no observer to run for a frame.
        let window = try hostedWindow()
        #expect(window.textInputView == nil)
        #expect(window.textInput.tracker == nil)
        window.setTestClient(nil)
        window.testClientDidChange(.text)
        #expect(window.textInputView == nil)
        #expect(window.textInput.tracker == nil)
        #expect(window.hostView.subviews.allSatisfy { !($0 is UIKitTextInputView) })
        #expect(window.testKeyboardOverlap.height == 0)
    }
}
#endif
