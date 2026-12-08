import Testing
import Foundation
import Observation
import MetalUICore
import MetalUITesting
import MetalUIPlatform
@testable import MetalUI

// Sheets (rulings `SV-AU`..`SV-BB`, record 484): `.sheet(isPresented:onDismiss:content:)` and `.sheet(item:onDismiss:content:)`.
// SwiftUI's side is `docs/probes/swiftui-sheet.swift`, arms `S1`..`S9`; each test names its arm. Everything runs through a real
// `Window` on a 400 x 400 headless platform window — nothing sleeps.

private func px(_ v: Float) -> Pixels { Pixels(v) }
private func xywh(_ b: Bounds<Pixels>) -> [Float] { [b.origin.x.value, b.origin.y.value, b.size.width.value, b.size.height.value] }

private struct SItem: Identifiable { let id: Int }

@Observable @MainActor private final class SheetModel {
    var shown = false
    var item: SItem?
    var inner = false
    var entries: [String] = []
    var outside = ""
    var first = ""
    var second = ""

    var shownBinding: Binding<Bool> {
        Binding(get: { self.shown }, set: { self.shown = $0; self.entries.append("shown=\($0)") })
    }
    var itemBinding: Binding<SItem?> {
        Binding(get: { self.item }, set: { self.item = $0; self.entries.append("item=\($0.map { "\($0.id)" } ?? "nil")") })
    }
    var innerBinding: Binding<Bool> {
        Binding(get: { self.inner }, set: { self.inner = $0; self.entries.append("inner=\($0)") })
    }
}

/// A button counting its presses in `@State`, logging each count: a sheet's content that has state to keep or lose.
private struct SCounter: Component {
    @State var n = 0
    let model: SheetModel
    let label: String
    var content: some ElementGroup {
        Button("Count \(label)") { n += 1; model.entries.append("n=\(n)") }.frame(width: Pixels(100), height: Pixels(50))
    }
}

/// A button that calls `@Environment(\.dismiss)`.
private struct SCloser: Component {
    @Environment(\.dismiss) var dismiss
    var content: some ElementGroup {
        Button("Close") { dismiss() }.frame(width: Pixels(100), height: Pixels(50))
    }
}

@MainActor private func settle(_ w: TestWindow) {
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
}

@MainActor private func sheetWindow<R: Element>(_ content: @escaping @MainActor () -> R) throws -> TestWindow {
    let w = try TestWindow(size: Size(width: px(400), height: px(400)), content: content)
    settle(w)
    return w
}

@MainActor private func chrome(_ w: TestWindow) throws -> Bounds<Pixels> {
    try #require(w.window.lastOpenPopovers.last(where: { $0.isModal }), "a sheet is open").bounds
}

@MainActor private func parentWithSheet(_ m: SheetModel, _ sheet: @escaping @MainActor () -> some ElementGroup) -> some Element {
    Column {
        Button("Parent") { m.entries.append("parent") }.keyboardShortcut("k").frame(width: px(100), height: px(40))
        Box().frame(width: px(400), height: px(360))
    }
    .frame(width: px(400), height: px(400))
    .sheet(isPresented: m.shownBinding, onDismiss: { m.entries.append("onDismiss") }, content: sheet)
}

// MARK: - Size and placement (S1)

/// **S1** (`SV-AV`). A sheet is its content's size, centred in the window, and appears on the frame it is presented in.
/// Mutation: place at the window's origin.
@MainActor @Test func aSheetIsItsContentsSizeCentredInTheWindow() throws {
    let m = SheetModel()
    let w = try sheetWindow { parentWithSheet(m) { Box().frame(width: px(240), height: px(120)) } }
    #expect(w.window.lastOpenPopovers.isEmpty, "closed: nothing")
    m.shown = true
    w.window.setNeedsRedraw(); w.advance(by: 0.05)
    #expect(xywh(try chrome(w)) == [80, 140, 240, 120], "on the first frame, no anchor wait")
}

