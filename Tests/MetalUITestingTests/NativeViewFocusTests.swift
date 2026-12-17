import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import Observation
import Testing

// Native view hosting, stage 4 (`NV-H`, record 493): focus and the keyboard. A hosted element is a Tab stop when its view
// subtree has a key view; Tab asks the platform to enter it (`focusNativeView`, with the direction of the Tab); the platform's
// report that the first responder entered or left it (`TestWindow.simulateNativeFocus`) moves MetalUI's focus; a modal drawn
// alert resigns it; a key equivalent offered while it is first responder goes to the window's shortcut stage first (probe R9).
// Read through the headless recorder over `FakeRep`. The AppKit side is `AppKitNativeViewHostingTests`; SwiftUI's side is
// `docs/probes/swiftui-nsviewrepresentable-focus-app.swift` (R8, R9) and the human check `NVH`.

private let webSize = SizeD(width: 120, height: 60)

@Observable @MainActor private final class NVFocusModel {
    var alert = false
    var presses: [String] = []
    var claimed = 0
    var seen: [String?] = []
    var write: ((NVFocusField?) -> Void)?
    var lastSeen: String? { seen.last ?? nil }
    /// Records the focus state this build read and the way to write it; the text is the build's, so it is an element.
    func note(_ focus: NVFocusField?, write: @escaping (NVFocusField?) -> Void) -> String {
        seen.append(focus == .web ? "web" : nil)
        self.write = write
        return "focus"
    }
}

private enum NVFocusField: Hashable { case web }

/// Button, hosted view, Button; the hosted view's `.focused` bound.
private struct NVFocusHost: Component {
    let log: NVLog
    let model: NVFocusModel
    var acceptsKey = true
    var order = 0   // 0: button, web, button; 1: web, button; 2: button, web
    @FocusState var focus: NVFocusField?

    var content: some ElementGroup {
        VStack(spacing: 4) {
            Text(model.note(focus) { self.focus = $0 }).frame(width: Pixels(60), height: Pixels(14))
            if order != 1 { Button("first") { model.presses.append("first") }.frame(width: Pixels(60), height: Pixels(20)) }
            FakeRep(name: "web", log: log, fits: webSize, acceptsKey: acceptsKey).focused($focus, equals: .web)
            if order != 2 { Button("last") {}.frame(width: Pixels(60), height: Pixels(20)) }
        }
        .alert("Sure?", isPresented: Binding(get: { model.alert }, set: { model.alert = $0 })) {
            Button("OK") {}
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "qz")) { press in
            model.presses.append(press.characters)
            return press.characters == "q" ? .handled : .ignored
        }
    }
}

@MainActor private func focusWindow(_ model: NVFocusModel, acceptsKey: Bool = true, order: Int = 0,
                                    alertsNatively: Bool = false) throws -> (TestWindow, NVLog) {
    let log = NVLog()
    let w = try harnessWindow(size: sz(300, 300), options: .init(presentsAlertsNatively: alertsNatively)) {
        ZStack(alignment: .topLeading) { NVFocusHost(log: log, model: model, acceptsKey: acceptsKey, order: order) }
            .frame(width: Pixels(300), height: Pixels(300), alignment: .topLeading)
    }
    log.attached = { w.attachedNativeViews.count }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return (w, log)
}

@MainActor private func hostedID(_ w: TestWindow) throws -> GlobalElementID {
    try #require(w.window.surfaceRegistry.native?.entries.values.min { $0.token.rawValue < $1.token.rawValue }?.key.element)
}

@MainActor private func hostedToken(_ w: TestWindow) throws -> NativeViewToken {
    try #require(w.nativeViewToken(forElement: try hostedID(w)))
}

/// Draws until the window has nothing pending, so the next test's "no live window is about to build a frame" holds.
@MainActor private func quiesce(_ w: TestWindow) {
    for _ in 0..<6 where Window.aFrameBuildIsPending { w.tick() }
}

private func shortcut(_ characters: String, _ modifiers: Modifiers = []) -> KeyEvent {
    KeyEvent(charactersIgnoringModifiers: characters, characters: characters, modifiers: modifiers, timestamp: 0)
}

