import Foundation
import MetalUICore
import MetalUIPlatform
@testable import MetalUI
import MetalUITesting
import Testing

// iOS stage 2, Task 7 (`UT-E`, record 518): a finger on text. A headless window that hosts text input (`Options.hostsTextInput`)
// stands for iOS. The tap rule is probe `IOS-P1`'s; the slop, the coast and the deceleration are stage 1's. Each test names the
// mutation that reddens it.

@MainActor private final class Model {
    var line = "hello wonderful world"
    var long = (1...40).map { "line \($0)" }.joined(separator: "\n")
    var short = "one\ntwo"
    var pressed = 0
}

@MainActor private func binding(_ get: @escaping @MainActor () -> String, _ set: @escaping @MainActor (String) -> Void) -> Binding<String> {
    Binding(get: get, set: set)
}

/// A hosted (or not) window with a field, a button under it and an editor (long text, 100 points high) beside them.
@MainActor private func window(_ model: Model, hosted: Bool = true, menu: Bool = false) throws -> TestWindow {
    let w = try harnessWindow(size: sz(300, 260), options: .init(presentsMenusNatively: false, accessibilityClientActive: false,
                                                                 hostsTextInput: hosted)) {
        VStack(spacing: 0) {
            if menu {
                TextField("A", text: binding({ model.line }, { model.line = $0 })).contextMenu { Button("Copy") {} }
                    .frame(width: Pixels(300), height: Pixels(30))
            } else {
                TextField("A", text: binding({ model.line }, { model.line = $0 })).frame(width: Pixels(300), height: Pixels(30))
            }
            Button("Go") { model.pressed += 1 }.frame(width: Pixels(300), height: Pixels(30))
            TextEditor("E", text: binding({ model.long }, { model.long = $0 })).frame(width: Pixels(300), height: Pixels(100))
        }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func fieldBox(_ w: TestWindow, editor: Bool = false) throws -> Hitbox {
    try #require(w.window.lastHitboxes.last { box in
        guard let target = box.handlers.textInput else { return false }
        return (target.lines != nil) == editor
    })
}

/// The window x of boundary `i` of the single-line field.
@MainActor private func caretX(_ w: TestWindow, _ i: Int) throws -> Float {
    let target = try #require(try fieldBox(w).handlers.textInput)
    return Float(target.originX + target.caretOffsets[i])
}

@MainActor private func caret(_ w: TestWindow, _ box: Hitbox) -> (Int, Int) {
    let state = w.window.editState(box.id)
    return (state.anchor, state.head)
}

/// A finger from `from` to `to` in `steps` moves, `dt` seconds apart, lifted at the end.
@MainActor private func swipe(_ w: TestWindow, from: Point<Pixels>, to: Point<Pixels>, steps: Int = 6, dt: Double = 0.016, lift: Bool = true) {
    w.touchDown(at: from)
    for step in 1...steps {
        let f = Float(step) / Float(steps)
        w.advance(by: dt)
        w.touchMove(to: pt(from.x.value + (to.x.value - from.x.value) * f, from.y.value + (to.y.value - from.y.value) * f))
    }
    if lift { w.touchUp(at: to) }
}

// MARK: The tap

/// **A tap in a word puts the caret where `IOS-P1` says**: the start when the tap is within 2.0 points of the third boundary, else
/// the end; the first half of the space after a word is that word's, the rest the next word's; past the text is the end. Mutation:
/// drop `textHostOwnsPress` (the core presses: the nearest boundary), or the rule for `TextTapCaret.boundary` (the nearest).
@Test @MainActor func aTapOnAnUnfocusedFieldPutsTheCaretByUIKitsRule() throws {
    let model = Model()
    let box0 = try fieldBox(try window(model))
    let y = box0.bounds.origin.y.value + 15
    // (x of the tap, the caret expected): hello 0..5, wonderful 6..15, world 16..21.
    func cases(_ w: TestWindow) throws -> [(Float, Int, String)] {
        [(try caretX(w, 8) + 1.0, 6, "wonderful, inside the 2 points of its third boundary"),
         (try caretX(w, 8) + 3.0, 15, "wonderful, past them"),
         (try caretX(w, 2) + 1.0, 0, "hello, near its start"),
         (try caretX(w, 2) + 3.0, 5, "hello, past it"),
         (try caretX(w, 5) + (try caretX(w, 6) - caretX(w, 5)) * 0.25, 5, "the first half of the space after hello"),
         (try caretX(w, 5) + (try caretX(w, 6) - caretX(w, 5)) * 0.75, 6, "the second half: wonderful's start"),
         (try caretX(w, 21) + 40, 21, "past the end")]
    }
    for index in 0..<7 {
        let w = try window(model)
        let (x, expected, name) = try cases(w)[index]
        w.tap(at: pt(x, y))
        let box = try fieldBox(w)
        #expect(w.window.focusedElement == box.id, "\(name): the tap focuses")
        let (anchor, head) = caret(w, box)
        #expect(anchor == expected && head == expected, "\(name): caret \(anchor),\(head), expected \(expected)")
    }
}

