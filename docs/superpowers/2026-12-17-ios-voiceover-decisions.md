# iOS stage 4: VoiceOver — decisions

Rulings for the touch accessibility bridge, designed in
[`specs/2026-12-17-ios-stage4-voiceover.md`](specs/2026-12-17-ios-stage4-voiceover.md) (plan
[`plans/2026-12-17-ios-stage4-voiceover.md`](plans/2026-12-17-ios-stage4-voiceover.md), record
[`../record/523-ios-stage4-voiceover.md`](../record/523-ios-stage4-voiceover.md)). Parent design:
[`specs/2026-12-05-ios-ipados-design.md`](specs/2026-12-05-ios-ipados-design.md) §6; stage 1's rulings are
[`2026-12-05-ios-backend-decisions.md`](2026-12-05-ios-backend-decisions.md) (`UK-`).

Prefix **`UV-`**, lettered. **Next unused: `UV-G`.** (`UV-A`..`UV-F` are below, in order; this line moves in the commit that
appends a ruling; read the last `## UV-` heading.) Divergence labels 1195 to 1203 are used (1203, the secure bullets, at gap closeout 2), 1204 is unused
(`docs/rules/divergence-labels.md`).

**Classes:** A matches SwiftUI on iOS, M is MetalUI's own mechanism with no SwiftUI counterpart, D differs (a divergence row).