// MARK: Registration

/// A hosted element whose view subtree has a key view is a Tab stop in tree order between its neighbours; one without is not
/// (design §4.6). Mutations: registering always (the second arm), never (the first).
@Test @MainActor func aViewWithAKeyViewIsATabStopAndOneWithoutIsNot() throws {
    let model = NVFocusModel()
    let (w, _) = try focusWindow(model)
    defer { quiesce(w) }
    let id = try hostedID(w)
    let order = w.window.lastFocusRegistry.tabOrder
    #expect(order.count == 3 && order[1] == id, "button, hosted view, button: \(order.count)")
    let (plain, _) = try focusWindow(NVFocusModel(), acceptsKey: false)
    defer { quiesce(plain) }
    #expect(plain.window.lastFocusRegistry.tabOrder.count == 2, "no key view, no Tab stop")
}

/// A view that holds the first responder registers whether or not it accepted a key view at make (an app may focus a view it
/// did not offer), and stops registering when it lets go. Mutation: `holdsFocus` left out of the registration rule.
@Test @MainActor func aViewThatHoldsTheFirstResponderIsAlwaysATabStop() throws {
    let model = NVFocusModel()
    let (w, _) = try focusWindow(model, acceptsKey: false)
    defer { quiesce(w) }
    let token = try hostedToken(w)
    w.simulateNativeFocus(.entered(token))
    w.window.setNeedsRedraw(); w.tick()
    #expect(w.window.lastFocusRegistry.tabOrder.count == 3, "it holds the first responder, so it is focusable")
    #expect(w.window.focusedElement == (try hostedID(w)))
    w.simulateNativeFocus(.left(token, .direct))
    w.window.setNeedsRedraw(); w.tick()
    #expect(w.window.lastFocusRegistry.tabOrder.count == 2 && w.window.focusedElement == nil)
}

// MARK: Tab in

/// Tab into the hosted id asks the platform for a forward entry, Shift-Tab for a backward one. Mutations: the direction not
/// recorded by the traversal (both read `.direct`), the request made before the frame (the count arm).
@Test @MainActor func tabIntoAHostedViewAsksForAForwardEntryAndShiftTabForABackwardOne() throws {
    let model = NVFocusModel()
    let (w, _) = try focusWindow(model)
    defer { quiesce(w) }
    let token = try hostedToken(w)
    let order = w.window.lastFocusRegistry.tabOrder
    w.window.focus(order[0])
    w.typeKey(.tab)
    #expect(w.window.focusedElement == order[1])
    #expect(w.nativeFocusRequests.count == 1 && w.nativeFocusRequests[0].token == token && w.nativeFocusRequests[0].direction == .forward,
            "\(w.nativeFocusRequests)")
    w.simulateNativeFocus(.left(token, .direct))   // the view let go (a click elsewhere), so the next entry asks again
    w.window.focus(order[2])
    w.typeKey(.tab, modifierFlags: .shift)
    #expect(w.window.focusedElement == order[1])
    #expect(w.nativeFocusRequests.count == 2 && w.nativeFocusRequests[1].direction == .backward, "\(w.nativeFocusRequests)")
    // A focus the app moved (a `@FocusState` write) is a direct entry.
    w.window.focus(order[0])
    w.simulateNativeFocus(.left(token, .direct))
    model.write?(.web)
    w.window.setNeedsRedraw(); w.tick(); w.tick()
    #expect(w.nativeFocusRequests.last?.direction == .direct, "\(w.nativeFocusRequests)")
}

/// A request is made once while the view holds focus: more frames ask for nothing. Mutation: `holdsFocus` not set by the
/// successful request (the count grows with every frame).
@Test @MainActor func aFocusedHostedViewIsAskedForOnceNotEveryFrame() throws {
    let model = NVFocusModel()
    let (w, _) = try focusWindow(model)
    defer { quiesce(w) }
    w.window.focus(w.window.lastFocusRegistry.tabOrder[0])
    w.typeKey(.tab)
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
    #expect(w.nativeFocusRequests.count == 1, "\(w.nativeFocusRequests)")
}

