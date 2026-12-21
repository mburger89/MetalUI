import MetalUICore
import MetalUIScene

/// One native window as `Window` drives it: size, scale, renderer, display
/// link, input and accessibility callbacks. Its control-state and Reduce Motion
/// pairs have no default implementation, so a conformer that forgets one does
/// not compile (`EV-AB`, `AN-AD`). Conformers: `AppKitWindow` and
/// `Backends/SDL`'s `SDLWindow`.
@MainActor
public protocol PlatformWindow: AnyObject {
    var contentSize: Size<Pixels> { get }
    var scaleFactor: Float { get }
    /// Draws this window's frames (ruling RS-A): the Metal renderer on
    /// AppKit, SDL GPU through `Backends/SDL`.
    var renderer: any WindowRenderer { get }
    var title: String { get set }

    /// The host's current colour environment (spec §7.9). Read at window
    /// construction and re-read on every `onAppearanceChange`.
    var appearance: Appearance { get }

    var onInput: ((InputEvent) -> Bool)? { get set }
    var onResize: ((Size<Pixels>, Float) -> Void)? { get set }
    /// Fired when the host switches between light and dark (spec §7.9:
    /// "`NSApp.effectiveAppearance` / `traitCollectionDidChange` swap the active
    /// theme and mark §4.4's dirty flag").
    ///
    /// A callback carrying the new value rather than a bare "something changed":
    /// the `appearance` getter is a live read of AppKit state, and AppKit
    /// delivers the change notification *while* the effective appearance is
    /// already the new one, so the two agree — but only a passed value makes
    /// that agreement the platform's obligation rather than the caller's
    /// assumption.
    var onAppearanceChange: ((Appearance) -> Void)? { get set }

    /// Asks the platform to present this window in `colorScheme`, or — `nil`
    /// — to follow the application's appearance again (ruling `CR-M`).
    /// `Window` calls it whenever its requested scheme (the tree's
    /// `.preferredColorScheme`, else `Window.preferredColorScheme`) changes,
    /// and only then. AppKit sets `NSWindow.appearance`, so the title bar and
    /// native menus follow, and reports the forced appearance back through
    /// `onAppearanceChange`; SDL3 has no per-window appearance, so `SDLWindow`
    /// records the value and keeps reporting the system theme — content
    /// follows the preference through `Window`, decorations follow the system.
    ///
    /// **No default implementation** (`EV-AB`'s reason): a conformer that
    /// forgets it fails to compile rather than silently ignoring a preference.
    /// Pinned by `aPlatformWindowWithoutSetPreferredColorSchemeDoesNotCompile`.
    /// **Migration**: a conformer outside this repository adds
    /// `func setPreferredColorScheme(_ colorScheme: ColorScheme?) {}`.
    func setPreferredColorScheme(_ colorScheme: ColorScheme?)

    /// The window's key state (ruling EV-AB): `.key` while it receives
    /// keyboard input, `.active` while its application (on SDL: another of the
    /// platform's windows) does, `.inactive` otherwise. Read at window
    /// construction and re-read on every `onControlActiveStateChange`; `Window`
    /// stamps it over its root environment's `controlActiveState`.
    ///
    /// **No default implementation, for either requirement** (EV-AB, AB-R's
    /// reason): a conformer that forgets one fails to compile rather than
    /// compiling into a window whose controls never learn it lost key. Pinned
    /// by `aPlatformWindowWithoutTheControlActiveStatePairDoesNotCompile`.
    var controlActiveState: ControlActiveState { get }
    /// Fired with the new value when the key state changes — a passed value,
    /// for `onAppearanceChange`'s reason.
    var onControlActiveStateChange: ((ControlActiveState) -> Void)? { get set }

    /// Where the window's scene is in its life (ruling `UK-C`); `.active` by default, as a desktop window always is.
    /// Read at window construction and re-read on every ``onScenePhaseChange``; `Window` stamps a phase other
    /// than `.active` into the root environment's `scenePhase`.
    var scenePhase: PlatformScenePhase { get }
    /// Fired with the new phase when the scene's phase changes; never on a desktop platform.
    var onScenePhaseChange: ((PlatformScenePhase) -> Void)? { get set }

    /// What the window is shown on (ruling `UC-A`); `.desktop` by default. Read at window construction and re-read on
    /// every ``onInterfaceTraitsChange``; `Window` stamps traits other than `.desktop` into the root environment.
    var interfaceTraits: PlatformInterfaceTraits { get }
    /// Fired with the new traits when they change; never on a desktop platform.
    var onInterfaceTraitsChange: ((PlatformInterfaceTraits) -> Void)? { get set }

    /// The parts of the window's content the system covers (the status bar, the home indicator, a notch, a rounded
    /// corner), in logical points from each edge (ruling `UK-H`); zero by default, as a desktop window's always is.
    /// `Window` stamps non-zero insets into the root environment and lays the root out inside them.
    var safeAreaInsets: Edges<Pixels> { get }
    /// Fired with the new insets when they change (a rotation, a bar showing or hiding); never on a desktop platform.
    var onSafeAreaInsetsChange: ((Edges<Pixels>) -> Void)? { get set }

    /// Whether the user asked the system to reduce motion (plan task 13,
    /// ruling `AN-AD`). Read at window construction and re-read on every
    /// `onAccessibilityReduceMotionChange`; `Window` stamps it over its root
    /// environment's `accessibilityReduceMotion`. AppKit reads
    /// `NSWorkspace.accessibilityDisplayShouldReduceMotion`, as SwiftUI does;
    /// SDL answers `false` (SDL3 has no query).
    ///
    /// **No default implementation, for either requirement** (`EV-AB`'s
    /// reason): a conformer that forgets one fails to compile rather than
    /// compiling into a window that never learns the setting. Pinned by
    /// `aPlatformWindowWithoutTheReduceMotionPairDoesNotCompile`. **Migration**
    /// (`AN-AH` item 7): a conformer outside this repository adds
    /// `var accessibilityReduceMotion: Bool { false }` and
    /// `var onAccessibilityReduceMotionChange: ((Bool) -> Void)?`.
    var accessibilityReduceMotion: Bool { get }
    /// Fired with the new value when the setting changes — a passed value, for
    /// `onAppearanceChange`'s reason.
    var onAccessibilityReduceMotionChange: ((Bool) -> Void)? { get set }

    /// Whether the user asked the system to reduce transparency (`MT-D`,
    /// C27). Read at window construction and re-read on every
    /// `onAccessibilityReduceTransparencyChange`; `Window` stamps it over its
    /// root environment's `accessibilityReduceTransparency`, and a material then
    /// draws an opaque grey instead of a blur (`MT-F`). AppKit reads
    /// `NSWorkspace.accessibilityDisplayShouldReduceTransparency`, as SwiftUI
    /// does; SDL answers `false` (SDL3 has no query, `MT-E`).
    ///
    /// **No default implementation, for either requirement**
    /// (`accessibilityReduceMotion`'s reason). **Migration**: a conformer outside
    /// this repository adds `var accessibilityReduceTransparency: Bool { false }`
    /// and `var onAccessibilityReduceTransparencyChange: ((Bool) -> Void)?`.
    var accessibilityReduceTransparency: Bool { get }
    /// Fired with the new value when the setting changes -- a passed value, for
    /// `onAppearanceChange`'s reason.
    var onAccessibilityReduceTransparencyChange: ((Bool) -> Void)? { get set }

