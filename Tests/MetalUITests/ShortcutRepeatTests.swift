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

// `.keyboardShortcut(..., repeats: false)` (ruling `KF-AV`, record 527; Plexus's ⌘R, which adds a job per key repeat). SwiftUI
// runs a held shortcut once per repeat (`docs/probes/swiftui-command-repeat.swift`) and offers no option, so the default stays
// and `repeats: false` is MetalUI's (class M): the press runs once, its autorepeats run nothing and are consumed.

private func px(_ v: Float) -> Pixels { Pixels(v) }

private let downArrow = "\u{f701}"

private func key(_ c: String, _ mods: Modifiers = [], repeating: Bool = false) -> InputEvent {
    .keyDown(KeyEvent(charactersIgnoringModifiers: c, characters: c, modifiers: mods, isRepeat: repeating, timestamp: 0))
}

private func release(_ c: String, _ mods: Modifiers = []) -> InputEvent {
    .keyUp(KeyEvent(charactersIgnoringModifiers: c, characters: c, modifiers: mods, timestamp: 0))
}

@MainActor private final class Log {
    var entries: [String] = []
    var text = "abc def"
    var unhandled: [String] = []
    var disabled = false
}

@Observable @MainActor private final class Model {
    var shown = true
    var enabled = true
}

@MainActor private func fakeApp(native: Bool = true) throws -> (App, FakePlatform) {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    let platform = FakePlatform(device: device)
    platform.menuBarIsNative = native
    return (App(platform: platform), platform)
}

/// An app's window over `content`, drawn once, with what nothing claimed recorded in `log.unhandled`.
@MainActor private func open<Root: Element>(_ app: App, _ platform: FakePlatform, _ log: Log,
                                            _ content: @escaping @MainActor () -> Root) throws
    -> (Window, FakePlatformWindow) {
    let window = try app.openWindow(title: "Repeat", size: Size(width: px(200), height: px(120)),
                                    startsDisplayLink: false, content: content)
    let fake = try #require(platform.openedWindows.last)
    window.onInput = { event in
        if case .keyDown(let k) = event { log.unhandled.append(k.charactersIgnoringModifiers) }
        return false
    }
    window.drawFrameIfNeeded()
    return (window, fake)
}

/// One held press of `c`: a down, `repeats` autorepeats and an up. Returns each keyDown's answer.
@MainActor private func hold(_ fake: FakePlatformWindow, _ c: String, _ mods: Modifiers = .command, repeats: Int = 3) -> [Bool] {
    var claimed = [fake.simulateInput(key(c, mods))]
    for _ in 0..<repeats { claimed.append(fake.simulateInput(key(c, mods, repeating: true))) }
    fake.simulateInput(release(c, mods))
    return claimed
}

private let claimedAll = [true, true, true, true]

// MARK: - Command items

/// Plexus's ⌘R and ⇧⌘R: the press runs once, its repeats run nothing and are claimed (nothing hears them), and a release
/// and a fresh press runs again. On the native bar's window stage and on the drawn bar's (a platform that declines a menu bar).
/// **Mutation:** drop the `repeats` test in `dispatchCommandShortcut` and the latch (each repeat runs: red).
@MainActor
@Test(arguments: [true, false])
func aCommandItemThatDoesNotRepeatRunsOncePerPress(_ native: Bool) throws {
    let log = Log()
    let (app, platform) = try fakeApp(native: native)
    app.commands {
        CommandMenu("Job") {
            Button("Run") { log.entries.append("run") }.keyboardShortcut("r", repeats: false)
            Button("Again") { log.entries.append("again") }
                .keyboardShortcut("r", modifiers: [.command, .shift], repeats: false)
        }
    }
    let (window, fake) = try open(app, platform, log) { Box { Text("x") } }
    defer { window.drawFrameIfNeeded() }
    #expect(hold(fake, "r") == claimedAll)
    #expect(log.entries == ["run"], "\(log.entries)")
    #expect(hold(fake, "r", [.command, .shift]) == claimedAll)
    #expect(hold(fake, "r") == claimedAll)
    #expect(log.entries == ["run", "again", "run"], "\(log.entries)")
    #expect(log.unhandled == [], "\(log.unhandled)")
    withExtendedLifetime(app) {}
}

