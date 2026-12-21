# VoiceOver validation script, iOS and iPadOS (iOS stage 4)

**Status: NOT RUN.** Written by an agent; an agent cannot run VoiceOver on a device, hear it or sign it off. Every **Heard**
cell is empty on purpose. The macOS script (`voiceover-script.md`) is separate: its machine-checked markers are parsed by a test, and this
file has none and is parsed by nothing. What is quoted here is what the touch map is built to say (`docs/superpowers/2026-12-17-ios-voiceover-decisions.md`,
`UV-B`); it is an **expectation, not a measurement**, in VoiceOver's order: label, value, traits, hint.

Where SwiftUI differs on purpose the step says so and names the divergence row (`docs/divergences.md` 1195 to 1202).

## Before you start

- A device, or the simulator with real VoiceOver (`docs/ios.md`, "VoiceOver and XCUITest"). Settings, Accessibility, VoiceOver on.
  Triple-click the side button as a shortcut. Use a **physical iPhone and an iPad** for the double-tap and Switch Control steps; the
  simulator cannot show a double tap reaching `accessibilityActivate()` (`IOS-A4`).
- Build `Examples/iOSDemo` (`Examples/iOSDemo/build-app.sh simulator`, or a signed build for a device). The default demo is the first
  screen; the walk demo is `METALUI_DEMO=a11y` (`SIMCTL_CHILD_METALUI_DEMO=a11y xcrun simctl launch booted com.example.iOSDemo`);
  others by name: `controls`, `menus`, `markdown`, `table`, `outline`, `lazy`, `text`.
- `METALUI_TRACE_ACCESSIBILITY=1` prints an `AX` line for each focus, post and scroll: keep it on while you walk and note any step
  where what you heard and the log disagree.
- Gestures: **swipe right / left** one finger = next / previous element; **double tap** = activate; **swipe up / down** on an adjustable
  element = increment / decrement; **three fingers swipe up / down / left / right** = scroll a page; **two-finger scrub** (a Z) = escape;
  **two-finger tap** = pause speech; **rotor** = two fingers turning.

| Field | Value |
|---|---|
| Tester | |
| Date | |
| Device and iOS version | |
| MetalUI commit | |

## 1. Turning it on

| # | Do | Expect to hear | Heard |
|---|---|---|---|
| 1.1 | With VoiceOver off, launch the app. Then turn VoiceOver on. | The first element of the screen, within about two seconds (the app activates on the first read and posts a screen change on its first tree). | |
| 1.2 | With VoiceOver on, launch the app from cold. | The first element, once the first frame is drawn. | |
| 1.3 | VoiceOver off again, and use the app by touch. | Nothing different from before; no lag, no extra work (the bridge costs nothing without a client). | |

## 2. The walk demo (`METALUI_DEMO=a11y`)