    /// The display-accessibility settings the user chose (`AD-C`, R3-10 item 7): Increase
    /// Contrast, Differentiate Without Colour, Invert Colours, Show Borders, Dim Flashing
    /// Lights, Auto-Play Animated Images. Read at window construction and re-read on every
    /// `onAccessibilityDisplaySettingsChange`; `Window` stamps the six values over its root
    /// environment's keys (`colorSchemeContrast`, `accessibilityDifferentiateWithoutColor`, …),
    /// which **no built-in view reacts to but a few** (divergences 1076, 1078). AppKit reads
    /// `NSWorkspace`, `Accessibility` and `MediaAccessibility` (what SwiftUI reads is measured
    /// only for the first three, probe `swiftui-accessibility-display.swift` H1); SDL answers
    /// the standard values and never fires (SDL3 has no query, divergence 1075). Reduce Motion
    /// and Reduce Transparency keep their own pairs.
    ///
    /// **No default implementation, for either requirement**
    /// (`accessibilityReduceMotion`'s reason). **Migration**: a conformer outside this repository
    /// adds `var accessibilityDisplaySettings: AccessibilityDisplaySettings { AccessibilityDisplaySettings() }`
    /// and `var onAccessibilityDisplaySettingsChange: ((AccessibilityDisplaySettings) -> Void)?`.
    var accessibilityDisplaySettings: AccessibilityDisplaySettings { get }
    /// Fired with the new settings when any of them changes -- a passed value, for
    /// `onAppearanceChange`'s reason.
    var onAccessibilityDisplaySettingsChange: ((AccessibilityDisplaySettings) -> Void)? { get set }

    var onClose: (() -> Void)? { get set }

    /// Fired by the platform when an accessibility client asks for something
    /// (`AccessibilityTree.swift`, ruling AB-A). Answers whether it was handled.
    ///
    /// **No default implementation, for either requirement** (AB-R): a
    /// conformer that forgets one fails to compile rather than compiling into a
    /// window a screen reader cannot see.
    var onAccessibilityRequest: ((AccessibilityRequest) -> Bool)? { get set }
    /// Replaces the tree the platform exposes. Called only after `.activate`,
    /// and only when the tree differs from the last one published (AB-M).
    func publishAccessibilityTree(_ tree: AccessibilityTree)

    /// Begin delivering frame ticks. The callback runs on the main actor and
    /// receives the display link's timestamp in seconds.
    ///
    /// **The timestamp is the link's, not a wall-clock read.** Every element in
    /// one frame must see the same instant, and `CACurrentMediaTime()` sampled
    /// per element would not give them one.
    /// Starts or keeps text input with the caret at `caret` (window points),
    /// where an input method puts its candidate window; `nil` stops it
    /// (ruling TI-A). While it is active a printable key arrives as
    /// `.textInput`, not `.keyDown`. No default implementation, on purpose.
    func setTextInputArea(_ caret: Bounds<Pixels>?)

    /// Hints that both Option (Alt) keys act as meta while `raw` is `true` (ruling `TRM-X`, sent by `Window` while
    /// a `keyCapture(optionAsMeta: true)` layer holds focus): the platform stops routing Option combinations
    /// through the input context, so dead keys and the character palette are bypassed for them. Input methods
    /// and marked text are otherwise untouched. **Defaulted to a no-op**, so a conformer compiles unchanged.
    func setRawOptionKeys(_ raw: Bool)

    /// Hints that the numeric keypad's character keys (digits, `. * + - / =`; no ⌘) are keys while `raw` is `true`
    /// (ruling `TRM-BM`, sent by `Window` while the focused capture layer asks, a terminal under DECKPAM): the platform
    /// delivers them as key events with `KeyEvent.isKeypad` and never as text input, so the program can be sent
    /// `ESC O p`..`y`. Off, a keypad character reaches a text target as text, as before. **Defaulted to a no-op.**
    func setRawKeypadKeys(_ raw: Bool)

    /// Tells the platform the focused text field is a `SecureField` while `secure` is `true` (ruling `SCF-B`, sent by
    /// `Window` on change only: when focus enters or leaves one, and `false` once when the window closes). A platform
    /// that has one turns on its system-wide secure keyboard entry (AppKit: Carbon's `EnableSecureEventInput`,
    /// balanced with a counter), bypasses the input method, and disables the Edit menu's Cut and Copy. **Defaulted to a
    /// no-op**, so a conformer compiles unchanged; SDL has no equivalent and keeps the default.
    func setSecureTextInput(_ secure: Bool)

    /// The system clipboard's plain text, if it holds any (ruling TI-A).
    func readClipboard() -> String?

    /// Replaces the system clipboard's contents with `text`.
    func writeClipboard(_ text: String)

    /// Replaces everything the system clipboard holds with `representations`
    /// (ruling `CB-E`), most preferred first; `true` when the platform accepted
    /// at least one. Zero-byte representations are dropped by the caller
    /// (`CB-I`).
    ///
    /// **No default implementation, for any of the four clipboard
    /// requirements** (`CB-E`): a conformer that forgets one fails to compile.
    /// **Migration**: a conformer outside this repository adds
    /// `writeClipboard(_: [ClipboardRepresentation]) -> Bool`,
    /// `clipboardTypeIdentifiers() -> [String]`, `readClipboard(identifier:) -> [UInt8]?`
    /// and `setClipboardCommands(_:)`; `{ false }`, `{ [] }`, `{ _ in nil }` and `{ _ in }`
    /// are the honest answers of a platform with no typed clipboard.
    func writeClipboard(_ representations: [ClipboardRepresentation]) -> Bool

    /// The identifiers of the types the system clipboard holds, most preferred
    /// first as the platform lists them (ruling `CB-E`).
    func clipboardTypeIdentifiers() -> [String]

    /// The clipboard's bytes as the type `identifier`; `nil` when absent.
    func readClipboard(identifier: String) -> [UInt8]?

    /// What the focus chain can do with the clipboard now (ruling `CB-G`), sent
    /// after a frame and only on change, for the platform's Edit menu.
    func setClipboardCommands(_ commands: ClipboardCommands)

    /// Replaces everything the system clipboard holds with `items`, one clipboard
    /// item each (ruling `CP-E`); `true` when the platform accepted at least one.
    /// A `.later` representation is exported when a consumer reads on AppKit and in
    /// the headless platform, at write time on SDL (`CP-F`). **No default
    /// implementation, for any of the four item requirements** (`CP-E`).
    /// **Migration**: a conformer outside this repository adds
    /// `writeClipboard(items: [ClipboardItem]) -> Bool`, `clipboardItems() -> [[String]]`,
    /// `readClipboard(item: Int, identifier: String) -> [UInt8]?` and
    /// `setClipboardChangeHandler(_:)`; `{ false }`, `{ [] }`, `{ _, _ in nil }` and
    /// `{ _ in }` are the honest answers of a platform with no typed clipboard.
    func writeClipboard(items: [ClipboardItem]) -> Bool

