# Testing a MetalUI app's interface

`MetalUITesting` is MetalUI's headless test harness (rulings `HT-A`…,
[`superpowers/2026-10-09-test-harness-decisions.md`](superpowers/2026-10-09-test-harness-decisions.md)):
a test opens the app's real root element in a real `Window` over a headless
platform, clicks and types into it, reads its laid-out frames and its
accessibility tree, answers its alerts and menus, and counts the work each
frame does. No screen, no real window, no GPU: it runs in CI on macOS, Linux
and Windows, from swift-testing or XCTest. Its shape is gpui's
`TestAppContext`/`VisualTestContext`; its vocabulary is XCUITest's
(`click`, `typeText`, `element(label:)`). SwiftUI has no in-process
equivalent — it tests UI out of process — so the harness is MetalUI-only.

```swift
import Testing
import MetalUI
import MetalUITesting
@testable import MyApp

@MainActor @Test func pressingTheButtonCountsIt() throws {
    let window = try TestWindow(size: Size(width: Pixels(640), height: Pixels(400))) { rootView() }
    try window.click(window.element(label: "Press me"))
    #expect(try window.element(label: "pressed 1 times").role == .staticText)
}
```

`metalui new` generates exactly this test ([`getting-started.md`](getting-started.md)).
A worked example of a whole app's tests, written this way, is [`Examples/Jotter/Tests/JotterTests`](../Examples/Jotter/README.md#the-tests):
twenty-one tests over a notes app's create, edit, search, delete, save and load, drag and shortcuts.

## Setting it up

Add a test target that depends on the app's target and the
`MetalUITesting` product; `swift test` runs it.

```swift
.testTarget(
    name: "MyAppTests",
    dependencies: [
        "MyApp",
        .product(name: "MetalUITesting", package: "MetalUI"),
    ]
),
```

An executable target is imported `@testable` (SwiftPM renames its entry
point); keep the root element in a function the test can call
(`rootView()`), not inside `main.swift`'s top-level code.

**Text.** On macOS a window's text goes through CoreText unless you pass
another engine. On Linux and Windows there is no default:
`TestWindow(…)`/`TestApp()` throw `TestHarnessError.textSystemRequired`
without one, so pass the portable text system — over the installed fonts as
an app does, or over a font file of your own for literals that agree on every
platform:

```swift
#if os(Linux) || os(Windows)
let resolver = try SystemFonts.resolver()      // MetalUISystemFonts
let window = try TestWindow(textSystem: { PortableTextSystem(resolver: resolver) }) { rootView() }
#else
let window = try TestWindow { rootView() }
#endif
```

A cross-platform test target lists `MetalUIPortableText` and
`MetalUISystemFonts` **unconditionally**, as the generated one does (`SG-D`:
with a platform condition SwiftPM drops their C modules from a test target on
macOS); `MetalUISDL` keeps its Linux/Windows condition.

Every harness API is `@MainActor`; mark the test (or its suite) so.

## The app and its windows

`TestWindow(size:colorScheme:scaleFactor:options:recordsLayout:textSystem:content:)`
opens one window in an app of its own. For commands, the menu bar, several
windows or the app shell, make the app first:

```swift
let testApp = try TestApp()
testApp.app.commands { CommandMenu("Edit") { Button("Clear") { model.clear() } } }
let window = try testApp.openWindow(title: "Main") { rootView() }
```

