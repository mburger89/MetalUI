import MetalUI
import MetalUITesting
import Observation
import Testing

// Spec §4.2 tests 2.13–2.20 (lane 2): context and pull-down menus read at the
// seam and answered with `.menuAction` (ruling `HT-H` items 1–2), the drawn
// menu driven through the tree, the menu bar read and performed (`HT-H` item
// 3, TH-a) and menu content evaluated outside any window (`HT-H` item 4).
// PLAIN imports.

/// What a menu fixture toggles and logs.
@Observable @MainActor private final class MenuModel {
    var dark = false
    var log: [String] = []

    var darkBinding: Binding<Bool> {
        Binding(get: { self.dark }, set: { self.dark = $0 })
    }
}

/// A button with a context menu: Copy (⌘C), a Dark toggle, a More submenu
/// holding Deep, and a disabled Gone.
@MainActor private func contextTree(_ m: MenuModel) -> some Element {
    VStack(spacing: 0) {
        Button("Target") {}
            .contextMenu {
                Button("Copy") { m.log.append("copy") }.keyboardShortcut("c")
                Toggle("Dark", isOn: m.darkBinding)
                Menu("More") {
                    Button("Deep") { m.log.append("deep") }
                }
                Button("Gone") { m.log.append("gone") }.disabled(true)
            }
    }
}

/// 2.13 — a right click on an element presents its context menu natively;
/// the menu is read (titles, `isOn`, the shortcut) and an item chosen by
/// title runs. Mutation: `.menuAction` sent with `item: nil`.
@Test @MainActor func aContextMenuIsReadAndAnItemChosenByTitle() throws {
    let m = MenuModel()
    let window = try harnessWindow { contextTree(m) }
    #expect(window.presentedMenu == nil)
    try window.rightClick(window.element(label: "Target"))
    let menu = try #require(window.presentedMenu)
    #expect(menu.items.map(\.title) == ["Copy", "Dark", "More", "Gone"])
    #expect(menu.items.map(\.isOn) == [false, false, false, false])
    #expect(menu.items[0].shortcut == PlatformKeyEquivalent(key: "c", modifiers: .primary))
    try window.chooseMenuItem("Dark")
    #expect(m.dark)
    #expect(window.presentedMenu == nil)
    try window.rightClick(window.element(label: "Target"))
    #expect(window.presentedMenu?.items[1].isOn == true, "re-evaluated at the next open")
    try window.dismissMenu()
    #expect(window.presentedMenu == nil)
    #expect(m.log.isEmpty)
}

/// MN-AL — the presented menu record exposes a `Button`'s `.accessibilityIdentifier`
/// and `.help` (a disabled item's too), so a test finds an item by id.
/// Mutation: drop `accessibilityIdentifier:`/`help:` from `Button._menuNodes`.
@Test @MainActor func aPresentedMenuItemIsFoundByIdentifierAndKeepsItsHelp() throws {
    let window = try harnessWindow {
        Button("Target") {}
            .contextMenu {
                Button("Fork") {}.accessibilityIdentifier("fork-7").help("Fork it")
                Button("Rename") {}.accessibilityIdentifier("rename-7").help("Nothing to rename").disabled(true)
            }
    }
    try window.rightClick(window.element(label: "Target"))
    let menu = try #require(window.presentedMenu)
    #expect(menu.item(accessibilityIdentifier: "fork-7")?.help == "Fork it")
    let rename = try #require(menu.item(accessibilityIdentifier: "rename-7"))
    #expect(!rename.isEnabled && rename.help == "Nothing to rename")
}

/// 2.14 — a submenu item is chosen by its path of titles. Mutation: the path
/// walk stops at depth 1.
@Test @MainActor func aSubmenuItemIsChosenByPath() throws {
    let m = MenuModel()
    let window = try harnessWindow { contextTree(m) }
    try window.rightClick(window.element(label: "Target"))
    try window.chooseMenuItem("More", "Deep")
    #expect(m.log == ["deep"])
}

/// 2.15 — with `presentsMenusNatively` off (SDL's answer) the window draws the
/// menu: its items are `.menuItem` nodes and a click on one runs it;
/// `presentedMenu` stays `nil`. Mutation: `presentMenu` answers `true`
/// regardless of the option.
@Test @MainActor func aDrawnMenuIsDrivenThroughTheTree() throws {
    let m = MenuModel()
    let window = try harnessWindow(options: .init(presentsMenusNatively: false)) { contextTree(m) }
    try window.rightClick(window.element(label: "Target"))
    #expect(window.presentedMenu == nil, "a drawn menu is the window's, not the platform's")
    let items = try window.elements { $0.role == .menuItem || $0.role == .menuItemCheckBox }
    #expect(items.compactMap(\.label).prefix(2) == ["Copy", "Dark"])
    let copy = try #require(items.first { $0.label == "Copy" })
    try window.click(copy)
    #expect(m.log == ["copy"])
}