| # | Do | Expect to hear | Heard |
|---|---|---|---|
| 2.1 | Swipe right through the screen. | "VoiceOver walk, heading"; "status idle"; "Open sheet, button"; "Actions, button"; "Delete…, button"; "Wi-Fi, 1, toggle button"; the slider; "Quantity 2, Decrement, button"; "Quantity 2, Increment, button"; "Name, text field". One element each; no element twice. | |
| 2.2 | On "Wi-Fi", double tap. | "Wi-Fi, 0, toggle button" and the switch off. **A double tap must activate** (human check `IOSVO`); if nothing happens, note whether a single tap does. | |
| 2.3 | On the slider, swipe up and down. | Its value changes by a step each time. **Divergence 1196:** this slider is `0...1`, so SwiftUI would say "40 percent"; MetalUI says the number, "0.4". | |
| 2.4 | On "Quantity 2, Increment", double tap; then swipe left to "Decrement". | "Quantity 3, Increment" afterwards (the stepper is two buttons, the label says the value, as SwiftUI's). | |
| 2.5 | On "Actions", double tap, then swipe right. | The menu's items, "Copy, button", "Rename, button". The rest of the screen is not reachable while the menu is open. Escape (two-finger scrub) closes it. | |
| 2.6 | On "Name", double tap. | The field takes keyboard focus and VoiceOver says it is editing ("Name, text field, is editing" or the system's words). With a hardware keyboard type letters: the text field takes them. (Typing by the on-screen keyboard and the character echo wait for stage 2: note what you hear.) | |
| 2.7 | With keyboard focus in "Name", look at where the cursor is. | VoiceOver's cursor moved to the field when focus arrived by Tab on a hardware keyboard (a layout change naming the field); it does not jump if you moved there with VoiceOver. | |

## 3. Presentations: a sheet, an alert and a menu

| # | Do | Expect to hear | Heard |
|---|---|---|---|
| 3.1 | Double tap "Open sheet". | A screen change: the sheet's first element, "A sheet". Swipe right: "Type here, text field"; "Close sheet, button". The page behind is not reachable. | |
| 3.2 | Two-finger scrub (escape). | The sheet closes and **the cursor returns to "Open sheet"**, the button that opened it, not the top of the page. | |
| 3.3 | Open the sheet again; double tap "Close sheet". | "Sheet closed" in the status, the cursor on "Open sheet". | |
| 3.4 | Double tap "Delete…". | The alert: "Delete the file?", "This cannot be undone.", then "Delete, button", "Cancel, button". Nothing behind it is reachable. | |
| 3.5 | Double tap "Cancel". | The alert closes, the cursor returns to "Delete…", the status says "Kept". | |
| 3.6 | Open the alert and scrub (escape). | It closes as Cancel would, if the alert has a cancel role. | |

## 4. A long list to its end and back (the default demo, or `lazy`)

| # | Do | Expect to hear | Heard |
|---|---|---|---|
| 4.1 | Swipe right through the list until it ends. | Each row once; **the screen scrolls by itself** as the cursor reaches a row below the edge, with room left under it, and the walk goes on through new rows without a break. The cursor never stands off-screen. | |
| 4.2 | At the last row swipe right once more. | The system's edge sound (no further element), or the cursor wraps to the first. | |
| 4.3 | Swipe left back to the top. | Each row in reverse; the screen scrolls back. | |
| 4.4 | Three fingers swipe up. | One page down, "Page 2 of N" (MetalUI's wording and an estimate for a lazy list, **divergence 1199**). The content moved by a whole screen height, instantly (**1201**). | |
| 4.5 | Three fingers swipe down. | One page back, "Page 1 of N". At the top, the edge sound and no speech. | |
| 4.6 | Page with the cursor on a section title that sits in no scroller. | Nothing scrolls; VoiceOver tries the parent. Note where the cursor lands after a page swipe (unsettled in the probe). | |

## 5. A text field, with and without a keyboard (`text` demo)

| # | Do | Expect to hear | Heard |
|---|---|---|---|
| 5.1 | Swipe to a text field with text. | Its title as the label, then its text as the value ("Name, Max, text field"). **Divergence 1195:** SwiftUI gives the field no label of its own and says only the text. | |
| 5.2 | Swipe to a secure field. | Bullets, one per character, never the text. | |
| 5.3 | Swipe to a text editor (not focused). | Its text; **set the rotor to Lines** and swipe down and up: one line at a time, each line's frame outlined where it is (`UV-F`, the editor answers the reading protocol). Note whether the rotor offers lines. | |
| 5.4 | Double tap the "Name" field, type "abc". | The field says its label, its value and "editing"; each typed character is echoed ("a", "b", "c"); the keyboard comes up without the page jumping twice (`UV-F` item 6). | |
| 5.5 | With the field focused set the rotor to Characters, Words, Lines (the text rotor), swipe down and up; then select with the selection rotor and delete. | Movement reads the right letters, words and lines; selection and delete work. The field is the system's text input (the experiment `IOS-P12` took the view as the element). | |
| 5.6 | In the secure field type "pw". | Bullets are echoed, never the letters; movement by character says "bullet". | |
| 5.7 | Blur: dismiss the keyboard. | The cursor lands on the field's plain element ("Name, Max, text field"), not the top of the page. | |

## 6. An outline and a table

| # | Do | Expect to hear | Heard |
|---|---|---|---|
| 6.1 | The `outline` demo. | **Carried (`AB-X` rule 1): a content `List` outside any scroller publishes no rows, on iOS and the Mac.** VoiceOver finds an empty list. Note it. Wrapped in a `ScrollView` the rows are there. | |
| 6.2 | An outline inside a scroller, if you have one: swipe to a folder. | "module0, expanded, button, heading" (a folder is a button and a header and says expanded or collapsed); double tap collapses it; its children disappear. | |
| 6.3 | The `table` demo. | A table; a header row with the column headers (button, header; "Ascending" or "Descending" as the sorted column's value, **1199**); each cell with its row and column; a swipe moves cell by cell. | |

## 7. Rotation and the iPad

| # | Do | Expect to hear | Heard |
|---|---|---|---|
| 7.1 | Rotate the phone to landscape. | The layout changes; VoiceOver keeps the cursor on the element it was on, or says the screen changed once; no storm of repeats. | |
| 7.2 | On an iPad, the same walk in portrait and landscape. | As above. | |
| 7.3 | On an iPad in Split View or Stage Manager at a narrow size. | The same elements in the new frame; frames follow the window (they are converted when asked). | |

## 8. A streaming list

| # | Do | Expect to hear | Heard |
|---|---|---|---|
| 8.1 | Open a streaming list (a transcript that streams rows, such as Alloy's or Bismuth's, or an app of your own) with VoiceOver on and listen for 30 seconds while rows are added. | Speech is **not interrupted on every frame**: at most about two layout announcements a second (the 0.5 s limit), the last change told at the end. | |
| 8.2 | Count the announcements in 30 seconds and read the `AX POST` lines. | The posts match what you heard. A reading of the frame times (`FrameTiming`) with and without VoiceOver on is a separate check in `human-checks.md`. | |

## 9. Other clients

| # | Do | Expect | Heard |
|---|---|---|---|
| 9.1 | Switch Control on (Settings, Accessibility, Switch Control). Scan the walk demo. | It moves through the same elements and selects them; "Open sheet" opens the sheet. | |
| 9.2 | Voice Control on. Say "Show numbers", then "Tap Open sheet". | Each element gets a number; the command taps it. | |
| 9.3 | Full Keyboard Access on, a hardware keyboard. Tab through the walk demo, Space on a button. | Focus moves through the elements, Space presses; with these off, Tab still moves MetalUI's own focus (the end-to-end test). | |
| 9.4 | XCUITest: `docs/probes/ios/voiceover/run.sh <UDID> app:<iOSDemo.app> testXCUITestDemo` with CLIENTS=none. | Button found by label, tap opens the sheet, the toggle flips, the stepper increments. `typeText` into a field works since stage 2 (the focused field carries the editing trait, and since `UV-F` it is the text input view). | |

## Sign-off

**Not signed.** The tester records the date, the device and the result of every step above; any step that fails is recorded, not
fixed here: the Record phase decides whether the expectation or MetalUI is wrong.
