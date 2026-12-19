import MetalUI
import Observation
import Foundation

// The demo's content: its model, its actions, the counter, `demoContent()` and the
// proposal preview (`nativeLayoutPreviewContent()`). Moved out of
// `Sources/MetalUIDemo/main.swift` into this library target so the tests import
// the tree the demo runs rather than a copy of it (plan task 7, stage 1, lane 5;
// ruling LR-S in `docs/superpowers/2026-09-17-engine-replacement-decisions.md`).
// `main.swift` keeps `runDemo()`: the app, the window, the keymap and the action
// handlers. Every "`runDemo`" below means that function, in that file.
//
// **Module-level state is `@MainActor`** (`demoModel`, `demoRows`, `demoWindow`,
// `counterID`, `didFocusCounter`): top-level code in `main.swift` was main-actor
// isolated implicitly, and a library's globals are not. The access level is
// `public` only where `main.swift` reads a name; the tests reach the rest with
// `@testable import MetalUIDemoContent`. This is demo content, not framework API.

/// Whether the modal is on screen. Toggled by the **M** key (`runDemo` in `main.swift`)
/// and read by `demoContent`, which `Window` re-invokes every frame — so
/// flipping this and marking the window dirty is the whole mechanism.
///
/// **Default `false`, and that is the load-bearing half.** An always-on modal
/// lays a translucent scrim over the entire window, and this one file carries
/// the exit criteria of four milestones: M1's nested reflow, M2's "the
/// paragraph renders legibly" — a *contrast* judgement — and the
/// clipping-and-scroll looks that chased an indicator against a rounded corner.
/// Every one of those would have paid a third of a stop of dimming forever to
/// buy this milestone's criterion once.
///
/// **And gating it makes this milestone's own criterion stronger, not weaker.**
/// A human toggling M separates "the modal covers the window" from "the modal
/// replaced the window" by watching the transition, rather than inferring it
/// from the scrim's alpha.
///
/// **Four things to report, and the fourth's expected answer INVERTED with the
/// input-and-state milestone.** The scrim covers the whole window rather than
/// the 420pt scroll viewport; the panel and scrim paint over rows declared
/// after them; the modal does not move when the list scrolls; and — **wheeling
/// over the scrim** — whether the list moves underneath it. It must now
/// **not**, where three milestones of this comment said it would.
///
/// **What changed is the scrim, not only the framework.** §8.1's general hitbox
/// list exists and wheel routing walks it, so an opaque hitbox over the list
/// swallows the wheel; this scrim used to register none, because `Deferred` and
/// `Box` contribute no `insertHitbox` call on their own. It now carries
/// `.onClick { showModal = false }`, and `onClick` is exactly what makes an
/// element an opaque hit target — so the wheel stops there and the list does
/// not move. A human who reports it still scrolling under the modal is
/// reporting a regression now rather than a known limitation.
///
/// **A hoisted subtree also wins the neighbouring case** — a `ScrollView`
/// inside a `Deferred` outranks one it paints over, because the registration
/// carries its layer (`Hitbox.layer`, ruling AP-N).
///
/// **`@MainActor` on the instance.** Until plan task 7's lane 5 this was
/// top-level code in `main.swift`, where the compiler rejects an explicit global
/// actor ("top-level code variables cannot have a global actor") because it
/// already isolates them to the main actor; in this library target the global
/// is not isolated unless it says so (ruling LR-S).
///
/// The demo's application model, and the reason it exists is M4 spec 1 rather
/// than the modal.
///
/// `showModal` was a top-level `var` until 2026-09-02, and **nothing in this
/// file has ever marked the window dirty** — `grep -n setNeedsRedraw` over this
/// file at commit `aab0e6a` returns nothing at all. The redraw came
/// **structurally**, from `Window.swift`'s own `dispatchAction` path, which
/// calls `setNeedsRedraw()` unconditionally after **any** action a keymap
/// dispatches. Moving `showModal` onto an `@Observable` model therefore
/// **deleted no call**, and this comment said it did until ruling `RX-Q`
/// measured it. What the move buys is a second, independent dirty source for
/// the same state — the action mutates the model and nothing else, and the
/// window is now dirtied by *observation* as well as by dispatch.
///
/// **So the modal appearing is NOT the observable that proves anything.**
/// Pressing M dirties the window twice, and the modal would still appear with
/// observation entirely broken. `Window.observationDirtyings` is the
/// discriminating observable, which is why the exit summary prints it.
///
/// The move is still the right shape: it costs the demo no new visible element,
/// which matters because this one file carries every milestone's exit criteria
/// and a per-look affordance taxes every future look.
@Observable
public final class DemoModel {
    /// Whether the demo's modal sheet is shown (the **M** key).
    public var showModal = false

    /// Whether the animation milestone's one keyed demo interaction is live.
    /// Toggled by the **A** key (`runDemo` in `main.swift`), inside a real
    /// `withAnimation` — the sidebar `Column` in `demoContent` reads it for
    /// both its declared width (the layout-phase helper, `AnimatedStyle.swift`)
    /// and its background token (the paint-phase helper, `AnimatedColor.swift`)
    /// in the same transaction, so one keystroke exercises both helpers this
    /// milestone built. See CLAUDE.md's human-verification table for what a
    /// human should watch.
    public var animationDemoActive = false

    /// The text-input demo's two fields (roadmap item 14): controlled fields
    /// store what they are given back here.
    public var fieldText = ""
    /// The text-input demo's second field.
    public var secondFieldText = ""
    /// The text input demo's `SecureField` (`SCF-A`).
    public var passwordText = ""
    /// The text-input demo's multi-line editor (ruling TI-H).
    public var editorText = ""
}

/// The one model every demo tree reads, shared by the demo app and the tests
/// that build its trees (`LR-S`).
@MainActor public let demoModel = DemoModel()

/// One row of the scrollable list.
///
/// **A wrapper around an `Int` exists because `List` requires
/// `Data.Element: Identifiable`, and that requirement is load-bearing rather
/// than stylistic.** A windowed row is not produced at all while it is off
/// screen, so the positional component structural identity would otherwise
/// give it moves every time the window slides. A name replaces a position, so
/// keying on the datum's own `id` is what makes a row that scrolls away and
/// back land on the same `GlobalElementID` — see `List`'s type doc, including
/// what that buys and what it does not.
///
/// **What it does not buy used to be stated here unqualified — "its
/// `StateTable` entry is reaped while it is unbuilt" — and that is no longer
/// true as written (2026-09-01).** It was CLAUDE.md's divergence 12, and the
/// divergence is retired. `StateTable.sweep()` now retains an unmarked entry
/// with its value and clears only its `isLive` flag; a separate **reap**
/// removes it, and only under **both** of two conditions — the entry has been
/// unmarked for more than `StateTable.staleAfterGenerations` (**2**)
/// generations, *and* the sweep it runs on finds `storage.count` above
/// `StateTable.sweepThreshold` (**256**). So a row scrolled out and back
/// within two generations keeps its `@State`, a row on a small table keeps it
/// indefinitely, and a row gone three generations on a large table does not.
/// A focused row rides the identical bound (that was divergence 17, also
/// retired). **The old advice survives for long excursions and only for
/// those**: a value a long scroll must not lose belongs in the data.
/// Correcting this line rather than leaving it is not housekeeping — this
/// comment is what sends a reader to `List`'s type doc, so a stale claim here
/// contradicts the destination it points at.
struct DemoListRow: Identifiable {
    let id: Int
}

