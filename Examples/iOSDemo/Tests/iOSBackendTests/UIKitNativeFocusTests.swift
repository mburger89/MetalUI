#if os(iOS)
import Testing
import Observation
import UIKit
import MetalUI
import MetalUICore
import MetalUIPlatform
@testable import MetalUIUIKit

// Stage 5 lane L6 (`UR-H`, `NV-H` on UIKit): first responder, `@FocusState` and hardware keys of a hosted view, over a real
// `UIKitWindow`, a real `UITextField` and a real MetalUI `Window`. The AppKit twin is `AppKitNativeViewHostingTests`' focus half.

@MainActor private final class FieldBox {
    var field: UITextField?
    var plain: UIView?
}

/// A hosted container holding a `UITextField`; a key view as far as MetalUI is concerned.
private struct FieldRep: PlatformViewRepresentable {
    let box: FieldBox
    func platformMakeCoordinator() -> Int { 0 }
    func platformMake(context: NativeViewContext<Int>) -> UIView {
        let container = UIView()
        let field = UITextField()
        field.text = "hello"
        container.addSubview(field)
        field.frame = CGRect(x: 0, y: 0, width: 120, height: 30)
        box.field = field
        return container
    }
    func platformUpdate(_ view: UIView, context: NativeViewContext<Int>) {}
    func platformSizeThatFits(_ proposal: ProposedSize, view: UIView, context: NativeViewContext<Int>) -> SizeD? {
        SizeD(width: 120, height: 30)
    }
    func platformAcceptsKeyFocus(_ view: UIView) -> Bool { view.subviews.contains { $0.canBecomeFirstResponder } }
}

/// A hosted plain `UIView`: nothing in it can be first responder.
private struct PlainRep: PlatformViewRepresentable {
    func platformMakeCoordinator() -> Int { 0 }
    func platformMake(context: NativeViewContext<Int>) -> UIView { UIView() }
    func platformUpdate(_ view: UIView, context: NativeViewContext<Int>) {}
    func platformSizeThatFits(_ proposal: ProposedSize, view: UIView, context: NativeViewContext<Int>) -> SizeD? {
        SizeD(width: 120, height: 30)
    }
}

private enum Field: Hashable { case hosted }

@Observable @MainActor private final class FocusModel {
    var seen: Field?
    var write: ((Field?) -> Void)?
    var hits: [String] = []
}

private struct FocusHost: Component {
    let box: FieldBox
    let model: FocusModel
    var plain = false
    @FocusState var focus: Field?
    var content: some ElementGroup {
        VStack(spacing: 4) {
            Text(note()).frame(width: Pixels(60), height: Pixels(14))
            if plain {
                PlainRep().focused($focus, equals: .hosted)
            } else {
                FieldRep(box: box).focused($focus, equals: .hosted)
            }
            Button("last") {}.frame(width: Pixels(60), height: Pixels(20))
            Button("a") { model.hits.append("a") }.keyboardShortcut("a", modifiers: .command).frame(width: Pixels(60), height: Pixels(20))
            Button("k") { model.hits.append("k") }.keyboardShortcut("k", modifiers: .command).frame(width: Pixels(60), height: Pixels(20))
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "qz")) { press in
            model.hits.append(press.characters)
            return press.characters == "q" ? .handled : .ignored
        }
    }
    func note() -> String {
        model.seen = focus
        model.write = { self.focus = $0 }
        return "focus"
    }
}

@MainActor private struct Rig {
    let rig: UIKitTestSupport.AppRig
    let box = FieldBox()
    let model = FocusModel()
    init(plain: Bool = false) throws {
        let box = self.box, model = self.model
        rig = try hostedRig { FocusHost(box: box, model: model, plain: plain) }
        rig.uikit.hostView.window?.makeKeyAndVisible()
        redraw(rig, 2)
    }
    var uikit: UIKitWindow { rig.uikit }
    func draw(_ n: Int = 2) { redraw(rig, n) }
}

/// What UIKit sends for a hardware key: a `UIPressesEvent` (UIKit's `UIPhysicalKeyboardEvent`) whose `type` is the private 4.
@MainActor private final class PhysicalKeyboardEvent: UIPressesEvent {
    let held: Set<UIPress>
    init(_ presses: Set<UIPress>) { held = presses; super.init() }
    override var type: UIEvent.EventType { UIEvent.EventType(rawValue: 4) ?? .touches }
    override var allPresses: Set<UIPress> { held }
}

@Suite(.serialized) @MainActor struct UIKitNativeFocusTests {
    /// **A hardware key is found in the event UIKit sends** (flow `testCommandKFiresTheShortcutWhileTheHostedFieldIsFocused`, measured:
    /// `sendEvent` gets a `UIPhysicalKeyboardEvent` of `type` 4, never `.presses`, so the window's press path never ran and ⌘K reached
    /// no Button). Mutation: `presses(in:)` back to `event.type == .presses`.
    @Test func aHardwareKeyEventIsRecognisedByItsClassNotItsType() {
        let press = UIPress()
        let event = PhysicalKeyboardEvent([press])
        #expect(event.type != .presses)
        #expect(MetalUIUIWindow.presses(in: event) == [press])
        #expect(MetalUIUIWindow.presses(in: UIEvent()) == nil)
    }

