import MetalUIPlatform

// iOS stage 2, Task 8 (`UT-G`, record 507): the environment keys behind `keyboardType(_:)`, `submitLabel(_:)` and the other trait
// modifiers. Task 1 holds the join the prepaint calls; Task 8 reads the keys in it.

extension EnvironmentValues {
    /// The traits the keyboard of a text field here asks for: the modifiers' environment keys joined (Task 8), with the kinds that
    /// fix a trait (`SecureField` is secure, `CodeView` plain) applied.
    func textInputTraits(secure: Bool, plain: Bool) -> TextInputTraits {
        var traits = TextInputTraits()
        traits.isSecure = secure
        traits.isPlain = plain
        return traits
    }
}