**Probes** (SwiftUI and UIKit measured on the iPhone Air simulator, iOS 27.2, Xcode 27.3, 2026-12-17, each arm run twice; run
instructions and recorded output in the headers): `docs/probes/swiftui-ios-accessibility.swift` (`IOS-A1` every row of the
element table, `IOS-A5` and `IOS-A6` the three-finger page and the next-element walk, `IOS-A7` the slider's value) and
`docs/probes/uikit-ios-accessibility-clients.swift` (`IOS-A2` who asks and when, V1..V9; `IOS-A3` how VoiceOver walks, V10..V13;
`IOS-A4` who calls `accessibilityActivate()`), driven by the harness in `docs/probes/ios/voiceover/` (`run.sh`, `client.swift`,
`axpress.swift`). Where the spec of 2026-12-17 and a probe disagree, **the probe is the authority** and the item says so.

---

## UV-A — activation, and what costs nothing without a client

**Class M.** Probe `IOS-A2` (V1..V9), `IOS-A4`.

**Decision.**

1. `UIKitAccessibilityBridge` sends `.activate` once, at the first of: VoiceOver or Switch Control running when the window is made,
   or either status notification arriving with the flag true; **the first read** of the host view's `accessibilityElements`,
   `accessibilityElementCount()`, `accessibilityElement(at:)`, `index(ofAccessibilityElement:)`, `automationElements` or
   `accessibilityHitTest(_:event:)`. It never turns off (`AB-B`). An activation before `Window` installs its handler is kept and
   delivered on assignment.
2. The first read is answered with no elements; the next frame collects and publishes, and the notifier posts `.screenChanged` on
   the first non-empty publish (V9: VoiceOver focused the first element within 0.6 s, XCUITest found and tapped "Item 2").
3. Nothing is gated on `AccessibilityRequest.current`: it is nil for Full Keyboard Access, for Voice Control and for part of XCTest,
   **and for `accessibilityActivate()`** (`IOS-A4`: UIKit calls it on the element, from an `AXElement` client, with the technology nil).
4. **Cost without a client:** one weak reference on the host view, one bridge object and two notification observers per window;
   no tree is built, no map, no element, no post (`noClientMeansNoWork`, `anIdleAppWithNoClientPublishesNothing` over the default demo
   for thirty frames). With Tab on a hardware keyboard and no client, MetalUI's own focus still moves and the bridge stays inactive
   (`tabWithNoClientStillMovesMetalUIsFocus`; spec risk 4 closed). **Cost with a client:** a publish whose structure is unchanged
   builds no map (`anUnchangedStructureRebuildsNothing`, `AB-K`).
5. **Text traits are asked afresh until the system answers non-empty** (Task 6; the real field answer with VoiceOver running is 262144, text entry); see UV-C item 5. `METALUI_TRACE_ACCESSIBILITY=1` is a debug variable that writes one `AX` line per thing a client makes the backend do (focus, post, scroll). Read once, at
   the first line a client causes, so an app with no client never looks at the environment.

**What the probes changed in the spec's section 2.1.**

- V4 Full Keyboard Access reads only after Tab, through the focus engine's `focusItems(in:)`, with the technology nil. It is the
  first focus update, not the switching on.
- **V5 Voice Control did not reproduce.** It reads only when `ApplicationAccessibilityEnabled` is already true when the app starts.
  The first-read rule is unaffected.
- V2's first read came 1.9 s after the status flag (the spec said 3 s); V9's focus within 0.6 s (the spec said 0.8 s).
- V3 Switch Control: the signal was measured, its reads were not (its alert covers the app and survives in SpringBoard;
  `run.sh` refuses it without `ALLOW_SWITCH_CONTROL=1`). Unsettled, human check `IOSVO`.
- `accessibilityActivate()`: called, with the technology nil, for an `AXElement` client (`-press`, `-_performActivate`); on `false`
  UIKit simulates one touch at `accessibilityActivationPoint`. **Not seen from VoiceOver's own double tap or key commands in the
  simulator** (every synthesized tap arrived as an ordinary touch). A double tap on a device is owed (human check `IOSVO`).

**Rejected.** `isApplicationAccessibilityEnabled` (iOS 27): only an earlier start for V4 to V6, which V9 shows is not needed, and
needs the iOS 27 SDK everywhere; always on (breaks the cost rule); VoiceOver and Switch Control only (XCUITest, Voice Control and
Full Keyboard Access would see an empty window); drawing a frame inside the first read (re-enters layout from any UIKit call site);
`isAccessibilityElement` on the host as a trigger (UIKit reads it for other reasons).

**Tests.** `AccessibilityActivationTests` (six), `anIdleAppWithNoClientPublishesNothing`, `tabWithNoClientStillMovesMetalUIsFocus`.

## UV-B — the map from the tree to what iOS sees

**Class A where it follows SwiftUI's iOS tree (every row of spec §2.3 reproduced by `IOS-A1`; also a `DatePicker` is a static text plus a button "Date Picker", a `ProgressView(value:)` a percent), D for 1195 to 1198 and 1200.** Probe `IOS-A1`, `IOS-A7`.

**Decision.** `TouchAccessibilityMap` (`MetalUIPlatform`, `package`, pure, tested on macOS) is built once per structural publish and
read lazily. Spec §5 is the table; the items below are what it settled or corrected.

1. Element or container by the spec's rules (§5.1): a node with no children is an element; a node with children is a container
   that first contributes a **self element** when it says or does something of its own; an outline row's cell and triangle fold
   away; a stepper's two buttons are `<label>, Decrement` then `<label>, Increment`; a leaf group, row, cell, table, menu, popover,
   sheet, alert or radio group with nothing to say is not shown.
2. **A list row has no self element** (found against the real demo trees): a selectable `List` row with a press read twice, as
   "Row 0, button" and then "Row 0". SwiftUI exposes a row's content elements only, each carrying the row's selection, press and
   actions (§5.3). A data table's row keeps its element, because its cells take no actions and the row's custom actions need a
   carrier (`aListRowWithAPressIsItsContentNotAnExtraElement`, `aSelectableListRowIsItsContentOnce`).
3. **Custom actions are listed last declared first**, as SwiftUI lists them (spec §2.3); the request keeps the declared index
   (`customActionsAreListedLastDeclaredFirst`).
4. **An outline folder's first element is a button and a header and says expanded**, as SwiftUI's (`anOutlineRowsFirstElementIsAHeader`,
   `anOutlineFolderIsAHeaderThatSaysExpanded`); the folder's other elements and the files are not headers.
5. **A slider says its plain number** (divergence 1196, as written). The probe (`IOS-A7`) corrected the spec: SwiftUI's percent is
   decided by the **range**, not the step. It says `N%` only when the range is exactly `0...1` or `0...100`, and the plain number
   for every other range whatever the step (`4` for `0...10`, `0.8` for `0...2`, `40` for `0...99` and `0...101`, `-3` for
   `-10...10`). MetalUI's slider node publishes no range (`AccessibilityNode.numericRange` is set for splitters only), so the rule
   cannot be applied. Publishing the range on the slider node would change what AppKit's `AXMinValue` and `AXMaxValue` and SDL's
   AccessKit node say, so it was **not done in this stage**; carried below.
6. A text field keeps its title as its label next to its value (1195); a menu or menu picker is a plain button (1197); a text with
   links is the sentence and then each link as an element (1198); a segmented or radio picker's group keeps its title and a context
   menu is the custom action `Show Menu` (1200). Roles and traits otherwise follow spec §5.2; a press on a role with no button trait
   adds button, as SwiftUI does.
7. **Judgement calls.** A press adds `.button` only when the traits have none of button, link, staticText, image, textEntry or
   adjustable (spec §2.3 measured a text with `onTapGesture` as static text only). An alert's self element is a static text whose
   label is the title and whose value is the message. A stepper's halves are keyed by the two button children's ids, decrement first;
   a half with no action, or on a disabled stepper, is notEnabled.
8. The map is a value: tested on macOS against hand-made trees and against the real demo trees (`AccessibilityDemoMapTests`: the
   default demo, controls, table, lazy, menus, overlays, text input, display, an outline in a scroller, a selectable list). Every
   reachable key is read once, a self element's parent is its node, an element has no children.

**Rejected.** Percent for a step of 1 (the probe shows the range decides); a scroller node or a scroll bar element in the tree
(moves desktop trees, 1202); `accessibilityElements` built on every publish (the tree is mapped on first read after a structural
change, elements are made when read).

**Tests.** `TouchAccessibilityMapTests` and `TouchAccessibilityMapTreeTests` (the role table, no element hides an actionable
descendant, the card named by its texts, the row's hand-over, the outline, the stepper, modals, tables, disabled elements, the
context menu), `AccessibilityDemoMapTests`.

## UV-C — identity, elements, frames and hit testing

**Class M.** Probe `IOS-A3` (V10), `IOS-A4`. A node that changes shape keeps its object, but its class is fixed at creation, so a table that appears later is not given the table protocol.

**Decision.**

1. **One object per key while the node is in the tree** (a key is the node id and whether it is the node or its self element). The
   cursor is an object reference, so this keeps it still across frames (`anElementIsTheSameObjectAcrossPublishes`). Elements are
   made when read, hold no data and answer from the bridge's current map (`onlyReadElementsAreMade`: a container of 1,000 rows makes
   the rows one at a time). Removal detaches: the object leaves the table, is not an element, has a zero frame and answers `false`;
   an id that returns is a new object (`aRemovedElementIsDetached`, `AB-D`).
