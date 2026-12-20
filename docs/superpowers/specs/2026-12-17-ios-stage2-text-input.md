# iOS stage 2: text input

Date: 2026-12-17. Branch `ios/text-input`, cut from `mobile` at `8209bd4e`. Parent design:
`2026-12-05-ios-ipados-design.md` §6 (stage 2), approved by the user. Plan:
`../plans/2026-12-17-ios-stage2-text-input.md`. Rulings go to `../2026-12-17-ios-text-input-decisions.md` (`UT-`), the
record is 519, divergences take labels 1165 to 1174.

File and line citations are to `8209bd4e` unless they say `mobile`. `mobile` is now at `8826425a` (master merged in); the
plan's first step merges it, so **find a cited symbol by name, not by line**.

## 1. What the user decided

- MetalUI's own fields become `UITextInput` through **one shared adapter** over MetalUI's text state, with
  `UITextInteraction` for the handles, the loupe and the edit menu. No `UITextView` overlay, no second text engine.
- In scope: the on-screen keyboard; autocorrect, dictation and marked text; keyboard type, return key, autocapitalization
  and autocorrection from SwiftUI modifiers; keyboard avoidance through stage 1's safe-area plumbing; hardware-keyboard text
  through the same path; Foil's one-field-per-block editor, selection across fields included.
- The desktop does not change: no cost pin, `Frame` byte count or golden moves. An app that does not use this pays nothing.
  The iOS floor stays 18.

## 2. What was measured first

Two throwaway apps driven by XCUITest (real touches and the real software keyboard) on the "iPhone 17" simulator, iOS 27.2.
They are not in the repository; the plan's Task 2 writes the committed versions.

**The approach (arm L): a transparent `UIView` that adopts `UITextInput`, over a `CAMetalLayer` host that draws the text.**

| # | Observed |
|---|---|
| L1 | `UITextInteraction(for: .editable)` gives the system caret, both selection handles, double-tap word selection, the edit menu and the loupe. **The loupe magnifies the Metal text** under the finger. |
| L2 | The interaction installs a `UITextSelectionDisplayInteraction`. Its `highlightView` can be replaced by an empty view: the highlight is gone, the handles and caret stay. |
| L3 | Typing `teh ` arrives as `insertText("t")`, `("e")`, `("h")`, `replace(<the word>, "the")`, `insertText(" ")`. The candidate bar, the correction highlight and the tap-to-revert menu all work. |
| L4 | **Positions and ranges must implement `isEqual` and `hash`.** Without them UIKit underlined all the text that followed a correction; with them it did not. |
| L5 | **Backspace with a caret is two calls**: `selectedTextRange = (i-1)..<i`, then `deleteBackward()`. At offset 0 there is no selection call and `deleteBackward()` still arrives, **also when `hasText` is `false`**. |
| L6 | Raw touches that the view does not override bubble to the host through the responder chain. A tap reaches the host as `began` then `cancelled`; a long press `began`, then `cancelled` at 0.5 s; **a swipe reaches it whole**, with no selection change. |
| L7 | One first responder can change its document (other text, other frame) inside `textWillChange`/`selectionWillChange` and `DidChange`. It stays first responder, the keyboard stays up and re-reads the capitalization. |
| L8 | A 1-point view pinned to `keyboardLayoutGuide.topAnchor` has an animating presentation layer: 840 to 546 over the keyboard's 0.38 s. |
| L9 | Holding the space bar calls `beginFloatingCursor(at:)`, `updateFloatingCursor(at:)`, `endFloatingCursor()`. |
| L10 | The recognizers' `allowedTouchTypes` are all four types (the loupe's are finger and pencil). UIKit documents the property as settable; not tried. |

**SwiftUI on iOS (arm S).**

| # | Observed |
|---|---|
| S1 | A tap inside a word puts the caret at the word's **end** (a tap near the start of `wonderful` gives 15, one in `hello` gives 5), on an unfocused field too. Where a tap gives the word's start is not known yet. |
| S2 | Return in a single-line `TextField` runs `onSubmit`, then focus becomes `nil` and the keyboard goes. |
| S3 | Return in `TextField(axis: .vertical)` **inserts a line break**; `onSubmit` does not run. |
| S4 | `onKeyPress(.return)` and `onKeyPress(.delete)` are **not called** for the software keyboard. |
| S5 | With the keyboard up the bottom safe-area inset is the keyboard's (328 of 874; container 34). A `safeAreaInset(edge: .bottom)` bar sits on the keyboard. |
| S6 | Focusing a row behind the keyboard scrolls the `ScrollView` until the **whole field** is just above the safe area (row bottom 505, bar top 506), in step with the keyboard. A row already visible does not move. |
| S7 | A downward drag in a `ScrollView` of fields leaves the keyboard up (`scrollDismissesKeyboard` default). |