/// **A press on text is the host's until the lift**: the finger down focuses nothing, the lift within the slop does. Mutation: drop
/// `textHostOwnsPress` (the core's press focuses at the down).
@Test @MainActor func aFingerDownOnTextFocusesNothingUntilItLifts() throws {
    let w = try window(Model())
    let box = try fieldBox(w)
    let c = pt(box.bounds.origin.x.value + 100, box.bounds.origin.y.value + 15)
    w.window.focus(nil)
    w.touchDown(at: c)
    #expect(w.window.focusedElement == nil, "down: the host's press")
    w.touchUp(at: c)
    #expect(w.window.focusedElement == box.id, "up: focused")
}

/// **A tap on a focused field is UIKit's**: the core moves nothing. Mutation: drop the `focusedElement != id` guard of `textTapped`.
@Test @MainActor func aTapOnAFocusedFieldLeavesItsCaretToUIKit() throws {
    let w = try window(Model())
    let box = try fieldBox(w)
    let y = box.bounds.origin.y.value + 15
    w.tap(at: pt(try caretX(w, 8) + 3.0, y))
    #expect(caret(w, box) == (15, 15))
    w.tap(at: pt(try caretX(w, 2) + 3.0, y))
    #expect(caret(w, box) == (15, 15), "still where the first tap put it: the second is the host's to place")
    #expect(w.window.focusedElement == box.id)
}

/// **A trackpad or mouse press stays MetalUI's** on the same window: it focuses and places the caret at the nearest boundary.
/// Mutation: let `textHostOwnsPress` ignore `inputSource`.
@Test @MainActor func aMouseClickOnAHostedWindowIsStillMetalUIs() throws {
    let w = try window(Model())
    let box = try fieldBox(w)
    w.click(at: pt(try caretX(w, 8) + 3.0, box.bounds.origin.y.value + 15))
    let (anchor, head) = caret(w, box)
    #expect(w.window.focusedElement == box.id && anchor == 8 && head == 8, "nearest boundary: \(anchor),\(head)")
}

/// **A window with no host keeps stage 1's touch selection**: a press focuses at the down and a drag selects. Mutation: make
/// `textHostOwnsPress` and `textHostOwnsDrag` ignore the runtime's absence.
@Test @MainActor func aWindowWithoutAHostSelectsByTouchAsBefore() throws {
    let w = try window(Model(), hosted: false)
    let box = try fieldBox(w)
    let y = box.bounds.origin.y.value + 15
    w.touchDown(at: pt(try caretX(w, 2), y))
    #expect(w.window.focusedElement == box.id, "focused at the down")
    w.touchMove(to: pt(try caretX(w, 12), y))
    w.touchUp(at: pt(try caretX(w, 12), y))
    let (anchor, head) = caret(w, box)
    #expect(anchor == 2 && head == 12, "the drag selected: \(anchor),\(head)")
    #expect(w.window.stateTable.textInput == nil)
}

/// **A tap on a `Button` beside a field presses the button** and leaves the field alone. Mutation: `textHostOwnsPress` answering
/// `true` for every target.
@Test @MainActor func aTapOnAButtonBesideAFieldPressesTheButton() throws {
    let model = Model()
    let w = try window(model)
    let f = try #require(w.window.lastHitboxes.last { $0.handlers.onClick != nil }).bounds
    w.tap(at: pt(f.origin.x.value + f.size.width.value / 2, f.origin.y.value + f.size.height.value / 2))
    #expect(model.pressed == 1)
    #expect(w.window.focusedElement != (try fieldBox(w)).id)
}

// MARK: A long press