2. **Frames are converted at the time of the call** (`UIAccessibility.convertToScreenCoordinates`), unclipped, so VoiceOver knows
   where an off-screen row is. **The activation point is the centre of the visible part**, so a simulated touch lands on what shows
   (`framesAreConvertedWhenAsked`).
3. **Hit test:** the greatest `(layer, order)` whose visible frame contains the point (`AB-W`), then up to the nearest element;
   nothing hit is nil (`aHitFindsTheTopmostElement`). Containers and children agree both ways (`theContainersTalkBothWays`).
4. A **modal** (a `.menu` or `.alert` last root) is the only root the host exposes; a sheet and `.isModal` are isolated by the
   builder.
5. **Text traits are the system's own** (UIKit's `UITextField`, secure field and `UITextView` answers, which include private bits),
   asked afresh until the system returns them non-empty (the real answer for a field with VoiceOver running is 262144, text entry). **`systemTextTraits` is not cached while empty**: UIKit answers `[]` until an accessibility
   client has loaded its support, so a first read from XCUITest or Voice Control would otherwise leave the process with `[]` for
   good (`anEmptySystemAnswerForTextTraitsIsNotKept`, `textTraitsAreTheSystemsOwn`).
6. Values: a percent in the user's locale, a colour as its `accessibilityName`, a secure field one bullet per character.
   `accessibilityRespondsToUserInteraction` is true when the element has a request and is enabled. A disabled element answers
   `false` and sends nothing.