/// How many rows the list holds.
///
/// **500 rather than the 40 this demo used before `List` existed, and the
/// number is the point.** A `for` loop over the rows builds, measures and
/// shapes every one of them every frame, on screen or not. `List` builds only
/// the rows intersecting the viewport, so a frame costs what the viewport's
/// height says and not what this constant says.
///
/// Measured on this exact tree, release, best of 200 warm renders at
/// 920x560: **1.279 ms at 40 rows and 1.273 ms at 500** — flat. The same tree
/// with the `for` loop, at this milestone's base commit, cost **5.366 ms at
/// 40 and 50.498 ms at 500**. The list is the reason the second pair of
/// numbers is not what a human sees.
let demoRowCount = 500

/// The list's data. Built once here rather than inside `demoContent`, which
/// `Window` re-invokes every frame: `List` slices this with
/// `RandomAccessCollection.index(_:offsetBy:)` and touches only the elements
/// it builds, so the array's own construction is the one per-frame cost that
/// would still be O(`demoRowCount`) if it were rebuilt each time.
@MainActor let demoRows = (0..<demoRowCount).map(DemoListRow.init)

// MARK: - The counter (milestone 3's exit criterion)

/// The three actions this window binds keystrokes to.
///
/// **An `Action` is a type, not a string** (design spec §4.1), which is what
/// lets `onAction(_:_:)` be keyed by `ObjectIdentifier` and lets an action
/// bubble *past* an element that handles a different one. They are empty
/// structs here because none of them carries a payload; one that did would
/// declare stored properties and nothing else would change.
public struct Increment: Action { public init() {} }
/// Decrements the demo's counter (the **-** key).
public struct Decrement: Action { public init() {} }
/// Moves keyboard focus to the counter. Handled by `Window.onAction` rather
/// than by any element, because the element that would handle it is the one
/// that is not focused yet — with nothing focused the chain is empty and the
/// window's fallback is the only thing left to run (`Window.onAction`).
public struct FocusCounter: Action { public init() {} }
/// Clears keyboard focus (the **Esc** key).
public struct ClearFocus: Action { public init() {} }
/// Switches between the light and dark themes (the **Space** key).
public struct ToggleTheme: Action { public init() {} }
/// Shows or hides the demo's modal sheet (the **M** key).
public struct ToggleModal: Action { public init() {} }
/// Toggles `DemoModel.animationDemoActive` under a real `withAnimation`.
/// Bound to **A**. The only action `runDemo` wraps in a transaction.
public struct ToggleAnimationDemo: Action { public init() {} }
/// Terminates the app. Bound to **Q**. The reactivity instrument's summary
/// (`printReactivitySummary`, in `runDemo`) prints on **this** quit path and on the
/// window's close button alike, because it is registered with `atexit_b`
/// rather than called from either handler — one hook, every exit.
public struct QuitDemo: Action { public init() {} }

/// The window, for the two handlers that must reach it — the focus actions.
///
/// **`weak`, and the reason is written at `Window.onAction`'s own doc**: that
/// closure is stored *on* the window, so `window.onAction = { window.… }`
/// closes a retain cycle with no frame drawn and nothing that ever clears it.
/// The action handlers in `runDemo` capture this global instead of capturing `window`,
/// and this holding it weakly is what keeps the cycle from re-forming one step
/// further out.
///
/// **`@MainActor`** for `demoModel`'s reason: it was top-level code in
/// `main.swift`, implicitly main-actor isolated, until ruling LR-S moved it here.
@MainActor public weak var demoWindow: Window?

/// The counter's own `GlobalElementID`, recorded by `CounterPanel` each frame.
///
/// **Focus is moved by id and nothing else can supply one.** `Window.focus(_:)`
/// takes a `GlobalElementID`, an element's identity is *structural* — its path
/// of `.positional(_:)`/`.named(_:)` components — so it is not something a
/// caller outside the tree can construct correctly by hand. The element that
/// has one is the element itself, in its own `requestLayout`, and publishing it
/// here is the demo's way of getting it to the key handler. A framework that
/// wanted focus-by-name would put this behind an API; this file is not that
/// framework.
@MainActor public var counterID: GlobalElementID?

/// Whether the counter has been focused once, at startup.
///
/// **Once, not every frame**, and the distinction is the whole of why this flag
/// exists rather than an unconditional `focus(_:)` call: `Window.focus(_:)`
/// marks the window dirty, so calling it on every frame would keep the display
/// link awake forever — which is milestone 4's exit criterion, sabotaged from
/// this file. (`focus(_:)` does guard on `focusedElement != id` and would be a
/// no-op after the first call anyway; the flag says so at the call site rather
/// than relying on a guard one module away.)
@MainActor var didFocusCounter = false

/// **A `@State` counter with a `+`, a `-`, hover feedback, a visible focus
/// state and a keymap binding — design spec §12's milestone-3 exit criterion,
/// in one element.**
///
/// **Where it is: in the main pane and NOT inside the `ScrollView`.** An
/// `onClick` hitbox registers *opaque*, and until plan task 10 part 2 a wheel
/// event stopped at the topmost opaque hitbox and scrolled only if that hitbox
/// was itself a scroller — so a button inside the list would have stopped the
/// list scrolling over its own rect (divergence 16), and putting the counter
/// here was the milestone's mitigation. Divergence 16 has since retired
/// (ruling `DD-Y`: the wheel passes a click target to its enclosing scroller);
/// the counter stays where it is, so the demo's pixels do not move.
///
/// **`@State` is written on INPUT only.** The two closures below run from
/// `Window`'s input path, between frames; nothing in `requestLayout` writes
/// `count`. A `@State` write marks the window dirty (`StateTable.onWrite`), so
/// an element that wrote its own state every frame would pin the display link
/// awake — the same trap `didFocusCounter` above exists for.
///
/// **The element owns its own id and its own chrome.** Like `List`, this is an
/// `Element` that builds a `Box` in `requestLayout` and forwards the other two
/// phases to it: there is no `body` in this framework, and a composite element
/// is spelled by delegation.
@MainActor
struct CounterPanel: Element {
    @State var count = 0

    /// Named rather than positional, so the counter keeps its count if
    /// anything is ever inserted above it in the main pane. A name replaces a
    /// position (CLAUDE.md's identity bullet) — which also makes `counterID`
    /// above stable across a rebuild of the surrounding tree.
    var elementID: ElementID? { ElementID("counter") }

    /// The panel's chrome: minus, the readout, plus. Left-nested `Pair`s, not the builder's `TupleGroup`, because the three
    /// children are assembled by hand below — a builder block cannot close over
    /// the two handlers *and* be written at the point the handlers exist.
    ///
    /// Each child is a `Square`: a `Box` around one `Text`, wrapped in ONE
    /// `.frame` layer that carries the size, the paint and the handlers (plan
    /// task 7, stage 8, ruling `LR-ES`'s R1–R3). The frame's default `.center`
    /// alignment centres the label where the `Box` used to centre it with
    /// `.alignItems(.center).justifyContent(.center)`, and the decoration the
    /// `Box` used to take in its initializer is `.background`/`.cornerRadius`
    /// written after the frame, so it paints the frame's 36×36 (scratch S2 in
    /// record §50 §3: the scene, hitboxes and node count identical).
    typealias Square = ModifiedElement<Box<Text>>
    typealias Chrome = Pair<Pair<Square, Square>, Square>

    private var built: Box<Chrome> = CounterPanel.chrome(count: 0, minus: {}, plus: {})