    /// The identifiers of the types each clipboard item holds, most preferred first
    /// (ruling `CP-E`); `[]` for an empty clipboard.
    func clipboardItems() -> [[String]]

    /// Item `item`'s bytes as the type `identifier`; `nil` when absent (`CP-E`).
    func readClipboard(item: Int, identifier: String) -> [UInt8]?

    /// Installs (or, with `nil`, removes) the closure the platform calls on the main
    /// actor when the clipboard's contents may have changed (ruling `CP-G`): an own
    /// write, a foreign one seen at a poll point (AppKit) or an event (SDL).
    func setClipboardChangeHandler(_ handler: (@MainActor () -> Void)?)

    func startDisplayLink(_ tick: @escaping (Double) -> Void)

    /// Hands an in-window drag to the operating system when the pointer leaves
    /// the window (ruling `DN-K`): the platform starts its own drag session
    /// carrying `representations`, from `position` (window points). Answers
    /// `false` when it cannot — SDL3 has no API to start one (`DN-K` item 4) —
    /// and the drag then stays in the window.
    ///
    /// **No default implementation** (ruling `DN-C` item 2, `EV-AB`'s reason):
    /// a conformer that forgets it fails to compile rather than silently
    /// keeping every drag in the window. Pinned by
    /// `aPlatformWindowWithoutBeginExternalDragDoesNotCompile`. **Migration**
    /// (`DN-C` item 3): a conformer outside this repository adds
    /// `func beginExternalDrag(_: [DragRepresentation], at: Point<Pixels>) -> Bool { false }`.
    func beginExternalDrag(_ representations: [DragRepresentation], at position: Point<Pixels>) -> Bool

    /// Tells the platform what a drag from outside the window would do if it
    /// were dropped now (ruling `DE-H`): called after every `.entered` and
    /// `.moved` drop event has been resolved, before the event's answer is
    /// read. AppKit answers its `NSDragOperation` from it (`.move` shows the
    /// move cursor); SDL has no feedback channel and ignores it.
    ///
    /// **No default implementation** (`DE-H`, `EV-AB`'s reason): a conformer
    /// that forgets it fails to compile. Pinned by
    /// `aPlatformWindowWithoutSetDropOperationDoesNotCompile`. **Migration**:
    /// a conformer outside this repository adds
    /// `func setDropOperation(_: PlatformDropOperation) {}`.
    func setDropOperation(_ operation: PlatformDropOperation)

    /// Shows `menu` itself at `position` (window points, the menu's top-left
    /// corner) and answers whether it did (ruling `MN-C`). `false` — SDL, which
    /// has no menu API — means "draw it yourself", and `Window` opens its
    /// in-window menu (`MN-F`). A choice comes back later as
    /// `InputEvent.menuAction`, delivered after this call returned, never
    /// inside it (`MN-C` item 4).
    ///
    /// **No default implementation** (`MN-C` item 1, `EV-AB`'s reason): a
    /// conformer that forgets it fails to compile rather than silently never
    /// showing a menu. Pinned by
    /// `aPlatformWindowWithoutPresentMenuDoesNotCompile`. **Migration**: a
    /// conformer outside this repository adds
    /// `func presentMenu(_: PlatformMenu, at: Point<Pixels>) -> Bool { false }`.
    func presentMenu(_ menu: PlatformMenu, at position: Point<Pixels>) -> Bool

    /// Shows the open or save dialog `dialog` describes and answers whether it
    /// did (ruling `SV-B`). `true`: the platform answers later with exactly
    /// one `InputEvent.fileDialogResult` carrying `dialog.token`, delivered
    /// after this call returned, never inside it — AppKit attaches an
    /// `NSOpenPanel`/`NSSavePanel` sheet (`SV-F`), SDL calls
    /// `SDL_ShowOpenFileDialog`/`SDL_ShowSaveFileDialog` and hops the answer
    /// onto the main thread as an event (`SV-G`). `false`: it cannot (AppKit
    /// while another sheet is attached), and `MetalUI` completes the request
    /// with `FileDialogError.unavailable`.
    ///
    /// **No default implementation** (`SV-B` item 1, `EV-AB`'s reason): a
    /// conformer that forgets it fails to compile rather than silently never
    /// showing a dialog. Pinned by
    /// `aPlatformWindowWithoutPresentFileDialogDoesNotCompile`. **Migration**:
    /// a conformer outside this repository adds
    /// `func presentFileDialog(_: PlatformFileDialog) -> Bool { false }`.
    func presentFileDialog(_ dialog: PlatformFileDialog) -> Bool

    /// Shows `alert` natively and answers whether it did (ruling `SV-B`,
    /// `presentMenu`'s contract). `true`: the platform answers later with
    /// exactly one `InputEvent.alertResult` carrying `alert.token` — AppKit
    /// attaches an `NSAlert` sheet whose key equivalents are exactly the
    /// buttons' roles (`SV-J` item 1, `SV-X`). `false` — SDL, whose message box
    /// blocks in a nested loop — means "draw it yourself", and `Window` draws
    /// its in-window alert (`SV-J` item 2).
    ///
    /// **No default implementation** (`SV-B` item 1): pinned by
    /// `aPlatformWindowWithoutPresentAlertDoesNotCompile`. **Migration**: a
    /// conformer outside this repository adds
    /// `func presentAlert(_: PlatformAlert) -> Bool { false }`.
    func presentAlert(_ alert: PlatformAlert) -> Bool

    /// Ends the dialog or alert `token` names without an answer (ruling
    /// `SV-B`): AppKit ends the sheet and suppresses its completion. A platform
    /// that cannot close one — SDL3 has no call for its file dialogs (`SV-G`
    /// item 5) — does nothing, and the answer that eventually arrives is
    /// delivered as usual; `Window` has forgotten the token and runs nothing.
    ///
    /// **No default implementation** (`SV-B` item 1): pinned by
    /// `aPlatformWindowWithoutDismissPresentationDoesNotCompile`.
    /// **Migration**: a conformer outside this repository adds
    /// `func dismissPresentation(token: Int) {}`.
    func dismissPresentation(token: Int)

    /// Shows `preview` in the platform's Quick Look and answers whether it
    /// could (ruling `SV-BD`): opens it, or replaces what it shows when it is
    /// already open for this window. `false` — the default, SDL — makes
    /// `Window` write the `.quickLookPreview` binding `nil`. AppKit drives the
    /// shared `QLPreviewPanel`; what the user does there arrives as
    /// `InputEvent.quickLook`, never inside this call.
    ///
    /// **Defaulted** (`SV-BD`): a conformer that never previews needs nothing.
    func showQuickLook(_ preview: PlatformQuickLook) -> Bool

    /// Closes the preview `showQuickLook(_:)` opened, sending no event
    /// (ruling `SV-BD`). Defaulted: nothing to close.
    func hideQuickLook()

