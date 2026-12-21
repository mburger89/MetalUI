# iOS stage 4: VoiceOver. Design

**Status:** design for implementation. Parent: `2026-12-05-ios-ipados-design.md` §6 (stage 4). Plan:
`../plans/2026-12-17-ios-stage4-voiceover.md`. Base: `mobile` at `8826425a` (line numbers are from it; find by symbol name).
Rulings use `UV-`, record 523, divergence labels 1195 to 1204.

## 1. Goal and scope

A MetalUI app on iPhone and iPad works with VoiceOver, Switch Control, Voice Control, Full Keyboard Access and XCUITest. The core
already builds an `AccessibilityTree` per frame while a client is active and answers `AccessibilityRequest`
(`Sources/MetalUI/WindowAccessibility.swift:126`). The UIKit backend drops both (`Sources/MetalUIUIKit/UIKitWindow.swift:147-148`).
This stage adds the bridge, scrolling by VoiceOver, escape, notifications, and text navigation in stage 2's fields.

**In:** roles, states, actions, containers, tables; activation; notifications; scrolling; an iOS VoiceOver script.
**Out:** §10.

**Constraints.** No macOS, Linux or Windows test, golden, cost pin or `Frame` byte count changes. On iOS nothing is built or
collected while no client is running. The floor is iOS 18. SwiftUI on iOS decides traits and grouping.

## 2. What was measured

Simulator iPhone Air, iOS 27.2, Xcode 27.3, 2026-12-17. Scratch probes; plan Task 2 commits them with recorded output.
**Measured** means run here. Anything else in this document that states system behaviour comes from the SDK headers and says so.

### 2.1 Who asks, and when

A custom `UIView` logged every accessibility call with its technology and stack.

| # | Client | Public signal | What it reads on the view |
|---|---|---|---|
| V1 | none, 30 s | none | **nothing** |
| V2 | VoiceOver (it runs in the simulator) | `isVoiceOverRunning` and its notification, 3 s before the first read | `accessibilityElementCount`, `accessibilityElement(at:)`, `index(ofAccessibilityElement:)`, `accessibilityHitTest(_:event:)`; then `accessibilityElementDidBecomeFocused` |
| V3 | Switch Control | `switchControlStatusDidChangeNotification` with `isSwitchControlRunning == true` | reads not measured (a system alert covered the app) |
| V4 | Full Keyboard Access | **none on iOS 18 to 26** | `accessibilityElements`, through UIKit's `focusItems(in:)`, with `AccessibilityRequest.current` nil |
| V5 | Voice Control | **none on iOS 18 to 26** | count and `at` when UIKit broadcasts a notification, technology nil |
| V6 | XCTest | **none on iOS 18 to 26** | count and `automationElements`, technology `Automation` or nil |
| V7 | Zoom | none | nothing |

iOS 27 adds `AccessibilitySettings.isApplicationAccessibilityEnabled`, true for V2 to V6 and false for V7.

- **V8.** With accessibility off, `focusItems(in:)` and a posted `.layoutChanged` cause no read.
- **V9.** A view that answered "no elements" to the first read, published 0.1 s later and posted `.screenChanged(nil)` was picked up
  by both VoiceOver (it focused the first element 0.8 s later) and XCUITest (it found and tapped "Item 2").

### 2.2 How VoiceOver uses the elements

- **V10.** Moving to the next element walks `accessibilityElements` in order, **elements below the screen included**, and never asks
  for a scroll. Without help the cursor leaves the screen (focused at y = 1420 in a 912-point window).
- **V11.** When the element scrolls itself into view in `accessibilityElementDidBecomeFocused`, posts `.layoutChanged(nil)` and more
  elements appear at the end, the walk goes on through them without a break.
- **V12.** A three-finger swipe up calls `accessibilityScroll(.down)` on the focused element and, when that returns `false`, on the
  host view. Fingers down give `.up`, fingers left `.left`, fingers right `.right`. So `.down` and `.left` both ask for what comes
  **after**: the vertical names are the content's, the horizontal ones the fingers'.