7. Data tables answer `UIAccessibilityContainerDataTable` for realised rows only (`aDataTableAnswersForRealisedCellsOnly`).
8. iOSDemo's tests cannot name `package` types (a different package name), so `UIKitAccessibilityTesting.swift` builds maps from
   plain values for them.

**Rejected.** Caching the converted frame; one object per publish; a self element that is not a key of its own; the host view as
every child's container.

**Tests.** `AccessibilityElementTests` (twelve), `AccessibilityEndToEndTests.theDemoIsReadableEndToEnd`.

## UV-D — scrolling and escape

**Class A (follows the measured SwiftUI behaviour; 1201 and 1202 are the exceptions).** Probe `IOS-A5`, `IOS-A6`, `IOS-A3` (V10..V12).

**Decision.** VoiceOver does not scroll a custom view (V10). The core gains `Window.handleAccessibilityScroll`
(`Sources/MetalUI/AccessibilityScroll.swift`, found through a `package protocol` the window looks for once; a desktop window does
not conform, so no desktop frame runs any of it). The measurements replaced two of the spec's numbers.

1. **Reveal.** When an element gets VoiceOver's focus the innermost scroller around it moves only if the element is **wholly beyond
   an edge** (touching an edge is inside; a half-visible row does not move it), and then it moves so that **150 points** are left
   to spare past the edge, in the reading direction; the next scroller out does the same for what is left. *Measured:* the first
   scroll of a SwiftUI scroller moved 155.17 and every later one 150 whatever the viewport (300, 400, 600). The extra 5.17 of the
   first is unexplained (a safe-area or inset rounding) and is not reproduced: the slack is a flat 150. A row taller than the
   viewport shows its far edge 150 inside. The safe area is not counted as visible. A scaled scroller reveals in its own points;
   right-to-left mirrors the sign. The write is instant, as a page key's (`yieldTouchScroll`, clamped, the indicator stamp, the
   scroll phase), so `scrollPosition(id:)`, `onScrollPhaseChange` and lazy rows follow; revealing the last realised row realises
   more and the walk goes on (V11).
2. **Page.** A three-finger swipe moves the innermost scroller that can go that way by **one whole viewport, no overlap**, clamped.
   *Measured* (`IOS-A5`, ScrollView and List alike): 400, 400, 400 at a 400-point viewport and 600 at 600. The spec's "viewport less
   20" (`ScrollChrome.pageStep`) is **rejected**. The bridge turns UIKit's direction into the side of the content wanted (V12): `.down`
   is below, `.up` above, `.left` right, `.right` left; `.next` is below, else right; `.previous` above, else left. At the end the core
   answers nil and the bridge returns `false`, so VoiceOver tries the parent and then plays its edge sound. The page count rounds up
   (`thePageCountRoundsUpAndTheEndIsTheLastPage`).
3. **Finding the scroller.** From the node's id up its parents, then up its published parents (a `List` row's content does not hang
   under the row's id, `OG-F`), taking hitboxes with a scroll axis, some content and **the node's own layer**. The layer test keeps a
   popover inside a scroller from moving the page under it; the published-parent walk is for `OG-F`'s `List`-row shape. The layer test
   is shown on a real tree by `theMenusDemosPopoverDoesNotScrollItsPage` (mutation L1: dropping the test reddened it) and on a
   synthetic one by `aPopoversContentDoesNotScrollThePageUnderIt`. **No real demo tree needs the published-parent walk** (a census of
   ten trees, L2): it stays for `OG-F` and is pinned only by `revealingTheLastRealisedRowRealisesMore` over synthetic trees. The real
   list's viewport reads 18 points shorter once scrolled, so a page back is not the exact reverse of a page forward.
   A node outside every scroller (a section title) pages nothing and answers nil
   (`aPageBelowThenAboveReturnsTheRealListAndATitleOutsideAScrollerPagesNothing`).
