import Foundation
import MetalUICore
import MetalUIPlatform
@testable import MetalUI
import MetalUITesting
import Testing

// iOS stage 2, Task 10 (`UT-I`, record 520): reveal and dismissal on a headless window that hosts text input
// (`Options.hostsTextInput`) standing for iOS. The rules are the probes' (`IOS-P4`, `P5`, `P7`, `P8`); each test names the mutation that
// reddens it. A client here is a fake: its caret rect is the focused field's box, so the field's frame and the caret agree.

/// A one-line client whose caret rect is read from the window's last frame.
@MainActor private final class RevealClient: TextInputClient {
    weak var window: Window?
    let field: GlobalElementID
    var caret: (() -> Bounds<Pixels>?)?
    init(window: Window, field: GlobalElementID) {
        self.window = window
        self.field = field
    }
    var elementID: AccessibilityNodeID { AccessibilityNodeID(field) }
    var kind: TextInputKind { .field }
    var traits = TextInputTraits()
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
    func caretRect(at offset: Int) -> Bounds<Pixels> {
        if let rect = caret?() { return rect }
        guard let window, let box = window.lastHitboxes.last(where: { $0.id == field && $0.handlers.textInput != nil }) else {
            return Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: Size(width: Pixels(0), height: Pixels(0)))
        }
        return Bounds(origin: Point(x: box.bounds.origin.x, y: box.bounds.origin.y + Pixels(15)), size: Size(width: Pixels(2), height: Pixels(20)))
    }
    func selectionRects(for range: Range<Int>) -> [TextInputSelectionRect] { [] }
    func boundingRect(for range: Range<Int>) -> Bounds<Pixels> { caretRect(at: 0) }
    func closestOffset(to point: Point<Pixels>) -> Int { 0 }
    func offset(from offset: Int, moving direction: TextInputDirection, by count: Int) -> Int { offset }
    func characterRange(containing offset: Int) -> Range<Int> { offset..<offset }
    func lineRange(containing offset: Int) -> Range<Int> { 0..<0 }
    func canPerform(_ command: TextInputCommand) -> Bool { false }
    func perform(_ command: TextInputCommand) {}
    func endEditing() {}
}

@MainActor private final class Model {
    var rows = (0..<20).map { _ in "" }
    var editor = ""
    var vertical = ""
    var text = ""
    var other = ""
    var submits = 0
    var submitAction: (@MainActor () -> Void)?
}

@MainActor private func binding(_ get: @escaping @MainActor () -> String, _ set: @escaping @MainActor (String) -> Void) -> Binding<String> {
    Binding(get: get, set: set)
}

private let keyboard = KeyboardOverlap(height: Pixels(200), isMoving: false)

/// Twenty 50-point fields in a scroller, in a 300 x 400 window.
@MainActor private func rowsWindow(_ model: Model, hosted: Bool = true) throws -> TestWindow {
    let w = try harnessWindow(size: sz(300, 400), options: .init(accessibilityClientActive: false, hostsTextInput: hosted)) {
        ScrollView {
            VStack(spacing: Pixels(0)) {
                ForEach(0..<20, id: \.self) { i in
                    TextField("r\(i)", text: binding({ model.rows[i] }, { model.rows[i] = $0 })).frame(width: Pixels(300), height: Pixels(50))
                }
            }
        }
    }
    w.window.testingDisablesScrollThumb = true
    install(w)
    return w
}

@MainActor private func install(_ w: TestWindow) {
    w.window.stateTable.textInput?.testingClientFactory = { [weak w] id, _ in w.map { RevealClient(window: $0.window, field: id) } }
}

@MainActor private func settle(_ w: TestWindow, frames: Int = 40) {
    for _ in 0..<frames { w.advance(by: 1.0 / 60.0) }
}

@MainActor private func scroller(_ w: TestWindow) throws -> Hitbox {
    try #require(w.window.lastHitboxes.first { $0.scroll == .vertical && $0.scrollTakes.contains(.vertical) })
}

@MainActor private func scrollState(_ w: TestWindow, of box: Hitbox? = nil) -> ScrollState? {
    guard let box = box ?? w.window.lastHitboxes.first(where: { $0.scroll == .vertical && $0.scrollTakes.contains(.vertical) }) else { return nil }
    return w.window.stateTable.stored(box.id, as: ScrollState.self)
}