- **V13.** A swipe up on an adjustable element calls `accessibilityIncrement()`.
- **Not reached:** `accessibilityActivate()`. Neither a synthesized double tap nor VoiceOver's own key command called it; the
  synthesized double tap arrived as ordinary touches. Task 2 tries again, and a human check covers it. The header says UIKit sends
  it on a double tap and, on `false`, simulates a touch at the activation point.
- **Not settled:** how far SwiftUI's `ScrollView` moves per three-finger swipe. The synthesized gesture also panned the scroll view.

### 2.3 SwiftUI's elements (`T` = traits, `C` = container type)

| SwiftUI | Element |
|---|---|
| `Text` | label = string, T staticText |
| header trait | T header, staticText |
| `Button`, also image and text | label, T button; disabled adds notEnabled; selected adds selected |
| `onTapGesture` on a `Text` | staticText only |
| `Toggle`, switch and button styles | label, value `1`/`0`, T button, toggleButton |
| `Slider` | label if given, value as percent of the range (`40%`); with `step: 1` the number `4`; T adjustable |
| `Stepper("Quantity 2")` | not an element: two buttons, `Quantity 2, Decrement` then `Quantity 2, Increment`, value `2` each |
| `.menu` `Picker` | label `Flavor, Choc`, T button |
| `.segmented` `Picker` | container without a label; segments T button, the chosen one selected |
| `.inline` `Picker` in a `List` | rows T button, the chosen one selected; the title a header |
| `TextField` | **no label**; value = text, or the placeholder when empty; T text entry (private bit 18) |
| `SecureField` | value bullets; bits 18 and 24 |
| `TextEditor` | bits 18 and 47, 8 rotors |
| `Image` | T image; decorative: no element |
| `Link` | T link. A link **inside** a `Text`: one staticText with one custom rotor |
| `ProgressView(value:)` | value `40%`, T updatesFrequently; the spinner: value `1`, updatesFrequently |
| `DisclosureGroup` | T button, `accessibilityExpandedStatus` |
| `Menu` | T button and private bit 40 |
| `contextMenu` | nothing added to the element |
| `ColorPicker` | label `Color`, value a colour name, T button |
| named actions | `accessibilityCustomActions`, last declared first |
| `accessibilityAction { }` | adds T button |
| adjustable action | adds T adjustable |
| `.contain` | not an element, C semanticGroup, its label kept |
| `.combine` | one element, `A, B` |
| `.isModal` with `.contain` | C semanticGroup, `accessibilityViewIsModal` |
| selectable `Text` | staticText |
| `List` | C semanticGroup; a row's content elements are exposed **separately**; selection is the selected trait on each content element; swipe actions are custom actions on each |
| outline row | T button, header, expanded status on the content |
| `ScrollView` | a container of private type 12, and a `Vertical scroll bar, n pages` adjustable |

Text-entry bits are not public constants, but `UITextField().accessibilityTraits` and `UITextView().accessibilityTraits` return them
(measured: bit 18; bit 24 when secure; bits 18 and 47 for a text view). A `UIButton` with a menu returns only button, so bit 40 has
no public source.

## 3. Shape

```
 MetalUI core                  MetalUIPlatform (package)          MetalUIUIKit
 AccessibilityTree  ───────►   TouchAccessibilityMap   ───────►   UIKitAccessibilityBridge ── UIKitAccessibilityElement
 handleAccessibilityRequest ◄─ AccessibilityRequest    ◄───────        │   UIKitAccessibilityNotifier
 handleAccessibilityScroll  ◄─ AccessibilityScrollHosting ◄────        └── UIKitHostView overrides
```

- **`TouchAccessibilityMap`** turns a tree into what iOS should see: which nodes are elements, which are containers, and each
  element's label, value, traits and requests. It is a pure value in `MetalUIPlatform` with `package` access, beside
  `AccessibilityTreeChanges`, so its tests run in `swift test` on macOS. The whole role table is tested there without a simulator.
- **The bridge** owns activation, the current tree, the map and the vended elements. **The notifier** decides what to post. **The
  elements** hold no data: they answer from the bridge's current map and geometry.