/// The default, and `repeats: true`, run once per keyDown as SwiftUI does; Undo replaced by a command repeats as before,
/// also after a non-repeating press. **Mutation:** make `repeats` default to `false` on the old overload (red).
@MainActor
@Test func theDefaultOverloadStillRunsOncePerRepeat() throws {
    let log = Log()
    let (app, platform) = try fakeApp()
    app.commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { log.entries.append("undo") }.keyboardShortcut("z")
        }
        CommandMenu("Job") {
            Button("Run") { log.entries.append("run") }.keyboardShortcut("r", repeats: false)
            Button("Plain") { log.entries.append("plain") }.keyboardShortcut("p")
            Button("Yes") { log.entries.append("yes") }.keyboardShortcut("y", repeats: true)
        }
    }
    let (window, fake) = try open(app, platform, log) { Box { Text("x") } }
    defer { window.drawFrameIfNeeded() }
    #expect(hold(fake, "r") == claimedAll)
    for c in ["p", "y", "z"] { #expect(hold(fake, c) == claimedAll) }
    #expect(log.entries == ["run"] + Array(repeating: "plain", count: 4) + Array(repeating: "yes", count: 4)
                + Array(repeating: "undo", count: 4), "\(log.entries)")
    withExtendedLifetime(app) {}
}

/// The last `.keyboardShortcut` written wins whole: an earlier `repeats: false` does not survive a plain one, and a later
/// `repeats: false` replaces a plain one. **Mutation:** keep the flag across the plain overload (red).
@MainActor
@Test func theLastShortcutWrittenDecidesWhetherItRepeats() throws {
    let log = Log()
    let (app, platform) = try fakeApp()
    let (window, fake) = try open(app, platform, log) {
        VStack {
            Button("A") { log.entries.append("a") }.keyboardShortcut("a", repeats: false).keyboardShortcut("a")
            Button("B") { log.entries.append("b") }.keyboardShortcut("b").keyboardShortcut("b", repeats: false)
        }
    }
    defer { window.drawFrameIfNeeded() }
    _ = hold(fake, "a")
    _ = hold(fake, "b")
    #expect(log.entries == ["a", "a", "a", "a", "b"], "\(log.entries)")
}

/// A repeat reaches a window that never saw the press (a second window the press opened): the item's own flag consumes it.
/// Also the same for a `Button`. **Mutation:** keep only the latch and drop the `repeats` tests at the two match sites (red).
@MainActor
@Test func aWindowThatNeverSawThePressStillIgnoresItsRepeats() throws {
    let log = Log()
    let (app, platform) = try fakeApp()
    app.commands { CommandMenu("Job") { Button("New") { log.entries.append("new") }.keyboardShortcut("n", repeats: false) } }
    let (window, fake) = try open(app, platform, log) {
        Button("B") { log.entries.append("button") }.keyboardShortcut("b", repeats: false)
    }
    defer { window.drawFrameIfNeeded() }
    #expect(fake.simulateInput(key("n", .command, repeating: true)))
    #expect(fake.simulateInput(key("b", .command, repeating: true)))
    #expect(log.entries == [] && log.unhandled == [], "\(log.entries) \(log.unhandled)")
    withExtendedLifetime(app) {}
}

/// A disabled item runs nothing on a press or a repeat, and claims what a disabled item claimed before (nothing).
@MainActor
@Test func aDisabledItemThatDoesNotRepeatRunsNothing() throws {
    let log = Log()
    let (app, platform) = try fakeApp()
    app.commands {
        CommandMenu("Job") {
            Button("Off") { log.entries.append("off") }.keyboardShortcut("o", repeats: false).disabled(true)
        }
    }
    let (window, fake) = try open(app, platform, log) { Box { Text("x") } }
    defer { window.drawFrameIfNeeded() }
    #expect(hold(fake, "o") == [false, false, false, false])
    #expect(log.entries == [])
    withExtendedLifetime(app) {}
}