@MainActor private func offset(_ w: TestWindow, of box: Hitbox? = nil) -> Double { scrollState(w, of: box)?.offset ?? 0 }

/// The focused field's box.
@MainActor private func focusedBox(_ w: TestWindow) throws -> Hitbox {
    let id = try #require(w.window.focusedElement)
    return try #require(w.window.lastHitboxes.last { $0.id == id && $0.handlers.textInput != nil })
}

/// Focuses the row with `index` by a click at its natural place (the window scrolled to the top), then raises the keyboard.
@MainActor private func focusRow(_ w: TestWindow, _ index: Int, keyboardUp: Bool = true) {
    w.click(at: pt(150, Float(index) * 50 + 25))
    settle(w, frames: 3)
    if keyboardUp { w.platformWindow.setKeyboardOverlap(keyboard) }
}

// MARK: Reveal

/// **A field behind the keyboard scrolls to sit 112 points above its top** (`IOS-P7`, row 10): the keyboard's top is at 200, row 6
/// would be at 300..350, and ends at 88 bottom. Mutations: reveal the caret only (`revealDelta` with the field branch removed: the
/// caret, 15 points into the row, lands at the keyboard's top, 112 points off), or drop `marginAboveKeyboard`.
@Test @MainActor func aFieldBehindTheKeyboardLandsOneHundredTwelvePointsAboveItsTop() throws {
    let w = try rowsWindow(Model())
    w.click(at: pt(150, 25))
    settle(w, frames: 3)
    w.window.focus(try #require(w.window.lastHitboxes.first { $0.handlers.textInput != nil && $0.bounds.origin.y.value > 290 }).id)
    settle(w, frames: 3)
    w.platformWindow.setKeyboardOverlap(keyboard)
    settle(w)
    let box = try focusedBox(w)
    #expect(abs(Double(box.bounds.maxY.value) - 88) < 1.5, "the row's bottom is \(box.bounds.maxY.value), expected 88")
    #expect(offset(w) > 200, "scrolled by \(offset(w))")
}

/// **The reveal agrees with the keyboard as a safe area** (`UT-H` with `UT-I`): the scroller either ignores the keyboard region and
/// runs behind it, or ends at the keyboard's top, and in both the field lands 112 points above the keyboard's top, not 224 (the margin
/// taken twice) and not under it. The window has a 34-point bottom inset, as a phone has. Mutations: `viewBottom` ignores the keyboard
/// (the `min` in `revealDelta` is dropped: the ignoring scroller reveals nothing), or `keyboardTop` is taken from the scroller's own
/// bottom less the overlap (the margin doubles for the scroller that ends at the keyboard).
@Test(arguments: [false, true]) @MainActor func aRevealLandsOneHundredTwelveAboveTheKeyboardWhetherOrNotTheScrollerIgnoresIt(ignores: Bool) throws {
    let w = try harnessWindow(size: sz(300, 400), options: .init(accessibilityClientActive: false, hostsTextInput: true)) {
        VStack(spacing: Pixels(0)) { RevealArm(ignores: ignores) }
    }
    w.setSafeAreaInsets(Edges(top: Pixels(0), right: Pixels(0), bottom: Pixels(34), left: Pixels(0)))
    w.window.testingDisablesScrollThumb = true
    install(w)
    settle(w, frames: 3)
    w.window.focus(try #require(w.window.lastHitboxes.first { $0.handlers.textInput != nil && $0.bounds.origin.y.value > 290 }).id)
    settle(w, frames: 3)
    w.platformWindow.setKeyboardOverlap(keyboard)
    settle(w)
    let region = try scroller(w)
    let bottom = Double(region.bounds.maxY.value)
    #expect(ignores ? bottom > 300 : abs(bottom - 200) < 1.5, "ignores \(ignores): the scroller ends at \(bottom)")
    let box = try focusedBox(w)
    #expect(abs(Double(box.bounds.maxY.value) - 88) < 1.5, "ignores \(ignores): the row's bottom is \(box.bounds.maxY.value), expected 88")
}

private struct RevealArm: Component {
    let ignores: Bool
    var content: some ElementGroup {
        ProposalScrollView {
            VStack(spacing: Pixels(0)) {
                ForEach(0..<20, id: \.self) { i in
                    TextField("r\(i)", text: Binding<String>(get: { "" }, set: { _ in })).frame(width: Pixels(300), height: Pixels(50))
                }
            }
        }.ignoresSafeArea(ignores ? .keyboard : [])
    }
}

/// **A field already above the keyboard scrolls nothing** (`IOS-P7`, row 3). Mutation: serve every request (drop the `return 0` for a
/// visible field, so the field is moved to the line).
@Test @MainActor func aFieldAlreadyAboveTheKeyboardScrollsNothing() throws {
    let w = try rowsWindow(Model())
    focusRow(w, 1)
    settle(w)
    #expect(offset(w) == 0)
    #expect(scrollState(w)?.glide == nil)
}

/// **A field above the viewport lands at its top** (`IOS-P7`, row 5 from below). Mutation: always align to the keyboard.
@Test @MainActor func aFieldAboveTheViewportLandsAtItsTop() throws {
    let w = try rowsWindow(Model())
    focusRow(w, 1, keyboardUp: false)
    w.scroll(at: pt(150, 100), byDeltaX: 0, deltaY: -150)
    settle(w, frames: 3)
    let before = offset(w)
    #expect(before > 100)
    w.window.focus(try focusedBox(w).id)   // the same field: its frame is above the viewport now
    w.window.noteTextReveal(.focusMoved)
    settle(w)
    let box = try focusedBox(w)
    #expect(abs(Double(box.bounds.minY.value)) < 1.5, "the row's top is \(box.bounds.minY.value)")
}

/// **The content's end limits it** (`IOS-P7`, row 25): the last row cannot reach the line, and the reveal stops where the content ends
/// instead of asking again every frame. Mutation: drop the "moved nothing" check (the request never settles).
@Test @MainActor func aFieldAtTheEndOfTheContentStopsWhereItEnds() throws {
    let w = try rowsWindow(Model())
    w.scroll(at: pt(150, 100), byDeltaX: 0, deltaY: -10_000)
    settle(w, frames: 3)
    w.window.focus(try #require(w.window.lastHitboxes.last { $0.handlers.textInput != nil }).id)
    settle(w, frames: 3)
    w.platformWindow.setKeyboardOverlap(keyboard)
    settle(w, frames: 60)
    #expect(w.window.stateTable.textInput?.reveal?.pending == false)
    settle(w, frames: 10)   // the last frames of the glide
    let drawn = w.window.framesDrawn
    settle(w, frames: 30)
    #expect(w.window.framesDrawn == drawn, "no frame after it settled")
}

/// **No idle wake-up after it settles.** Mutation: `setNeedsRedraw()` in the settled branch of `advanceTextReveal`.
@Test @MainActor func aSettledRevealDrawsNoFrames() throws {
    let w = try rowsWindow(Model())
    w.window.focus(try #require(w.window.lastHitboxes.first { $0.handlers.textInput != nil && $0.bounds.origin.y.value > 290 }).id)
    settle(w, frames: 3)
    w.platformWindow.setKeyboardOverlap(keyboard)
    settle(w, frames: 60)
    settle(w, frames: 10)   // the last frames of the glide
    let drawn = w.window.framesDrawn
    settle(w, frames: 60)
    #expect(w.window.framesDrawn == drawn)
    #expect(!w.window.needsRedraw)
}

/// **While the keyboard moves the offset follows it, step by step** (`UT-I`): the field is moved as the keyboard rises, in no glide.
/// Mutation: always glide.
@Test @MainActor func theOffsetFollowsAMovingKeyboardWithoutAGlide() throws {
    let w = try rowsWindow(Model())
    w.window.focus(try #require(w.window.lastHitboxes.first { $0.handlers.textInput != nil && $0.bounds.origin.y.value > 290 }).id)
    settle(w, frames: 3)
    var heights: [Double] = []
    for step in 1...6 {
        w.platformWindow.setKeyboardOverlap(KeyboardOverlap(height: Pixels(Float(step) * 33), isMoving: step < 6))
        w.advance(by: 1.0 / 60.0)
        w.advance(by: 1.0 / 60.0)
        let state = try #require(scrollState(w))
        if step < 6 { #expect(state.glide == nil, "step \(step) wrote no glide") }
        heights.append(state.offset)
    }
    #expect(heights == heights.sorted() && (heights.last ?? 0) > (heights.first ?? 0), "\(heights)")
}

/// **The innermost scroller scrolls, the outer one stays.** Mutation: take the outermost.
@Test @MainActor func theInnermostScrollerRevealsTheField() throws {
    let model = Model()
    let w = try harnessWindow(size: sz(300, 400), options: .init(accessibilityClientActive: false, hostsTextInput: true)) {
        ScrollView {
            VStack(spacing: Pixels(0)) {
                ScrollView {
                    VStack(spacing: Pixels(0)) {
                        ForEach(0..<10, id: \.self) { i in
                            TextField("r\(i)", text: binding({ model.rows[i] }, { model.rows[i] = $0 })).frame(width: Pixels(300), height: Pixels(50))
                        }
                    }
                }.frame(width: Pixels(300), height: Pixels(300))
                Color.clear.frame(width: Pixels(300), height: Pixels(600))
            }
        }
    }
    install(w)
    settle(w, frames: 3)
    let boxes = w.window.lastHitboxes.filter { $0.scroll == .vertical && $0.scrollTakes.contains(.vertical) }
    let outer = try #require(boxes.first), inner = try #require(boxes.last)
    #expect(outer.id != inner.id)
    w.window.focus(try #require(w.window.lastHitboxes.last { $0.handlers.textInput != nil && $0.bounds.origin.y.value > 240 }).id)
    settle(w, frames: 3)
    w.platformWindow.setKeyboardOverlap(keyboard)
    settle(w)
    #expect(offset(w, of: inner) > 50, "the inner scroller moved \(offset(w, of: inner))")
    #expect(offset(w, of: outer) == 0, "the outer one did not")
}

/// **A field taller than the room reveals the caret line instead** (`IOS-P7`, tall and vertical): a caret behind the keyboard scrolls by
/// just enough; one in view scrolls nothing. Mutation: always take the field.
@Test @MainActor func aFieldTallerThanTheRoomRevealsTheCaret() throws {
    let model = Model()
    let w = try harnessWindow(size: sz(300, 400), options: .init(accessibilityClientActive: false, hostsTextInput: true)) {
        ScrollView {
            TextEditor("E", text: binding({ model.editor }, { model.editor = $0 })).frame(width: Pixels(300), height: Pixels(800))
        }
    }
    var caretTop: Float = 30
    w.window.stateTable.textInput?.testingClientFactory = { [weak w] id, _ in
        w.map { window in
            let client = RevealClient(window: window.window, field: id)
            client.caret = { Bounds(origin: pt(10, caretTop), size: sz(2, 20)) }
            return client
        }
    }
    w.click(at: pt(150, 20))
    settle(w, frames: 3)
    w.platformWindow.setKeyboardOverlap(keyboard)
    settle(w)
    #expect(offset(w) == 0, "the caret at 30 is above the keyboard's top at 200")
    caretTop = 260
    w.window.noteTextReveal(.caretMoved)
    settle(w)
    #expect(abs(offset(w) - 80) < 1.5, "the caret's bottom 280 moves to 200: \(offset(w))")
}

/// **A finger on the scroller stops the reveal until the next edit or focus change.** Mutation: keep fighting the finger (drop the
/// cancel in `advanceTextReveal`).
@Test @MainActor func aFingerOnTheScrollerCancelsTheReveal() throws {
    let w = try rowsWindow(Model())
    w.window.focus(try #require(w.window.lastHitboxes.first { $0.handlers.textInput != nil && $0.bounds.origin.y.value > 290 }).id)
    settle(w, frames: 3)
    w.platformWindow.setKeyboardOverlap(keyboard)
    w.advance(by: 1.0 / 60.0)
    w.advance(by: 0.05)
    // the finger takes the scroller mid-glide (the reveal asks for 250) and drags it up by 48, then rests; the scroller now ends at the
    // keyboard's top (`UT-H`), so the finger is above 200
    w.touchDown(at: pt(150, 150))
    for step in 1...6 {
        w.advance(by: 0.016)
        w.touchMove(to: pt(150, 150 - Float(step) * 8))
    }
    w.advance(by: 0.3)
    let held = offset(w)
    #expect(held > 20 && held < 100, "the finger moved the scroller: \(held)")
    w.touchUp(at: pt(150, 102))
    settle(w, frames: 120)
    #expect(abs(offset(w) - held) < 5, "the reveal did not take the scroller back: \(offset(w)) after \(held)")
    #expect(w.window.stateTable.textInput?.reveal?.pending == false)
}

/// **A window with no host does nothing.** Mutation: drop the `textInput` guard of `noteTextReveal` (a runtime-less window would crash
/// or write).
@Test @MainActor func anUnhostedWindowRevealsNothing() throws {
    let w = try rowsWindow(Model(), hosted: false)
    #expect(w.window.stateTable.textInput == nil)
    w.window.focus(try #require(w.window.lastHitboxes.first { $0.handlers.textInput != nil && $0.bounds.origin.y.value > 290 }).id)
    settle(w)
    #expect(offset(w) == 0)
}

// MARK: Return

@MainActor private func returnWindow(_ model: Model, hosted: Bool = true, submit: Bool = true, kind: String) throws -> TestWindow {
    let w = try harnessWindow(size: sz(300, 120), options: .init(accessibilityClientActive: false, hostsTextInput: hosted)) {
        VStack(spacing: Pixels(0)) {
            if kind == "vertical" {
                if submit {
                    TextField("A", text: binding({ model.text }, { model.text = $0 }), axis: .vertical).onSubmit { model.submits += 1 }
                        .frame(width: Pixels(300), height: Pixels(60))
                } else {
                    TextField("A", text: binding({ model.text }, { model.text = $0 }), axis: .vertical).frame(width: Pixels(300), height: Pixels(60))
                }
            } else if kind == "editor" {
                TextEditor("A", text: binding({ model.text }, { model.text = $0 })).frame(width: Pixels(300), height: Pixels(60))
            } else {
                if submit {
                    TextField("A", text: binding({ model.text }, { model.text = $0 })).onSubmit {
                        model.submits += 1
                        model.submitAction?()
                    }.frame(width: Pixels(300), height: Pixels(60))
                } else {
                    TextField("A", text: binding({ model.text }, { model.text = $0 })).frame(width: Pixels(300), height: Pixels(60))
                }
            }
            TextField("B", text: binding({ model.other }, { model.other = $0 })).frame(width: Pixels(300), height: Pixels(60))
        }
    }
    install(w)
    return w
}

@MainActor private func hardwareReturn(_ w: TestWindow) { w.typeKey(.return) }

/// A software keyboard's Return reaches the core inside a call the host made.
@MainActor private func softwareReturn(_ w: TestWindow) {
    let runtime = w.window.stateTable.textInput
    runtime?.isServingHost = true
    w.typeKey(.return)
    runtime?.isServingHost = false
}

/// **Return in a single-line field runs `onSubmit` once and resigns it, software or hardware** (`IOS-P4`). Mutation: drop H10's call
/// (`endEditingAfterSubmit`), or run `onSubmit` twice.
@Test(arguments: [false, true]) @MainActor func returnInASingleLineFieldSubmitsOnceAndResigns(software: Bool) throws {
    let model = Model()
    let w = try returnWindow(model, kind: "single")
    w.click(at: pt(150, 30))
    settle(w, frames: 3)
    #expect(w.window.focusedElement != nil)
    if software { softwareReturn(w) } else { hardwareReturn(w) }
    settle(w, frames: 3)
    #expect(model.submits == 1)
    #expect(w.window.focusedElement == nil, "the field resigned")
    #expect(w.platformWindow.textInputClients.last.map { $0 == nil } == true, "and the host was told")
}

/// **With no `onSubmit` Return still resigns** (`IOS-P4` case none), and desktop's unhandled Return keeps its focus. Mutation: return
/// early for a missing `onSubmit` on a hosted window too.
@Test @MainActor func returnWithNoOnSubmitStillResignsAHostedField() throws {
    let w = try returnWindow(Model(), submit: false, kind: "single")
    w.click(at: pt(150, 30))
    settle(w, frames: 3)
    hardwareReturn(w)
    settle(w, frames: 3)
    #expect(w.window.focusedElement == nil)
    let desktop = try returnWindow(Model(), hosted: false, submit: false, kind: "single")
    desktop.click(at: pt(150, 30))
    settle(desktop, frames: 3)
    let focused = desktop.window.focusedElement
    hardwareReturn(desktop)
    #expect(focused != nil && desktop.window.focusedElement == focused, "a desktop field with no onSubmit keeps its focus")
}

/// **An `onSubmit` that moves the focus keeps the keyboard** (`IOS-P4` case move). Mutation: clear a focus `onSubmit` moved (drop the
/// `focusedElement == focusBefore` guard of `endEditingAfterSubmit`).
@Test @MainActor func anOnSubmitThatMovesFocusKeepsIt() throws {
    let model = Model()
    let w = try returnWindow(model, kind: "single")
    w.click(at: pt(150, 30))
    settle(w, frames: 3)
    let first = try #require(w.window.focusedElement)
    let second = try #require(w.window.lastHitboxes.last { $0.handlers.textInput != nil && $0.id != first }).id
    model.submitAction = { w.window.focus(second) }
    hardwareReturn(w)
    settle(w, frames: 3)
    #expect(model.submits == 1)
    #expect(w.window.focusedElement == second, "the submit's focus move stays")
    #expect(w.platformWindow.textInputClients.last.map { $0 != nil } == true, "and the host still has a client")
}

/// **A vertical field: software Return inserts a line break and runs no `onSubmit`; hardware Return inserts nothing, runs `onSubmit` if
/// there is one and ends focus** (`IOS-P5`). Mutation: the mode ignores the host call (`.editor` for both, or `.verticalField` for both).
@Test(arguments: [true, false]) @MainActor func aVerticalFieldsReturnDependsOnTheKey(submit: Bool) throws {
    let model = Model()
    let w = try returnWindow(model, submit: submit, kind: "vertical")
    w.click(at: pt(150, 30))
    settle(w, frames: 3)
    w.typeText("ab")
    softwareReturn(w)
    settle(w, frames: 3)
    #expect(model.text == "ab\n", "software Return is a line break: \(model.text.debugDescription)")
    #expect(model.submits == 0 && w.window.focusedElement != nil)
    hardwareReturn(w)
    settle(w, frames: 3)
    #expect(model.text == "ab\n", "hardware Return inserted nothing: \(model.text.debugDescription)")
    #expect(model.submits == (submit ? 1 : 0))
    #expect(w.window.focusedElement == nil, "and it ended focus")
}

/// **A `TextEditor` takes both Returns as line breaks** (`IOS-P5`). Mutation: `endEditingAfterSubmit` for an editor.
@Test @MainActor func aTextEditorTakesBothReturnsAsLineBreaks() throws {
    let model = Model()
    let w = try returnWindow(model, kind: "editor")
    w.click(at: pt(150, 30))
    settle(w, frames: 3)
    softwareReturn(w)
    hardwareReturn(w)
    settle(w, frames: 3)
    #expect(model.text == "\n\n", "\(model.text.debugDescription)")
    #expect(w.window.focusedElement != nil)
}

/// **Desktop is unchanged**: a vertical field on a window with no host submits on Return, as before. Mutation: take the host check out of
/// `textKeyIsFromTheSoftwareKeyboard` (nothing here changes) and make it true off a host.
@Test @MainActor func aDesktopVerticalFieldStillSubmitsOnReturn() throws {
    let model = Model()
    let w = try returnWindow(model, hosted: false, kind: "vertical")
    w.click(at: pt(150, 30))
    settle(w, frames: 3)
    w.typeText("ab")
    hardwareReturn(w)
    #expect(model.text == "ab" && model.submits == 1)
}

// MARK: Dismissal

@MainActor private func dismissWindow(_ mode: ScrollDismissesKeyboardMode, editor: Bool = false, hosted: Bool = true) throws -> TestWindow {
    let model = Model()
    model.editor = (1...60).map { "line \($0)" }.joined(separator: "\n")
    let w = try harnessWindow(size: sz(300, 400), options: .init(accessibilityClientActive: false, hostsTextInput: hosted)) {
        VStack(spacing: Pixels(0)) {
            if editor {
                TextEditor("E", text: binding({ model.editor }, { model.editor = $0 })).frame(width: Pixels(300), height: Pixels(400))
                    .scrollDismissesKeyboard(mode)
            } else {
                ScrollView {
                    VStack(spacing: Pixels(0)) {
                        ForEach(0..<20, id: \.self) { i in
                            TextField("r\(i)", text: binding({ model.rows[i] }, { model.rows[i] = $0 })).frame(width: Pixels(300), height: Pixels(50))
                        }
                    }
                }.scrollDismissesKeyboard(mode)
            }
        }
    }
    install(w)
    return w
}

/// A finger from `from` to `to`, lifted, over the window: the keyboard's top is at 200.
@MainActor private func drag(_ w: TestWindow, from: Float, to: Float) {
    w.touchDown(at: pt(150, from))
    for step in 1...8 {
        w.advance(by: 0.016)
        w.touchMove(to: pt(150, from + (to - from) * Float(step) / 8))
    }
    w.advance(by: 0.016)
    w.touchUp(at: pt(150, to))
    settle(w, frames: 3)
}

/// **`scrollDismissesKeyboard` per mode and drag** (probe arm `P8`): `.never` and `.automatic` in a scroller of fields never dismiss;
/// `.immediately` on any drag; `.interactively` only when the drag ends over the keyboard (top at 200). Mutations: dismiss
/// `.interactively` at the drag's start (the short drag reddens), ignore the mode (`.never` reddens), treat `.automatic` like
/// `.interactively` (the long drag in a scroller reddens).
@Test(arguments: [
    (ScrollDismissesKeyboardMode.never, false, false), (.automatic, false, false), (.immediately, true, true), (.interactively, false, true)
]) @MainActor func aScrollerDismissesTheKeyboardAsTheProbeSays(mode: ScrollDismissesKeyboardMode, short: Bool, long: Bool) throws {
    // probe arm P8, container scroll
    for (name, to, expected) in [("short", Float(120), short), ("long", Float(350), long)] {
        let w = try dismissWindow(mode)
        w.click(at: pt(150, 30))
        settle(w, frames: 3)
        w.platformWindow.setKeyboardOverlap(keyboard)
        settle(w, frames: 3)
        #expect(w.window.focusedElement != nil)
        drag(w, from: 60, to: to)
        #expect((w.window.focusedElement == nil) == expected, "\(mode.kind) \(name) drag: dismissed \(w.window.focusedElement == nil), expected \(expected)")
    }
}

/// **In a `TextEditor` `.automatic` dismisses on the long drag only** (`IOS-P8`), the others as in a scroller.
@Test(arguments: [
    (ScrollDismissesKeyboardMode.never, false, false), (.automatic, false, true), (.immediately, true, true), (.interactively, false, true)
]) @MainActor func aTextEditorDismissesTheKeyboardAsTheProbeSays(mode: ScrollDismissesKeyboardMode, short: Bool, long: Bool) throws {
    for (name, to, expected) in [("short", Float(120), short), ("long", Float(350), long)] {
        let w = try dismissWindow(mode, editor: true)
        w.click(at: pt(150, 30))
        settle(w, frames: 3)
        w.platformWindow.setKeyboardOverlap(keyboard)
        settle(w, frames: 3)
        #expect(w.window.focusedElement != nil)
        drag(w, from: 60, to: to)
        #expect((w.window.focusedElement == nil) == expected, "editor \(mode.kind) \(name) drag: dismissed \(w.window.focusedElement == nil), expected \(expected)")
    }
}

/// **With no keyboard up nothing is dismissed, and a window with no host reads no mode.** Mutation: drop the `keyboardTop != nil` guard.
@Test @MainActor func aDragWithNoKeyboardOrNoHostDismissesNothing() throws {
    let w = try dismissWindow(.immediately)
    w.click(at: pt(150, 30))
    settle(w, frames: 3)
    drag(w, from: 60, to: 120)
    #expect(w.window.focusedElement != nil, "no keyboard overlap, no dismissal")
    let plain = try dismissWindow(.immediately, hosted: false)
    plain.click(at: pt(150, 30))
    settle(plain, frames: 3)
    drag(plain, from: 60, to: 120)
    #expect(plain.window.stateTable.textInput == nil && plain.window.focusedElement != nil)
}
