#if os(macOS)
import AppKit
import Metal
import QuartzCore
import MetalUICore
import MetalUIPlatform
import MetalUIRender

/// The window's content view (`WB-I`): transparent to accessibility, it holds the host view filling it, with room for a
/// backdrop's effect view below and, once a native view is hosted, the `HostedViewsContainer` above (`NV-G`, record 490).
@MainActor
final class HostContainerView: NSView {
    override func isAccessibilityElement() -> Bool { false }

    /// Set by the first hosted view (`NV-H`): offered every key equivalent **ahead of the window's view walk**, so while a hosted
    /// view is the first responder the window's Button shortcuts, commands and `onKeyPress` see the key before the hosted
    /// responder does (probe R9). `nil` for a window that hosts no view.
    var nativeKeyEquivalent: ((NSEvent) -> Bool)?

    /// The Quick Look preview the window shows, `nil` while none (`SV-BD`): the responder chain answers
    /// `QLPreviewPanelController` for it (`AppKitQuickLook.swift`).
    var quickLookControl: AppKitQuickLook?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let nativeKeyEquivalent, event.type == .keyDown, nativeKeyEquivalent(event) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// Hosts the CAMetalLayer and funnels AppKit events into InputEvent.
@MainActor
final class MetalHostView: NSView {
    var onInput: ((InputEvent) -> Bool)?
    var onGeometryChange: (() -> Void)?
    var onAppearanceChange: (() -> Void)?

    /// The accessibility bridge this view answers clients from
    /// (`AppKitAccessibility.swift`). Strong: the bridge holds this view weakly
    /// (ruling AB-D's ownership table).
    var accessibilityBridge: AppKitAccessibilityBridge?

    private let surface: MetalLayerSurface

    /// The last `mouseDragged` event, which an `NSDraggingSession` must start
    /// from (ruling `DN-K` item 2).
    var lastDragEvent: NSEvent?
    /// What the window last said a drag over it would do (`DE-H`); `operation(accepting:)` answers it.
    var dropOperation: PlatformDropOperation = .copy

    /// The event AppKit is dispatching — `NSApp.currentEvent` in production; a
    /// test scripts it (ruling `MN-AA`: an Edit action tells a menu click from
    /// a declined key equivalent by it).
    var currentEvent: @MainActor () -> NSEvent? = { NSApp.currentEvent }

    /// The last key equivalent offered to the window, by identity (`MN-J` item
    /// 3): AppKit may hand the same declined event to `keyDown(with:)`, and an
    /// Edit action may run with it current (`MN-AA`); neither delivers it again.
    var lastOfferedKeyEquivalent: NSEvent?

    /// Whether a control-press is in flight (`MN-B`, `MN-AC` item 1): it went
    /// out as `.rightMouseDown`, so its up is `.rightMouseUp` and a drag in
    /// between is a secondary drag, `.rightMouseDragged` (`CI-E` item 3).
    var controlClickInFlight = false

    /// The cursor `AppKitWindow.setPointerStyle(_:)` last chose (ruling `CI-H`
    /// item 8); `cursorUpdate(with:)` answers with it.
    var pointerCursor: NSCursor = .arrow

    init(surface: MetalLayerSurface) {
        self.surface = surface
        super.init(frame: .zero)
        // Order matters: assign the layer first. Setting `wantsLayer` first makes
        // AppKit create its own backing layer, and the CAMetalLayer is discarded.
        layer = surface.backingLayer
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        registerForDraggedTypes(AppKitDragAndDrop.registeredTypes)   // DN-L
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }   // top-left origin, matching our geometry

    /// `false`: AppKit never drags the window from the host view on its own
    /// (rulings `AS-F` item 2, `AS-J` item 3). Under a hidden title bar a
    /// press in the band reaches this view (probe `F0`); `Window` decides
    /// whether it drags, through `AppKitWindow.performTitleBarPress`.
    /// Pinned by `appKitTitleBarPressDragsOnlyDuringAMouseDown`.
    override var mouseDownCanMoveWindow: Bool { false }

    /// The primary mouse-down this view is dispatching, kept only for the
    /// duration of its `onInput` call (ruling `AS-J` item 2) — what
    /// `performTitleBarPress` drags with. `nil` otherwise.
    private(set) var currentMouseDown: NSEvent?

    /// The primary mouse-down of the press in progress, kept from its dispatch
    /// until the matching mouse-up, a resign-key, a close, or the next primary
    /// down replaces it (ruling `WD-E`) — what `performWindowDrag` drags with.
    /// A secondary or control-press is never stored. `nil` otherwise.
    private(set) var heldPress: NSEvent?

    /// `true` only for the duration of `mouseDragged`'s `onInput` call: the one
    /// time `performWindowDrag` may act (ruling `WD-E`).
    private(set) var isDispatchingDrag = false

    /// Forgets the held press (the mouse-up, resign key, close, or after the
    /// drag acted: `performDrag(with:)` consumes the mouse-up itself).
    func forgetHeldPress() { heldPress = nil }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        onGeometryChange?()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        onGeometryChange?()
    }

    /// The tracking area `mouseMoved` needs to fire at all — M3's hit-testing
    /// milestone (design spec §3.3) is what finally reads a hover position, so
    /// this is that milestone's half of the wire the `mouseMoved` override
    /// below has carried since M0 with nothing driving it.
    private var trackingArea: NSTrackingArea?

