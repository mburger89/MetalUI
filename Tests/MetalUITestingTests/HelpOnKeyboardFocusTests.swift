import Foundation
@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Observation
import Testing

// Record 530 (`MN-AY`): `.helpOnKeyboardFocus()` also shows `.help`'s tooltip for the control Tab lands on. SwiftUI
// shows none (`docs/probes/swiftui-help-keyboard-focus.swift`), so it is opt-in. Headless through `TestWindow`, on
// every platform; the clock is the harness's, nothing sleeps.

private let tooltipDelay = TooltipPlacement.delay

/// Two buttons, the first explaining itself, in a 400 x 300 window.
private struct Buttons: Component {
    var optedIn = true
    var content: some ElementGroup {
        VStack(spacing: Pixels(8)) {
            Button("One") {}.help("First help")
            Button("Two") {}.help("Second help")
            Button("Three") {}
        }
        .helpOnKeyboardFocus(optedIn)
    }
}

@MainActor private func open<Page: ElementGroup>(_ page: @escaping @MainActor () -> Page) throws -> TestWindow {
    let w = try harnessWindow { VStack(spacing: Pixels(0)) { page() } }
    w.clearTheFirstDrawSeat()
    return w
}

extension TestWindow {
    /// The element ids of the first `count` Tab stops, leaving nothing focused.
    fileprivate func tabStops(_ count: Int) throws -> [GlobalElementID] {
        let stops = try (0..<count).map { _ in
            typeKey(.tab)
            return try #require(window.focusedElement)
        }
        window.focus(nil)
        tick()
        return stops
    }
    fileprivate var shownHelp: String? { window.visibleTooltip?.text }
    /// Passes the tooltip's delay: the stamping tick has been taken by the key that moved focus.
    fileprivate func waitForHelp() { advance(by: tooltipDelay) }
}

@MainActor @Test func tabShowsTheFocusedControlsHelpAfterTheDelay() throws {
    let w = try open { Buttons() }
    w.typeKey(.tab)
    #expect(w.shownHelp == nil, "not at once")
    w.advance(by: tooltipDelay - 0.1)
    #expect(w.shownHelp == nil, "not before the delay")
    w.advance(by: 0.11)
    #expect(w.shownHelp == "First help")
    w.typeKey(.tab)
    #expect(w.shownHelp == nil, "the next Tab hides it")
    w.waitForHelp()
    #expect(w.shownHelp == "Second help")
    w.typeKey(.tab, modifierFlags: .shift)
    w.waitForHelp()
    #expect(w.shownHelp == "First help", "Shift-Tab too")
}

@MainActor @Test func aControlWithNoHelpShowsNothing() throws {
    let w = try open { Buttons() }
    w.typeKey(.tab, modifierFlags: .shift)   // the last: no help
    w.waitForHelp()
    #expect(w.shownHelp == nil)
}

@MainActor @Test func withoutTheModifierOrUnderFalseTabShowsNothing() throws {
    for optedIn in [false] {
        let w = try open { Buttons(optedIn: optedIn) }
        w.typeKey(.tab)
        w.waitForHelp()
        #expect(w.shownHelp == nil)
    }
    let w = try open { VStack { Button("One") {}.help("First help") } }
    w.typeKey(.tab)
    w.waitForHelp()
    #expect(w.shownHelp == nil)
}

@MainActor @Test func theNearestHelpAndTheNearestWriterDecide() throws {
    let w = try open {
        VStack(spacing: Pixels(8)) {
            Button("Plain") {}
            Button("Quiet") {}.help("Own, opted out").helpOnKeyboardFocus(false)
        }
        .help("The container's").helpOnKeyboardFocus()
    }
    w.typeKey(.tab)
    w.waitForHelp()
    #expect(w.shownHelp == "The container's", "an ancestor's help explains its child")
    w.typeKey(.tab)
    w.waitForHelp()
    #expect(w.shownHelp == nil, "its own help, opted out, hides the container's")
}