    /// Limits the window's content size, in window points (ruling `SV-M`):
    /// `nil` lifts that limit. A window whose content lies outside the new
    /// limits is resized into them by the platform, and the resize reaches
    /// `Window` through `onResize` — AppKit sets `contentMinSize`/
    /// `contentMaxSize` and resizes, SDL calls `SDL_SetWindowMinimumSize`/
    /// `SDL_SetWindowMaximumSize` (minimum rounded up, maximum down). `Window`
    /// calls it only when the effective limits change (`SV-L` item 4); the
    /// values are finite and non-negative, the maximum never below the
    /// minimum, an unbounded axis of a maximum `Float.greatestFiniteMagnitude`.
    ///
    /// **No default implementation** (`SV-B` item 1): pinned by
    /// `aPlatformWindowWithoutSetContentSizeLimitsDoesNotCompile`.
    /// **Migration**: a conformer outside this repository adds
    /// `func setContentSizeLimits(minimum: Size<Pixels>?, maximum: Size<Pixels>?) {}`.
    func setContentSizeLimits(minimum: Size<Pixels>?, maximum: Size<Pixels>?)

    /// Shows `toolbar` in the window's own toolbar and answers whether it did
    /// (ruling `MD-J` item 2). `true`: the platform shows it — AppKit builds a
    /// real `NSToolbar` of native controls, updated in place while the ids and
    /// kinds stay (probe `swiftui-toolbar.swift` `UP`), and answers each
    /// control with a queued `InputEvent.toolbarAction` naming the item's id;
    /// the window grows to keep its content size (`TB1`), so content layout
    /// does not move. `false`: it cannot (SDL), and `Window` draws the toolbar
    /// in the window itself. `nil` removes the toolbar. `Window` calls it only
    /// when the evaluated toolbar differs from the last one sent — never for a
    /// window that has had no `.toolbar` — and once with `nil` when the last
    /// one leaves.
    ///
    /// **No default implementation** (`CR-M`'s rule): a conformer that forgets
    /// it fails to compile rather than silently dropping every toolbar. Pinned
    /// by `setToolbarHasNoDefault`. **Migration**: a conformer outside this
    /// repository adds `func setToolbar(_: PlatformToolbar?) -> Bool { false }`.
    func setToolbar(_ toolbar: PlatformToolbar?) -> Bool

    /// Shows `style` as the pointer while it is over the window (ruling
    /// `CI-H` item 8). `Window` calls it only when the resolved style changes,
    /// and once more after the pointer re-enters (`CI-S`). AppKit sets the
    /// `NSCursor` at once while the pointer is inside the host view and
    /// answers every `cursorUpdate(with:)` with it; SDL sets a cached system
    /// cursor (`SDL_SetCursor`, process-global) and records the request.
    ///
    /// **No default implementation** (`CI-J` item 2, `EV-AB`'s reason): a
    /// conformer that forgets it fails to compile rather than silently never
    /// changing the pointer. Pinned by
    /// `aPlatformWindowWithoutSetPointerStyleDoesNotCompile`. **Migration**: a
    /// conformer outside this repository adds
    /// `func setPointerStyle(_ style: PlatformPointerStyle) {}`.
    func setPointerStyle(_ style: PlatformPointerStyle)

    /// Asks the system to open `url` — a link click's default action (ruling `LI-D`, divergence 150 retired) — and
    /// answers whether the request was made. AppKit: `NSWorkspace.open(_:)`; SDL: `SDL_OpenURL`. The string is an
    /// absolute URL as written in the link (any scheme, `mailto:` and custom ones included); a string with no
    /// scheme is refused (`false`). The headless window records it and answers `true` (`HT-X` 1).
    ///
    /// **No default implementation** (`LI-D`, `CI-J`'s reason): a conformer that forgets it fails to compile rather
    /// than silently never opening a link. Pinned by `aPlatformWindowWithoutOpenURLDoesNotCompile`.
    /// **Migration**: a conformer outside this repository adds `func openURL(_ url: String) -> Bool { false }`.
    func openURL(_ url: String) -> Bool

    /// Brings this window in front of the application's other windows and makes it the key window,
    /// restoring it first if it is minimised (ruling `WA-A`). `Window.makeKeyAndOrderFront()` calls it.
    /// AppKit: `deminiaturize(_:)` when miniaturised, then `makeKeyAndOrderFront(_:)`; SDL: `SDL_RaiseWindow`
    /// (which restores a minimised window). It does not activate the application (``Platform/activate()``).
    ///
    /// **No default implementation** (`WA-A`): a conformer that forgets it fails to compile.
    /// **Migration**: a conformer outside this repository adds `func orderFrontAndMakeKey() {}`.
    func orderFrontAndMakeKey()

    /// Pausing lets an idle window permit display downclocking (spec 4.4).
    func setDisplayLinkPaused(_ paused: Bool)

    // MARK: App shell (rulings `AS-B`, `AS-D`, `AS-E`, `AS-H`, `AS-J`)
    //
    // **No default implementation, for any of the seven** (`MD-J`/`CR-M`'s
    // rule): a conformer that forgets one fails to compile rather than
    // silently closing unasked, dropping the marker or the title-bar style.
    // Pinned by `aPlatformWindowWithoutEachAppShellRequirementDoesNotCompile`.
    // **Migration** (`docs/migration.md`): a conformer outside this repository
    // adds `var onCloseRequest: (() -> Bool)?` (asked before a user's close),
    // `func close()` (closing, then `onClose` once),
    // `func setDocumentEdited(_: Bool) {}`, `func setRepresentedFilePath(_: String?) {}`,
    // `func setTitleBarStyle(_: PlatformTitleBarStyle) -> Bool { false }`,
    // `var titleBarInsets: Edges<Pixels> { Edges(all: Pixels(0)) }` and
    // `func performTitleBarPress(clickCount: Int) -> Bool { false }`.

    /// Asked before a **user's** close goes ahead (ruling `AS-B` item 5) — the
    /// title bar's close button, ⌘W (`performClose:`), the window manager's
    /// close (SDL's `SDL_EVENT_WINDOW_CLOSE_REQUESTED`, Alt-F4). `nil` or
    /// `true`: the window closes and ``onClose`` follows once; `false`: it stays
    /// open and nothing fires. Never asked by ``close()``. AppKit answers
    /// `windowShouldClose(_:)` with it; SDL asks it in its event dispatch.
    /// `Window` installs it and turns a `.later` answer into `false` plus its
    /// own pending request — no platform has a window-level "later".
    var onCloseRequest: (() -> Bool)? { get set }

    /// Closes the window **without asking** ``onCloseRequest`` (ruling `AS-B`
    /// item 5) — AppKit's `NSWindow.close()`; SDL hides the window and removes
    /// it from the platform. ``onClose`` fires exactly once, from this call or
    /// the platform's own close, never twice; a second `close()` does nothing.
    func close()

    /// Shows or clears the edited marker (ruling `AS-D` item 5): AppKit's
    /// `NSWindow.isDocumentEdited`, the dot in the close button. `Window`
    /// calls it only when the value changes. SDL records it and changes
    /// nothing — the title is never altered behind the app's back.
    func setDocumentEdited(_ edited: Bool)

