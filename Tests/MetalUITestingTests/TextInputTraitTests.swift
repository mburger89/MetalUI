import Foundation
import Observation
import MetalUICore
import MetalUIPlatform
@testable import MetalUI
import MetalUITesting
import Testing

// iOS stage 2, Task 8 (`UT-G`, record 518): the keyboard trait modifiers are environment writes that a hosted field's prepaint
// joins into its target (`TextInputMetrics.traits`) and a client reports. Read through a fake client on a headless window that hosts.

/// A client whose traits are read from the field's target at call time, as the real field client reads them.
@MainActor private final class TraitClient: TextInputClient {
    weak var window: Window?
    let field: GlobalElementID
    init(window: Window, field: GlobalElementID) { self.window = window; self.field = field }
    var traits: TextInputTraits { window?.lastFocusRegistry.textTarget(for: field)?.metrics?.traits ?? TextInputTraits() }
    var elementID: AccessibilityNodeID { AccessibilityNodeID(field) }
    var kind: TextInputKind { .field }
    var length: Int { 0 }
    func text(in range: Range<Int>) -> String { "" }
    var selection: Range<Int> { 0..<0 }
    var markedRange: Range<Int>? { nil }
    func setSelection(_ range: Range<Int>) {}
    func insertText(_ text: String) {}
    func deleteBackward() {}
    func replace(_ range: Range<Int>, with text: String) {}
    func setMarkedText(_ text: String, selected: Range<Int>) {}
    func unmarkText() {}
    var visibleBounds: Bounds<Pixels>? { nil }
    func owns(_ point: Point<Pixels>) -> Bool { false }
    private var zero: Bounds<Pixels> { Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: Size(width: Pixels(0), height: Pixels(0))) }
    func caretRect(at offset: Int) -> Bounds<Pixels> { zero }
    func selectionRects(for range: Range<Int>) -> [TextInputSelectionRect] { [] }
    func boundingRect(for range: Range<Int>) -> Bounds<Pixels> { zero }
    func closestOffset(to point: Point<Pixels>) -> Int { 0 }
    func offset(from offset: Int, moving direction: TextInputDirection, by count: Int) -> Int { offset }
    func characterRange(containing offset: Int) -> Range<Int> { offset..<offset }
    func lineRange(containing offset: Int) -> Range<Int> { 0..<0 }
    func canPerform(_ command: TextInputCommand) -> Bool { false }
    func perform(_ command: TextInputCommand) {}
    func endEditing() {}
}

@MainActor @Observable private final class TraitModel { var type = KeyboardType.URL }

@MainActor private func hosted<Root: Element>(_ model: TraitModel = TraitModel(), height: Float = 150, _ content: @escaping @MainActor () -> Root) throws -> TestWindow {
    let w = try harnessWindow(size: sz(300, height), options: .init(accessibilityClientActive: false, hostsTextInput: true), content)
    w.window.stateTable.textInput?.testingClientFactory = { [weak w] id, _ in w.map { TraitClient(window: $0.window, field: id) } }
    return w
}

/// The traits the field at `point` asks for once it has the focus.
@MainActor private func traits(_ w: TestWindow, at point: Point<Pixels>) -> TextInputTraits {
    w.click(at: point)
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    guard let id = w.window.focusedElement, let traits = w.window.lastFocusRegistry.textTarget(for: id)?.metrics?.traits else { return TextInputTraits() }
    return traits
}

/// Each modifier reaches the traits as probe `P10` found it on SwiftUI's own fields. **Mutation:** drop one key from the join in
/// `textInputTraits(secure:plain:)` (each of the four reddens its own line below).
@Test @MainActor func eachModifierReachesTheFieldsTraits() throws {
    let w = try hosted {
        VStack(spacing: 0) {
            TextField("a", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30)).keyboardType(.emailAddress)
            TextField("b", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30)).submitLabel(.search)
            TextField("c", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30)).textInputAutocapitalization(.words)
            TextField("d", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30)).autocorrectionDisabled()
            TextField("e", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30))
        }
    }
    #expect(traits(w, at: pt(100, 15)).keyboardType == .emailAddress)
    #expect(traits(w, at: pt(100, 45)).submitLabel == .search)
    #expect(traits(w, at: pt(100, 75)).autocapitalization == .words)
    #expect(traits(w, at: pt(100, 105)).autocorrectionDisabled == true)
    var plain = TextInputTraits()
    plain.autocapitalization = .sentences
    #expect(traits(w, at: pt(100, 135)) == plain, "a field none of them wraps asks for SwiftUI's own defaults (probe `IOS-P10`): sentences")
}

@Test @MainActor func theNearestWriterWinsAndANilCapitalizationOverridesAnOuterOne() throws {
    let w = try hosted(height: 60) {
        VStack(spacing: 0) {
            TextField("a", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30)).keyboardType(.numberPad)
            TextField("b", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30)).textInputAutocapitalization(nil)
        }
        .keyboardType(.URL).textInputAutocapitalization(.characters).autocorrectionDisabled(false).autocorrectionDisabled()
    }
    let a = traits(w, at: pt(100, 15))
    #expect(a.keyboardType == .numberPad && a.autocapitalization == .characters && a.autocorrectionDisabled == false, "\(a)")
    let b = traits(w, at: pt(100, 45))
    #expect(b.keyboardType == .URL && b.autocapitalization == nil, "an inner nil is the platform's: \(b)")
}