    /// **Becoming first responder focuses the element** (`UR-H` 10.1): the notification asks the window who holds the responder; the
    /// hosted element becomes the window's focus and a `@FocusState` reads it. Mutation: the `textDidBeginEditing` observer dropped.
    @Test func becomingFirstResponderFocusesTheElement() throws {
        let r = try Rig()
        let field = try #require(r.box.field)
        #expect(r.rig.window.focusedElement == nil)
        #expect(field.becomeFirstResponder())
        r.draw()
        #expect(r.rig.window.focusedElement != nil)
        #expect(r.model.seen == .hosted)
        #expect(r.uikit.nativeViews.focusToken != nil)
    }

    /// **A `@FocusState` write makes the field first responder, and back.** Mutation: `focusHostedView` answering `false`.
    @Test func aFocusStateWriteMakesTheFieldFirstResponder() throws {
        let r = try Rig()
        let field = try #require(r.box.field)
        r.model.write?(.hosted)
        r.draw()
        #expect(field.isFirstResponder)
        r.model.write?(nil)
        r.draw()
        #expect(!field.isFirstResponder)
        #expect(r.uikit.hostView.isFirstResponder, "hardware keys come back to MetalUI")
        #expect(r.uikit.nativeViews.focusToken == nil)
    }

    /// **Focusing a MetalUI text field resigns the hosted one and the host does not take the responder in between**, so the keyboard
    /// is never hidden and shown. Mutation: `resignHostedFocus` always making the host first responder.
    @Test func focusingAMetalUIFieldResignsTheHostedOneWithoutHidingTheKeyboard() throws {
        let r = try Rig()
        let field = try #require(r.box.field)
        #expect(field.becomeFirstResponder())
        r.draw()
        r.uikit.setTestClient(UIKitFakeTextClient("a"))
        let textView = try #require(r.uikit.textInputView)
        #expect(textView.isFirstResponder)
        #expect(!field.isFirstResponder)
        // The core still believes the hosted view holds focus (the resign arrives before the report of the notification does).
        r.uikit.nativeViews.focusToken = try #require(r.uikit.nativeViews.clips.keys.first)
        r.uikit.resignHostedFocus()
        #expect(textView.isFirstResponder, "the text input view keeps the responder")
        #expect(!r.uikit.hostView.isFirstResponder)
    }

    /// **A view with no responder is no Tab stop; Tab from the hosted field moves MetalUI's focus on.** Mutation: the hosted view
    /// made focusable regardless (the plain arm), or Tab not reaching the core (the second).
    @Test func aViewWithNoResponderIsNoTabStop() throws {
        let plain = try Rig(plain: true)
        let handled = plain.uikit.hostView.handleKeyDown(hidUsage: 43, characters: "\t", charactersIgnoringModifiers: "\t",
                                                         modifierFlags: 0, timestamp: 1)
        plain.draw()
        #expect(handled)
        #expect(plain.model.seen == nil, "Tab skips a hosted view with nothing to focus")
        #expect(plain.uikit.nativeViews.focusToken == nil)
    }

