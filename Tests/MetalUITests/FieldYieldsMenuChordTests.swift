import Testing
import Foundation
import Metal
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
#if canImport(AppKit)
import AppKit
@testable import MetalUIAppKit
#endif
@testable import MetalUI

// A focused text field does not take a chord an enabled command binds (ruling `KF-AR`, record 501; Alloy's ⌥⌘↓ "Next
// Repo" item). AppKit offers a main-menu item's key equivalent before a focused text view's `keyDown`, so the item wins;
// MetalUI's field editing ran before the command stage and took ⌘↓ (move to the end) whatever else was held. SwiftUI's
// probe (`docs/probes/swiftui-menu-chord-field.swift`, recorded 2026-12-10) found the menu item wins in every arm,
// enabled or disabled; MetalUI applies it to chords with ⌘, ⌃ or ⌥ held (a plain key's item is carried, divergence 261).

private func px(_ v: Float) -> Pixels { Pixels(v) }

private let upArrow = "\u{f700}", downArrow = "\u{f701}", leftArrow = "\u{f702}", rightArrow = "\u{f703}"

private func key(_ c: String, _ mods: Modifiers = []) -> InputEvent {
    .keyDown(KeyEvent(charactersIgnoringModifiers: c, characters: c, modifiers: mods, timestamp: 0))
}

@MainActor private final class Log {
    var entries: [String] = []
    var text = "abc def\nghi jkl"
    var app: App?   // the window's command table holds the app weakly
}

@MainActor private func fakeApp() throws -> (App, FakePlatform) {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    let platform = FakePlatform(device: device)
    return (App(platform: platform), platform)
}

/// The commands of Alloy's menu: ⌥⌘↓ and ⌥⌘↑ enabled, ⌘↑ enabled (a chord the field itself takes), ⌘→ disabled, and nothing on ⌘↓ or ⌘←.
@MainActor private func addCommands(_ app: App, _ log: Log) {
    app.commands {
        CommandMenu("Window") {
            Button("Next Repo") { log.entries.append("next") }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            Button("Previous Repo") { log.entries.append("previous") }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Button("Word") { log.entries.append("word") }.keyboardShortcut(.leftArrow, modifiers: [.option])
            Button("Top") { log.entries.append("top") }.keyboardShortcut(.upArrow, modifiers: [.command])
            Button("Palette") { log.entries.append("palette") }.keyboardShortcut("p", modifiers: [.command, .shift])
            Button("Off") { log.entries.append("off") }
                .keyboardShortcut(.rightArrow, modifiers: [.command]).disabled(true)
        }
    }
}

enum ChordField: CaseIterable { case single, vertical, editor }

/// An app window over one focused field, the caret at offset 2 of "abc def\nghi jkl" (the editor) or of its first line.
@MainActor private func open(_ field: ChordField, _ log: Log) throws -> (Window, FakePlatformWindow) {
    let (app, platform) = try fakeApp()
    addCommands(app, log)
    log.app = app
    let binding = Binding<String>(get: { log.text }, set: { log.text = $0 })
    let window = try app.openWindow(title: "Chord", size: Size(width: px(200), height: px(120)),
                                    startsDisplayLink: false) {
        Box {
            if field == .single {
                TextField("t", text: binding)
            } else if field == .vertical {
                TextField("t", text: binding, axis: .vertical)
            } else {
                TextEditor("t", text: binding)
            }
        }
    }
    let fake = try #require(platform.openedWindows.last)
    window.drawFrameIfNeeded()
    fake.simulateInput(key("\t"))                // focuses and selects all
    window.drawFrameIfNeeded()
    try #require(window.focusedElement != nil, "set up: the field is focused")
    fake.simulateInput(key(leftArrow))           // caret to the start
    fake.simulateInput(key(rightArrow))
    fake.simulateInput(key(rightArrow))
    window.drawFrameIfNeeded()
    log.entries = []
    try #require(caret(window) == 2, "set up: the caret is at 2, read \(caret(window))")
    return (window, fake)
}

@MainActor private func caret(_ window: Window) -> Int {
    guard let id = window.focusedElement else { return -1 }
    let state = window.editState(id)
    return state.head == state.anchor ? state.head : -1
}

