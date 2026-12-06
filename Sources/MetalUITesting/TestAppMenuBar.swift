import MetalUI

// The application menu bar (ruling `HT-H` item 3, TH-a): read from the
// `PlatformMenuBar` the app installed, evaluated afresh at each read as
// AppKit evaluates it at each open, and a command performed through it.

extension TestApp {
    /// The menu bar's menus, left to right — `PlatformMenuBar.content()`
    /// evaluated now, so a toggle's state and a `.disabled` item are live.
    /// Empty before the app installs a bar.
    public var menuBar: [PlatformMenu] { platform.menuBar?.content() ?? [] }

    /// Performs the menu-bar command at `path` (a menu title, then item
    /// titles through submenus) from a fresh evaluation, then draws a frame in
    /// every window — each is marked dirty first, since the action runs outside
    /// window input and an `@Observable` write reaches the window through the
    /// observation hop, synchronous on macOS only (ruling `HT-U` item 1). Throws ``TestHarnessError/noMenuItem(_:)`` for no such
    /// command — a standard item (Quit, Copy …) is the platform's own command
    /// and has none here (ruling `HT-T`) — and
    /// ``TestHarnessError/disabledMenuItem(_:)`` for a disabled one.
    public func performMenuBarItem(_ path: String...) throws {
        // `perform` runs ids of the last `content()`, so evaluate once, here.
        guard let bar = platform.menuBar, let title = path.first,
              let menu = bar.content().first(where: { $0.title == title }) else {
            throw TestHarnessError.noMenuItem(path)
        }
        let item = try MenuPath.command(Array(path.dropFirst()), in: menu.items, reportedAs: path)
        try performMenuBarItem(item, of: bar, reportedAs: path)
    }

    /// Performs the menu-bar command whose `.accessibilityIdentifier` is
    /// `identifier` — searched depth-first through every menu and submenu from
    /// a fresh evaluation, the first match taken — then draws as
    /// ``performMenuBarItem(_:)`` does, and throws as it does (its path reads
    /// `["accessibilityIdentifier \"id\""]`; ruling `HT-AC`).
    public func performMenuBarItem(accessibilityIdentifier identifier: String) throws {
        let reported = MenuPath.described(identifier)
        guard let bar = platform.menuBar else { throw TestHarnessError.noMenuItem(reported) }
        let menus = bar.content()
        let item = try MenuPath.command(accessibilityIdentifier: identifier,
                                        in: menus.map { PlatformMenuItem(id: 0, kind: .submenu($0.items), title: $0.title) })
        try performMenuBarItem(item, of: bar, reportedAs: reported)
    }

    private func performMenuBarItem(_ item: PlatformMenuItem, of bar: PlatformMenuBar, reportedAs path: [String]) throws {
        if let action = item.standardAction {
            try performStandardMenuItem(action, reportedAs: path)
        } else {
            runMenuBarCommand(item, of: bar)
        }
    }

    /// The window a standard window command (Close, Minimize, Zoom) acts on: the last one the platform made key, else the last
    /// one still open — AppKit's key window, which a headless platform has only once something calls `makeKeyAndOrderFront`.
    private var commandWindow: TestWindow? {
        let open = windows.filter { !$0.platformWindow.isClosed }
        return open.last { $0.platformWindow.isKey } ?? open.last
    }

    /// What AppKit does for the standard item `action` (ruling `HT-AF`), then a frame in every open window.
    private func performStandardMenuItem(_ action: StandardMenuAction, reportedAs path: [String]) throws {
        switch action {
        case .quit:
            _ = platform.simulateTerminateRequest()
        case .close, .minimize, .zoom:
            guard let target = commandWindow else { throw TestHarnessError.disabledMenuItem(path) }
            switch action {
            case .close: target.requestClose()
            case .minimize: target.window.minimize()
            default: target.window.toggleZoom()
            }
        default:
            throw TestHarnessError.unsupportedStandardMenuItem(path, action: "\(action)")
        }
        for window in windows where !window.platformWindow.isClosed {
            window.window.setNeedsRedraw()
            window.tick()
        }
    }

    private func runMenuBarCommand(_ item: PlatformMenuItem, of bar: PlatformMenuBar) {
        bar.perform(item.id)
        for window in windows {
            window.window.setNeedsRedraw()
            window.tick()
        }
    }
}