/// 2.16 — choosing a disabled item throws `.disabledMenuItem` and runs
/// nothing; a missing one throws `.noMenuItem`. Mutation: no enabled check.
@Test @MainActor func aDisabledMenuItemThrows() throws {
    let m = MenuModel()
    let window = try harnessWindow { contextTree(m) }
    try window.rightClick(window.element(label: "Target"))
    #expect(throws: TestHarnessError.disabledMenuItem(["Gone"])) { try window.chooseMenuItem("Gone") }
    #expect(throws: TestHarnessError.noMenuItem(["Nope"])) { try window.chooseMenuItem("Nope") }
    #expect(m.log.isEmpty)
    #expect(window.presentedMenu != nil, "a refused choice answers nothing")
}

/// 2.17 — a pull-down `Menu("Options")` clicked by label presents its items
/// the same way; once an item is chosen `presentedMenu` is `nil`. Mutation: a
/// token answered by `.menuAction` still counts as unanswered.
@Test @MainActor func aPullDownMenuIsReadTheSameWay() throws {
    let m = MenuModel()
    let window = try harnessWindow {
        VStack(spacing: 0) {
            Menu("Options") {
                Button("A") { m.log.append("a") }
                Button("B") { m.log.append("b") }
            }
        }
    }
    let options = try window.element(label: "Options")
    #expect(options.role == .menuButton)
    try window.click(options)
    #expect(window.presentedMenu?.items.map(\.title) == ["A", "B"])
    try window.chooseMenuItem("B")
    #expect(m.log == ["b"])
    #expect(window.presentedMenu == nil)
}

/// A test app whose menu bar has a Theme menu with a Dark toggle, and one
/// window.
@MainActor private func themedApp(_ m: MenuModel) throws -> (TestApp, TestWindow) {
    let app = try TestApp(textSystem: harnessTextSystem)
    app.app.commands {
        CommandMenu("Theme") {
            Toggle("Dark", isOn: m.darkBinding)
        }
    }
    let window = try app.openWindow(size: sz(400, 300)) { Text(m.dark ? "dark" : "light") }
    return (app, window)
}

/// 2.18 — the menu bar lists the app's commands (TH-a) and a command is
/// performed by path: the toggle flips the model and every window draws.
/// Mutation: `perform(id + 1)`.
@Test @MainActor func theMenuBarListsCommandsAndPerformsOne() throws {
    let m = MenuModel()
    let (app, window) = try themedApp(m)
    let theme = try #require(app.menuBar.first { $0.title == "Theme" })
    #expect(theme.items.map(\.title) == ["Dark"])
    let drawn = window.framesDrawn
    try app.performMenuBarItem("Theme", "Dark")
    #expect(m.dark)
    #expect(window.framesDrawn == drawn + 1)
    #expect(try window.element(label: "dark").role == .staticText)
    #expect(throws: TestHarnessError.noMenuItem(["Theme", "Light"])) { try app.performMenuBarItem("Theme", "Light") }
}

/// 2.19 — the menu bar is evaluated afresh at each read: after the perform,
/// the Dark item reads on. Mutation: the first evaluation cached.
@Test @MainActor func theMenuBarIsReEvaluatedAtEachRead() throws {
    let m = MenuModel()
    let (app, _) = try themedApp(m)
    func darkIsOn() -> Bool? { app.menuBar.first { $0.title == "Theme" }?.items.first?.isOn }
    #expect(darkIsOn() == false)
    try app.performMenuBarItem("Theme", "Dark")
    #expect(darkIsOn() == true)
}

