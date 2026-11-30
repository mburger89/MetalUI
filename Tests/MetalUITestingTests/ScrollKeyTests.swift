import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIScene
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 456 (`KF-AN`..`KF-AQ`): Page Up and Page Down in a focused single-line `TextField` page the vertical scroller around it, as SwiftUI's do
// (probe `docs/probes/swiftui-scroll-keys.swift`, `SK4`, `SK4b`: `viewport - 20`, instant). Nothing else pages (`SK1`..`SK3b`, `SK5`): not a
// focused scroller, a `Button`, a custom focusable view (even one whose `onKeyPress` ignores the key), a `TextEditor`, a `CodeView`, a `Table`
// or nothing focused; Home, End, Space and Shift-Space never do. Counts and offsets, never time.

private final class KeyText { var text = "" }

@MainActor private func rowsView() -> some ElementGroup {
    ForEach(Array(1..<100), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
}

/// A 200 x 200 `ScrollView` of 2000 points whose first row, 20 points, is a single-line `TextField` (a click on it focuses it).
@MainActor private func fieldWindow(_ model: KeyText, margins: Bool = false) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                TextField("t", text: Binding(get: { model.text }, set: { model.text = $0 })).frame(width: Pixels(200), height: Pixels(20))
                rowsView()
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
    settle(w)
    w.click(at: pt(100, 10))
    return w
}

@MainActor private func settle(_ w: TestWindow, frames: Int = 3) { for _ in 0..<frames { w.tick() } }

@MainActor private func offset(_ w: TestWindow, _ index: Int = 0) throws -> Double {
    let region = try #require(w.window.lastScrollRegions.dropFirst(index).first, "a scroller registered a region")
    return try #require(w.window.stateTable.peek(region.id, as: ScrollState.self)).offset
}

/// **The measured step** (probe `SK4b`): Page Down from a focused field moves a 200 point viewport by 180, then 360, Page Up back to 180 and 0.
/// Mutation: the overlap 10 (the direct call's, 190); Page Up's sign flipped.
@Test @MainActor func pageDownAndPageUpInAFocusedFieldMoveTheScrollerByTheMeasuredStep() throws {
    let w = try fieldWindow(KeyText())
    #expect(w.platformWindow.textInputAreas.last != nil, "the field has the caret")
    w.typeKey(.pageDown)
    #expect(try offset(w) == 180)
    w.typeKey(.pageDown)
    #expect(try offset(w) == 360)
    w.typeKey(.pageUp)
    #expect(try offset(w) == 180)
    w.typeKey(.pageUp)
    w.typeKey(.pageUp)
    #expect(try offset(w) == 0, "Page Up stops at the start")
}

/// **The step is the probe's** (`SK4b`): `viewport - 20` at 100, 200, 400 and 333, never below 1. Mutation: the constant changed.
@Test func thePageStepIsTheMeasuredOne() {
    for (viewport, step) in [(100.0, 80.0), (200, 180), (400, 380), (333, 313), (20, 1), (0, 1)] {
        #expect(ScrollChrome.pageStep(viewport: viewport) == step, "viewport \(viewport)")
    }
}

/// **The field keeps Home, End and Space** (probe `SK4`): the caret moves and a space types; the scroller never moves. Mutation: Home or End mapped
/// to the scroller (the caret stays and the offset moves); Space mapped to a page.
@Test @MainActor func aFocusedFieldKeepsHomeEndAndSpace() throws {
    let model = KeyText()
    let w = try fieldWindow(model)
    w.typeText("ab cd")
    w.typeKey(.home)
    w.typeText("X")
    w.typeKey(.end)
    w.typeText("Y")
    w.typeKey(.space)
    w.typeKey(.space, modifierFlags: .shift)
    #expect(model.text == "Xab cdY  ", "\(model.text.debugDescription)")
    #expect(try offset(w) == 0)
}

@MainActor private final class PosBox {
    var id: Int?
    var writes = 0
    var binding: Binding<Int?> { Binding(get: { self.id }, set: { self.id = $0; self.writes += 1 }) }
}