`TestApp.app` is the real `App` and `TestWindow.window` the real `Window`:
set `keymap`, `environment`, `onCloseRequest`, themes or the icon on them as
the app does. Opening draws the first frame, so an `onAppear` write is
already in it. `colorScheme:` is the system appearance the window opens in
(a `.dark` window's first frame is dark); `scaleFactor:` the backing scale.

`HeadlessPlatformWindow.Options` holds the platform's answers, each defaulting
to AppKit's: menus, alerts and file dialogs present natively, the toolbar is
native, an accessibility client is active from the start. Turn
`presentsMenusNatively`/`presentsAlertsNatively`/`showsToolbarNatively` off to
test the window's own drawn menu, alert panel and toolbar strip, as on SDL.
`performsWindowDrag` (default `true`, AppKit's answer during a drag) is what the window's
`performWindowDrag()` answers; `TestWindow.windowDrags` counts the requests a
`WindowDragGesture` made (`WD-E`).

`Options.sdlChrome` is SDL's answers under `.hiddenTitleBar` in one value (`CW-F`): the style applies, the platform
uses drag regions, there are no native window buttons, and the insets are the band (32) and the drawn buttons'
cluster (138 on the right). Open the window with `windowStyle: .hiddenTitleBar` through
`TestApp.openWindow(…, options: .sdlChrome)`: `TestWindow.windowDragRegions` is the last list the window published
(the unclaimed band and `WindowDragGesture` handles, carved around every control, tap, field and draggable; empty
while a popover, menu or alert is open), `windowActions` the minimise and zoom requests the drawn buttons sent
(`Options.isZoomed` and `HeadlessPlatformWindow.isZoomed` are the zoom state), and the drawn Close, Minimise and Zoom
buttons are found by `element(label:)` and clicked like any button. `Window.drawsWindowControls = false` removes them.

**Links open nothing in a test** (`LI-D`): a click on a `Text` link run reaches `HeadlessPlatformWindow.openURL(_:)`, which records the URL in `TestWindow.platformWindow.openedURLs` and answers `true`. Find the link with `element(label:)` (an `AXLink` child labelled with the run's text) and click it; install `.environment(\.openURL, OpenURLAction { … })` to see the action instead of the platform.

## Input

Every action delivers its events at the window's clock and **then draws one
frame** — the frame a display link would draw next — so the next line of the
test sees its effect.

- By point (window points): `click(at:)`, `doubleClick(at:)`,
  `rightClick(at:)`, `otherClick(at:button:)`, `hover(at:)`, `exitPointer()`,
  `scroll(at:byDeltaX:deltaY:)`, `drag(from:to:steps:)`,
  `click(at:forDuration:thenDragTo:)`, `magnify(at:by:)`, `rotate(at:byDegrees:)`,
  `drop(_:at:)`. A click moves the pointer there first, so hover sees it.
- By element (a `TestElement` from a query, aimed at its visible frame's
  centre; `TestHarnessError.notHittable` when nothing of it is visible):
  `click(_:)`, `doubleClick(_:)`, `rightClick(_:)`, `hover(_:)`,
  `scroll(_:byDeltaX:deltaY:)`, `click(_:forDuration:thenDragTo:)`,
  `typeText(_:into:)`.
- Keys: `typeText(_:)` (routed as AppKit routes it: into the focused text
  field as text input, otherwise as key presses, so a plain-letter `Keymap`
  binding is silent while a field is focused), `typeKey(_:modifierFlags:)`,
  `pressModifiers(_:)`. The editing shortcuts are ⌘ on macOS and ⌃ elsewhere.
  **A first draw may hold focus**: the window seats focus on its first
  `.focusable()` when it first draws, as SwiftUI's hosting view does (`FC-E`;
  not a `TextField`, a control, or a `List`'s rows), so
  `focusedElement` is already that element after `TestWindow.init`, and the
  first `typeKey(.tab)` reaches the second stop. A test whose premise is
  "nothing is focused" calls `window.window.focus(nil)` and ticks once.
- Raw: `send(_ event: InputEvent)` delivers one event and draws nothing.

### Recipe: typing into a canvas app's field

A text field that commits on the shortcut-modified Return, submits on a plain
Return, handles Escape, and loses focus to a click on the canvas around it
(a `.hoverKeyRegion()`, `KF-E`; or `.resignsFocusOnPress()` on the root when the canvas should not route keys, `RF-C`). `.primary` is the platform's shortcut
modifier (⌘ on macOS, Ctrl elsewhere), so the same chord works on every
platform; `typeText` reaches the field as text input, and `onKeyPress` runs
before the field's own editing keys, so the handler decides the chord and a
plain Return falls through (`.ignored`) to `onSubmit`. **This exact code is
`Tests/MetalUITestingTests/TestingRecipeTests.swift`, run on every platform, so
it cannot rot; change both together.** (`harnessWindow` is the test target's helper over
`TestWindow(size:textSystem:content:)`, as in "Setting it up".)

```swift
@Observable @MainActor final class RecipeModel {
    var text = ""
    var committed: [String] = []
    var log: [String] = []
}

@Test @MainActor func typingIntoAFieldCommitsOnTheShortcutReturnAndAClickInAKeyRegionResignsFocus() throws {
    let model = RecipeModel()
    let window = try harnessWindow {
        VStack(spacing: 0) {
            TextField("Name", text: model.text) { model.text = $0 }
                .onSubmit { model.log.append("submit") }
                .frame(width: Pixels(200), height: Pixels(24))
                .accessibilityIdentifier("name")
                .onKeyPress(keys: [.return]) { press in
                    guard press.modifiers.contains(.primary) else { return .ignored }
                    model.committed.append(model.text)
                    return .handled
                }
                .onKeyPress(keys: [.escape]) { _ in
                    model.log.append("escape")
                    return .handled
                }
            Box().frame(width: Pixels(100), height: Pixels(100)).background(.surface)
                .hoverKeyRegion()
                .id("canvas")
        }
    }

    // Focus the field: a click focuses a TextField.
    let field = try window.element(identifier: "name")
    try window.click(field)
    #expect(try window.focusedElement?.identifier == "name")

    // Text arrives as text input; the shortcut-modified Return commits.
    window.typeText("Ada")
    #expect(model.text == "Ada")
    window.typeKey(.return, modifierFlags: .primary)
    #expect(model.committed == ["Ada"], "the chord reached onKeyPress")
    #expect(model.log.isEmpty, "and did not submit the field")

    // Plain Return is declined by the handler and submits; Escape is claimed.
    window.typeKey(.return)
    window.typeKey(.escape)
    #expect(model.log == ["submit", "escape"])
    #expect(model.committed == ["Ada"], "a plain Return commits nothing")

    // A click inside the key region outside the field clears focus.
    let canvas = try window.frame(ofID: "canvas")
    window.click(at: Point(x: canvas.origin.x + Pixels(50), y: canvas.origin.y + Pixels(50)))
    #expect(try window.focusedElement == nil)
    #expect(model.text == "Ada", "the committed text is untouched")
}
```

### Recipe: driving an input method

An input method (Pinyin, Kana, IBus) hands a field *marked text* first and
the committed text later. `setMarkedText(_:selectedRange:)`,
`commitMarkedText()` / `commitMarkedText(_:)` and `cancelMarkedText()` send
the events the two platforms send (AppKit's `NSTextInputClient`, SDL's
`TEXT_EDITING`) through `onInput`, so `Window`'s own composition path runs; they
answer `false` and send nothing when no text field holds the caret, as a
platform would. During composition `TestElement.value` is the **committed**
text (divergence 325), and `markedText` / `markedSelection` read the window's
composition. **This exact code is `HarnessInputMethodTests.swift`'s
`theInputMethodRecipeRuns`; change both together.**

```swift
@MainActor final class ComposeRecipeModel {
    var text = "hello"
    var writes: [String] = []
}

@Test @MainActor func theInputMethodRecipeRuns() throws {
    let model = ComposeRecipeModel()
    let window = try harnessWindow {
        TextField("Name", text: model.text) { model.writes.append($0); model.text = $0 }
            .frame(width: Pixels(200), height: Pixels(24))
            .accessibilityIdentifier("name")
    }
    try window.click(try window.element(identifier: "name"))

    // The input method marks text: the field shows it, the model has not heard.
    #expect(window.setMarkedText("ni"))
    #expect(window.markedText == "ni")
    #expect(model.writes.isEmpty)
    #expect(try window.focusedElement?.value == "hello", "the AX value is the committed text")

    // It commits the candidate it chose: one write, the marked text gone.
    #expect(window.commitMarkedText("你"))
    #expect(model.writes.count == 1)
    #expect(window.markedText == "")

    // A cancelled composition writes nothing.
    window.setMarkedText("hao")
    window.cancelMarkedText()
    #expect(model.writes.count == 1)
}
```

| Verb | Platform call it stands for |
|---|---|
| `setMarkedText(_:selectedRange:)` | `setMarkedText(_:selectedRange:replacementRange:)` / non-empty `TEXT_EDITING` |
| `commitMarkedText()` | `unmarkText()`: the marked text becomes committed text |
| `commitMarkedText(_:)` | `insertText(_:)`: the chosen candidate replaces the marked text |
| `cancelMarkedText()` | empty `TEXT_EDITING`: nothing committed, the field as before |

A composition does not survive its field losing focus (`IM-I`), as with
AppKit. A selection written to a `selection:` binding while composing is held
back and superseded by the commit (`SL-H`, divergence 326).

### Undo after a selection write

A selection written from code (a `selection:` binding set to a different
range) ends the open typing group. After typing `a`, `b`, writing a caret at 0
and typing `c`: the first ⌘Z removes only `c` and restores the written caret;
the second removes `ab`. With no write between, one ⌘Z removes `abc`. A write
equal to the field's own selection ends nothing. A commit of one grapheme
continues an open typing group; a longer commit is its own undo step. Measured
through the harness (`SL-O`, `IM-H`), pinned by
`theUndoContractAfterASelectionWrite`.

## Queries

**The accessibility tree** is XCUITest's model: `element(identifier:)`,
`element(label:)`, `elements(role:)`, `elements(where:)`, `focusedElement`,
and `accessibilityTree` itself. A query walks the tree in pre-order and throws
`TestHarnessError.noElement` for no match and `.ambiguous` for more than one.
A `Text` matches `element(label:)` by its string. Give an element
`.accessibilityIdentifier(_:)` to find it without depending on its words.
`performAccessibilityAction(_:on:)` and `focus(_:)` act as an assistive
client does.

**Laid-out frames** are gpui's `debug_bounds`: `frame(ofID: "name")` reads
the rect an element named with `.id("name")` was laid out at, in window
points, **before** any scroll offset or render effect (the visible rect is the
accessibility element's `visibleFrame`); `frames(ofID:)` lists every element
of that name. An `.id` on a group (a `Rectangle`, a `ZStack`, a `Component`'s
content) answers the union of the rects of the nodes the group hands its
parent: its outermost layer's rect when it is one modified element. **Adding `.id` changes identity** — it is the outermost
modifier and names a new element, resetting its `@State` — so name what the
test reads, not everything. A window opened with `recordsLayout: false` (a
benchmark's) throws `.notRecorded`.

`scene` is the last presented frame's scene, in device pixels, for a test
that reads draw rects. `drawnTextColors(in: element)` answers the colours the
element's text was drawn in, one `Hsla` per run in paint order (a link inside
a sentence adds its own), read from that scene when you ask, so asking costs a
frame nothing; compare through `toRgba()` with a tolerance, not `==`. Text in a
`GPUSurface` is not in the headless scene.

## Alerts, dialogs, menus and the toolbar

What the window asked the platform to present is read at the seam and
answered as the platform would:

- `presentedAlert` then `respondToAlert(button:)` or `respondToAlert(buttonAt:)`;
- `presentedFileDialog` then `respondToFileDialog(choosing:)` or
  `cancelFileDialog()` — a folder importer (`allowedContentTypes: [.folder]`)
  reads `canChooseDirectories == true`, `canChooseFiles == false`, and a
  directory path chosen reaches the completion as a directory URL (`SV-AM`);
- `presentedMenu` (a context menu, a menu picker) then
  `chooseMenuItem("More", "A")` or `dismissMenu()`;
- `toolbar` then `performToolbarItem(_:action:)`;
- `pointerStyle`, `title`, and `platformWindow`'s records for the rest
  (pointer styles, size limits, edited marker, preferred scheme, drags).

Each getter answers the latest unanswered request, or `nil` when the window
draws it itself (the option off): then drive the drawn panel through the
accessibility tree like any other content. A popover is in the tree one tick
after the frame that opens it.

**The menu bar**: `testApp.menuBar` reads `App.commands` as the platform
receives it, and `testApp.performMenuBarItem("Edit", "Clear")` runs an item
and draws every window. A standard item (Quit, Copy) is the platform's and is
not performed. **A menu's content alone**: `MenuEvaluation { … }` evaluates a
`@MenuContentBuilder` closure without a window — `items`, `item(_:)`,
`perform(_:)`.

## The clipboard

A test sends the real keystroke (`window.typeKey("c", modifierFlags: .primary)`; `.primary` is ⌘ on Apple and
Control elsewhere) and reads what the window put on its private clipboard: `window.clipboardRepresentations`
(type identifier and bytes, most preferred first). `window.setClipboard(Graph(…))` and
`window.setClipboard(text:)` put there what another application copied, replacing everything the clipboard held.
`window.platformWindow.clipboard` is the text view of the `public.utf8-plain-text` representation, and
`platformWindow.clipboardCommandRequests` lists the `ClipboardCommands` the window sent. The headless clipboard is
per window and never touches the machine's (`window.setClipboard(items:)` and `clipboardItems` cover several items, for `PasteButton`); an AppKit test of its own passes a private named `NSPasteboard`.

## The clock and `runUntilIdle`

Nothing reads a wall clock and no test sleeps. The window's clock (`now`)
starts at 0 and moves only by `advance(by:)` (one tick there: a long press
matures, an animation advances) and `advanceFrames(_:)` (ticks 1/60 s apart);
`tick()` fires one display-link tick without moving it. A model written
outside input — from a test, a timer, a `Task` — reaches the window through
observation; call `try await runUntilIdle()` to draw its frame on every
platform (the observation hop is asynchronous off macOS). `setNeedsRedraw()`
then `tick()` draws exactly one frame, deliberately.

A `TimelineView` runs on the same clock (`DX-A`): the window's timeline dates are
its creation date plus `now`, and a periodic timeline's wake is held until a tick
finds it due, so `advance(by:)` alone re-evaluates it (a schedule written
`.periodic(from: .now, by: 1)` in the content closure's tree builder shows its
next entry one second of `now` later). Nothing sleeps on the wall clock.

`try await runUntilIdle()` lets main-actor work run — a `.task`'s
continuation, an observation hop — drawing whenever the window is dirty,
**without moving the clock**, and throws `.notIdle` after 64 rounds of a
window that never settles (a phase-time write). A task awaiting real time
(`Task.sleep`) does not finish there: inject a clock into the model. Idle
means four quiet yields, not "every task done": off macOS a task that
suspends several times can still be mid-flight when it returns, and its
write's frame can still be on its way, so wait on what you assert (the drawn
result, not only the model) in a bounded loop
(`for _ in 0..<64 where !done { try await window.runUntilIdle() }`).

Work only the clock can finish does not keep the window busy (`HT-Z`): a
scroll indicator's fade, an animation, a long press held short of its
duration, a tooltip's delay. Each keeps the display link drawing without
marking the window dirty, so `runUntilIdle()` returns with it still pending
(after a wheel, the scroll is drawn and the thumb still showing); move the
clock to finish it:

```swift
window.scroll(at: point, byDeltaX: 0, deltaY: -2000)
try await window.runUntilIdle()     // the scroll is drawn; the thumb is still fading
window.advance(by: 1)               // the fade (0.6 s opaque, 0.4 s ramp) has ended
```

Work off the main actor — a detached task, another actor's method — is
invisible to `runUntilIdle()`: its four quiet yields can come before that work
hops back. Wait for its effect with `try await runUntil { … }`, which draws
whenever the window is dirty and, once the condition holds, settles with
`runUntilIdle()` so the write's frame is drawn even when its invalidation
arrives a turn later; it throws `.timedOut(after:)` past `timeout` (10 s by
default; real time, a failure bound only, `HT-Y`):

```swift
try window.respondToAlert(button: "Save")   // the save runs off the main actor
try await window.runUntil { window.testApp.platform.terminateReplies == [true] }
```

A closed window is clean to both: once an approved close or termination has
closed it, it draws nothing more, and a frame it was owed is not waited for.

`resize(to:)`, `setScaleFactor(_:)`, `setAppearance(_:)`,
`setControlActiveState(_:)`, `setReduceMotion(_:)`, `close()` and
`requestClose()` simulate what the system does to a window;
`testApp.platform.simulateTerminateRequest()` and
`simulateOpenURLs(_:)` what it does to the app.

## Warm frames and benchmarks

A `TestWindow` is one `Window` for its life, so every frame after the first is
**warm**: state, shaping, rasters and textures persist, as in the app.
`lastFrameWork` counts what the last frame did — builds, layout measure calls,
cache hits and misses, rasterized and blurred pixels, atlas uploads, new
textures, rects, glyphs and images, the layout memo's hits and misses and the content memo's evaluations, skips and refusals, the elements built, prepainted and painted, and the retained subtrees' hits, misses and ineligible occurrences (an `.equatable()` occurrence whose paint was replayed from a record, record §109) — and `frameWork` keeps the history until
`resetFrameWork()`. A performance test **counts work, never time**: open the
window with `recordsLayout: false` (so it does only production work), drive
the interaction, and assert the counters — for example that a drag frame
re-measures only what moved, or that a second unchanged frame uploads nothing.

```swift
let window = try TestWindow(recordsLayout: false) { Inspector(model: model) }
window.drag(from: start, to: end, steps: 8)
#expect(window.lastFrameWork.layoutCacheMisses <= 6)
#expect(window.lastFrameWork.rasterizedPixels == 0)
```

To see why a retained occurrence did not replay, set `METALUI_TRACE_RETAINED=1`, or in a package test assign `RetainedTrace.sink` (a `@MainActor (String) -> Void`, restore it after) to capture the lines instead of reading stdout; each miss line names every failing conjunct in `reasons=[...]`. Every line starts `frame=<index> ` (`frame=- ` with no `FrameTiming`), the frame index the latency trace uses (`FP-W`). The first fire from each writer site symbolicates the stack to name the writer; timings taken with the trace on include that cost (`RK-AV`).

To see which strings missed the shaping cache each frame, set `METALUI_TRACE_SHAPING=1` (value exactly `1`): one line per frame, `shaping frame 12: hits 4 misses 2 [coretext] missed: "hello"(.SFNS-Regular 13 var=1 w=200), …`, to standard output; shapes that bypass the cache (`caretOffsets`) follow `uncached:`. In a package test set `ShapingTrace.active` and `ShapingTrace.sink` and restore both (`TS-E`, record 406).

## Measuring text

`@Environment(\.textMeasurer)` answers the size a `Text` would lay out at, in
a `Component`, with no layout (rulings `GT-B`…`GT-D`). A test measures in a
component body, stores the answer in a plain class, and asserts it against the
laid-out frame (within one point: frames are rounded to whole points):

```swift
@MainActor final class Measured { var size = Size<Pixels>(width: 0, height: 0) }
struct Probe: Component {
    let measured: Measured
    @Environment(\.textMeasurer) var measurer
    var content: some ElementGroup {
        let _ = measured.size = measurer.resolve(Text("12.5 mm"))
            .measure(in: Size(width: .infinity, height: .infinity))
        Box().frame(width: 1, height: 1)
    }
}
let window = try TestWindow { VStack(spacing: 0) { Probe(measured: m); Text("12.5 mm").id("t") } }
let laid = try window.frame(ofID: "t")
#expect(abs(m.size.width.value - laid.size.width.value) < 1)
```

Measuring adds no layout measure call and no build to a frame (test 1.4 counts
it), so it is safe in a per-frame body.

## A CI smoke test of the real window

`MetalUITesting` runs the real `Window` over a fake platform. To prove that a
Linux or Windows build starts at all, open the **real SDL window** with no
display. The launch is public API, `SDLPlatform(options: .headless)`
(`IC-J`): `Options.headless` hides every window (it is never shown) and renders
each into an offscreen target instead of a swapchain, so frames build and the
lifecycle drain runs on a runner with no presented frame. The video driver stays
the environment's: on Linux `SDL_VIDEO_DRIVER=offscreen` (Xvfb also works; with the
variable unset and no display `SDL_Init` fails, `VD-C`; the CI image sets it), on
Windows Mesa llvmpipe or WARP.

```text
import Foundation
import MetalUI
import MetalUICore
import MetalUIPortableText
import MetalUISDL

// textSystem: your portable text system (a PortableTextSystem over your fonts),
// as in HeadlessLaunchCheck (Backends/SDL/Sources/HeadlessLaunchCheck/main.swift).
let platform = try SDLPlatform(options: .headless)   // or .headlessIfRequested()
let app = App(platform: platform, textSystem: { textSystem })
var ran = false
try app.openWindow(title: "Smoke", size: Size(width: Pixels(64), height: Pixels(64))) {
    Box().task { ran = true }
}
let window = try platform.openSDLWindow(title: "Bound", size: Size(width: Pixels(16), height: Pixels(16)))
var ticks = 0
window.startDisplayLink { _ in
    ticks += 1
    if ran || ticks > 200_000 { platform.stop() }   // a bound by iterations, never a clock
}
app.run()
exit(ran ? 0 : 1)
```

Notes:

- Stop the loop from the display-link tick, not from the `.task`: a `.task`
  can run in the first frame, before `run()` starts, and a `stop()` made then is
  lost.
- `SDLPlatform.Options.headlessIfRequested()` returns `.headless` when
  `METALUI_SDL_HEADLESS` is exactly `1` and `.default` otherwise, so one binary
  serves a developer and CI (`IC-K`). `SDLPlatform` never reads the variable
  itself.
- Call `app.run()` from synchronous top-level code (`main.swift`).
- `Backends/SDL`'s `HeadlessLaunchCheck` is this recipe built and run by a test
  in the Linux image (`IC-M`). The older `@_spi(Checks)`
  `SDLPlatform(hiddenWindows:offscreenRenderers:)` still works and forwards to
  `init(options:)` (`IC-L`).

## A single-instance launch

`SingleInstance` (SDL, `docs/packaging.md` "One instance on Linux and Windows")
is tested in `Backends/SDL` with a real socket in a private temporary directory,
so no test touches `$XDG_RUNTIME_DIR`:

```text
let directory = "/tmp/msi-test"   // mkdtemp it: 0700, short (a Unix socket path is 104 bytes on macOS)
guard case .primary(let role) = SingleInstance.claim(
    id: "com.example.MyApp", forwarding: [], configuration: .init(directory: directory)) else { return }
let platform = try SDLPlatform(options: .init(hidesWindows: true, singleInstance: role))
platform.onOpenURLs = { received.append($0) }
_ = SingleInstance.claim(id: "com.example.MyApp", forwarding: ["/tmp/doc.myapp"],
                         configuration: .init(directory: directory))   // .forwarded: the ack follows the enqueue
platform.pumpEvents()   // the batch arrives: ["file:///tmp/doc.myapp"]
```

A forward returns after the primary queued the message, so a test reads the
delivery after one `pumpEvents()`; nothing sleeps. A second *process* is
`Backends/SDL`'s `SingleInstanceCheck` (`primary`/`forward` modes). Every test
that creates an `SDLPlatform` on macOS arms `armMainRunLoopExitCheck()`.

## SDL test processes (`Backends/SDL`)

`MetalUISDLTests` links a test-only C guard (`SDLTestProcessGuard`, rulings `TL-B`...`TL-J`). Before `main` it sets
`SDL_NO_SIGNAL_HANDLERS=1` (an explicit value wins), so SIGTERM and Ctrl-C end a process that initialised SDL video; it
starts a watcher that exits 70 within about half a second when the parent that started the run is gone; and a deadline
that exits 71 naming `METALUI_TEST_DEADLINE_SECONDS` (default 600, `0` disables) and, on macOS, writes a `sample` of the
blocked threads. Windows has the same guard (`WG-A`..`WG-L`, record 158): the parent is waited on by handle, the deadline exits 71 by `TerminateProcess`, there is no `sample`, and no SIGTERM twin (the CRT never raises it); it was written without a Windows run, so the first CI log is its evidence. To stop a run, `kill <helper pid>`, never a name pattern; a blocked wait now ends
at the deadline instead of sleeping.

## What it cannot do

Each is a ruled deferral (`HT-Q`):

- **Pixels.** There is no CPU renderer; a test reads scene rects, frames and
  the accessibility tree, not an image (`HT-L`).
- **`GPUSurface`/`MetalView` draws** are recorded, not run: there is no GPU
  context to hand the closure.
- **Shaping counters** are not in `FrameWork` (the cache is CoreText's).
- **Virtual time inside `.task`**: Swift's clocks are not the harness's;
  inject one.
- **Key-window switching** between several windows:
  `setControlActiveState(_:)` per window covers what an element observes.
- **A drawn menu bar by default**: `HeadlessPlatform.showsMenuBarNatively` is `true` (AppKit's answer), so
  the window draws none and `menuBar` reads the seam; set it `false` to drive the bar SDL draws through the tree.

## Replacing an app's own platform fake

An app that wrote its own headless `Platform`/`PlatformWindow` for tests can
use `HeadlessPlatform`, `HeadlessPlatformWindow` and `HeadlessWindowRenderer`
instead: they implement every requirement honestly (recording each request,
answering as AppKit does by default), and MetalUI adds each new platform
requirement to them in the change that introduces it
([`migration.md`](migration.md)).