    /// Removes and re-adds `trackingArea` on every geometry change AppKit
    /// reports through this override — resize, the view moving to a new
    /// window, becoming key — rather than installing one once in `init`
    /// against whatever rect existed then.
    ///
    /// **`.inVisibleRect` still needs this override, and that is easy to get
    /// backwards.** The option keeps the *tracked rect* pinned to the view's
    /// current visible rect automatically, without a new `NSTrackingArea`
    /// being constructed on every frame — but `updateTrackingAreas()` is the
    /// hook AppKit already calls after each geometry change is settled, and
    /// the existing area has to be removed first or `addTrackingArea` grows
    /// the view's tracking-area list by one on every call instead of
    /// replacing it.
    ///
    /// Options: `.mouseMoved` is what makes `mouseMoved(with:)` below fire at
    /// all (its own doc comment used to say M3 would add exactly this — see
    /// there for the standing NOTE this closes). `.mouseEnteredAndExited` is
    /// what makes `mouseExited(with:)` below fire — declared for §8.1's future
    /// `mouseExited` hook, which `SV-N` item 7 finally consumes (the pointer
    /// leaving the window, `.pointerExited`). `.activeInKeyWindow` is what keeps a
    /// background window's tracking area from firing hover into a window the
    /// user is not interacting with. `.inVisibleRect` is the mechanism this
    /// whole override exists to pair with. `.cursorUpdate` makes AppKit call
    /// `cursorUpdate(with:)` on entry, so the pointer style `Window` chose
    /// shows there (ruling `CI-H` item 8).
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: .zero, // ignored: `.inVisibleRect` tracks the view's own bounds
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect, .cursorUpdate],
            owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    /// AppKit asks for the cursor when the pointer enters the view and when
    /// cursor rects are re-evaluated — the tracking area's `.cursorUpdate`
    /// option (ruling `CI-H` item 8). Answered with the style `Window` last
    /// chose, never `super` (which would set the arrow). Pinned by
    /// `appKitSetPointerStyleSetsTheCursorAndCursorUpdateKeepsIt` and
    /// `theHostViewsTrackingAreaRequestsCursorUpdates`.
    override func cursorUpdate(with event: NSEvent) {
        if isPointerOverNativeView() { return }   // a hosted view's own cursor stands (`NV-G`)
        pointerCursor.set()
    }

    /// Whether the pointer is over a hosted native view MetalUI does not outrank (`NV-G`): set by `AppKitWindow`, `false`
    /// for a window that hosts none.
    var isPointerOverNativeView: () -> Bool = { false }

    /// Whether the pointer is inside this view now — the window's own reading,
    /// so a style chosen between events shows at once.
    var pointerIsInside: Bool {
        guard let window else { return false }
        return bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    // Spec §7.9. AppKit calls this after `effectiveAppearance` has already
    // changed, so the callback's reader sees the new value — this is not an
    // "about to change" hook.
    //
    // **This method's firing IS tested**, unlike the layer/`wantsLayer` ordering
    // in `init` above, and the distinction is worth keeping straight because an
    // earlier version of this comment lumped the two together. Setting
    // `NSApplication.shared.appearance` changes `effectiveAppearance` for every
    // view under it and this override runs synchronously —
    // `theWindowFollowsTheApplicationsEffectiveAppearance` in
    // `PlatformTests.swift` asserts both directions. What no test can still see
    // is whether the resulting frame lands in a drawable anyone is looking at.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?()
    }

    private func point(_ event: NSEvent) -> Point<Pixels> {
        let p = convert(event.locationInWindow, from: nil)
        return Point(x: Pixels(Float(p.x)), y: Pixels(Float(p.y)))
    }

    private func modifiers(_ event: NSEvent) -> Modifiers {
        var m: Modifiers = []
        if event.modifierFlags.contains(.shift) { m.insert(.shift) }
        if event.modifierFlags.contains(.control) { m.insert(.control) }
        if event.modifierFlags.contains(.option) { m.insert(.option) }
        if event.modifierFlags.contains(.command) { m.insert(.command) }
        return m
    }

    /// `event` as a `MouseEvent` carrying `buttonNumber` — 0 and 1 by
    /// construction for the primary and secondary cases (ruling `CI-E` item 1:
    /// `NSEvent.mouseEvent` reports 0 for a made right-button event), the
    /// event's own for the other buttons.
    private func mouseEvent(_ event: NSEvent, button: Int = 0) -> MouseEvent {
        MouseEvent(position: point(event), modifiers: modifiers(event), clickCount: event.clickCount,
                   buttonNumber: button, timestamp: event.timestamp)
    }

    /// A control-press is a secondary press on AppKit alone (rulings `MN-B`,
    /// `MN-AC` item 1 — SDL keeps it primary for `List`'s toggle): it goes out
    /// as `.rightMouseDown`, its release as `.rightMouseUp`, and a drag between
    /// them as `.rightMouseDragged` (`CI-E` item 3). **Migration**: a
    /// control-click no longer presses a `Button` or runs an `onClick`/tap
    /// here, and a control-drag is a secondary drag.
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            controlClickInFlight = true
            _ = onInput?(.rightMouseDown(mouseEvent(event, button: 1)))
            return
        }
        currentMouseDown = event
        heldPress = event
        defer { currentMouseDown = nil }
        _ = onInput?(.mouseDown(mouseEvent(event)))
    }

    override func mouseUp(with event: NSEvent) {
        if controlClickInFlight {
            controlClickInFlight = false
            _ = onInput?(.rightMouseUp(mouseEvent(event, button: 1)))
            return
        }
        heldPress = nil
        _ = onInput?(.mouseUp(mouseEvent(event)))
    }

    /// The secondary button (`MN-B`): overridden whole, so `NSView`'s default —
    /// popping up `self.menu` and passing the event on — never runs.
    override func rightMouseDown(with event: NSEvent) {
        _ = onInput?(.rightMouseDown(mouseEvent(event, button: 1)))
    }

    override func rightMouseUp(with event: NSEvent) {
        _ = onInput?(.rightMouseUp(mouseEvent(event, button: 1)))
    }

    /// Motion with the secondary button held (ruling `CI-E` items 1 and 3):
    /// overridden whole, no `super`. Pinned by
    /// `appKitOtherButtonsAndRightDragReachOnInput`.
    override func rightMouseDragged(with event: NSEvent) {
        _ = onInput?(.rightMouseDragged(mouseEvent(event, button: 1)))
    }

    /// The middle and every further button (ruling `CI-E` items 1 and 3),
    /// carrying AppKit's `buttonNumber`; overridden whole, no `super`. Pinned
    /// by `appKitOtherButtonsAndRightDragReachOnInput`.
    override func otherMouseDown(with event: NSEvent) {
        _ = onInput?(.otherMouseDown(mouseEvent(event, button: event.buttonNumber)))
    }

    override func otherMouseDragged(with event: NSEvent) {
        _ = onInput?(.otherMouseDragged(mouseEvent(event, button: event.buttonNumber)))
    }

    override func otherMouseUp(with event: NSEvent) {
        _ = onInput?(.otherMouseUp(mouseEvent(event, button: event.buttonNumber)))
    }

    /// AppKit's phase as the seam's (ruling `CI-I` item 1). `NSEvent.Phase`
    /// is an option set; an event carries one phase, `.stationary` (fingers
    /// resting mid-gesture) reading as `.changed`.
    nonisolated static func inputPhase(_ phase: NSEvent.Phase) -> InputPhase {
        if phase.contains(.cancelled) { return .cancelled }
        if phase.contains(.ended) { return .ended }
        if phase.contains(.began) { return .began }
        if phase.contains(.changed) || phase.contains(.stationary) { return .changed }
        if phase.contains(.mayBegin) { return .mayBegin }
        return .none
    }

    /// A trackpad pinch step (ruling `CI-J` item 1): this event's additive
    /// magnification and phase. Pinned by
    /// `appKitMagnifyAndRotateReachOnInputWithDeltasAndPhases`.
    override func magnify(with event: NSEvent) {
        _ = onInput?(.magnify(MagnifyEvent(position: point(event), magnification: Double(event.magnification),
                                           phase: Self.inputPhase(event.phase), modifiers: modifiers(event),
                                           timestamp: event.timestamp)))
    }

    /// A trackpad rotation step (ruling `CI-J` item 1). **Negated once, here**
    /// (`CI-C` item 2, probe `Q1`): AppKit's `rotation` is counterclockwise-
    /// positive, the seam's clockwise-positive on a y-down screen. Pinned by
    /// `appKitMagnifyAndRotateReachOnInputWithDeltasAndPhases`.
    override func rotate(with event: NSEvent) {
        _ = onInput?(.rotate(RotateEvent(position: point(event), rotation: -Double(event.rotation),
                                         phase: Self.inputPhase(event.phase), modifiers: modifiers(event),
                                         timestamp: event.timestamp)))
    }

    // This fires because `updateTrackingAreas()` above installs a tracking
    // area with `.mouseMoved` — M3's hit-testing milestone (design spec
    // §3.3), closing the standing NOTE this comment used to carry: "mouseMoved
    // only fires once a tracking area exists; M0 does not add one, because
    // nothing depends on hover yet; M3 adds it with hit testing." If
    // `mouseMoved` ever appears not to fire again, suspect the tracking area
    // (a removed/never-added one, or a window that lost key status under
    // `.activeInKeyWindow`) before suspecting this method.
    //
    // **Nothing in this repo can drive real AppKit mouse tracking**, so
    // nothing here is asserted by a test — `updateTrackingAreas()`'s own doc
    // comment says the same. A human running the app is what closes this;
    // see Task 11's human-verification list.
    override func mouseMoved(with event: NSEvent) {
        _ = onInput?(.mouseMoved(MouseEvent(position: point(event),
                                            modifiers: modifiers(event))))
    }

    /// The pointer left the view (ruling `SV-N` item 7): the tracking area's
    /// `.mouseEnteredAndExited` option — declared since M3 for exactly this
    /// hook — makes AppKit call it. Pinned by
    /// `appKitMouseExitedDeliversPointerExited` (a real `NSEvent` to this
    /// override; real pointer tracking is human check U8).
    override func mouseExited(with event: NSEvent) {
        _ = onInput?(.pointerExited)
    }

    /// Points one line of a non-precise scroll device moves. AppKit's own
    /// default: a fresh `NSScrollView` reports `verticalLineScroll` and
    /// `horizontalLineScroll` of 10.0. The two tests that pin `scrollDelta`
    /// (in `PlatformTests.swift`) take their expected values from
    /// `NSScrollView` at test time, not from this constant.
    nonisolated static let pointsPerScrollLine: CGFloat = 10

    /// `NSEvent.scrollingDeltaX/Y` in points, whatever device produced them.
    ///
    /// **Those fields change unit with `hasPreciseScrollingDeltas`.** A precise
    /// device (trackpad, Magic Mouse) reports points; a non-precise one (a
    /// conventional wheel mouse) reports LINES. Measured by synthesizing
    /// `CGEvent(scrollWheelEvent2Source:units:.line …)` and converting with
    /// `NSEvent(cgEvent:)`: `hasPreciseScrollingDeltas` is false and
    /// `scrollingDeltaY` is the raw line count, 1.0 for one line. The seam
    /// used to copy that count into `ScrollEvent.delta` as points, so a wheel
    /// mouse moved content about a tenth as far as `NSScrollView` does, and
    /// every trackpad look passed because the precise arm was already right.
    ///
    /// Converted here, at the AppKit boundary, rather than by carrying the flag
    /// on `ScrollEvent`: that type is public and crosses into `MetalUI`.
    /// `event.deltaY` is not the answer either, since it reads 1.0 for a
    /// one-line event and also for a 10-point precise one.
    ///
    /// **What is not measured:** a physical wheel's per-detent line count after
    /// the window server's scroll acceleration. The synthesized event proves
    /// the unit, not what one click of a real wheel produces.
    ///
    /// Pinned by `aNonPreciseScrollDeltaIsScaledFromLinesToPointsAndAPreciseOneIsNot`
    /// (this function) and
    /// `aWheelMouseEventReachesOnInputInPointsAndATrackpadEventIsUnchanged`
    /// (the `scrollWheel(with:)` call site, with real `NSEvent`s).
    nonisolated static func scrollDelta(x: CGFloat, y: CGFloat, precise: Bool) -> Point<Pixels> {
        let scale: CGFloat = precise ? 1 : pointsPerScrollLine
        return Point(x: Pixels(Float(x * scale)), y: Pixels(Float(y * scale)))
    }

    /// The gesture phase from `NSEvent.phase`, the momentum phase from
    /// `NSEvent.momentumPhase`, `isPrecise` from `hasPreciseScrollingDeltas`
    /// (ruling `CI-I` item 6). Pinned by
    /// `appKitScrollWheelCarriesPhaseMomentumAndPrecision`.
    override func scrollWheel(with event: NSEvent) {
        _ = onInput?(.scrollWheel(ScrollEvent(
            position: point(event),
            delta: Self.scrollDelta(x: event.scrollingDeltaX, y: event.scrollingDeltaY,
                                    precise: event.hasPreciseScrollingDeltas),
            modifiers: modifiers(event),
            phase: Self.inputPhase(event.phase),
            momentumPhase: Self.inputPhase(event.momentumPhase),
            isPrecise: event.hasPreciseScrollingDeltas,
            timestamp: event.timestamp)))
    }

    override func mouseDragged(with event: NSEvent) {
        if controlClickInFlight {   // a control-press's drag is a secondary drag (CI-E item 3)
            _ = onInput?(.rightMouseDragged(MouseEvent(position: point(event), modifiers: modifiers(event),
                                                       buttonNumber: 1, timestamp: event.timestamp)))
            return
        }
        lastDragEvent = event   // an NSDraggingSession starts from it (DN-K item 2)
        isDispatchingDrag = true
        defer { isDispatchingDrag = false }
        _ = onInput?(.mouseDragged(MouseEvent(position: point(event),
                                              modifiers: modifiers(event), timestamp: event.timestamp)))
    }

    /// The virtual key codes of the numeric keypad's digits, operators, `=`, Clear and Enter (`TRM-BC`).
    private static let keypadKeyCodes: Set<UInt16> = [65, 67, 69, 71, 75, 76, 78, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92]

    func keyEvent(_ event: NSEvent) -> KeyEvent {
        var key = KeyEvent(charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
                           characters: event.characters ?? "",
                           modifiers: modifiers(event),
                           isRepeat: event.isARepeat,
                           timestamp: event.timestamp)
        // The layout's unshifted key (`KF-AL`), so a "/" + Shift shortcut matches ⇧/ whose
        // `charactersIgnoringModifiers` is "?". Only read when Shift is held: nothing else needs it.
        if key.modifiers.contains(.shift) { key.unshiftedKey = UnshiftedKey.character(forKeyCode: event.keyCode) }
        key.isKeypad = Self.keypadKeyCodes.contains(event.keyCode)   // `TRM-BC`
        return key
    }

    // MARK: Text input (ruling TI-A)

    /// What the focus chain can do with the clipboard (`CB-E`, `CB-G`): the Edit
    /// menu's Cut, Copy and Paste enable on these as well as on a caret.
    var clipboardCommands: ClipboardCommands = []

    /// The caret `setTextInputArea` last gave, in view points; nil while no
    /// text field is focused, and then every key is a plain `keyDown`.
    var textInputCaret: Bounds<Pixels>? {
        didSet {
            if textInputCaret == nil && oldValue != nil && !markedText.isEmpty {
                markedText = ""
                inputContext?.discardMarkedText()
            }
        }
    }

    /// Whether the focused field is a `SecureField` (`SCF-B`, `PlatformWindow.setSecureTextInput`): the input context is
    /// bypassed, so there is no marked text, and the Edit menu's Cut and Copy are disabled.
    var secureInput = false {
        didSet {
            if secureInput, !markedText.isEmpty {
                markedText = ""
                inputContext?.discardMarkedText()
            }
        }
    }

    /// Whether both Option keys act as meta (`TRM-X`, `PlatformWindow.setRawOptionKeys`): an Option combination
    /// then skips the input context, so dead keys and the character palette never see it.
    var rawOptionKeys = false

    /// Whether the numeric keypad's keys are keys, never text (`TRM-BM`, `PlatformWindow.setRawKeypadKeys`): a keypad
    /// key (no ⌘) skips the input context, so it arrives as a `keyDown` with `isKeypad`, unless marked text composes.
    var rawKeypadKeys = false

    /// The input method's current marked text, for `hasMarkedText`.
    private(set) var markedText = ""

    /// The key event the input context is handling, so `doCommand(by:)` can
    /// re-deliver it as the `keyDown` it was.
    private var keyInFlight: NSEvent?

    /// While text input is active a non-command key goes through the input
    /// context first: it answers with `insertText`, `setMarkedText` or
    /// `doCommand(by:)`. A command key, or any key with text input off, is a
    /// plain `keyDown`, so shortcuts behave as before.
    override func keyDown(with event: NSEvent) {
        // A key equivalent the window already declined (`MN-J` item 3): AppKit
        // hands the same event here after the main menu passed on it.
        if event === lastOfferedKeyEquivalent { return }
        // A secure field takes no input method (`SCF-B`): the key's characters are its text, a function or control key
        // is a plain key, as in `NSSecureTextField` with an input method refused.
        if secureInput, textInputCaret != nil, !event.modifierFlags.contains(.command) {
            if let typed = Self.secureTypedText(event) {
                _ = onInput?(.textInput(typed))
            } else {
                _ = onInput?(.keyDown(keyEvent(event)))
            }
            return
        }
        if textInputCaret != nil, !event.modifierFlags.contains(.command),
           !(rawOptionKeys && event.modifierFlags.contains(.option) && markedText.isEmpty),
           !(rawKeypadKeys && Self.keypadKeyCodes.contains(event.keyCode) && markedText.isEmpty) {
            keyInFlight = event
            defer { keyInFlight = nil }
            if inputContext?.handleEvent(event) == true { return }
        }
        _ = onInput?(.keyDown(keyEvent(event)))
    }

    /// A ⌘-key reaches the window **before the main menu** (ruling `MN-J` item
    /// 3): while this view is first responder, AppKit's key-equivalent pass
    /// offers the event here first and the answer is the window's claim — so a
    /// `Button`'s, a field's or a command's ⌘-key wins over the menu, and the
    /// menu sees only what the window declined (Quit, Hide, Minimize…). A ⌃-key
    /// is offered the same way (`MN-AI`), so a ⌃K command cannot take ⌃K from a
    /// `Button` or a field's editing keys — except while marked text is
    /// composing, when it belongs to the input method. The event is remembered
    /// by identity and never offered twice; `keyDown(with:)` and the Edit
    /// actions (`MN-AA`) skip it.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        let offered = flags.contains(.command) || (flags.contains(.control) && !hasMarkedText())
        guard event.type == .keyDown, offered, window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        if event === lastOfferedKeyEquivalent { return false }
        lastOfferedKeyEquivalent = event
        return onInput?(.keyDown(keyEvent(event))) ?? false
    }

    /// The text a key types into a secure field: its characters when they are all printable (no control character, no
    /// private-use function-key code), else `nil`, and the key goes as a `keyDown`.
    nonisolated static func secureTypedText(_ event: NSEvent) -> String? {
        let flags = event.modifierFlags
        guard !flags.contains(.control), let characters = event.characters, !characters.isEmpty else { return nil }
        return isPrintable(characters) ? characters : nil
    }

    /// Whether every scalar of `text` is printable: not a control character and not in the private-use area AppKit
    /// maps its function keys to.
    nonisolated static func isPrintable(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { scalar in
            scalar.value >= 0x20 && scalar.value != 0x7f && !(0xF700...0xF8FF).contains(scalar.value)
        }
    }

    override func keyUp(with event: NSEvent) {
        _ = onInput?(.keyUp(KeyEvent(
            charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
            characters: event.characters ?? "",
            modifiers: modifiers(event),
            timestamp: event.timestamp)))
    }

    override func flagsChanged(with event: NSEvent) {
        _ = onInput?(.modifiersChanged(modifiers(event)))
    }
}