- **Scrolling** is a `package protocol` the window looks for with one cast in its initializer. This is stage 2's pattern
  (`TextInputHosting`). `Platform.swift` does not change, no public API is added, and no desktop window runs any of it.

`MetalUIPlatform.AccessibilityRequest` clashes with `Accessibility.AccessibilityRequest` on iOS 18. Backend files write the module
name, as `UIKitWindow.swift:147` does, and do not import `Accessibility`.

## 4. Activation and cost (`UV-A`)

**Decision.** The bridge sends `.activate` once, at the first of:

1. `UIAccessibility.isVoiceOverRunning` or `isSwitchControlRunning` true when the window is made, or either status notification
   arriving with the flag true.
2. **The first read** of the host view's `accessibilityElements`, `accessibilityElementCount()`, `accessibilityElement(at:)`,
   `index(ofAccessibilityElement:)`, `automationElements` or `accessibilityHitTest(_:event:)`.

It never turns off (`AB-B`). If it fires before `Window` installs its handler, it is kept and delivered on assignment, as on AppKit
(`AppKitAccessibility.swift:117`).

Signal 1 exists so the tree is ready before VoiceOver's first read. Signal 2 is the rule that covers every client: V4, V5 and V6
have no public signal below iOS 27. It costs nothing when nobody is there, because nobody reads (V1, V8).

The first read is answered with no elements. The next frame collects and publishes, and the bridge posts `.screenChanged` on that
first non-empty publish; both client families recover (V9).

- Do not gate on `AccessibilityRequest.current`: it is nil for V4, V5 and part of V6.
- `isAccessibilityElement` on the host is not a trigger. It is a plain flag UIKit may read for other reasons.
- Nothing is posted before activation.

**Cost without a client:** one weak reference on the host view, one bridge object and two notification observers per window. No
publish reaches it, because `WindowAccessibility` builds only while active (`WindowAccessibility.swift:96`).
**Cost with a client:** a publish whose structure is unchanged stores the tree and returns (`AB-K`). A structural one drops the
map; the next read builds it once, O(nodes). Elements are made only when read (`AB-X`).

**Rejected.**
- *`isApplicationAccessibilityEnabled` (iOS 27):* it adds only an earlier start for V4 to V6, which V9 shows is not needed, and
  needs the iOS 27 SDK everywhere. Reconsider if a human check finds Voice Control slow to show its labels.
- *Always on:* breaks the cost rule.
- *VoiceOver and Switch Control only:* XCUITest, Voice Control and Full Keyboard Access would see an empty window.
- *Drawing a frame inside the first read:* re-enters layout from any UIKit call site, for a case V9 shows recovers.

## 5. Mapping (`UV-B`)

### 5.1 Element or container

On iOS an element hides everything below it. So for each node:

1. **Folded away:** an `OutlineCell` and its `OutlineTriangle` (the synthesized `.cell` and `.disclosureTriangle` children of an
   outline row). Their remaining children take their place. The expanded state goes to the row's content (5.3).
2. **No children:** an element, unless it is a `.group`, `.row`, `.cell`, `.table`, `.menu`, `.popover`, `.sheet`, `.alert` or
   `.radioGroup` with no label, value, hint, action or identifier. Then it is not shown.
3. **Children:** a container. If the node also says or does something of its own, it contributes a **self element** first, with the
   same frame, then its children. That is: a role in {button, link, staticText, heading, image, checkBox, radioButton, menuItem,
   menuItemCheckBox, disclosureTriangle, ...} (every role not listed in 2), or a `.row` or `.group` with a press. A text with links
   is this case: the sentence, then each link (1198). A self element with no label takes the joined texts of its
   non-interactive descendants, so a tappable card is never nameless.
4. **`.incrementor`:** never an element. Its two button children become `<label>, Decrement` and `<label>, Increment`, in that order,
   with its value. They send `.decrement` and `.increment` for the incrementor. The increment half is the first child
   (`Stepper.swift:141`) and stage 3 keeps it so. An incrementor without button children is one adjustable element.
5. **`.cell` of a data table:** with no actionable descendant, one element whose label joins its texts; otherwise a container.