    /// One 36x36 square button.
    ///
    /// `hoverBackground(.accent)` is the hover affordance and `onClick` is what
    /// makes it reachable at all — a `hoverBackground` with no click handler
    /// registers no hitbox and therefore never resolves as hovered
    /// (`StyledElement.hoverBackground(_:)`). The two belong together here even
    /// though the framework keeps them separate.
    static func button(_ label: String,
                       _ handler: @escaping @MainActor () -> Void) -> Square {
        Box {
            Text(label).font(size: 22)
        }
        .frame(width: Pixels(36), height: Pixels(36))
        .background(.surfaceSecondary)
        .cornerRadius(Pixels(8))
        .hoverBackground(.accent)
        .onClick(handler)
    }

    static func chrome(count: Int,
                       minus: @escaping @MainActor () -> Void,
                       plus: @escaping @MainActor () -> Void) -> Box<Chrome> {
        let readout = Box {
            Text("Count \(count)").font(size: 22)
        }
        .frame(width: Pixels(140), height: Pixels(36))

        var row = Style()
        row.flexDirection = .row
        row.gap = Axes(both: .pixels(Pixels(12)))
        row.padding = Edges(all: .pixels(Pixels(12)))
        row.alignItems = .center

        return Box(style: row,
                   decoration: Decoration(background: .surface, cornerRadius: Pixels(12)),
                   // Labelled for an accessibility client (ruling AB-G): an
                   // unlabelled square would combine its text into "-" and "+".
                   content: Pair(Pair(button("-", minus).accessibilityLabel("Decrement"), readout),
                                 button("+", plus).accessibilityLabel("Increment")))
            // **The focus affordance, and the only one this framework has.**
            // `Frame.fill` hard-codes zero border widths, so nothing above the
            // renderer can draw a ring; a token swap is what is reachable.
            // See `StyledElement.focusBackground(_:)`.
            .focusBackground(.surfaceSecondary)
            .focusable()
            // Contributed by this element and read by the keymap's `Counter`
            // predicate in `runDemo`. A context is contributed by any element in the
            // focus chain, focusable or not — this one happens to be both.
            .keyContext("Counter")
            .alignSelf(.flexStart)
    }

    mutating func requestLayout(_ id: GlobalElementID,
                                pass: inout LayoutPass) -> (LayoutNodeID, Box<Chrome>.Layout) {
        // Published for the `F` binding, which cannot construct this id itself.
        counterID = id
        // **In `requestLayout` rather than anywhere else, and that is forced
        // rather than chosen**: `id` is a parameter of the phase, an element's
        // identity is structural, and nothing outside the tree can construct
        // one correctly (see `counterID`'s own doc). Calling `focus(_:)` from
        // inside a frame's render is supported — `Window.drawFrameIfNeeded`'s
        // read-back applies the frame's *decision* rather than its value — and
        // it was silently discarded until that guard existed.
        if !didFocusCounter {
            didFocusCounter = true
            demoWindow?.focus(id)
        }

        // `state`, not `self`: `self` is `inout` here and cannot be captured by
        // an escaping closure, and capturing the *wrapper* is what makes the
        // write land in the right place anyway — `State` holds a class box, so
        // a copy of the wrapper writes the same `StateTable` slot the element
        // in the tree was bound to.
        let state = _count
        var box = CounterPanel.chrome(count: state.wrappedValue,
                                      minus: { state.wrappedValue -= 1 },
                                      plus: { state.wrappedValue += 1 })
        // The two keymap actions land here rather than on the buttons: a
        // binding fires against the *focus chain*, and the panel is the
        // focusable thing. Written after `chrome` rather than inside it so the
        // same `state` capture serves the pointer and the keyboard, and the two
        // provably increment the same slot.
        box = box
            .onAction(Increment.self) { _ in state.wrappedValue += 1 }
            .onAction(Decrement.self) { _ in state.wrappedValue -= 1 }
        let result = box.requestLayout(id, pass: &pass)
        built = box
        return result
    }

    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                           layout: inout Box<Chrome>.Layout,
                           pass: inout PrepaintPass) -> Chrome.GroupPrepaint {
        built.prepaint(id, bounds: bounds, layout: &layout, pass: &pass)
    }

    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                        layout: inout Box<Chrome>.Layout,
                        prepaint: inout Chrome.GroupPrepaint,
                        pass: inout PaintPass) {
        built.paint(id, bounds: bounds, layout: &layout, prepaint: &prepaint, pass: &pass)
    }
}

/// Milestone 1's exit criterion: a nested flex layout that resizes correctly,
/// plus a light/dark switch. **And milestone 2's**, which is the reason the
/// three `Text` runs below are here rather than in a test.
///
/// Spec §4.2 names three failure modes that **no assertion in this repo can
/// see**, because there is no oracle for a rendered glyph the way there is a
/// browser for a layout: a **wrong glyph** (an atlas key collision — requesting
/// `"SFMono-Regular"` by name returns a font whose PostScript name is
/// `Helvetica` on the machine this was measured on, which is why nothing may be
/// keyed on a family name), **fuzzy or wobbling text** (the subpixel variant or
/// the scale factor missing from the atlas key), and **intermittent blank runs**
/// (a glyph evicted while the frame that references it is still being built).
/// All three are *key* failures: the CPU and the GPU agree on a wrong answer
/// together, so every byte-exact test in the suite passes. A human looking at
/// this window is the only check, and the three runs below are chosen to make
/// each mode show itself — see the comments at each.
///
/// **Nothing here names a colour literal** (spec §7.9) — every fill is a
/// `ColorToken` the frame's theme resolves. Nothing here names a scale factor
/// either: `PaintPass.fill` applies it once, so every constant below is in
/// logical points and stays that size physically on a Retina display.
///
/// The layout is deliberately **non-square and four levels deep**, because a
/// square or shallow one cannot show the two things this demo exists to prove:
/// a square window hides an axis transposition, and a single-level tree makes
/// absolute and parent-relative coordinates coincide (practices doc, shape 2).
@MainActor
public func demoContent() -> some Element {
    demoRoot()
}

// **Why `demoContent()` is spelt as the functions below, and why the three
// that compose are generic** (record §50, "2026-09-24 — Windows stack
// budget"). Windows threads get a 1 MB stack — the Swift Testing worker that
// runs `theDemoFrameMatchesTheValuesRecordedOnMacOS` and `DemoCapture.exe`'s
// main thread both overflowed at `b9a5d7f`. In a debug build a non-generic
// function or builder closure reserves its whole frame on entry, one slot per
// temporary — every child value, every partial `Pair`, every intermediate of
// a modifier chain — and the demo's tree value is 35 KB, so the frames are
// large: written as one nested expression, `demoContent()` → closure #1 →
// closure #2 → closure #2 reserved 138 + 186 + 248 + 248 KB on macOS arm64,
// all live at once. Smallest thread stack that builds `demoContent()` on
// macOS arm64, bisected in 16 KB steps: 896 KB at `85217e3`, 1200 KB at
// `b9a5d7f` (stage 8's `.frame` layers grew the tree), 1136 KB with the
// sections moved into functions that call each other, 1008 KB with those
// functions building their children into `let`s first, and **528 KB as
// written here**: every child is built by its own function as an ARGUMENT, so
// its frame is gone before its parent composes, and the three composing
// functions (`demoRoot`, `demoBody`, `demoMainPane`) are generic over their
// children, so their temporaries are sized at run time rather than reserved
// on entry (static frames 432, 288 and 560 bytes, against `demoContent()`'s
// 72 KB). A composing function cannot be non-generic here — it would have to
// name its children's opaque types — so the two halves were not measured apart.
// None of this changes an element, a layer or an identity level — the builders
// see the same values in the same positions, and the demo-frame pin (`XP-C`)
// reads the same scene. `everyProductionTreeBuildsOnAOneMegabyteThread` is
// the guard: give a new demo section its own function, passed in as an
// argument, rather than growing a builder closure.
//
// **Since record 435 (`HP-P`) the sections are `Component`s, not generic
// functions' arguments.** That spelling holds a debug frame down but not a
// release one: the specialised composing functions keep every intermediate
// copy of the nested value alive (about six times the root's 51,680 bytes), and
// the default demo's first frame reached 1,107,040 bytes of stack in a release
// build, over the 1 MiB a Windows main thread has. `DemoHeader`, `DemoSidebar`,
// `DemoMainPane`, `DemoHeroStack` and `DemoScrollBox` are empty values whose
// `content` is built when layout reaches them, so the root is 4,720 bytes and
// the first frame 302,672 (`theDefaultDemosRootValueIsAFewKilobytes`). Each one
// holds its own modifiers: a component takes none from outside. No state moved;
// the demo reads `demoModel` where it always did.