    @Test func tabFromTheHostedFieldMovesToTheNextElement() throws {
        let r = try Rig()
        let field = try #require(r.box.field)
        #expect(field.becomeFirstResponder())
        r.draw()
        #expect(r.model.seen == .hosted)
        #expect(r.uikit.hostView.handleKeyDown(hidUsage: 43, characters: "\t", charactersIgnoringModifiers: "\t",
                                               modifierFlags: 0, timestamp: 1))
        r.draw()
        #expect(r.model.seen == nil)
        #expect(r.rig.window.focusedElement != nil, "the Button after the view")
        #expect(!field.isFirstResponder)
    }

    /// **Keys the hosted responder left reach the host view and are not handled a second time**: only Tab is the host's while a hosted
    /// view is first responder. Mutation: the guard removed.
    @Test func nonTabKeysFromAHostedResponderAreNotHandledTwice() throws {
        let r = try Rig()
        let host = r.uikit.hostView
        var inputs = 0
        let previous = host.onInput
        host.onInput = { event in inputs += 1; return previous?(event) ?? false }
        #expect(host.takesPress(hidUsage: 4), "with no hosted responder every key is the host's")
        let field = try #require(r.box.field)
        #expect(field.becomeFirstResponder())
        r.draw()
        #expect(host.hostedResponderIsActive())
        #expect(!host.takesPress(hidUsage: 4))
        #expect(host.takesPress(hidUsage: 43), "Tab stays MetalUI's")
        #expect(inputs == 0)
    }

    /// **The keyboard tracker is made by the first hosted view with a responder**, before its keyboard can show; a plain view and a
    /// window with no hosted view make none. Mutation: the call in `attachNativeView` removed.
    @Test func theKeyboardTrackerIsMadeByTheFirstResponderView() throws {
        let plain = try Rig(plain: true)
        #expect(plain.uikit.textInput.tracker == nil)
        let r = try Rig()
        #expect(r.uikit.textInput.tracker != nil)
        let none = try hostedRig { Text("nothing") }
        #expect(none.uikit.textInput.tracker == nil)
        #expect(none.uikit.nativeViews.observers.isEmpty, "a window hosting no view installs no observer")
    }

    /// **`left` and `entered` never loop with the reconcile**: a focus that moved to the field and back reports each change once.
    /// Mutation: the report not comparing against `focusToken`.
    @Test func reportsOnlyFireOnAChange() throws {
        let r = try Rig()
        let field = try #require(r.box.field)
        var events = 0
        let inner = r.uikit.nativeViews.onNativeFocus
        r.uikit.nativeViews.onNativeFocus = { event in events += 1; inner?(event) }
        #expect(field.becomeFirstResponder())
        r.draw(4)
        #expect(events == 1)
        r.uikit.reportFirstResponderForTesting()
        r.uikit.reportFirstResponderForTesting()
        #expect(events == 1)
        r.model.write?(nil)
        r.draw(4)
        #expect(events <= 2)
        #expect(r.uikit.nativeViews.focusToken == nil)
    }

    // MARK: Keys before the view (UK5, UK6)

    private let command = UIKeyModifierFlags.command.rawValue

    /// **A ⌘ shortcut runs before the hosted responder** (probe UK5: ⌘K reached SwiftUI's Button with a field first responder).
    /// Mutation: the offer never made (`nativeKeyToOffer` answering nil).
    @Test func aCommandShortcutRunsBeforeTheHostedResponder() throws {
        let r = try Rig()
        let field = try #require(r.box.field)
        #expect(field.becomeFirstResponder())
        r.draw()
        #expect(r.uikit.offerNativeKey(hidUsage: 14, characters: "k", charactersIgnoringModifiers: "k", modifierFlags: UInt(bitPattern: command)))
        #expect(r.model.hits == ["k"])
    }

    /// **The field's own editing chord stays the field's** (probe UK5: ⌘A selected the field's text and fired no Button): the offer asks
    /// the responder `canPerformAction`. Mutation: the editing-chord test removed.
    @Test func aHostedEditingChordStaysTheFields() throws {
        let r = try Rig()
        let field = try #require(r.box.field)
        #expect(field.becomeFirstResponder())
        r.draw()
        #expect(field.canPerformAction(#selector(UIResponder.selectAll(_:)), withSender: nil))
        #expect(!r.uikit.offerNativeKey(hidUsage: 4, characters: "a", charactersIgnoringModifiers: "a", modifierFlags: UInt(bitPattern: command)))
        #expect(r.model.hits.isEmpty)
    }

    /// **A composing responder gets every key.** Mutation: the marked-text test removed.
    @Test func aComposingResponderGetsEveryKey() throws {
        let r = try Rig()
        let field = try #require(r.box.field)
        #expect(field.becomeFirstResponder())
        field.setMarkedText("x", selectedRange: NSRange(location: 0, length: 1))
        r.draw()
        #expect(!r.uikit.offerNativeKey(hidUsage: 14, characters: "k", charactersIgnoringModifiers: "k", modifierFlags: UInt(bitPattern: command)))
        #expect(!r.uikit.offerNativeKey(hidUsage: 20, characters: "q", charactersIgnoringModifiers: "q", modifierFlags: 0))
        #expect(r.model.hits.isEmpty)
    }

    /// **An ancestor's `onKeyPress` sees the plain keys typed into the field** (probe UK6): `.handled` keeps the character out,
    /// `.ignored` lets it in. Mutation: plain keys not offered.
    @Test func anAncestorsOnKeyPressSeesPlainKeysBeforeTheField() throws {
        let r = try Rig()
        let field = try #require(r.box.field)
        #expect(field.becomeFirstResponder())
        r.draw()
        #expect(r.uikit.offerNativeKey(hidUsage: 20, characters: "q", charactersIgnoringModifiers: "q", modifierFlags: 0), "handled: kept out")
        #expect(!r.uikit.offerNativeKey(hidUsage: 29, characters: "z", charactersIgnoringModifiers: "z", modifierFlags: 0), "ignored: typed")
        #expect(!r.uikit.offerNativeKey(hidUsage: 43, characters: "\t", charactersIgnoringModifiers: "\t", modifierFlags: 0), "Tab is the host's")
        #expect(r.model.hits == ["q", "z"])
    }

    /// **A window with no hosted responder offers nothing** (the hook's fast path).
    @Test func aWindowWithNoHostedResponderTakesTheFastPath() throws {
        let r = try Rig()
        #expect(!r.uikit.hostedResponderIsActive)
        #expect(!r.uikit.offerNativeKey(hidUsage: 14, characters: "k", charactersIgnoringModifiers: "k", modifierFlags: UInt(bitPattern: command)))
        #expect(r.model.hits.isEmpty)
        let none = try hostedRig { Text("nothing") }
        #expect(none.uikit.nativeKeyToOffer(hidUsage: 14, characters: "k", charactersIgnoringModifiers: "k", modifierFlags: 0) == nil)
    }
}
#endif