Order is the tree's. Containers report `.semanticGroup`, data tables `.dataTable`, rows and cells `.none`.

### 5.2 Roles

Label and value are the node's unless the row says otherwise. Every disabled element adds notEnabled, every selected one selected.

| Role | Traits | Label, value |
|---|---|---|
| staticText | staticText | a nil label takes the value, and the value is then nil |
| heading | header, staticText | as staticText |
| button | button | |
| link | link | as staticText |
| image | image | |
| checkBox | button, toggleButton | value `1`/`0` |
| radioButton | button; selected when value is `1` | no value |
| radioGroup | container, its label kept (1200) | |
| slider | adjustable | value as published (1196) |
| incrementor | 5.1 item 4 | |
| textField, secureTextField, textArea | text entry, plus secure or the text view's | label kept (1195); secure value one bullet per character (the AppKit rule); pressing sends `.focus` |
| menuButton | button (1197) | |
| popUpButton | button (1197) | `label, value`, no value |
| colorWell | button | value `rgb r g b a` becomes `UIColor.accessibilityName` |
| disclosureTriangle | button, expanded from value `1`/`0` | no value |
| progressIndicator | updatesFrequently | a fraction becomes a percent in the user's locale |
| busyIndicator | updatesFrequently | value `1` |
| splitter | adjustable | |
| menu, alert, sheet | container, modal | an alert with a title or message adds a self staticText first |
| popover | container, not modal | |
| menuItem | button | a submenu's items follow it |
| menuItemCheckBox | button; selected when on | no value |
| table | container | |
| table with `columnCount` | data table | 5.4 |
| row | container, 5.3 | |
| cell | 5.1 item 5 | |
| columnHeader | button, header; without an action header only | value `Ascending` or `Descending` |
| group | container; as a leaf, no traits | |

A node with `.increment` or `.decrement` is adjustable whatever its role. A press on a role without button (a `.group` with an
action) adds button, as SwiftUI does.

**Other fields:** hint, identifier as they are. `accessibilityRespondsToUserInteraction` is true when the element has any request and
is enabled; Voice Control, Switch Control and Full Keyboard Access use it to choose targets. `rowCount`, `rowIndex`, `outlineLevel`,
`orientation` and `numericRange` outside data tables have no iOS counterpart and are dropped. `textSelection` is dropped, as
SwiftUI's selectable text shows nothing.

### 5.3 What a row gives its content

SwiftUI exposes a row's content elements, each carrying the row's selection, actions and expanded state. Every element inside a
`.row` outside a data table, up to a nested row, takes:

- **selected** when the row is selected; **notEnabled** when the row is disabled;
- **expanded** on the first element only;
- **custom actions:** its own first, then the row's;
- **the press,** when it has none of its own: the row's press, else `.select(row)` when selectable, else the row's expand or
  collapse. A row that can both select and expand also gets a custom action `Expand` or `Collapse`. An element that gets its press
  this way adds button only for expand and collapse, as measured.

A row with no children is the element itself.

### 5.4 Requests

| iOS call | Sent, first that applies |
|---|---|
| `accessibilityActivate()` | `.press`; `.focus` for a text role or a focusable node; the row's (5.3); else `false`, so UIKit simulates a touch |
| increment, decrement | `.increment`, `.decrement` |
| custom action *i* | `.customAction(id, i)` |
| custom action `Show Menu` | `.showMenu`, when the node offers it and has another press (1200). With no press, activating opens the menu |
| `accessibilityScroll(_:)` | §7 |
| `accessibilityPerformEscape()` | §7.3 |
| focus arrived | reveal, §7 |

A disabled element answers `false` and sends nothing. `.setValue` and `.selectRows` have no iOS caller.

**Data tables.** The table's element implements `UIAccessibilityContainerDataTable`: counts from `rowCount` and `columnCount`; a cell
or header lookup answers only for realised rows, nil otherwise. Cells and headers implement the cell protocol. A selectable row's
cells take the row's press. **Read from the header, not probed:** SwiftUI's `Table` collapses to one column on iPhone.