4. **Escape.** A two-finger scrub sends the Escape key through `onInput`, down then up; menus, popovers, sheets and alerts already
   close on it, and the answer is whether the key was handled (`escapeClosesAPopoverAndASheetAndAnUnhandledOneAnswersFalse`).

**Rejected.** New public `AccessibilityRequest` cases (a source break, and the answer needs a position, not a `Bool`); real
`UIScrollView`s behind the canvas (a second scroll state); a scroller node in the tree; scrolling with an animation (the cursor
frame would lag; divergence 1201); the least-distance reveal (SwiftUI leaves 150).

**Tests.** `AccessibilityScrollTests` (twelve), `theBridgeTurnsFingersIntoSides`, `aFocusedElementBelowTheFoldIsRevealed`.

## UV-E — notifications

**Class M.** Probe `IOS-A2` (V8, V9), real VoiceOver and XCUITest on the demo (Task 6). Task 6 streamed the markdown demo for about 16 s on the iPhone Air simulator (machine load 400 to 600): the same frame work with and without VoiceOver (retained-trace lines 51,873 both); with VoiceOver 17 `layoutChanged` and one `screenChanged` posts, spaced 0.52 s. The app has no `FrameTiming` hook, so a person should measure on a device (`IOSVO9`).

**Decision.** After a publish while a client is active, `UIKitAccessibilityNotifier` posts at most one of, in this order:

1. **`.screenChanged`:** the first non-empty tree; or a menu, alert or sheet root appeared, changed or went; or the only root
   changed. **When a menu, alert or sheet goes away, the screen change names the element the cursor was on when it came up, if
   that element is still published; otherwise it names nil** (`aModalGoingReturnsTheCursorToWhatOpenedIt`). Without it VoiceOver
   took the cursor to the top of the page after a sheet closed, and a user who opened the sheet from a button wants that button.
   The cursor moving inside the modal does not change the target; a modal that goes with no cursor ever having been on the page is
   the plain screen change.
2. **`.pageScrolled`** with `Page n of m`, once the page's frame is drawn, also when only geometry changed.
3. **`.layoutChanged` naming the field,** when keyboard focus moved to a text element and VoiceOver did not ask (`clientAskedForFocus`).
4. **`.layoutChanged`, nil,** when the structure changed and a client has read since the last post, or a reveal moved something.

**The layout post is limited to one per 0.5 s with a trailing post,** so a streaming transcript does not interrupt speech and the last
change is told (`structuralChangesAreRateLimitedAndTheLastIsTold`: sixty publishes in a second post at most three). **A cursor move to
a field counts toward that limit**, so a change just after it waits for the interval's end; the move itself is never held
(`aCursorMoveToAFieldCountsTowardTheLayoutLimit`). Screen changes and page statuses are posted at once and replace a waiting layout
post. A label, value or geometry change posts nothing: elements are live (`movingOrRelabellingPostsNothing`). No announcement is made
up. **0.5 s is a choice, not a measurement;** a human check listens to a stream.

**Rejected.** A post per frame; `.announcement` for value changes (SwiftUI relies on `updatesFrequently`); posting before activation.

**Tests.** `AccessibilityNotifierTests` (eleven).

## UV-F — text navigation (Task 8)

Plan Task 8, on stage 2 (`UT-A`, record 521; spec §4). Class A in what a person meets (a SwiftUI field *is* a `UITextField`: the element
and the `UITextInput` are one object), M in how (the text input view is vended in place of the plain element). No divergence: labels
1203 and 1204 stay unused.

**The experiment** (`docs/probes/ios/ui/p12-text-ax`, run twice, identical; iPhone Air, iOS 27.2): a `UITextInput` view inside a
custom container, (a) handed out as the element in `accessibilityElements`, (b) named by `accessibilityTextInputResponder` on our own
`UIAccessibilityElement`. VoiceOver does not run in the simulator in a way a test can drive, so character, word and line movement and the
edit rotor were **not** compared; the system's and XCUITest's reads were. Both arms put one element "Name" in order with the keyboard up,
both took `typeText`, both passed `performAccessibilityAudit`. **(a) reports a `TextField`; (b) reports a `TextView` for a single-line
field,** the traits carry an extra system bit, and (b) exists only from iOS 18.1 (on 18.0 the field would be an element with no text
navigation). Nothing measurably failed in (a), so **(a) is taken** and no availability guard is needed. Text movement by VoiceOver
is a human check (`IOSVO12`), and if it fails on a device the fallback to try is (b) behind `if #available(iOS 18.1, *)`.

