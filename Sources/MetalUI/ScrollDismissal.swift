import MetalUICore
import MetalUIPlatform

// iOS stage 2, Task 10 (`UT-I`, record 518): `scrollDismissesKeyboard` (probe `IOS-P8`). A scroller writes its mode where the touch path
// can read it at a drag's start; a finger's drag then ends editing at once (`.immediately`), or when it lifts over the keyboard
// (`.interactively`). `.never` never does, and `.automatic` does not in a scroller of fields; in a text that scrolls itself (a
// `TextEditor`) it is `.interactively`. Nothing runs on a window with no host.

/// A finger's drag that may dismiss the keyboard when it lifts.
enum KeyboardDrag: Equatable {
    /// Dismisses if the finger lifts over the keyboard.
    case overKeyboard
}

extension TextInputRuntime {
    /// A scroller's mode as its prepaint saw it (called by `ScrollChrome.resolvedOffsets` on a hosted window only). `.automatic` is stored
    /// as nothing.
    func noteDismissMode(_ id: GlobalElementID, _ mode: ScrollDismissesKeyboardMode) {
        let kind: ScrollDismissesKeyboardMode.Kind? = mode.kind == .automatic ? nil : mode.kind
        if reveal == nil {
            if kind == nil { return }
            reveal = TextRevealRequest()
        }
        if reveal?.dismissModes[id] != kind { reveal?.dismissModes[id] = kind }
    }
}

extension Window {
    /// The keyboard's top edge in window points, or `nil` while it is hidden.
    private var keyboardTop: Double? {
        guard let height = stateTable.textInput?.overlap.height.value, height > 0 else { return nil }
        return Double(platformWindow.contentSize.height.value - height)
    }

    /// A touch has just taken a scroller, or a text that scrolls itself (called by the touch path): reads the mode of what the finger
    /// scrolls and, for `.immediately`, ends editing now.
    func beginKeyboardDrag(_ session: TouchSession) {
        guard let runtime = stateTable.textInput else { return }
        runtime.reveal?.drag = nil
        guard runtime.client != nil, keyboardTop != nil else { return }
        let kind: ScrollDismissesKeyboardMode.Kind
        switch session.state {
        case .scrolling:
            guard let id = stateTable.overscroll?.active?.scroller else { return }
            kind = runtime.reveal?.dismissModes[id] ?? .automatic
        case .scrollingText:
            guard let id = runtime.touch?.scroll?.id, let target = lastFocusRegistry.textTarget(for: id) else { return }
            let mode = target.metrics?.dismissal ?? .automatic
            kind = mode == .automatic ? .interactively : mode
        default:
            return
        }
        switch kind {
        case .immediately: focus(nil)
        case .interactively: runtime.reveal?.drag = .overKeyboard
        case .automatic, .never: break
        }
    }

    /// The finger of a drag lifted (called by the touch path before the session ends): a `.interactively` drag that ends over the
    /// keyboard ends editing.
    func endKeyboardDrag(_ session: TouchSession) {
        guard let runtime = stateTable.textInput, let drag = runtime.reveal?.drag else { return }
        runtime.reveal?.drag = nil
        guard drag == .overKeyboard, let top = keyboardTop, Double(session.position.y.value) >= top else { return }
        focus(nil)
    }
}