/// **A key page reports through the committed offset** (`SP-P`, record 452): after Page Down from the field the bound id is the target nearest the
/// leading edge of 180, written once, and settling writes nothing more. Mutation: `setNeedsRedraw` dropped from the stage's claim (the binding stays
/// nil); the key writing `residue` instead of `offset`.
@Test @MainActor func aKeyPageUpdatesTheBoundScrollPositionOnce() throws {
    let box = PosBox()
    let binding = box.binding
    let model = KeyText()
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView(.vertical) {
            VStack(spacing: Pixels(0)) {
                TextField("t", text: Binding(get: { model.text }, set: { model.text = $0 })).frame(width: Pixels(200), height: Pixels(20))
                VStack(spacing: Pixels(0)) {
                    ForEach(0..<1000) { _ in Box().frame(width: Pixels(200), height: Pixels(20)) }
                }.scrollTargetLayout()
            }
        }.scrollPosition(id: binding).frame(width: Pixels(200), height: Pixels(200))
    }
    settle(w, frames: 4)
    w.click(at: pt(100, 10))
    let before = box.writes
    w.typeKey(.pageDown)
    #expect(try offset(w) == 180)
    #expect(box.id == 8, "180 reads row 8 (the field is 20 points above row 0): \(String(describing: box.id))")
    #expect(box.writes == before + 1, "one write")
    settle(w, frames: 20)
    #expect(box.writes == before + 1, "settling writes nothing")
}

private struct Variant { let name: String }