    /// The file the window represents, as a path, or `nil` for none (ruling
    /// `AS-D` item 5): AppKit's `NSWindow.representedURL` (the title's proxy
    /// icon and its path menu); it never changes the title (probe `N3`).
    /// `Window` calls it only when the value changes. SDL records it.
    func setRepresentedFilePath(_ path: String?)

    /// Applies a title-bar style and answers whether it did (ruling `AS-E`
    /// item 5). `.hidden` on AppKit sets SwiftUI's flags for
    /// `.windowStyle(.hiddenTitleBar)` (probe `H0`): `.fullSizeContentView`, a
    /// transparent title bar and a hidden title; the window keeps its frame,
    /// so the content grows under the bar and reports it through
    /// ``onResize``. `.standard` restores all three. SDL makes the window
    /// borderless (`SDL_SetWindowBordered`) and answers `true` (`CW-B`); where
    /// it cannot (a fullscreen window) it answers `false` and keeps its system
    /// decoration.
    func setTitleBarStyle(_ style: PlatformTitleBarStyle) -> Bool

    /// How far the title bar overlaps the content, in window points (ruling
    /// `AS-E` item 4): under the hidden style on AppKit `top` is the band's
    /// height (`frame − contentLayoutRect`) and `left` the zoom button's right
    /// edge; `right` and `bottom` are zero. All zero under the standard style,
    /// whenever the band has no height (full screen). SDL answers the hidden
    /// style's band, 32 points, plus the edge of the cluster of window buttons
    /// `Window` draws — 138 on the right, 70 on the left under macOS (`CW-D`);
    /// `Window` zeroes the cluster side while `drawsWindowControls` is off. A change of
    /// the band with no change of size (a toolbar arriving) is reported
    /// through ``onResize``. `Window` reads it at each build.
    var titleBarInsets: Edges<Pixels> { get }

    /// Performs what a press in an empty stretch of the title bar would —
    /// with `clickCount` 1 the window drag, with 2 the system's title-bar
    /// double-click action (zoom, minimise or nothing) — and answers whether
    /// it acted (ruling `AS-J` item 2). `Window` calls it only from inside its
    /// `onInput` handling of a primary press that no stage claimed, in the
    /// band of a hidden title bar. AppKit acts only while its host view is
    /// dispatching that mouse-down (the drag needs the event), else answers
    /// `false`; any other `clickCount` answers `false`. SDL records it and
    /// answers `false` (its system title bar drags itself).
    func performTitleBarPress(clickCount: Int) -> Bool

    /// Asks for an app-chosen title-bar band and window-button inset under the hidden style, and answers
    /// whether the platform honours it (ruling `AS-R`, MetalUI-only: SwiftUI has no spelling). `height` is the
    /// band's height in points and `controlsLeading` the window buttons' left edge; `nil` keeps the system
    /// value of that field, `(nil, nil)` clears both. **`Window` calls it only while the hidden style is
    /// applied and only when the pair changes**, and clears it before the standard style; a conformer that
    /// is asked while its style is standard stores the pair and shows it from the next hidden style.
    /// ``titleBarInsets`` then reports `top` as `height` and `left` as the buttons' moved right edge.
    ///
    /// AppKit centres the three buttons vertically in the band and moves them to the inset by repositioning
    /// the title-bar container view and the buttons (what Electron's `trafficLightPosition` does; it relies
    /// on `standardWindowButton(_:).superview.superview` being the container) and keeps them there across
    /// resize, key changes, a toolbar and full screen (`AS-R`). SDL draws its own buttons: `top` follows
    /// `height`, and under macOS the drawn cluster is centred in the band at the inset; the right-hand
    /// cluster of Windows and Linux ignores `controlsLeading`. A platform that cannot answers `false` and
    /// keeps the system band.
    ///
    /// **Migration** (`docs/migration.md`): a conformer outside this repository adds
    /// `func setTitleBarMetrics(height: Float?, controlsLeading: Float?) -> Bool { false }`.
    func setTitleBarMetrics(height: Float?, controlsLeading: Float?) -> Bool

    /// Shows `backdrop` behind the window's content, answering whether the platform did (ruling `WB-A`,
    /// `.containerBackground(_:for: .window)`): `.material` is the compositor's behind-window blur of the
    /// desktop, `.color` the window's background colour (translucent when its alpha is below 1), `.none`
    /// removes whatever was set and restores the window's own opaque background. `Window` sends only a
    /// change, and sends nothing for a window that never set one.
    ///
    /// `true` means the platform draws the backdrop; `false` means it cannot, and `Window` fills the
    /// window's whole content with the opaque tint itself (`WB-C`; SDL answers `false`, divergence 241).
    /// AppKit puts a behind-window `NSVisualEffectView` under the content and makes the window non-opaque.
    ///
    /// **Migration** (`docs/migration.md`): a requirement with a default — a conformer outside this
    /// repository changes nothing and gets the `false` answer.
    func setWindowBackdrop(_ backdrop: WindowBackdrop) -> Bool

    // **Migration** (`WD-E`, `docs/migration.md`): a conformer outside this
    // repository adds `func performWindowDrag() -> Bool { false }`.

    /// Moves the window with the pointer for the press now in progress; `true`
    /// when the platform did (ruling `WD-E`). `Window` calls it only from
    /// inside its `onInput` handling of the mouse-dragged whose press formed an
    /// arena in which a `WindowDragGesture` won, and ends the press whatever
    /// the answer (`WD-D`). AppKit acts only while its host view is dispatching
    /// that press's mouse-dragged, with the press's mouse-down event, else
    /// answers `false`. SDL records it and answers `false` (its system title
    /// bar drags itself, `WD-F`); the headless window records it and answers
    /// its option.
    func performWindowDrag() -> Bool

    // **Migration** (`AE-D`, `docs/migration.md`): a conformer outside this repository adds
    // `func setSubtitle(_ subtitle: String) {}` and `func setDismissEnabled(_ enabled: Bool) {}`.
    // **No default for either** (`HT-X` 1's rule): a conformer that forgets one fails to compile
    // rather than silently showing no subtitle or leaving a window the app asked to keep open closable.

    /// Sets the window's subtitle, `""` for none (ruling `AE-D`; SwiftUI's `navigationSubtitle(_:)`, which on
    /// macOS is the line under the title in the title bar, `N8`). `Window` calls it only when the effective
    /// subtitle changes. AppKit sets `NSWindow.subtitle`. SDL has no subtitle and records the call: the title is
    /// never altered behind the app's back (`AS-D` item 5's rule for the edited marker).
    func setSubtitle(_ subtitle: String)