/// The host view is AppKit's text-input client (ruling TI-A): the input
/// context hands it committed text, marked text and editing commands, and
/// asks where the caret is for its candidate window. MetalUI's field owns the
/// text, so the ranges answered here describe only the marked text.
extension MetalHostView: @preconcurrency NSTextInputClient {
    private static func plain(_ string: Any) -> String {
        (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
    }

    func insertText(_ string: Any, replacementRange: NSRange) {
        markedText = ""
        _ = onInput?(.textInput(Self.plain(string)))
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if secureInput { return }   // `SCF-B`: no marked text in a secure field
        let text = Self.plain(string)
        markedText = text
        _ = onInput?(.textComposition(TextComposition(
            text: text, selection: Self.characterRange(selectedRange, in: text))))
    }

    func unmarkText() {
        guard !markedText.isEmpty else { return }
        let text = markedText
        markedText = ""
        _ = onInput?(.textInput(text))
    }

    /// `doCommand(by:)` is the input context declining a key — an arrow,
    /// delete, return, escape — so it reaches MetalUI as the key it was.
    override func doCommand(by selector: Selector) {
        if let keyInFlight { _ = onInput?(.keyDown(keyEvent(keyInFlight))) }
    }

    func selectedRange() -> NSRange { NSRange(location: 0, length: 0) }

    func markedRange() -> NSRange {
        markedText.isEmpty ? NSRange(location: NSNotFound, length: 0)
            : NSRange(location: 0, length: (markedText as NSString).length)
    }

    func hasMarkedText() -> Bool { !markedText.isEmpty }

    func attributedSubstring(forProposedRange range: NSRange,
                             actualRange: NSRangePointer?) -> NSAttributedString? { nil }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }

    /// The caret rectangle in screen coordinates, where the candidate window
    /// goes.
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let caret = textInputCaret, let window else { return .zero }
        let local = NSRect(x: CGFloat(caret.origin.x.value), y: CGFloat(caret.origin.y.value),
                           width: CGFloat(caret.size.width.value), height: CGFloat(caret.size.height.value))
        return window.convertToScreen(convert(local, to: nil))
    }

    func characterIndex(for point: NSPoint) -> Int { NSNotFound }

    /// An `NSRange` of UTF-16 units in `text` as Character offsets, clamped.
    nonisolated static func characterRange(_ range: NSRange, in text: String) -> Range<Int> {
        // The Characters that end at or before `unit` — rounding down inside
        // a grapheme.
        func characters(upTo unit: Int) -> Int {
            var units = 0, characters = 0
            for character in text {
                units += character.utf16.count
                if units > unit { break }
                characters += 1
            }
            return characters
        }
        guard range.location != NSNotFound else { return text.count..<text.count }
        let lower = characters(upTo: range.location)
        let upper = max(lower, characters(upTo: range.location + range.length))
        return lower..<upper
    }
}

@MainActor
final class AppKitWindow: NSObject, PlatformWindow, NSWindowDelegate {
    /// Internal, not private, so `AppKitPresentations.swift` can attach sheets
    /// to it (rulings `SV-F`, `SV-J`, `SV-M`).
    let window: NSWindow
    /// Internal, not private, so platform and end-to-end tests can ask it what
    /// an accessibility client would.
    let hostView: MetalHostView
    private let metalSurface: MetalLayerSurface
    private var displayLink: CADisplayLink?
    private var tick: ((Double) -> Void)?

    var onInput: ((InputEvent) -> Bool)?
    var onResize: ((Size<Pixels>, Float) -> Void)?

    // MARK: Native views (`NV-E`..`NV-G`, record 490; the conformance is in `AppKitNativeViews.swift`)

    /// The container of the hosted views' wrappers: `nil` until the first view is attached, so a window that hosts none has
    /// no view, layer or hit-test hook for it.
    var hostedViews: HostedViewsContainer?
    /// The overlay layer above the hosted views (`NV-D`): `nil` until the first frame that needs a split, and again after the
    /// renderer's idle release.
    var overlayView: OverlayMetalView?
    var overlaySurface: MetalLayerSurface?
    var nativeHitTest: (@MainActor (Point<Pixels>) -> NativeViewToken?)?
    var onNativeFocus: (@MainActor (NativeFocusEvent) -> Void)?
    var onNativeKeyEquivalent: (@MainActor (KeyEvent) -> Bool)?
    /// Observes `NSWindow.firstResponder` (`NV-H`): made by the first attached view, `nil` before, so a window that hosts none
    /// observes nothing. `hostedFocusToken` is the hosted view that contains the first responder, as last reported.
    var firstResponderObservation: NSKeyValueObservation?
    var hostedFocusToken: NativeViewToken?
    var firstResponderRecheckScheduled = false
    /// The last key equivalent offered to the window's shortcut stage, by identity: AppKit may offer one event twice.
    var lastNativeOffered: NSEvent?
    var onNativeIntrinsicSizeChange: (@MainActor () -> Void)?
    /// The pointer's window location (AppKit's bottom-left origin) for the cursor decision; `nil` reads the window's own.
    /// A test sets it: nothing can move the real pointer.
    var pointerLocationOverride: (@MainActor () -> NSPoint)?

    var onAppearanceChange: ((Appearance) -> Void)?
    var onClose: (() -> Void)?

    // MARK: App shell (rulings `AS-B`, `AS-D`, `AS-E`, `AS-J`)

    /// Asked by `windowShouldClose(_:)` — the close button's and ⌘W's
    /// (`performClose:`) path, never ``close()``'s (ruling `AS-B` item 6).
    var onCloseRequest: (() -> Bool)?