/// An item whose action disables it: the press ran, so its repeats are consumed still (no beep, nothing behind hears them),
/// for a command item and a `Button`. **Mutation:** delete the latch check (the repeats go unclaimed: red).
@MainActor
@Test func aShortcutWhoseActionDisablesItStillOwnsItsRepeats() throws {
    let log = Log()
    let (app, platform) = try fakeApp()
    app.commands {
        CommandMenu("Job") {
            Button("Run") { log.entries.append("run"); log.disabled = true }
                .keyboardShortcut("r", repeats: false).disabled(log.disabled)
        }
    }
    let model = Model()
    let (window, fake) = try open(app, platform, log) {
        Button("B") { log.entries.append("button"); model.enabled = false }
            .keyboardShortcut("b", repeats: false).disabled(!model.enabled)
    }
    defer { window.drawFrameIfNeeded() }
    #expect(fake.simulateInput(key("r", .command)))
    window.drawFrameIfNeeded()
    #expect(fake.simulateInput(key("r", .command, repeating: true)), "the command's repeat is consumed")
    #expect(fake.simulateInput(key("b", .command)))
    window.drawFrameIfNeeded()
    #expect(fake.simulateInput(key("b", .command, repeating: true)), "the button's repeat is consumed")
    #expect(log.entries == ["run", "button"], "\(log.entries)")
    #expect(log.unhandled == [], "\(log.unhandled)")
    withExtendedLifetime(app) {}
}

/// A button that removes itself (a sheet's Done): the repeats are still consumed, and a fresh press of the gone button's
/// chord is unclaimed again. **Mutation:** delete the latch check (red); never clear the latch on a fresh press (red).
@MainActor
@Test func aButtonThatRemovesItselfStillOwnsItsRepeatsUntilAFreshPress() throws {
    let log = Log()
    let (app, platform) = try fakeApp()
    let model = Model()
    let (window, fake) = try open(app, platform, log) {
        VStack {
            if model.shown {
                Button("Done") { log.entries.append("done"); model.shown = false }
                    .keyboardShortcut(.defaultAction, repeats: false)
            }
        }
    }
    defer { window.drawFrameIfNeeded() }
    #expect(fake.simulateInput(key("\r")))
    window.drawFrameIfNeeded()
    #expect(fake.simulateInput(key("\r", [], repeating: true)))
    #expect(log.unhandled == [], "\(log.unhandled)")
    fake.simulateInput(release("\r"))
    #expect(!fake.simulateInput(key("\r")), "a fresh press with no owner is unclaimed")
    #expect(!fake.simulateInput(key("\r", [], repeating: true)), "and so is its repeat")
    #expect(log.entries == ["done"])
}

/// Return opens a confirmation from a non-repeating shortcut: the held key does not answer the drawn alert, and a fresh
/// press does. **Mutation:** move the latch check after `dispatchDrawnAlert` (a repeat presses the default button: red).
@MainActor
@Test func aHeldReturnDoesNotAnswerTheAlertItsActionPutUp() throws {
    let log = Log()
    let (app, platform) = try fakeApp()
    let model = Model()
    model.shown = false
    let shown = Binding<Bool>(get: { model.shown }, set: { model.shown = $0 })
    let (window, fake) = try open(app, platform, log) {
        Button("Delete") { log.entries.append("ask"); model.shown = true }
            .keyboardShortcut(.defaultAction, repeats: false)
            .alert("Sure?", isPresented: shown) { Button("OK") { log.entries.append("ok") } }
    }
    defer { window.drawFrameIfNeeded() }
    #expect(fake.simulateInput(key("\r")))
    window.drawFrameIfNeeded()
    #expect(fake.simulateInput(key("\r", [], repeating: true)))
    window.drawFrameIfNeeded()
    #expect(log.entries == ["ask"], "\(log.entries)")
    #expect(model.shown, "the alert is still up")
    fake.simulateInput(release("\r"))
    #expect(fake.simulateInput(key("\r")))
    #expect(log.entries == ["ask", "ok"], "\(log.entries)")
}

// MARK: - A focused field and onKeyPress

