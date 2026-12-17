#if canImport(MetalUIAppKit)
import AppKit
import Metal
import MetalUIAppKit
#endif
#if canImport(MetalUIUIKit)
import Metal
import MetalUIUIKit
#endif

// MetalUI is the umbrella module: a client writes `import MetalUI` and gets the
// geometry, unit and colour types its elements must name, the `Style` values
// its modifiers write, the `Scene` its paint fills, and — since the window grew
// an `onInput` hook — the `InputEvent` that hook is handed.
@_exported import MetalUICodeBuffer
@_exported import MetalUIMarkdown
@_exported import MetalUICore
@_exported import MetalUILayout
@_exported import MetalUIPlatform
@_exported import MetalUIPrimitives
@_exported import MetalUITextSystem
#if canImport(MetalUIRender)
@_exported import MetalUIRender
#endif

/// Why an `App` could not be created.
public enum AppError: Error, CustomStringConvertible {
    case noMetalDevice
    public var description: String { "no Metal device is available on this system" }
}

/// An application: one platform, its windows, and the text engine every
/// window draws with (ruling XP-B). On macOS the default is AppKit with Metal
/// and CoreText; anywhere, ``init(platform:textSystem:)`` takes any
/// `Platform` — `Backends/SDL`'s `SDLPlatform` on Linux and Windows — and a
/// `TextSystem`, which a non-Apple build must supply (it has no CoreText).
@MainActor
public final class App {
    let platform: any Platform
    /// The open windows, in open order; a window leaves when it closes
    /// (ruling `AS-C` item 5).
    var windows: [Window] = []
    /// The app shell's state (rulings `AS-C`, `AS-G`, `AS-K`): `AppShell.swift`.
    var shell = AppShellState()
    /// Makes each window's text engine (ruling TS-A); `nil` is CoreText.
    private let makeTextSystem: (@MainActor () -> any TextSystem)?
    /// Whether this app's platform draws a key at an idle window at once by default (`FP-M`): AppKit, yes.
    /// `METALUI_IMMEDIATE_INPUT` overrides it. Package-only.
    package private(set) var platformDrawsImmediately = false
    /// The menu bar's commands, `nil` until `commands(content:)` (ruling
    /// `MN-I`); re-evaluated whenever the bar's content is needed.
    var commandsContent: (@MainActor () -> any Commands)?
    /// The command items' actions from the bar's last evaluation, by item id —
    /// what `PlatformMenuBar.perform` runs (spec §3.6).
    var menuBarActions: [Int: @MainActor () -> Void] = [:]
    /// Whether the platform declined the menu bar at its last install, so the
    /// app's windows draw it while it declares commands (ruling `SG-A` item 2).
    var menuBarIsDrawn = false
    /// What a `@FocusedValue` in the commands' content reads during a bar evaluation: the key
    /// window's focused values, resolved at the first read (`FCV-E`).
    lazy var focusedValuesScope = FocusedValuesScope { [weak self] in self?.keyWindowFocusedValues() ?? FocusedValues() }
    /// The drawn bar's command actions from its last evaluation at an open,
    /// by item id (`SG-A` item 8).
    var drawnMenuBarActions: [Int: @MainActor () -> Void] = [:]

    #if canImport(MetalUIAppKit)
    /// The Metal device the AppKit platform draws with; `nil` for an app on
    /// another platform.
    public let device: (any MTLDevice)?

    /// An app on the system default Metal device with AppKit and CoreText;
    /// throws `AppError.noMetalDevice` when the system has no Metal device.
    public convenience init() throws {
        // `FP-V`: Metal's device and pipelines are built on a background
        // thread while this one pays for `NSApplication.shared`.
        let job = BackgroundPipelines { () throws -> (any MTLDevice, RendererPipelines) in
            guard let device = MTLCreateSystemDefaultDevice() else { throw AppError.noMetalDevice }
            return (device, try Renderer.makePipelines(device: device))
        }
        AppKitPlatform.prepareApplication()
        let (device, pipelines) = try job.join()
        try self.init(device: device, pipelines: pipelines, textSystem: nil)
    }

