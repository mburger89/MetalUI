# MetalUI on iOS and iPadOS

iOS and iPadOS are supported since `PB-B` (2026-12-05;
[`superpowers/2026-09-30-platform-boundary-decisions.md`](superpowers/2026-09-30-platform-boundary-decisions.md)).
The backend is `MetalUIUIKit` (`UIKitPlatform`, `UIKitWindow`, a `CAMetalLayer` surface); the design is
[`superpowers/specs/2026-12-05-ios-ipados-design.md`](superpowers/specs/2026-12-05-ios-ipados-design.md) and every ruling
is in [`superpowers/2026-12-05-ios-backend-decisions.md`](superpowers/2026-12-05-ios-backend-decisions.md) (`UK-A`..`UK-I`).
tvOS, watchOS and visionOS stay out of scope.

**Stage 1 is the backend**: touch, touch scrolling with iOS physics, two-finger pinch, safe areas, scene phase, the
iPad's trackpad, mouse and hardware keyboard, the clipboard, file pickers and alerts. Menus as `UIMenu` and multiple windows are later stages; the soft keyboard and `UITextInput` are stage 2 (below). What stage 1 leaves different from SwiftUI is `docs/divergences.md` rows 1155 to 1164.

**The stages.** 1 the backend (this page's first paragraph; rulings `UK-`); 2 text input (`UT-`, the on-screen keyboard and
`UITextInput`); 3 control styles (`UC-`, touch-sized controls and native menus); 4 VoiceOver (below; rulings `UV-`, record 523); 5 native view hosting
(`UIViewRepresentable`, rulings `UR-`, record 524, "Native views" below). Multiple windows and Dynamic Type come later.

**Stage 3 is SwiftUI's iOS look, control by control** (`UC-A`..`UC-L`, record 522): on a touch window a control with no style
written looks and measures as SwiftUI's iPad does. It covers the text styles at all twelve Dynamic Type sizes and the default
font `.body`; buttons (automatic, bordered, prominent, plain, destructive, disabled, the control sizes); the switch and the
button-style toggle; the segmented and menu `Picker`s; text fields (bare plain, a radius-5 bordered field, no focus ring); content
`List` rows with a capsule selection and a trailing chevron; the slider (a 37 by 24 thumb that is grabbed, never jumped to), the
stepper and the colour well; the split divider's 20-point hit area; the iPad's popover bubble and the compact page sheet; and
native `UIMenu`s for every menu. The accent is `.tint`, else the theme's (divergence 1175). On macOS, Linux and Windows nothing
changes (`touchStylesNeverReachADesktopWindow`). The look's differences are divergences 1175 to 1194.

## Run the demo on a simulator

`Examples/iOSDemo` runs `MetalUIDemoContent`'s default demo and is also the iOS test host.

```bash
cd Examples/iOSDemo
./build-app.sh simulator                       # builds build/iOSDemo.app for arm64, ad-hoc signed
xcrun simctl boot "iPhone 17e"                 # any available simulator
xcrun simctl install booted build/iOSDemo.app
xcrun simctl launch booted com.example.iOSDemo
```

`METALUI_SERVICES_DEMO=alert` or `=folder` shows the services demo with an alert or the folder picker raised (pass the
variable to `simctl launch` as `SIMCTL_CHILD_METALUI_SERVICES_DEMO=alert xcrun simctl launch ...`).