/// Over a focused `TextField`: the press runs the command once and the repeats neither run it nor reach the field.
/// **Mutation:** drop the latch and the `repeats` test (the repeats run: red).
@MainActor
@Test func aFocusedFieldHearsNothingOfARepeatedCommandChord() throws {
    let log = Log()
    let (app, platform) = try fakeApp()
    app.commands {
        CommandMenu("Window") {
            Button("Next") { log.entries.append("next") }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option], repeats: false)
        }
    }
    let binding = Binding<String>(get: { log.text }, set: { log.text = $0 })
    let (window, fake) = try open(app, platform, log) { Box { TextField("t", text: binding) } }
    defer { window.drawFrameIfNeeded() }
    fake.simulateInput(key("\t"))
    window.drawFrameIfNeeded()
    let id = try #require(window.focusedElement)
    let before = window.editState(id)
    #expect(hold(fake, downArrow, [.command, .option]) == claimedAll)
    #expect(log.entries == ["next"], "\(log.entries)")
    #expect(window.editState(id).head == before.head && window.editState(id).anchor == before.anchor)
    #expect(log.text == "abc def" && log.unhandled == [])
    withExtendedLifetime(app) {}
}

/// A plain-key button shortcut beside an `onKeyPress(phases: .repeat)`: the repeats of the press that ran the button are
/// consumed before `onKeyPress`; after a press the button did not get, the handler hears repeats as before.
/// **Mutation:** delete the latch check (the handler hears the repeats: red).
@MainActor
@Test func onKeyPressHearsNoRepeatOfANonRepeatingShortcutsPress() throws {
    let log = Log()
    let (app, platform) = try fakeApp()
    let (window, fake) = try open(app, platform, log) {
        VStack {
            Button("Go") { log.entries.append("go") }.keyboardShortcut("g", modifiers: [], repeats: false)
            Box { Text("x") }.focusable()
                .onKeyPress(phases: .repeat) { press in log.entries.append("press \(press.characters)"); return .handled }
        }
    }
    defer { window.drawFrameIfNeeded() }
    window.focus(try #require(window.lastFocusRegistry.tabOrder.last))
    window.drawFrameIfNeeded()
    #expect(hold(fake, "g", []) == claimedAll)
    #expect(log.entries == ["go"], "\(log.entries)")
    _ = hold(fake, "h", [], repeats: 1)
    #expect(log.entries == ["go", "press h"], "\(log.entries)")
}

/// The hosted-view path (a key equivalent offered while a native view is first responder): a press runs once, its repeat is
/// claimed and runs nothing. **Mutation:** delete the latch check in `dispatchNativeKeyEquivalent` (with the action removing
/// the button the repeat goes unclaimed: red).
@MainActor
@Test func aNativeKeyEquivalentsRepeatIsConsumed() throws {
    let log = Log()
    let (app, platform) = try fakeApp()
    let model = Model()
    let (window, _) = try open(app, platform, log) {
        VStack {
            if model.shown {
                Button("Done") { log.entries.append("done"); model.shown = false }.keyboardShortcut("d", repeats: false)
            }
        }
    }
    defer { window.drawFrameIfNeeded() }
    func down(repeating: Bool) -> KeyEvent {
        KeyEvent(charactersIgnoringModifiers: "d", characters: "d", modifiers: .command, isRepeat: repeating, timestamp: 0)
    }
    #expect(window.dispatchNativeKeyEquivalent(down(repeating: false)))
    window.drawFrameIfNeeded()
    #expect(window.dispatchNativeKeyEquivalent(down(repeating: true)))
    #expect(log.entries == ["done"])
}

// MARK: - Cost

#if canImport(Darwin)
/// The cost of a shortcut: the same window and steps, once with every shortcut repeating (master's path) and once with
/// `repeats: false`, in the same process. An idle frame and a press ask the same element requests (pinned) and allocate
/// no more, in the input's dispatch and in the frame. **Mutation:** one allocation per non-repeating button (red).
private struct ShortcutCost {
    var idleRequests = -1, pressRequests = -1
    var idle = Int.max, dispatch = Int.max, press = Int.max
}

@MainActor
private func measure(repeats: Bool, into cost: inout ShortcutCost) throws {
    let log = Log()
    let (app, platform) = try fakeApp()
    app.commands {
        CommandMenu("Job") {
            Button("Run") { log.entries.append("run") }.keyboardShortcut("r", repeats: repeats)
        }
    }
    let (window, fake) = try open(app, platform, log) {
        VStack {
            Button("B") { log.entries.append("button") }.keyboardShortcut("b", repeats: repeats)
            Text("x")
            ForEach(Array("acdefghijklmnopqstuvwxyz01234567"), id: \.self) { letter in
                Button("\(letter)") {}.keyboardShortcut(KeyEquivalent(letter), repeats: repeats)
            }
        }
    }
    defer { window.drawFrameIfNeeded() }
    var requests = -1
    window.testingOnFrameAdopted { requests = $0.elementRequests }
    func press() {
        fake.simulateInput(key("r", .command))
        fake.simulateInput(key("b", .command))
        window.drawFrameIfNeeded()
    }
    func idle() {
        window.setNeedsRedraw()
        window.drawFrameIfNeeded()
    }
    for _ in 0..<4 { press(); idle() }
    for _ in 0..<2 {
        cost.idle = min(cost.idle, countAllocations { idle(); cost.idleRequests = requests } ?? 0)
        let dispatched = countAllocations {
            fake.simulateInput(key("r", .command))
            fake.simulateInput(key("b", .command))
        } ?? 0
        cost.dispatch = min(cost.dispatch, dispatched)
        window.drawFrameIfNeeded()
        cost.press = min(cost.press, countAllocations { press(); cost.pressRequests = requests } ?? 0)
    }
    withExtendedLifetime(app) {}
}

/// The least over three fresh windows of each arm, in turn. The window holds 33 shortcut buttons: with one or two it
/// read a few allocations apart from window to window, more than the option could be told from.
@MainActor
private func measureBoth() throws -> (control: ShortcutCost, branch: ShortcutCost) {
    var control = ShortcutCost(), branch = ShortcutCost()
    for _ in 0..<3 {
        try measure(repeats: true, into: &control)
        try measure(repeats: false, into: &branch)
    }
    return (control, branch)
}

@MainActor
@Test func aNonRepeatingShortcutCostsNothingMore() throws {
    let (control, branch) = try measureBoth()
    print("ShortcutRepeat cost: control \(control) branch \(branch)")
    #expect(control.idleRequests == costIdleRequests && branch.idleRequests == costIdleRequests)
    #expect(control.pressRequests == costPressRequests && branch.pressRequests == costPressRequests)
    #expect(branch.idle <= control.idle, "idle \(branch.idle) against \(control.idle)")
    #expect(branch.dispatch <= control.dispatch, "dispatch \(branch.dispatch) against \(control.dispatch)")
    #expect(branch.press <= control.press, "press \(branch.press) against \(control.press)")
}

private let costIdleRequests = 100
private let costPressRequests = 100

/// A swallowed repeat looks nothing up: it draws no frame and allocates no more than a key release nothing claims (the
/// same dispatch with no key stage), where a repeat of a repeating item evaluates the menu bar.
/// **Mutation:** move the latch check after the key stages, or drop it (the bar is evaluated per repeat: red).
@MainActor
@Test func aSwallowedRepeatDrawsNoFrameAndEvaluatesNothing() throws {
    let log = Log()
    let (app, platform) = try fakeApp()
    app.commands { CommandMenu("Job") { Button("Run") { log.entries.append("run") }.keyboardShortcut("r", repeats: false) } }
    let (window, fake) = try open(app, platform, log) { Box { Text("x") } }
    defer { window.drawFrameIfNeeded() }
    fake.simulateInput(key("r", .command))
    window.drawFrameIfNeeded()
    var frames = 0
    window.testingOnFrameAdopted { _ in frames += 1 }
    let repeated = key("r", .command, repeating: true), released = release("r", .command)
    for _ in 0..<3 { fake.simulateInput(repeated); fake.simulateInput(released) }
    window.drawFrameIfNeeded()
    frames = 0
    let control = countAllocations { for _ in 0..<10 { fake.simulateInput(released) } } ?? 0
    let swallowed = countAllocations { for _ in 0..<10 { fake.simulateInput(repeated) } } ?? 0
    window.drawFrameIfNeeded()
    print("ShortcutRepeat swallowed: \(swallowed) against a key release's \(control)")
    #expect(frames == 0, "\(frames) frames")
    #expect(swallowed <= control, "allocations \(swallowed) against \(control)")
    #expect(log.entries == ["run"])
    withExtendedLifetime(app) {}
}
#endif

// MARK: - AppKit's native menu

#if canImport(AppKit)
@MainActor private final class Signal: AccessibilityClientSignal {
    func observe(_ handler: @escaping @MainActor (Bool) -> Void) { handler(false) }
}

private func keyEvent(_ c: String, code: UInt16, repeating: Bool, window: Int = 0) throws -> NSEvent {
    try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                  windowNumber: window, context: nil, characters: c,
                                  charactersIgnoringModifiers: c, isARepeat: repeating, keyCode: code))
}