/// **A long press on text opens no context menu, and still does elsewhere.** Mutation: drop `!session.onText` from the long press's
/// arming.
@Test @MainActor func aLongPressInTextOpensNoMenuAndStillDoesOnAButton() throws {
    let w = try window(Model(), menu: true)
    let box = try fieldBox(w)
    w.longPress(at: pt(box.bounds.origin.x.value + 100, box.bounds.origin.y.value + 15))
    #expect(w.window.menuSession == nil && w.platformWindow.presentedMenus.isEmpty, "no menu over text")
    let plain = try window(Model(), hosted: false, menu: true)
    let b2 = try fieldBox(plain)
    plain.longPress(at: pt(b2.bounds.origin.x.value + 100, b2.bounds.origin.y.value + 15))
    #expect(plain.window.menuSession != nil || !plain.platformWindow.presentedMenus.isEmpty, "a window with no host keeps the menu")
}

// MARK: Scrolling

/// The page scroller the window is inside, and its offset.
@MainActor private func pageOffset(_ w: TestWindow) -> Double {
    guard let box = w.window.lastHitboxes.last(where: { $0.scroll != nil && $0.handlers.textInput == nil }) else { return -1 }
    return w.window.stateTable.stored(box.id, as: ScrollState.self)?.offset ?? 0
}

/// **A drag on an editor with room scrolls the editor, content following the finger, and selects nothing.** Mutation: flip the
/// sign of the event's delta (the editor scrolls the other way).
@Test @MainActor func aDragInAnEditorWithRoomScrollsTheEditor() throws {
    let w = try window(Model())
    let editor = try fieldBox(w, editor: true)
    w.window.focus(editor.id)
    w.tick()
    let before = caret(w, editor)
    let x = editor.bounds.origin.x.value + 100, y = editor.bounds.origin.y.value + 80
    swipe(w, from: pt(x, y), to: pt(x, y - 60), lift: false)
    let up = w.window.editState(editor.id).scrollY
    #expect(up > 40, "a finger up moves the text up: scrollY \(up)")
    w.touchUp(at: pt(x, y - 60))
    swipe(w, from: pt(x, y - 60), to: pt(x, y - 10), steps: 4, dt: 0.5)   // slow: no coast
    #expect(w.window.editState(editor.id).scrollY < up, "a finger down brings it back")
    #expect(caret(w, editor) == before, "nothing was selected or moved")
    #expect(w.window.focusedElement == editor.id)
}

/// **A drag on an editor with no room scrolls the page** (the editor's short text fits). Mutation: `beginTextTouchScroll` taking
/// text that has no room.
@Test @MainActor func aDragInAnEditorWithoutRoomScrollsThePage() throws {
    let model = Model()
    let w = try harnessWindow(size: sz(300, 200), options: .init(accessibilityClientActive: false, hostsTextInput: true)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                TextEditor("E", text: binding({ model.short }, { model.short = $0 })).frame(width: Pixels(300), height: Pixels(100))
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(300), height: Pixels(600))
            }
        }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    let editor = try fieldBox(w, editor: true)
    swipe(w, from: pt(150, 80), to: pt(150, 20), dt: 0.5)
    #expect(pageOffset(w) > 40, "the page followed: \(pageOffset(w))")
    #expect(w.window.editState(editor.id).scrollY == 0)
    #expect(w.window.focusedElement != editor.id, "a drag is no tap")
}

/// **A swipe over a focused field scrolls its scroller and does not move the caret** (review focus 6). Mutation: drop
/// `textHostOwnsDrag` (the drag selects).
@Test @MainActor func aDragOnAFocusedFieldScrollsItsScroller() throws {
    let model = Model()
    let w = try harnessWindow(size: sz(300, 200), options: .init(accessibilityClientActive: false, hostsTextInput: true)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                TextField("A", text: binding({ model.line }, { model.line = $0 })).frame(width: Pixels(300), height: Pixels(30))
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(300), height: Pixels(600))
            }
        }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    let box = try fieldBox(w)
    w.tap(at: pt(try caretX(w, 21) + 30, box.bounds.origin.y.value + 15))
    #expect(w.window.focusedElement == box.id)
    let before = caret(w, box)
    swipe(w, from: pt(try caretX(w, 4), box.bounds.origin.y.value + 15), to: pt(try caretX(w, 4), box.bounds.origin.y.value - 40), dt: 0.5)
    #expect(pageOffset(w) > 20, "the page scrolled: \(pageOffset(w))")
    #expect(caret(w, box) == before && w.window.focusedElement == box.id, "caret and focus untouched")
    // A drag along the field, with no scroller to take it, selects nothing either.
    swipe(w, from: pt(try caretX(w, 2), box.bounds.origin.y.value + 15 - Float(pageOffset(w))), to: pt(try caretX(w, 12), box.bounds.origin.y.value + 15 - Float(pageOffset(w))))
    #expect(caret(w, box) == before, "no selection by a finger's drag: \(caret(w, box))")
}

