import MetalUICore
import MetalUI
import MetalUIPlatform

// The headless window as a recorder of text-input hosting (`UT-A`, record 519): it implements the seam honestly, shows no keyboard
// and records every client and change the window gave it, so a test reads what a platform would have been asked. It hosts only when
// `Options.hostsTextInput` is set.
extension HeadlessPlatformWindow: TextInputHosting {
    package var hostsTextInput: Bool { options.hostsTextInput }

    package func setTextInputClient(_ client: (any TextInputClient)?) {
        textInputClients.append(client)
    }

    package func textInputClientDidChange(_ change: TextInputChange) {
        textInputChanges.append(change)
    }

    package var keyboardOverlap: KeyboardOverlap { keyboardOverlapValue }

    package var onKeyboardOverlapChange: (() -> Void)? {
        get { onKeyboardOverlapChangeHandler }
        set { onKeyboardOverlapChangeHandler = newValue }
    }

    /// Sets the keyboard's overlap as a platform would report it, and tells the window.
    package func setKeyboardOverlap(_ overlap: KeyboardOverlap) {
        keyboardOverlapValue = overlap
        onKeyboardOverlapChangeHandler?()
    }

    /// Changes the overlap the way a keyboard animation does between two notices: the value moves and the window is not told, so only
    /// its tick can see it (`aMovingKeyboardIsFollowedByTheTickAlone`).
    package func moveKeyboardOverlapWithoutNotice(_ overlap: KeyboardOverlap) {
        keyboardOverlapValue = overlap
    }
}