/// The root column: header, hairline and body (see `demoContent()`).
@MainActor
private func demoRoot() -> some Element {
    Column(gap: Pixels(12)) {
        // Header: a fixed-height row whose second child eats the slack, so a
        // horizontal resize is visible even where nothing else moves.
        DemoHeader()

        // A hairline. A separator is a thin filled box, which is why
        // `ColorToken.separator` is a token the renderer can actually honour.
        // It declares no width: it spans whatever its parent is, and the root
        // column's `.alignItems(.stretch)` below is what says so.
        Box()
            .frame(height: Pixels(1))
            .background(.separator)

        // Body: the row that absorbs every vertical resize.
        demoBody()
    }
    // Header, hairline and body are full-width bands stacked down the window.
    .alignItems(.stretch)
    .flexGrow(1)
    .padding(Pixels(16))
    .background(.background)
}

/// The header band (see `demoContent()`).
@MainActor
private struct DemoHeader: Component {
    var content: some ElementGroup {
        Row(gap: Pixels(12)) {
            Box()
                .frame(width: Pixels(40), height: Pixels(40))
                .background(.accent)
                .cornerRadius(Pixels(20))
            Box()
                .frame(height: Pixels(12))
                .frame(maxWidth: Pixels(.infinity))
                .background(.surfaceSecondary)
                .cornerRadius(Pixels(6))
        }
        // Kept although ruling EP-8 now makes it the default, because it is the
        // one container here where centring is what the design *wants* — a 40pt
        // avatar and a 12pt bar on a common centre line — rather than something
        // it inherited. Both children declare a cross size, so this row needed
        // no change; every other container below did.
        .alignItems(.center)
        // **Modifier order is load-bearing on every padded container in this
        // file.** `.padding` adds an outer wrapper layer (SwiftUI-style,
        // `f1944f8`; a `ModifiedElement` layer since ruling MC-A, no longer a
        // `Box`), so everything written before it configures the padded
        // container and everything after it configures the wrapper. Container
        // settings (`alignItems`) and the inner `.flexGrow(1)` therefore go
        // first; the size (`.frame(height:)` since stage 8, `LR-ES`),
        // background and corner radius go after, so the frame's size still
        // includes the padding and the background still covers it. The inner
        // `.flexGrow(1)` makes the container fill the padding layer's main
        // (row) axis — its cross axis already stretches. No item modifier may
        // follow the `.frame`: on the frame's own layer it is a report, which
        // a production frame turns into a trap (`LR-ES`'s R4).
        // Written the other way round, this header rendered as an 84pt centred
        // card with no bar (record §03, 2026-09-14).
        .flexGrow(1)
        .padding(Pixels(16))
        .frame(height: Pixels(72))
        .background(.surface)
        .cornerRadius(Pixels(14))
    }
}

/// The body row: the sidebar and the main pane (see `demoContent()`).
@MainActor
private func demoBody() -> some Element {
    Row(gap: Pixels(12)) {
        DemoSidebar()
        DemoMainPane()
    }
    .flexGrow(1)
    // Sidebar and main pane are full-height columns side by side.
    .alignItems(.stretch)
}

/// The fixed-width sidebar (see `demoBody()`).
@MainActor
private struct DemoSidebar: Component {
    var content: some ElementGroup {
        // Fixed-width sidebar. Its rows declare a height and no width:
        // they fill the sidebar, and `.alignItems(.stretch)` is where the
        // demo says that rather than inheriting it.
        //
        // **This is ruling EP-8 in one line.** EP-6 kept CSS's `stretch` as
        // `Column`/`Row`'s default because an `auto` cross size resolved to
        // 0, so a centred child here would have painted nothing — a
        // mechanism, not a preference. Content sizing implemented the
        // recursive subtree measurement EP-6 named as its blocker, the
        // reason expired, and EP-8 took SwiftUI's answer (EP-5): stacks
        // centre. **A childless `Box` still measures 0**, so these four
        // would be 0 wide and invisible without the modifier below. That is
        // the cost EP-8 accepted, and the remedy is exactly this — say
        // "these fill their container" out loud, rather than hardcoding
        // 196 - 28 into four children that would then silently disagree
        // with the padding above them.
        Column(gap: Pixels(10)) {
            // **The single-line path, and M2's exit criterion has two
            // halves — this is the first.** A `Text` narrower than its
            // container never reaches `CTTypesetterSuggestLineBreak`'s
            // wrapping branch at all, so it exercises shaping, the atlas
            // and the glyph draw and nothing else. If this word is legible
            // and the paragraph below is not, the fault is in wrapping; if
            // neither is, it is in the atlas or the draw path.
            Text("Library")
            Box().frame(height: Pixels(26)).background(.accent).cornerRadius(Pixels(6))
            Box().frame(height: Pixels(26)).background(.surfaceSecondary).cornerRadius(Pixels(6))
            Box().frame(height: Pixels(26)).background(.surfaceSecondary).cornerRadius(Pixels(6))
            Box().frame(height: Pixels(26)).background(.surfaceSecondary).cornerRadius(Pixels(6))
        }
        // **CLOSED, and it is NOT a divergence — measured against WebKit,
        // which does the identical thing.** This column declares 196 and
        // renders below that (97 / 73 / 70pt at windows 1200 / 920 / 700).
        // It reads like a bug and is ordinary flex arithmetic: a `Column`
        // is a flex item with an unset `flexShrink`, i.e. CSS's default of
        // 1, so when its row cannot give every item its base size this one
        // shrinks to its content floor like any other.
        //
        // Measured on this body row's shape through both engines, at a
        // width where the main pane's demand forces a shrink (ruling
        // `SZ-L`, `docs/superpowers/2026-08-30-sizing-decisions.md`):
        //
        //     sidebar flex-shrink: 1  ->  engine 69, WebKit 69
        //     sidebar flex-shrink: 0  ->  engine 196, WebKit 196
        //
        // Exact agreement in both arms; 69 is the content floor to the
        // pixel (41 + 14 + 14). **The remedy is `.flexShrink(0)` here, or
        // a `minWidth` — a declaration that does not say what its author
        // meant, not an engine defect.** It is deliberately not applied:
        // this width feeds the whole layout, and the change was out of
        // scope for the commit that measured it.
        //
        // CLAUDE.md used to attribute the squeeze to ruling FS-3. That was
        // wrong twice over and `SZ-L` carries both halves: FS-3 cannot
        // move this number in principle (`min(196, content) == content`
        // whichever half of §4.5 is implemented), and there is no engine
        // divergence here to attribute to anything.
        // **The animation milestone's demo interaction — M4 spec 3.**
        // 196 is the resting width `SZ-L` above is measured against;
        // `demoModel.animationDemoActive` is the only thing that ever
        // moves it away from that number, under the **A** key's
        // `withAnimation` in `runDemo` (`main.swift`). Both this width and the
        // background two lines down read the same bool inside the same
        // transaction, so one keystroke drives the layout-phase helper
        // (`AnimatedStyle.swift`) and the paint-phase one
        // (`AnimatedColor.swift`) at once. The baseline is a declared
        // pixel value rather than `.auto`, which is what lets the FIRST
        // press animate rather than snap (`AnimatedStyle.swift`'s own
        // documented `.auto` pitfall). Since stage 8 the width is a
        // `.frame(width:)` (`LR-ES`); the frame layer reads its fixed size
        // from its ANIMATED style, so it interpolates exactly as the old
        // `.width(_:)` did (`LR-ES`'s R8, pinned by
        // `anAnimatedFrameWidthInterpolatesAsTheAnimatedWidthItReplacesDid`).
        // `alignment: .top` puts the padded column at the top of the
        // stretched frame, where the old own-box width left it; without it
        // the frame centres it (scratch S5, record §50 §3; demo mutation
        // Ma reddens the demo-frame pin).
        .alignItems(.stretch)
        .flexGrow(1)
        .padding(Pixels(14))
        .frame(width: demoModel.animationDemoActive ? Pixels(320) : Pixels(196), alignment: .top)
        .background(demoModel.animationDemoActive ? .accent : .surface)
        .cornerRadius(Pixels(14))
    }
}