/// Alloy's case: ⌥⌘↓ and ⌥⌘↑ run their items and the caret stays, in a single-line field, a vertical field (a chat
/// composer) and an editor. **Mutation:** delete the command check in `dispatchTextKey` (the caret goes to the end or the
/// start, the item never runs: red).
@MainActor
@Test(arguments: ChordField.allCases)
func anOptionCommandArrowItemWinsOverAFocusedField(_ field: ChordField) throws {
    let log = Log()
    let (window, fake) = try open(field, log)
    defer { window.drawFrameIfNeeded() }   // a pending build would leak into other tests' transaction checks
    #expect(fake.simulateInput(key(downArrow, [.command, .option])), "claimed")
    #expect(log.entries == ["next"], "\(field): the item ran: \(log.entries)")
    #expect(caret(window) == 2, "\(field): the caret did not move: \(caret(window))")
    #expect(fake.simulateInput(key(upArrow, [.command, .option])))
    #expect(log.entries == ["next", "previous"], "\(field): \(log.entries)")
    #expect(caret(window) == 2, "\(field): the caret did not move up: \(caret(window))")
}

/// A chord the field itself would take (⌘↑, to the start) runs its item instead, the caret unmoved (probe: the item won
/// in every arm). Unlike ⌥⌘↓ this does not pass on through `TextEditing`'s own ⌥⌘ guard, so it pins the yield alone.
/// **Mutation:** delete the command check in `dispatchTextKey` (the caret goes to 0, the item never runs: red).
@MainActor
@Test(arguments: ChordField.allCases)
func anItemOnAChordTheFieldTakesWinsOverTheField(_ field: ChordField) throws {
    let log = Log()
    let (window, fake) = try open(field, log)
    defer { window.drawFrameIfNeeded() }   // a pending build would leak into other tests' transaction checks
    #expect(fake.simulateInput(key(upArrow, [.command])))
    #expect(log.entries == ["top"], "\(field): \(log.entries)")
    #expect(caret(window) == 2, "\(field): the caret did not move: \(caret(window))")
}

/// ⌥ on a non-text key still looks: an item on ⌥← (a word move in a field) wins over it, the caret unmoved; while ⌥ on a
/// printable key stays the field's. **Mutation:** make `mayBeAMenuChord` false for ⌥ (the field takes ⌥←: red).
@MainActor
@Test(arguments: ChordField.allCases)
func anItemOnAnOptionArrowWinsOverTheField(_ field: ChordField) throws {
    let log = Log()
    let (window, fake) = try open(field, log)
    defer { window.drawFrameIfNeeded() }
    fake.simulateInput(key(leftArrow, [.option]))
    #expect(log.entries == ["word"], "\(field): \(log.entries)")
    #expect(caret(window) == 2, "\(field): the caret did not move: \(caret(window))")
}

/// With no item on ⌘↓ the field still moves to the end (and ⌘← to the start): the rule takes only chords an item owns.
/// **Mutation:** decline every modified key in `dispatchTextKey` (the caret stays: red).
@MainActor
@Test(arguments: ChordField.allCases)
func aChordNoItemOwnsStillMovesTheCaret(_ field: ChordField) throws {
    let log = Log()
    let (window, fake) = try open(field, log)
    defer { window.drawFrameIfNeeded() }   // a pending build would leak into other tests' transaction checks
    fake.simulateInput(key(downArrow, [.command]))
    #expect(caret(window) == log.text.count, "\(field): ⌘↓ moved to the end: \(caret(window))")
    fake.simulateInput(key(leftArrow, [.command]))
    // From the end, ⌘← is the start of the last line: 8 in the two multi-line fields, 0 in the single-line one.
    #expect(caret(window) == (field == .single ? 0 : 8), "\(field): ⌘← moved to its line start: \(caret(window))")
    #expect(log.entries.isEmpty, "no item ran: \(log.entries)")
}

/// A disabled item still owns its chord (probe `D1`: ⌘→ over a disabled item moved nothing and ran nothing): the field
/// yields the key and the item does not run. With no item, ⌘→ goes to the line end. **Mutation:** leave a disabled
/// item's shortcut out of `MenuBarModel.number` (the field takes the key and the caret moves: red).
@MainActor
@Test(arguments: ChordField.allCases)
func aDisabledItemTakesTheFieldsKeyAndRunsNothing(_ field: ChordField) throws {
    let log = Log()
    let (window, fake) = try open(field, log)
    defer { window.drawFrameIfNeeded() }   // a pending build would leak into other tests' transaction checks
    fake.simulateInput(key(rightArrow, [.command]))
    #expect(caret(window) == 2, "\(field): the disabled item's chord left the caret: \(caret(window))")
    #expect(log.entries.isEmpty, "the disabled item did not run: \(log.entries)")
}

/// ⌥⌘↓ and ⌥⌘↑ with no item are not ⌘↓ and ⌘↑ (probe: the caret stayed at 2). **Mutation:** delete the guard in
/// `TextEditing.key` (the caret goes to the end or the start: red).
@MainActor
@Test(arguments: ChordField.allCases)
func anOptionCommandVerticalArrowWithNoItemMovesNothing(_ field: ChordField) throws {
    let log = Log()
    let (window, fake) = try open(field, log)
    defer { window.drawFrameIfNeeded() }   // a pending build would leak into other tests' transaction checks
    window.commandItemOwns = nil
    fake.simulateInput(key(downArrow, [.command, .option]))
    fake.simulateInput(key(upArrow, [.command, .option]))
    #expect(caret(window) == 2, "\(field): ⌥⌘↓ and ⌥⌘↑ moved nothing: \(caret(window))")
}