**Hosted native views.** `AccessibilityTree.nativeViews` is always empty on iOS, because the UIKit backend hosts none. Such a node is
its own group element. When hosting reaches iOS, the bridge vends the view in its place, as AppKit does (`NV-I`).

## 6. Identity, frames and hit testing (`UV-C`)

- **One object per key while the node is in the tree.** A key is the node id and whether it is the node or its self element (5.1
  item 3). VoiceOver's cursor is an object reference, so this is what keeps it still across frames.
- **Lazy and live.** An object is made when first returned, stores no label or frame, and reads the current map and geometry.
- **Removal detaches:** the object leaves the bridge's table, `isAccessibilityElement` turns false, its frame is zero, requests
  answer `false`. An id that returns gets a new object (`AB-D`). A node whose shape changes from element to container keeps its
  object.
- **Parents:** `accessibilityContainer` is the parent's object, or the host view for a root.
- **Modal:** when the last root is a `.menu` or `.alert`, the host exposes only that root, since both are appended after the window's
  own content (`MenuSession.swift:697`, `AlertPanel.swift:283`). A sheet and `.isModal` are already isolated by the builder.
- **Frames** are converted at the time of the call with `UIAccessibility.convertToScreenCoordinates`. They are unclipped
  (`geometry.frame`), so VoiceOver knows where an off-screen row is. The activation point is the centre of `visibleFrame` when that
  is not empty, so a simulated touch lands on what shows.
- **Hit test:** the greatest `(layer, order)` whose `visibleFrame` contains the point (`AB-W`), then up to the nearest element.
  Nothing hit returns nil and touch exploration is silent there.

## 7. Scrolling and escape (`UV-D`)

VoiceOver does not scroll a custom view (V10). The core gains one entry beside `handleAccessibilityRequest`:

- **Reveal.** When an element gets VoiceOver's focus, the innermost scroller around it moves the least distance that shows the whole
  element; then the next scroller out does the same for what is left. An element longer than the viewport shows its start. The
  visible range excludes the window's safe area. It is instant, so the cursor's frame is right at once.
- **Page.** A three-finger swipe moves the innermost scroller that can go that way by `ScrollChrome.pageStep` (viewport less 20,
  `ScrollKeys.swift:28`), clamped. The bridge turns UIKit's direction into the side of the content wanted (V12): `.down` is below,
  `.up` above, `.left` right, `.right` left; `.next` is below, else right; `.previous` above, else left. The core answers where the scroller now is, and
  the bridge posts `.pageScrolled` with `Page 2 of 5`. At the end it answers nil and the bridge returns `false`, so VoiceOver tries the parent
  and then plays its edge sound. Task 2 measures SwiftUI's distance; only the constant would change.

**How it finds the scroller.** From the node's `GlobalElementID` up its parents, then up its published parents (a `List` row's
content does not hang under the row's id, `OG-F`), taking hitboxes with a scroll axis, some content and **the node's own layer**. The
layer test keeps a popover inside a scroller from moving the page under it. Both `lastHitboxes` and the published geometry are from
the last frame, as for every other request.

**The write** is the one a page key makes (`ScrollKeys.swift:49-67`): `yieldTouchScroll`, `ScrollState.offset` clamped to the content,
no glide, the indicator stamp, the scroll phase of a notch. So `scrollPosition(id:)`, `onScrollPhaseChange` and lazy rows follow
without extra work. `CodeView`, `TextEditor`, the terminal and `Table` bodies that own their offsets are not `ScrollView`s; a
`Table`'s two axes are ordinary scroll hitboxes. The others are left out (§10).

Lazy rows: the tree holds rows two beyond the viewport (`LazyCore.swift:16`). Reveal brings one in, the next frame realises more, and
V11 shows the walk continuing.

**7.3 Escape.** A two-finger scrub sends the Escape key through `onInput`, down then up. Menus, popovers, sheets and alerts already
close on it (`Popover.swift:495`, `MenuSession.swift:626`, `AlertPanel.swift:225`). The answer is whether the key was handled.

**Rejected:** new public `AccessibilityRequest` cases (a source break for other platforms, and the answer needs a position, not a
`Bool`); real `UIScrollView`s behind the canvas (a second scroll state); a scroller node in the tree (moves desktop trees and pins);
scrolling with an animation (the cursor frame lags).