/// **Nothing else pages** (probe `SK2`, `SK3`, `SK3b`, `SK5`): a focused scroller (`.focusable()` on it), a `Button`, a custom focusable view whose
/// `onKeyPress` ignores the key, a `TextEditor`, a `CodeView`, nothing focused: Page Down, Page Up, Home, End, Space and Shift-Space move no
/// scroller and make no scroller lookup, and the keys no control took reach the window's `onInput`. Mutation: the gate dropped (any focus pages).
@Test @MainActor func nothingElsePagesAScroller() throws {
    let text = KeyText()
    text.text = (0..<100).map { "line \($0)" }.joined(separator: "\n")
    let buffer = CodeBuffer(codeText(lines: 120))
    for name in ["focusable scroller", "button", "custom focusable", "text editor", "code view", "nothing"] {
        let w = try harnessWindow(size: sz(300, 300)) { VStack(spacing: 0) {
            let rows = VStack(spacing: 0) {
                switch name {
                case "button": Button("go") {}.frame(width: Pixels(300), height: Pixels(30))
                case "custom focusable":
                    Box().focusable().frame(width: Pixels(300), height: Pixels(30)).onKeyPress(phases: [.down, .repeat]) { _ in .ignored }
                case "text editor":
                    TextEditor(text: Binding(get: { text.text }, set: { text.text = $0 })).frame(width: Pixels(300), height: Pixels(100))
                case "code view":
                    CodeView(buffer: buffer, decorations: CodeDecorations(buffer: buffer)).font(size: 12).showsLineNumbers(false)
                        .codeCaretBlink(.off).frame(width: Pixels(300), height: Pixels(100))
                default: Box().frame(width: Pixels(300), height: Pixels(30))
                }
                ForEach(Array(1..<100), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
            }
            if name == "focusable scroller" {
                ScrollView(.vertical) { rows }.frame(width: Pixels(300), height: Pixels(300)).focusable()
            } else {
                ScrollView(.vertical) { rows }.frame(width: Pixels(300), height: Pixels(300))
            }
        } }
        settle(w)
        w.window.focus(nil)
        if name == "text editor" || name == "code view" { w.click(at: pt(150, 50)) } else if name != "nothing" { w.typeKey(.tab) }
        if name == "nothing" { #expect(w.window.focusedElement == nil) } else { #expect(w.window.focusedElement != nil, "\(name) holds the focus") }
        let lookups = w.window.scrollKeyLookups
        for key in [KeyEquivalent.pageDown, .pageUp, .home, .end, .space] { w.typeKey(key) }
        w.typeKey(.space, modifierFlags: .shift)
        for index in 0..<w.window.lastScrollRegions.count {
            #expect(try offset(w, index) == 0, "\(name): scroller \(index) did not move")
        }
        #expect(w.window.scrollKeyLookups == lookups, "\(name): no lookup")
    }
}

/// **Keys that reach `onInput`:** with a custom focusable focused, the keys no one took are the window's, unchanged. Mutation: the stage claims
/// them whatever the focus.
@Test @MainActor func aKeyNoOneTakesReachesOnInput() throws {
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Box().focusable().frame(width: Pixels(200), height: Pixels(20))
                rowsView()
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
    settle(w)
    if w.window.focusedElement == nil { w.typeKey(.tab) }
    let log = HarnessLog()
    w.window.onInput = { event in if case .keyDown = event { log.add("input") }; return false }
    w.typeKey(.pageDown)
    w.typeKey(.end)
    w.typeKey(.space)
    #expect(log.entries == ["input", "input", "input"])
}

private struct PageUpAction: Action {}

/// **`onKeyPress` and a keymap binding win**, with the field focused: a handled Page Down in the field's `onKeyPress`, and a keymap binding on Page Up,
/// each run and the scroller stays. Mutation: the stage ahead of `dispatchAction` or `dispatchKeyPress`.
@Test @MainActor func anOnKeyPressAndAKeymapBindingWin() throws {
    let log = HarnessLog()
    let model = KeyText()
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                TextField("t", text: Binding(get: { model.text }, set: { model.text = $0 })).frame(width: Pixels(200), height: Pixels(20))
                    .onKeyPress(KeyEquivalent.pageDown) { log.add("press"); return .handled }
                rowsView()
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
    w.window.keymap = Keymap([KeyBinding("pageup", PageUpAction())])
    w.window.onAction = { _ in log.add("action"); return true }
    settle(w)
    w.click(at: pt(100, 10))
    w.typeKey(.pageDown)
    w.typeKey(.pageUp)
    #expect(log.entries == ["press", "action"], "\(log.entries)")
    #expect(try offset(w) == 0)
}

/// **A scroller whose content fits passes the key on** (`XS-E`'s wheel rule): the key reaches `onInput`. Mutation: claimed regardless of `scrollTakes`.
@Test @MainActor func aScrollerWhoseContentFitsPassesTheKeyOn() throws {
    let model = KeyText()
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                TextField("t", text: Binding(get: { model.text }, set: { model.text = $0 })).frame(width: Pixels(200), height: Pixels(20))
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(height: Pixels(100))
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
    settle(w)
    w.click(at: pt(100, 10))
    let log = HarnessLog()
    w.window.onInput = { event in if case .keyDown = event { log.add("input") }; return false }
    w.typeKey(.pageDown)
    #expect(log.entries == ["input"])
}

/// **The innermost vertical scroller takes the key; a horizontal one is skipped.** Mutation: outermost first; the horizontal scroller not skipped.
@Test @MainActor func theInnermostVerticalScrollerTakesTheKey() throws {
    func nested(horizontalInner: Bool) throws -> TestWindow {
        let model = KeyText()
        let field = TextField("t", text: Binding(get: { model.text }, set: { model.text = $0 })).frame(width: Pixels(200), height: Pixels(20))
        let w = try harnessWindow(size: sz(200, 200)) {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    if horizontalInner {
                        ScrollView(.horizontal) {
                            HStack(spacing: 0) {
                                field
                                Color(red: 0.4, green: 0.4, blue: 0.4).frame(width: Pixels(1000), height: Pixels(20))
                            }
                        }.frame(width: Pixels(200), height: Pixels(20))
                    } else {
                        ScrollView(.vertical) {
                            VStack(spacing: 0) {
                                field
                                ForEach(Array(1..<50), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
                            }
                        }.frame(width: Pixels(200), height: Pixels(100))
                    }
                    ForEach(Array(0..<100), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.6, blue: 0.5).frame(height: Pixels(20)) }
                }
            }.frame(width: Pixels(200), height: Pixels(200))
        }
        settle(w)
        w.click(at: pt(100, 10))
        return w
    }
    func offsets(_ w: TestWindow, _ axis: ScrollAxis) throws -> [Double] {
        try w.window.lastScrollRegions.filter { $0.axis == axis }.map { try #require(w.window.stateTable.peek($0.id, as: ScrollState.self)).offset }
    }
    let vertical = try nested(horizontalInner: false)
    vertical.typeKey(.pageDown)
    let both = try offsets(vertical, .vertical)
    #expect(both.sorted() == [0, 80], "only the inner scroller moved (its viewport is 100): \(both)")
    let horizontal = try nested(horizontalInner: true)
    horizontal.typeKey(.pageDown)
    #expect(try offsets(horizontal, .vertical) == [180], "the outer vertical scroller moved")
    #expect(try offsets(horizontal, .horizontal) == [0], "the horizontal scroller was skipped")
}

/// **A key at either end is claimed and moves nothing** (`onInput` never sees it). Mutation: the key passed on at the end.
@Test @MainActor func aKeyAtTheEndIsClaimedAndMovesNothing() throws {
    let w = try fieldWindow(KeyText())
    for _ in 0..<12 { w.typeKey(.pageDown) }
    let end = try offset(w)
    #expect(end == 1800, "the clamp: \(end)")
    let log = HarnessLog()
    w.window.onInput = { event in if case .keyDown = event { log.add("input") }; return false }
    w.typeKey(.pageDown)
    #expect(try offset(w) == 1800 && log.entries.isEmpty, "claimed at the end: \(log.entries)")
    for _ in 0..<12 { w.typeKey(.pageUp) }
    w.typeKey(.pageUp)
    #expect(try offset(w) == 0 && log.entries.isEmpty, "and at the start")
}

@MainActor private final class ProxyKeeper {
    var proxy: ScrollViewProxy?
    func keep(_ proxy: ScrollViewProxy) -> Bool { self.proxy = proxy; return true }
}

/// **A key page ends a running `scrollTo` glide where it stands** (`SP-F`): the base is the glide's value at the key's instant, which is past the last
/// frame's. Mutation: the base is the stored offset.
@Test @MainActor func aKeyPageEndsAnAnimatedScrollToWhereItStands() throws {
    let proxy = ProxyKeeper()
    let model = KeyText()
    let w = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: 0) {
            ScrollViewReader { reader in
                let _: Bool = proxy.keep(reader)
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        TextField("t", text: Binding(get: { model.text }, set: { model.text = $0 })).frame(width: Pixels(200), height: Pixels(20))
                        ForEach(0..<100) { _ in Color(red: 0.5, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
                    }
                }.frame(width: Pixels(200), height: Pixels(200))
            }
        }
    }
    settle(w)
    w.click(at: pt(100, 10))
    withAnimation(.linear(duration: 1)) { proxy.proxy?.scrollTo(80, anchor: .top) }
    w.tick()
    w.advance(by: 0.5)
    let region = try #require(w.window.lastScrollRegions.first)
    let mid = try #require(w.window.stateTable.peek(region.id, as: ScrollState.self))
    let later = w.now + 0.2
    let standing = ScrollChrome.currentOffset(mid, now: later)
    #expect(mid.glide != nil && standing - mid.offset > 100 && standing < 1700, "mid glide: stored \(mid.offset), standing at the key \(standing)")
    w.send(.keyDown(KeyEvent(charactersIgnoringModifiers: TextEditing.pageDown, characters: TextEditing.pageDown, modifiers: [], timestamp: later)))
    let after = try #require(w.window.stateTable.peek(region.id, as: ScrollState.self))
    #expect(after.glide == nil, "the glide ended")
    #expect(after.offset == standing + 180, "paged from where the glide stood at the key (\(standing)): \(after.offset)")
}