Not measured, and so a probe (Task 2) or a human check: marked text from a real Chinese or Japanese keyboard (writing the
simulator's `AppleKeyboards` default did not install one), dictation (the simulator has none), hardware key repeat, Scribble, the iPad's floating and split keyboards.

## 3. The design

```
 MetalUI core (portable)                        | package seam            | MetalUIUIKit
 TextField  TextEditor  SecureField ─┐          |                         |
 CodeView ───────────────────────────┤ clients  | TextInputClient ──────► | UIKitTextInputView : UITextInput
 terminal (ExternalTextInput) ───────┤          | (UTF-16 document)       |   + UITextInteraction
 joined fields (a block editor) ─────┘          | TextInputHosting ◄────► | UIKitWindow, UIKitKeyboardTracker
```

### 3.1 The seam (`UT-A`)

Two `package` protocols in one new file, `Sources/MetalUIPlatform/TextInputHosting.swift`, beside `PlatformWindow` and not in
it: the precedent is `NativeViewHosting` (`mobile`, record 488). `Window` asks `platformWindow as? any TextInputHosting` once.
AppKit and SDL do not conform, and the public protocol does not change, so no backend and no migration note moves.

- **`TextInputClient`** is the focused text as one document in **UTF-16 offsets**: length, text of a range, selection, marked
  range, the edits UIKit makes, caret and selection rectangles and hit testing in window points, vertical movement, the
  commands of the edit menu, and the keyboard traits.
- **The document is the text as displayed.** While an input method composes, MetalUI keeps the marked text outside the field's
  value (`TextEditState.composition`, `Sources/MetalUI/TextEditing.swift:12`). UIKit expects it inside the document, so the
  client inserts it where it is drawn and maps offsets back.
- **`TextInputHosting`** is the window: take a client, hear that it changed, report the keyboard's height.

Geometry is computed **when UIKit asks, from the text as edited**, not read from the last frame. UIKit asks for a caret
rectangle inside the same call that typed the letter, before MetalUI has drawn. The client therefore reads the font, text
system and content rectangle the last prepaint recorded on the field's target, and lays the current text out through the text
system's own caches.

Rejected:
- *Draw a frame inside each UIKit call.* It would need no second geometry path, but autocorrect makes three calls in one turn
  and each would take a drawable.
- *Public `PlatformWindow` requirements.* Every backend and third-party conformer would carry them for nothing.

### 3.2 One view, always the first responder of the focused text (`UT-B`)

`UIKitTextInputView` is a subview of the host view. It covers the focused text's visible rectangle, draws nothing of the text,
and stays first responder while any text is focused. When focus moves to another field it changes its document (L7), so a
block editor's Return does not drop the keyboard. If focus goes to `nil` and comes back within one display tick, the view does
not resign.

Rejected:
- *The host view adopts `UITextInput`.* The interaction's recognizers would cover the whole window and take the touches of
  every control; excluding points one by one in the delegate is a second hit test.
- *One input view per field.* Every move would change the first responder. Lazy rows would lose theirs when they scroll out.
- *`UITextView` overlay.* Ruled out by the user: a second text engine.

### 3.3 Who draws what (`UT-C`)

MetalUI draws the text, the selection fill (under the glyphs, as now) and the marked-text underline. UIKit draws the caret, the
handles, the loupe, the edit menu and the correction highlight. MetalUI stops painting its own caret in the field the host has
taken. The caret and handles take the field's tint.

Rejected: UIKit's highlight. It lies **over** the Metal text and tints the glyphs (L2 shows it can go).

### 3.4 Edits: one path (`UT-D`)

Everything UIKit does becomes what a desktop key or input method does, through `Window.handleInput`, so bindings, undo,
`onKeyPress`, paste destinations and key bindings behave the same.

| UIKit | MetalUI |
|---|---|
| `insertText(s)`, `s` not a line break | `.textInput(s)` |
| `insertText("\n")` | a Return `keyDown`, then `keyUp` |
| `deleteBackward()` | a Backspace `keyDown`, then `keyUp`; the one-character selection of L5 is dropped first |
| `setMarkedText`, `unmarkText` | `.textComposition`; `.textInput` of the marked text (AppKit's rule, `AppKitPlatform.swift`) |
| `replace(range, text)` | a new recorded edit, one undo step |
| `selectedTextRange =` | a new selection write, published to a bound selection |
| Cut, Copy, Paste, Select All | the ⌘X, ⌘C, ⌘V, ⌘A key path |
| undo, redo (three fingers, shake) | the ⌘Z, ⇧⌘Z key path, through a bridging `UndoManager` |

- **The software keyboard's Return and Backspace reach `onKeyPress`.** SwiftUI's do not (S4). Foil's editor splits and joins
  blocks there, and a second mechanism for the same keys would be worse. Divergence 1165.
- **Return on a window that hosts text input**: a single-line field submits, then ends editing unless the submit moved the
  focus (S2). A vertical field inserts a line break (S3). Whether a
  hardware keyboard's Return differs is probe arm `IOS-P5`; until it says so, it does not.
- **An app that rejects or rewrites what was typed** (a controlled field) is seen at the next frame: the client compares the
  text, selection and marked range with what UIKit last saw and reports a change.

### 3.5 Touch (`UT-E`)

- **A finger never presses or drags text in the core.** On a hosted window a touch press on a text target neither focuses nor
  moves the caret. A tap that ends within the slop focuses it and places the caret by S1's rule. On the focused text UIKit's
  recognizers place the caret and select, and the core sees the touch cancelled (L6).
- **A drag that starts on text scrolls.** The enclosing scroller takes it already (`beginTouchScroll`). **Text that scrolls
  itself does not scroll by touch today**: `TextEditor`, a vertical `TextField` and `CodeView` register no scroll region, so
  `beginTouchScroll` finds nothing and the drag selects. They get a touch scroll that feeds the existing wheel path phased
  scroll events, with stage 1's deceleration. No rubber band: divergence 1167.
- **A long press in text is text's.** It does not open a `.contextMenu`.
- **A trackpad or mouse stays MetalUI's**: the interaction's recognizers are limited to finger and pencil (L10), so an
  indirect pointer selects as on the Mac.
- The view answers hit tests only where the field is the topmost thing under the finger, plus 22 points around a handle. A
  popover over a field gets its own touches, and the caret is hidden beneath it.

### 3.6 Hardware keyboard (`UT-F`)

While the text view is first responder a key that types text goes to UIKit, which returns it as `insertText`: that brings dead
keys, input methods and repeat. Every other key, and every chord, goes to `handleKeyDown` as in stage 1 and to UIKit only if
nothing claims it. While text is marked, UIKit gets every key first. The `.textInput` the host sends for an unclaimed letter
(`UIKitHostView.handleKeyDown`) stays only for windows with no text focused. UIKit does not repeat a key the app has claimed,
so arrows and Backspace repeat on MetalUI's own timer (0.4 s, then every 0.05 s: approximated, human check; 1168).

### 3.7 Keyboard traits (`UT-G`)

SwiftUI's modifiers under SwiftUI's names: `keyboardType(_:)`, `submitLabel(_:)`, `textInputAutocapitalization(_:)`,
`autocorrectionDisabled(_:)`, `scrollDismissesKeyboard(_:)`. They compile on every platform and do nothing where no keyboard is
shown. `KeyboardType` is MetalUI's own enum with `UIKeyboardType`'s case names, because the core does not import UIKit.
Each is a custom environment key, so the retained fingerprint keeps its 38 fields. Defaults follow the probe of SwiftUI's own
`UITextField`. `SecureField` is always secure entry and `CodeView` always plain (no correction, no smart punctuation).

### 3.8 The keyboard as a safe area (`UT-H`)

- The platform reports the keyboard's overlap with the window from the bottom, sampled each tick while it moves (L8). The
  root layout takes `max(container, keyboard)` as its bottom inset, so every stage-1 rule holds unchanged: bars sit on the
  keyboard, scrollers still draw under it.
- `ignoresSafeArea(.container)` does not grow under the keyboard while it is up; `.keyboard` grows to the container's line;
  `.all` grows to the window's edge. Retires divergence 1161. Frames from probe arms.
- **Presentations** (sheet, popover, alert, suggestion overlay) are placed in the window less the keyboard. Retires the
  keyboard half of divergence 1163.
- MetalUI re-lays the window out on each step of the animation. SwiftUI lays out once and animates the render (its geometry
  readers jump, S5). The picture is the same; `onGeometryChange` hears more values: divergence 1166.

Rejected: animate from the notification's duration and curve. The curve (7) is private, and an interactive dismissal has none.

### 3.9 Reveal and dismissal (`UT-I`)

After focus moves, after the caret moves, and while the keyboard rises, the innermost vertical scroller around the focused text
scrolls just enough to show the **field** if it fits, else the **caret line** (S6). It never fights a finger: a drag stops it
until the next edit or focus change. Off a hosted window nothing runs.

`scrollDismissesKeyboard`: `.immediately` ends editing when a drag begins, `.interactively` when the finger crosses the
keyboard's top edge (UIKit's real tracking exists only for `UIScrollView.keyboardDismissMode`: divergence 1169), `.never` and
`.automatic` do nothing in a scroller of fields (S7; the other containers from the probe). The iPad's hide key ends editing.

### 3.10 Selection across fields (`UT-J`, `UT-K`)

Foil's block editor is designed and not built: its `main` has a `TextEditor` stand-in. Its spec wants one page selection (an
anchor and a head, each a block and an offset), fields that draw a selection without focus, and a container that receives
typing and marked text while the selection spans blocks. MetalUI gets that as one opt-in, MetalUI-only API (class M), on every
platform:

```swift
ProposalScrollView { LazyVStack { ForEach(doc.blocks) { block in
    TextField("", text: doc.text(block.id), axis: .vertical).joinedTextField(block.id)
} } }
.joinedTextSelection($doc.selection, source: doc)
```

- The app supplies a `JoinedTextSource`: how many fields, which comes where, the text of one, and `replace(range, with:)`, which
  returns the caret after it. **The app owns the text, the undo history and what joining two blocks means.**
- The selection binding is the truth. In one field it is that field's selection and the field has the focus. Across fields each
  shown member draws its part and the container has the focus: typing, Backspace, Return and paste call `replace`; copy is the
  app's copy handler, or plain text joined by line breaks.
- **Writing the binding moves the focus**, also to a field that the same update created. This is what Foil's spike could not do
  (`docs/spikes/2026-11-28-block-stack-findings.md`, item 4).
- **The container also holds the focus while the caret's field is scrolled out of a lazy stack**, so the keyboard stays and
  typing is not lost (Foil's spike measured both lost). The field takes it back when it returns.
- A drag that leaves a field goes on into its neighbours. Arrow keys at a field's edge cross into the next, keeping the x
  position; with Shift they extend.
- **Marked text over a spanning selection** first removes the range through `replace(range, with: "")`, then composes in the
  field the returned caret is in.
- For UIKit the members are **one document, joined by `\n`**, so the handles and the loupe work across blocks. The document
  holds the **shown** members only. A selection end outside them is clamped for UIKit and kept in the binding unless the user
  moves that end. A keystroke in a 5,000-block page costs what it costs in a 50-block page.

Rejected:
- *A whole-page document for UIKit.* Every length and offset query would walk 5,000 blocks, or need a UTF-16 tree the app
  keeps.
- *One big text view with embedded views.* Foil's user chose the stack of fields.

### 3.11 Other text

- **`CodeView`**: the same client over `CodeEditSession` (UTF-8 to UTF-16 by the rope's own counts,
  `CodeSnapshot.utf16Offset(ofUTF8:)`). UIKit sees the primary selection; the other carets stay MetalUI's and are drawn by it.
- **Terminal** (`ExternalTextInput`): the keyboard and marked text only. No document, no interaction, no autocorrect.
- **`Text` with `.textSelection(.enabled)`**: still no touch selection. Carried.

## 4. What stage 4 (VoiceOver) needs from this

Text navigation in a field (by character, word, line; the edit and selection rotor) comes from an element that **is** a
`UITextInput`. This stage provides, and stage 4 relies on:

1. `TextInputClient.elementID: AccessibilityNodeID`: the tree node the client is for. It equals the node's id in
   `AccessibilityTree`.
2. `UIKitWindow.textInputView: UIKitTextInputView?` and its `client`. For the focused field's node, stage 4 publishes **this
   view** as the accessibility element, with the label, value, hint and traits of the node, in place of a
   `UIAccessibilityElement`. The view is created with `isAccessibilityElement = false`; stage 4 turns it on.
3. `Window.textInputClient(for: AccessibilityNodeID) -> (any TextInputClient)?`: a client for a field that is not focused, to
   read its text, lines and rectangles. Its edits focus the field first.
4. `TextInputClient.lineRange(containing:)`, `text(in:)` and `boundingRect(for:)`, which are what `UIAccessibilityReadingContent`
   asks for.
5. `textInputClientDidChange(_:)`, from which stage 4 posts `.layoutChanged` or value announcements.

A joined client reports the container's node id while the selection spans fields and the member's otherwise. Stage 4 keeps each
block its own element. Stage 4 adds no text geometry of its own.

## 5. Desktop cost

- `StateTable` gains two optional class references, `nil` unless a host or a joined selection exists, and `TextEditState` one
  optional range. `Frame`, `Handlers`, `Hitbox`, `TextInputTarget` and the environment fingerprint gain nothing; what a hosted
  field adds to its target is in a subclass of the existing hooks box, which a desktop field never makes.
- A field's prepaint and paint each make one optional check. An input event makes at most two.
- Every existing number stays. New tests pin an idle frame and a typed letter in a field on a window without a host, equal to
  the numbers before the change.

## 6. Risks

1. **`UITextInteraction` is undocumented in its details** (call order, L5's two-step delete). The adapter's behaviour is pinned
   by replaying the recorded call sequences, and a UI test re-runs them on the real system. A new iOS can change them.
2. **The joined document is the part with no model to copy.** UIKit may hold a position across a scroll that changes which
   members are shown. Positions carry the member and its offset, so an old one resolves or is clamped, never points elsewhere.
3. **Marked text and controlled fields.** UIKit aborts a composition if the document changes under it. The client reports no
   text change for a frame that only shows what UIKit itself set. Needs the real-keyboard check.
4. **Three lanes edit nearby files.** Every hook is one line, landed in Task 1; the bodies are in new files.
5. **The keyboard's animation re-lays out the window for about 25 frames.** Acceptable for Foil's page (a lazy stack); Task 13
   reads `FrameTiming` on the simulator and records it.

## 7. Authority for each behaviour

| Behaviour | Authority |
|---|---|
| Caret at a tap, double and triple tap, press outside a field | probe `IOS-P1`..`P3` |
| Return, Backspace, `onKeyPress`, submit and focus | `IOS-P4`, `P5`, `P11` |
| Avoidance, reveal, `ignoresSafeArea(.keyboard)`, dismissal, presentations | `IOS-P6`..`P9` |
| Trait defaults and what each modifier sets | `IOS-P10` |
| UIKit's call order | lab arms L1..L10, kept as a UI test |
| Marked text (Pinyin, Kana), dictation, hardware repeat, Scribble, iPad floating and split keyboard, feel of handles | human checks, group `IOST` |
| Text scrolled by touch inside an editor; interactive dismissal | approximations, human checks |
| Selection across fields | MetalUI's own (class M); Foil's spec is the requirement |

## 8. Divergences expected

1165 software Return and Backspace reach `onKeyPress`. 1166 `onGeometryChange` hears the keyboard's steps. 1167 an editor
scrolled by touch does not bounce. 1168 the repeat rate of claimed keys. 1169 `.interactively` is a threshold. 1170 no
inline predictions, Writing Tools, `textContentType` or Scribble into an unfocused field. 1171 no last-letter reveal in
`SecureField`. Retired: 1161, and 1163 for the keyboard. 1172 to 1174 stay free for what the probes find.

## 9. Left out

- **Styled text in an editable field**, Foil's first MetalUI item. It is a desktop feature of its own size. `TextInputClient`
  does not block it.
- **A public caret rectangle on `TextField`** (Foil's slash menu). Its own item; the geometry written here is what it would
  expose.
- Touch selection in selectable `Text`; `textContentType` and AutoFill; inline predictions; Writing Tools; the find bar;
  dragging selected text; right-to-left handle order beyond what the rectangles carry; multiple scenes.
- iOS looks of the fields themselves (font size, insets, clear button): stage 3.
