import MetalUICore
import MetalUILayout
import MetalUIPlatform

// iOS stage 2, Task 8 (`UT-G`, record 507): SwiftUI's keyboard modifiers. Each is an environment write on a custom key (the retained
// fingerprint keeps its 38 fields), read by a text field's prepaint when its window hosts text input (`textInputTraits(secure:plain:)`).
// They compile everywhere and show only where a platform hosts a keyboard.

/// How a scroller reacts to a drag with the keyboard up. SwiftUI's `ScrollDismissesKeyboardMode`.
public struct ScrollDismissesKeyboardMode: Hashable, Sendable {
    package enum Kind: Hashable, Sendable { case automatic, immediately, interactively, never }
    package let kind: Kind
    package init(kind: Kind) { self.kind = kind }

    /// The platform's choice: a scroller of fields does nothing.
    public static let automatic = ScrollDismissesKeyboardMode(kind: .automatic)
    /// The keyboard goes as soon as a drag begins.
    public static let immediately = ScrollDismissesKeyboardMode(kind: .immediately)
    /// The keyboard goes when the finger crosses its top edge.
    public static let interactively = ScrollDismissesKeyboardMode(kind: .interactively)
    /// The keyboard stays.
    public static let never = ScrollDismissesKeyboardMode(kind: .never)
}

struct KeyboardTypeKey: EnvironmentKey { static let defaultValue = KeyboardType.default }
struct SubmitLabelKey: EnvironmentKey { static let defaultValue: SubmitLabel? = nil }
struct TextInputAutocapitalizationKey: EnvironmentKey { static let defaultValue: TextInputAutocapitalization? = .sentences }
struct AutocorrectionDisabledKey: EnvironmentKey { static let defaultValue: Bool? = nil }
struct ScrollDismissesKeyboardKey: EnvironmentKey { static let defaultValue = ScrollDismissesKeyboardMode.automatic }

extension EnvironmentValues {
    /// The keyboard the text below asks for, written by `.keyboardType(_:)`.
    var keyboardType: KeyboardType {
        get { self[KeyboardTypeKey.self] }
        set { self[KeyboardTypeKey.self] = newValue }
    }
    /// The Return key's label, written by `.submitLabel(_:)`; `nil`: the field's own.
    var submitLabel: SubmitLabel? {
        get { self[SubmitLabelKey.self] }
        set { self[SubmitLabelKey.self] = newValue }
    }
    /// When the keyboard capitalizes, written by `.textInputAutocapitalization(_:)`; sentences until written (`IOS-P10`); a written `nil`: the platform's.
    var textInputAutocapitalization: TextInputAutocapitalization? {
        get { self[TextInputAutocapitalizationKey.self] }
        set { self[TextInputAutocapitalizationKey.self] = newValue }
    }
    /// Whether autocorrection is off, written by `.autocorrectionDisabled(_:)`; `nil`: the platform's.
    var autocorrectionDisabledOverride: Bool? {
        get { self[AutocorrectionDisabledKey.self] }
        set { self[AutocorrectionDisabledKey.self] = newValue }
    }
    /// How a scroller dismisses the keyboard, written by `.scrollDismissesKeyboard(_:)`.
    var scrollDismissesKeyboard: ScrollDismissesKeyboardMode {
        get { self[ScrollDismissesKeyboardKey.self] }
        set { self[ScrollDismissesKeyboardKey.self] = newValue }
    }
}

extension ElementGroup {
    /// The keyboard the text fields in this content ask for (SwiftUI's `keyboardType(_:)`). An environment write: the nearest writer
    /// wins. It shows where a platform hosts a keyboard, and does nothing elsewhere.
    public func keyboardType(_ type: KeyboardType) -> EnvironmentScope<Self> {
        environment(\.keyboardType, type)
    }

    /// What the Return key of the text fields in this content says (SwiftUI's `submitLabel(_:)`). The key still runs the field's
    /// `onSubmit`; only its label changes.
    public func submitLabel(_ submitLabel: SubmitLabel) -> EnvironmentScope<Self> {
        environment(\.submitLabel, submitLabel)
    }

    /// When the keyboard capitalizes what is typed in the text fields in this content (SwiftUI's `textInputAutocapitalization(_:)`).
    /// Sentences until written; `nil` is the platform's own default.
    public func textInputAutocapitalization(_ autocapitalization: TextInputAutocapitalization?) -> EnvironmentScope<Self> {
        environment(\.textInputAutocapitalization, autocapitalization)
    }

    /// Turns the keyboard's autocorrection off (or back on, with `false`) for the text fields in this content (SwiftUI's
    /// `autocorrectionDisabled(_:)`). `false` asks for autocorrection, which is not the same as not writing it. A `CodeView` is always uncorrected.
    public func autocorrectionDisabled(_ disable: Bool = true) -> EnvironmentScope<Self> {
        environment(\.autocorrectionDisabledOverride, disable)
    }

    /// How the scrollers in this content dismiss the keyboard when dragged (SwiftUI's `scrollDismissesKeyboard(_:)`).
    public func scrollDismissesKeyboard(_ mode: ScrollDismissesKeyboardMode) -> EnvironmentScope<Self> {
        environment(\.scrollDismissesKeyboard, mode)
    }
}