/// The main pane (see `demoBody()`).
@MainActor
private struct DemoMainPane: Component {
    var content: some ElementGroup {
        Column(gap: Pixels(12)) {
            DemoHeroStack()

            // **Milestone 3's exit criterion**, and it is in the main pane
            // rather than in the `ScrollView` below — placed there when an
            // `onClick` hitbox swallowed its scroller's wheel over its own
            // rect (divergence 16, retired by `DD-Y`). See `CounterPanel`.
            //
            // Four things a human has to look at here, and no assertion in
            // this repo can see any of them: whether clicking feels
            // responsive, whether the hover highlight tracks the pointer,
            // whether the focused panel is visibly distinguishable, and
            // whether **+** / **-** move the count once **F** has focused
            // it. CLAUDE.md records the criterion as open until somebody
            // reports.
            CounterPanel()

            // **A second size, and it is a diagnostic rather than
            // decoration.** The atlas key is
            // `(resolvedFontKey, glyphID, size, subpixelVariant,
            // scaleFactor)` (spec §3.5). Every letter of "Text renders" at
            // 22pt also occurs in the paragraph below at 13pt, so a key
            // that dropped `size` would serve one of the two from the
            // other's slot and the mismatch is visible without measuring
            // anything: a heading built from body-sized glyphs, or the
            // reverse.
            Text("Text renders").font(size: 22)

            // **The wrapping path.** No width is declared: the column's
            // `.alignItems(.stretch)` below lowers to a cross-axis frame
            // that proposes the pane's content width to this leaf, and the
            // lowered text measurement wraps at it — so the paragraph
            // re-wraps on every horizontal resize with no
            // constant in this file naming a width. The string is long
            // enough to take three or more lines at the 920pt default and
            // to change its line count well before the window reaches its
            // minimum size.
            //
            // **Two lines of it are the milestone's own record**, so that
            // what is on screen and what is written down are the same
            // sentence.
            Text("""
                 CoreText shapes this paragraph, a shelf packer places \
                 each glyph in an R8 atlas exactly once, and the fragment \
                 shader tints the coverage it samples with the theme's \
                 text colour. Drag the window's edge and watch the line \
                 breaks move: layout asks this leaf to measure itself at \
                 the width it was offered, and paint re-shapes at the \
                 width layout settled on.
                 """)

            DemoScrollBox()
        }
        // The hero box declares its height and fills its width from
        // here, and so does the wrapping paragraph — which is what makes
        // it re-wrap on resize. (This used to name "the row of weights";
        // the clipping-and-scroll milestone replaced that row with the
        // `ScrollView` box above, which declares both of its axes and
        // takes nothing from this line.)
        .alignItems(.stretch)
        .flexGrow(1)
        .padding(Pixels(16))
        .flexGrow(1)
        .background(.surface)
        .cornerRadius(Pixels(14))
    }
}

/// The main pane's hero `Stack` (see `demoMainPane()`).
@MainActor
private struct DemoHeroStack: Component {
    var content: some ElementGroup {
        // **The Stack milestone's exit criterion.** Replaces the
        // plain accent hero box with a `Stack` of three children of
        // visibly different sizes — a backdrop, a "photo" panel
        // nested inside it, and a numeral badge nested inside that —
        // all centred on one another rather than sequenced.
        //
        // **Z-order is the one thing about a `Stack` no positional
        // test can see.** Every rect's `(x, y, width, height)` comes
        // out identical whichever child painted first, so a
        // regression that reversed paint order would leave all 517+
        // layout tests green; only a human looking at the window can
        // tell that "3" is drawn ON the panel rather than the panel
        // painting over it. That is why this element, and not a unit
        // test, is what the milestone's exit criterion asks a human
        // to look at (CLAUDE.md records whether that look has
        // happened yet).
        //
        // Declaration order is back-to-front (the `Stack` TYPE's doc
        // comment, `Stack.swift` — not `Stack.paint`'s, which says
        // only why the stack's own background is emitted before its
        // children; `paint` itself just calls `content.paintGroup`
        // and the ordering claim is one level up): the backdrop is
        // declared first and painted
        // first, the badge is declared last and painted last, so it
        // sits on top. If the order in this file were reversed, the
        // backdrop — the largest child, exactly covering the
        // container — would paint over both smaller children and
        // "3" would vanish entirely; that is the plainly-wrong
        // result a flipped z-order produces here.
        //
        // `.alignSelf(.flexStart)` opts this one item out of the
        // surrounding column's `.alignItems(.stretch)` (EP-8):
        // without it, the `Stack`'s own auto width would stretch to
        // the whole pane and the "sizes to its largest child"
        // property (`Stack.swift`'s doc comment) would be invisible
        // — the backdrop would end up centred in far more empty
        // space than its own 360×128, rather than the container
        // visibly being exactly that size.
        Stack(alignment: .center) {
            Box()
                .frame(width: Pixels(360), height: Pixels(128))
                .background(.accent)
                .cornerRadius(Pixels(12))
            Box()
                .frame(width: Pixels(160), height: Pixels(72))
                .background(.surface)
                .cornerRadius(Pixels(10))
            Box {
                Text("3").font(size: 13)
            }
            .frame(width: Pixels(28), height: Pixels(28))
            .background(.surfaceSecondary)
            .cornerRadius(Pixels(14))
        }
        .alignSelf(.flexStart)
    }
}

