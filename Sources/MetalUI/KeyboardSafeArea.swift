import MetalUICore
import MetalUIPlatform

// iOS stage 2, Task 9 (`UT-H`, record 520; probe `docs/probes/swiftui-ios-text-probes.swift` arms `P6` and `P9`): the keyboard as a
// safe area. The root's bottom safe line is the keyboard's top while it covers more than the container's bottom inset (the larger of
// the two, never their sum); `.container` and `.keyboard` ignore it apart, a presentation is placed above it.

/// The environment key the window stamps the keyboard's overlap into **only while it exceeds the bottom inset**: a custom key, so
/// the retained fingerprint gains no field and a frame with no keyboard stamps nothing.
struct KeyboardOverlapKey: EnvironmentKey { static let defaultValue: Pixels? = nil }

extension EnvironmentValues {
    /// The keyboard's height from the window's bottom edge while it is the bottom of the safe region, else `nil`.
    var keyboardOverlap: Pixels? {
        get { self[KeyboardOverlapKey.self] }
        set { self[KeyboardOverlapKey.self] = newValue }
    }

    /// Whether the root is laid out inside a safe region: the window has insets or the keyboard is up.
    var hasSafeArea: Bool { safeAreaWindowInsets != nil || keyboardOverlap != nil }
}

extension Size where Unit == Pixels {
    /// This window size less the keyboard's overlap: the room a presentation is placed in.
    func lessKeyboard(_ keyboard: Float) -> Size<Pixels> {
        keyboard > 0 ? Size(width: width, height: Pixels(max(0, height.value - keyboard))) : self
    }
}

extension Window {
    /// Writes the keyboard's overlap into the root environment while it exceeds the container's bottom inset; nothing on a
    /// window with no host.
    func stampKeyboardOverlap(into environment: inout EnvironmentValues) {
        guard let runtime = stateTable.textInput, runtime.overlap.height.value > safeAreaInsets.bottom.value else { return }
        environment.keyboardOverlap = runtime.overlap.height
    }
}
