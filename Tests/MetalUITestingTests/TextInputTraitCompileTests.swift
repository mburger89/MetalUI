import MetalUI
import MetalUIPlatform
import Testing

// iOS stage 2, Task 8 (`UT-G`): the trait modifiers compile from a plain import (no `@testable`) on a desktop.
@MainActor private func compiles() -> some ElementGroup {
    TextField("a", text: .constant("x"))
        .keyboardType(.asciiCapableNumberPad)
        .submitLabel(.continue)
        .textInputAutocapitalization(.sentences)
        .autocorrectionDisabled()
        .scrollDismissesKeyboard(.interactively)
}

@Test func theTraitModifiersCompileFromAPlainImport() {
    _ = ScrollDismissesKeyboardMode.never
    _ = ScrollDismissesKeyboardMode.automatic
    _ = ScrollDismissesKeyboardMode.immediately
}