    /// AppKit's question before a user's close: ``onCloseRequest``'s answer,
    /// `true` with none. Pinned by `appKitWindowShouldCloseAsksOnCloseRequest`.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        onCloseRequest?() ?? true
    }

    /// `NSWindow.close()`: no `windowShouldClose(_:)`, and `windowWillClose`
    /// fires ``onClose`` once (AppKit sends it only for a window still open).
    /// Pinned by `appKitCloseClosesWithoutAskingAndFiresOnCloseOnce`.
    func close() {
        window.close()
    }

    /// `NSWindow.isDocumentEdited` — the dot in the close button (ruling
    /// `AS-D` item 5). Pinned by
    /// `appKitDocumentEditedAndRepresentedPathReachTheNSWindow`.
    func setDocumentEdited(_ edited: Bool) {
        window.isDocumentEdited = edited
    }

    /// `NSWindow.representedURL` as a file URL, `nil` clearing it (ruling
    /// `AS-D` item 5); the title is untouched (probe `N3`).
    func setRepresentedFilePath(_ path: String?) {
        window.representedURL = path.map { URL(fileURLWithPath: $0) }
    }

    /// `NSWindow.subtitle` (ruling `AE-D`, probe `N8`).
    func setSubtitle(_ subtitle: String) {
        window.subtitle = subtitle
    }

    /// Adds or removes `.closable` (ruling `AE-D`, probe `D0`): the close button is disabled and
    /// `performClose(_:)` closes nothing while it is absent. `close()` is untouched.
    func setDismissEnabled(_ enabled: Bool) {
        if enabled { window.styleMask.insert(.closable) } else { window.styleMask.remove(.closable) }
    }

    // MARK: Window backdrop (`WB-A`, `WB-B`)

    /// The behind-window effect view while a material backdrop is set, a sibling under the content view in
    /// the window's frame view (`WB-A`): the content view is untouched, so the host view, its first-responder
    /// state and its layer are as without a backdrop.
    private(set) var backdropEffectView: NSVisualEffectView?
    /// The window's own background, taken when the first backdrop applies and put back by `.none` (`WB-A`).
    private var savedBackground: (color: NSColor, isOpaque: Bool)?

    /// `NSVisualEffectView.Material` for each level (`WB-B`; unmeasured against SwiftUI, human check WB1),
    /// ordered by how much of the desktop the system material shows.
    static func effectMaterial(for level: WindowBackdropMaterial) -> NSVisualEffectView.Material {
        switch level {
        case .ultraThin: .underWindowBackground
        case .thin: .sidebar
        case .regular: .popover
        case .thick: .sheet
        case .ultraThick: .windowBackground
        case .bar: .titlebar
        }
    }

    func setWindowBackdrop(_ backdrop: WindowBackdrop) -> Bool {
        if backdrop == .none {
            backdropEffectView?.removeFromSuperview()
            backdropEffectView = nil
            if let saved = savedBackground {
                window.backgroundColor = saved.color
                window.isOpaque = saved.isOpaque
                savedBackground = nil
                window.invalidateShadow()
            }
            return true
        }
        if savedBackground == nil { savedBackground = (window.backgroundColor, window.isOpaque) }
        switch backdrop {
        case .none:
            break
        case .color(let red, let green, let blue, let alpha):
            backdropEffectView?.removeFromSuperview()
            backdropEffectView = nil
            window.backgroundColor = NSColor(srgbRed: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue),
                                             alpha: CGFloat(alpha))
            window.isOpaque = alpha >= 1
        case .material(let level):
            let view: NSVisualEffectView
            if let existing = backdropEffectView {
                view = existing
            } else {
                view = NSVisualEffectView()
                view.blendingMode = .behindWindow
                view.state = .followsWindowActiveState
                view.autoresizingMask = [.width, .height]
                if let container = hostView.superview {
                    view.frame = container.bounds
                    container.addSubview(view, positioned: .below, relativeTo: hostView)
                }
                backdropEffectView = view
            }
            view.material = Self.effectMaterial(for: level)
            window.backgroundColor = .clear
            window.isOpaque = false
        }
        window.invalidateShadow()
        return true
    }

    /// The style last applied, so the insets and the band observation know it.
    private var titleBarStyle: PlatformTitleBarStyle = .standard

    /// Observes `contentLayoutRect` while the title bar is hidden (ruling
    /// `AS-E` item 5): a band change with no size change — a toolbar arriving
    /// — reaches `onResize`.
    private var contentLayoutObservation: NSKeyValueObservation?

    /// The pair `setTitleBarMetrics` last stored (`AS-R`) and the hook that keeps it placed; the hook
    /// exists only under the hidden style with at least one field set.
    private(set) var titleBarMetrics: (height: Float?, controlsLeading: Float?) = (nil, nil)
    private(set) var titleBarPlacement: TitleBarPlacement?

    /// Stores the pair and, under the hidden style, installs, updates or removes the placement (ruling
    /// `AS-R`); answers `true`. Re-reports the geometry, the insets having moved without the layout rect.
    func setTitleBarMetrics(height: Float?, controlsLeading: Float?) -> Bool {
        titleBarMetrics = (height, controlsLeading)
        reconcileTitleBarPlacement()
        return true
    }

    private func reconcileTitleBarPlacement() {
        let wanted = titleBarStyle == .hidden && (titleBarMetrics.height != nil || titleBarMetrics.controlsLeading != nil)
        let height = titleBarMetrics.height.map { CGFloat($0) }
        let leading = titleBarMetrics.controlsLeading.map { CGFloat($0) }
        let had = titleBarPlacement != nil
        if wanted {
            if let placement = titleBarPlacement { placement.update(height: height, leading: leading) }
            else {
                titleBarPlacement = TitleBarPlacement(window: window, height: height, leading: leading)
                // A reset the deferred placement undoes changes the insets after they were read (`AS-R` item 6).
                titleBarPlacement?.onReplaced = { [weak self] in self?.syncSurfaceGeometry() }
            }
        } else {
            titleBarPlacement?.remove()
            titleBarPlacement = nil
        }
        if wanted || had { syncSurfaceGeometry() }
    }

    /// SwiftUI's flags for `.windowStyle(.hiddenTitleBar)` (probe `H0`):
    /// `.fullSizeContentView`, a transparent title bar, a hidden title —
    /// `.standard` restores all three — and answers `true` (ruling `AS-E`
    /// item 2). **The frame is kept** (`AS-O` item 1): AppKit alone keeps the
    /// content view's size and moves the frame (measured: a 400 × 200 content
    /// window's frame went from 232 to 200 high on inserting the flag), so the
    /// frame is restored and the content grows under the bar, reported through
    /// `onResize` by the host view's resize. Pinned by
    /// `appKitHiddenTitleBarSetsSwiftUIsFlagsAndReportsTheBand`.
    func setTitleBarStyle(_ style: PlatformTitleBarStyle) -> Bool {
        // Already showing it — built in at open (ruling `AS-T`).
        if style == titleBarStyle { return true }
        let frame = window.frame
        titleBarStyle = style
        titleBarStyleMaskChanges += 1
        switch style {
        case .hidden:
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            enterHiddenTitleBarObservation()
        case .standard:
            contentLayoutObservation = nil
            window.styleMask.remove(.fullSizeContentView)
            window.titlebarAppearsTransparent = false
            window.titleVisibility = .visible
        }
        if window.frame != frame { window.setFrame(frame, display: true) }
        reconcileTitleBarPlacement()
        return true
    }

    /// How many times `setTitleBarStyle` changed the window's style mask after init (`AS-T`; tests).
    private(set) var titleBarStyleMaskChanges = 0

    private func enterHiddenTitleBarObservation() {
        titleBarStyle = .hidden
        contentLayoutObservation = window.observe(\.contentLayoutRect, options: []) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.syncSurfaceGeometry() }
        }
    }

    /// Under the hidden style: `top` the band's height (`frame −
    /// contentLayoutRect`), `left` the zoom button's right edge in window
    /// coordinates; both zero when the band has no height (full screen), and
    /// all zero under the standard style (ruling `AS-E` item 4).
    var titleBarInsets: Edges<Pixels> {
        let zero = Edges(all: Pixels(0))
        guard titleBarStyle == .hidden else { return zero }
        let band = window.frame.height - window.contentLayoutRect.height
        guard band > 0 else { return zero }
        let left = window.standardWindowButton(.zoomButton).map { $0.convert($0.bounds, to: nil).maxX } ?? 0
        // The app's band when it chose one (`AS-R`): the container is resized by hand, so `contentLayoutRect`
        // keeps the system value.
        let top = titleBarPlacement != nil ? titleBarMetrics.height ?? Float(band) : Float(band)
        return Edges(top: Pixels(top), right: Pixels(0), bottom: Pixels(0), left: Pixels(Float(left)))
    }

    /// Drags the window with the mouse-down being dispatched —
    /// `NSWindow.performDrag(with:)` in production; a test injects a recorder
    /// (ruling `AS-J` item 2).
    lazy var performTitleBarDrag: @MainActor (NSEvent) -> Void = { [weak self] event in
        self?.window.performDrag(with: event)
    }

    /// The system's title-bar double-click action (ruling `AS-J` item 2):
    /// `AppleActionOnDoubleClick` — `"Minimize"` minimises, `"None"` does
    /// nothing, anything else (`"Maximize"`, unset) zooms. Injectable.
    lazy var performTitleBarDoubleClick: @MainActor () -> Void = { [weak self] in
        guard let window = self?.window else { return }
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize": window.miniaturize(nil)
        case "None": break
        default: window.performZoom(nil)
        }
    }

    /// Acts only while the host view is dispatching a primary mouse-down
    /// (ruling `AS-J` item 2): 1 drags with that event, 2 runs the double-click
    /// action, anything else — or no mouse-down — answers `false`. Pinned by
    /// `appKitTitleBarPressDragsOnlyDuringAMouseDown`.
    func performTitleBarPress(clickCount: Int) -> Bool {
        guard let event = hostView.currentMouseDown else { return false }
        switch clickCount {
        case 1: performTitleBarDrag(event)
        case 2: performTitleBarDoubleClick()
        default: return false
        }
        return true
    }

    /// Drags the window with the held press's mouse-down —
    /// `NSWindow.performDrag(with:)` in production; a test injects a recorder
    /// (ruling `WD-E`, the injection style of `performTitleBarDrag`).
    lazy var windowDragPerformer: @MainActor (NSEvent) -> Void = { [weak self] event in
        self?.window.performDrag(with: event)
    }

    /// Ruling `WD-E`: acts only while the host view is dispatching a
    /// mouse-dragged and holds the press's mouse-down; drags with that event
    /// and answers `true`, then forgets the press (`performDrag` consumes the
    /// mouse-up). Else `false`, running nothing.
    func performWindowDrag() -> Bool {
        guard hostView.isDispatchingDrag, let event = hostView.heldPress else { return false }
        hostView.forgetHeldPress()
        windowDragPerformer(event)
        return true
    }

    // MARK: Window chrome (rulings `CW-F`, `CW-C`)

    /// Records nothing and answers `false` (ruling `CW-F`): AppKit moves the window from
    /// `performDrag(with:)` (`AS-J`, `WD-E`) and keeps the system frame, so it needs no region list —
    /// `Window` asks once and never computes regions for it.
    func setWindowDragRegions(_ regions: [Bounds<Pixels>]) -> Bool { false }

    /// `miniaturize(_:)` or `zoom(_:)`; always `true` (the window is a real `NSWindow`).
    func performWindowAction(_ action: PlatformWindowAction) -> Bool {
        switch action {
        case .minimize: window.miniaturize(nil)
        case .toggleZoom: window.zoom(nil)
        }
        return true
    }

    /// The traffic lights stay under the hidden style (`AS-E`): AppKit has native window buttons.
    var hasNativeWindowControls: Bool { true }

    /// `NSWindow.isZoomed`.
    var isZoomed: Bool { window.isZoomed }

    // MARK: Control active state (ruling EV-AB, amended by EV-AF)

    /// `isKeyWindow` → `.key`; else the application active → `.active`; else
    /// `.inactive`. MetalUI's choice: SwiftUI's mapping is measured only for
    /// the last row (probe `swiftui-environment-control-state.swift` C0).
    nonisolated static func controlActiveState(isKeyWindow: Bool,
                                               isApplicationActive: Bool) -> ControlActiveState {
        if isKeyWindow { return .key }
        return isApplicationActive ? .active : .inactive
    }

    /// The two facts the state is read from — live reads of `isKeyWindow` and
    /// `NSApp.isActive` in production. Internal so a test can script them: a
    /// locked or headless session cannot make a window key.
    var keyStatus: @MainActor () -> (isKeyWindow: Bool, isApplicationActive: Bool)

    /// A live read, never a cache.
    var controlActiveState: ControlActiveState {
        let status = keyStatus()
        return Self.controlActiveState(isKeyWindow: status.isKeyWindow,
                                       isApplicationActive: status.isApplicationActive)
    }

    /// Fired with the new value when a re-read differs from the last one.
    var onControlActiveStateChange: ((ControlActiveState) -> Void)?

    /// The value the last re-read saw, updated **whether or not a callback is
    /// set**: `makeKeyAndOrderFront` can post `didBecomeKey` before `Window`
    /// assigns the callback, and `Window.init` reads the live getter anyway.
    private var lastControlActiveState: ControlActiveState = .inactive

    /// Where the key and activation notifications are observed — `.default`
    /// in production; a test assigns a private center so it may post the
    /// application notifications without reaching AppKit's own observers.
    /// Observed explicitly, selector-based, not through `NSWindowDelegate`,
    /// so the path a test drives by posting is the one production runs.
    var notificationCenter: NotificationCenter = .default {
        didSet {
            oldValue.removeObserver(self)
            observeControlActiveState()
        }
    }

    private func observeControlActiveState() {
        let center = notificationCenter
        let selector = #selector(controlActiveStateNotification(_:))
        center.addObserver(self, selector: selector, name: NSWindow.didBecomeKeyNotification, object: window)
        center.addObserver(self, selector: selector, name: NSWindow.didResignKeyNotification, object: window)
        center.addObserver(self, selector: selector, name: NSApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: selector, name: NSApplication.didResignActiveNotification, object: nil)
        observeAccessibilityDisplaySettingsNotifications()
    }

    @objc private func controlActiveStateNotification(_ notification: Notification) {
        // The activation backstop (`AD-G`): a setting changed while the app was in the background
        // is read when it comes back, whichever notification was missed.
        if notification.name == NSApplication.didBecomeActiveNotification { refreshAccessibilityDisplaySettings() }
        if notification.name == NSWindow.didResignKeyNotification { hostView.forgetHeldPress() }
        if notification.name == NSWindow.didBecomeKeyNotification { pollClipboardChange() }
        refreshControlActiveState()
    }

    /// Re-reads the state and reports it if it changed.
    func refreshControlActiveState() {
        let state = controlActiveState
        guard state != lastControlActiveState else { return }
        lastControlActiveState = state
        onControlActiveStateChange?(state)
        // A window that becomes key learns the modifiers held now (`IF-I`): a
        // key pressed while another window was key sent this one no
        // `flagsChanged`.
        if state == .key { _ = onInput?(.modifiersChanged(Self.modifiers(currentModifierFlags()))) }
    }

    /// The modifier keys held now: `NSEvent.modifierFlags` in production, a
    /// test's stand-in otherwise.
    var currentModifierFlags: @MainActor () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }

    /// `flags` as MetalUI's modifiers.
    static func modifiers(_ flags: NSEvent.ModifierFlags) -> Modifiers {
        var m: Modifiers = []
        if flags.contains(.shift) { m.insert(.shift) }
        if flags.contains(.control) { m.insert(.control) }
        if flags.contains(.option) { m.insert(.option) }
        if flags.contains(.command) { m.insert(.command) }
        return m
    }

    // MARK: Reduce Motion (plan task 13, ruling AN-AD)

    /// A live read of `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`,
    /// never a cache — the source SwiftUI reads (probe
    /// `swiftui-transactions-animation.swift` R1, R2).
    var accessibilityReduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Fired with the new value when a re-read differs from the last one.
    var onAccessibilityReduceMotionChange: ((Bool) -> Void)?

    /// The value the last re-read saw, updated whether or not a callback is
    /// set (`lastControlActiveState`'s reason).
    private var lastAccessibilityReduceMotion = false

    /// Where the display-options notification is observed —
    /// `NSWorkspace.shared.notificationCenter` in production (a workspace
    /// notification is posted there, not on `.default`); a test assigns a
    /// private center. Selector-based, so the path a test drives is the one
    /// production runs.
    var workspaceNotificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter {
        didSet {
            oldValue.removeObserver(self, name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                    object: nil)
            observeAccessibilityReduceMotion()
        }
    }

    private func observeAccessibilityReduceMotion() {
        workspaceNotificationCenter.addObserver(
            self, selector: #selector(accessibilityDisplayOptionsNotification(_:)),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    @objc private func accessibilityDisplayOptionsNotification(_ notification: Notification) {
        refreshAccessibilityReduceMotion()
        refreshAccessibilityReduceTransparency()
        refreshAccessibilityDisplaySettings()
    }

    // MARK: Display accessibility settings (`AD-C`, `AD-G`; the readers are in `AppKitAccessibilityDisplay.swift`)

    /// What `accessibilityDisplaySettings` reads: the live system reading in production
    /// (`systemAccessibilityDisplaySettings()`), a test's stand-in otherwise -- the
    /// Media Accessibility, Accessibility and show-borders readers cannot be swizzled
    /// (human checks AD4-AD6).
    var readAccessibilityDisplaySettings: @MainActor () -> AccessibilityDisplaySettings = AppKitWindow.systemAccessibilityDisplaySettings

    /// A live read, never a cache (`readAccessibilityDisplaySettings`).
    var accessibilityDisplaySettings: AccessibilityDisplaySettings { readAccessibilityDisplaySettings() }

    /// Fired with the new settings when a re-read differs from the last one.
    var onAccessibilityDisplaySettingsChange: ((AccessibilityDisplaySettings) -> Void)?

    /// The reading the last re-read saw, updated whether or not a callback is set.
    private(set) var lastAccessibilityDisplaySettings = AccessibilityDisplaySettings()

    /// Re-reads the settings and reports them if they changed. Called on the display-options
    /// notification, the Media Accessibility and Accessibility notifications, and application
    /// activation.
    func refreshAccessibilityDisplaySettings() {
        let settings = accessibilityDisplaySettings
        guard settings != lastAccessibilityDisplaySettings else { return }
        lastAccessibilityDisplaySettings = settings
        onAccessibilityDisplaySettingsChange?(settings)
    }

    // MARK: Reduce Transparency (`MT-D`)

    /// A live read of `NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency`,
    /// never a cache -- the source SwiftUI reads.
    var accessibilityReduceTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    /// Fired with the new value when a re-read differs from the last one.
    var onAccessibilityReduceTransparencyChange: ((Bool) -> Void)?

    /// The value the last re-read saw, updated whether or not a callback is set.
    private var lastAccessibilityReduceTransparency = false

    /// Re-reads the setting and reports it if it changed, on the same
    /// display-options notification as Reduce Motion.
    func refreshAccessibilityReduceTransparency() {
        let reduceTransparency = accessibilityReduceTransparency
        guard reduceTransparency != lastAccessibilityReduceTransparency else { return }
        lastAccessibilityReduceTransparency = reduceTransparency
        onAccessibilityReduceTransparencyChange?(reduceTransparency)
    }

    /// Re-reads the setting and reports it if it changed — what SwiftUI does
    /// on the same notification (R2).
    func refreshAccessibilityReduceMotion() {
        let reduceMotion = accessibilityReduceMotion
        guard reduceMotion != lastAccessibilityReduceMotion else { return }
        lastAccessibilityReduceMotion = reduceMotion
        onAccessibilityReduceMotionChange?(reduceMotion)
    }

    /// Both accessibility requirements forward to the bridge, which answers
    /// clients on the host view (`AppKitAccessibility.swift`, lane 2 of the
    /// accessibility bridge). Assigning the handler delivers an activation the
    /// signal reported before anyone listened (AB-B).
    var onAccessibilityRequest: ((MetalUIPlatform.AccessibilityRequest) -> Bool)? {
        get { accessibilityBridge.onRequest }
        set { accessibilityBridge.onRequest = newValue }
    }
    func publishAccessibilityTree(_ tree: AccessibilityTree) { accessibilityBridge.publish(tree) }

    /// Ruling TI-A: the host view becomes a live text-input client while a
    /// caret is set.
    func setRawOptionKeys(_ raw: Bool) { hostView.rawOptionKeys = raw }

    func setRawKeypadKeys(_ raw: Bool) { hostView.rawKeypadKeys = raw }

    // MARK: Secure text input (ruling `SCF-B`)

    /// The counter this window takes its hold from; a test replaces it with a recording one.
    var secureEventInput: SecureEventInput = .shared
    /// A `SecureField` holds focus (`setSecureTextInput`).
    var secureTextInputRequested = false
    /// Whether the window is key; AppKit tells it, and a window not yet shown counts as key.
    var secureWindowIsKey = true
    /// The window closed: it never holds secure entry again.
    var secureWindowIsClosed = false
    /// Whether this window holds one of ``secureEventInput``'s holds now.
    var secureEventInputHeld = false

    func setSecureTextInput(_ secure: Bool) {
        secureTextInputRequested = secure
        hostView.secureInput = secure
        refreshSecureEventInput()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        secureWindowIsKey = true
        refreshSecureEventInput()
    }

    func windowDidResignKey(_ notification: Notification) {
        secureWindowIsKey = false
        refreshSecureEventInput()
    }

    isolated deinit {
        secureTextInputRequested = false
        refreshSecureEventInput()
    }

    func setTextInputArea(_ caret: Bounds<Pixels>?) {
        let changed = hostView.textInputCaret != caret
        hostView.textInputCaret = caret
        if changed, caret != nil { hostView.inputContext?.invalidateCharacterCoordinates() }
    }

    /// The pasteboard the clipboard requirements use (ruling `CB-K`): the general
    /// one in production; a test sets a private named one, so no test touches
    /// the user's clipboard.
    var pasteboard: NSPasteboard = .general {
        didSet { if clipboardChangeHandler != nil { lastClipboardChangeCount = pasteboard.changeCount } }
    }

    func readClipboard() -> String? { pasteboard.string(forType: .string) }

    func writeClipboard(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        noteClipboardWrite()
    }

    /// One `NSPasteboardItem` carrying every representation, replacing
    /// everything the pasteboard held (`CB-D`: the identifier is the type;
    /// `public.utf8-plain-text` is `.string`).
    func writeClipboard(_ representations: [ClipboardRepresentation]) -> Bool {
        guard !representations.isEmpty else { return false }
        let item = NSPasteboardItem()
        var wrote = false
        for representation in representations {
            wrote = item.setData(Data(representation.bytes), forType: NSPasteboard.PasteboardType(representation.type.identifier)) || wrote
        }
        guard wrote else { return false }
        pasteboard.clearContents()
        let written = pasteboard.writeObjects([item])
        noteClipboardWrite()
        return written
    }

    func clipboardTypeIdentifiers() -> [String] { (pasteboard.types ?? []).map(\.rawValue) }

    func readClipboard(identifier: String) -> [UInt8]? {
        pasteboard.data(forType: NSPasteboard.PasteboardType(identifier)).map { Array($0) }
    }

    func setClipboardCommands(_ commands: ClipboardCommands) { hostView.clipboardCommands = commands }

    // MARK: Clipboard items (`CP-E`); the item requirements are in `AppKitClipboardItems.swift`.

    /// What `setClipboardChangeHandler(_:)` installed (`CP-G`); `AppKitClipboardChange.swift` calls it.
    var clipboardChangeHandler: (@MainActor () -> Void)?
    /// `pasteboard.changeCount` as of the last poll or own write (`CP-G`).
    var lastClipboardChangeCount: Int?
    /// The data providers of the last write's `.later` representations, retained until the next write
    /// (`NSPasteboard` does not retain a provider, `CP-F`).
    var clipboardProviders: [AppKitClipboardProvider] = []

    /// Owned here and by the host view; it holds the host view weakly (AB-D).
    let accessibilityBridge: AppKitAccessibilityBridge

    /// `accessibilitySignal` is `VoiceOverSignal()` in production; a test passes
    /// a scripted one through `AppKitPlatform(device:accessibilitySignal:)`
    /// (AB-AC). It is observed synchronously here, so a running screen reader
    /// activates the bridge before `Window.init` has assigned a handler.
    init(device: any MTLDevice, renderer: Renderer, title: String, size: Size<Pixels>,
         titleBarStyle: PlatformTitleBarStyle = .standard,
         accessibilitySignal: any AccessibilityClientSignal) throws {
        metalSurface = MetalLayerSurface(device: device)
        windowRenderer = MetalWindowRenderer(renderer: renderer, surface: metalSurface)
        hostView = MetalHostView(surface: metalSurface)
        accessibilityBridge = AppKitAccessibilityBridge(signal: accessibilitySignal,
                                                        poster: SystemAccessibilityNotificationPoster())

        // The style known at open is built in (ruling `AS-T`): a style-mask change on a
        // ordered-in window runs a blocking frame animation (~10 ms measured). The window's
        // frame is the one a standard window of this content size has (the frame a later
        // `setTitleBarStyle(.hidden)` keeps, `AS-O` item 1), so the content is that tall.
        let standardMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        var contentRect = NSRect(x: 0, y: 0, width: CGFloat(size.width.value), height: CGFloat(size.height.value))
        var mask = standardMask
        if titleBarStyle == .hidden {
            contentRect = NSRect(origin: .zero,
                                 size: NSWindow.frameRect(forContentRect: contentRect, styleMask: standardMask).size)
            mask.insert(.fullSizeContentView)
        }
        window = NSWindow(contentRect: contentRect, styleMask: mask, backing: .buffered, defer: false)
        window.title = title
        if titleBarStyle == .hidden {
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
        }
        // `NSWindow(contentRect:…)` defaults `isReleasedWhenClosed` to **true**,
        // a manual-retain-release convention that predates ARC. `window` above is
        // a strong stored property, so ARC already owns this object: leaving the
        // default on means `close()` sends it an extra `release` and every later
        // reference — this property, `contentSize`, `title`, AppKit's own
        // teardown — is to freed memory.
        //
        // The crash it produced is **not** at `close()`. AppKit defers the
        // window's close animation (`_NSWindowTransformAnimation`) into an
        // autorelease pool that CoreAnimation pops from a run-loop observer, so
        // the over-release lands in `-[_NSWindowTransformAnimation dealloc]` ->
        // `objc_release` -> `EXC_BAD_ACCESS` the next time the main run loop
        // spins a CA commit. In `swift test` that is whenever a later `async`
        // test awaits — which is why closing a window here killed the process
        // inside the WebKit layout-oracle tests and nowhere else. See the
        // practices doc, shape 11.
        window.isReleasedWhenClosed = false
        // The content view is a plain container with the host view as its only subview (`WB-I`), so a
        // backdrop's effect view goes inside the container, never into AppKit's private frame view.
        let container = HostContainerView(frame: contentRect)
        container.addSubview(hostView)
        hostView.frame = container.bounds
        hostView.autoresizingMask = [.width, .height]
        window.contentView = container
        hostView.frame = container.bounds
        window.initialFirstResponder = hostView
        window.makeFirstResponder(hostView)
        window.center()
        let nsWindow = window
        keyStatus = { (nsWindow.isKeyWindow, NSApplication.shared.isActive) }

        super.init()
        window.delegate = self
        if titleBarStyle == .hidden { enterHiddenTitleBarObservation() }
        lastControlActiveState = controlActiveState
        observeControlActiveState()
        lastAccessibilityReduceMotion = accessibilityReduceMotion
        lastAccessibilityReduceTransparency = accessibilityReduceTransparency
        lastAccessibilityDisplaySettings = accessibilityDisplaySettings
        observeAccessibilityReduceMotion()
        lastReportedAppearance = appearance
        accessibilityBridge.hostView = hostView
        hostView.accessibilityBridge = accessibilityBridge
        hostView.onInput = { [weak self] event in
            // The clipboard's change count is compared at a press (`CP-G`), before the event runs.
            switch event {
            case .mouseDown, .keyDown: self?.pollClipboardChange()
            default: break
            }
            return self?.onInput?(event) ?? false
        }
        hostView.onGeometryChange = { [weak self] in self?.syncSurfaceGeometry() }
        hostView.isPointerOverNativeView = { [weak self] in self?.pointerIsOverNativeView ?? false }
        hostView.onAppearanceChange = { [weak self] in
            guard let self else { return }
            self.reportAppearance()
        }
        syncSurfaceGeometry()
    }

    var contentSize: Size<Pixels> {
        let f = hostView.bounds.size
        return Size(width: Pixels(Float(f.width)), height: Pixels(Float(f.height)))
    }

    var scaleFactor: Float { Float(window.backingScaleFactor) }

    /// Resolved through `bestMatch(from:)` rather than by comparing
    /// `effectiveAppearance.name` to `.darkAqua` directly.
    ///
    /// **An earlier version of this comment named the wrong appearance**, and
    /// the correction is the useful part. It said the accessibility
    /// high-contrast appearances "are *dark* and would each fail an equality
    /// test". Probed: `.accessibilityHighContrastDarkAqua` resolves to plain
    /// `NSAppearanceNameDarkAqua`, so equality would have handled it fine.
    ///
    /// The name that actually diverges is the **vibrant** one:
    /// `.vibrantDark` and `.accessibilityHighContrastVibrantDark` both resolve
    /// to `NSAppearanceNameVibrantDark`, which is not `.darkAqua` — so an
    /// equality test reports **light** for a dark window, and paints a light
    /// theme over it. `bestMatch` answers `darkAqua` for all three. Pinned by
    /// `aVibrantDarkAppearanceIsReportedAsDark` in `PlatformTests.swift`, which
    /// needs no system setting: the appearance is set on the `NSWindow`.
    var appearance: Appearance {
        let dark = hostView.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return dark ? .dark : .light
    }

    /// The appearance last handed to `onAppearanceChange`, so
    /// `setPreferredColorScheme(_:)` reports a forced change exactly once
    /// whether or not AppKit calls `viewDidChangeEffectiveAppearance`
    /// synchronously from the `NSWindow.appearance` write.
    private var lastReportedAppearance: Appearance?

    private func reportAppearance() {
        let current = appearance
        lastReportedAppearance = current
        onAppearanceChange?(current)
    }

    /// Sets the `NSWindow`'s own appearance (ruling `CR-M`): `.aqua` or
    /// `.darkAqua`, or `nil` to follow the application again (probe
    /// `swiftui-colour.swift` `P8b`) — so the title bar, native menus and
    /// context menus match the content. The resulting effective appearance
    /// is reported through `onAppearanceChange` (once, if it changed), so
    /// `Window`'s platform appearance agrees with the forced one. Pinned by
    /// `settingAPreferredColorSchemeSetsTheNSWindowsAppearanceAndReportsIt`.
    func setPreferredColorScheme(_ colorScheme: ColorScheme?) {
        window.appearance = colorScheme.map { NSAppearance(named: $0 == .dark ? .darkAqua : .aqua) } ?? nil
        if appearance != lastReportedAppearance { reportAppearance() }
    }

    /// This window's image cursors (ruling `IC-D`): sixteen, least recently used out.
    private var imageCursors = AppKitImageCursorCache()
    /// How many image cursors are cached; read by `appKitCachesAnImageCursorPerImageAndBoundsTheCache`.
    var imageCursorCacheCount: Int { imageCursors.count }

    /// `deminiaturize(_:)` when miniaturised, then `makeKeyAndOrderFront(_:)` (`WA-A`).
    func orderFrontAndMakeKey() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    /// Shows `style` (ruling `CI-H` item 8): the host view keeps the mapped
    /// `NSCursor` for every `cursorUpdate(with:)`, and it is set at once while
    /// the pointer is inside the view. Pinned by
    /// `appKitSetPointerStyleSetsTheCursorAndCursorUpdateKeepsIt`.
    func setPointerStyle(_ style: PlatformPointerStyle) {
        let cursor: NSCursor
        if case .image(let image) = style {
            cursor = imageCursors.cursor(for: image, held: hostView.pointerCursor)   // `IC-D`
        } else {
            cursor = AppKitCursor.cursor(for: style)
        }
        hostView.pointerCursor = cursor
        if hostView.pointerIsInside, !pointerIsOverNativeView { cursor.set() }   // `NV-G`: a hosted view keeps its own
    }

    /// Opens `url` with `NSWorkspace` (ruling `LI-D`): any URL that parses with a scheme, `mailto:` and custom
    /// schemes included; a string with none is refused (`workspaceURL(for:)`). **No test reaches this method past the
    /// refusal**: it would launch the user's browser.
    func openURL(_ url: String) -> Bool {
        guard let target = Self.workspaceURL(for: url) else { return false }
        return NSWorkspace.shared.open(target)
    }

    /// The URL `openURL(_:)` hands `NSWorkspace`, or `nil` when `string` has no scheme or does not parse.
    static func workspaceURL(for string: String) -> URL? {
        guard let url = URL(string: string), let scheme = url.scheme, !scheme.isEmpty else { return nil }
        return url
    }

    /// Selects the file at `url` in Finder (`NSWorkspace.activateFileViewerSelecting(_:)`, ruling `AS-Y`); `false`
    /// for a URL that is not a file URL or names nothing (`revealTarget(for:)`). **No test reaches this method past
    /// the refusal**: it would bring Finder to the front.
    func revealFile(_ url: URL) -> Bool {
        guard let target = Self.revealTarget(for: url) else { return false }
        NSWorkspace.shared.activateFileViewerSelecting([target])
        return true
    }

    /// The URL `revealFile(_:)` hands `NSWorkspace`, or `nil` when `url` is not a file URL or nothing is there.
    static func revealTarget(for url: URL) -> URL? {
        guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// The layer surface, still reachable for the platform tests that draw
    /// into it directly; `Window` draws through ``renderer`` (ruling RS-C).
    var surface: any RenderSurface { metalSurface }

    /// This window's `WindowRenderer`: the platform's shared Metal renderer,
    /// drawing into this window's layer.
    let windowRenderer: MetalWindowRenderer
    var renderer: any WindowRenderer { windowRenderer }

    var title: String {
        get { window.title }
        set { window.title = newValue }
    }

    /// Turns the frame gate on or off for this window's surface (`FP-X`).
    func setGatesFrames(_ on: Bool) { metalSurface.gatesFrames = on }

    func makeKeyAndVisible() {
        window.makeKeyAndOrderFront(nil)
    }

    private func syncSurfaceGeometry() {
        let scale = window.backingScaleFactor
        let bounds = hostView.bounds.size
        let pixelSize = CGSize(width: max(bounds.width * scale, 1),
                               height: max(bounds.height * scale, 1))
        metalSurface.resize(pixelSize: pixelSize, scaleFactor: scale)
        overlaySurface?.resize(pixelSize: pixelSize, scaleFactor: scale)   // `NV-D`
        onResize?(contentSize, Float(scale))
    }

    func startDisplayLink(_ tick: @escaping (Double) -> Void) {
        self.tick = tick
        // NSView.displayLink supersedes CVDisplayLink, deprecated in full as of
        // macOS 15. It returns a CADisplayLink and fires on the main run loop,
        // so there is no thread hop into the MainActor frame (spec 4.4).
        let link = hostView.displayLink(target: self, selector: #selector(displayLinkFired))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    /// Hands a drag leaving the window to AppKit (ruling `DN-K`): an
    /// `NSDraggingSession` from the last `mouseDragged` event, one item carrying
    /// every representation with AppKit's picture of the payload (`DN-K` item
    /// 2). `false` when no drag event has been seen — there is nothing to start
    /// a session from. AppKit's session then owns the drag, its release
    /// included.
    func beginExternalDrag(_ representations: [DragRepresentation], at position: Point<Pixels>) -> Bool {
        guard let event = hostView.lastDragEvent else { return false }
        let item = AppKitDragAndDrop.draggingItem(
            for: representations,
            at: NSPoint(x: CGFloat(position.x.value), y: CGFloat(position.y.value)))
        startDraggingSession([item], event)
        return true
    }

    /// Stores the operation `MetalHostView` answers `NSDraggingDestination`'s
    /// entered and updated with (`DE-H`).
    func setDropOperation(_ operation: PlatformDropOperation) {
        hostView.dropOperation = operation
    }

    /// Shows `menu` as a native `NSMenu` (ruling `MN-C` item 2) popped up at
    /// `position` in the host view — flipped, so MetalUI's point is the host
    /// view's — and answers `true`. AppKit's tracking loop runs inside the
    /// call; the outcome, the chosen item's id or `nil` for a dismissal, is
    /// delivered as `.menuAction` **after** the call returns (`MN-C` item 4), so
    /// `Window`'s dispatch is never re-entered.
    func presentMenu(_ menu: PlatformMenu, at position: Point<Pixels>) -> Bool {
        let target = AppKitMenuTarget()
        let built = AppKitMenuBuilder.menu(from: menu, target: target)
        var point = NSPoint(x: CGFloat(position.x.value), y: CGFloat(position.y.value))
        // A pull-down the screen cannot fit below its button opens above it,
        // SwiftUI's placement (`MN-AU`); AppKit alone would put its bottom edge
        // on the button's bottom edge. Nothing else changes the point.
        if let anchorTop = menu.anchorTop, let room = screenRoomBelow(point) {
            point.y = CGFloat(AppKitMenuPlacement.popUpY(corner: Float(point.y), anchorTop: anchorTop,
                                                          gap: menu.anchorGap, menuHeight: Float(built.size.height),
                                                          roomBelow: room))
        }
        menuPresenter(built, point, hostView)
        let outcome = MenuActionEvent(menu: menu.token, item: target.chosen)
        scheduleMenuOutcome { [weak self] in _ = self?.onInput?(.menuAction(outcome)) }
        return true
    }

    /// The points between `point` (host-view coordinates) and the bottom of
    /// its screen's visible frame; `nil` without a window or screen.
    private func screenRoomBelow(_ point: NSPoint) -> Float? {
        guard let window = hostView.window, let screen = window.screen ?? NSScreen.main else { return nil }
        let inWindow = hostView.convert(point, to: nil)
        let onScreen = window.convertPoint(toScreen: inWindow)
        return Float(onScreen.y - screen.visibleFrame.minY)
    }

    /// Pops `menu` up at `point` (host-view coordinates) in `view` and returns
    /// once AppKit's tracking loop ends — `NSMenu.popUp(positioning:at:in:)`
    /// in production; a test injects a presenter that performs an item or
    /// dismisses (spec §3.5).
    var menuPresenter: @MainActor (NSMenu, NSPoint, NSView) -> Void = { menu, point, view in
        menu.popUp(positioning: nil, at: point, in: view)
    }

    /// Runs `deliver` after `presentMenu` has returned, never inside it (`MN-C`
    /// item 4) — the next main-actor turn in production; a test holds the block
    /// and runs it after the call.
    var scheduleMenuOutcome: @MainActor (_ deliver: @escaping @MainActor () -> Void) -> Void = { deliver in
        Task { @MainActor in deliver() }
    }

    /// Starts an `NSDraggingSession` from `event` — the host view's own in
    /// production; a test injects a recorder (ruling `DN-X` item 1).
    lazy var startDraggingSession: @MainActor ([NSDraggingItem], NSEvent) -> Void = { [weak self] items, event in
        guard let host = self?.hostView else { return }
        host.beginDraggingSession(with: items, event: event, source: host)
    }

    /// The sheets this window has begun and not yet answered, by token
    /// (rulings `SV-F`, `SV-J`; `AppKitPresentations.swift`).
    var presentations: [Int: AppKitPresentation] = [:]

    /// Run at the end of AppKit's sheet completion handler, after the answer
    /// was queued — a test's view of what was delivered *during* that call
    /// (spec test 1.3). `nil` in production.
    var onSheetCompletionForTesting: (() -> Void)?

    /// The Quick Look preview this window asked the shared panel for (`SV-BD`), `nil` while none.
    var quickLook: AppKitQuickLook?

    func setDisplayLinkPaused(_ paused: Bool) {
        displayLink?.isPaused = paused
    }

    /// The window's `NSToolbar` and its native controls (ruling `MD-J` item 3,
    /// `AppKitToolbar.swift`); outcomes reach `onInput` as `.toolbarAction`.
    /// Internal so a test can reach the controller.
    lazy var toolbarController = AppKitToolbarController { [weak self] event in
        _ = self?.onInput?(event)
    }

    /// Shows `toolbar` as a real `NSToolbar` of native controls and answers
    /// `true` (ruling `MD-J` item 3): updated in place while the ids and kinds
    /// stay (`UP`), rebuilt otherwise; `nil` removes it. The window grows to
    /// keep its content size (`TB1`). Pinned by
    /// `theAppKitToolbarBuildsNativeItemsAndUpdatesThemInPlace`.
    func setToolbar(_ toolbar: PlatformToolbar?) -> Bool {
        // The content keeps its size and the window grows (or shrinks) by the
        // toolbar (`TB1`). AppKit alone does not hold it for a window built
        // here — measured: a 900 × 200 content read 900 × 232 after the
        // toolbar was set, the frame 52 taller — so it is restored explicitly.
        //
        // **Under the hidden title bar the frame is kept instead** (`AS-O`
        // item 2): the content already lies under the band, the toolbar
        // deepens the band, and `titleBarInsets` reports it through the
        // `contentLayoutRect` observation — `setContentSize` there would size
        // the full-size content view to the old layout rect and shrink the
        // window.
        let content = window.contentLayoutRect.size
        toolbarController.apply(toolbar, to: window)
        titleBarPlacement?.schedule()   // a toolbar resets the title bar's layout (AS-R)
        if titleBarStyle == .standard, window.contentLayoutRect.size != content { window.setContentSize(content) }
        return true
    }

    @objc private func displayLinkFired() {
        // `targetTimestamp`, not `timestamp` (design spec §4.4). `timestamp` is
        // when the *previous* frame was displayed; `targetTimestamp` is when
        // the frame this callback is building is expected to be presented —
        // one whole frame interval later (8.33 ms at 120 Hz). An animation
        // evaluated against `timestamp` is a frame behind from the moment it
        // reads the clock.
        //
        // The only current consumer is `ScrollView`'s indicator-fade age
        // (`age = timestamp - lastScrollTime` in `ScrollView.paint`), so today
        // this shifts that age by one frame interval — immaterial, unasserted,
        // and invisible to a human. Unpinned: `CADisplayLink` cannot be driven
        // from a test in this repo, and `FakePlatformWindow.simulateTick`
        // supplies whatever timestamp a test chooses, so no assertion here can
        // distinguish this clock from the one it replaces — the same footing
        // CLAUDE.md already records for the display-link pause itself and for
        // `NSTrackingArea`.
        tick?(displayLink?.targetTimestamp ?? 0)
    }

    func windowWillClose(_ notification: Notification) {
        secureWindowIsClosed = true
        refreshSecureEventInput()   // `SCF-B`: a close releases the hold, once
        hostView.forgetHeldPress()
        hideQuickLook()   // `SV-BD`: a closed window takes its preview with it
        displayLink?.invalidate()
        displayLink = nil
        onClose?()
    }
}

/// The macOS platform: AppKit windows drawn with Metal, every window sharing
/// one `Renderer` (`RS-C`). `App`'s default on macOS.
@MainActor
public final class AppKitPlatform: Platform {
    private let device: any MTLDevice
    /// One Metal renderer for every window — the app's when it hands one in,
    /// else made on the first window.
    private var sharedRenderer: Renderer?
    private var windows: [AppKitWindow] = []
    private let makeAccessibilitySignal: @MainActor () -> any AccessibilityClientSignal
    /// Whether this platform's windows skip a frame while the GPU is backed up (`FP-X`): on for the public initializers (what an
    /// app uses), off for the test initializer, whose windows must draw every frame asked of them on a slow GPU.
    var gatesFrames = false

    /// Windows opened by this platform observe `NSWorkspace.isVoiceOverEnabled`
    /// as their accessibility signal (AB-B).
    public convenience init(device: any MTLDevice) {
        self.init(device: device, accessibilitySignal: { VoiceOverSignal() })
        gatesFrames = true   // `FP-X`: a shipped app's windows never block the main thread behind the GPU
    }

    /// A platform whose windows draw with `renderer` — the one the app made.
    public convenience init(renderer: Renderer) {
        self.init(device: renderer.device, accessibilitySignal: { VoiceOverSignal() })
        sharedRenderer = renderer
        gatesFrames = true   // `FP-X`
    }

    /// The test path (AB-AC): `App.openWindow` cannot pass a signal, so a test
    /// that must not depend on whether VoiceOver runs on the machine builds the
    /// platform with a scripted one and constructs `Window` over the window it
    /// opens.
    init(device: any MTLDevice,
         accessibilitySignal: @escaping @MainActor () -> any AccessibilityClientSignal) {
        self.device = device
        self.makeAccessibilitySignal = accessibilitySignal
    }

    /// Opens an AppKit window titled `title` with a content size of `size`
    /// points, drawn by the shared renderer.
    public func openWindow(title: String, size: Size<Pixels>) throws -> any PlatformWindow {
        try openWindow(title: title, size: size, titleBarStyle: .standard)
    }

    /// As ``openWindow(title:size:)``, the title-bar style built into the `NSWindow` (ruling `AS-T`).
    public func openWindow(title: String, size: Size<Pixels>,
                           titleBarStyle: PlatformTitleBarStyle) throws -> any PlatformWindow {
        let renderer = try sharedRenderer ?? Renderer(device: device)
        sharedRenderer = renderer
        let window = try AppKitWindow(device: device, renderer: renderer, title: title, size: size,
                                      titleBarStyle: titleBarStyle,
                                      accessibilitySignal: makeAccessibilitySignal())
        windows.append(window)
        window.setGatesFrames(gatesFrames)
        window.makeKeyAndVisible()
        return window
    }

    /// The icon this platform last assigned to
    /// `NSApplication.applicationIconImage`, `nil` after `[]` (ruling `AI-I`:
    /// the getter returns a snapshot, never this object, so tests read this).
    private(set) var iconImage: NSImage?

    /// Sets the Dock icon (ruling `AI-E`): one `NSImage` holding a
    /// representation per texture, its bytes used as stored (premultiplied
    /// RGBA8, sRGB — no second premultiply), sized as the largest texture so
    /// AppKit picks a representation by pixel density, assigned to
    /// `NSApplication.applicationIconImage`. `[]` assigns `nil`, which restores
    /// the bundle's icon, else the generic executable icon. The image is
    /// assigned again when ``run()`` starts the application.
    public func setApplicationIcon(_ images: [ImageTexture]) {
        iconImage = AppKitIcon.image(from: images)
        NSApplication.shared.applicationIconImage = iconImage
    }

    /// The installed menu bar's delegate and command target, kept alive here
    /// (an `NSMenu`'s delegate and an item's target are weak).
    private var installedMenuBar: AppKitMenuBar?

    /// Forces `NSApplication.shared` (about 50 ms the first time) and nothing
    /// else — the first thing ``setMenuBar(_:)`` does — so `App.init()` can pay
    /// it while Metal is set up on another thread (`FP-V`).
    @MainActor package static func prepareApplication() {
        _ = NSApplication.shared
    }

    /// Installs `NSApp.mainMenu` built from `menuBar` (ruling `MN-I` item 3):
    /// each top-level menu rebuilt from fresh content when it opens, standard
    /// items on AppKit's own selectors (the application menu's targeting
    /// `NSApp`, the rest the responder chain — the host view answers the Edit
    /// items, `MN-K`), command items running `menuBar.perform`. A later call
    /// replaces the bar. Answers `true`: AppKit shows the bar itself, so no
    /// window draws one (`SG-A` item 1).
    public func setMenuBar(_ menuBar: PlatformMenuBar) -> Bool {
        let bar = AppKitMenuBar(menuBar)
        installedMenuBar = bar
        NSApplication.shared.mainMenu = bar.makeMainMenu()
        return true
    }

    // MARK: App shell (rulings `AS-C` item 7, `AS-G` item 5)

    /// The application delegate this platform owns (`NSApp.delegate` is
    /// weak), installed by ``run()``. Internal so a test drives it. Strong on purpose, and the
    /// `weak_delegate` disable is the only path: `NSApp.delegate` is weak, so this is the one
    /// owning reference and nothing else keeps the delegate alive.
    let applicationDelegate = AppKitApplicationDelegate() // swiftlint:disable:this weak_delegate

    /// Asked by `applicationShouldTerminate(_:)` — ⌘Q, Quit, a logout or
    /// shutdown — through the application delegate (ruling `AS-C` item 7).
    public var onTerminateRequest: (() -> CloseRequestReply)? {
        get { applicationDelegate.onTerminateRequest }
        set { applicationDelegate.onTerminateRequest = newValue }
    }

    /// `NSApp.reply(toApplicationShouldTerminate:)` for a pending
    /// `.terminateLater`; nothing with none pending.
    public func replyToTerminateRequest(_ shouldTerminate: Bool) {
        applicationDelegate.replyToTerminateRequest(shouldTerminate)
    }

    /// `NSApp.terminate(nil)`, approved: `applicationShouldTerminate(_:)`
    /// answers `.terminateNow` without asking ``onTerminateRequest``.
    public func terminate() {
        applicationDelegate.terminate()
    }

    /// `NSApp.activate(ignoringOtherApps: true)` — the call `run()` makes, so an app raised by a
    /// notification click comes forward over the app the user is in (`WA-A`).
    public func activate() {
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    /// `application(_:open:)`'s URLs as absolute strings, parked until set
    /// (ruling `AS-G` items 4–5).
    public var onOpenURLs: (([String]) -> Void)? {
        get { applicationDelegate.onOpenURLs }
        set { applicationDelegate.onOpenURLs = newValue }
    }

    /// The sender of the open ``onOpenURLs`` is delivering (ruling `AS-Z`).
    public var openSender: OpenSender? { applicationDelegate.openSender }

    /// Makes ``applicationDelegate`` `NSApp.delegate` (ruling `AS-C` item 7)
    /// — called by ``run()`` before `NSApplication.run()`, so the launch-time
    /// open-documents Apple Event that `finishLaunching` dispatches finds it.
    /// **Migration**: an `NSApp.delegate` the app set itself is replaced.
    /// Pinned by `runInstallsTheApplicationDelegate`.
    func installApplicationDelegate() {
        NSApplication.shared.delegate = applicationDelegate
    }

    /// The policy `App.activationPolicy` last set (`AS-W`): applied by
    /// ``prepareToRun()`` at launch, and at once by ``setActivationPolicy(_:)``
    /// once the application runs.
    private(set) var activationPolicy: AppActivationPolicy = .regular

    /// Whether ``prepareToRun()`` has launched the application, so a policy set
    /// now is applied now.
    private(set) var hasLaunched = false

    /// Applies an `NSApplication.ActivationPolicy` — `NSApp.setActivationPolicy`
    /// in production; a test injects a recorder so the test process keeps its
    /// own policy (`AI-K`: no headless test calls `run()`).
    var policyApplier: @MainActor (NSApplication.ActivationPolicy) -> Void = {
        NSApplication.shared.setActivationPolicy($0)
    }

    /// The launch activation — `NSApp.activate(ignoringOtherApps: true)` in
    /// production; injectable for the same reason. Called only for `.regular`.
    var launchActivator: @MainActor () -> Void = {
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    /// `AppActivationPolicy` as AppKit spells it (`AS-W`).
    static func appKitPolicy(_ policy: AppActivationPolicy) -> NSApplication.ActivationPolicy {
        switch policy {
        case .regular: .regular
        case .accessory: .accessory
        case .prohibited: .prohibited
        }
    }

    /// Stores the policy and, once the application runs, applies it at once
    /// (ruling `AS-W`). It never activates: a switch to `.regular` gives the
    /// Dock icon and, when the user next activates the app, the menu bar
    /// (probe `appkit-activation-policy-reopen.swift`: an unprompted activate
    /// is refused, and the system has already activated an app a Dock click or
    /// `open -a` reopens).
    public func setActivationPolicy(_ policy: AppActivationPolicy) {
        activationPolicy = policy
        if hasLaunched { policyApplier(Self.appKitPolicy(policy)) }
    }

    /// `applicationShouldHandleReopen(_:hasVisibleWindows:)`'s flag (`AS-W`).
    public var onReopen: ((_ hasVisibleWindows: Bool) -> Void)? {
        get { applicationDelegate.onReopen }
        set { applicationDelegate.onReopen = newValue }
    }

    /// What ``run()`` does before `NSApplication.run()`: installs the
    /// delegate, applies the launch policy (`AS-W`, `.regular` unless
    /// `App.activationPolicy` was set), assigns the icon again and, for
    /// `.regular` only, activates — a headless `.accessory` launch takes no
    /// focus from the user's current app. Split out so a test drives it
    /// through ``policyApplier`` and ``launchActivator``.
    func prepareToRun() {
        installApplicationDelegate()
        policyApplier(Self.appKitPolicy(activationPolicy))
        hasLaunched = true
        // `AI-E` item 4: an icon set before `run()` is assigned again once the
        // process is a regular application with a Dock tile. Defensive and
        // **pinned by no test** (`AI-K`: no headless test can call `run()`);
        // human check O1 is its only check.
        if let iconImage { NSApplication.shared.applicationIconImage = iconImage }
        if activationPolicy == .regular { launchActivator() }
    }

    /// Runs `NSApplication`'s event loop; returns when the application stops.
    /// The platform's application delegate is installed first
    /// (``installApplicationDelegate()``). It returns only when the app ends:
    /// no window open does not end it, only a close of the last one does
    /// (`AS-C` item 5).
    public func run() {
        prepareToRun()
        NSApplication.shared.run()
    }
}
#endif

/// Where a pull-down's `NSMenu` is popped up (`MN-AU`), apart from AppKit so a
/// test can pin it.
enum AppKitMenuPlacement {
    /// How far above the point it is popped up at AppKit starts a menu's
    /// window (probe `swiftui-menu-edge.swift` E5: 607 for a point at 612).
    static let topInset: Float = 5

    /// The y, in the flipped host view, to pop a menu of `menuHeight` up at:
    /// `corner` (the button's bottom edge) while the screen has `roomBelow` for
    /// it, else the point that puts its bottom edge `gap` above `anchorTop`
    /// (`popUp` places the menu's top-left corner).
    static func popUpY(corner: Float, anchorTop: Float, gap: Float, menuHeight: Float, roomBelow: Float) -> Float {
        menuHeight <= roomBelow ? corner : anchorTop - gap - menuHeight + topInset
    }
}
