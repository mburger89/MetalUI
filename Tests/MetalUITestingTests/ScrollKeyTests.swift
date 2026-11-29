import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIScene
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 456 (`KF-AN`..`KF-AQ`): Page Up, Page Down, Home and End scroll a focused vertical scroller, probe `docs/probes/swiftui-scroll-keys.swift`
// (`SK1`..`SK12`). SwiftUI's own ScrollView takes none of them (divergence 254) and no Space (`SK1`..`SK3`). Counts and offsets, never time.

@MainActor final class KeyLog { var inputs: [String] = []; var presses: [String] = []; var texts = "" }

/// A 200 x 200 `ScrollView` of 2000 points whose first row, a focusable `Box`, is the focus the keys come from.
private struct KeyScroller: Component {
    var focusOnScroller = false
    var anchorBottom = false
    var content: some ElementGroup {
        let rows = VStack(spacing: 0) {
            Box().focusable().frame(width: Pixels(200), height: Pixels(20)).accessibilityIdentifier("first")
            ForEach(Array(1..<100), id: \.self) { i in
                Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20))
            }
        }
        if focusOnScroller {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(Array(0..<100), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
                }
            }.frame(width: Pixels(200), height: Pixels(200)).focusable()
        } else if anchorBottom {
            ScrollView(.vertical) { rows }.defaultScrollAnchor(.bottom).frame(width: Pixels(200), height: Pixels(200))
        } else {
            ScrollView(.vertical) { rows }.frame(width: Pixels(200), height: Pixels(200))
        }
    }
}

@MainActor private func scrollWindow(_ root: KeyScroller = KeyScroller(), log: KeyLog? = nil) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 200)) { VStack(spacing: 0) { root } }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func offset(_ w: TestWindow, _ index: Int = 0) throws -> Double {
    let region = try #require(w.window.lastScrollRegions.dropFirst(index).first, "a scroller registered a region")
    return try #require(w.window.stateTable.peek(region.id, as: ScrollState.self)).offset
}

private let pageStep190 = 190.0

@MainActor private func settle(_ w: TestWindow, frames: Int = 3) { for _ in 0..<frames { w.tick() } }

/// **Pages** (probe `SK7`): Page Down moves a 200 point viewport by 190, Page Up back. Mutation: the overlap dropped (200); the sign
/// of Page Up flipped (the second key reads 380).
@Test @MainActor func pageDownAndPageUpMoveAFocusedScrollerByAPage() throws {
    let w = try scrollWindow()
    w.typeKey(.pageDown)
    #expect(try offset(w) == ScrollChrome.pageStep(viewport: 200) && ScrollChrome.pageStep(viewport: 200) == pageStep190)
    w.typeKey(.pageDown)
    #expect(try offset(w) == 380)
    w.typeKey(.pageUp)
    #expect(try offset(w) == 190)
    w.typeKey(.pageUp)
    w.typeKey(.pageUp)
    #expect(try offset(w) == 0, "Page Up stops at the start")
}

/// **Home and End** go to the ends. End stores a number past the content that prepaint clamps and writes back (1800 after the frame,
/// not 1e15), so the next Page Up pages from the end. Under `defaultScrollAnchor(.bottom)` End re-engages the pin and Home releases it.
/// Mutation: End not clamped by prepaint (the stored value stays 1e15); Home ignored.
@Test @MainActor func homeAndEndGoToTheEnds() throws {
    let w = try scrollWindow()
    w.typeKey(.end)
    #expect(try offset(w) == 1800, "clamped and written back")
    w.typeKey(.pageUp)
    #expect(try offset(w) == 1610)
    w.typeKey(.home)
    #expect(try offset(w) == 0)
    let b = try scrollWindow(KeyScroller(anchorBottom: true))
    #expect(try offset(b) == 1800, "the bottom anchor starts at the end")
    b.typeKey(.home)
    settle(b, frames: 5)
    #expect(try offset(b) == 0, "Home releases the pin")
    b.typeKey(.end)
    settle(b, frames: 5)
    #expect(try offset(b) == 1800)
}