/// 2.20 — menu content is evaluated outside any window (TH-a): kinds,
/// titles, `isOn` and the shortcut, ids numbered from 1 as a window numbers
/// them; `perform` runs a command. Mutation: `isEnabled: false` passed to the
/// evaluation.
@Test @MainActor func menuEvaluationReadsContentOutsideAnyWindow() throws {
    let m = MenuModel()
    m.dark = true
    let menu = MenuEvaluation {
        Button("Save") { m.log.append("save") }.keyboardShortcut("s")
        Divider()
        Toggle("Dark", isOn: m.darkBinding)
    }
    #expect(menu.items.map(\.title) == ["Save", "", "Dark"])
    #expect(menu.items.map(\.id) == [1, 2, 3])
    #expect(menu.items.map(\.kind) == [.action, .separator, .action])
    #expect(menu.items.map(\.isEnabled) == [true, false, true])
    #expect(menu.items.map(\.isOn) == [false, false, true])
    #expect(try menu.item("Save").shortcut == PlatformKeyEquivalent(key: "s", modifiers: .primary))
    try menu.perform("Save")
    #expect(m.log == ["save"])
    try menu.perform("Dark")
    #expect(!m.dark)
    #expect(throws: TestHarnessError.noMenuItem(["Nope"])) { try menu.item("Nope") }
    let disabled = MenuEvaluation(isEnabled: false) { Button("Save") { m.log.append("again") } }
    #expect(throws: TestHarnessError.disabledMenuItem(["Save"])) { try disabled.perform("Save") }
    #expect(m.log == ["save"])
}

/// A model the observation machinery does not see, for 2.27.
@MainActor private final class PlainModel {
    var dark = false
}

/// 2.27 — a menu-bar command draws its change in every window even when no
/// observation reaches the window: the model here is a plain class, the
/// macOS spelling of what every model is on Linux, where a `@MainActor` test
/// runs off the main thread and the observation hop is a later `Task`
/// (ruling `HT-U` item 1). Mutation: the windows not marked dirty before the
/// tick (`setNeedsRedraw` dropped from `performMenuBarItem`).
@Test @MainActor func aMenuBarCommandDrawsWithNoObservationHop() throws {
    let m = PlainModel()
    let app = try TestApp(textSystem: harnessTextSystem)
    app.app.commands {
        CommandMenu("Theme") {
            Toggle("Dark", isOn: Binding(get: { m.dark }, set: { m.dark = $0 }))
        }
    }
    let window = try app.openWindow(size: sz(400, 300)) { Text(m.dark ? "dark" : "light") }
    let drawn = window.framesDrawn
    try app.performMenuBarItem("Theme", "Dark")
    #expect(m.dark)
    #expect(window.framesDrawn == drawn + 1)
    #expect(try window.element(label: "dark").role == .staticText)
}

/// 2.28 — a standard menu-bar item (Edit ▸ Copy) is the platform's own
/// command and never reaches the bar's `perform` (ruling `HT-T` item 3), though
/// the bar lists it; the harness simulates Close, Quit, Minimize and Zoom and
/// throws for the rest, naming the action (ruling `HT-AF`, `HarnessStandardMenuTests`).
/// Mutation: the unsupported arm dropped (the item runs as a command).
@Test @MainActor func aStandardMenuBarItemIsNotPerformed() throws {
    let m = MenuModel()
    let (app, _) = try themedApp(m)
    let edit = try #require(app.menuBar.first { $0.title == "Edit" })
    let copy = try #require(edit.items.first { $0.title == "Copy" })
    #expect(copy.standardAction != nil)
    #expect(throws: TestHarnessError.unsupportedStandardMenuItem(["Edit", "Copy"], action: "copy")) {
        try app.performMenuBarItem("Edit", "Copy")
    }
}

/// 2.31 (`HT-X` 1) — with `showsMenuBarNatively` off (SDL's answer to `SG-A`'s
/// `setMenuBar`) the window draws the bar: each title is a button node in the
/// tree, a click opens its menu (in the window, with `presentsMenusNatively` off) as `.menuItem` nodes, and a click on an item
/// runs the command; `app.menuBar` still lists the bar. On (the default,
/// AppKit's) nothing is drawn. Mutation: `setMenuBar` answers `true`
/// regardless of the option.
@Test @MainActor func aMenuBarThePlatformDeclinesIsDrawnAndDrivenThroughTheTree() throws {
    let m = MenuModel()
    let app = try TestApp(textSystem: harnessTextSystem)
    app.platform.showsMenuBarNatively = false
    app.platform.nextWindowOptions = .init(presentsMenusNatively: false)   // the title opens an in-window menu
    app.app.commands {
        CommandMenu("Theme") {
            Toggle("Dark", isOn: m.darkBinding)
        }
    }
    let window = try app.openWindow(size: sz(400, 300)) { Text(m.dark ? "dark" : "light") }
    #expect(app.menuBar.map(\.title).contains("Theme"), "the seam still records the bar")
    try window.click(window.element(label: "Theme"))
    #expect(window.presentedMenu == nil, "a drawn bar opens the window's own menu")
    let dark = try window.element(label: "Dark")
    #expect(dark.role == .menuItemCheckBox || dark.role == .menuItem)
    try window.click(dark)
    #expect(m.dark)

    let native = try themedApp(MenuModel()).1
    #expect(throws: TestHarnessError.self) { try native.element(label: "Theme") }
}