    /// - Parameter textSystem: makes the text engine every window of this app
    ///   measures and draws through — once per window, since each keeps its
    ///   own caches. `nil` (the default) is CoreText; a `PortableTextSystem`
    ///   draws with HarfBuzz, FreeType and libunibreak instead, the path a
    ///   non-Apple platform takes.
    public convenience init(device: any MTLDevice, textSystem: (@MainActor () -> any TextSystem)? = nil) throws {
        let job = BackgroundPipelines { try Renderer.makePipelines(device: device) }
        AppKitPlatform.prepareApplication()
        try self.init(device: device, pipelines: try job.join(), textSystem: textSystem)
    }

    package init(device: any MTLDevice, pipelines: RendererPipelines,
                 textSystem: (@MainActor () -> any TextSystem)?) throws {
        self.device = device
        self.makeTextSystem = textSystem
        self.platform = AppKitPlatform(renderer: try Renderer(device: device, pipelines: pipelines))
        self.platformDrawsImmediately = true   // `FP-M`: AppKit draws a key at an idle window at once
        installMenuBar()   // MN-I item 4: every app has the default bar
        installShellHandlers()   // AS-C item 6, AS-G item 4
    }

    /// An app on `platform` — the SDL platform on macOS too — drawing text
    /// with `textSystem` (`nil`: CoreText).
    public init(platform: any Platform, textSystem: (@MainActor () -> any TextSystem)? = nil) {
        self.device = nil
        self.makeTextSystem = textSystem
        self.platform = platform
        installMenuBar()   // MN-I item 4
        installShellHandlers()   // AS-C item 6, AS-G item 4
    }
    #elseif canImport(MetalUIUIKit)
    /// An app on the system default Metal device with UIKit and CoreText;
    /// throws `AppError.noMetalDevice` when the system has no Metal device.
    public convenience init() throws {
        // `FP-V`, as on macOS: Metal's device and pipelines are built on a background thread.
        let job = BackgroundPipelines { () throws -> (any MTLDevice, RendererPipelines) in
            guard let device = MTLCreateSystemDefaultDevice() else { throw AppError.noMetalDevice }
            return (device, try Renderer.makePipelines(device: device))
        }
        let (device, pipelines) = try job.join()
        self.init(platform: UIKitPlatform(renderer: try Renderer(device: device, pipelines: pipelines)),
                  textSystem: nil)
    }

    /// An app on `platform` drawing text with `textSystem` (`nil`: CoreText).
    public init(platform: any Platform, textSystem: (@MainActor () -> any TextSystem)? = nil) {
        self.makeTextSystem = textSystem
        self.platform = platform
        installMenuBar()
        installShellHandlers()
    }
    #else
    /// An app on `platform` — `Backends/SDL`'s `SDLPlatform` — drawing text
    /// with `textSystem`, which is required here: there is no CoreText to fall
    /// back on (ruling XP-B).
    public init(platform: any Platform, textSystem: @escaping @MainActor () -> any TextSystem) {
        self.makeTextSystem = textSystem
        self.platform = platform
        installMenuBar()   // MN-I item 4
        installShellHandlers()   // AS-C item 6, AS-G item 4
    }
    #endif

    /// The focused values of the key window — the first window whose platform reports it key — or none
    /// while no window is (`FCV-A`, `FCV-F`).
    func keyWindowFocusedValues() -> FocusedValues {
        windows.first { $0.controlActiveState == .key }?.focusedValues ?? FocusedValues()
    }