`METALUI_TOUCH_CONTROLS_DEMO=1` shows the touch controls page (the controls of the SwiftUI gallery's `controls` page, in its order)
at 820 by 1180: `SIMCTL_CHILD_METALUI_TOUCH_CONTROLS_DEMO=1 xcrun simctl launch ...`, or `METALUI_TOUCH_CONTROLS_DEMO=1 swift run
MetalUIDemo` on a desktop, where it draws the desktop's controls. `docs/probes/ios/screenshot-probe.sh` photographs the SwiftUI
gallery beside it (a device name or a UDID).

The simulator's trackpad, hardware keyboard and Stage Manager are under its I/O and Device menus. A simulator reports no
present times (`UK-A` item 5).

## The gate

`scripts/ios-ci.sh` is the iOS gate (CI job `ios`): it builds the root `MetalUI` scheme for the iOS simulator and for a
device, then runs `Examples/iOSDemo`'s `iOSBackendTests` on a simulator. Every iOS-only test lives in that target; the
macOS packages compile none of the UIKit backend.

```bash
IOS_SIMULATOR="iPhone 17e" scripts/ios-ci.sh     # a name or a UDID; without it, the first available iPhone
```

`iOSBackendTests` reach MetalUI's `package` symbols (stage 5: the native-view seam and the harness hooks), and `Examples/iOSDemo` is
a separate package, so the test build needs `SWIFT_PACKAGE_NAME=metalui`, which the script passes. A plain `xcodebuild test` or an Xcode
run of the tests needs the same setting (`xcodebuild test -scheme iOSDemo -destination ... SWIFT_PACKAGE_NAME=metalui`; in Xcode, a
build setting on the test target's scheme or the project); without it the tests do not compile (`'...' is inaccessible due to
'package' protection level`).

Parallel worktrees give each run its own simulator. Shut it down afterwards (`xcrun simctl shutdown "iPhone 17e"`).

## Probes

`docs/probes/ios/run-probe.sh <probe.swift> [device]` compiles one SwiftUI file for the simulator, wraps it in an `.app`,
runs it and prints its stdout (`UK-B`). The stage-1 constants were measured this way: deceleration rate 0.998 per
millisecond, the 0.15 s press delay, the bounce rule, and the safe-area insets (`IOS-S1`..`S5`, `IOS-A1`..`A10`). The touch
slop (10 pt), the rubber-band coefficient (0.55) and the long-press time (0.5 s) are **approximated**, not measured
(`IOS-S6`); re-run a probe before changing a constant, since a private read may move with the OS.

## An app on iOS: Foil's shape

An app is an Xcode iOS app project that depends on the MetalUI package, with the same `main.swift` it has on macOS:

```swift
import MetalUI

MainActor.assumeIsolated {
    let app = try! App()
    _ = try! app.openWindow(title: "Foil", size: Size(width: Pixels(390), height: Pixels(844))) { ContentRoot() }
    app.run()
}
```

On iOS `App()` builds the Metal device and pipelines and opens a `UIKitPlatform`; `run()` owns `UIApplicationMain` with
scene lifecycle. The window fills the scene, so the size is only a first guess. **One scene, one window** (`UK-A`):
a second `openWindow` throws `UIKitPlatformError.oneSceneOnly`.

1. **Add the package.** In Xcode, Add Package Dependencies, then the MetalUI checkout (a local path or a URL). Link the
   `MetalUI` library product to the app target. The package's own `MetalUIUIKit` target is picked up on iOS and
   `MetalUIAppKit` on macOS; the app never names either.
2. **`Info.plist`.** The scene manifest tells UIKit to use MetalUI's scene delegate (the class is `@objc(MetalUISceneDelegate)`):

   ```xml
   <key>UIApplicationSceneManifest</key><dict>
     <key>UIApplicationSupportsMultipleScenes</key><false/>
     <key>UISceneConfigurations</key><dict>
       <key>UIWindowSceneSessionRoleApplication</key><array><dict>
         <key>UISceneConfigurationName</key><string>MetalUI</string>
         <key>UISceneDelegateClassName</key><string>MetalUISceneDelegate</string>
       </dict></array>
     </dict>
   </dict>
   <key>UILaunchScreen</key><dict/>
   <key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
   ```

   `UIApplicationSupportsMultipleScenes` is `false` (one scene). List the orientations the app supports under
   `UISupportedInterfaceOrientations` and `UISupportedInterfaceOrientations~ipad`; a rotation, Stage Manager resize or a
   fold re-lays the window out and draws a frame at once (`UK-A` item 6). `UILaunchScreen` as an empty dictionary gives a
   full-screen app. Without `UILaunchScreen` or a storyboard iOS letterboxes the app.
3. **The shader resource bundle.** MetalUI's Metal shader library is a SwiftPM resource bundle. Xcode copies it into the
   app when the package is linked. If an app is assembled by hand (as `Examples/iOSDemo/build-app.sh` does), copy every
   `*.bundle` next to the executable into the `.app`; without it the renderer cannot find its pipelines.
4. **Signing for a device.** In the app target's Signing & Capabilities choose your team and a bundle identifier of your
   own; Xcode makes the provisioning profile. The simulator needs none (`build-app.sh` signs ad hoc). The root `MetalUI`
   scheme builds for a device (`scripts/ios-ci.sh` checks it with `CODE_SIGNING_ALLOWED=NO`).

The scene lifecycle reaches the app as `@Environment(\.scenePhase)` (`.active`, `.inactive`, `.background`); in the
background nothing is drawn and the display link is paused (`UK-C`). URLs the app is asked to open reach
`UIKitPlatform.onOpenURLs`, parked until a handler is set.

## Folder access and bookmarks

`.fileImporter` and `.fileExporter` present a `UIDocumentPickerViewController` (`UK-I`).

- **Open.** `asCopy: false`: the picked URLs are **security-scoped** and in place, not copies. A folder request
  (`canChooseDirectories`) uses `.folder`. The backend calls `startAccessingSecurityScopedResource()` once on each URL and
  **never balances it**, so access holds for the life of the process.
- **The answer carries paths, not URLs.** A bare path grants nothing after a relaunch. An app that reopens a folder
  (Foil's vault in iCloud Drive) takes a bookmark while the access is open and stores it:

  ```swift
  let bookmark = try url.bookmarkData(options: .minimalBookmark)   // persist it (UserDefaults, a file)
  // next launch:
  var stale = false
  let url = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
  guard url.startAccessingSecurityScopedResource() else { /* ask again */ }
  ```

  If `stale` is true, take a fresh bookmark. Access to a picked folder covers the folder and its contents. A file in a
  file provider that is not yet downloaded may need `NSFileCoordinator` to read.
- **Save.** The picker exports a temporary empty file named `defaultFilename` (`forExporting:`), so the answer is the
  saved copy's path and **the file is empty**: write the content to that path (access is open). `prompt` is not shown
  (UIKit has no confirming-button title); `message` is the picker's title when `title` is `nil`.
- **One presentation at a time.** A request answers `false` while one is shown or the view is in no window; the core then
  falls back to its drawn alert.

Alerts are `UIAlertController`s; a confirmation dialog is an action sheet anchored at the window's centre. The clipboard is
`UIPasteboard.general`; a `.later` payload is exported when written.

## Input, in one paragraph

A direct or pencil touch becomes the pointer events it stands for (`UK-D`): a press that has an enclosing scroller is held
back 0.15 s within the 10-point slop, a target is found within a 44-point square, a long press of 0.5 s opens a context
menu, and a touch runs no hover, tooltip or pointer style. A drag past the slop scrolls with iOS physics (`UK-E`): content
follows the finger, a fling decelerates at 0.998 per millisecond, overscroll rubber-bands and springs back. Two fingers pinch
(`UK-F`). On an iPad a trackpad or mouse is a pointer (hover, right click, two-finger scroll with momentum, pinch) and a
hardware keyboard is key events (`UK-G`). Safe areas follow SwiftUI's model (`UK-H`): a root view is laid out inside the
safe area, `ignoresSafeArea` and shape-style backgrounds go under the bars, scrollers clip to the whole window.

## Text input and the keyboard (stage 2)

A focused `TextField`, `SecureField`, `TextEditor`, `CodeView` or terminal is shown to UIKit as one `UITextInput` view
(`UIKitTextInputView`, `UT-A`..`UT-C`) over a `package` `TextInputClient`: the system caret, selection handles, loupe, edit menu,
autocorrect, marked text and dictation work, MetalUI draws the text and the selection. A finger never presses text in the core: a tap
focuses and places the caret by UIKit's rule (`UT-E`), a drag that starts on text scrolls the editor or the page, a long press in text
opens no context menu. Edits arrive as the keys and input a Mac would send (`UT-D`), so `onKeyPress`, bindings and undo behave alike;
a software Return and Backspace reach `onKeyPress` (divergence 1165). `keyboardType`, `submitLabel`, `textInputAutocapitalization`,
`autocorrectionDisabled` and `scrollDismissesKeyboard` are SwiftUI's modifiers (`UT-G`, `UT-I`). The keyboard is a safe area (`UT-H`):
the root's bottom line is `max(inset, keyboard)`, `ignoresSafeArea(.keyboard)` works, a focused field behind the keyboard is revealed
112 points above it. `joinedTextSelection(_:source:)` gives a lazy stack of fields one selection (Foil's block editor, `UT-J`, `UT-K`,
`METALUI_BLOCK_EDITOR_DEMO=1`). A hardware keyboard types through the same path (`UT-F`).

**XCUITest flows.** `Examples/iOSDemo/UITests/run-flows.sh <simulator UDID> [FlowUITests names]` (developer-only, never CI) installs
`build/iOSDemo.app` (`build-app.sh simulator` first), generates a project with `xcodegen` in a temporary directory with its own DerivedData
(set `TMPDIR` to put it elsewhere), runs the flows with the software keyboard on and prints what the app and the tests logged; with
`FLOW_SHOTS_OUT` it keeps screenshots, with `FLOW_OUT` the log. The probes behind the rules are `docs/probes/ios/ui/` run with
`docs/probes/ios/run-ui-probe.sh`. What cannot be tested in a simulator is group `IOST` in
[`verification/human-checks.md`](verification/human-checks.md).

## Accessibility: VoiceOver, Switch Control, Voice Control, Full Keyboard Access and XCUITest

An app needs no code: the window builds its accessibility tree and the UIKit backend vends it (`UV-A`..`UV-F`,
[`superpowers/2026-12-17-ios-voiceover-decisions.md`](superpowers/2026-12-17-ios-voiceover-decisions.md)). **Nothing runs until a
client asks**: the bridge activates when VoiceOver or Switch Control is running, or on the first read of the host view's elements
(which Voice Control, Full Keyboard Access and XCUITest make), and never turns off; with no client an app pays one weak reference,
one object and two observers.

- **What VoiceOver hears** is `TouchAccessibilityMap`'s reading of the tree: a control is one element with SwiftUI's traits; a
  list row is its content, once; a stepper is "Decrement" then "Increment"; a menu, alert or sheet hides the page behind it. The
  differences from SwiftUI on iOS are divergences 1195 to 1202 (a text field keeps its title, a slider says its number, the bridge's
  few words are English).
- **Scrolling.** Moving the cursor onto an element below the edge scrolls it into view with 150 points to spare; a three-finger
  swipe pages by a whole viewport and says "Page n of m"; the scrub gesture is Escape. All instant (`UV-D`, divergence 1201).
- **Put a content `List` inside a `ScrollView` for VoiceOver.** A content `List` with no enclosing vertical scroller publishes no
  rows (`AB-X` rule 1, on the Mac too), so VoiceOver sees it empty. Known, carried.
- **Walk it:** `docs/probes/ios/voiceover/run.sh <UDID> app:Examples/iOSDemo/build/iOSDemo.app testDemoFlow` runs real VoiceOver on a
  simulator over `METALUI_DEMO=a11y` (also `controls`, `menus`, `markdown`, `table`, `outline`, `lazy`, `text`), with
  `METALUI_TRACE_ACCESSIBILITY=1` writing an `AX` line for each focus, post and scroll. Always pass the simulator's UDID: iOS 27.2 and
  27.3 both have an "iPhone Air". `STEPS="next;tap:Open sheet;swipe3:up;escape;dump"` sets the sequence; `testXCUITestDemo` is XCUITest alone.
  The harness uses private calls and works in the simulator only. The script for a person with a device is
  [`verification/voiceover-ios-script.md`](verification/voiceover-ios-script.md); the checks are group `IOSVO` in
  [`verification/human-checks.md`](verification/human-checks.md).
- **XCUITest** finds a button by its label, taps it, reads a toggle's value and the tree's text (`debugDescription`). **Known:**
  `typeText` into a MetalUI text field works since stage 2: the focused text element carries `UIAccessibilityTraitIsEditing`
  (`UT-M`), which is the element XCUITest looks for. Into a `TerminalView` it works since `UT-N`: a text host publishes the terminal's node as the tree's focus. Not a divergence.
- **Text navigation** (`UV-F`): the focused field's accessibility object is the `UITextInput` view itself, so character, word and line
  movement and the edit rotor are UIKit's; an unfocused `TextEditor` is read by line (`UIAccessibilityReadingContent`); a secure field
  gives bullets. Measured only through XCUITest (probe `docs/probes/ios/ui/p12-text-ax`); VoiceOver's own text movement is human check `IOSVO12`.
- Not built: a link rotor, custom rotors, magic tap, localised words.

## Native views: `UIViewRepresentable` (stage 5)

A `UIView` (a `WKWebView`, an `MKMapView`, a `UITextField`, a `PKCanvasView`) is hosted with the same `UIViewRepresentable` and
`UIViewRepresentableContext` SwiftUI has (`UR-A`..`UR-L`,
[`superpowers/2026-12-20-ios-native-views-decisions.md`](superpowers/2026-12-20-ios-native-views-decisions.md), record 524). It is
public only on iOS and iPadOS (`#if canImport(MetalUIUIKit)`); `UIViewControllerRepresentable` is not offered (divergence 1205).

- **Placement.** MetalUI lays the view out (hugging 750 and compression 748 are the thresholds, its alignment rect is its frame),
  clips it, fades it and moves it with scrolling, each frame in the same transaction as MetalUI's pixels. A rotation or a resize puts
  it at its final frame at once (divergence 1210). Content MetalUI draws over a hosted view (a popover, a sheet, a menu) goes into a
  second transparent layer above it, created by the first frame that needs it.
- **Touches.** The view takes the touches nothing in MetalUI outranks it for. Inside a MetalUI scroller a touch is held 0.15 s and a
  drag past 10 points scrolls MetalUI's scroller unless the view keeps it (a `UIScrollView` with room, a view with its own pan, a
  control along its axis: a switch or segmented control horizontally, a slider from its thumb). SwiftUI gestures on the representable do
  not run from its touches (divergence 1206).
- **Focus and keys.** A hosted `UITextField` joins `@FocusState`; moving focus to a MetalUI field keeps the keyboard up. A ⌘ or ⌃
  shortcut and a plain key's `onKeyPress` run before a hosted responder, except its own editing chords (⌘A, ⌘C, ⌘X, ⌘V, ⌘Z).
- **VoiceOver and XCUITest** read the hosted view in place; `.accessibilityHidden(true)` removes it (divergence 1211).
- **No hosted view is made before the application exists** (`UR-L`): the first frame waits for `UIApplicationMain`.
- **Demo and flows.** `METALUI_DEMO=native` (`NativeViewsDemo.swift`: web views, a map, a field, a switch, a slider, an inner scroll
  view); `Examples/iOSDemo/UITests/run-flows.sh <UDID> NativeViewFlows` drives it with real touches and keys. Human checks `IOSNV`.

## Not yet

The on-screen keyboard and `UITextInput` (stage 2); `SafeAreaRegions.keyboard` (accepted, no effect); multiple scenes; a context menu's
lift preview; `hoverEffect`; a custom font's Dynamic Type scaling; presentations inset by the safe area; SF symbols outside the
bundled table. See the divergences rows
1155 to 1164 for each (1161 is retired by stage 2).