/// `HT-AA` — a pull-down `Menu` is tracked modally by AppKit, so a key (here a
/// hidden button's `.keyboardShortcut`) never reaches the window while it is
/// open, and fires again once it is closed. Mutation: `deliverKey` without its
/// `presentedMenu != nil` early return.
@Test @MainActor func aKeyIsSwallowedWhileAMenuIsOpenAndFiresAfterIt() throws {
    let m = MenuModel()
    let window = try harnessWindow {
        VStack(spacing: 0) {
            Menu("Options") { Button("A") { m.log.append("menu-a") } }
            Button("Hidden") { m.log.append("shortcut") }.keyboardShortcut("p", modifiers: [])
        }
    }
    window.typeKey("p")
    #expect(m.log == ["shortcut"], "the separating arm: with no menu the shortcut fires")
    m.log = []
    try window.click(window.element(label: "Options"))
    #expect(window.presentedMenu != nil)
    window.typeKey("p")
    window.typeText("pp")
    #expect(m.log.isEmpty)
    #expect(window.presentedMenu != nil, "an ordinary key leaves the menu open")
    try window.dismissMenu()
    window.typeKey("p")
    #expect(m.log == ["shortcut"])
}

/// `HT-AA` item 2 — Escape closes the menu and is not delivered; a menu's own
/// key equivalent selects nothing. Mutation: the Escape arm removed.
@Test @MainActor func escapeClosesAnOpenMenuAndSelectsNothing() throws {
    let m = MenuModel()
    let window = try harnessWindow { contextTree(m) }
    try window.rightClick(window.element(label: "Target"))
    window.typeKey("c", modifierFlags: .command)
    #expect(m.log.isEmpty, "a menu key equivalent is not a choice")
    #expect(window.presentedMenu != nil)
    window.typeKey(.escape)
    #expect(window.presentedMenu == nil)
    #expect(m.log.isEmpty)
}

/// `HT-AA` — a drawn menu (`presentsMenusNatively` off, SDL) is not modal at
/// the platform: keys still reach the window.
@Test @MainActor func aDrawnMenuDoesNotSwallowKeys() throws {
    let m = MenuModel()
    let window = try harnessWindow(options: .init(presentsMenusNatively: false)) {
        VStack(spacing: 0) {
            Button("Hidden") { m.log.append("shortcut") }.keyboardShortcut("p", modifiers: [])
        }
    }
    window.typeKey("p")
    #expect(m.log == ["shortcut"])
}

// MARK: - HT-AC: choosing by accessibility identifier (Alloy gap G26)

/// A context menu with identified items at depth 0 and in a submenu, a
/// disabled identified item, a disabled submenu holding one, and a plain item.
@MainActor private func identifiedTree(_ m: MenuModel) -> some Element {
    Button("Target") {}
        .contextMenu {
            Button("Fork") { m.log.append("fork") }.accessibilityIdentifier("fork-1")
            Menu("More") {
                Button("Deep") { m.log.append("deep") }.accessibilityIdentifier("deep-1")
            }
            Button("Gone") { m.log.append("gone") }.accessibilityIdentifier("gone-1").disabled(true)
            Menu("Locked") {
                Button("Inner") { m.log.append("inner") }.accessibilityIdentifier("inner-1")
            }.disabled(true)
            Button("Plain") { m.log.append("plain") }
        }
}

/// HT-AC 1 — an item is chosen by identifier and runs, one inside a submenu
/// too (depth-first). Mutation: `MenuPath.resolve(accessibilityIdentifier:)`
/// without the `.submenu` recursion reddens the `deep-1` expectation; the
/// `.menuAction` sent with `item: nil` reddens both.
@Test @MainActor func anItemIsChosenByIdentifierIncludingInASubmenu() throws {
    let m = MenuModel()
    let window = try harnessWindow { identifiedTree(m) }
    try window.rightClick(window.element(label: "Target"))
    try window.chooseMenuItem(accessibilityIdentifier: "fork-1")
    #expect(m.log == ["fork"])
    #expect(window.presentedMenu == nil)
    try window.rightClick(window.element(label: "Target"))
    try window.chooseMenuItem(accessibilityIdentifier: "deep-1")
    #expect(m.log == ["fork", "deep"])
}