/// **Space is not taken** (probe `SK1`..`SK3b`: SwiftUI's focused ScrollView does not page on Space or Shift-Space; the key reached an
/// `onKeyPress` on the focused view and nothing scrolled). Space and Shift-Space reach the window's `onInput`.
/// Mutation: Space mapped to Page Down.
@Test @MainActor func spaceAndShiftSpaceScrollNothing() throws {
    let w = try scrollWindow()
    let log = HarnessLog()
    w.window.onInput = { event in
        if case .keyDown(let key) = event { log.add("\(key.charactersIgnoringModifiers)/\(key.modifiers.contains(.shift))") }
        return false
    }
    w.typeKey(.space)
    w.typeKey(.space, modifierFlags: .shift)
    #expect(try offset(w) == 0)
    #expect(log.entries == [" /false", " /true"], "\(log.entries)")
}

/// A model for the bound id.
@MainActor private final class PosBox {
    var id: Int?
    var writes = 0
    var binding: Binding<Int?> { Binding(get: { self.id }, set: { self.id = $0; self.writes += 1 }) }
}

/// **A key page reports through the committed offset** (`SP-P`, record 452): the bound id becomes the target at the viewport's leading
/// edge after the key's frame, once, and settling writes nothing more. A plain `ScrollView` and a `ProposalScrollView`. Mutation:
/// `setNeedsRedraw` dropped from the stage's claim (the binding stays nil until another frame); the key writing a field other than
/// `ScrollState.offset` (the registry sees no change).
@Test @MainActor func aKeyPageUpdatesTheBoundScrollPositionOnce() throws {
    for proposal in [false, true] {
        let box = PosBox()
        let binding = box.binding
        let w = try harnessWindow(size: sz(200, 200)) {
            VStack(spacing: Pixels(0)) {
                if proposal {
                    ProposalScrollView {
                        LazyVStack(spacing: Pixels(0)) {
                            ForEach(0..<1000) { index in ProposalText("row \(index)").frame(height: Pixels(20)) }
                        }.scrollTargetLayout()
                    }.scrollPosition(id: binding).focusable()
                } else {
                    ScrollView(.vertical) {
                        VStack(spacing: Pixels(0)) {
                            ForEach(0..<1000) { _ in Box().frame(width: Pixels(200), height: Pixels(20)) }
                        }.scrollTargetLayout()
                    }.scrollPosition(id: binding).frame(width: Pixels(200), height: Pixels(200)).focusable()
                }
            }
        }
        settle(w, frames: 4)
        try #require(w.window.focusedElement != nil || { w.typeKey(.tab); return w.window.focusedElement != nil }(), "the scroller holds the focus")
        let before = box.writes
        w.typeKey(.pageDown)
        #expect(try offset(w) == 190, "proposal \(proposal)")
        #expect(box.id == 9, "190 / 20 reads row 9, the target whose leading edge is nearest the viewport's (\(String(describing: box.id)))")
        #expect(box.writes == before + 1, "one write, proposal \(proposal)")
        settle(w, frames: 20)
        #expect(box.writes == before + 1, "settling writes nothing")
    }
}

private final class KeyText { var text = "" }

@MainActor private func fieldWindow(_ model: KeyText) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                TextField("t", text: Binding(get: { model.text }, set: { model.text = $0 })).frame(width: Pixels(200), height: Pixels(24))
                ForEach(Array(1..<100), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
    settle(w)
    return w
}

/// **A focused `TextField` keeps Home and End and types a space** (probe `SK4`); Page Down, which a single-line field declines, pages the
/// enclosing scroller as SwiftUI's does (SK4: the outer offset moved, 180 where the direct step is 190). Mutation: the stage before
/// `dispatchTextKey` (Home scrolls the outer and the caret stays).
@Test @MainActor func aFocusedTextFieldKeepsSpaceHomeAndEnd() throws {
    let model = KeyText()
    let w = try fieldWindow(model)
    w.click(at: pt(100, 12))
    #expect(w.platformWindow.textInputAreas.last != nil, "the field has the caret")
    w.typeText("ab cd")
    #expect(model.text == "ab cd")
    w.typeKey(.home)
    w.typeText("X")
    #expect(model.text == "Xab cd", "Home moved the caret to the start")
    w.typeKey(.end)
    w.typeText("Y")
    #expect(model.text == "Xab cdY", "End moved it to the end")
    w.typeText(" ")
    #expect(model.text == "Xab cdY ", "Space types")
    #expect(try offset(w) == 0, "none of those scrolled the outer scroller")
    w.typeKey(.pageDown)
    #expect(try offset(w) == 190, "a single-line field declines Page Down, which pages the scroller around it (SK4)")
    #expect(model.text == "Xab cdY ", "and types nothing")
}