@MainActor @Test func theProposalPathAndATextFieldShowTheirHelp() throws {
    let w = try open {
        VStack(spacing: Pixels(8)) {
            TextField("name", text: .constant("")).help("Field help")
            ProposalText("focus me").focusable().help("Proposal help")
        }
        .helpOnKeyboardFocus()
    }
    w.typeKey(.tab)
    w.waitForHelp()
    #expect(w.shownHelp == "Field help")
    w.typeKey(.tab)
    w.waitForHelp()
    #expect(w.shownHelp == "Proposal help")
}

@MainActor @Test func focusThatDidNotComeByKeyboardShowsNothing() throws {
    let w = try open { Buttons() }
    let one = try w.element(label: "One")
    try w.click(one)
    w.waitForHelp()
    w.waitForHelp()
    w.exitPointer()
    #expect(w.shownHelp == nil, "a click")
    w.window.focus(nil); w.tick()
    try w.focus(try w.element(label: "Two"))
    w.waitForHelp()
    #expect(w.window.focusedElement != nil)
    #expect(w.shownHelp == nil, "an accessibility focus")
    w.window.focus(nil); w.tick()
    let stops = try w.tabStops(1)
    w.window.focus(stops[0]); w.tick()
    w.waitForHelp()
    #expect(w.shownHelp == nil, "focus(_:)")
}

private struct FocusStateButtons: Component {
    @FocusState var focused: Bool
    var content: some ElementGroup {
        VStack {
            Button("Move") { focused = true }.keyboardShortcut("m", modifiers: .command)
            Button("Target") {}.help("Target help").focused($focused)
        }
        .helpOnKeyboardFocus()
    }
}

@MainActor @Test func focusStateMovingFocusShowsNothing() throws {
    let w = try open { FocusStateButtons() }
    w.typeKey("m", modifierFlags: .command)
    w.tick()
    w.waitForHelp()
    #expect(w.window.focusedElement != nil, "control: focus moved")
    #expect(w.shownHelp == nil)
}

/// Every way the tooltip goes, each from the shown state.
@MainActor @Test(arguments: ["key", "text", "press", "rightPress", "otherPress", "wheel", "pinch", "rotate",
                             "focus(nil)", "focus(other)", "resign"])
func eachHideTriggerHidesTheTooltip(_ trigger: String) throws {
    let w = try open { Buttons() }
    let stops = try w.tabStops(2)
    w.typeKey(.tab)
    w.waitForHelp()
    try #require(w.shownHelp == "First help")
    let empty = pt(5, 295)
    switch trigger {
    case "key": w.typeKey("x")
    case "text": w.typeText("x")
    case "press": w.click(at: empty)
    case "rightPress": w.rightClick(at: empty)
    case "otherPress": w.otherClick(at: empty)
    case "wheel": w.scroll(at: empty, byDeltaX: 0, deltaY: 5)
    case "pinch": w.magnify(at: empty, by: 0.2)
    case "rotate": w.rotate(at: empty, byDegrees: 10)
    case "focus(nil)": w.window.focus(nil); w.tick()
    case "focus(other)": w.window.focus(stops[1]); w.tick()
    default: w.setControlActiveState(.inactive)
    }
    #expect(w.shownHelp == nil, "\(trigger) hides it")
    w.waitForHelp()
    #expect(w.shownHelp == nil, "\(trigger): and it does not come back")
}

@MainActor @Test func aHideTriggerDuringTheWaitCancelsIt() throws {
    for trigger in ["press", "focus(nil)", "resign"] {
        let w = try open { Buttons() }
        w.typeKey(.tab)
        switch trigger {
        case "press": w.click(at: pt(5, 295))
        case "focus(nil)": w.window.focus(nil); w.tick()
        default: w.setControlActiveState(.inactive)
        }
        w.waitForHelp()
        #expect(w.shownHelp == nil, "\(trigger)")
    }
}