/// A request no view takes (hidden, nothing accepts) is skipped in the direction of travel: Tab passes the hosted view.
/// Mutation: the failure ignored (focus stays on a view that has none, the first arm).
@Test @MainActor func aViewThatTakesNoFocusIsSkippedInTheDirectionOfTravel() throws {
    let model = NVFocusModel()
    let (w, _) = try focusWindow(model)
    defer { quiesce(w) }
    let order = w.window.lastFocusRegistry.tabOrder
    w.nativeFocusAccepts = false
    w.window.focus(order[0])
    w.typeKey(.tab)
    #expect(w.window.focusedElement == order[2], "forward over the hosted view to the next button")
    w.window.focus(order[2])
    w.typeKey(.tab, modifierFlags: .shift)
    #expect(w.window.focusedElement == order[0], "backward over it")
    #expect(w.nativeFocusRequests.count == 2)
}

// MARK: Leaving

/// The platform reports the first responder leaving by Tab: forward focuses the next element, backward the previous, both
/// wrapping (`TI-J`). Mutations: forward and backward swapped, no wrap.
@Test @MainActor func aForwardLeftFocusesTheNextElementABackwardOneThePreviousAndBothWrap() throws {
    let model = NVFocusModel()
    let (w, _) = try focusWindow(model)
    defer { quiesce(w) }
    let token = try hostedToken(w)
    let order = w.window.lastFocusRegistry.tabOrder
    w.simulateNativeFocus(.entered(token))
    #expect(w.window.focusedElement == order[1])
    w.simulateNativeFocus(.left(token, .forward))
    #expect(w.window.focusedElement == order[2], "the next element")
    w.simulateNativeFocus(.entered(token))
    w.simulateNativeFocus(.left(token, .backward))
    #expect(w.window.focusedElement == order[0], "the previous element")
    // Wrapping: the hosted view first, so a backward left wraps to the last; last, so a forward left wraps to the first.
    let (first, _) = try focusWindow(NVFocusModel(), order: 1)
    defer { quiesce(first) }
    let firstToken = try hostedToken(first)
    let firstOrder = first.window.lastFocusRegistry.tabOrder
    first.simulateNativeFocus(.entered(firstToken))
    first.simulateNativeFocus(.left(firstToken, .backward))
    #expect(first.window.focusedElement == firstOrder[1], "wrapped to the last")
    let (last, _) = try focusWindow(NVFocusModel(), order: 2)
    defer { quiesce(last) }
    let lastToken = try hostedToken(last)
    let lastOrder = last.window.lastFocusRegistry.tabOrder
    last.simulateNativeFocus(.entered(lastToken))
    last.simulateNativeFocus(.left(lastToken, .forward))
    #expect(last.window.focusedElement == lastOrder[0], "wrapped to the first")
}

/// A direct selection (a click on MetalUI) clears the hosted focus; a report for a view that no longer holds focus changes
/// nothing. Mutation: `.direct` moving focus along the tab order (first arm), a stale report clearing a new focus (second).
@Test @MainActor func aDirectLeftClearsFocusAndAStaleReportChangesNothing() throws {
    let model = NVFocusModel()
    let (w, _) = try focusWindow(model)
    defer { quiesce(w) }
    let token = try hostedToken(w)
    let order = w.window.lastFocusRegistry.tabOrder
    w.simulateNativeFocus(.entered(token))
    w.simulateNativeFocus(.left(token, .direct))
    #expect(w.window.focusedElement == nil)
    w.window.focus(order[0])
    w.simulateNativeFocus(.left(token, .forward))
    #expect(w.window.focusedElement == order[0], "focus had moved already: nothing to do")
}

// MARK: @FocusState

