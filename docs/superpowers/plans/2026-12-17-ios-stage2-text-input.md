# iOS stage 2: text input. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** MetalUI's own text fields work with the iOS keyboard, autocorrect, marked text, selection handles and edit menu, keep
clear of the keyboard, and can share one selection across fields.

**Spec:** `docs/superpowers/specs/2026-12-17-ios-stage2-text-input.md`. Read it whole before any task. §2 has the measured
facts (L1..L10, S1..S7) the tasks cite.

**Architecture:** the core offers the focused text as a `TextInputClient` (UTF-16 document). `MetalUIUIKit` shows it to UIKit
through one `UIView: UITextInput` with a `UITextInteraction`. Both sides meet in `package` protocols in `MetalUIPlatform`.
Desktop platforms do not conform, so nothing runs there.

**Tech stack:** Swift 6.4, UIKit, Swift Testing, XCUITest through `xcodegen` for the developer-only harness.

## Global constraints

- Work in a worktree per task, branched from the integration branch `ios/text-input`. Merge back in the order of the graph. Never
  `git stash`. Push only if the caller says so.
- **No existing test changes a number.** In particular: `theRedoneWorkFieldsAddNothingToAnIdleFrame` (19,378 bytes), the 38-field
  environment fingerprint, `handlersGainsOneReferenceMember` (`Handlers` 480 bytes), the 736-byte `Hitbox` stride, and
  `TouchRoutingCostTests`.
- New state is out of line (a class reference that is `nil` on desktop) or a custom `EnvironmentKey`. **No stored property on
  `TextField`, `TextEditor` or `CodeView`**: each costs an allocation per view type.
- **Only Task 1 edits the shared files** in the table below. Later tasks fill in functions in files of their own. A later task
  that finds it needs one more hook adds one line, and names it in its report.
- Line numbers in the spec and here are from `8209bd4e`. Find by symbol name.
- New tests: Swift Testing, each reddened by a mutation that is then reverted (`docs/practices/verifying-tests-can-fail.md`:
  commit before mutating).
- A new public declaration has a `///` comment and a row in `docs/probes/closeout-inventory-map.tsv`.
- Rulings `UT-A`.. go to `docs/superpowers/2026-12-17-ios-text-input-decisions.md`. To keep parallel tasks from colliding, the
  letters are fixed by the spec's section heads (`UT-A` §3.1 to `UT-I` §3.9, `UT-J` and `UT-K` §3.10). **A task writes its ruling
  text in its report; Task 14 writes the file.** A ruling a task needs beyond these takes the next free letter from the
  integrator (`UT-L` on). Divergence labels are the spec's §8; a task that finds another takes 1172 to 1174 from the integrator.
- Before each commit: `swift build`, `swift build --build-system native --build-tests`, the task's test filter, and
  `swiftlint lint --strict --baseline .swiftlint-baseline.json` (prints nothing). A task with UIKit code also runs
  `IOS_SIMULATOR=<its simulator> scripts/ios-ci.sh`.
- Simulators: Task 3 and Task 13 use "iPhone 17" (`48ACE15F-D8CD-4D20-A70F-444B138CACB8`). Any other task creates its own
  (`xcrun simctl create UT-T4 "iPhone 17"`) and deletes it before it finishes. Never touch another lane's simulator.
- Commits end with:
  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  Claude-Session: https://claude.ai/code/session_0195iKYnVfr3fhm1D6HC47hR
  ```

## Task graph

```
 T1 seam, hooks ──┬─► T3  UIKit text view ─────────┐
                  ├─► T4  keys, keyboard tracker ──┤
                  ├─► T5  field client ───────┬────┤
                  ├─► T6  code, terminal ─────┼────┤
                  ├─► T7  touch ──────────────┼────┼─► T13 integration ─► T14 closeout
                  ├─► T8  trait modifiers ────┼────┤
                  ├─► T9  keyboard safe area ─┼────┤
                  ├─► T10 reveal, dismissal ──┼────┤
                  └─► T11 joined selection ───┴► T12 joined client
 T2 probes, harness (starts with T1; T5, T7, T8, T9, T10 read its results)