/// The main pane's scrolling list box (see `demoMainPane()`).
@MainActor
private struct DemoScrollBox: Component {
    var content: some ElementGroup {
        // **The clipping-and-scroll milestone's exit criterion.**
        // Replaces the three-weights filler row (M1's flexGrow demo,
        // now covered by the sidebar rows and the header bar above) with
        // a `ScrollView` over the row list below — the one element in this file
        // that exercises clipping (rectangular AND, since ruling CL-A's
        // follow-on, rounded), wheel routing with trackpad momentum,
        // and an indicator painted over text.
        //
        // **`ScrollView` has no modifier surface** — it conforms to
        // `Element`, not `StyledElement` — so nothing here can size
        // or grow it directly; the wrapping `Box` below is sized
        // instead. What follows, down to "Two things fix it", is the
        // LEGACY engine's history (production ran it until stage
        // 6b); the paragraph after it says what holds now. Measured
        // (a throwaway probe against this exact tree) rather than
        // assumed: giving the wrapping `Box` an explicit height alone
        // does NOT bound the viewport, because CSS Sizing §4.5's
        // automatic minimum floors a container at its CONTENT height on
        // whichever axis is its MAIN axis relative to ITS OWN parent —
        // here, height.
        //
        // **Ruling FS-3 has since landed — both halves of that floor
        // are implemented — and this box is STILL unaffected by it,
        // re-measured for the sizing milestone's own Task 9 rather
        // than assumed.** FS-3's fix is `min(specified size
        // suggestion, content size suggestion)`, and the specified
        // half is read from the item's own `Style.size` (an explicit
        // `.height(_:)`), which `FlexEngine` resolves only when
        // `resolveDimension` finds a definite value there. This box
        // declares no `.height(_:)` at all — only `.flexGrow(1)` and
        // `.flexBasis(Pixels(0))` below, and a flex basis is not a
        // specified size suggestion in `FlexEngine`'s reading of
        // §4.5. So the `min` still reduces to `content` here exactly
        // as it did before FS-3, and removing `.minHeight(Pixels(0))`
        // still silently overrides the box back up to the full height
        // of the stacked rows: **14000pt**, which is `demoRowCount *
        // rowHeight` and so moves with the count above rather than
        // being a constant of this tree. (Re-measured after the list
        // became a 500-row `List`; the figure here read 1120 — 40 x
        // 28 — until then, which was this tree's answer when the list
        // was a `for` loop over 40 rows. `List` declares
        // `count * rowHeight` as a fixed style property whether or
        // not those rows are built, so windowing does not lower it.)
        // Two things fixed it on the legacy engine, both on the
        // wrapping `Box` alone: `.minHeight(Pixels(0))` replaced the
        // automatic (content-based) floor with a literal zero, and
        // `.flexGrow(1).flexBasis(Pixels(0))` made the box's HEIGHT
        // grow-derived rather than content-derived.
        //
        // **What holds now (plan task 7, stage 8, ruling `LR-ET`).**
        // Under the proposal authority there is no automatic minimum:
        // the box is two frames — a greedy
        // `.frame(minHeight: 0, maxHeight: .infinity)` that takes the
        // pane's leftover height and reflows on resize, inside a fixed
        // `.frame(width: 420)` (flexible inner, fixed outer, both
        // aligned where the content sat: `LR-ES`'s R5). A greedy
        // frame's lower bound is its content unless it declares a
        // minimum — SwiftUI's rule, probe
        // `swiftui-engine-stage-8.swift` F0/F1 — so `minHeight: 0` is
        // the spelling of the old cancellation. **Here it is inert,
        // measured** (record §50 §3, O1/O2; demo mutation Mb): the box
        // holds a lowered `ScrollView` whose viewport fills its
        // proposal on the scrolling axis (`LR-BB`), so nothing floors
        // the box. It is kept because it is the right spelling for
        // content that does not fill, and the demo cannot pin it —
        // `aGreedyFrameAnswersBelowItsContentOnlyWithAZeroMinimum`
        // does.
        //
        // **Width takes the opposite route, and is a real cost — but
        // NOT the same automatic-minimum gap, and this paragraph used
        // to say it was.** (CLAUDE.md used to record the same
        // correction under divergence 5; that entry is retired now
        // that ruling FS-3 is implemented — see
        // `docs/superpowers/2026-08-30-sizing-decisions.md`.) The
        // viewport's WIDTH is
        // `ScrollView`'s own MAIN axis relative to this wrapping
        // `Box`, and there is no modifier to grow it — but the real
        // blocker, found by mutation, is that `ScrollView` conforms
        // to `Element`, not `StyledElement`, and has no modifier
        // surface at all, so nothing can reach
        // `viewportStyle.flexGrow`: setting `flexGrow = 1` there
        // (inside `ScrollView.requestLayout`) makes the viewport fill
        // at every width, an ordinary main-axis flex fact unconnected
        // to §4.5. A minimum width on the `Box` was not an unused
        // escape either — measured bit-identical to no width spelling
        // at all (on the legacy engine). Each row below is pinned to a literal
        // 420pt instead, which is what fixes the viewport's own
        // content-based width at exactly 420 regardless of the pane's
        // available space; the wrapping `Box` repeats the same literal
        // so its rounded background matches the viewport with no gap.
        // Unlike the height fix, this one does not reflow on resize —
        // the same trade-off the 196pt sidebar above already makes.
        Box {
            ScrollView(.vertical) {
                // **The absolute-positioning milestone's exit
                // criterion**, and it is deliberately declared HERE —
                // inside the scroller, above the rows — because both
                // properties it exists to show are invisible anywhere
                // else in this file.
                //
                // `Deferred` does two things and each one has a
                // plainly-wrong failure: it hoists its subtree to the
                // root layer, so the rows declared *after* it would
                // paint over the panel if the hoist were lost, and it
                // resets the clip stack to the whole surface with no
                // accumulated offset, so the scrim would be cropped to
                // the 420pt viewport — and would slide away as the
                // list scrolled — if the portal were lost.
                //
                // **Neither is checkable by any assertion over rects.**
                // A `Deferred` contributes no layout node: its child's
                // `(x, y, width, height)` are identical whether or not
                // the hoist and the clip reset happen, exactly as a
                // `Stack`'s children are identical under a reversed
                // paint order. That is why this is a look and not a
                // test, and why CLAUDE.md records the look as the
                // milestone's open criterion.
                //
                // **`.position(.absolute)` is what "against the window"
                // means**, mechanically: an absolute box is placed
                // against the nearest ancestor whose position is not
                // `.static`, and nothing between here and the root
                // declares one — so its containing block is the root's
                // padding box, the whole window. `inset(Pixels(0))`
                // then gives both insets on both axes with an `auto`
                // size, which stretches the scrim across all of it.
                // Being absolute also takes it out of the scroll
                // content's flow, so it adds no row and no height.
                //
                // **The scrim is translucent rather than opaque**, so
                // that "the modal covers the window" and "the modal
                // replaced the window" are distinguishable at a glance
                // — an opaque one makes them identical to the only
                // check that can see either. It is *gated* rather than
                // dimmed further: see `showModal`'s own comment for why
                // the demo must be un-scrimmed by default.
                //
                // **Gated on `showModal`.** The `if` takes one
                // structural slot whether or not the modal is shown
                // (plan task 8, ruling `ID-B`), so the `List` below
                // keeps one index across the toggle rather than
                // sliding into the modal's slot, and the modal's own
                // elements start fresh on each opening (`ID-C` resets
                // what an evaluated `if` removes). Before `ID-B` the
                // `List` adopted the modal's slot while it was hidden;
                // it holds no cross-frame state, so nothing showed.
                if demoModel.showModal {
                    demoModal()
                }

                // **`List`, not a `for` loop over every row.** A loop
                // builds an element, measures a `Text` and shapes a
                // string for every row in the data, whether or not it
                // is on screen; `List` builds only the rows
                // intersecting the viewport plus a two-row overscan,
                // so the cost of a frame is set by the viewport's
                // height and not by `demoRowCount`. That is why the
                // count below can be 500 without the frame growing.
                //
                // **`rowHeight` is the authority for a row's height**:
                // the wrapper `Box` `List` puts around each row pins
                // that height (and removes the automatic minimum that
                // would otherwise let a tall string grow past it).
                //
                // **The row below ALSO declares a 28pt height
                // (`.frame(height: Pixels(28))` since stage 8),
                // a second literal that must agree with `rowHeight`
                // and that nothing checks — since stage 6b's root
                // switch, on purpose** (ruling `LR-DJ`). Before it, the
                // row reached 28 by CSS cross-axis stretch. Under the
                // proposal authority a stretch is a cross-axis frame
                // AROUND the row (`LR-AC`, stage-2 probe X9: an outer
                // greedy-height frame places its fixed child at the
                // child's own height, centred), so the row itself
                // stayed as tall as its label and `.alignItems(.center)`
                // had nothing to centre in — every label sat 6pt
                // high. Declared, the row is 28 under either authority
                // (measured: 0 differing pixels in all twelve images at
                // the legacy default, record §41 §4 arm H0). Since
                // stage 8 the declaration is a `.frame`, whose default
                // `.center` alignment does the vertical centring the
                // `Box`'s own `.alignItems(.center)` used to (`LR-ES`).
                List(demoRows, rowHeight: Pixels(28)) { row in
                    // Alternating row backgrounds, deliberately painted
                    // edge-to-edge with the viewport: `ScrollView`'s
                    // own `.cornerRadius(_:)` below (ruling CL-A) cuts
                    // the clip to the SAME 14pt curve the wrapping
                    // `Box`'s background paints, so a row scrolled to
                    // the very top or bottom is cut by that curve too
                    // instead of painting square into the corner the
                    // background left transparent. The two radii are
                    // two separate literals that must agree — nothing
                    // enforces that they do, see `ScrollView.cornerRadius`'s
                    // doc comment — and this demo is where a mismatch
                    // would show.
                    Box {
                        Text("Row \(row.id + 1) of \(demoRowCount) — a scrollable list item")
                    }
                    // Vertical centring within the row is this
                    // frame's default `.center` alignment; horizontal
                    // stays leading — the outer frame's `.leading`
                    // below, the ordinary reading direction for a list
                    // item's label (demo mutation Md reddens the
                    // demo-frame pin without it). See the `rowHeight`
                    // note above (`LR-DJ`).
                    .frame(height: Pixels(28))
                    .padding(Edges(top: .pixels(Pixels(0)), right: .pixels(Pixels(12)),
                                  bottom: .pixels(Pixels(0)), left: .pixels(Pixels(12))))
                    .frame(width: Pixels(420), alignment: .leading)
                    // On the padding wrapper, so it spans the padding.
                    .background(row.id.isMultiple(of: 2) ? .surface : .surfaceSecondary)
                }
            }
            .cornerRadius(Pixels(14))
        }
        .frame(minHeight: Pixels(0), maxHeight: Pixels(.infinity), alignment: .topLeading)
        .frame(width: Pixels(420), alignment: .leading)
        .background(.surface)
        .cornerRadius(Pixels(14))
    }
}

