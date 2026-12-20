# iOS stage 4: VoiceOver. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a MetalUI app on iPhone and iPad works with VoiceOver, Switch Control, Voice Control, Full Keyboard Access and XCUITest.

**Spec:** `docs/superpowers/specs/2026-12-17-ios-stage4-voiceover.md`. Read it whole first. §2 has the measured facts (V1..V13 and
the SwiftUI table) that the tasks cite.

**Architecture:** a pure map from `AccessibilityTree` to "what iOS should see" in `MetalUIPlatform`, tested on macOS; a UIKit bridge
that vends live elements from it; one new core entry that scrolls.

**Tech stack:** Swift 6.4, UIKit, Swift Testing, XCUITest through `xcodegen` for the developer-only harness.

## Global constraints

- One worktree per task, cut from the integration branch `ios/voiceover`; merge back in graph order. Never `git stash`. Push only if
  the caller says so.
- **No existing test changes a number**, and no field is added to `Frame`, `Hitbox`, `Handlers`, `AXNode`, `AccessibilityNode`,
  `AccessibilityTree` or `AccessibilityRequest`. One census test gains one row (Task 4). `Platform.swift` is not edited.
- Line numbers are from `8826425a`. Find by symbol name.
- New names are `package` or internal. No public API is added, so no inventory row or migration row is owed. If one turns out to be
  needed, it owes both and a `///` comment.
- Write `MetalUIPlatform.AccessibilityRequest` in files that import UIKit, and do not import `Accessibility` (name clash).
- Swift Testing. Every new test is reddened by a mutation that is then reverted; commit before mutating
  (`docs/practices/verifying-tests-can-fail.md`). The mutations named here are the minimum. Report which test each one reddened.
- Before each commit: `swift build`, `swift build --build-system native --build-tests`, the task's filter, and
  `swiftlint lint --strict --baseline .swiftlint-baseline.json` (prints nothing). A task with UIKit code also runs
  `IOS_SIMULATOR=<UDID> scripts/ios-ci.sh`.
- **Simulators: always pass a UDID.** iOS 27.2 and 27.3 both have an "iPhone Air". Tasks 2, 6, 7 and 8 use the 27.2 one,
  `A2187CE7-2DB7-48DE-99F3-536B698B0440`, one at a time. Tasks 1, 5A and 5B make their own (`xcrun simctl create UV-T5A "iPhone Air"
  <iOS 27.2 runtime id>`) and delete it at the end. Shut down what you boot. Never touch another lane's device.
- **A task writes its ruling text in its report. Task 7 writes the decisions file.** `UV-A` activation (spec §4), `UV-B` mapping (§5),
  `UV-C` identity (§6), `UV-D` scrolling and escape (§7), `UV-E` notifications (§8), `UV-F` text (§9). Anything more takes `UV-G` on from the
  integrator. Spare divergence labels: 1203, 1204.
- Commits end with:
  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  Claude-Session: https://claude.ai/code/session_0195iKYnVfr3fhm1D6HC47hR
  ```

## Task graph

```
 T1 seam, activation ─┬─► T3  map ────────────────┐
                      ├─► T4  scrolling in core ──┤
                      ├─► T5A elements ───────────┼─► T6 integration ─► T7 closeout
                      └─► T5B notifications ──────┤          │
 T2 probes, harness ──────────────────────────────┘          └─► T8 text (also needs stage 2 merged)