/// A menu item AppKit runs itself (no window claimed the key): a repeating keyDown runs a non-repeating item no more, a
/// fresh one and a mouse choice do, and a default item runs on every one. **Mutation:** drop the test in `performCommand` (red).
@MainActor
@Test func theNativeMenuSwallowsANonRepeatingItemsRepeat() throws {
    let log = Log()
    let (app, _) = try fakeApp()
    app.commands {
        CommandMenu("Job") {
            Button("Run") { log.entries.append("run") }.keyboardShortcut("r", repeats: false)
            Button("Plain") { log.entries.append("plain") }.keyboardShortcut("p")
        }
    }
    let bar = AppKitMenuBar(PlatformMenuBar(content: { app.menuBarContent() },
                                            perform: { app.menuBarActions[$0]?() }))
    let main = bar.makeMainMenu()
    let job = try #require(main.items.first { $0.title == "Job" }?.submenu)
    let run = try #require(job.items.first { $0.title == "Run" })
    let plain = try #require(job.items.first { $0.title == "Plain" })
    final class Current { var event: NSEvent? }
    let holder = Current()
    bar.currentEvent = { holder.event }
    holder.event = try keyEvent("r", code: 15, repeating: false)
    bar.performCommand(run)
    holder.event = try keyEvent("r", code: 15, repeating: true)
    bar.performCommand(run)
    #expect(log.entries == ["run"], "\(log.entries)")
    holder.event = try keyEvent("p", code: 35, repeating: true)
    bar.performCommand(plain)
    holder.event = nil   // no event: chosen by accessibility or a test
    bar.performCommand(run)
    #expect(log.entries == ["run", "plain", "run"], "\(log.entries)")
    withExtendedLifetime(app) {}
}