/// The modal, gated on `showModal` inside `demoScrollBox()`'s scroller.
@MainActor
private func demoModal() -> some Element {
    Deferred {
        Stack(alignment: .center) {
            Column(gap: Pixels(8)) {
                Text("Modal").font(size: 22)
                Text("""
                     Declared inside the list, painted \
                     over it, and clipped by the window \
                     rather than by the scroller.
                     """)
            }
            // The fifth `.alignItems(.stretch)` in this
            // file, and the only one not paying for a
            // childless `Box` measuring 0 (ruling
            // EP-8): both children here are `Text`,
            // which shrink-wraps correctly on a
            // column's cross axis since ruling TX-H. It
            // buys two other things. The labels read
            // left-aligned rather than centred, and —
            // the load-bearing half — each `Text`
            // takes the panel's whole 320pt content
            // width instead of shrink-wrapping to its
            // own max-content. **That was written to
            // deny divergence 8 its input, and that
            // reason has expired**: paint now wraps at
            // the width layout measured at, so a
            // shrink-wrapped label is safe. Kept
            // because it is what makes the labels share
            // one left edge, which is a look rather
            // than a workaround.
            .alignItems(.stretch)
            .flexGrow(1)
            .padding(Pixels(20))
            .frame(width: Pixels(360))
            .background(.surface)
            .cornerRadius(Pixels(16))
            // Absorbs its own clicks so the scrim's
            // dismiss handler does not fire through
            // the panel. It registers AFTER the scrim
            // — a container registers before
            // descending — and both sit on the same
            // hoisted layer, so a registration-index
            // tie-break puts this one on top
            // (`topmostOpaqueHitbox`). There is no
            // chaining, so the scrim never sees a
            // click that landed here.
            .onClick {}
            // A click absorber, not a control: to an
            // accessibility client the panel is a group
            // holding the modal's text, its folded label
            // and press kept (SwiftUI arm T3p; plan task
            // 12 part 2, ruling `IX-X` item 4). It now
            // declares an `AXNode`, so while the modal is
            // up it writes one `$ax` slot (`AB-U`) — no id
            // path moves and nothing is drawn.
            .accessibilityRemoveTraits(.isButton)
        }
        .position(.absolute)
        .inset(Pixels(0))
        .background(.scrim)
        // **This is what makes the scrim a modal
        // rather than a wash**, and it is spec exit
        // criterion 4 made visible: an `onClick`
        // registers an OPAQUE hitbox, a wheel event
        // stops at the topmost opaque hitbox unless it
        // is a scroller or sits inside one on its own
        // layer (`DD-Y`), and `Deferred` has hoisted
        // this one to the root layer over the whole
        // window, inside no scroller there. So
        // with the modal up, a wheel over the scrim
        // moves nothing — the limitation three
        // milestones recorded, closed. Clicking
        // dismisses, which is also how a human tells
        // the hitbox is really there.
        .onClick { demoModel.showModal = false }
        // A button to an accessibility client (AB-G).
        // The panel inside is interactive (its
        // click-absorbing `onClick {}`), so the scrim
        // keeps its children. The panel itself stays
        // UNlabelled on purpose: its combined label is
        // the modal's text, which a label would hide
        // (AB-Y).
        .accessibilityLabel("Close modal")
        // While the modal is up an accessibility
        // client reads only the scrim's subtree —
        // nothing behind it is published until it
        // closes (SwiftUI arms M1–M3; ruling `IX-X`
        // items 3–4). Draws nothing.
        .accessibilityAddTraits(.isModal)
    }
}

/// A deliberately all-native preview of the migration path.
///
/// Run `METALUI_NATIVE_LAYOUT_PREVIEW=1 swift run MetalUIDemo` to open this
/// instead of the established CSS-layout milestone demo. Its visible geometry
/// is formed only by native proposal/layout/placement nodes: overlays, frames,
/// padding, stacks, a flexible spacer, and ordered paint wrappers. The rounded
/// panel exposes background, clip, and border composition without relying on
/// legacy CSS decoration.
@MainActor
private struct PreviewToggle: Component {
    @State private var isSelected = false

    var elementID: ElementID? { ElementID("native-preview-toggle") }

    // `some ProposalElementGroup`, not `some ElementGroup`: the opaque type must
    // say its content is proposal content, or the marker below does not conform
    // (ruling MC-G).
    var content: some ProposalElementGroup {
        Rectangle(width: Pixels(168), height: Pixels(95),
                        color: isSelected ? .separator : .accent)
            .aspectRatio(16.0 / 9.0)
            .overlay(alignment: .topTrailing) {
                Rectangle(width: Pixels(20), height: Pixels(20),
                                color: isSelected ? .accent : .separator)
            }
            .opacity(0.72)
            .onTap(hoverColor: .surface) { isSelected.toggle() }
    }
}

/// One tappable cell of the preview's grid (ruling GR-AE): it toggles its own
/// colour, so a human looking at the preview can tell a live grid cell from a
/// painted rectangle.
@MainActor
private struct GridPreviewCell: Component {
    @State private var isSelected = false

    var elementID: ElementID? { ElementID("native-preview-grid-cell") }