@Test @MainActor func aSecureFieldIsSecureAndACodeViewIsPlain() throws {
    let buffer = CodeBuffer("x\n")
    let w = try hosted(height: 90) {
        VStack(spacing: 0) {
            SecureField("p", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30))
            CodeView(buffer: buffer, decorations: CodeDecorations(buffer: buffer)).font(size: 12).frame(width: Pixels(300), height: Pixels(60))
        }
    }
    #expect(traits(w, at: pt(100, 15)).isSecure)
    #expect(traits(w, at: pt(100, 60)).isPlain)
}

/// **Mutation:** the fake client's snapshot ignores `traits` (drop `.traits` from `TextInputSnapshot.changes`), or the join ignores the key.
@Test @MainActor func aChangeWhileFocusedSendsTraits() throws {
    let model = TraitModel()
    let w = try hosted(model, height: 30) {
        VStack(spacing: 0) { TextField("a", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30)).keyboardType(model.type) }
    }
    _ = traits(w, at: pt(100, 15))
    let before = w.platformWindow.textInputChanges.count
    model.type = .decimalPad
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    #expect(w.platformWindow.textInputChanges.dropFirst(before).contains(.traits), "\(w.platformWindow.textInputChanges)")
    let focused = try #require(w.window.focusedElement)
    #expect(w.window.lastFocusRegistry.textTarget(for: focused)?.metrics?.traits.keyboardType == .decimalPad)
}

/// A window that hosts nothing never reads the keys: the modifiers cost no element request and a field's frame the same.
@Test @MainActor func aTreeWithTheModifiersAsksTheSameElementRequestsAsOneWithout() async throws {
    func requests(_ wrapped: Bool) async throws -> Int {
        let w = try harnessWindow(size: sz(300, 100)) {
            VStack(spacing: 0) {
                if wrapped {
                    TextField("a", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30)).keyboardType(.URL).submitLabel(.go)
                } else {
                    TextField("a", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30))
                }
            }
        }
        try await w.runUntilIdle()
        w.click(at: pt(100, 15))
        try await w.runUntilIdle()
        w.resetFrameWork()
        w.typeText("x")
        try await w.runUntilIdle()
        return w.frameWork.reduce(FrameWork(), +).elementRequests
    }
    let with = try await requests(true), without = try await requests(false)
    #expect(with == without, "\(with) against \(without)")
}

// MARK: Defaults (probe `IOS-P10`, `P10`)

/// **A plain `TextField` capitalizes sentences, and writing `nil` asks for the platform's default instead; `.characters` is all
/// characters** (`P10`: `textInputAutocapitalization(.sentences)` equals the base, `.characters` is `allCharacters`). Mutation: the key's
/// default back to `nil`.
@Test @MainActor func aPlainFieldCapitalizesSentencesAndTheModifierOverridesIt() throws {
    let w = try hosted(height: 90) {
        VStack(spacing: 0) {
            TextField("a", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30))
            TextField("b", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30)).textInputAutocapitalization(.characters)
            TextField("c", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30)).textInputAutocapitalization(nil)
        }
    }
    #expect(traits(w, at: pt(100, 15)).autocapitalization == .sentences)
    #expect(traits(w, at: pt(100, 45)).autocapitalization == .characters)
    #expect(traits(w, at: pt(100, 75)).autocapitalization == nil)
}

/// **`autocorrectionDisabled(false)` is autocorrection yes, not the default** (`P10`: `autocorrectionType` yes against default), and
/// `true` is no. Mutation: write `nil` for `false` in `textInputTraits`.
@Test @MainActor func autocorrectionDisabledFalseIsNotTheDefault() throws {
    let w = try hosted(height: 90) {
        VStack(spacing: 0) {
            TextField("a", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30))
            TextField("b", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30)).autocorrectionDisabled(false)
            TextField("c", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30)).autocorrectionDisabled(true)
        }
    }
    #expect(traits(w, at: pt(100, 15)).autocorrectionDisabled == nil)
    #expect(traits(w, at: pt(100, 45)).autocorrectionDisabled == false)
    #expect(traits(w, at: pt(100, 75)).autocorrectionDisabled == true)
}

/// **A `SecureField` turns spell checking, smart quotes, smart dashes, smart insert and delete and inline prediction off, and the
/// modifiers still apply on top of it** (`P10`); a plain field leaves each on. Mutation: drop one of the five from the secure branch
/// (each of the five lines below reddens).
@Test @MainActor func aSecureFieldTurnsOffTheSmartTraits() throws {
    let w = try hosted(height: 90) {
        VStack(spacing: 0) {
            SecureField("p", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30))
            TextField("t", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30))
            SecureField("q", text: .constant("x")).frame(width: Pixels(300), height: Pixels(30))
                .textInputAutocapitalization(.words).autocorrectionDisabled(false)
        }
    }
    let secure = traits(w, at: pt(100, 15))
    #expect(secure.isSecure && secure.spellCheckingDisabled, "spell checking")
    #expect(secure.smartQuotesDisabled, "smart quotes")
    #expect(secure.smartDashesDisabled, "smart dashes")
    #expect(secure.smartInsertDeleteDisabled, "smart insert and delete")
    #expect(secure.inlinePredictionDisabled, "inline prediction")
    let text = traits(w, at: pt(100, 45))
    #expect(!text.spellCheckingDisabled && !text.smartQuotesDisabled && !text.smartDashesDisabled
            && !text.smartInsertDeleteDisabled && !text.inlinePredictionDisabled, "a plain field keeps them on: \(text)")
    let layered = traits(w, at: pt(100, 75))
    #expect(layered.autocapitalization == .words && layered.autocorrectionDisabled == false && layered.spellCheckingDisabled, "\(layered)")
}