@MainActor @Test func pointerMovesKeepItUntilTheyEnterAHelpRegion() throws {
    let w = try open { Buttons() }
    w.typeKey(.tab)
    w.waitForHelp()
    w.hover(at: pt(5, 295))
    w.hover(at: pt(8, 290))
    #expect(w.shownHelp == "First help", "moves over nothing leave it")
    w.pressModifiers(.shift)
    w.send(.keyUp(KeyEvent(charactersIgnoringModifiers: "\t", characters: "\t", modifiers: [], timestamp: 0)))
    #expect(w.shownHelp == "First help", "a modifier and a key release leave it")
    try w.hover(try w.element(label: "Two"))
    #expect(w.shownHelp == nil, "the pointer takes over")
    w.tick()
    w.advance(by: tooltipDelay)
    #expect(w.shownHelp == "Second help", "with its own delay")
}

private final class Flag { var shown = true }

private struct Vanishing: Component {
    let flag: Flag
    var content: some ElementGroup {
        VStack {
            if flag.shown { Button("One") {}.help("First help") }
            Button("Two") {}
        }
        .helpOnKeyboardFocus()
    }
}

@MainActor @Test func theElementGoingAwayHidesIt() throws {
    let flag = Flag()
    let w = try open { Vanishing(flag: flag) }
    w.typeKey(.tab)
    w.waitForHelp()
    try #require(w.shownHelp == "First help")
    flag.shown = false
    w.window.setNeedsRedraw(); w.tick(); w.tick()
    #expect(w.shownHelp == nil)
}

private final class Shifting { var text = "First help"; var above: Float = 0 }

private struct Shifts: Component {
    let state: Shifting
    var content: some ElementGroup {
        VStack {
            if state.above > 0 { Button("Spacer") {}.frame(height: Pixels(state.above)).disabled(true) }
            Button("One") {}.help(state.text)
        }
        .helpOnKeyboardFocus()
    }
}

/// The element stays focused, but it moves or explains something else: the shown tooltip no longer describes it.
/// Mutation: no validation after a build.
@MainActor @Test(arguments: ["moved", "new text"])
func aFocusedElementThatChangedHidesIt(_ change: String) throws {
    let state = Shifting()
    let w = try open { Shifts(state: state) }
    w.typeKey(.tab)
    w.waitForHelp()
    try #require(w.shownHelp == "First help")
    let focused = w.window.focusedElement
    if change == "moved" { state.above = 40 } else { state.text = "Other help" }
    w.window.setNeedsRedraw(); w.tick(); w.tick()
    try #require(w.window.focusedElement == focused, "control: focus stays")
    #expect(w.shownHelp == nil, "\(change)")
}

/// Below the element, leading-aligned, 4 points clear; above it where it does not fit; inside the window.
@Test func theAnchorIsBelowTheElementAndFlips() {
    let window = sz(400, 300), size = sz(100, 20)
    let low = TooltipPlacement.origin(anchor: rect(50, 100, 60, 24), size: size, window: window, mirrored: false)
    #expect(low == pt(50, 128))
    let flipped = TooltipPlacement.origin(anchor: rect(50, 270, 60, 24), size: size, window: window, mirrored: false)
    #expect(flipped == pt(50, 246))
    let right = TooltipPlacement.origin(anchor: rect(380, 100, 20, 24), size: size, window: window, mirrored: false)
    #expect(right == pt(296, 128), "clamped with the margin")
    let mirrored = TooltipPlacement.origin(anchor: rect(200, 100, 60, 24), size: size, window: window, mirrored: true)
    #expect(mirrored == pt(160, 128), "trailing edges meet under right-to-left")
}