```

- **Group A** (together): T1, T2.
- **Group B** (together, after T1): T3, T4, T5, T6, T7, T8, T9, T10, T11. No two edit the same file. T7, T9 and T10 start with the
  parts that do not wait on a probe, and take constants and rules from T2 when it lands.
- **Then** T12 (needs T5 and T11), T13, T14.
- **Critical path:** T1, then T5 or T11 (the longer), T12, T13, T14. With few agents, start T11, T5, T3, T7 first.

## Shared-file edits, all in Task 1

| File | Edit |
|---|---|
| `Sources/MetalUI/Window.swift` | 13 one-line hooks (H1..H13 below); five members lose `private` |
| `Sources/MetalUI/StateTable.swift` | two optional references beside `scrollPhases`, `overscroll` |
| `Sources/MetalUI/TextEditing.swift` | `TextEditState.joinedSelection`; `TextTargetHooks` loses `final`; `TextInputTarget` takes `hosted:` and reads `metrics`, `joined` |
| `Sources/MetalUI/TextField.swift`, `TextEditor.swift`, `MultilineText.swift` | `hosted:` passed to the target; caret condition; joined selection |
| `Sources/MetalUI/Code/CodeView.swift` | `hosted:` passed to the target; primary caret condition |
| `Sources/MetalUIUIKit/UIKitWindow.swift` | one stored property, one line in `init` |
| `Sources/MetalUIUIKit/UIKitHostView.swift` | one stored closure, two guards |
| `Sources/MetalUITesting/HeadlessPlatformWindow.swift` | one option, one recorder property |

`Sources/MetalUIPlatform/Platform.swift` is **not** edited. Edited by one later task each: `TouchInput.swift` (T7),
`SafeAreaLayout.swift`, `SafeArea.swift`, `Frame.swift`, `Sheet.swift`, `AnchoredPresentation.swift`, `AlertPanel.swift` (T9),
`TextField.swift` and `MultilineText.swift` geometry as a static function (T5). Other lanes: stage 3 edits `presentMenu` in
`UIKitWindow.swift`, stage 4 edits `publishAccessibilityTree`; neither touches a line this plan touches.

## Review focus

1. **Backspace with a caret** deletes one character, once, and at offset 0 of a block reaches `onKeyPress(.delete)`. T3
   `aCaretBackspaceArrivesAsASelectionThenADelete`, T5 `theDeleteSelectionIsDroppedBeforeTheKey`.
2. **A controlled field that rejects an edit** leaves UIKit and MetalUI agreeing after the next frame. T5
   `aRejectedEditIsReportedToTheHost`.
3. **Marked text is not aborted** by the frame that draws it. T5 `aFrameThatShowsWhatUIKitSetReportsNothing`.
4. **Focus that passes through `nil`** between two fields keeps the keyboard. T3 `aClientClearedAndSetInOneTickKeepsFirstResponder`.
5. **A selection end scrolled out of the lazy window** is not moved by UIKit's clamped copy of it. T12
   `aClampedEndIsNotWrittenBack`.
6. **A swipe over a focused field** scrolls and does not move the caret. T7 `aDragOnAFocusedFieldScrollsItsScroller`.
7. **A desktop window** runs none of this. T1 `aWindowWithoutAHostCostsWhatItDid`.

---

### Task 1: the seam and every shared hook

Small in behaviour, wide in files. When it lands, the app behaves as before and all stubs return "nothing".

**New files:**

`Sources/MetalUIPlatform/TextInputTraits.swift` (public; Task 8 documents them):
```swift
public enum KeyboardType: Hashable, Sendable {
    case `default`, asciiCapable, numbersAndPunctuation, URL, numberPad, phonePad, namePhonePad, emailAddress,
         decimalPad, twitter, webSearch, asciiCapableNumberPad
}
public struct SubmitLabel: Hashable, Sendable {   // static lets: done, go, send, join, route, search, `return`, next, `continue`
    package enum Kind: Hashable, Sendable { case done, go, send, join, route, search, `return`, next, `continue` }
    package let kind: Kind
}
public struct TextInputAutocapitalization: Hashable, Sendable {   // static vars: never, words, sentences, characters
    package enum Kind: Hashable, Sendable { case never, words, sentences, characters }
    package let kind: Kind
}
package struct TextInputTraits: Hashable, Sendable {
    package var keyboardType: KeyboardType = .default
    package var submitLabel: SubmitLabel?                        // nil: the field's own default
    package var autocapitalization: TextInputAutocapitalization? // nil: the platform's default
    package var autocorrectionDisabled: Bool?                    // nil: the platform's default
    package var isSecure = false
    package var isPlain = false                                  // code: no correction, no smart punctuation
    package var tint: Hsla?
}
```

`Sources/MetalUIPlatform/TextInputHosting.swift`:
```swift
package enum TextInputKind: Sendable { case field, verticalField, editor, secure, code, external, joined }
package enum TextInputDirection: Sendable { case left, right, up, down }
package enum TextInputCommand: Sendable { case cut, copy, paste, select, selectAll, undo, redo }
package struct TextInputChange: OptionSet, Sendable { // .text, .selection, .marked, .geometry, .traits
    package let rawValue: Int
    package init(rawValue: Int) { self.rawValue = rawValue }
}
/// A place in a document that survives an edit elsewhere or a change of the shown fields. Plain clients use `member: nil`.
package struct TextInputAnchor: Hashable { package var member: AnyHashable?; package var offset: Int }
package struct TextInputSelectionRect: Equatable, Sendable {
    package var rect: Bounds<Pixels>; package var containsStart: Bool; package var containsEnd: Bool; package var isRightToLeft: Bool
}
package struct KeyboardOverlap: Equatable, Sendable {
    package var height: Pixels      // from the window's bottom edge, the home-indicator area included; 0 when hidden
    package var isMoving: Bool
}

/// All offsets are UTF-16 offsets into the text as displayed (marked text included). All points and rects are window points.
/// Out-of-range arguments are clamped, never trapped.
@MainActor package protocol TextInputClient: AnyObject {
    var elementID: AccessibilityNodeID { get }
    var kind: TextInputKind { get }
    var traits: TextInputTraits { get }
    var length: Int { get }
    func text(in range: Range<Int>) -> String
    var selection: Range<Int> { get }
    var markedRange: Range<Int>? { get }
    func setSelection(_ range: Range<Int>)
    func insertText(_ text: String)
    func deleteBackward()
    func replace(_ range: Range<Int>, with text: String)
    func setMarkedText(_ text: String, selected: Range<Int>)
    func unmarkText()
    func anchor(at offset: Int) -> TextInputAnchor
    func offset(of anchor: TextInputAnchor) -> Int
    /// The text's visible rect after every clip; nil when none of it shows.
    var visibleBounds: Bounds<Pixels>? { get }
    /// Whether the text is the topmost thing at `point`.
    func owns(_ point: Point<Pixels>) -> Bool
    func caretRect(at offset: Int) -> Bounds<Pixels>
    func selectionRects(for range: Range<Int>) -> [TextInputSelectionRect]
    func boundingRect(for range: Range<Int>) -> Bounds<Pixels>
    func closestOffset(to point: Point<Pixels>) -> Int
    func offset(from offset: Int, moving direction: TextInputDirection, by count: Int) -> Int
    func characterRange(containing offset: Int) -> Range<Int>
    func lineRange(containing offset: Int) -> Range<Int>
    func canPerform(_ command: TextInputCommand) -> Bool
    func perform(_ command: TextInputCommand)
    /// The keyboard was dismissed by its own key: the text gives up focus.
    func endEditing()
}
extension TextInputClient {   // anchors of a plain document
    package func anchor(at offset: Int) -> TextInputAnchor { TextInputAnchor(member: nil, offset: offset) }
    package func offset(of anchor: TextInputAnchor) -> Int { min(max(anchor.offset, 0), length) }
}