/// **S1** `ideal`, `big` (`SV-AV`). A small content is at least 100 x 80, centred; a content bigger than the window overflows
/// it from its top-left corner (SwiftUI centres it, past the window's edge). Mutation: drop the minimum, or the origin clamp.
@MainActor @Test func aSheetIsAtLeast100By80AndNeverStartsPastTheWindowsCorner() throws {
    let arms: [(w: Float, h: Float, expected: [Float])] = [(30, 20, [150, 160, 100, 80]), (800, 600, [0, 0, 800, 600])]
    for arm in arms {
        let m = SheetModel()
        let w = try sheetWindow { parentWithSheet(m) { Box().frame(width: px(arm.w), height: px(arm.h)) } }
        m.shown = true
        settle(w)
        let got = xywh(try chrome(w))
        #expect(got == arm.expected, "\(arm.w) x \(arm.h): \(got)")
    }
}

// MARK: - Modality (S2)

/// **S2** (`SV-AU`). A press outside the sheet reaches nothing behind it, does not dismiss it, and its release is no click;
/// a press inside works. Mutation: drop the modal layer's hitbox, or let the stage dismiss on an outside press.
@MainActor @Test func aSheetTakesEveryPressOutsideItAndKeepsItsOwn() throws {
    let m = SheetModel()
    let w = try sheetWindow { parentWithSheet(m) { SCounter(model: m, label: "in") } }
    try w.click(w.element(label: "Parent"))   // the parent's button, no sheet yet
    #expect(m.entries == ["parent"])
    m.entries = []
    m.shown = true
    settle(w)
    w.click(at: Point(x: px(200), y: px(20)))   // where the parent's button is
    w.click(at: Point(x: px(300), y: px(380)))
    settle(w)
    #expect(m.entries.isEmpty, "nothing behind the sheet ran, and nothing closed it: \(m.entries)")
    #expect(m.shown && w.window.lastOpenPopovers.contains { $0.isModal })
    try w.click(w.element(label: "Count in"))   // inside: the counter
    #expect(m.entries == ["n=1"])
}

/// **S2** (`SV-AU`). The pointer over the window behind a sheet hovers nothing there: the modal layer's hitbox is above it,
/// and after the sheet closes the same point hovers again. Mutation: drop the modal layer's hitbox.
@MainActor @Test func theWindowBehindASheetIsNotHovered() throws {
    let m = SheetModel()
    let w = try sheetWindow {
        Column {
            Box().frame(width: px(100), height: px(40)).background(.accent).onHover { m.entries.append("hover=\($0)") }
            Box().frame(width: px(400), height: px(360))
        }
        .frame(width: px(400), height: px(400))
        .sheet(isPresented: m.shownBinding) { Box().frame(width: px(120), height: px(100)) }
    }
    w.hover(at: Point(x: px(200), y: px(20)))
    #expect(m.entries == ["hover=true"], "the control: hovered with no sheet")
    w.exitPointer()
    m.entries = []
    m.shown = true
    settle(w)
    w.hover(at: Point(x: px(200), y: px(20)))
    #expect(m.entries.isEmpty, "nothing behind the sheet is hovered: \(m.entries)")
}

