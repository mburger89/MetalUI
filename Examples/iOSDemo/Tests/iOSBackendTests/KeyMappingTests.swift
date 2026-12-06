#if os(iOS)
import Testing
import MetalUI
import MetalUIPlatform
import UIKit
@testable import MetalUIUIKit

/// The hardware keyboard's `KeyEvent`s (ruling `UK-G`). The expected characters are `NSEvent`'s for the
/// same keys, which `AppKitPlatform.keyEvent` passes through unchanged: `NSUpArrowFunctionKey` U+F700, Down
/// U+F701, Left U+F702, Right U+F703, F1 U+F704, Forward Delete U+F728, Home U+F729, End U+F72B, Page Up
/// U+F72C, Page Down U+F72D (the list `TerminalInput.swift` documents and `TerminalEncoder` reads).
@Suite struct KeyMappingTests {
    private func event(_ usage: Int, _ chars: String = "", flags: UInt = 0, repeats: Bool = false) -> KeyEvent {
        UIKitKeyMapping.keyEvent(hidUsage: usage, characters: chars, charactersIgnoringModifiers: chars,
                                 modifierFlags: flags, isRepeat: repeats, timestamp: 5)
    }

    @Test(arguments: [(82, "\u{F700}"), (81, "\u{F701}"), (80, "\u{F702}"), (79, "\u{F703}"),
                      (74, "\u{F729}"), (77, "\u{F72B}"), (75, "\u{F72C}"), (78, "\u{F72D}"),
                      (76, "\u{F728}"), (58, "\u{F704}"), (69, "\u{F70F}"),
                      (40, "\r"), (88, "\u{3}"), (41, "\u{1B}"), (42, "\u{7F}"), (43, "\t")])
    func arrowKeysMapToAppKitsCharacters(usage: Int, expected: String) {
        // UIKit spells these keys with its own strings ("UIKeyInputUpArrow"); the table ignores them.
        let e = event(usage, "UIKeyInputWhatever")
        #expect(e.charactersIgnoringModifiers == expected)
        #expect(e.characters == expected)
    }

    @Test func shiftTabIsAppKitsBackTab() {
        #expect(event(43, "\t", flags: UIKitKeyMapping.shiftFlag).charactersIgnoringModifiers == "\u{19}")
    }