@MainActor @Test func theShownTooltipSitsUnderTheFocusedControl() throws {
    let w = try open { Buttons() }
    w.typeKey(.tab)
    w.waitForHelp()
    let frame = try #require(w.window.visibleTooltip).frame
    let button = try w.element(label: "One").frame
    #expect(frame.origin.x == button.origin.x)
    #expect(frame.origin.y == Pixels(button.origin.y.value + button.size.height.value + 4))
}

// MARK: - Cost

/// The wait draws nothing, the tooltip's appearance draws one frame, and then the link is paused.
@MainActor @Test func theWaitDrawsNoFrameAndTheShownWindowPausesTheLink() throws {
    let w = try open { Buttons() }
    w.typeKey(.tab)
    w.tick()
    let drawn = w.framesDrawn
    #expect(w.platformWindow.displayLinkPauses.last == false, "ticking for the deadline")
    for _ in 0..<5 { w.advance(by: tooltipDelay / 10) }
    #expect(w.framesDrawn == drawn, "no frame while waiting")
    #expect(w.platformWindow.displayLinkPauses.last == false)
    w.advance(by: tooltipDelay)
    #expect(w.shownHelp == "First help")
    #expect(w.framesDrawn == drawn + 1, "one frame shows it")
    w.tick()
    #expect(w.platformWindow.displayLinkPauses.last == true, "paused once shown")
    let asked = w.platformWindow.displayLinkPauses.count
    for _ in 0..<5 { w.advance(by: 1) }
    #expect(w.framesDrawn == drawn + 1)
    #expect(w.platformWindow.displayLinkPauses.count == asked + 5, "each forced tick only pauses again")
    #expect(w.platformWindow.displayLinkPauses.last == true)
}

@MainActor @Observable private final class Presented {
    var menu = false
    var alert = false
}

/// A button with help, beside a menu and an alert that only code presents.
private struct CodePresented: Component {
    let state: Presented
    var content: some ElementGroup {
        VStack(spacing: Pixels(8)) {
            Button("One") {}.help("First help")
            Menu(isPresented: Binding(get: { state.menu }, set: { state.menu = $0 })) {
                Button("Item") {}
            } label: {
                Text("Menu")
            }
        }
        .alert("Alert", isPresented: Binding(get: { state.alert }, set: { state.alert = $0 })) {
            Button("OK") {}
        }
        .helpOnKeyboardFocus()
    }
}

/// A menu (native or drawn) or the drawn alert, opened by code, hides a shown tooltip and cancels a waiting one.
/// Mutations: the `menuSession` `didSet`'s dismissal (the native menu arm: no frame follows its open), the drawn
/// alert's `hideTooltip()`.
@MainActor @Test(arguments: ["native menu", "drawn menu", "drawn alert"])
func aMenuOrAlertOpenedByCodeHidesTheTooltip(_ what: String) throws {
    for waiting in [false, true] {
        let state = Presented()
        let options = HeadlessPlatformWindow.Options(presentsMenusNatively: what == "native menu", presentsAlertsNatively: false)
        let w = try harnessWindow(options: options) { VStack(spacing: Pixels(0)) { CodePresented(state: state) } }
        w.clearTheFirstDrawSeat()
        w.typeKey(.tab)
        if !waiting {
            w.waitForHelp()
            try #require(w.shownHelp == "First help")
        }
        if what == "drawn alert" { state.alert = true } else { state.menu = true }
        w.window.setNeedsRedraw(); w.tick()   // off Apple the observed write alone has not dirtied by this tick
        if what == "native menu" { try #require(w.presentedMenu != nil, "control: it opened") }
        if what == "drawn menu" { try #require(w.window.menuSession != nil, "control: it opened") }
        if what == "drawn alert" { try #require(w.window.drawnAlert != nil, "control: it opened") }
        #expect(w.shownHelp == nil, "\(what), waiting \(waiting)")
        w.waitForHelp()
        #expect(w.shownHelp == nil, "\(what), waiting \(waiting): and it does not come back")
    }
}