/// **A `TextEditor` and a `CodeView` keep every scroll key** (probe `SK5`): the editor's own scroll moves, the outer scroller never.
/// Mutation: the stage before the text keys.
@Test @MainActor func aTextEditorAndACodeViewKeepEveryScrollKey() throws {
    let text = KeyText()
    text.text = (0..<100).map { "line \($0)" }.joined(separator: "\n")
    let editor = try harnessWindow(size: sz(200, 400)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                TextEditor(text: Binding(get: { text.text }, set: { text.text = $0 })).frame(width: Pixels(200), height: Pixels(100))
                ForEach(Array(1..<100), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
    settle(editor)
    editor.click(at: pt(100, 50))
    if editor.window.focusedElement == nil { editor.typeKey(.tab) }
    let id = try #require(editor.window.focusedElement)
    for key in [KeyEquivalent.pageDown, .end, .home, .pageDown] {
        editor.typeKey(key)
        #expect(try offset(editor) == 0, "the outer scroller stays for \(key)")
    }
    #expect(editor.window.editState(id).scrollY > 0 || editor.window.editState(id).head > 0, "the editor took the keys")
    let buffer = CodeBuffer(codeText(lines: 120))
    let code = try harnessWindow(size: sz(300, 400)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                CodeView(buffer: buffer, decorations: CodeDecorations(buffer: buffer)).font(size: 12).showsLineNumbers(false)
                    .codeCaretBlink(.off).frame(width: Pixels(300), height: Pixels(150))
                ForEach(Array(1..<100), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
            }
        }.frame(width: Pixels(300), height: Pixels(300))
    }
    settle(code)
    code.click(at: pt(150, 75))
    let caret = buffer.primarySelection
    code.typeKey(.pageDown)
    #expect(try offset(code) == 0, "the outer scroller stays")
    #expect(buffer.primarySelection != caret, "the code view paged its own caret")
}

/// **A focused `Table` keeps its page keys** (`TBL-O`): rows are revealed, the outer scroller around it never moves, and the stage
/// is never reached (`scrollKeyLookups` unchanged). Mutation: the stage before `dispatchKey`.
@Test @MainActor func aFocusedTableKeepsItsPageKeys() async throws {
    let model = TableSel()
    let w = try namedSelectableTable(rows: 200, columns: 3, model: model)
    try await w.runUntilIdle()
    w.click(at: rowPoint(0)); try await w.runUntilIdle()
    let lookups = w.window.scrollKeyLookups
    w.typeKey(.pageDown); try await w.runUntilIdle()
    let region = try #require(w.window.lastScrollRegions.first)
    let moved = try #require(w.window.stateTable.peek(region.id, as: ScrollState.self)).offset
    #expect(moved > 0, "the table scrolled its rows")
    #expect(w.window.scrollKeyLookups == lookups, "the table claimed the key before the stage")
}

/// **A raw `onKey` on the focused view and a focused `Button` keep their keys**: the handler claims Home and End and declines Page Down,
/// so End never scrolls and Page Down is offered to it first and then pages the scroller around it; a focused Button's Space presses
/// it and scrolls nothing. Mutation: the stage before `onKey` (the control's key table).
@Test @MainActor func aRawOnKeyHandlerAndAFocusedButtonKeepTheirKeys() throws {
    let log = HarnessLog()
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Box().focusable().frame(width: Pixels(200), height: Pixels(30)).onKey { key in
                    log.add("key \(key.charactersIgnoringModifiers == TextEditing.end ? "end" : key.charactersIgnoringModifiers == TextEditing.home ? "home" : "other")")
                    return key.charactersIgnoringModifiers == TextEditing.end || key.charactersIgnoringModifiers == TextEditing.home
                }
                Button("go") { log.add("go") }.frame(width: Pixels(200), height: Pixels(30))
                ForEach(Array(1..<100), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
    settle(w)
    if w.window.focusedElement == nil { w.typeKey(.tab) }
    w.typeKey(.end)
    w.typeKey(.home)
    #expect(try offset(w) == 0, "the handler claimed Home and End")
    w.typeKey(.pageDown)
    #expect(log.entries == ["key end", "key home", "key other"], "\(log.entries)")
    #expect(try offset(w) == 190, "Page Down, declined, pages the scroller")
    w.typeKey(.tab)   // the Button
    w.typeKey(.space)
    #expect(log.entries.last == "go", "Space pressed the button: \(log.entries)")
    #expect(try offset(w) == 190, "and scrolled nothing")
}

private struct PageDownAction: Action {}

/// **`onKeyPress` and a keymap binding win**: a handled Page Down in the focused view's `onKeyPress`, and a keymap binding on Page Up,
/// each run and the scroller stays. Mutation: the stage ahead of `dispatchAction` or `dispatchKeyPress`.
@Test @MainActor func anOnKeyPressAndAKeymapBindingWin() throws {
    let log = HarnessLog()
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Box().focusable().frame(width: Pixels(200), height: Pixels(20))
                    .onKeyPress(KeyEquivalent.pageDown) { log.add("press"); return .handled }
                ForEach(Array(1..<100), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
    w.window.keymap = Keymap([KeyBinding("pageup", PageDownAction())])
    w.window.onAction = { _ in log.add("action"); return true }
    settle(w)
    if w.window.focusedElement == nil { w.typeKey(.tab) }
    w.typeKey(.pageDown)
    w.typeKey(.pageUp)
    #expect(log.entries == ["press", "action"], "\(log.entries)")
    #expect(try offset(w) == 0)
    w.typeKey(.end)
    #expect(try offset(w) == 1800, "an unclaimed key still scrolls")
}

/// **Nothing focused: no key reaches a scroller, and the key reaches `onInput`** (probe `SK1`, `SK6`: no fallback to the scroller under
/// the pointer). Mutation: a fallback that picks the scroller under the pointer.
@Test @MainActor func withNothingFocusedTheKeyReachesOnInputAndScrollsNothing() throws {
    let w = try scrollWindow()
    w.window.focus(nil)
    w.tick()
    let log = HarnessLog()
    w.window.onInput = { event in if case .keyDown = event { log.add("input") }; return false }
    w.hover(at: pt(100, 100))
    let lookups = w.window.scrollKeyLookups
    w.typeKey(.pageDown)
    #expect(try offset(w) == 0)
    #expect(log.entries == ["input"])
    #expect(w.window.scrollKeyLookups == lookups, "no lookup without a focus")
}

/// **A scroller whose content fits passes the key on** (`KF-AO`; `XS-E`'s rule for the wheel). Mutation: claimed regardless of `scrollTakes`.
@Test @MainActor func aScrollerWhoseContentFitsPassesTheKeyOn() throws {
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Box().focusable().frame(width: Pixels(200), height: Pixels(20))
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(height: Pixels(100))
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
    settle(w)
    if w.window.focusedElement == nil { w.typeKey(.tab) }
    let log = HarnessLog()
    w.window.onInput = { event in if case .keyDown = event { log.add("input") }; return false }
    w.typeKey(.pageDown)
    #expect(log.entries == ["input"], "a scroller with nothing to scroll does not claim the key")
}

/// **The innermost vertical scroller takes the key; a horizontal one is skipped.** Mutation: outermost first; the horizontal scroller not skipped.
@Test @MainActor func theInnermostVerticalScrollerTakesTheKey() throws {
    func nested(horizontalInner: Bool) throws -> TestWindow {
        let w = try harnessWindow(size: sz(200, 200)) {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    if horizontalInner {
                        ScrollView(.horizontal) {
                            HStack(spacing: 0) {
                                Box().focusable().frame(width: Pixels(40), height: Pixels(40))
                                Color(red: 0.4, green: 0.4, blue: 0.4).frame(width: Pixels(1000), height: Pixels(40))
                            }
                        }.frame(width: Pixels(200), height: Pixels(40))
                    } else {
                        ScrollView(.vertical) {
                            VStack(spacing: 0) {
                                Box().focusable().frame(width: Pixels(200), height: Pixels(20))
                                ForEach(Array(1..<50), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
                            }
                        }.frame(width: Pixels(200), height: Pixels(100))
                    }
                    ForEach(Array(0..<100), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.6, blue: 0.5).frame(height: Pixels(20)) }
                }
            }.frame(width: Pixels(200), height: Pixels(200))
        }
        settle(w)
        if w.window.focusedElement == nil { w.typeKey(.tab) }
        return w
    }
    func offsets(_ w: TestWindow, _ axis: ScrollAxis) throws -> [Double] {
        try w.window.lastScrollRegions.filter { $0.axis == axis }.map { try #require(w.window.stateTable.peek($0.id, as: ScrollState.self)).offset }
    }
    let vertical = try nested(horizontalInner: false)
    vertical.typeKey(.pageDown)
    let innerAndOuter = try offsets(vertical, .vertical)
    #expect(innerAndOuter.sorted() == [0, 90], "only the inner scroller moved (its viewport is 100): \(innerAndOuter)")
    let horizontal = try nested(horizontalInner: true)
    horizontal.typeKey(.pageDown)
    #expect(try offsets(horizontal, .vertical) == [190], "the outer vertical scroller moved")
    #expect(try offsets(horizontal, .horizontal) == [0], "the horizontal scroller was skipped")
}

/// **A key at the end is claimed and moves nothing** (`KF-AO`): `onInput` never sees it. Mutation: the key passed on at the end.
@Test @MainActor func aKeyAtTheEndIsClaimedAndMovesNothing() throws {
    let w = try scrollWindow()
    w.typeKey(.end)
    let log = HarnessLog()
    w.window.onInput = { event in if case .keyDown = event { log.add("input") }; return false }
    w.typeKey(.pageDown)
    w.typeKey(.end)
    #expect(try offset(w) == 1800)
    #expect(log.entries.isEmpty, "claimed: \(log.entries)")
    w.typeKey(.home)
    w.typeKey(.pageUp)
    #expect(try offset(w) == 0 && log.entries.isEmpty, "and at the start")
}

/// **A focusable scroller, and a scroller whose parent is the focused element, take their own keys; an unrelated one does not.**
/// Mutation: the `parent == focused` rule removed.
@Test @MainActor func aFocusableScrollViewTakesItsOwnKeysAndAnUnrelatedOneDoesNot() throws {
    let own = try scrollWindow(KeyScroller(focusOnScroller: true))
    own.window.focus(nil)
    own.typeKey(.tab)
    #expect(own.window.focusedElement != nil, "the scroller's own focus target holds the focus")
    own.typeKey(.pageDown)
    #expect(try offset(own) == 190, "the scroller itself is the focus target")
    // The focus sits in a sibling of the scroller, not above or below it: the scroller is not that element's.
    let sibling = try harnessWindow(size: sz(200, 240)) {
        VStack(spacing: 0) {
            Box().focusable().frame(width: Pixels(200), height: Pixels(40))
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(Array(0..<100), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
                }
            }.frame(width: Pixels(200), height: Pixels(200))
        }
    }
    settle(sibling)
    if sibling.window.focusedElement == nil { sibling.typeKey(.tab) }
    sibling.typeKey(.pageDown)
    #expect(try offset(sibling) == 0, "a scroller beside the focus is not its scroller")
}

/// **A key page ends a running `scrollTo` glide where it stands** (`SP-F`): the base is the glide's value at the key's instant.
/// Mutation: the base is the stored offset or the glide's target.
@Test @MainActor func aKeyPageEndsAnAnimatedScrollToWhereItStands() throws {
    let proxy = ProxyKeeper()
    let w = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: 0) {
            ScrollViewReader { reader in
                let _: Bool = proxy.keep(reader)
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        Box().focusable().frame(width: Pixels(200), height: Pixels(20))
                        ForEach(0..<100) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
                    }
                }.frame(width: Pixels(200), height: Pixels(200))
            }
        }
    }
    settle(w)
    if w.window.focusedElement == nil { w.typeKey(.tab) }
    withAnimation(.linear(duration: 1)) { proxy.proxy?.scrollTo(80, anchor: .top) }
    w.tick()
    w.advance(by: 0.5)
    let region = try #require(w.window.lastScrollRegions.first)
    let mid = try #require(w.window.stateTable.peek(region.id, as: ScrollState.self))
    let later = w.now + 0.2   // the key's own instant, past the last frame's: the glide has moved on since the stored offset was written
    let standing = ScrollChrome.currentOffset(mid, now: later)
    #expect(mid.glide != nil && standing - mid.offset > 100 && standing < 1580, "mid glide: stored \(mid.offset), standing at the key \(standing)")
    let key = KeyEvent(charactersIgnoringModifiers: TextEditing.pageDown, characters: TextEditing.pageDown, modifiers: [], timestamp: later)
    w.send(.keyDown(key))
    let after = try #require(w.window.stateTable.peek(region.id, as: ScrollState.self))
    #expect(after.glide == nil, "the glide ended")
    #expect(after.offset == standing + 190, "paged from where the glide stood at the key (\(standing)), not from its stored offset or its target: \(after.offset)")
}