    /// Allows or forbids the user dismissing the window (ruling `AE-D`; SwiftUI's
    /// `windowDismissBehavior(.disabled)`, probe `D0`): `false` removes `.closable` from AppKit's style mask,
    /// which disables the close button, greys ⌘W's Close item and makes `performClose(_:)` close nothing.
    /// `Window` calls it only on change and, whatever the platform does, itself refuses the user's close
    /// (`onCloseRequest` answers `false`) while it is `false`; it never gates ``close()`` or the termination
    /// walk. SDL records the call: its system title bar's close button cannot be disabled, and the request the
    /// button raises is refused by `Window` (the drawn buttons' close does nothing).
    func setDismissEnabled(_ enabled: Bool)

    // **Migration** (`CW-F`, `docs/migration.md`): a conformer outside this repository adds
    // `func setWindowDragRegions(_ regions: [Bounds<Pixels>]) -> Bool { false }`,
    // `func performWindowAction(_ action: PlatformWindowAction) -> Bool { false }`,
    // `var hasNativeWindowControls: Bool { true }` and `var isZoomed: Bool { false }` — AppKit's
    // answers. **No default for any of the four** (`HT-X` 1's rule): a conformer that forgets one
    // fails to compile rather than silently drawing no window buttons.

    /// Tells the platform where a press moves the window (ruling `CW-E`, `CW-F`) and answers whether it
    /// uses them. `regions` are disjoint rects in window points (the unit of every `PlatformWindow`
    /// position, `CW-M` 1), at most ``ChromeHitSnapshot/maximumRegions``, in reading order: the unclaimed
    /// title-bar band and `WindowDragGesture` handles, minus everything that needs the pointer. A platform
    /// that answers `true` makes a press inside them move the window **before** `Window` sees it
    /// (divergence 425); one that answers `false` — AppKit, which drags from `performDrag(with:)` — is
    /// asked once, with `[]`, and never computed for again. SDL installs `SDL_SetWindowHitTest` over a
    /// snapshot (`CW-H`).
    func setWindowDragRegions(_ regions: [Bounds<Pixels>]) -> Bool

    /// Minimises the window or toggles its zoom (maximise or restore) and answers whether the platform did
    /// (ruling `CW-F`). AppKit's `miniaturize(_:)` and `zoom(_:)`; SDL's minimise and maximise/restore.
    /// `Window.minimize()`, `Window.toggleZoom()` and the drawn buttons call it.
    func performWindowAction(_ action: PlatformWindowAction) -> Bool

    /// Whether the platform shows its own close, minimise and zoom buttons under the hidden title-bar style
    /// (ruling `CW-C`, `CW-F`): `true` on AppKit (the traffic lights stay), `false` on SDL, where `Window`
    /// draws a three-button strip unless the app turns it off (`Window.drawsWindowControls`).
    var hasNativeWindowControls: Bool { get }

    /// Whether the window is zoomed (maximised) now (ruling `CW-F`): AppKit's `isZoomed`, SDL's maximised
    /// flag. `Window.isZoomed` reads it; the drawn zoom button shows "Restore" while it is `true`.
    var isZoomed: Bool { get }
}

/// A window action a platform can perform on request (ruling `CW-F`): the two system-button verbs that are
/// not a close (which goes through `Window.performClose()` and its veto, `AS-B`).
public enum PlatformWindowAction: Sendable, Equatable {
    /// Minimise (AppKit: miniaturise; SDL: `SDL_MinimizeWindow`).
    case minimize
    /// Maximise a normal window, restore a zoomed one.
    case toggleZoom
}

/// A windowing platform: opens windows and runs the event loop. Conformers:
/// `AppKitPlatform` and `Backends/SDL`'s `SDLPlatform` (`XP-B`).
@MainActor
public protocol Platform: AnyObject {
    func openWindow(title: String, size: Size<Pixels>) throws -> any PlatformWindow

    /// Opens a window already showing `titleBarStyle` (ruling `AS-T`): a
    /// platform whose title-bar flags cost a visible, blocking frame change
    /// once the window is on screen builds the window with them. The default
    /// opens a standard window; `setTitleBarStyle(_:)` then makes the change.
    func openWindow(title: String, size: Size<Pixels>,
                    titleBarStyle: PlatformTitleBarStyle) throws -> any PlatformWindow
    func run()

    /// Shows `images` as the application's icon (ruling `AI-B`) — on AppKit
    /// the Dock's, on SDL every window's, including windows opened later.
    /// `App.icon` is the only caller and guarantees the contract: ordered
    /// smallest area first, no two images of one `width × height`, and `[]`
    /// meaning "restore the platform's own icon as far as it can". Best effort:
    /// a platform that cannot apply an icon does not report it (`AI-D`).
    ///
    /// **No default implementation** (`AB-R`/`EV-AB`/`DN-C`'s reason): a
    /// conformer that forgets it fails to compile rather than silently showing
    /// the generic icon. Pinned by
    /// `aPlatformWithoutSetApplicationIconDoesNotCompile`. **Migration**: a
    /// conformer outside this repository adds
    /// `func setApplicationIcon(_: [ImageTexture]) {}`.
    func setApplicationIcon(_ images: [ImageTexture])

    /// Installs the application's menu bar (rulings `MN-I`, `SG-A`) and
    /// answers whether the platform shows it: `true` when it does — AppKit
    /// builds `NSApp.mainMenu` from `menuBar.content()`, rebuilding a menu
    /// each time it opens, and runs a chosen command item through
    /// `menuBar.perform` — `false` when it cannot, and MetalUI draws the bar
    /// inside every window of an app that declared `commands` (SDL: SDL3 has
    /// no menu-bar API; it still records the bar). A command's shortcut works
    /// through `Window` either way (`MN-J`). `App` calls it once at init and
    /// again from `App.commands(content:)`; a later call replaces the bar.
    ///
    /// **No default implementation** (`AB-R`/`EV-AB`/`DN-C`'s reason): a
    /// conformer that forgets it fails to compile rather than silently showing
    /// no menu bar. Pinned by `aPlatformWithoutSetMenuBarDoesNotCompile` and,
    /// for the answer, `aPlatformWhoseSetMenuBarReturnsNothingDoesNotConform`.
    /// **Migration** (`SG-A` item 1): a conformer outside this repository
    /// changes `func setMenuBar(_: PlatformMenuBar) {}` to
    /// `func setMenuBar(_: PlatformMenuBar) -> Bool { false }` — or `true` if
    /// it shows a bar itself.
    func setMenuBar(_ menuBar: PlatformMenuBar) -> Bool

    // MARK: App shell (rulings `AS-C`, `AS-G`, `AS-H`)
    //
    // **No default implementation, for any of the four** (`MD-J`/`CR-M`'s
    // rule): a conformer that forgets one fails to compile rather than
    // silently quitting unasked or dropping documents. Pinned by
    // `aPlatformWithoutEachAppShellRequirementDoesNotCompile`. **Migration**
    // (`docs/migration.md`): a conformer outside this repository adds
    // `var onTerminateRequest: (() -> CloseRequestReply)?` (asked before
    // ending), `func replyToTerminateRequest(_: Bool)` (ending on `true` when
    // a request is pending), `func terminate()` (ending) and
    // `var onOpenURLs: (([String]) -> Void)?`.