/// `.focused($state, equals:)` on the hosted element follows the native focus, and a write to the state asks the platform for
/// the view (probe R8: both directions in SwiftUI). Mutations: the entry not focusing the element (first arm), the write not
/// reaching `focusNativeView` (second).
@Test @MainActor func focusStateReflectsTheHostedFocusAndAWriteEntersTheView() throws {
    let model = NVFocusModel()
    let (w, _) = try focusWindow(model)
    defer { quiesce(w) }
    let token = try hostedToken(w)
    #expect(model.lastSeen == nil)
    w.simulateNativeFocus(.entered(token))
    w.window.setNeedsRedraw(); w.tick()
    #expect(model.lastSeen == "web", "the state follows the native focus")
    w.simulateNativeFocus(.left(token, .direct))
    w.window.setNeedsRedraw(); w.tick()
    #expect(model.lastSeen == nil)
    model.write?(.web)
    w.window.setNeedsRedraw(); w.tick(); w.tick()
    #expect(w.window.focusedElement == (try hostedID(w)) && w.nativeFocusRequests.last?.direction == .direct)
    model.write?(nil)
    w.window.setNeedsRedraw(); w.tick(); w.tick()
    #expect(w.window.focusedElement == nil && w.nativeFocusResigns >= 1, "nil resigns the native view")
}

// MARK: Resigning

/// Focus moving to a MetalUI element while the view holds the first responder resigns the view (a click on a field, a
/// `@FocusState` write, a sheet that seated focus inside itself). Mutation: the resign removed.
@Test @MainActor func focusMovingElsewhereResignsTheHostedView() throws {
    let model = NVFocusModel()
    let (w, _) = try focusWindow(model)
    defer { quiesce(w) }
    let token = try hostedToken(w)
    w.simulateNativeFocus(.entered(token))
    let before = w.nativeFocusResigns
    w.window.focus(w.window.lastFocusRegistry.tabOrder[0])
    w.window.setNeedsRedraw(); w.tick()
    #expect(w.nativeFocusResigns == before + 1, "the view was resigned once")
    w.window.setNeedsRedraw(); w.tick()
    #expect(w.nativeFocusResigns == before + 1, "and not again")
}

/// The drawn alert is modal: it resigns a hosted view that holds the keyboard, takes the hosted element's focus and the
/// pointer from it. (A sheet is the arms after this one.) Mutations: the alert check removed from the reconcile (first arm) and from the hit test (second).
@Test @MainActor func aDrawnAlertResignsTheHostedViewAndTakesItsPointer() throws {
    let model = NVFocusModel()
    let (w, _) = try focusWindow(model)
    defer { quiesce(w) }
    let token = try hostedToken(w)
    w.simulateNativeFocus(.entered(token))
    let point = Point(x: Pixels(30), y: Pixels(40))
    #expect(w.nativeViewToken(at: point) == token || w.nativeViewToken(at: Point(x: Pixels(30), y: Pixels(50))) == token)
    let resigns = w.nativeFocusResigns
    model.alert = true
    w.window.setNeedsRedraw(); w.tick(); w.tick()
    #expect(w.window.drawnAlert != nil)
    #expect(w.nativeFocusResigns > resigns && w.window.focusedElement == nil, "resigned, and the element no longer focused")
    #expect(w.nativeViewToken(at: Point(x: Pixels(30), y: Pixels(50))) == nil, "no hosted view under the pointer while the alert is up")
}

// MARK: Sheet (`SV-AU`..`SV-BC`, record 484; checked at the merge-up, record 493)

@Observable @MainActor private final class NVSheetModel {
    var shown = false
    var text = ""
    var presses: [String] = []
    var withField = true
}

/// A hosted view behind a window that presents a `.sheet` with a text field and a closer.
private struct NVSheetCloser: Component {
    @Environment(\.dismiss) var dismiss
    var content: some ElementGroup { Button("Close") { dismiss() }.frame(width: Pixels(60), height: Pixels(20)) }
}

private struct NVSheetHost: Component {
    let log: NVLog
    let model: NVSheetModel
    var content: some ElementGroup {
        VStack(spacing: 4) {
            FakeRep(name: "web", log: log, fits: webSize, acceptsKey: true)
        }
        .frame(width: Pixels(300), height: Pixels(300), alignment: .topLeading)
        .onKeyPress(characters: CharacterSet(charactersIn: "qz")) { press in
            model.presses.append(press.characters)
            return .handled
        }
        .sheet(isPresented: Binding(get: { model.shown }, set: { model.shown = $0 })) {
            VStack {
                if model.withField { TextField("Sheet field", text: Binding(get: { model.text }, set: { model.text = $0 })) }
                NVSheetCloser()
            }.frame(width: Pixels(150), height: Pixels(80))
        }
    }
}