    var content: some ProposalElementGroup {
        Rectangle(width: Pixels(80), height: Pixels(24),
                  color: isSelected ? .accent : .separator)
            .onTap(hoverColor: .surface) { isSelected.toggle() }
    }
}

extension GridPreviewCell: ProposalElementGroup {}

extension PreviewToggle: ProposalElementGroup {}

/// A private flexible leaf for the migration preview. Its ideal width makes
/// the proposal stack's compression and `layoutPriority` visible as the window
/// changes size; production elements will acquire their own proposal-aware
/// measurements during the remaining migration work.
private struct PriorityPreviewPanel: ProposalElement {
    let idealWidth: Pixels
    let color: ColorToken

    struct Layout { var node: LayoutNodeID }

    mutating func requestProposalLayout(_ id: GlobalElementID,
                                        pass: inout LayoutPass) -> (ProposalNodeID, Layout) {
        let idealWidth = Double(idealWidth.value)
        let node = pass.requestNativeLeaf { proposal in
            LayoutMeasurement(size: SizeD(width: Swift.min(idealWidth, proposal.width ?? idealWidth),
                                           height: 48))
        }
        return (node, Layout(node: node.layoutNodeID))
    }

    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                           layout: inout Layout, pass: inout PrepaintPass) {}

    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                        prepaint: inout Void, pass: inout PaintPass) {
        pass.fill(bounds, color: pass.theme[color], cornerRadii: Corners(all: Pixels(8)))
    }
}

/// The proposal-layout preview tree (`METALUI_NATIVE_LAYOUT_PREVIEW=1`), built
/// only from the proposal vocabulary.
@MainActor
public func nativeLayoutPreviewContent() -> some Element {
    ZStack {
        Color(.background)
        ZStack {
            Color(.surface)
            VStack(alignment: .leading, spacing: Pixels(20)) {
                // Omitted spacing uses the recorded SwiftUI HStack default.
                HStack {
                    Rectangle(width: Pixels(72), height: Pixels(72), color: .accent)
                    Rectangle(width: Pixels(420), height: Pixels(18), color: .surfaceSecondary)
                }
                // The proposal Text bridge receives this VStack's concrete
                // cross-axis width, so narrowing the window visibly rewraps
                // glyphs rather than scaling a rectangle placeholder.
                Text("Native proposal text measures and wraps from the parent width.")
                    .proposalLayout()
                    .foregroundColor(.textPrimary)
                // The viewport retains the parent height while its content is
                // measured with an unspecified vertical proposal. Scroll with
                // the wheel to exercise the native clip and input path.
                ProposalScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: Pixels(8)) {
                        Text("Proposal scroll content stays intrinsically tall.")
                            .proposalLayout()
                            .foregroundColor(.textPrimary)
                        Rectangle(width: Pixels(520), height: Pixels(48), color: .accent)
                        Rectangle(width: Pixels(520), height: Pixels(48), color: .surfaceSecondary)
                        Rectangle(width: Pixels(520), height: Pixels(48), color: .accent)
                    }
                }
                .cornerRadius(Pixels(8))
                .frame(height: Pixels(96), alignment: .topLeading)
                .border(.separator, width: Pixels(1), cornerRadius: Pixels(8))
                // Both panels prefer 480pt, more than the preview's available
                // width. The accented panel keeps its ideal width first; the
                // secondary panel receives the remaining proposal as the user
                // narrows the window.
                HStack(spacing: Pixels(12)) {
                    PriorityPreviewPanel(idealWidth: Pixels(480), color: .accent)
                        .layoutPriority(1)
                    PriorityPreviewPanel(idealWidth: Pixels(480), color: .surfaceSecondary)
                }
                Spacer()
                HStack(spacing: Pixels(12)) {
                    Rectangle(width: Pixels(168), height: Pixels(64), color: .surfaceSecondary)
                    PreviewToggle()
                    // This dimmed control is intentionally inert: it exercises
                    // `allowsHitTesting(false)` around an inner gesture.
                    Rectangle(width: Pixels(168), height: Pixels(64), color: .accent)
                        .opacity(0.35)
                        .onTap {}
                        .allowsHitTesting(false)
                    // Stage G's grid on screen (ruling GR-AE): two rows, two
                    // columns, the last cell tappable. It is APPENDED to this
                    // row, and its 172x56 fits the 752pt inner width beside the
                    // 528pt already here, so nothing declared before it moves —
                    // which is what lets lane 4's preview pixel delta be read as
                    // "the grid's own box and nothing else".
                    Grid(horizontalSpacing: Pixels(12), verticalSpacing: Pixels(8)) {
                        GridRow {
                            Rectangle(width: Pixels(80), height: Pixels(24), color: .accent)
                            Rectangle(width: Pixels(80), height: Pixels(24),
                                      color: .surfaceSecondary)
                        }
                        GridRow {
                            Rectangle(width: Pixels(80), height: Pixels(24),
                                      color: .surfaceSecondary)
                            GridPreviewCell()
                        }
                    }
                }
            }
            .padding(Edges(all: Pixels(36)))
        }
        .padding(Edges(all: Pixels(48)))
        .background(.surface)
        .border(.separator, width: Pixels(1), cornerRadius: Pixels(16))
        .clip(cornerRadius: Pixels(16))
        .frame(maxWidth: Pixels(.infinity), maxHeight: Pixels(.infinity))
    }
}

/// The text-input demo (roadmap item 14, `METALUI_TEXT_INPUT_DEMO=1`): two
/// fields and a line echoing the first, a `SecureField`. A separate root, not a panel of
/// `demoContent()`, whose every rect the lowering corpus and the cross-platform
/// frame pin. Typing here is the human look TI-F owes: an input method's
/// marked text and candidate window, dead keys, a drag, a double click, ⌘C/⌘V
/// to and from another app, and plain-letter keymap bindings staying quiet
/// while a field is focused.
@MainActor
public func textInputDemoContent() -> some Element {
    Column(gap: Pixels(12)) {
        Text("Text input").font(size: 22)
        TextField("Type here: an input method, a selection, copy and paste",
                  text: demoModel.fieldText) { demoModel.fieldText = $0 }
            .background(.surfaceSecondary)
        TextField("A second field — Tab does not move here; click it",
                  text: demoModel.secondFieldText) { demoModel.secondFieldText = $0 }
            .background(.surfaceSecondary)
        Text(demoModel.fieldText.isEmpty ? "(the first field echoes here)" : demoModel.fieldText)
        // A secure field (`SCF-A`): bullets, no copy or cut, no marked text; the line below echoes only the count.
        SecureField("Password", text: Binding(get: { demoModel.passwordText }, set: { demoModel.passwordText = $0 }))
            .background(.surfaceSecondary)
        Text("Password: \(demoModel.passwordText.count) characters")
        // Multi-line (TI-H): return breaks a line, up and down keep the
        // column, the wheel scrolls it.
        // `{{token}}` chips (`MD-AB`): the closure runs when the text changes, not per frame.
        TextEditor("A multi-line editor: return, up and down, the wheel",
                   text: demoModel.editorText) { demoModel.editorText = $0 }
            .textEditorHighlights { text in
                var found: [TextEditorHighlight] = []
                var from = text.startIndex
                while let open = text.range(of: "{{", range: from..<text.endIndex),
                      let close = text.range(of: "}}", range: open.upperBound..<text.endIndex) {
                    found.append(TextEditorHighlight(open.lowerBound..<close.upperBound,
                                                     foreground: .white, background: .blue))
                    from = close.upperBound
                }
                return found
            }
            .frame(height: Pixels(160))
            .background(.surfaceSecondary)
    }
    .alignItems(.stretch)
    .padding(Pixels(24))
    .background(.surface)
}