    /// Asked before a termination the **platform** starts goes ahead (ruling
    /// `AS-C` item 6) — ⌘Q and the application menu's Quit, a logout or
    /// shutdown (AppKit's `applicationShouldTerminate(_:)`), SDL's
    /// `SDL_EVENT_QUIT` (⌘Q under SDL's Cocoa backend, SIGINT, a desktop's
    /// session end). `nil` answers `.now`. `.cancel` keeps the application
    /// running; `.later` keeps it running until
    /// ``replyToTerminateRequest(_:)``. `App` installs it.
    var onTerminateRequest: (() -> CloseRequestReply)? { get set }

    /// Answers the termination request this platform asked that got `.later`
    /// (ruling `AS-C` item 6): `true` ends the application, `false` keeps it
    /// running. With no request pending it does nothing. AppKit calls
    /// `NSApp.reply(toApplicationShouldTerminate:)`; SDL stops its loop.
    func replyToTerminateRequest(_ shouldTerminate: Bool)

    /// Ends the application's event loop now, **asking nobody** (ruling
    /// `AS-C` item 6) — `App` calls it once it has approved a termination
    /// itself (the last window's close, `App.terminate()`). AppKit calls
    /// `NSApp.terminate(nil)`, whose `applicationShouldTerminate(_:)` then
    /// answers `.terminateNow` unasked; SDL stops its loop.
    func terminate()

    /// Brings the application to the foreground (ruling `WA-A`), as a user clicking its Dock icon would:
    /// AppKit calls `NSRunningApplication.current.activate(options:)` (`activate(ignoringOtherApps:)`);
    /// SDL has no application-level call and raises its key (else lowest-id) window. `App.activate()` calls it.
    /// **No default implementation**; **migration**: add `func activate() {}`.
    func activate()

    /// Receives documents and URLs the system asks the application to open
    /// (ruling `AS-G` item 4), as absolute URL strings, one call per batch.
    /// AppKit: `application(_:open:)` — a Finder double-click, `open -a`, a
    /// drop on the Dock icon, Open Recent, a URL scheme. SDL: files and URLs
    /// SDL reports with no window (`SDL_EVENT_DROP_FILE` on window 0 — its
    /// Cocoa backend's `openFile:` and URL events). URLs that arrive before a
    /// handler is set are **parked** and delivered, once, on assignment.
    var onOpenURLs: (([String]) -> Void)? { get set }

    /// Sets how the application takes part in the desktop (ruling `AS-W`):
    /// ``AppActivationPolicy/regular`` a Dock icon and a menu bar,
    /// ``AppActivationPolicy/accessory`` neither but windows allowed,
    /// ``AppActivationPolicy/prohibited`` no windows at all. Called by
    /// `App.activationPolicy` on every assignment, before or after
    /// ``run()``; a platform applies it at once once running and otherwise
    /// at launch. AppKit calls `NSApplication.setActivationPolicy(_:)`; it
    /// calls `activate` for no policy. **Default**: nothing (SDL has no such
    /// notion), so a conformer outside this repository compiles unchanged.
    func setActivationPolicy(_ policy: AppActivationPolicy)

    /// Called when the system asks a running application to reopen (ruling
    /// `AS-W`): a Dock-icon click, a Finder open or `open -a` of the running
    /// app — AppKit's `applicationShouldHandleReopen(_:hasVisibleWindows:)`,
    /// with its flag. **Default**: never called and assigning stores nothing
    /// (SDL reports no such event), so a conformer outside this repository
    /// compiles unchanged.
    var onReopen: ((_ hasVisibleWindows: Bool) -> Void)? { get set }

    /// Whether the platform's own event loop ends when its last window has
    /// closed (ruling `AS-X`). Set by `App.terminatesAfterLastWindowClosed`
    /// on every assignment. `true` is today's behaviour; `false` keeps the
    /// loop waiting with no window, still ended by ``terminate()`` and the
    /// termination request. AppKit's loop never ends by itself (the delegate
    /// does not answer `applicationShouldTerminateAfterLastWindowClosed`, so
    /// AppKit's `false` stands) and ignores the value; SDL's loop reads it.
    /// **Default**: stores nothing and reads `false`, so a conformer outside
    /// this repository compiles unchanged.
    var keepsRunningWithoutWindows: Bool { get set }
}

/// How an application takes part in the desktop (ruling `AS-W`), mirroring
/// AppKit's `NSApplication.ActivationPolicy`. Used by `App.activationPolicy`.
/// **MetalUI-only**: SwiftUI has no such API (an app calls
/// `NSApp.setActivationPolicy` or declares `LSUIElement`).
public enum AppActivationPolicy: Sendable, Equatable {
    /// An ordinary application: a Dock icon, a menu bar, windows. The default.
    case regular
    /// No Dock icon and no menu bar, but windows may open and take focus: an
    /// agent or a background service with a window on demand.
    case accessory
    /// No Dock icon, no menu bar and no windows: an application that cannot
    /// be activated.
    case prohibited
}

extension Platform {
    /// The default: nothing to apply (`AS-W`).
    public func setActivationPolicy(_ policy: AppActivationPolicy) {}

    /// The default: no reopen event exists, so a handler is dropped (`AS-W`).
    public var onReopen: ((_ hasVisibleWindows: Bool) -> Void)? {
        get { nil }
        set { _ = newValue }
    }

    /// The default: the loop's end is the platform's own (`AS-X`).
    public var keepsRunningWithoutWindows: Bool {
        get { false }
        set { _ = newValue }
    }
}

/// Why a platform could not open a window.
public enum PlatformError: Error, CustomStringConvertible {
    case windowCreationFailed
    public var description: String { "could not create a platform window" }
}

/// What a window's frames are drawn with (ruling RS-A): one scene and the
/// glyph atlas it samples, into the window's drawable. `Window` calls
/// ``beginFrame()`` before building a frame — it needs the scale factor the
/// frame will be drawn at — and ``finishFrame(scene:atlas:surfaces:)`` after.
@MainActor
public protocol WindowRenderer: AnyObject {
    /// Acquires the next drawable and returns its device scale factor, or
    /// `nil` when none is available this tick; the window stays dirty and
    /// retries, and ``finishFrame(scene:atlas:surfaces:)`` is not called.
    func beginFrame() -> Float?

    /// Uploads `atlas` if it changed, runs the frame's app-owned GPU
    /// `surfaces` (MetalView, ruling `MV-F`), draws `scene` into the drawable
    /// ``beginFrame()`` acquired, and presents it. `false` means the frame was
    /// not drawn; the window stays dirty and retries.
    ///
    /// `surfaces` are the frame's **app surfaces' draw requests**, in paint
    /// order — not the renderer's drawable (`MV-L`'s rejected finding). Each is
    /// resolved against the renderer's own per-window `SurfaceTargetTable`
    /// (`MV-E`) and drawn, on the main actor, into the frame's command buffer
    /// **before** the scene is encoded, so the app's pass completes before
    /// the composite samples it (`MV-F` item 3).
    ///
    /// **No default implementation** (`MV-F` item 1, `EV-AB`'s reason): a
    /// renderer that forgets surfaces fails to compile rather than drawing a
    /// blank viewport. Pinned by
    /// `aWindowRendererWithoutTheSurfacesFinishFrameDoesNotCompile`.
    /// **Migration** (`MV-K` item 3): an external conformer adds the
    /// parameter; one with no surface support may ignore it and composites
    /// nothing for surface runs.
    func finishFrame(scene: Scene, atlas: GlyphAtlas, surfaces: [SurfaceDrawRequest]) -> Bool