## 8. Notifications (`UV-E`)

After each publish while active, at most one of:

| Condition | Post |
|---|---|
| the first non-empty tree; or the modal root appeared, changed or went (a menu, alert or sheet root, or the only root changed) | `.screenChanged`, nil |
| a pending page scroll | `.pageScrolled`, the status string |
| keyboard focus moved to a text element, and not because VoiceOver asked | `.layoutChanged`, that element |
| the structure changed and a client has read since the last post, or a reveal moved something | `.layoutChanged`, nil |

**The last row is rate limited:** at once if none was posted in the last 0.5 s, otherwise once at the end of that interval. A streaming transcript
changes structure on every frame, and a post per frame would interrupt speech. The trailing post makes sure the last change is
told. The others are posted at once and replace a waiting one.

Label and value changes post nothing: elements are live, and SwiftUI's frequent changes rely on updatesFrequently. No announcement
is made up. 0.5 s is a choice, not a measurement; a human check listens to a stream.

## 9. Text (`UV-F`, after stage 2)

Stage 2's spec §4 provides `TextInputClient.elementID`, `UIKitWindow.textInputView` and `Window.textInputClient(for:)`.

- **The focused field** is vended as stage 2's `UIKitTextInputView` itself, with label, hint, value, traits and frame from the map.
  VoiceOver then uses its `UITextInput` for the cursor, selection, typing echo and the character, word and line rotors. The
  alternative, `accessibilityTextInputResponder` on our element, is iOS 18.1 and up, and leaves the first responder and the element as
  two objects; it is the fallback if the view confuses VoiceOver.
- The object for that node changes on focus and back on blur, so the notifier posts `.layoutChanged` with the new one.
- **An unfocused `textArea`** answers `UIAccessibilityReadingContent` from `textInputClient(for:)`, so VoiceOver reads by line.
- A joined selection keeps each block its own element.

Until then a text field is an ordinary element: it reads its value, and activating it focuses it.

## 10. Left out

A link rotor for a text's links; custom rotors; `accessibilityUserInputLabels`; magic tap; drag and drop by VoiceOver;
localising the few words the bridge says; a VoiceOver page or line in `CodeView`, `TextEditor` and the terminal before stage 2;
list position ("3 of 40"), which SwiftUI does not give either; the scroll bar element; audio graphs; braille-specific output; hosted
native views.

## 11. Divergences

| Label | Difference from SwiftUI on iOS |
|---|---|
| 1195 | a text field keeps its title as its label when it has text; SwiftUI's is then nameless |
| 1196 | a slider says its number; SwiftUI says a percent of the range, unless the step is whole |
| 1197 | a menu or menu picker is a plain button; the pop-up trait is private |
| 1198 | a link inside a text is an element after the text; SwiftUI has a rotor |
| 1199 | `Increment`, `Decrement`, `Expand`, `Collapse`, `Show Menu`, `Ascending`, `Descending` and `Page n of m` are English in every language |
| 1200 | a segmented or radio picker's group keeps its title; a context menu is the custom action `Show Menu` |
| 1201 | scrolling by VoiceOver is instant |
| 1202 | a scroller has no scroll bar element |

1203 and 1204 are spare.

## 12. Risks

1. **`accessibilityActivate()` was never seen called** (§2.2). If VoiceOver relied on the simulated touch instead, buttons still work
   through touch routing, at the activation point. A human check on a device is owed before release.
2. **Switch Control's reads were not measured.** Its signal was. It reads the same container protocol by its header.
3. **The rate limit** is a guess (§8).
4. **The host now answers container calls,** so UIKit's own focus engine sees elements under Full Keyboard Access, and Tab belongs to
   both. Task 6 checks Tab still moves MetalUI's focus with no assistive client.
5. **Stage 3 changes the trees of controls** on touch (a list header, native menus). The map works from roles, not control types;
   Task 6 reruns the demo after the merge.
6. **Simulator names.** iOS 27.2 and 27.3 both have an "iPhone Air". Scripts must be given a UDID.