/// HT-AC 2 — no match throws `.noMenuItem`, a disabled item (or one in a
/// disabled submenu) throws `.disabledMenuItem`, a submenu is no command, and
/// a refused choice runs and answers nothing; with no menu, `.nothingPresented`.
/// Mutation: drop the `isEnabled` guard in `command(accessibilityIdentifier:)`
/// (the two disabled expectations redden). Dropping the
/// ancestor term of `resolve` reddens nothing: `.disabled` on a `Menu` already disables its items (equivalent mutant).
@Test @MainActor func choosingByIdentifierRefusesTheWayChoosingByTitleDoes() throws {
    let m = MenuModel()
    let window = try harnessWindow { identifiedTree(m) }
    #expect(throws: TestHarnessError.nothingPresented("menu")) {
        try window.chooseMenuItem(accessibilityIdentifier: "fork-1")
    }
    try window.rightClick(window.element(label: "Target"))
    #expect(throws: TestHarnessError.noMenuItem(["accessibilityIdentifier \"nope\""])) {
        try window.chooseMenuItem(accessibilityIdentifier: "nope")
    }
    #expect(throws: TestHarnessError.disabledMenuItem(["accessibilityIdentifier \"gone-1\""])) {
        try window.chooseMenuItem(accessibilityIdentifier: "gone-1")
    }
    #expect(throws: TestHarnessError.disabledMenuItem(["accessibilityIdentifier \"inner-1\""])) {
        try window.chooseMenuItem(accessibilityIdentifier: "inner-1")
    }
    #expect(m.log.isEmpty)
    #expect(window.presentedMenu != nil, "a refused choice answers nothing")
}

/// HT-AC 3 — `MenuEvaluation` finds and runs an item by identifier, in a
/// submenu too. Mutation: `perform(accessibilityIdentifier:)` resolving the
/// title instead (nothing is found).
@Test @MainActor func menuEvaluationFindsAndRunsAnItemByIdentifier() throws {
    let m = MenuModel()
    let menu = MenuEvaluation {
        Button("Save") { m.log.append("save") }.accessibilityIdentifier("save-1")
        Menu("More") { Button("Deep") { m.log.append("deep") }.accessibilityIdentifier("deep-1") }
        Button("Gone") { m.log.append("gone") }.accessibilityIdentifier("gone-1").disabled(true)
    }
    #expect(try menu.item(accessibilityIdentifier: "deep-1").title == "Deep")
    try menu.perform(accessibilityIdentifier: "save-1")
    try menu.perform(accessibilityIdentifier: "deep-1")
    #expect(m.log == ["save", "deep"])
    #expect(throws: TestHarnessError.disabledMenuItem(["accessibilityIdentifier \"gone-1\""])) {
        try menu.perform(accessibilityIdentifier: "gone-1")
    }
    #expect(throws: TestHarnessError.noMenuItem(["accessibilityIdentifier \"x\""])) {
        try menu.perform(accessibilityIdentifier: "x")
    }
}

/// HT-AC 4 — a menu-bar command is performed by identifier from a fresh
/// evaluation (any menu, any depth) and every window draws; no match throws.
/// Mutation: `performMenuBarItem(accessibilityIdentifier:)` not drawing (the
/// frame count), or searching `menus.first` only (the Edit expectation).
@Test @MainActor func aMenuBarCommandIsPerformedByIdentifier() throws {
    let m = MenuModel()
    let app = try TestApp(textSystem: harnessTextSystem)
    app.app.commands {
        CommandMenu("Theme") { Toggle("Dark", isOn: m.darkBinding).accessibilityIdentifier("dark-1") }
        CommandMenu("Edit") {
            Menu("Deeper") { Button("Go") { m.log.append("go") }.accessibilityIdentifier("go-1") }
        }
    }
    let window = try app.openWindow(size: sz(400, 300)) { Text(m.dark ? "dark" : "light") }
    let drawn = window.framesDrawn
    try app.performMenuBarItem(accessibilityIdentifier: "dark-1")
    #expect(m.dark)
    #expect(window.framesDrawn == drawn + 1)
    try app.performMenuBarItem(accessibilityIdentifier: "go-1")
    #expect(m.log == ["go"])
    #expect(throws: TestHarnessError.noMenuItem(["accessibilityIdentifier \"none\""])) {
        try app.performMenuBarItem(accessibilityIdentifier: "none")
    }
}