/// **S2** (`SV-AU`). A press outside the sheet is not offered to the window's own `onInput` fallback and leaves the sheet's
/// focus where it is: the stage consumes it and its release. Mutation: drop the stage's consumption of an outside press.
@MainActor @Test func aPressOutsideASheetIsConsumedByTheStage() throws {
    let m = SheetModel()
    let w = try sheetWindow {
        Column {
            Box().frame(width: px(400), height: px(300))
        }
        .frame(width: px(400), height: px(400))
        .sheet(isPresented: m.shownBinding) {
            TextField("First", text: Binding(get: { m.first }, set: { m.first = $0 })).frame(width: px(240), height: px(100))
        }
    }
    w.window.onInput = { event in
        switch event {
        case .mouseDown, .mouseUp: m.entries.append("onInput"); return false
        default: return false
        }
    }
    w.click(at: Point(x: px(20), y: px(380)))
    #expect(m.entries == ["onInput", "onInput"], "the control: with no sheet a click reaches the window's fallback")
    m.entries = []
    m.shown = true
    settle(w)
    m.entries = []
    #expect(try w.focusedElement?.label == "First")
    w.click(at: Point(x: px(20), y: px(380)))
    #expect(m.entries.isEmpty, "the press and its release were consumed: \(m.entries)")
    #expect(try w.focusedElement?.label == "First", "the press outside did not blur the sheet's field")
    #expect(m.shown)
}

/// **S2** (`SV-AU`). While a sheet is up a `Button`'s keyboard shortcut behind it does not run and the sheet's own does; after
/// it closes the parent's runs again. Mutation: skip `restrict(toDescendantsOf:)`.
@MainActor @Test func theKeyboardIsTheSheetsWhileItIsUp() throws {
    let m = SheetModel()
    let w = try sheetWindow {
        parentWithSheet(m) { Button("Inner") { m.entries.append("inner") }.keyboardShortcut("j").frame(width: px(100), height: px(50)) }
    }
    w.typeKey("k", modifierFlags: .command)
    #expect(m.entries == ["parent"], "the control: the shortcut works with no sheet")
    m.entries = []
    m.shown = true
    settle(w)
    w.typeKey("k", modifierFlags: .command)
    w.typeKey("j", modifierFlags: .command)
    #expect(m.entries == ["inner"], "only the sheet's shortcut ran: \(m.entries)")
    m.shown = false
    settle(w)
    m.entries = []
    w.typeKey("k", modifierFlags: .command)
    #expect(m.entries == ["parent"])
}

// MARK: - Escape (S3)

/// **S3** `noCancel` (`SV-AX`). Escape closes a sheet that has no `.cancelAction` button: the binding is written `false`, then
/// `onDismiss` runs, once. Mutation: leave Escape to the keymap.
@MainActor @Test func escapeClosesASheetWithNoCancelButton() throws {
    let m = SheetModel()
    let w = try sheetWindow { parentWithSheet(m) { Button("Done") { m.entries.append("done") }.frame(width: px(100), height: px(50)) } }
    m.shown = true
    settle(w)
    w.typeKey(.escape)
    settle(w)
    #expect(m.entries == ["shown=false", "onDismiss"], "\(m.entries)")
    #expect(w.window.lastOpenPopovers.isEmpty)
}

/// **S3** `cancelButton` (`SV-AX`). A `.cancelAction` button takes Escape: it runs, the sheet closes through its write, and the
/// stage does not also dismiss it. Mutation: let the stage dismiss before the shortcut.
@MainActor @Test func escapeRunsTheCancelActionButtonInsteadOfClosingTheSheet() throws {
    let m = SheetModel()
    let w = try sheetWindow {
        parentWithSheet(m) {
            Button("Cancel") { m.entries.append("cancel"); m.shown = false }.keyboardShortcut(.cancelAction)
                .frame(width: px(100), height: px(50))
        }
    }
    m.shown = true
    settle(w)
    w.typeKey(.escape)
    settle(w)
    #expect(m.entries == ["cancel", "onDismiss"], "\(m.entries)")
}

// MARK: - onDismiss and the binding (S4, S7)

/// **S4** `a` (`SV-AW`). A sheet closed from code runs `onDismiss` once after the frame that took it away, never while it is up.
/// Mutation: run it on presentation, or twice.
@MainActor @Test func onDismissRunsOnceAfterTheSheetIsGone() throws {
    let m = SheetModel()
    let w = try sheetWindow { parentWithSheet(m) { Box().frame(width: px(100), height: px(50)) } }
    m.shown = true
    settle(w)
    #expect(m.entries.isEmpty, "not on presentation")
    m.shown = false
    settle(w)
    settle(w)
    #expect(m.entries == ["onDismiss"])
}