/// **A coast decays and stops at the end**: after a flick the text goes on, each tick by less than the one before, and at its end
/// it stops with nothing left to tick. Mutation: send the coast with the glide's offset instead of the difference.
@Test @MainActor func aFlickCoastsAndStopsAtTheEnd() throws {
    let w = try window(Model())
    let editor = try fieldBox(w, editor: true)
    let max = try #require(editor.handlers.textInput).maxScrollY
    let x = editor.bounds.origin.x.value + 100, y = editor.bounds.origin.y.value + 90
    swipe(w, from: pt(x, y), to: pt(x, y - 60), steps: 3, dt: 0.01)   // 6000 points a second
    let lifted = w.window.editState(editor.id).scrollY
    var last = lifted, steps: [Double] = []
    for _ in 0..<40 {
        w.advance(by: 0.05)
        let now = w.window.editState(editor.id).scrollY
        steps.append(now - last)
        last = now
    }
    #expect(last > lifted + 100, "it coasted: \(lifted) to \(last)")
    let moving = steps.filter { $0 > 0.01 }
    #expect(moving.count >= 3 && zip(moving, moving.dropFirst()).allSatisfy { $0 >= $1 }, "each step is smaller: \(steps.prefix(10))")
    #expect(last <= max, "never past the end")
    // An editor long enough to reach its end: the coast stops there and ticks no more.
    let w2 = try window(Model())
    let e2 = try fieldBox(w2, editor: true)
    for _ in 0..<12 { swipe(w2, from: pt(x, y), to: pt(x, y - 60), steps: 3, dt: 0.01); w2.advance(by: 3) }
    #expect(w2.window.editState(e2.id).scrollY == max, "the end")
    #expect(w2.window.stateTable.textInput?.touch?.scroll == nil, "nothing is coasting")
}

/// **A touch on coasting text stops it, and is no tap.** Mutation: `catchTextScroll` answering `false`.
@Test @MainActor func aTouchOnACoastingTextStopsItAndIsNoTap() throws {
    let w = try window(Model())
    let editor = try fieldBox(w, editor: true)
    let x = editor.bounds.origin.x.value + 100, y = editor.bounds.origin.y.value + 90
    swipe(w, from: pt(x, y), to: pt(x, y - 60), steps: 3, dt: 0.01)
    w.advance(by: 0.05)
    let moving = w.window.editState(editor.id).scrollY
    w.touchDown(at: pt(x, y))
    let caught = w.window.editState(editor.id).scrollY
    w.advance(by: 0.2)
    #expect(w.window.editState(editor.id).scrollY == caught, "it stood still after the touch: \(caught) then \(w.window.editState(editor.id).scrollY)")
    #expect(caught >= moving)
    w.touchUp(at: pt(x, y))
    #expect(w.window.focusedElement != editor.id, "the touch that stopped it did not tap it")
    // A touch that lands after it has stopped is a tap.
    w.tap(at: pt(x, y))
    #expect(w.window.focusedElement == editor.id)
}

/// **An unfocused vertical field does not scroll by touch** (the wheel's rule): the drag goes to the page. Mutation: drop the focus
/// test of `textScrollRoom`.
@Test @MainActor func anUnfocusedVerticalFieldPassesTheDragOn() throws {
    let model = Model()
    let w = try harnessWindow(size: sz(300, 200), options: .init(accessibilityClientActive: false, hostsTextInput: true)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                TextField("V", text: binding({ model.long }, { model.long = $0 }), axis: .vertical).lineLimit(1...3)
                    .frame(width: Pixels(300), height: Pixels(60))
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(300), height: Pixels(600))
            }
        }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    w.clearTheFirstDrawSeat()
    let v = try fieldBox(w, editor: true)
    #expect(w.window.focusedElement == nil)
    #expect(try #require(v.handlers.textInput).maxScrollY > 0, "the field has room, so only its focus keeps it from scrolling")
    swipe(w, from: pt(150, 50), to: pt(150, 5), dt: 0.5, lift: false)
    #expect(w.window.stateTable.overscroll?.active != nil, "the page's own touch scroll took the finger, not text and its wheel")
    w.touchUp(at: pt(150, 5))
    #expect(w.window.editState(v.id).scrollY == 0 && pageOffset(w) > 20, "the page took it: \(pageOffset(w))")
}