/// The real path: a real `AppKitPlatform` window whose host view is first responder, ⌘R offered through AppKit's own
/// `performKeyEquivalent` with `isARepeat`: the press runs once and every repeat is claimed, so the main menu never sees it.
@MainActor
@Test func aRealHostViewClaimsAHeldChordAndRunsItOnce() throws {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    installAppKitEventSignal()
    let saved = NSApplication.shared.mainMenu
    defer { NSApplication.shared.mainMenu = saved }
    let platform = AppKitPlatform(device: device, accessibilitySignal: { Signal() })
    let app = App(platform: platform)
    let log = Log()
    app.commands { CommandMenu("Job") { Button("Run") { log.entries.append("run") }.keyboardShortcut("r", repeats: false) } }
    let window = try app.openWindow(title: "Repeat \(UUID().uuidString)", size: Size(width: px(200), height: px(100)),
                                    startsDisplayLink: false) { Box { Text("x") } }
    let appKit = try #require(window.platformWindow as? AppKitWindow)
    let nsWindow = try #require(appKit.hostView.window)
    try #require(nsWindow.makeFirstResponder(appKit.hostView), "the host view is first responder")
    defer { window.drawFrameIfNeeded() }
    window.drawFrameIfNeeded()
    let view = appKit.hostView
    for repeating in [false, true, true] {
        #expect(view.performKeyEquivalent(with: try keyEvent("r", code: 15, repeating: repeating,
                                                             window: nsWindow.windowNumber)))
    }
    #expect(log.entries == ["run"], "\(log.entries)")
    withExtendedLifetime(app) {}
}
#endif