/// **A key page shows the indicator** (`lastScrollTime` is the key's timestamp). Mutation: no stamp.
@Test @MainActor func aKeyPageShowsTheIndicator() throws {
    let w = try fieldWindow(KeyText())
    w.advance(by: 2)
    let region = try #require(w.window.lastScrollRegions.first)
    #expect(try #require(w.window.stateTable.peek(region.id, as: ScrollState.self)).lastScrollTime == -.infinity)
    w.typeKey(.pageDown)
    let stamp = try #require(w.window.stateTable.peek(region.id, as: ScrollState.self)).lastScrollTime
    #expect(stamp.isFinite && stamp > 0, "stamped: \(stamp)")
}

/// **Modified page keys are declined** and reach `onInput`: Option-Page Down, Command-Page Up, Control-Page Down, Shift-Page Down. Mutation: the
/// modifier check removed.
@Test @MainActor func modifiedPageKeysAreDeclined() throws {
    let w = try fieldWindow(KeyText())
    let log = HarnessLog()
    w.window.onInput = { event in if case .keyDown(let key) = event { log.add(key.charactersIgnoringModifiers) }; return false }
    w.typeKey(.pageDown, modifierFlags: .option)
    w.typeKey(.pageUp, modifierFlags: .command)
    w.typeKey(.pageDown, modifierFlags: .control)
    w.typeKey(.pageDown, modifierFlags: .shift)
    #expect(try offset(w) == 0)
    #expect(log.entries.count == 4, "\(log.entries)")
}

/// **Key repeats add up with no frame between** (the base is the stored offset the last key left). Mutation: repeats dropped.
@Test @MainActor func repeatedKeysWithoutAFrameBetweenAddUp() throws {
    let w = try fieldWindow(KeyText())
    for _ in 0..<3 {
        let event = KeyEvent(charactersIgnoringModifiers: TextEditing.pageDown, characters: TextEditing.pageDown, modifiers: [], isRepeat: true, timestamp: w.now)
        w.send(.keyDown(event))
    }
    let region = try #require(w.window.lastScrollRegions.first)
    #expect(try #require(w.window.stateTable.peek(region.id, as: ScrollState.self)).offset == 540)
}

/// **A focused `Table` keeps its page keys** (`TBL-O`) and pages no scroller: its rows are revealed, and the stage is never reached (no lookup).
/// Mutation: the gate dropped with the stage before `dispatchKey`.
@Test @MainActor func aFocusedTableKeepsItsPageKeys() async throws {
    let model = TableSel()
    let w = try namedSelectableTable(rows: 200, columns: 3, model: model)
    try await w.runUntilIdle()
    w.click(at: rowPoint(0)); try await w.runUntilIdle()
    let lookups = w.window.scrollKeyLookups
    w.typeKey(.pageDown); try await w.runUntilIdle()
    let region = try #require(w.window.lastScrollRegions.first)
    #expect(try #require(w.window.stateTable.peek(region.id, as: ScrollState.self)).offset > 0, "the table scrolled its own rows")
    #expect(w.window.scrollKeyLookups == lookups, "no lookup")
}