    /// Opens a window whose content is one root element, rebuilt every frame.
    ///
    /// `content` is a plain closure and **not** `@ElementBuilder`-annotated. The
    /// builder's job is to fold several children into one group — `Pair`,
    /// `ArrayGroup` — and a group is not an `Element`, so a two-statement block
    /// here would fail to satisfy `Root: Element` with a diagnostic about
    /// `Pair` rather than about the window. A window has exactly one root;
    /// wrapping several children in a `Column` says so at the call site.
    ///
    /// **Sizing** (ruling `SV-L`; SwiftUI's `.defaultSize` and
    /// `.windowResizability` scene modifiers, `App` not being a `Scene`):
    /// `size` is the default content size (`W3`); `minSize`/`maxSize` limit it
    /// and `windowResizability` lets the root's layout limit it too — each
    /// also settable later on the returned `Window`. Limits given here reach
    /// the platform before the first frame.
    ///
    /// **Title bar** (ruling `AS-E`; SwiftUI's `.windowStyle(_:)` scene
    /// modifier): `windowStyle: .hiddenTitleBar` lays the content out under a
    /// transparent title bar from the first frame; `Window.windowStyle`
    /// changes it later.
    ///
    /// **Closing** (rulings `AS-B`, `AS-C`): a user's close asks
    /// `Window.onCloseRequest`; the last window's close ends the app unless
    /// ``terminatesAfterLastWindowClosed`` is `false` (`AS-X`); closing one of
    /// several does not.
    @discardableResult
    public func openWindow<Root: Element>(
        title: String,
        size: Size<Pixels>,
        minSize: Size<Pixels>? = nil,
        maxSize: Size<Pixels>? = nil,
        windowResizability: WindowResizability = .automatic,
        windowStyle: WindowStyle = .automatic,
        startsDisplayLink: Bool = true,
        content: @escaping @MainActor () -> Root
    ) throws -> Window {
        let platformWindow = try platform.openWindow(title: title, size: size,
                                                     titleBarStyle: windowStyle.platformStyle)
        let window = Window(platformWindow: platformWindow,
                            startsDisplayLink: startsDisplayLink,
                            textSystem: makeTextSystem?(),
                            content: content)
        window.drawsImmediatelyOnInput = ImmediateInput.isEnabled(platformDefault: platformDrawsImmediately)   // `FP-M`
        // Before the first frame (`SV-L` item 4): the platform clamps the
        // window into explicit limits before anything is drawn at its size.
        window.applySizing(minSize: minSize, maxSize: maxSize, windowResizability: windowResizability)
        window.windowStyle = windowStyle   // before the first frame too (AS-E item 1)
        // A command's shortcut reaches this window's command stage (ruling
        // `MN-J`), evaluated afresh at each keystroke that gets that far.
        window.commandShortcuts = { [weak self] in self?.enabledCommandShortcuts() ?? [] }
        window.commandItemOwns = { [weak self] key in self?.commandItemOwns(key) ?? false }
        // The drawn menu bar (ruling `SG-A` item 2): every window, open and
        // later, draws it where the platform declined it and commands exist.
        window.drawnMenuBarSource = drawnMenuBarSource()
        // The platform's close runs every present `onDisappear` once (ruling
        // `LC-J`), retires the window and — for the last one, unless a quit is
        // being decided — ends the app through `Platform.terminate()` (rulings
        // `AS-C` item 5, `AS-K`). At `c62d6ba` AppKit terminated on every
        // window's close.
        adoptShell(window, platformWindow)
        windows.append(window)
        // The app's scheme and themes reach the window before its first frame
        // (rulings `CR-L` item 4, `CR-N` item 4), so it never presents in the
        // platform's scheme first.
        window.lightTheme = lightTheme
        window.darkTheme = darkTheme
        window.preferredColorScheme = preferredColorScheme

        // Paint once now rather than waiting for a display-link tick. The link
        // does not fire while the view is hidden or off-display, which would
        // otherwise leave a window that opens occluded blank indefinitely. The
        // surface geometry is already valid from the platform window's init, and
        // a missing drawable simply leaves the window dirty for the link to retry.
        window.drawFrameIfNeeded()
        return window
    }