@MainActor private final class ProxyKeeper {
    var proxy: ScrollViewProxy?
    func keep(_ proxy: ScrollViewProxy) -> Bool { self.proxy = proxy; return true }
}

/// **A key page shows the indicator** (probe `SK10` could not read the flash; MetalUI stamps it as a wheel step does): `lastScrollTime` is
/// the key's timestamp. Mutation: no stamp.
@Test @MainActor func aKeyPageShowsTheIndicator() throws {
    let w = try scrollWindow()
    w.advance(by: 2)
    let region = try #require(w.window.lastScrollRegions.first)
    #expect(try #require(w.window.stateTable.peek(region.id, as: ScrollState.self)).lastScrollTime == -.infinity)
    w.typeKey(.pageDown)
    let stamp = try #require(w.window.stateTable.peek(region.id, as: ScrollState.self)).lastScrollTime
    #expect(stamp.isFinite && stamp > 0, "stamped: \(stamp)")
}

/// **Modified scroll keys are declined** and reach `onInput`: Option-Page Down, Command-Home, Control-End. Mutation: the modifier check removed.
@Test @MainActor func modifiedScrollKeysAreDeclined() throws {
    let w = try scrollWindow()
    let log = HarnessLog()
    w.window.onInput = { event in if case .keyDown(let key) = event { log.add(key.charactersIgnoringModifiers) }; return false }
    w.typeKey(.pageDown, modifierFlags: .option)
    w.typeKey(.home, modifierFlags: .command)
    w.typeKey(.end, modifierFlags: .control)
    w.typeKey(.pageDown, modifierFlags: .shift)
    #expect(try offset(w) == 0)
    #expect(log.entries.count == 4, "\(log.entries)")
}