@MainActor private func sheetFocusWindow(_ model: NVSheetModel) throws -> (TestWindow, NVLog) {
    let log = NVLog()
    let w = try harnessWindow(size: sz(300, 300)) {
        ZStack(alignment: .topLeading) { NVSheetHost(log: log, model: model) }
            .frame(width: Pixels(300), height: Pixels(300), alignment: .topLeading)
    }
    log.attached = { w.attachedNativeViews.count }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return (w, log)
}

@MainActor private func hasModalSheet(_ w: TestWindow) -> Bool { w.window.lastOpenPopovers.contains(where: { $0.isModal }) }

@MainActor private func settleSheet(_ w: TestWindow) { for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() } }

/// A sheet presented over a hosted view that holds the keyboard resigns the view (the sheet seats focus in its own first
/// field, so the hosted element is no longer focused and the reconcile resigns it), the sheet's field takes focus, and typed
/// keys reach the field: neither the hosted view's key equivalent stage nor the parent's `onKeyPress` sees them.
/// Mutation: the resign branch of `reconcileNativeFocus` removed (first arm); sheet seating removed (second and third).
@Test @MainActor func aSheetResignsTheHostedViewAndKeysGoToTheSheet() throws {
    let model = NVSheetModel()
    let (w, _) = try sheetFocusWindow(model)
    defer { quiesce(w) }
    let token = try hostedToken(w)
    w.simulateNativeFocus(.entered(token))
    #expect(w.window.focusedElement == (try hostedID(w)))
    let resigns = w.nativeFocusResigns
    model.shown = true
    settleSheet(w)
    #expect(hasModalSheet(w), "a sheet is open")
    #expect(w.nativeFocusResigns == resigns + 1, "the hosted view was resigned once")
    #expect(try w.focusedElement?.label == "Sheet field", "the sheet's first field takes focus")
    w.typeText("a")
    #expect(model.text == "a", "typing goes to the sheet's field")
    #expect(!w.simulateNativeKeyEquivalent(shortcut("q")) && model.presses.isEmpty, "the parent's onKeyPress and the view see nothing")
    w.typeText("q")
    #expect(model.presses.isEmpty && model.text == "aq", "a key the parent would take goes to the sheet")
    #expect(w.nativeFocusRequests.isEmpty, "the platform was not asked to focus a view")
}

/// The sheet's scrim is over the hosted view: a press there is MetalUI's (`nativeHitTest` answers nil), where without a sheet
/// it is the view's. Mutation: the scrim's hitbox left out of the owner lookup (the hit test answers the view regardless).
@Test @MainActor func aPressOnTheScrimOverAHostedViewIsMetalUIs() throws {
    let model = NVSheetModel()
    let (w, _) = try sheetFocusWindow(model)
    defer { quiesce(w) }
    let token = try hostedToken(w)
    let over = Point(x: Pixels(30), y: Pixels(20))
    #expect(w.nativeViewToken(at: over) == token, "no sheet: the view's")
    model.shown = true
    settleSheet(w)
    #expect(hasModalSheet(w))
    #expect(w.nativeViewToken(at: over) == nil, "the scrim outranks the view")
}

/// The focus a sheet found is given back when it closes, by Escape and by `dismiss`: the hosted element is focused again and
/// the platform is asked to make its view the first responder (a `forward` or `direct` entry, not left to the next click).
/// With a field in the sheet something other than `reconcileSheets`' restore also returns focus (master's own
/// `focusIsGivenBackAfterASheetWithATextFieldCloses` does not redden without it); with none the restore is the only way.
/// Mutation: the restore removed from `reconcileSheets` (the two no-field arms).
@Test(arguments: [(true, true), (false, true), (true, false), (false, false)]) @MainActor
func focusIsGivenBackToTheHostedViewAfterASheetCloses(byEscape: Bool, withField: Bool) throws {
    let model = NVSheetModel()
    model.withField = withField
    let (w, _) = try sheetFocusWindow(model)
    defer { quiesce(w) }
    let token = try hostedToken(w)
    w.simulateNativeFocus(.entered(token))
    model.shown = true
    settleSheet(w)
    #expect(w.window.focusedElement != (try hostedID(w)))
    let requests = w.nativeFocusRequests.count
    if byEscape { w.typeKey(.escape) } else { try w.click(w.element(label: "Close")) }
    settleSheet(w)
    #expect(!model.shown && !hasModalSheet(w))
    #expect(w.window.focusedElement == (try hostedID(w)), "the hosted element is focused again")
    #expect(w.nativeFocusRequests.count == requests + 1 && w.nativeFocusRequests.last?.token == token, "and its view is asked to take the keyboard")
}