    /// The application's icon (ruling `AI-A`): several sizes of one picture,
    /// shown by the operating system as the application's — the Dock icon on
    /// macOS, every window's icon on SDL (Linux, Windows; on macOS SDL also
    /// sets the Dock's). `[]`, the default, is the platform's own icon: the
    /// bundle's, else the system's generic one.
    ///
    /// Every assignment reaches the platform at once, synchronously, before or
    /// after windows open (`AI-C`); an `App` that never assigns it never
    /// touches the platform's icon, so a bundled app's own icon is never
    /// overwritten at launch. The platform receives the bitmaps' own textures
    /// ordered smallest area first, a repeated `width × height` dropped (the
    /// first written wins); the property itself reads back exactly what was
    /// assigned. On SDL, `[]` cannot clear an icon already shown (`AI-F`
    /// item 5).
    ///
    /// **MetalUI-only**: SwiftUI has no runtime icon API — a SwiftUI app's
    /// icon is its bundle's (an asset catalog's `AppIcon`, or
    /// `CFBundleIconFile`); this is AppKit's runtime override,
    /// `NSApplication.applicationIconImage`, made portable. Shipping a bundle
    /// with its own icon is build-side: `docs/packaging.md`.
    public var icon: [ImageBitmap] = [] {
        didSet { platform.setApplicationIcon(App.normalized(icon)) }
    }

    /// A preferred colour scheme for every window of this app (ruling `CR-L`
    /// item 4, MetalUI-only — SwiftUI spells it as a scene's root
    /// `.preferredColorScheme`): each assignment sets every open window's
    /// `Window.preferredColorScheme`, and each later window gets it before
    /// its first frame, so it never flashes the platform's scheme. A tree's
    /// own `.preferredColorScheme` still wins inside its window. `nil` (the
    /// default) follows the platform.
    public var preferredColorScheme: ColorScheme? {
        didSet { for window in windows { window.preferredColorScheme = preferredColorScheme } }
    }

    /// The light theme of every window of this app (ruling `CR-N` item 4,
    /// MetalUI-only; default `.light`): each assignment — a palette override
    /// `app.lightTheme[Key.self] = …` included — sets every open window's
    /// `Window.lightTheme`, and each later window gets it before its first
    /// frame.
    public var lightTheme: Theme = .light {
        didSet { for window in windows { window.lightTheme = lightTheme } }
    }

    /// The dark theme of every window of this app (ruling `CR-N` item 4;
    /// default `.dark`). See ``lightTheme``.
    public var darkTheme: Theme = .dark {
        didSet { for window in windows { window.darkTheme = darkTheme } }
    }

    /// The platform contract of ``icon`` (`AI-C` item 3): the bitmaps' own
    /// textures (no copy), sorted by `width × height` ascending and stable, a
    /// bitmap repeating an earlier `(width, height)` pair dropped — the first
    /// written wins.
    static func normalized(_ bitmaps: [ImageBitmap]) -> [ImageTexture] {
        var seen: [(Int, Int)] = []
        var kept: [(index: Int, texture: ImageTexture)] = []
        for (index, bitmap) in bitmaps.enumerated()
        where !seen.contains(where: { $0 == (bitmap.width, bitmap.height) }) {
            seen.append((bitmap.width, bitmap.height))
            kept.append((index, bitmap.texture))
        }
        return kept.sorted {
            let (a, b) = ($0.texture.width * $0.texture.height, $1.texture.width * $1.texture.height)
            return a != b ? a < b : $0.index < $1.index
        }.map(\.texture)
    }

    /// Runs the platform's event loop, handing every window its input and
    /// display-link ticks until the platform stops.
    ///
    /// **Call it from synchronous top-level code** (`main.swift`), not from an
    /// `async` main: inside a main-actor job neither platform's loop can drain
    /// the main queue, so a main-actor `Task` — or an awaited `FileDialogs`
    /// call's continuation — never runs (ruling `SV-H` item 2; probe
    /// `swift-main-queue-drain-nested.swift` `J1`, `J3`).
    public func run() {
        platform.run()
    }
}

#if canImport(MetalUIAppKit) || canImport(MetalUIUIKit)
/// A job run on a global queue whose result ``join()`` waits for (`FP-V`):
/// the Metal setup overlapping `NSApplication.shared`.
private final class BackgroundPipelines<Value>: @unchecked Sendable {
    private let group = DispatchGroup()
    private var result: Result<Value, any Error>?

    init(_ work: @escaping @Sendable () throws -> Value) {
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            result = Result { try work() }
            group.leave()
        }
    }

    func join() throws -> Value {
        group.wait()
        guard let result else { preconditionFailure("join() ran before the work finished") }
        return try result.get()
    }
}
#endif