@MainActor package protocol TextInputHosting: AnyObject {
    var hostsTextInput: Bool { get }
    func setTextInputClient(_ client: (any TextInputClient)?)
    /// The client changed for a reason other than a call the host itself made.
    func textInputClientDidChange(_ change: TextInputChange)
    var keyboardOverlap: KeyboardOverlap { get }
    var onKeyboardOverlapChange: (() -> Void)? { get set }
}
```

`Sources/MetalUI/TextInputRuntime.swift`:
```swift
/// What a hosted window keeps for text input; `nil` on `StateTable` everywhere else.
@MainActor final class TextInputRuntime {
    let host: any TextInputHosting   // the platform window, which `Window` owns; clients hold the window weakly
    weak var window: Window?
    var client: (any TextInputClient)?
    var reported: TextInputSnapshot?      // what the host last saw: id, text hash and length, selection, marked range, caret rect, traits
    var isServingHost = false             // true inside a call the host made
    var overlap = KeyboardOverlap(height: Pixels(0), isMoving: false)
    var reveal: TextRevealRequest?        // Task 10
    var touch: TextTouchState?            // Task 7
}
/// What a hosted or joined field's prepaint leaves on its target. A desktop field never makes one.
struct HostedTextExtras { var metrics: TextInputMetrics?; var joined: JoinedMember? }
/// The hooks box of such a target; `TextInputTarget`'s initializers make it in place of the plain one when given `hosted:`.
final class HostedTextTargetHooks: TextTargetHooks { let extras: HostedTextExtras }
struct TextInputMetrics {
    var content: Bounds<Pixels>      // the text's own rect, window points, before render effects
    var bounds: Bounds<Pixels>       // the field's
    var font: FontKey; var system: any TextSystem; var wrapWidth: Double?   // nil: one line
    var traits: TextInputTraits
}
```

Stub files, one per owner, each holding only the functions the hooks call:

| File (in `Sources/MetalUI/`) | Functions | Owner |
|---|---|---|
| `TextInputSync.swift` | below; real in Task 1 | T1 |
| `TextFieldClient.swift` | `Window.makeFieldClient(_ id:, _ target:) -> (any TextInputClient)?` | T5 |
| `CodeTextClient.swift` | `makeCodeClient`, `makeExternalClient` | T6 |
| `TextTouch.swift` | `textHostOwnsPress(_:on:target:) -> Bool`, `textHostOwnsDrag() -> Bool`, `advanceTextTouch(to:)` | T7 |
| `TextInputTraitKeys.swift` | `EnvironmentValues.textInputTraits(secure:plain:) -> TextInputTraits` | T8 |
| `KeyboardSafeArea.swift` | `stampKeyboardOverlap(into: inout EnvironmentValues)` | T9 |
| `TextReveal.swift` | `noteTextReveal(_ reason: TextRevealReason)`, `advanceTextReveal(to:)`, `endEditingAfterSubmit(focusBefore:)` | T10 |
| `JoinedText.swift` | `struct JoinedMember`, `final class JoinedTextRegistry`, `dispatchJoinedPointer(_:) -> Bool`, `dispatchJoinedKey(_:) -> Bool`, `publishJoinedSelection()`, `settleJoinedFocus()` | T11 |
| `JoinedTextClient.swift` | `makeJoinedClient(_ registry:)` | T12 |

`TextInputSync.swift`, complete in this task: `installTextInputHost()` (casts `platformWindow as? any TextInputHosting`, checks
`hostsTextInput`, makes the runtime, sets `onKeyboardOverlapChange` to store the overlap and `setNeedsRedraw()`),
`syncTextInputClient()`, `advanceTextInput(to:)` (reads the overlap while it moves, then calls the touch and reveal stubs) and
```swift
/// Stage 4's entry: a client for any field the last frame produced.
package func textInputClient(for node: AccessibilityNodeID) -> (any TextInputClient)?
func makeTextInputClient(for id: GlobalElementID, _ target: TextInputTarget) -> (any TextInputClient)?   // joined, external, code, else field
```
`syncTextInputClient()` gives the host a new client when the focused id or kind changes, `nil` when there is none, and otherwise
compares a fresh snapshot with `reported` and sends the difference. It updates `reported` without sending while
`isServingHost`.

**Hooks in `Window.swift`** (each one line, with its ruling letter):

| | Where | Line |
|---|---|---|
| H1 | init, after `installNativeViewHost()` | `installTextInputHost()` |
| H2 | display-link chain, after `advanceTouchScroll(to: t)` | `self?.advanceTextInput(to: t)` |
| H3 | environment stamp, after the safe-area line | `stampKeyboardOverlap(into: &rootEnvironment)` |
| H4 | first line of `updateTextInputArea()` | `settleJoinedFocus(); syncTextInputClient()` |
| H5 | `dispatchTextInput` `.mouseDown`, before `focus(id)` | `if textHostOwnsPress(mouse, on: id, target: target) { return true }` |
| H6 | `dispatchTextInput` `.mouseDragged`, first | `if textHostOwnsDrag() { return true }` |
| H7 | `handleInput`, before `dispatchTextInput(event)` | `if dispatchJoinedPointer(event) { setNeedsRedraw(); return true }` |
| H8 | `handleInput`, directly before the `dispatchTextKey` stage | `if dispatchJoinedKey(event) { setNeedsRedraw(); return true }` |
| H9 | `dispatchTextKey` mode | a vertical field on a hosted window uses `.editor` |
| H10 | `dispatchTextKey`, after `onSubmit()` | `endEditingAfterSubmit(focusBefore: id)` |
| H11 | first line of `publishFocusedSelection()` | `publishJoinedSelection()` |
| H12 | end of `setEditState` when it stored, and of `applyEdit` | `noteTextReveal(.caretMoved)` |
| H13 | `focusedElement` `didSet` | `noteTextReveal(.focusMoved)` |

`editedText`, `secureEdited`, `currentText`, `applyEdit` and `setEditState` lose `private`. Every stub starts with
`guard stateTable.textInput != nil` (or `joinedText`), so a desktop call is one optional check.

**Field edits.** Where a field builds its `TextInputTarget` it passes `hosted: pass.hostedTextExtras(...)`, a helper in
`TextInputSync.swift` that returns `HostedTextExtras?`, `nil` unless `pass.frame.stateTable.textInput` or the `joinedTextField` environment key is
set. `if focused && g.selection.isEmpty` gains `&& !pass.hostDrawsCaret`. `geometry` reads `state.joinedSelection ??
state.selection` for drawing, and draws it whether focused or not. `CodeView`'s primary caret gets the same condition.

**UIKit skeleton** (so T3 and T4 own only new files): `UIKitTextInputState` (class: `view: UIKitTextInputView?`,
`tracker: UIKitKeyboardTracker?`), `UIKitWindow+TextInput.swift` with the `TextInputHosting` conformance (`hostsTextInput` **false**
until Task 3 turns it on), empty `UIKitTextInputView`, `UIKitTextKeyRouter` and `UIKitKeyboardTracker`:
```swift
final class UIKitTextKeyRouter {   // T4
    init(host: UIKitHostView)
    /// Returns the presses UIKit must get (`super`); the rest were taken.
    func began(_ presses: Set<UIPress>, client: any TextInputClient) -> Set<UIPress>
    func ended(_ presses: Set<UIPress>) -> Set<UIPress>
    func cancelled(_ presses: Set<UIPress>)
}
final class UIKitKeyboardTracker {   // T4
    init(host: UIView); var overlap: KeyboardOverlap { get }; var onChange: (() -> Void)?
}
```
`UIKitHostView`: `var textInputIsActive: () -> Bool = { false }`; `touchesBegan` calls `becomeFirstResponder()` only when it is
false; `handleKeyDown` sends its trailing `.textInput` only when it is false.

**Headless host:** `HeadlessPlatformWindow.Options.hostsTextInput` (default `false`) and
`HeadlessPlatformWindow+TextInput.swift`, recording clients and changes, with `setKeyboardOverlap(_:)` for tests.

**Steps**
- [ ] `git merge mobile` into the integration branch (conflicts are not expected: the branch has only the two documents). Run
  `swift build`.
- [ ] Record the numbers **before** any edit, with a new `Tests/MetalUITestingTests/TextInputDesktopCostTests.swift`: idle frame and
  one typed letter for `TextField`, vertical `TextField`, `TextEditor`, `CodeView` (element requests and allocations). Commit it
  green.
- [ ] Add the files, hooks and stubs. The cost tests and every existing pin still pass.
- [ ] Classify the new members where the guards ask: `everyStateTableAndAnimationStoreChannelIsClassified`,
  `everyStateWriteSiteIsClassified`, `everyReaderOfTheFocusedElementIsNamed`.
- [ ] Tests in `TextInputSeamTests.swift` with a fake client factory: focusing sets a client once; moving focus sets the next with
  no `nil` between; blur sets `nil`; a change during `isServingHost` is not reported, the same change from the app is.
- [ ] `scripts/ios-ci.sh`; `cd Backends/SDL && swift build`.

**Mutations:** drop H4 (no client); report while `isServingHost` (the silence test); remove the guard in a stub (the cost tests).
**Depends on:** nothing. **Review before group B starts**: everything after it builds on these signatures.

**Task 1 as landed (read this before the text above where they differ; the signatures above are unchanged unless named here):**

- `PaintPass.hostDrawsCaret(for: id)` is a function of the field's id, not a property: only the field the host's client is for
  loses its caret (`TextInputRuntime.clientField`). `MultilineText.paintLines` gets `focused && !pass.hostDrawsCaret(for: id)` from its
  two callers; `TextField` single-line and the `CodeView` primary caret (in `CodeViewPlan.swift`, not `CodeView.swift`) carry the check.
  The multi-selection branch skips the primary only; the other carets stay MetalUI's.
- `PrepaintPass.hostedTextExtras(content:bounds:font:system:wrapWidth:secure:plain:)` returns `nil` unless `stateTable.textInput` or
  `stateTable.joinedText` exists (two optional checks, no environment read on a desktop frame); only then does it read the
  `joinedTextMemberID` environment key. `CodeView` passes its `plan.font` and `plain: true`; `TextInputTarget(code:caretRect:hosted:)`
  takes `hosted:` too. `content` is passed untranslated by the call sites: Task 5 applies `activeOffset` when it records the metrics
  (the helper does not yet).
- `joinedMember(in:)`, the `JoinedMember` struct (`id: AnyHashable` only), `EnvironmentValues.joinedTextMemberID` and its key live in
  `JoinedText.swift` (Task 11's file); `joinedTextField(_:)` writes that key. `TextTouchState`, `TextRevealRequest` and
  `TextRevealReason` are declared in `TextTouch.swift` and `TextReveal.swift` for Tasks 7 and 10.
- `TextTargetHooks` is non-final; `HostedTextTargetHooks` subclasses it; `TextInputTarget.metrics` and `.joined` read it by a class cast.
- `TextInputSnapshot` hashes the whole text up to 4,096 UTF-16 units and, above that, a window of 256 units round the selection plus
  the length, so a code view's document is never read whole per frame. An edit far from the selection of a long document that keeps
  its length is therefore not seen by the snapshot: the client of such a document reports it through `textInputClientDidChange`
  itself (Task 6).
- A test substitutes the client factory with `TextInputRuntime.testingClientFactory` (internal, `nil` in production).
- `HeadlessPlatformWindow.Options.hostsTextInput` is **public** (a test in another module sets it; inventory row
  `text-input-host-headless`); the recorder is `textInputClients`, `textInputChanges`, `setKeyboardOverlap(_:)`.
- `UIKitWindow` holds `textInput: UIKitTextInputState` (view, tracker, the overlap callback); its init wires
  `hostView.textInputIsActive`. The empty classes are in the files their owners write (`UIKitTextInputView.swift`,
  `UIKitTextKeyRouter.swift`, `UIKitKeyboardTracker.swift`); `UIKitWindow+TextInput.swift` holds the conformance, `hostsTextInput` false.
- Classified: `StateTable.textInput` `.frameLocal`, `joinedText` `.prepaintOnly` (Task 11 may reclassify);
  `TextInputSync.swift` is named in `everyReaderOfTheFocusedElementIsNamed`. No `withState`/`readState` site was added.
- The cost numbers recorded first, in `TextInputDesktopCostTests.swift`: idle 0 requests, 1 prepaint, 0 paints, and typing 0, 1, 0, 1
  build for each kind; allocations (idle, typing) field 273/368, vertical field 439/534, editor 472/1557, code 1186/1624.

---

### Task 2: iOS probes and the real-touch harness

**Files:** new `docs/probes/ios/run-ui-probe.sh`, `docs/probes/ios/ui/` (`project.yml`, `UITests/`, one SwiftUI probe app per
file), results in each file's header as the existing probes do. No source edits.

**Interface:** `docs/probes/ios/run-ui-probe.sh <probe directory> [simulator] [TestName]` generates an Xcode project with
`xcodegen` in a temporary directory, builds, runs `xcodebuild test`, prints the app's log, and removes app, project and any
simulator it booted. Developer-only, never in CI. Learned in the lab: let the app write its log to a host path passed as a launch
environment variable; take screenshots inside the test with `XCUIScreen.main.screenshot()`; type by tapping
`app.keyboards.keys`; retry once if the simulator service drops under load.

| Arm (`IOS-`) | Question |
|---|---|
| P1 | one tap on **every** character of `hello wonderful world`, also in the spaces and past the end: where is the caret? |
| P2 | double tap, triple tap, tap on a selection, long press and drag; double tap on an **unfocused** field |
| P3 | a tap outside a field: does it keep focus? |
| P4 | single-line Return with and without `onSubmit`, and when `onSubmit` moves the focus |
| P5 | vertical field: software and hardware Return, with `onSubmit`, with `submitLabel(.done)` |
| P6 | `ignoresSafeArea` `.container`, `.keyboard`, `.all` and a `safeAreaInset` bar, keyboard up: frames |
| P7 | focus in a field behind the keyboard: field taller than the space; typing in a tall `TextEditor`; a field in a horizontal scroller |
| P8 | `scrollDismissesKeyboard`, four modes, in `ScrollView`, `List`, `TextEditor` |
| P9 | sheet, popover and alert with a field and the keyboard up: frames |
| P10 | for each trait modifier, the `UITextField`/`UITextView` values found by walking the view tree; and the defaults |
| P11 | hardware and software keys against `onKeyPress` |

- [ ] Each arm is run twice with identical output, the output recorded in its header.
- [ ] Report a table: arm, answer, the constant or rule the named task takes (T7 takes P1..P3; H9 and T10 take P4, P5, P7,
  P8; T9 takes P6, P9; T8 takes P10; T5 takes P11). Send it to the integrator as soon as the arms of one task are done, not at the end.

**Depends on:** nothing.

---

### Task 3: the UIKit text view

**Files:** `Sources/MetalUIUIKit/UIKitTextInputView.swift`, `UIKitTextPosition.swift`, `UIKitTextUndoManager.swift`,
`UIKitWindow+TextInput.swift`; tests `Examples/iOSDemo/Tests/iOSBackendTests/TextInputViewTests.swift`, `FakeTextInputClient.swift`
(a `String`-backed client in a fixed grid; `@testable import` sees `package` declarations across packages, checked).

**Consumes:** `TextInputClient`, `TextInputHosting`, `UIKitTextKeyRouter`. **Provides:** `UIKitWindow.textInputView`, with
`client` and `isAccessibilityElement = false` for stage 4.

- `UIKitTextPosition: UITextPosition` holds a `TextInputAnchor`; `UIKitTextRange` two of them. **Both override `isEqual` and
  `hash`** (spec L4).
- The view's frame is `client.visibleBounds`. It draws nothing, has `isOpaque = false` and does not clip. `point(inside:)` is
  `client.owns(point)` or within 22 points of a handle's rectangle. With `visibleBounds` nil the view keeps first responder at zero
  size and hides its selection display.
- Switching clients (L7): `textWillChange`, `selectionWillChange`, swap, `selectionDidChange`, `textDidChange`, new frame, then
  `reloadInputViews()` only if the traits differ. A `nil` client resigns on the **next** main-loop turn unless one has come.
- `UITextInteraction(for: .editable)` with `textInput = self`, for every kind but `.external`. After it is added, the selection
  display's `highlightView` is replaced with an empty one (L2), and each recognizer's `allowedTouchTypes` is limited to direct
  and pencil.
- `UITextInput` maps one to one onto the client. The tokenizer is `UITextInputStringTokenizer`. `textInputClientDidChange` calls
  `inputDelegate` for `.text` and `.selection`, and `setNeedsSelectionUpdate()` plus a new frame for `.geometry`.
- `deleteBackward()` passes through. The one-character selection before it (L5) also passes through; **Task 5 undoes it**.
- Traits map to `UITextInputTraits`. `nil` is UIKit's default. Plain: no correction, spell check, smart quotes, dashes, insert.
- `canPerformAction` and `cut`, `copy`, `paste`, `select`, `selectAll` go to the client. `undoManager` returns a manager whose
  `canUndo`, `undo()`, `canRedo`, `redo()` ask the client.
- Floating cursor (L9): move by the translation from the caret's rectangle, through `closestOffset`, then `setSelection`.
- `resignFirstResponder` with a live client calls `client.endEditing()`, except when the app leaves the foreground, when the
  client changed, or when a system picker or alert took over; then it becomes first responder again afterwards.

- [ ] Failing tests first, calling the protocol directly: `aCorrectionReplacesTheRangeAndKeepsOneDocument` (L3's sequence),
  `aCaretBackspaceArrivesAsASelectionThenADelete`, `equalAnchorsAreEqualPositions`,
  `aClientClearedAndSetInOneTickKeepsFirstResponder`, `theHighlightIsEmptyAndTheHandlesStay`,
  `anIndirectPointerIsNotTheInteractions`, `aPointTheClientDoesNotOwnFallsThrough`, `aTerminalHasNoInteraction`,
  `dismissingTheKeyboardEndsEditingAndBackgroundingDoesNot`, `theUndoManagerAsksTheClient`.
- [ ] Implement; turn `hostsTextInput` on; gate.

**Mutations:** remove `isEqual`; resign at once on `nil`; leave the recognizer types alone; drop the `highlightView` line.
**Depends on:** T1.

---

### Task 4: hardware keys and the keyboard's height

**Files:** `UIKitTextKeyRouter.swift`, `UIKitKeyboardTracker.swift`; tests `TextKeyRouterTests.swift`, `KeyboardTrackerTests.swift`.

- **Router** (spec §3.6). While `client.markedRange != nil` every press goes to `super`. Otherwise: a key with no ⌘ or ⌃ that
  types text (`UIKitKeyMapping.isPrintable`) goes to `super`; Tab, Escape, Return, Backspace, arrows and chords go to
  `host.handleKeyDown(hidUsage:characters:charactersIgnoringModifiers:modifierFlags:timestamp:)` and to `super` only if it
  returns false. ⌥-letters type text. A press that went to `super` has its end sent there too.
- A claimed arrow, Backspace, Page or Delete key repeats after 0.4 s, then every 0.05 s, with `isRepeat` true, until it or any
  other key changes. Give the timer an injectable clock. Make the function that decides a pure one over plain values, since
  `UIPress` cannot be made in a test.
- **Tracker** (L8): a hidden view pinned to `host.keyboardLayoutGuide.topAnchor`, the guide's `usesBottomSafeArea = false`,
  `followsUndockedKeyboard = false`. `overlap.height` is the window's bottom less the view's **presentation** top, 0 when the
  keyboard is hidden. `isMoving` from `keyboardWillChangeFrame` until model and presentation agree. `onChange` at the start, so
  a sleeping display link wakes. A floating or split iPad keyboard gives 0.
- [ ] Tests: the decision table, repeat timing, a key-up with no key-down, marked text; overlap from injected frames.

**Mutations:** send chords to `super`; keep repeating after key-up; read the model frame in place of the presentation.
**Depends on:** T1.

---

### Task 5: the field client

**Files:** `Sources/MetalUI/TextFieldClient.swift`, `TextInputOffsets.swift`, `TextEditing+Replace.swift`; `TextField.swift` and
`MultilineText.swift` (geometry only); tests `Tests/MetalUITestingTests/TextFieldClientTests.swift`, on a headless window with
`hostsTextInput`.

**Provides:** `final class TextFieldClient: TextInputClient` for `.field`, `.verticalField`, `.editor`, `.secure`, and for T11,
T12:
```swift
/// Where a field's text is right now, from the edited text and state, not from the last frame.
struct LiveTextLayout {
    @MainActor init?(window: Window, id: GlobalElementID, target: TextInputTarget)
    var display: String; var offsets: TextInputOffsets
    func caretRect(_ grapheme: Int) -> Bounds<Pixels>; func rects(_ range: Range<Int>) -> [TextInputSelectionRect]
    func boundary(at point: Point<Pixels>) -> Int; func line(of grapheme: Int) -> Int; var lineCount: Int
    func x(of grapheme: Int) -> Double; func boundary(inLine: Int, nearestX: Double) -> Int
}
struct TextInputOffsets { init(_ text: String); func utf16(_ grapheme: Int) -> Int; func grapheme(_ utf16: Int) -> Int; var length: Int }
extension TextEditing { static func replace(_ range: Range<Int>, with text: String, text: String, state: TextEditState, multiline: Bool) -> (String, TextEditState) }
```

- Make the bodies of `TextField.geometry(bounds:state:system:font:)` and `MultilineText.geometry` reachable as static functions of
  `TextInputMetrics` plus text and state, and use them. One geometry, no second copy. Cache the last layout per client by text,
  state and metrics: UIKit asks for rectangles many times per keystroke.
- The map of spec §3.4, each call wrapped in `isServingHost`, edits sent through `window.handleInput`. Render effects map points
  and rectangles as `Hitbox.localPoint` and `effectBoundingBox` do.
- **L5:** `setSelection(i-1..<i)` from a caret at `i` covering one grapheme is remembered with that caret. If `deleteBackward()`
  comes next, restore the caret and send the Backspace key; any other call forgets it. The selection is applied either way,
  since a real Shift-selection looks the same.
- A word-deleting or line-deleting hold (a longer range, then `deleteBackward()`) deletes that range as one edit.
- Secure: `text(in:)` returns bullets; no marked text: `setMarkedText` inserts; copy and cut not offered. `perform(.select)`
  selects the word at the caret.

- [ ] Tests: L3 letter by letter with rectangles asked between the calls; `theDeleteSelectionIsDroppedBeforeTheKey`; Backspace at 0
  reaches `onKeyPress`; a handled Return changes nothing; a rejected and a rewritten edit are reported after the frame;
  `aFrameThatShowsWhatUIKitSetReportsNothing` while composing; undo of a correction in one step; emoji and combining marks in
  both directions; rectangles equal to the painted ones for one line, wrapped lines, a scrolled field, a right-to-left line, a
  scaled parent; no plaintext from a secure field.

**Mutations:** grapheme offsets returned as UTF-16; geometry from `target.text`; do not restore the caret; report during a frame
that changed nothing.
**Depends on:** T1 (arm P11 only for expectations).

---

### Task 6: code and terminal clients

**Files:** `Sources/MetalUI/CodeTextClient.swift`; tests `CodeTextClientTests.swift`, and one in `MetalUITerminalUITests`.

- `CodeTextClient` over `CodeEditSession`: lengths and offsets by `CodeSnapshot.utf16Offset(ofUTF8:)` and `utf8Offset(ofUTF16:)`,
  text by range only, **never the whole document**. Selection is the primary one; a `setSelection` from UIKit replaces all
  carets. Edits go through `handleInput`; `replace` selects and inserts as one undo group. Rectangles from the session's plan for
  shown rows; a row outside gets a rectangle above or below the visible bounds. Plain traits.
- `ExternalTextClient` over `ExternalTextInput`: empty document, `insertText` and marked text as today, keys through
  `handleInput`, `caretRect` from `caret()`. Traits plain.
- [ ] Tests: a 5 MB buffer answers `length`, `caretRect` and `text(in:)` without a full read (count bytes read); non-ASCII offsets;
  folded rows; a correction is one undo step; a read-only view refuses edits; the terminal commits and composes.

**Mutations:** UTF-8 offsets for UTF-16; two undo groups. **Depends on:** T1.

---

### Task 7: touch in text

**Files:** `Sources/MetalUI/TextTouch.swift`, `TextTapCaret.swift`; `TouchInput.swift` (four small edits); tests
`TextTouchTests.swift`.

- `TouchInput.swift`: a session flag `onText`; `longPressArmed` is false for it on a hosted window; `touchMoved` asks
  `beginTextTouchScroll(session, at:)` before `beginTouchScroll` when the target is text with room on that axis; a new state
  `.scrollingText` in the exhaustive switches.
- `textHostOwnsPress`: true for a `.touch` press on a non-external text target of a hosted window. A lift within the slop calls
  `textTapped`: an unfocused field is focused with the caret from `TextTapCaret.boundary(in: text, at: nearest)`, whose rule is
  probe P1's; a focused one is UIKit's, so nothing. Indirect-pointer presses are untouched.
- **Text that scrolls itself:** send `.scrollWheel` events through `handleInput` with `phase`, then `momentumPhase` from
  `ScrollDeceleration`, with the opposite sign of the finger's travel and `inputSource = .touch`. The target is the text under the
  touch; a vertical field takes it only while focused, as the wheel does. At an edge it stops. A touch on a coasting text stops it.
- [ ] Tests: `aDragOnAFocusedFieldScrollsItsScroller`; a drag in an editor with room scrolls the editor and in one without room the
  page; no selection after either; a coast decays and stops at the end; tap rule cases; a tap on a `Button` beside a field; a long
  press opens no context menu on text and still does elsewhere; a window **without** a host keeps stage 1's touch selection.

**Mutations:** drop `textHostOwnsPress`; flip the sign; keep the coast after a touch-down. **Depends on:** T1; arms P1..P3.

---

### Task 8: the trait modifiers

**Files:** `Sources/MetalUI/TextInputTraitModifiers.swift`, `TextInputTraitKeys.swift`; doc comments in
`MetalUIPlatform/TextInputTraits.swift`; inventory rows; tests `TextInputTraitTests.swift`.

```swift
keyboardType(_ type: KeyboardType)                         submitLabel(_ submitLabel: SubmitLabel)
textInputAutocapitalization(_ autocapitalization: TextInputAutocapitalization?)
autocorrectionDisabled(_ disable: Bool = true)             scrollDismissesKeyboard(_ mode: ScrollDismissesKeyboardMode)
public struct ScrollDismissesKeyboardMode: Hashable, Sendable { automatic, immediately, interactively, never }
```
- Offer each on the same receivers, in the same forms, as `menuIndicator(_:)` (an environment write, class A or D). Custom keys:
  the fingerprint stays at 38. Writing one around a retained subtree rebuilds it.
- `EnvironmentValues.textInputTraits(secure:plain:)` joins them. Defaults from probe P10.
- [ ] Tests: nearest writer wins; each reaches the client's `traits`; a change while focused sends `.traits`; no cost to a tree
  without them; they compile on a desktop from a plain import.

**Mutations:** drop one key from the join. **Depends on:** T1; arm P10.

---

### Task 9: the keyboard as a safe area

**Files:** `Sources/MetalUI/KeyboardSafeArea.swift`, `SafeArea.swift`, `Frame.swift` (the root wrap), `SafeAreaLayout.swift`,
`Sheet.swift`, `AnchoredPresentation.swift`, `AlertPanel.swift`; tests `KeyboardSafeAreaTests.swift`.

- `stampKeyboardOverlap` writes a custom key only when the height is above the container's bottom inset. The root is wrapped when
  either value is set (`Frame.swift`: `if let insets = rootEnvironment.safeAreaWindowInsets`; the same for the `nil` check in
  `SafeAreaScope` and in `NativeBackgroundModifier`).
- `SafeAreaRootLayout(insets:keyboard:rightToLeft:)` and `SafeAreaTable(window:keyboardLine:containerLine:)`, new parameters
  defaulted. `SafeAreaScope.Kind.ignoring(Edge.Set)` gains the regions. Growth from the keyboard's line follows spec §3.8; where
  P6's frames disagree with the spec, the probe wins and the report says so.
- Presentations: one helper `Frame.presentationBounds` (the window less the keyboard, and less the container's insets, which
  retires 1163 whole if P9's frames agree) replaces `frame.contentSize` at the placement calls in the three files.
- [ ] Tests from the probe's frames, with `setKeyboardOverlap`: root, bar, `List` under the keyboard, each region, right to left,
  sheet, popover and alert; a change of height re-lays out each step and settles; a window without keyboard is byte-identical.

**Mutations:** add instead of take the larger; grow `.container`. **Depends on:** T1; arms P6, P9.

---

### Task 10: reveal and dismissal

**Files:** `Sources/MetalUI/TextReveal.swift`, `ScrollDismissal.swift`; tests `TextRevealTests.swift`.

- A request is set by focus moving, the caret moving, or the overlap changing while text is focused; served after the frame that
  shows the result, from the client's `visibleBounds` and the field's target. Find the innermost vertical scroller as
  `keyScrollTarget()` does, and write `ScrollState` as `dispatchScrollKey` does. Target: the field's frame inside the scroller's
  safe viewport, else the caret line (S6). While the keyboard moves, the offset follows it step by step; otherwise it glides
  with the duration P7 gives. A finger on the scroller cancels it.
- If the caret is not laid out (a row created this update), try again for at most two frames.
- `endEditingAfterSubmit` clears focus if it is still `focusBefore` (hosted windows; a single-line field only).
- `scrollDismissesKeyboard` (spec §3.9), read from the scroller's environment at the drag's start.
- [ ] Tests: a field behind the keyboard, one already visible (no write), one taller than the space, nested scrollers, the caret at
  the end of a growing field, a finger in the way, no idle wake-up after it settles; submit with and without a focus move; four
  dismissal modes; a window without a host does nothing.

**Mutations:** reveal the caret only; keep fighting the finger; clear a focus `onSubmit` moved. **Depends on:** T1; arms P4, P7, P8.

---

### Task 11: selection across fields, the core

**Files:** `Sources/MetalUI/JoinedText.swift`, `JoinedTextSource.swift`, `JoinedTextModifiers.swift`; inventory rows; tests
`JoinedTextTests.swift`, `JoinedTextCostTests.swift`. **Built and tested on macOS alone.**

```swift
public struct FieldTextPosition<ID: Hashable & Sendable>: Hashable, Sendable { public var field: ID; public var offset: Int }   // Character offset
public struct FieldTextSelection<ID: Hashable & Sendable>: Hashable, Sendable {
    public var anchor: FieldTextPosition<ID>; public var head: FieldTextPosition<ID>
}
@MainActor public protocol JoinedTextSource: AnyObject {
    associatedtype ID: Hashable & Sendable
    var fieldCount: Int { get }
    func field(at index: Int) -> ID
    func index(of field: ID) -> Int?
    func text(of field: ID) -> String
    /// Replaces from `start` to `end` (document order) and returns the caret after it. "\n" in `text` is a Return.
    func replace(from start: FieldTextPosition<ID>, to end: FieldTextPosition<ID>, with text: String) -> FieldTextPosition<ID>
}
extension ProposalElement { public func joinedTextSelection<S: JoinedTextSource>(_ selection: Binding<FieldTextSelection<S.ID>?>, source: S) -> some ProposalElement }
extension <the receivers `menuIndicator` has> { public func joinedTextField<ID: Hashable & Sendable>(_ id: ID) -> ... }   // an environment key
```
Internally `JoinedTextRegistry` is type-erased (`AnyHashable` ids) and lists the members the last frame produced, in order.

- **Focus follows the binding**, settled after each frame (H4): a caret or a selection within one shown member puts the focus there
  and sets its edit state; a spanning selection, or a member that is not shown, puts it on the container, which is an
  `ExternalTextInput` target. A member produced in the same update is found because settling runs after that frame. Focus that the
  user or the app moves to another member writes the binding.
- **Members draw** `TextEditState.joinedSelection`, written compared and only on members whose part changed.
- **Pointer** (H7): a press in a member works as before and sets the anchor. A drag that leaves it extends to the member under, or
  nearest vertically to, the pointer; near the scroller's edge it scrolls. Shift-click extends.
- **Keys** (H8): Left at 0 and Right at the end cross by one; Up on the first line and Down on the last cross and keep x, using
  `LiveTextLayout` (until Task 5 lands, the target's `TextLineModel`, which has the same answers). Shift extends. ⌘A selects the
  member, a second ⌘A all. Tab, Return and Backspace in one member are the field's and `onKeyPress`'s.
- **Spanning:** text, Return (`"\n"`), Backspace (`""`), and cut and paste call `replace` once and write the caret it returns. An
  arrow without Shift collapses to that end. ⌘C goes to the container's `copyable` handlers, else plain text joined by `\n`
  (read through `text(of:)`, at copy time only).
- **Marked text over a spanning selection:** `replace(..., with: "")`, write the caret, focus its member on the next frame and give it
  the composition; composition events in between are held, not lost.

- [ ] Tests: each rule above; Return that inserts a block and puts the caret in it, with no frame where nothing has focus; a member
  scrolled out and back; a member removed while it holds an end; a source that returns an unknown field (selection cleared, no
  trap); undo by the app.
- [ ] Cost: a keystroke and an arrow at member 25 of 50 and 2,500 of 5,000 ask for the same element requests and allocations; a drag
  over one more member rebuilds that member only; a window without joined text is unchanged. Run with
  `METALUI_VERIFY_RETAINED=1` too.

**Mutations:** settle focus before the frame; write `joinedSelection` uncompared; walk all members per key.
**Depends on:** T1.

---

### Task 12: the joined client

**Files:** `Sources/MetalUI/JoinedTextClient.swift`; tests `JoinedTextClientTests.swift`.

**Consumes:** `LiveTextLayout`, `TextInputOffsets` (T5), `JoinedTextRegistry` (T11).

- The document is the shown members in order, joined by `\n`; offsets by a prefix sum over the shown run. An anchor is
  `(member, offset in member)`. `offset(of:)` for a member not shown is 0 or `length`, by its side. `setSelection` writes an end only
  if it differs from the clamped value UIKit was given.
- `elementID` is the member's while the selection is in one, else the container's. Edits inside one member go to its field client;
  an edit that crosses goes to `replace`. Rectangles and hit tests go to the member, with the gaps between members belonging to
  the nearer one. Line movement crosses members.
- The shown run changing under a scroll sends `.text` and `.selection` once the scroll ends, not per step, and never while marked
  text is active.
- [ ] Tests: offsets across members with emoji; dragging a handle into the next member; `aClampedEndIsNotWrittenBack`; a correction in
  one member; a composition over a spanning selection; scrolling through 5,000 members costs the same per step as through 50; a
  held anchor resolves after the run changes.

**Mutations:** write the clamped end; anchors as plain offsets. **Depends on:** T5, T11.

---

### Task 13: integration on the simulator

**Files:** `Sources/MetalUIDemoContent/BlockEditorDemo.swift`; `Examples/iOSDemo/Sources/iOSDemo/main.swift` and
`Sources/MetalUIDemo/main.swift` (`METALUI_BLOCK_EDITOR_DEMO`, `METALUI_TEXT_INPUT_DEMO`); `docs/probes/ios/ui/` flows; fixes in the
owning task's file.

- The demo is Foil's shape: 200 blocks, `joinedTextSelection`, Return splits, Backspace at 0 joins, undo.
- [ ] XCUITest flows on iPhone and one iPad simulator, against MetalUI: type with a correction; tap, double tap on an unfocused and a
  focused field, drag a handle, loupe (screenshot read by eye); the edit menu's Copy, Paste, Select All; Return and Backspace in
  blocks without the keyboard dropping; select across three blocks by handle and type over it; swipe over a focused field;
  keyboard up over a bottom field and a bottom bar; a sheet with a field; rotate with the keyboard up; background and return;
  a `SecureField`; a `CodeView`; the terminal demo.
- [ ] Read `FrameTiming` while the keyboard rises over the demo. Record it.
- [ ] Run arms P1 and P6 against MetalUI and compare with SwiftUI's output.
- [ ] Each defect gets a failing test at the lowest level that shows it, then the fix.

**Depends on:** T3 to T12.

---

### Task 14: closeout

- [ ] `docs/superpowers/2026-12-17-ios-text-input-decisions.md`: the rulings from the reports, the probes behind them, "Carried".
  `docs/rules/decision-prefixes.md`: the `UT-` row's next id.
- [ ] `docs/record/520-ios-stage2-text-input.md` and the index row.
- [ ] `docs/divergences.md`: the spec's §8 as confirmed; retire 1161 and 1163 (or narrow it); the live count; free labels back in
  `docs/rules/divergence-labels.md`.
- [ ] `docs/verification/human-checks.md`, group `IOST`: Pinyin and Kana marked text, dictation, hardware repeat, Scribble, the iPad's
  floating and split keyboard, handle feel, editor scrolling, `.interactively`.
- [ ] `docs/ios.md` ("Not yet" loses the keyboard), `docs/api-overview.md`, `docs/migration.md` (only if a public requirement moved:
  none should), rules in `docs/rules/input-focus.md` and `docs/rules/text.md`.
- [ ] `CLAUDE.md` counts line and demo variables; `cp CLAUDE.md AGENTS.md`; `cmp`.
- [ ] Full run: `swift build --build-system native --build-tests && swift test --build-system native --no-parallel`;
  `scripts/ios-ci.sh`; `cd Backends/SDL && swift build`; swiftlint; `zsh docs/probes/closeout-inventory-check.sh` and
  `zsh docs/probes/closeout-undocumented.sh` print nothing.
- [ ] Every simulator made or booted is shut down or deleted.

**Depends on:** T13.