```

- **Group A** (together): T1, T2.
- **Group B** (together, after T1): T3, T4, T5A, T5B. No two edit the same file. T3 and T4 need no simulator.
- **Then** T6, then T7. T8 starts once T6 and stage 2 are both in the integration branch; it may run beside T7 and amends the
  closeout documents itself.
- **Critical path:** T1, T3 or T5A (the longer), T6, T7. With few agents, start T3 and T5A first. T2 does not block Group B: it may
  correct one constant (T4) and confirms the table T3 implements.

## Files

| Task | New files | Existing files, smallest edit |
|---|---|---|
| 1 | `MetalUIPlatform/TouchAccessibilityMap.swift` (types and stub), `MetalUIPlatform/AccessibilityScrolling.swift`, `MetalUI/AccessibilityScroll.swift` (stub), `MetalUIUIKit/UIKitAccessibilityBridge.swift`, `UIKitAccessibilityElement.swift` (stub), `UIKitAccessibilityNotifier.swift` (stub), `UIKitHostView+Accessibility.swift`, tests `AccessibilityActivationTests.swift` | see the next table |
| 2 | `docs/probes/swiftui-ios-accessibility.swift`, `docs/probes/uikit-ios-accessibility-clients.swift`, `docs/probes/ios/voiceover/` | none |
| 3 | tests `Tests/MetalUIPlatformTests/TouchAccessibilityMapTests.swift` | `TouchAccessibilityMap.swift` (from T1) |
| 4 | tests `Tests/MetalUITestingTests/AccessibilityScrollTests.swift` | `AccessibilityScroll.swift` (from T1); `WindowAccessibility.swift` (`isOfferedUnderIsolation` loses `private`); one census row in `Tests/MetalUITestingTests/RetainedWithStatePanelTests.swift:407` |
| 5A | tests `AccessibilityElementTests.swift` | `UIKitAccessibilityElement.swift` (from T1) |
| 5B | tests `AccessibilityNotifierTests.swift` | `UIKitAccessibilityNotifier.swift` (from T1) |
| 6 | tests `AccessibilityEndToEndTests.swift`, harness flows | fixes in the owner's file |
| 7 | decisions, record 522, `docs/verification/voiceover-ios-script.md` | the documents |
| 8 | `UIKitAccessibilityText.swift`, tests | `UIKitAccessibilityBridge.swift` (one branch) |

iOS tests are in `Examples/iOSDemo/Tests/iOSBackendTests/`.

**Edits to files other lanes touch, all in Task 1:**

| File | Edit |
|---|---|
| `Sources/MetalUIUIKit/UIKitWindow.swift` | replace the two lines `:147-148` (the stored `onAccessibilityRequest` and the empty `publishAccessibilityTree`) with forwards to the bridge; add one stored property after `services`; one line at the end of `init` |
| `Sources/MetalUIUIKit/UIKitHostView.swift` | one stored property: `weak var accessibilityBridge: UIKitAccessibilityBridge?` |
| `Sources/MetalUI/Window.swift` | one line after the `onAccessibilityRequest` assignment (`:1174-1176`): `installAccessibilityScrolling()` |

Stage 2 and stage 3 also edit the two UIKit files, on other lines. `Platform.swift`, `HeadlessPlatformWindow.swift`,
`AccessibilityTree.swift` and `AccessibilityTreeBuilder.swift` are not edited.

## Review focus

1. **With no client, nothing runs.** T1 `noClientMeansNoWork`, T6 `anIdleAppWithNoClientPublishesNothing`.
2. **The first read starts everything, and the client is told when the tree is there.** T1 `theFirstReadActivatesOnce`, T5B
   `theFirstTreeIsAScreenChange`.
3. **The cursor does not jump:** same node, same object. T5A `anElementIsTheSameObjectAcrossPublishes`.
4. **The cursor never leaves the screen, and a lazy list keeps going.** T4 `revealingTheLastRealisedRowRealisesMore`.
5. **Revealing something in a popover does not scroll the page under it.** T4 `aPopoversContentDoesNotScrollThePageUnderIt`.
6. **No element hides an actionable child.** T3 `noElementHidesAnActionableDescendant`, over every tree in the file.
7. **A streaming transcript does not flood VoiceOver.** T5B `structuralChangesAreRateLimitedAndTheLastIsTold`.

---

### Task 1: the seam and activation

When it lands, a client activates the window and sees an empty window; everything else is a stub that compiles.

**`Sources/MetalUIPlatform/TouchAccessibilityMap.swift`.** The types below, and a stub `init(_ tree:)` that makes an empty map.
```swift
/// What a touch platform's accessibility should show for one `AccessibilityTree` (`UV-B`). Pure; no UIKit.
package struct TouchAccessibilityKey: Hashable {
    /// `itself`: the element a container contributes for its own press or text, before its children.
    package enum Facet: Hashable { case node, itself }
    package var id: AccessibilityNodeID
    package var facet: Facet
    package init(_ id: AccessibilityNodeID, _ facet: Facet = .node)
}
package struct TouchAccessibilityTraits: OptionSet, Hashable, Sendable {
    package let rawValue: UInt32
    package init(rawValue: UInt32)
    // static lets: button, link, header, image, selected, staticText, notEnabled, updatesFrequently, adjustable,
    // toggleButton, textEntry, secureTextEntry, textArea
}
package enum TouchAccessibilityContainer: Sendable { case none, semanticGroup, dataTable }
package enum TouchAccessibilityValue: Equatable {
    case text(String)
    case percent(Double)                                   // a fraction; the bridge formats it in the user's locale
    case color(red: Double, green: Double, blue: Double, opacity: Double)
}
package struct TouchAccessibilityAction: Equatable { package var name: String; package var request: AccessibilityRequest }
package struct TouchAccessibilityItem: Equatable {
    package var isElement: Bool
    package var children: [TouchAccessibilityKey]          // [] for an element
    package var container: TouchAccessibilityContainer
    package var isModal: Bool
    package var label: String?
    package var value: TouchAccessibilityValue?
    package var hint: String?
    package var identifier: String?
    package var traits: TouchAccessibilityTraits
    package var isExpanded: Bool?
    package var activation: AccessibilityRequest?          // nil: the platform simulates a touch
    package var increment: AccessibilityRequest?
    package var decrement: AccessibilityRequest?
    package var customActions: [TouchAccessibilityAction]
    package var rowIndex: Int?                             // data table cells and headers
    package var columnIndex: Int?
    package var rowCount: Int?                             // the data table itself
    package var columnCount: Int?
    package init()                                         // an empty container
}
package struct TouchAccessibilityMap {
    package private(set) var roots: [TouchAccessibilityKey]
    package func item(_ key: TouchAccessibilityKey) -> TouchAccessibilityItem?
    package func parent(of key: TouchAccessibilityKey) -> TouchAccessibilityKey?
    /// The first element at or under `id`: where a cursor sent to that node lands.
    package func element(for id: AccessibilityNodeID) -> TouchAccessibilityKey?
    /// The one root that hides the rest (a menu or alert drawn over the window), else nil. `roots` is then just it.
    package var modalRoot: AccessibilityNodeID? { get }
    package init(_ tree: AccessibilityTree)
    /// A map made by hand, for the bridge's tests; parents are derived.
    package init(roots: [TouchAccessibilityKey], items: [TouchAccessibilityKey: TouchAccessibilityItem])
}
```
The frame of a key is `tree.geometry[key.id]`.

**`Sources/MetalUIPlatform/AccessibilityScrolling.swift`** (complete):
```swift
/// The side of the content a client asks to see (`UV-D`), in window directions.
package enum AccessibilityScrollSide: Sendable { case below, above, right, left }
package enum AccessibilityScrollRequest: Equatable {
    case reveal(AccessibilityNodeID)
    case page(AccessibilityNodeID?, AccessibilityScrollSide)   // nil: no node, the topmost scroller at the window's centre
}
/// Where the scroller is after a scroll, in points along its axis.
package struct AccessibilityScrollStatus: Equatable, Sendable {
    package var offset: Double, viewport: Double, content: Double
    package init(offset: Double, viewport: Double, content: Double)
    /// 1-based, and the count: `offset / viewport` rounded, over `content / viewport` rounded up; the end is the last page.
    package var page: Int { get }
    package var pageCount: Int { get }
}
/// A platform window whose clients scroll through the core. Desktop windows do not conform, so nothing runs there.
@MainActor package protocol AccessibilityScrollHosting: AnyObject {
    /// nil: nothing moved.
    var onAccessibilityScroll: ((AccessibilityScrollRequest) -> AccessibilityScrollStatus?)? { get set }
}
```

**`Sources/MetalUI/AccessibilityScroll.swift`:**
```swift
extension Window {
    func installAccessibilityScrolling() {
        (platformWindow as? any AccessibilityScrollHosting)?.onAccessibilityScroll = { [weak self] in self?.handleAccessibilityScroll($0) }
    }
    func handleAccessibilityScroll(_ request: AccessibilityScrollRequest) -> AccessibilityScrollStatus? { nil }   // T4
}
```

**`Sources/MetalUIUIKit/UIKitAccessibilityBridge.swift`:**
```swift
@MainActor protocol UIKitAccessibilityClientSignal: AnyObject {
    var isClientRunning: Bool { get }                       // VoiceOver or Switch Control
    func observe(_ handler: @escaping @MainActor () -> Void)
}
@MainActor protocol UIKitAccessibilityPosting: AnyObject {
    func post(_ notification: UIAccessibility.Notification, _ argument: Any?)
}
@MainActor final class UIKitAccessibilityBridge {
    private(set) weak var hostView: UIKitHostView?
    let notifier: UIKitAccessibilityNotifier
    var onRequest: ((MetalUIPlatform.AccessibilityRequest) -> Bool)?        // delivers a waiting activation on assignment
    var onScroll: ((AccessibilityScrollRequest) -> AccessibilityScrollStatus?)?
    private(set) var isActive: Bool
    private(set) var tree: AccessibilityTree
    var map: TouchAccessibilityMap { get }                  // built on the first read after a structural publish
    private(set) var mapBuildCount: Int, createdElementCount: Int, publishCount: Int   // test observables
    init(hostView: UIKitHostView, signal: any UIKitAccessibilityClientSignal, poster: any UIKitAccessibilityPosting)
    convenience init(hostView: UIKitHostView)               // the system's
    func clientDidRead()                                    // activates; tells the notifier
    func publish(_ tree: AccessibilityTree)
    func setMapForTesting(_ map: TouchAccessibilityMap, tree: AccessibilityTree)
    func element(for key: TouchAccessibilityKey) -> UIKitAccessibilityElement       // makes and keeps
    func existingElement(for key: TouchAccessibilityKey) -> UIKitAccessibilityElement?
    func rootElements() -> [Any]
    func hitTest(_ point: CGPoint) -> Any?                  // host view coordinates (spec §6)
    func screenFrame(of key: TouchAccessibilityKey) -> CGRect
    func activationPoint(of key: TouchAccessibilityKey) -> CGPoint
    @discardableResult func send(_ request: MetalUIPlatform.AccessibilityRequest) -> Bool
    func reveal(_ key: TouchAccessibilityKey)
    func scroll(_ key: TouchAccessibilityKey?, _ direction: UIAccessibilityScrollDirection) -> Bool
    func performEscape() -> Bool
}
extension UIKitWindow: AccessibilityScrollHosting { /* forwards to bridge.onScroll */ }
```
Everything here is real in this task. `publish`: store; with an unchanged structure return; otherwise drop the map, detach the
elements of keys gone from the new map, and call `notifier.treeDidChange(from:to:bridge:)`. `publish` builds the map only when at
least one element exists, otherwise the next read does.

**`UIKitAccessibilityElement.swift`:** `final class UIKitAccessibilityElement: UIAccessibilityElement` with
`init(key: TouchAccessibilityKey, bridge: UIKitAccessibilityBridge)`, `let key`, `private(set) var isDetached`, `func detach()`.
**`UIKitAccessibilityNotifier.swift`:**
```swift
@MainActor final class UIKitAccessibilityNotifier {
    var now: () -> Double                                   // CACurrentMediaTime
    var after: (Double, @escaping @MainActor () -> Void) -> Void   // DispatchQueue.main.asyncAfter
    init(poster: any UIKitAccessibilityPosting)
    func clientDidRead()
    func treeDidChange(from old: AccessibilityTree, to new: AccessibilityTree, bridge: UIKitAccessibilityBridge)
    func geometryDidChange()                                // after a publish that only moved things: a pending page or reveal
    func pageDidScroll(_ status: AccessibilityScrollStatus) // posts at the next publish
    func revealDidScroll()
    func clientAskedForFocus(_ id: AccessibilityNodeID)
}
```
**`UIKitHostView+Accessibility.swift`:** an extension of `UIKitHostView` overriding `accessibilityElements`,
`accessibilityElementCount()`, `accessibilityElement(at:)`, `index(ofAccessibilityElement:)`, `automationElements`,
`accessibilityHitTest(_:event:)`, `accessibilityScroll(_:)`, `accessibilityPerformEscape()`. Overriding these in an extension compiles
(checked, Swift 6 mode). The first six call `clientDidRead()`.

**Tests** (`AccessibilityActivationTests.swift`, with a fake signal and a recording poster) and their mutations:
- [ ] `noClientMeansNoWork`: make a window, lay it out, resize it, call `focusItems(in:)`, change the scene phase. No request, no
  element, no map build, no post. Mutation: activate in `init`.
- [ ] `theFirstReadActivatesOnce`, one case per entry point: the first read sends `.activate` once, a second sends nothing.
  Mutation: drop the call in one entry point.
- [ ] `aRunningClientActivatesBeforeTheHandlerIsInstalled`: signal true in `init`; assigning `onRequest` delivers one `.activate`.
  Mutation: drop the delivery in `didSet`.
- [ ] `aClientThatStartsLaterActivates`; `stoppingAClientDoesNotDeactivate`. Mutation: read the flag only in `init`.
- [ ] `anUnchangedStructureRebuildsNothing`: two publishes that differ only in geometry, one map build. Mutation: always drop the map.
- [ ] `thePageCountRoundsUpAndTheEndIsTheLastPage`: statuses (0, 400, 1000), (400, 400, 1000), (600, 400, 1000) are 1, 2 and 3 of 3;
  a zero viewport is 1 of 1. This one is pure: put it in `Tests/MetalUIPlatformTests/TouchAccessibilityMapTests.swift`. Mutation: round down.

**Verify:** the two builds, `swift test --filter "Accessibility"`, `cd Backends/SDL && swift build`, `scripts/ios-ci.sh`.
**Depends on:** nothing.

---

### Task 2: probes and the VoiceOver harness

Records spec §2 as committed probes, and gives Task 6 a way to drive real VoiceOver. No source edits.

**Files**
- `docs/probes/swiftui-ios-accessibility.swift`: the arms of spec §2.3, in the header style of `swiftui-ios-scroll.swift`. It turns
  accessibility on in its own process by calling `_AXSSetAutomationEnabled(1)` from `/usr/lib/libAccessibility.dylib` through `dlsym`, hosts
  each arm in a `UIHostingController`, waits 350 ms, and prints class, `isAccessibilityElement`, traits by name, label, value, hint, container
  type, modal, custom actions, rotor count, expanded state and frame, recursing into `accessibilityElements`, then count and `at`, then
  subviews. Turn it off before `exit(0)`.
- `docs/probes/uikit-ios-accessibility-clients.swift`: the logging view of §2.1 and the fourteen-row list of §2.2.
- `docs/probes/ios/voiceover/`: `client.swift` (a simulator binary that calls `_AXS<Name>SetEnabled(Int32)` and prints `_AXS<Name>Enabled()`
  for `VoiceOverTouch`, `FullKeyboardAccess`, `CommandAndControl`, `AssistiveTouchScanner`, `ZoomTouch`; run with `xcrun simctl spawn <UDID>`),
  `project.yml` with a UI test target, and `run.sh <UDID> <bundle id> <TestName>`. Private calls stay in this developer-only folder;
  nothing in `Sources` or CI uses them. If stage 2's `docs/probes/ios/run-ui-probe.sh` has landed, use it in place of `run.sh`.

**Learned here**
- In XCUITest `app.typeKey(.rightArrow, modifierFlags: [.control, .option])` moves VoiceOver to the next element; the up arrow increments.
- A three-finger swipe needs `XCSynthesizedEventRecord` and `XCPointerEventPath` from Objective-C, sent by `XCUIDevice.shared.eventSynthesizer`.
- Enabling Switch Control shows a system alert that covers every app and survives in SpringBoard. Reboot the device to clear it, and
  never leave it on.
- Set every client back to 0 and uninstall the probe apps at the end.
- The scratch versions may still be in `/private/tmp/claude-501/s/701590244775/scratchpad/ax/` (`sw.swift`, `act.swift`, `vo.swift`, `late.swift`, `ui/`).

| Arm (`IOS-`) | Question | Who takes it |
|---|---|---|
| A1 | spec §2.3, every row | T3 |
| A2 | spec §2.1, V1 to V9 | T1 |
| A3 | spec §2.2, V10 to V13 | T4, T5A |
| A4 | Does anything call `accessibilityActivate()`: a double tap through `XCSynthesizedEventRecord` at several gaps, VoiceOver's key command with a hardware keyboard? With `false`, where does the simulated touch land? | T5A |
| A5 | SwiftUI `ScrollView` and `List`: the offset after one three-finger swipe, at viewports 400 and 600, and what is announced. Log `accessibilityScroll` in a `UIScrollView` subclass beside it, to tell it from a pan | T4 (`pageStep`) |
| A6 | SwiftUI: the offset when the next element is below the edge: least distance, or more? | T4 |
| A7 | Does a whole-number `step` decide a slider's `4` against `40%`, and what does `step: 5` in `0...100` say? | T7 (1196) |

- [ ] Each arm runs twice with identical output, recorded in the header with a FINDINGS block.
- [ ] Where a result contradicts the spec, send it to the integrator at once, with the task it touches.
- [ ] A4 to A6 may stay unsettled. Say so in the header; spec §12 says what then holds.

**Depends on:** nothing.

---

### Task 3: the map

**Files:** `TouchAccessibilityMap.swift`, its tests. macOS only.

Implement spec §5 exactly: one pass over the tree from its roots, a switch over all 31 roles with **no `default`**, so a new role
fails to compile. English words are constants in one `enum` (1199).

**Tests** (`TouchAccessibilityMapTests.swift`; trees made by hand with `AccessibilityNode(role:…)`):
- [ ] `everyRoleMapsAsTheTableSays`: one arm per role of spec §5.2: element or container, label, value, traits. Mutations: swap label and
  value for static text; drop `toggleButton`; drop the percent.
- [ ] `noElementHidesAnActionableDescendant`: for every tree in the file, every node with an action or focusable is reachable as an
  element, or its request is on one. Mutation: make a container with a press an element only.
- [ ] `aButtonAroundAButtonGivesBoth`, `aTextWithLinksGivesTheSentenceThenEachLink`, `aTappableCardIsNamedByItsTexts`. Mutation: drop the self element.
- [ ] `aRowHandsItsSelectionActionsAndPressToItsContent`: a selected row of two texts and a button: all three selected; a text
  activates `.select(row)`, the button its own press; the row's custom actions on each; a row in a nested list takes only its own.
  Mutations: give the row's press to the button; leak into the nested list.
- [ ] `anOutlineRowSaysExpandedOnceAndHidesItsTriangle`. Mutation: keep the cell.
- [ ] `aStepperIsDecrementThenIncrement`: labels, values, and the requests name the stepper. Mutation: swap them.
- [ ] `aMenuOrAnAlertHidesTheRest`; `aSheetIsModalAndAPopoverIsNot`; `anAlertsTitleAndMessageComeFirst`.
- [ ] `aDataTableCarriesItsCountsAndCellPositions`; the header row has no row index.
- [ ] `aDisabledElementOffersNothing`. Mutation: ignore `isEnabled`.
- [ ] `aNamelessLeafGroupIsNotShown`; `aContextMenuIsACustomActionUnlessItIsTheOnlyOne`.
- [ ] `theElementForANodeIsItsFirst`: a container gives its first element, a folded cell the row's content.

**Verify:** `swift test --filter TouchAccessibilityMapTests`.
**Consumes:** `AccessibilityTree`. **Provides:** the map, as declared in Task 1. **Depends on:** T1.

---

### Task 4: scrolling in the core

**Files:** `Sources/MetalUI/AccessibilityScroll.swift`, its tests, one census row. macOS only.

Implement `handleAccessibilityScroll(_:)` by spec §7:
- `private func accessibilityScrollers(of node: AccessibilityNodeID) -> [Int]`: indices into `lastHitboxes`, innermost first. Walk
  `GlobalElementID.parent`, then the published parents; for ids whose base is not a `GlobalElementID`, start from
  `ContainedText.id`, `OutlineCell.row`, `OutlineTriangle.row`. Keep a hitbox with `scroll != nil`, `scrollContent` not zero and
  `layer == lastPublished.geometry[node]!.layer`. Refuse a node outside a modal tree (`isOfferedUnderIsolation`; make it internal).
- Reveal: map the node's window rect into the scroller's space with `Hitbox.localPoint`; the viewport is `unclipped ?? bounds`, cut by the
  window's safe area; the offset direction follows `scrollMirrored`. Carry the moved rect to the next scroller out. Both axes of a two-axis scroller.
- Page: the first scroller on the chain that scrolls on the side's axis and has room (`scrollRoom`), by `ScrollChrome.pageStep(viewport:)`.
  With no node, the chain starts at the topmost scroller under the window's centre.
- The write, once per scroller and only when the offset changes: as `dispatchScrollKey` (`ScrollKeys.swift:49-67`), clamped to the content,
  stamped with `lastTick`, then `setNeedsRedraw()`.
- Nothing here runs unless a platform installed the handler. A test calls `w.window.handleAccessibilityScroll(_:)` directly.

**Tests** (`AccessibilityScrollTests.swift`, harness windows with `accessibilityClientActive`):
- [ ] `revealingARowBelowMovesTheLeastDistance`: forty 44-point rows, viewport 400: row 9 (396 to 440) gives offset 40, row 0 then 0, a visible row nothing and nil.
  Mutations: scroll to the top edge; ignore a visible row.
- [ ] `revealingTheLastRealisedRowRealisesMore`, for a `LazyVStack` and a `List`: from row 0, reveal the next element again and again; every row
  of 200 is reached in order. Mutation: skip the published-parent walk (the `List` arm fails).
- [ ] `aRowTallerThanTheViewportShowsItsStart`; `aRightToLeftRowRevealsTheRightWay`; `aScaledScrollerRevealsInItsOwnPoints` (scale 2). Mutations: drop
  the mirrored sign; use window points.
- [ ] `nestedScrollersEachMoveWhatIsLeft`: a horizontal strip below the fold.
- [ ] `aPopoversContentDoesNotScrollThePageUnderIt`. Mutation: drop the layer test.
- [ ] `theSafeAreaIsNotCountedAsVisible`: bottom inset 34. Mutation: drop the cut.
- [ ] `aPageMovesByTheStepAndStopsAtTheEnd`: 400 of 1000: offsets 380, 600, then nil; `.above` at 0 is nil; an inner scroller at its end
  passes to the outer one; a page with no node moves the scroller at the centre. Mutation: no clamp.
- [ ] `aPageEndsACoastAndReportsItsPhases`: `.interacting` then `.idle`; a glide in flight ends; a bound `scrollPosition(id:)` follows.
  Mutation: drop `yieldTouchScroll`.
- [ ] `escapeClosesAMenuAPopoverAndASheet`: through `onInput` with Escape, pinning what §7.3 relies on. An unhandled Escape answers `false`.
- [ ] `everyStateWriteSiteIsClassified`: add `"AccessibilityScroll.swift": (1, 0, 0, 0)`.

**Verify:** `swift test --filter "AccessibilityScroll|ScrollKey|ScrollPhase|ScrollPosition|everyStateWriteSite|TouchScroll"`, and
`METALUI_VERIFY_RETAINED=1` over `AccessibilityScroll` with no trap.
**Consumes:** `AccessibilityScrollRequest`, `AccessibilityScrollStatus`. **Provides:** `Window.handleAccessibilityScroll(_:)`.
**Depends on:** T1.

---

### Task 5A: the elements

**Files:** `UIKitAccessibilityElement.swift`, `AccessibilityElementTests.swift`.

Every override reads `bridge.map.item(key)`:
- `isAccessibilityElement`, `accessibilityLabel`, `Value`, `Hint`, `Traits`, `Identifier`, `accessibilityElements` (nil for an element),
  `automationElements`, `accessibilityContainerType`, `accessibilityViewIsModal`, `accessibilityExpandedStatus`
  (`UIAccessibility.ExpandedStatus`), `accessibilityRespondsToUserInteraction`, `accessibilityCustomActions`, `accessibilityContainer`
  (its type is `AnyObject?`), `accessibilityFrame`, `accessibilityActivationPoint`, `accessibilityPath` nil.
- `accessibilityActivate()` sends `activation`; for `.focus` it first calls `notifier.clientAskedForFocus`. `nil` answers `false`.
- `accessibilityIncrement()`, `accessibilityDecrement()`, `accessibilityScroll(_:)`, `accessibilityPerformEscape()`.
- `accessibilityElementDidBecomeFocused()` calls `bridge.reveal(key)`.
- Data table, header and cell protocols on a subclass made for those keys.
- Traits for text come once, lazily, from `UITextField().accessibilityTraits`, the same with `isSecureTextEntry`, and
  `UITextView().accessibilityTraits`, only while a client is active.

**Tests**, using `setMapForTesting` with hand-made items, so Task 3 is not needed:
- [ ] `anElementIsTheSameObjectAcrossPublishes`, and reads the new label and frame. Mutation: make a new one per read.
- [ ] `aRemovedElementIsDetached` and an id that returns is a new object. Mutation: do not detach.
- [ ] `onlyReadElementsAreMade`: 1,000 rows, read one, at most two made.
- [ ] `traitsValuesAndStatesReachUIKit`: every trait bit; `40%` in en and `40 %` in de; a colour name; expanded, collapsed and unsupported.
- [ ] `textTraitsAreTheSystemsOwn`. Mutation: `.none`.
- [ ] `activationSendsItsRequestAndAnswersTheWindowsAnswer`; nil answers `false`. Mutation: always `true`.
- [ ] `customActionsSendTheirRequests`; a detached element's do nothing.
- [ ] `framesAreConvertedWhenAsked`: move the host view between two reads. `theActivationPointIsInTheVisiblePart`.
- [ ] `aHitFindsTheTopmostElement`: two layers; a container gives the nearest element; a clipped row is not hit. Mutation: use `frame`.
- [ ] `theContainersTalkBothWays`: for a three-level tree, every child's `accessibilityContainer` lists it, and count, `at` and index agree.
- [ ] `aDataTableAnswersForRealisedCellsOnly`.

**Consumes:** Task 1's bridge and map types. **Verify:** `scripts/ios-ci.sh`. **Depends on:** T1.

---

### Task 5B: notifications and scrolling results

**Files:** `UIKitAccessibilityNotifier.swift`, `AccessibilityNotifierTests.swift`.

Implement spec §8 in its order, with `AccessibilityTreeChanges` for the diff.

**Tests** (a recording poster, a fake clock and `after`):
- [ ] `theFirstTreeIsAScreenChange`; nothing before activation. Mutation: post `.layoutChanged`.
- [ ] `aMenuAnAlertOrASheetComingAndGoingIsAScreenChange`. Mutation: diff only children.
- [ ] `structuralChangesAreRateLimitedAndTheLastIsTold`: 60 structural publishes in one second, with reads: at most 3 posts, the last after the last
  publish. Then 10 s of silence: none. Mutations: no limit; no trailing post.
- [ ] `nothingIsPostedWhenNobodyReadSinceTheLastPost`. Mutation: drop the read flag.
- [ ] `movingOrRelabellingPostsNothing`.
- [ ] `aPageScrollSaysWhereItIsOnceTheFrameIsDrawn`: `Page 2 of 3`, after the publish and not before, also when only geometry changed. Mutation: post at once.
- [ ] `aRevealAsksForALayoutCheck`, under the same limit.
- [ ] `focusMovingToAFieldMovesTheCursor`; not for a button, and not when the client asked. Mutation: drop `clientAskedForFocus`.
- [ ] `theBridgeTurnsFingersIntoSides`: `.down` below, `.up` above, `.left` right, `.right` left, `.next` below then right, `.previous` above then left; no
  scroll answers `false` and posts nothing. Mutation: swap left and right.

**Consumes:** Task 1's types. **Provides:** the notifier. **Verify:** `scripts/ios-ci.sh`. **Depends on:** T1.

---

### Task 6: integration

**Files:** `AccessibilityEndToEndTests.swift`; flows in `docs/probes/ios/voiceover/`; fixes in the owning task's file.

- [ ] Merge T2 to T5B, and `mobile` if it moved. If stage 2 or 3 is in it, resolve the UIKit files as the table says.
- [ ] `anIdleAppWithNoClientPublishesNothing`: a MetalUI `Window` on a hosted `UIKitWindow`, 30 frames with scrolling: no publish, no element, no map.
  Mutation: activate at start.
- [ ] `theDemoIsReadableEndToEnd`: the default demo after one read: every element has a label or a value; every button activates; no two
  elements share an object; walking `accessibilityElements` to the end terminates.
- [ ] `aFocusedElementBelowTheFoldIsRevealed` through `accessibilityElementDidBecomeFocused()`, and its frame is then inside the window.
- [ ] **XCUITest on the demo app:** find a button by its label, tap it, see the result; toggle a switch; `app.debugDescription` has the demo's texts.
- [ ] **Real VoiceOver on the demo,** through the harness: forty "next" steps through a lazy list. Log each focused label and frame: in order, none skipped or
  repeated, every frame inside the window. A three-finger swipe pages. Open and close a menu and a sheet: focus goes in and comes back.
- [ ] The same walk on an iPad simulator with a split view.
- [ ] With no client, Tab on a hardware keyboard still moves MetalUI's focus (spec §12, risk 4).
- [ ] A streaming list for 30 s with VoiceOver on: count the posts and frames (`FrameTiming`), with and without it. Record both.
- [ ] Each defect gets a failing test at the lowest level that shows it, then the fix.
- [ ] `swift test --build-system native --no-parallel --filter "Accessibility|Cost|RedoneWork"`: no number moved.

**Depends on:** T2, T3, T4, T5A, T5B.

---

### Task 7: closeout

- [ ] `docs/superpowers/2026-12-17-ios-voiceover-decisions.md`: `UV-A` to `UV-F` from the reports, each with its class and probe, and "Carried"
  (spec §10 and what Task 2 left unsettled). `docs/rules/decision-prefixes.md`: a `UV-` row.
- [ ] `docs/record/522-ios-stage4-voiceover.md` and its row in `docs/record/README.md`: the mutation table, the counts, the harness's log.
- [ ] `docs/divergences.md`: 1195 to 1202 as confirmed; `docs/rules/divergence-labels.md`; both counts in `CLAUDE.md`.
- [ ] `docs/verification/voiceover-ios-script.md`, a new file: the macOS script's `ax:` markers are parsed by `theVoiceOverScriptQuotesThePublishedTree`, so do
  not extend that one and do not use `ax:` markers here. Steps with what should be heard: turning it on; reading the demo; a
  toggle, slider, stepper, picker; a text field; a list to its end and back; three-finger paging; a menu, alert and sheet, and the two-finger
  scrub; an outline; a table; rotation; a streaming list.
- [ ] `docs/verification/human-checks.md`, group `IOSVO`: the script on a device; **a double tap activates** (spec §12, risk 1); Switch Control moves
  through and selects; Voice Control "Tap <name>" and "Show numbers"; Full Keyboard Access with Tab and Space; whether a streaming reply is
  readable (the 0.5 s limit); Alloy and Foil.
- [ ] `docs/ios.md`: the stage list, and a paragraph on accessibility and XCUITest. A sentence in `docs/rules/input-focus.md` (activation, the map, one
  object per key) and one in `docs/rules/retained.md` (nothing on a desktop frame).
- [ ] `CLAUDE.md`: a Counts line; `cp CLAUDE.md AGENTS.md`; `cmp`.
- [ ] Full run: `swift build --build-system native --build-tests && swift test --build-system native --no-parallel`; `scripts/ios-ci.sh`;
  `cd Backends/SDL && swift build`; swiftlint; `zsh docs/probes/closeout-inventory-check.sh`; `zsh docs/probes/closeout-undocumented.sh`.

**Depends on:** T6.

---

### Task 8: text navigation

**Needs stage 2 merged:** `UIKitWindow.textInputView` with its `client`, `TextInputClient.elementID`, `Window.textInputClient(for:)`
(stage 2's spec §4). Check their names in the source first.

**Files:** `Sources/MetalUIUIKit/UIKitAccessibilityText.swift`, `AccessibilityTextTests.swift`; one branch in the bridge where an element is
vended; a `package` closure from node to client beside `onAccessibilityScroll` in `AccessibilityScrolling.swift`, set in
`installAccessibilityScrolling()`, so the unfocused case can ask.

- [ ] **First, one experiment** (an hour at most): on the simulator with VoiceOver on, a `UIView: UITextInput` inside a custom container, (a) vended as
  the element, (b) named by `accessibilityTextInputResponder` on our element. Move by character, select, type, delete. Take (a) unless it
  fails; record both in the probe header.
- [ ] The focused field's key vends `textInputView`, with label, hint, value, traits, frame and container set from the map on each read. Blur gives back
  the plain element. The notifier treats the change of object as a focus move.
- [ ] An unfocused `textArea` element answers `UIAccessibilityReadingContent` from the client: line at a point, content and frame of a line, the whole text.
- [ ] A secure field never gives its text, only bullets.
- [ ] Reveal leaves a focused field to stage 2's own keyboard reveal when the keyboard is up.

**Tests:** `theFocusedFieldIsTheTextInputView` (mutation: vend our element); `blurGivesTheElementBack`; `aSecureFieldNeverGivesItsText` (mutation:
read the client); `anEditorReadsByLine` with `FakeTextInputClient`; `aJoinedSelectionKeepsEachBlock`; `noClientMeansNoTextWork`.
- [ ] With real VoiceOver: focus a field in the demo, type, hear the echo in the log of focus and value changes; the lines rotor in a `TextEditor`.
- [ ] Append `UV-F`, the record's addendum, the script's text steps and the human check. `accessibilityTextInputResponder` needs iOS 18.1: if (b) is taken,
  guard it, and say what 18.0 does.

**Depends on:** T6, stage 2.