/// **S7** (`SV-AY`). `@Environment(\.dismiss)` closes the sheet: the binding is written `false` and `onDismiss` runs after
/// it. Mutation: no write in the action; or `onDismiss` before the write.
@MainActor @Test func theDismissActionClosesTheSheetThenRunsOnDismiss() throws {
    let m = SheetModel()
    let w = try sheetWindow { parentWithSheet(m) { SCloser() } }
    m.shown = true
    settle(w)
    try w.click(w.element(label: "Close"))
    settle(w)
    #expect(m.entries == ["shown=false", "onDismiss"], "\(m.entries)")
    #expect(w.window.lastOpenPopovers.isEmpty)
}

// MARK: - item (S5)

/// **S5** (`SV-AZ`). Another item while the sheet is up swaps the content in place: `@State` is kept, no `onDismiss` runs;
/// `nil` closes it. Mutation: name the content by the item's id (the popover's `ID-R`).
@MainActor @Test func aNewItemKeepsTheSheetAndItsState() throws {
    let m = SheetModel()
    let w = try sheetWindow {
        Box().frame(width: px(400), height: px(400))
            .sheet(item: m.itemBinding, onDismiss: { m.entries.append("onDismiss") }) { item in SCounter(model: m, label: "\(item.id)") }
    }
    m.item = SItem(id: 1)
    settle(w)
    try w.click(w.element(label: "Count 1"))
    try w.click(w.element(label: "Count 1"))
    #expect(m.entries == ["n=1", "n=2"], "\(m.entries)")
    m.item = SItem(id: 2)
    settle(w)
    try w.click(w.element(label: "Count 2"))
    #expect(m.entries == ["n=1", "n=2", "n=3"], "the state survived the swap, no onDismiss: \(m.entries)")
    m.item = nil
    settle(w)
    settle(w)
    #expect(m.entries.suffix(1) == ["onDismiss"] && w.window.lastOpenPopovers.isEmpty)
}

// MARK: - Focus (S6)

/// **S6** (`SV-AU`). Focus starts on the first text field in the sheet, not the one behind it; typing goes there; Tab cycles the
/// sheet's fields and never reaches the parent's. Mutation: skip the seat, or the registry restriction.
@MainActor @Test func focusStartsInTheSheetAndTabStaysInIt() throws {
    let m = SheetModel()
    let w = try sheetWindow {
        Column {
            TextField("Outside", text: Binding(get: { m.outside }, set: { m.outside = $0 }))
            Box().frame(width: px(400), height: px(300))
        }
        .frame(width: px(400), height: px(400))
        .sheet(isPresented: m.shownBinding) {
            Column {
                TextField("First", text: Binding(get: { m.first }, set: { m.first = $0 }))
                TextField("Second", text: Binding(get: { m.second }, set: { m.second = $0 }))
            }.frame(width: px(240), height: px(100))
        }
    }
    try w.click(w.element(label: "Outside"))
    #expect(try w.focusedElement?.label == "Outside")
    m.shown = true
    settle(w)
    #expect(try w.focusedElement?.label == "First", "the first field of the sheet")
    w.typeText("a")
    #expect(m.first == "a" && m.outside.isEmpty)
    w.typeKey(.tab)
    #expect(try w.focusedElement?.label == "Second")
    w.typeKey(.tab)
    #expect(try w.focusedElement?.label == "First", "wrapped inside the sheet")
}

// MARK: - Nesting (S8) and accessibility

