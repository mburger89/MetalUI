import MetalUICore
import MetalUIPlatform

// iOS stage 2, Task 8 (`UT-G`, record 507): the join of the trait modifiers' environment keys (`TextInputTraitModifiers.swift`)
// into what a focused text's keyboard asks for. Read by a field's prepaint only while its window hosts text input.

extension EnvironmentValues {
    /// The traits the keyboard of a text field here asks for: the modifiers' environment keys joined, with the kinds that fix a trait
    /// (`SecureField` is secure, `CodeView` plain) applied. A trait no modifier wrote is `nil`: the platform's own default.
    func textInputTraits(secure: Bool, plain: Bool) -> TextInputTraits {
        var traits = TextInputTraits()
        traits.keyboardType = keyboardType
        traits.submitLabel = submitLabel
        traits.autocapitalization = textInputAutocapitalization
        traits.autocorrectionDisabled = autocorrectionDisabledOverride
        traits.isSecure = secure
        traits.isPlain = plain
        return traits
    }
}