1. **The focused field's object is the text input view** (`UIKitAccessibilityBridge.object(for:)`, `vendedTextView(for:)`). It is vended
   for a node key when the node has the focus (`tree.focused`), the view's client is for that node (`client.elementID == node id`),
   and the map says it is a text element (`.textEntry`, `.secureTextEntry` or `.textArea`). Its label, hint, value, identifier, traits,
   frame, activation point, custom actions and the requests (activate, scroll, escape, focus arrival) are **read afresh from the plain
   element for the key** (`UIKitTextInputView` overrides in `UIKitAccessibilityText.swift`), so the two never disagree, the editing trait
   of Task 13 is the element's, and the view adds only the `UITextInput` side. The view is an element only while vended
   (`isAccessibilityElement` reads the bridge). The root list, a container's children, `index(ofAccessibilityElement:)` and the hit test all
   go through `object(for:)` and `key(of:)`. **Blur gives the plain element back** (the same object as before the focus, kept by
   the bridge). A client for another field than the tree's focus vends nothing yet (the tree catches up).
2. **A joined selection keeps each block its own element.** While the selection spans blocks the client reports the container's id
   (`UT-K`), which names no block, so no member is vended; once it narrows to one block the client reports that block's id and the
   view stands for that block alone. No text geometry is added by stage 4.
3. **A change of object is a focus move.** When the text input view takes or gives up the focused field after the tree named it
   (`UIKitWindow.setTextInputClient` then `bridge.textClientDidChange()`), the bridge posts `.layoutChanged` naming the new object at once
   (the view; at a blur the plain element), counted toward the 0.5 s limit like the move to a field. The tree's own publish names the view
   when the client came first. A client moving to another field posts nothing for the field it left.
4. **An unfocused editor is read by line.** A `.textArea` item's element is a `UIKitAccessibilityTextAreaElement`, which answers
   `UIAccessibilityReadingContent` from the core's client for the node: the line at a screen point (translated to window points), a
   line's content, a line's frame, the whole text as the page. The client comes through `AccessibilityScrollHosting.onAccessibilityTextClient`
   (`package`, beside `onAccessibilityScroll`, set in `installAccessibilityScrolling()` to `Window.textInputClient(for:)`), asked only when
   a reading client asks, so a window nobody reads asks nothing. Lines come from `lineRange(containing:)` of the client; a text that ends
   in a newline has an empty last line; the walk always advances and stops at 100,000 lines.
5. **A secure field never gives its text.** The vended view's value is the map's bullets (`TouchAccessibilityMap` masks them); a secure
   item read through the line protocol answers its bullets and is never given the client, whatever the client holds.
6. **Reveal is stage 2's while the keyboard is up.** VoiceOver's cursor arriving at the focused field does not ask the core for
   a scroll when the keyboard's overlap is above 0 (`bridge.keyboardIsUp`, set by the window with its tracker), since `TextReveal.swift`
   keeps the field above the keyboard and two scrolls would fight; with the keyboard down, or at any other element, it reveals as before.