/// A key with no ⌘, ⌃ or ⌥ never asks the command table: a plain arrow and a shifted letter reach the field with no
/// lookup. **Mutation:** drop the modifier test (the lookup count rises: red).
@MainActor
@Test func plainTypingAndArrowsNeverConsultTheCommandTable() throws {
    let log = Log()
    let (window, fake) = try open(.single, log)
    defer { window.drawFrameIfNeeded() }
    var lookups = 0
    let inner = window.commandItemOwns
    window.commandItemOwns = { lookups += 1; return inner?($0) ?? false }
    fake.simulateInput(key(downArrow))
    fake.simulateInput(key(leftArrow, [.shift]))
    #expect(lookups == 0, "no table lookup for plain keys: \(lookups)")
    fake.simulateInput(key(downArrow, [.command]))
    #expect(lookups > 0, "a ⌘ key does look")
}

#if canImport(Darwin)
private let costRequestsPin = 1

/// The control and the branch of one cost test: the same window and the same step, first with `commandItemOwns` nil
/// (master's path, which had no lookup), then with the app's lookup set. Requests are exact for both; allocations of the
/// branch are at or below the control's. The absolute pin (677 and 1406 here) failed on CI's runner, which allocates
/// differently, so the control is measured in the same process.
@MainActor
private func measureAgainstControl(_ window: Window, step: () -> Void, requests: () -> Int) -> (control: Int, branch: Int) {
    let owns = window.commandItemOwns
    for _ in 0..<4 { step() }
    window.commandItemOwns = nil
    var controlRequests = -1
    let control = countAllocations {
        step()
        controlRequests = requests()
    } ?? 0
    window.commandItemOwns = owns
    step()
    var branchRequests = -1
    let branch = countAllocations {
        step()
        branchRequests = requests()
    } ?? 0
    print("FieldYieldsMenuChord cost: requests \(controlRequests)/\(branchRequests) allocations control \(control) branch \(branch)")
    #expect(controlRequests == costRequestsPin, "control requests \(controlRequests)")
    #expect(branchRequests == costRequestsPin, "branch requests \(branchRequests)")
    return (control, branch)
}

/// The cost of a focused field under typing and a plain arrow: element requests exact and allocations at or below the
/// same window with no lookup (master's path), measured in the same process (the check is behind a modifier test).
/// **Mutation:** make `mayBeAMenuChord` always true (the menu bar is evaluated per key: red).
@MainActor
@Test func aFocusedFieldUnderTypingAndAnArrowCostsWhatItDid() throws {
    let log = Log()
    let (window, fake) = try open(.single, log)
    defer { window.drawFrameIfNeeded() }
    var requests = -1
    window.testingOnFrameAdopted { requests = $0.elementRequests }
    func step() {
        fake.simulateInput(key(downArrow))
        fake.simulateInput(.textInput("x"))
        fake.simulateInput(key("\u{7f}"))   // back out the "x" so every step starts from the same text
        window.drawFrameIfNeeded()
    }
    let (control, branch) = measureAgainstControl(window, step: step) { requests }
    #expect(branch <= control, "allocations \(branch) against the control's \(control)")
}

/// ⌥-typing is ordinary typing (⌥e's accent, a Polish or German layout's ⌥-letters): a focused field taking ⌥e, ⌥a and ⌥2
/// as keys (with the printable characters they type) never asks the command table, so a frame of them costs what the
/// same keys cost with no lookup, measured in the same process. **Mutation:** gate on a bare ⌥ again (the menu bar is
/// evaluated per key, +306 each: red).
@MainActor
@Test func aFocusedFieldTakingOptionTypedCharactersCostsWhatItDid() throws {
    let log = Log()
    let (window, fake) = try open(.single, log)
    defer { window.drawFrameIfNeeded() }
    var requests = -1
    window.testingOnFrameAdopted { requests = $0.elementRequests }
    func typed(_ base: String, _ produced: String, _ mods: Modifiers) -> InputEvent {
        .keyDown(KeyEvent(charactersIgnoringModifiers: base, characters: produced, modifiers: mods, timestamp: 0))
    }
    func step() {
        fake.simulateInput(typed("e", "´", [.option]))
        fake.simulateInput(typed("a", "å", [.option]))
        fake.simulateInput(typed("2", "™", [.option]))
        window.drawFrameIfNeeded()
    }
    let (control, branch) = measureAgainstControl(window, step: step) { requests }
    #expect(branch <= control, "allocations \(branch) against the control's \(control)")
}
#endif