    /// Asks the renderer to report when each frame it finishes reaches the screen (ruling `FP-F`), for
    /// `FrameTiming`. `nil` stops reporting. Installing an observer restarts the count: `frameToken` is the
    /// 0-based number of frames ``finishFrame(scene:atlas:surfaces:)`` has finished (answered `true`) **since the
    /// observer was installed**. `presentedAt` is nanoseconds on `DispatchTime.now().uptimeNanoseconds`'s clock,
    /// or `nil` when the frame was dropped without being shown.
    ///
    /// The observer runs on the main actor, never inside `finishFrame`, once per frame, usually a frame or two
    /// after the frame was committed.
    ///
    /// **Defaulted, and the default reports nothing** (`FP-F`): a renderer with no presentation callback (SDL_GPU,
    /// which exposes none) keeps `FrameTiming/presented` `nil`, which is the honest answer; a third-party
    /// conformer compiles unchanged.
    func setPresentationObserver(_ observer: (@MainActor @Sendable (_ frameToken: UInt64, _ presentedAt: UInt64?) -> Void)?)

    /// Asks the renderer to report each frame's GPU execution time (ruling `FP-P`), for `FrameTiming`. `nil` stops
    /// reporting and installs nothing on later frames: a renderer adds no completion handler while no observer is
    /// set. `frameToken` counts as in ``setPresentationObserver(_:)`` (0-based, frames finished since installation);
    /// `gpuNanos` is the frame's GPU time in nanoseconds (Metal: its command buffer's `gpuEndTime - gpuStartTime`),
    /// or `nil` when the GPU failed it. The observer runs on the main actor, after the frame was committed,
    /// before or after its presentation report.
    ///
    /// Answers whether this renderer reports GPU times at all. **Defaulted to `false`, installing nothing** (`FP-P`):
    /// SDL_GPU and a third-party conformer keep `FrameTimingSample/gpuNanos` `nil` and compile unchanged.
    @discardableResult
    func setGPUTimeObserver(_ observer: (@MainActor @Sendable (_ frameToken: UInt64, _ gpuNanos: UInt64?) -> Void)?) -> Bool

    /// How many times ``beginFrame()`` answered `nil` **because the GPU had too many frames in flight** (`FP-X`), ever: it
    /// declined to wait for a drawable rather than block the main thread in `nextDrawable()`, and the window stays dirty and
    /// retries on the next tick. ``FrameTimingSample/drawableSkips`` is this counter's change between recorded frames.
    /// **Defaulted to 0** (`FP-X`): SDL and a third-party conformer never skip for backpressure and compile unchanged.
    var drawableSkips: UInt64 { get }
}

extension WindowRenderer {
    /// Never skips for backpressure (`FP-X`).
    public var drawableSkips: UInt64 { 0 }

    /// Reports no GPU times (`FP-P`).
    @discardableResult
    public func setGPUTimeObserver(
        _ observer: (@MainActor @Sendable (_ frameToken: UInt64, _ gpuNanos: UInt64?) -> Void)?) -> Bool { false }

    /// Reports no presentation times (`FP-F`).
    public func setPresentationObserver(
        _ observer: (@MainActor @Sendable (_ frameToken: UInt64, _ presentedAt: UInt64?) -> Void)?) {}

    /// A frame with no app surfaces — so every existing **caller** compiles
    /// (`MV-F` item 1).
    public func finishFrame(scene: Scene, atlas: GlyphAtlas) -> Bool {
        finishFrame(scene: scene, atlas: atlas, surfaces: [])
    }
}

// MARK: - Window backdrop (`WB-A`)

/// The material level of a ``WindowBackdrop/material(_:)``: SwiftUI's `Material` levels, by name.
public enum WindowBackdropMaterial: Sendable, Hashable {
    case ultraThin, thin, regular, thick, ultraThick, bar
}

/// What shows behind a window's content (ruling `WB-A`; `PlatformWindow.setWindowBackdrop(_:)`).
public enum WindowBackdrop: Sendable, Hashable {
    /// Nothing: the window's own opaque background.
    case none
    /// The compositor's blur of what lies behind the window, in a material level.
    case material(WindowBackdropMaterial)
    /// A flat window background colour: gamma-encoded sRGB components, alpha below 1 shows the desktop unblurred.
    case color(red: Float, green: Float, blue: Float, alpha: Float)
}

/// Where an application's scene is in its life (ruling `UK-C`): in the foreground and taking input, in the
/// foreground without input (a call, the app switcher), or not on screen.
public enum PlatformScenePhase: Sendable {
    /// In the foreground and taking input.
    case active
    /// In the foreground, not taking input.
    case inactive
    /// Not on screen: the window draws no frame.
    case background
}

extension Platform {
    /// The default of ``openWindow(title:size:titleBarStyle:)`` (ruling `AS-T`): a standard window; the
    /// style is then applied with ``PlatformWindow/setTitleBarStyle(_:)``.
    public func openWindow(title: String, size: Size<Pixels>,
                           titleBarStyle: PlatformTitleBarStyle) throws -> any PlatformWindow {
        try openWindow(title: title, size: size)
    }
}

extension PlatformWindow {
    /// The default: nothing to do (`TRM-X`).
    public func setRawOptionKeys(_ raw: Bool) {}

    /// The default: nothing to do (`TRM-BM`).
    public func setRawKeypadKeys(_ raw: Bool) {}

    /// The default: nothing to do (`SCF-B`).
    public func setSecureTextInput(_ secure: Bool) {}

    /// The default: the platform cannot show a backdrop (`WB-C`).
    public func setWindowBackdrop(_ backdrop: WindowBackdrop) -> Bool { false }

    /// The default: `.active`, a desktop window being always in the foreground (`UK-C`).
    public var scenePhase: PlatformScenePhase { .active }

    /// The default: never reports, and ignores the handler (`UK-C`).
    public var onScenePhaseChange: ((PlatformScenePhase) -> Void)? {
        get { nil }
        set { _ = newValue }
    }

    /// The default: a desktop window (`UC-A`).
    public var interfaceTraits: PlatformInterfaceTraits { .desktop }

    /// The default: never reports, and ignores the handler (`UC-A`).
    public var onInterfaceTraitsChange: ((PlatformInterfaceTraits) -> Void)? {
        get { nil }
        set { _ = newValue }
    }

    /// The default: no inset (`UK-H`).
    public var safeAreaInsets: Edges<Pixels> { Edges(all: Pixels(0)) }

    /// The default: never reports, and ignores the handler (`UK-H`).
    public var onSafeAreaInsetsChange: ((Edges<Pixels>) -> Void)? {
        get { nil }
        set { _ = newValue }
    }
}