7. **Cost.** Without a client nothing runs: `textClientDidChange()` returns before touching the map while the bridge is inactive, the
   view's overrides are asked only by a reader, the closure to the client is called only by one; no desktop window conforms
   (`TextInputDesktopCostTests` and stage 4's desktop cost tests hold unchanged).

**Rejected.** (b) as the way (`accessibilityTextInputResponder`: iOS 18.1 and a `TextView` for every field); making the view always an
element (it would shadow the plain element when no field is focused); caching the line table (a text can change with its length
unchanged, and VoiceOver asks per line; the cost is one `lineRange` call per line before the one asked); giving a secure field the
reading protocol.

**Tests.** `AccessibilityTextTests` (eight): `theFocusedFieldIsTheTextInputView`, `blurGivesTheElementBack`, `aSecureFieldNeverGivesItsText`,
`anEditorReadsByLine`, `aJoinedSelectionKeepsEachBlock`, `noClientMeansNoTextWork`, `aChangeOfObjectIsAFocusMove`,
`aFocusedFieldIsLeftToTheKeyboardsReveal`, each with a mutation that reddens it (record 523 addendum). `theFocusedTextFieldCarriesTheEditingTrait`
and the XCUITest flows (`typeText`) hold.

**Carried.** What VoiceOver does with the vended view (character, word and line movement, selection, the edit rotor, the echo of a typed
character, the lines rotor of an unfocused editor) is unmeasured: human checks `IOSVO12` and `IOSVO13`. `accessibilityPageContent` is
the whole text, not the visible page (SwiftUI's and UIKit's own answer for a long editor was not probed). The point from VoiceOver is
taken as a translation of the screen point by the host view's screen origin (`windowPoint(fromScreen:)`), true for the supported
orientations, not measured under rotation. A text with very many lines costs a walk per ask.

---

## Carried

1. **A content `List` with no enclosing vertical scroller publishes no rows (`AB-X` rule 1), so VoiceOver sees an empty list there,
   on iOS and on the Mac.** It is a desktop behaviour that predates stage 4 and not this stage's to change. Case: the outline demo
   (`METALUI_OUTLINE_DEMO=1`, `outlineDemoContent()`) sits in no scroller: its rows are drawn (over a hundred glyphs) and the tree
   holds the table and no `.row` after 1, 6 or 40 frames; wrapped in a `ProposalScrollView` it publishes its rows. Pinned by
   `aContentListWithNoScrollContextPublishesNoRowsAtAnyFrame`. An app puts such a list inside a `ScrollView` until the core decides
   otherwise.
2. **The slider's percent rule** (exactly `0...1` or `0...100` says `N%`, 1196) needs the slider node to publish its range. That
   changes `AXMinValue` and `AXMaxValue` on AppKit and the AccessKit node on SDL, so it is a core decision, not a touch backend's.
3. **The words the bridge says are English constants** (1199): `Increment`, `Decrement`, `Expand`, `Collapse`, `Show Menu`,
   `Ascending`, `Descending` and `Page n of m`. Lazy page counts are estimates (the tree holds only realised rows). SwiftUI's own
   page announcement text could not be read from the probe (a block), so `Page n of m` is MetalUI's wording.
4. **Unsettled by the probes, owed to a device** (human checks `IOSVO`): a double tap reaching `accessibilityActivate()` (`IOS-A4`);
   Switch Control's reads (V3); Voice Control's reads (V5 did not reproduce); which row VoiceOver lands on after a page swipe;
   the 5.17 point extra of a first reveal; the next-element scroll for a `List` (`IOS-A6` stopped after four rows); the two-finger
   scrub; what VoiceOver speaks; the iPad and a split view; a `FrameTiming` measurement of a streaming reply with VoiceOver on.
5. **Text navigation** is `UV-F` (Task 8). XCUITest's `typeText` into a field works since stage 2 (the editing trait).
6. **Hosted native views** are none on iOS (`AccessibilityTree.nativeViews` is always empty); when hosting reaches iOS the bridge
   vends the view in its place, as AppKit does (`NV-I`).
7. **Left out** (spec §10): a link rotor for a text's links; custom rotors; `accessibilityUserInputLabels`; magic tap; drag and drop
   by VoiceOver; localising the bridge's words; a VoiceOver page or line in `CodeView` and the terminal (a `TextEditor` has them since `UV-F`);
   list position ("3 of 40"), which SwiftUI does not give either; the scroll bar element (1202); audio graphs; braille output.
8. **The 0.5 s layout limit** is a guess until a person listens to a stream (UV-E).
9. **Stage 3's trees** (a list header, native menus) reach the map through roles, not control types; re-run the demo walk after the
   merge.