#if canImport(AppKit)
@MainActor private final class AppKitSignal: AccessibilityClientSignal {
    func observe(_ handler: @escaping @MainActor (Bool) -> Void) { handler(false) }
}

/// The real path: a real `AppKitPlatform` window whose `MetalHostView` is first responder, a focused `TextField`, and
/// ⌥⌘↓ offered through AppKit's own `performKeyEquivalent` runs the app command and leaves the caret. ⌘↓ with no item
/// still moves it. **Mutation:** delete the command check in `dispatchTextKey` (the command never runs: red).
@MainActor
@Test func aRealHostViewOffersAnOwnedChordToTheCommandNotTheField() throws {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    installAppKitEventSignal()
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let platform = AppKitPlatform(device: device, accessibilitySignal: { AppKitSignal() })
    let app = App(platform: platform)
    let log = Log()
    addCommands(app, log)
    let binding = Binding<String>(get: { log.text }, set: { log.text = $0 })
    let window = try app.openWindow(title: "Chord \(UUID().uuidString)", size: Size(width: px(300), height: px(120)),
                                    startsDisplayLink: false) { Box { TextField("t", text: binding) } }
    let appKit = try #require(window.platformWindow as? AppKitWindow)
    let nsWindow = try #require(appKit.hostView.window)
    try #require(nsWindow.makeFirstResponder(appKit.hostView), "the host view is first responder")
    defer { window.drawFrameIfNeeded() }
    window.drawFrameIfNeeded()
    let view = appKit.hostView
    func chord(_ c: String, code: UInt16, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                      windowNumber: nsWindow.windowNumber, context: nil, characters: c,
                                      charactersIgnoringModifiers: c, isARepeat: false, keyCode: code))
    }
    let arrows: NSEvent.ModifierFlags = [.function, .numericPad]
    _ = view.performKeyEquivalent(with: try chord("\t", code: 48, []))   // not a key equivalent: no ⌘
    window.focus(try #require(window.lastFocusRegistry.tabOrder.first))
    window.drawFrameIfNeeded()
    try #require(window.focusedElement != nil, "set up: the field is focused")
    _ = window.platformWindow.onInput?(key(leftArrow))
    _ = window.platformWindow.onInput?(key(rightArrow))
    _ = window.platformWindow.onInput?(key(rightArrow))
    window.drawFrameIfNeeded()
    let before = caret(window)
    #expect(view.performKeyEquivalent(with: try chord(downArrow, code: 125, arrows.union([.command, .option]))),
            "the window claims the owned chord")
    #expect(log.entries == ["next"], "the command ran: \(log.entries)")
    #expect(caret(window) == before, "the caret did not move: \(before) -> \(caret(window))")
    _ = view.performKeyEquivalent(with: try chord(downArrow, code: 125, arrows.union([.command])))
    #expect(caret(window) == log.text.count, "⌘↓ with no item moves to the end: \(caret(window))")
    withExtendedLifetime(app) {}
}
#endif

/// An input method's composition keeps the field's keys (`KF-AS`; Alloy's `doesNotOpenDuringCompositionInATextField` and
/// `globalKeysWaitOutIMEComposition`): with marked text in the field ⌘⇧P and ⌥⌘↓ run no item and the marked text
/// stays; once it commits the same chords run their items (`KF-AR`). **Mutation:** drop the composition test in
/// `dispatchTextKey`'s yield (the items run mid-composition: red).
@MainActor
@Test(arguments: ChordField.allCases)
func aCommandItemWaitsOutAnInputMethodsComposition(_ field: ChordField) throws {
    let log = Log()
    let (window, fake) = try open(field, log)
    defer { window.drawFrameIfNeeded() }
    fake.simulateInput(.textComposition(TextComposition(text: "に", selection: 1..<1)))
    window.drawFrameIfNeeded()
    let id = try #require(window.focusedElement)
    try #require(!window.editState(id).composition.text.isEmpty, "set up: marked text is present")
    fake.simulateInput(key("p", [.command, .shift]))
    fake.simulateInput(key(downArrow, [.command, .option]))
    #expect(log.entries.isEmpty, "\(field): no item ran mid-composition: \(log.entries)")
    #expect(window.editState(id).composition.text == "に", "\(field): the marked text is intact")
    fake.simulateInput(.textInput("に"))
    window.drawFrameIfNeeded()
    try #require(window.editState(id).composition.text.isEmpty, "set up: committed")
    fake.simulateInput(key("p", [.command, .shift]))
    fake.simulateInput(key(downArrow, [.command, .option]))
    #expect(log.entries == ["palette", "next"], "\(field): after the commit the items run: \(log.entries)")
}