/// **S8** (`SV-AU`). A sheet in a sheet's content presents over it, and Escape closes the inner one only.
/// Mutation: skip the inner sheet's own modal layer (the outer one takes the Escape).
@MainActor @Test func sheetsNestAndEscapeClosesTheInnerOne() throws {
    let m = SheetModel()
    let w = try sheetWindow {
        parentWithSheet(m) {
            Box().frame(width: px(240), height: px(120))
                .sheet(isPresented: m.innerBinding) { Box().frame(width: px(120), height: px(60)) }
        }
    }
    m.shown = true
    settle(w)
    m.inner = true
    settle(w)
    #expect(w.window.lastOpenPopovers.filter { $0.isModal }.count == 2)
    w.typeKey(.escape)
    settle(w)
    #expect(m.entries.contains("inner=false") && !m.entries.contains("shown=false"), "\(m.entries)")
    #expect(w.window.lastOpenPopovers.filter { $0.isModal }.count == 1)
}

/// **G** (`SV-BA`). A presented sheet publishes one `.sheet` node and isolates the tree to itself. Mutation: no role hint, or no
/// modal trait.
@MainActor @Test func aSheetPublishesASheetNodeAndIsolatesTheTree() throws {
    let m = SheetModel()
    let w = try sheetWindow { parentWithSheet(m) { Button("Inner") {}.frame(width: px(100), height: px(50)) } }
    _ = try w.element(label: "Parent")
    #expect(try w.elements(role: .sheet).isEmpty)
    m.shown = true
    settle(w)
    #expect(try w.elements(role: .sheet).count == 1)
    _ = try w.element(label: "Inner")
    #expect(throws: (any Error).self, "the parent is not in the tree while the sheet is up") { try w.element(label: "Parent") }
}

// MARK: - Focus given back (SV-BC)

/// A composer field behind a sheet whose content has a text field (`withField`) or only a closer.
@MainActor private func composerWindow(_ m: SheetModel, withField: Bool) throws -> TestWindow {
    try sheetWindow {
        Column {
            TextField("Composer", text: Binding(get: { m.outside }, set: { m.outside = $0 }))
            Box().frame(width: px(400), height: px(300))
        }
        .frame(width: px(400), height: px(400))
        .sheet(isPresented: m.shownBinding) {
            Column {
                if withField { TextField("Sheet field", text: Binding(get: { m.first }, set: { m.first = $0 })) }
                SCloser()
            }.frame(width: px(240), height: px(150))
        }
    }
}

/// **SV-BC** (a sheet is its own window, so the one under it keeps its first responder). The element focused before a sheet
/// with a text field presented is focused again after it closes by Escape and by `dismiss`. Mutation: drop the restore.
@MainActor @Test(arguments: [true, false]) func focusIsGivenBackAfterASheetWithATextFieldCloses(byEscape: Bool) throws {
    let m = SheetModel()
    let w = try composerWindow(m, withField: true)
    try w.click(w.element(label: "Composer"))
    #expect(try w.focusedElement?.label == "Composer")
    m.shown = true
    settle(w)
    #expect(try w.focusedElement?.label == "Sheet field")
    if byEscape { w.typeKey(.escape) } else { try w.click(w.element(label: "Close")) }
    settle(w)
    settle(w)
    #expect(!m.shown)
    #expect(try w.focusedElement?.label == "Composer", "the composer is focused again")
    w.typeText("x")
    #expect(m.outside == "x" && m.first.isEmpty)
}

/// **SV-BC**. The same behind a sheet with no text field: focus was dropped while it was up and is given back. Mutation: as above.
@MainActor @Test(arguments: [true, false]) func focusIsGivenBackAfterASheetWithNoTextFieldCloses(byEscape: Bool) throws {
    let m = SheetModel()
    let w = try composerWindow(m, withField: false)
    try w.click(w.element(label: "Composer"))
    m.shown = true
    settle(w)
    #expect(try w.focusedElement?.label != "Composer", "nothing behind the sheet holds focus")
    if byEscape { w.typeKey(.escape) } else { try w.click(w.element(label: "Close")) }
    settle(w)
    settle(w)
    #expect(try w.focusedElement?.label == "Composer")
}