    @Test func commandAndShiftBecomeModifiers() {
        let flags = UIKitKeyMapping.commandFlag | UIKitKeyMapping.shiftFlag | 0x10000 /* caps lock: none */
        let e = event(4, "A", flags: flags)
        #expect(e.modifiers == [.command, .shift])
        #expect(UIKitKeyMapping.modifiers(flags: UIKitKeyMapping.controlFlag | UIKitKeyMapping.optionFlag)
                == [.control, .option])
        #expect(e.unshiftedKey == "a")
    }

    @Test func aRepeatIsMarked() {
        #expect(event(4, "a", repeats: true).isRepeat)
        #expect(!event(4, "a").isRepeat)
    }

    @Test func aShiftedPunctuationKeyKeepsItsUnshiftedSpelling() {
        let e = UIKitKeyMapping.keyEvent(hidUsage: 56, characters: "?", charactersIgnoringModifiers: "?",
                                         modifierFlags: UIKitKeyMapping.shiftFlag, isRepeat: false, timestamp: 1)
        #expect(e.unshiftedKey == "/")
        // Another layout's character is not guessed.
        let other = UIKitKeyMapping.keyEvent(hidUsage: 56, characters: "_", charactersIgnoringModifiers: "_",
                                             modifierFlags: UIKitKeyMapping.shiftFlag, isRepeat: false, timestamp: 1)
        #expect(other.unshiftedKey.isEmpty)
    }

    @Test func theKeypadIsMarked() {
        #expect(event(89, "1").isKeypad)
        #expect(!event(30, "1").isKeypad)
    }

    // MARK: through the host view

    @MainActor private func host() throws -> (UIKitHostView, Recorder) {
        let window = try UIKitTestSupport.window(points: CGSize(width: 400, height: 300), scale: 2)
        let recorder = Recorder()
        window.hostView.onInput = { recorder.events.append($0); return recorder.claim }
        return (window.hostView, recorder)
    }

    @MainActor final class Recorder { var events: [InputEvent] = []; var claim = false }

    @MainActor @Test func anUnclaimedPrintableKeyIsAKeyDownThenText() throws {
        let (view, r) = try host()
        view.handleKeyDown(hidUsage: 4, characters: "a", charactersIgnoringModifiers: "a", modifierFlags: 0, timestamp: 1)
        #expect(r.events.count == 2)
        guard case .keyDown(let k) = r.events[0], case .textInput(let t) = r.events[1] else {
            Issue.record("expected keyDown then textInput, got \(r.events)"); return
        }
        #expect(k.characters == "a" && t == "a")
    }

    @MainActor @Test func aClaimedKeyIsNotText() throws {
        let (view, r) = try host()
        r.claim = true
        let taken = view.handleKeyDown(hidUsage: 4, characters: "a", charactersIgnoringModifiers: "a",
                                       modifierFlags: 0, timestamp: 1)
        #expect(taken)
        #expect(r.events.count == 1)
    }

    @MainActor @Test func aCommandKeyAndAnArrowAreNeverText() throws {
        let (view, r) = try host()
        view.handleKeyDown(hidUsage: 4, characters: "a", charactersIgnoringModifiers: "a",
                           modifierFlags: UIKitKeyMapping.commandFlag, timestamp: 1)
        view.handleKeyDown(hidUsage: 82, characters: "", charactersIgnoringModifiers: "", modifierFlags: 0, timestamp: 2)
        #expect(r.events.count == 2)
        #expect(r.events.allSatisfy { if case .keyDown = $0 { return true } else { return false } })
    }

    @MainActor @Test func aSecondPressWithoutARelease_isARepeat() throws {
        let (view, r) = try host()
        r.claim = true
        for _ in 0..<2 {
            view.handleKeyDown(hidUsage: 4, characters: "a", charactersIgnoringModifiers: "a", modifierFlags: 0, timestamp: 1)
        }
        view.handleKeyUp(hidUsage: 4, characters: "a", charactersIgnoringModifiers: "a", modifierFlags: 0, timestamp: 2)
        view.handleKeyDown(hidUsage: 4, characters: "a", charactersIgnoringModifiers: "a", modifierFlags: 0, timestamp: 3)
        let repeats = r.events.compactMap { e -> Bool? in if case .keyDown(let k) = e { return k.isRepeat } else { return nil } }
        #expect(repeats == [false, true, false])
    }

    @MainActor @Test func aModifierKeyIsModifiersChanged() throws {
        let (view, r) = try host()
        view.handleKeyDown(hidUsage: 227, characters: "", charactersIgnoringModifiers: "", modifierFlags: 0, timestamp: 1)
        view.handleKeyDown(hidUsage: 225, characters: "", charactersIgnoringModifiers: "", modifierFlags: 0, timestamp: 2)
        view.handleKeyUp(hidUsage: 227, characters: "", charactersIgnoringModifiers: "", modifierFlags: 0, timestamp: 3)
        let held = r.events.compactMap { e -> Modifiers? in if case .modifiersChanged(let m) = e { return m } else { return nil } }
        #expect(held == [.command, [.command, .shift], .shift])
    }

    @MainActor @Test func theIBeamMapsToUIKitsBeamAndTheRestToTheSystemPointer() {
        #expect(UIKitPointerStyleMapping.style(for: .iBeam) != nil)
        #expect(UIKitPointerStyleMapping.style(for: .verticalIBeam) != nil)
        #expect(UIKitPointerStyleMapping.style(for: .arrow) == nil)
        #expect(UIKitPointerStyleMapping.style(for: .pointingHand) == nil)
    }

    @MainActor @Test func theHostViewTakesKeysAndInstallsTheTrackpadRecognizers() throws {
        let (view, _) = try host()
        #expect(view.canBecomeFirstResponder)
        #expect(view.scrollRecognizer?.allowedScrollTypesMask == .all)
        #expect(view.scrollRecognizer?.allowedTouchTypes.isEmpty == true)
        #expect(view.pinchRecognizer?.allowedTouchTypes == [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)])
        #expect(view.hoverRecognizer != nil)
        view.setPointerStyle(.iBeam)
        #expect(view.currentPointerStyle == .iBeam)
    }
}
#endif