// MARK: Key equivalents

/// While a hosted view is first responder a key equivalent goes to the window's shortcut stage first (probe R9: a Button's
/// ⌘-shortcut won over the first responder's select-all and copy, and an ancestor's `onKeyPress` saw a plain key first and
/// kept it with `.handled`). ⌘ and ⌃ keys run Button shortcuts and commands, a plain key `onKeyPress` along the focus chain.
/// Mutations: the shortcut stage skipped (first arm), `onKeyPress` skipped (second), a plain key sent to shortcuts (third).
@Test @MainActor func aKeyEquivalentGoesToTheWindowsShortcutStageBeforeTheHostedView() throws {
    let model = NVFocusModel()
    let log = NVLog()
    let w = try harnessWindow(size: sz(300, 300)) {
        ZStack(alignment: .topLeading) {
            VStack {
                Button("go") { model.claimed += 1 }.keyboardShortcut("k", modifiers: .command).frame(width: Pixels(60), height: Pixels(20))
                FakeRep(name: "web", log: log, fits: webSize, acceptsKey: true)
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "qz")) { press in
                model.presses.append(press.characters)
                return press.characters == "q" ? .handled : .ignored
            }
        }.frame(width: Pixels(300), height: Pixels(300), alignment: .topLeading)
    }
    defer { quiesce(w) }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    let token = try #require(w.window.surfaceRegistry.native?.entries.values.first?.token)
    w.simulateNativeFocus(.entered(token))
    #expect(w.simulateNativeKeyEquivalent(shortcut("k", .command)) && model.claimed == 1, "a Button's ⌘ shortcut is claimed")
    #expect(!w.simulateNativeKeyEquivalent(shortcut("j", .command)), "an unbound ⌘ key is the hosted view's")
    #expect(!w.simulateNativeKeyEquivalent(shortcut("a", .command)) && model.claimed == 1, "⌘A with no shortcut reaches the view")
    #expect(w.simulateNativeKeyEquivalent(shortcut("q")) && model.presses == ["q"], "a handled plain key is the ancestor's")
    #expect(!w.simulateNativeKeyEquivalent(shortcut("z")) && model.presses == ["q", "z"], "an ignored one goes on to the view")
    #expect(!w.simulateNativeKeyEquivalent(shortcut("k")), "the shortcut needs its modifier")
}

// MARK: Cost

/// A window that hosts no view makes no focus call and installs nothing the platform could call back; a window that hosts a view
/// with no key view asks nothing of the platform either. Mutation: the reconcile asking the platform unconditionally.
@Test @MainActor func aWindowWithoutAFocusedHostedViewMakesNoFocusCall() throws {
    let plain = try harnessWindow(size: sz(200, 200)) { Button("a") {}.frame(width: Pixels(60), height: Pixels(20)) }
    defer { quiesce(plain) }
    for _ in 0..<3 { plain.window.setNeedsRedraw(); plain.tick() }
    plain.typeKey(.tab)
    #expect(plain.nativeFocusRequests.isEmpty && plain.nativeFocusResigns == 0 && plain.window.nativeViewCount == 0)
    let model = NVFocusModel()
    let (w, _) = try focusWindow(model, acceptsKey: false)
    defer { quiesce(w) }
    w.window.focus(w.window.lastFocusRegistry.tabOrder[0])
    w.typeKey(.tab)
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    #expect(w.nativeFocusRequests.isEmpty && w.nativeFocusResigns == 0, "no key view, no Tab stop, no call")
}