/// **The page step is the probe's** (`SK7`): `viewport - 10` at 100, 200, 400 and 333, never below 1. Mutation: the constant changed.
@Test func thePageStepIsTheMeasuredOne() {
    for (viewport, step) in [(100.0, 90.0), (200, 190), (400, 390), (333, 323), (10, 1), (0, 1)] {
        #expect(ScrollChrome.pageStep(viewport: viewport) == step, "viewport \(viewport)")
    }
}

/// **Key repeats move by pages from where the last one left the offset**, even with no frame between (the base is the committed offset
/// plus nothing, not the frame's): ten Page Downs in a row. Mutation: the base read from a stale copy.
@Test @MainActor func repeatedKeysWithoutAFrameBetweenAddUp() throws {
    let w = try scrollWindow()
    for _ in 0..<3 {
        let event = KeyEvent(charactersIgnoringModifiers: TextEditing.pageDown, characters: TextEditing.pageDown, modifiers: [], isRepeat: true, timestamp: w.now)
        w.send(.keyDown(event))
    }
    let region = try #require(w.window.lastScrollRegions.first)
    #expect(try #require(w.window.stateTable.peek(region.id, as: ScrollState.self)).offset == 570)
}

/// **End on a 1M-row lazy scroller** (review focus 3): the one frame that publishes 1e15 to the windowing stays bounded and lands at the end.
@Test @MainActor func endOnAMillionLazyRowsLandsAtTheEnd() throws {
    let w = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: 0) {
            ProposalScrollView {
                LazyVStack(spacing: Pixels(0)) {
                    ForEach(0..<1_000_000) { index in ProposalText("row \(index)").frame(height: Pixels(20)) }
                }
            }.focusable()
        }
    }
    settle(w, frames: 4)
    if w.window.focusedElement == nil { w.typeKey(.tab) }
    w.typeKey(.end)
    settle(w, frames: 6)
    let region = try #require(w.window.lastScrollRegions.first)
    let end = try #require(w.window.stateTable.peek(region.id, as: ScrollState.self)).offset
    #expect(end == 20_000_000 - 200, "the end of a million rows: \(end)")
    #expect(w.lastFrameWork.elementRequests < 100, "windowed, not built: \(w.lastFrameWork.elementRequests)")
    w.typeKey(.home)
    settle(w, frames: 3)
    #expect(try #require(w.window.stateTable.peek(region.id, as: ScrollState.self)).offset == 0)
}
