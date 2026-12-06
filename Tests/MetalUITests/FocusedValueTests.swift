import Testing
import Foundation
import Metal
import MetalUICore
import MetalUIPlatform
@testable import MetalUI

// Focused values (rulings `FCV-A`..`FCV-G`, record 476; probe `docs/probes/swiftui-focused-value.swift` `S0`..`S11`):
// what an app-level command reads to act on the key window. An `App` over `FakePlatform` with two windows, the key
// state moved by `simulateControlActiveStateChange`, the bar read as `App.menuBarContent()` and a command run through
// `menuBarActions`, as `PlatformMenuBar.perform` does.

private struct SceneKey: FocusedValueKey { typealias Value = String }
private struct FieldKey: FocusedValueKey { typealias Value = String }
private struct RegionKey: FocusedValueKey { typealias Value = String }
private final class Model { let name: String; init(_ name: String) { self.name = name } }
private struct ModelKey: FocusedValueKey { typealias Value = Model }

extension FocusedValues {
    fileprivate var scene: String? {
        get { self[SceneKey.self] }
        set { self[SceneKey.self] = newValue }
    }
    fileprivate var field: String? {
        get { self[FieldKey.self] }
        set { self[FieldKey.self] = newValue }
    }
    fileprivate var region: String? {
        get { self[RegionKey.self] }
        set { self[RegionKey.self] = newValue }
    }
    fileprivate var model: Model? {
        get { self[ModelKey.self] }
        set { self[ModelKey.self] = newValue }
    }
}

@MainActor private final class Log { var entries: [String] = [] }

private func px(_ v: Float) -> Pixels { Pixels(v) }

@MainActor private func fakeApp() throws -> (App, FakePlatform) {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    let platform = FakePlatform(device: device)
    return (App(platform: platform), platform)
}

/// The window `name` publishes: scene value `name`, a region value `name-region` on the box around its two focusable
/// fields (`name1`, `name2`, each with its own `field` value), and a sibling box with a `name-sibling` region value.
@MainActor private func content(_ name: String) -> some Element {
    Box {
        Box {
            Box().frame(width: px(20), height: px(20)).focusable().focusedValue(\.field, name + "1")
            Box().frame(width: px(20), height: px(20)).focusable().focusedValue(\.field, name + "2")
        }.focusedValue(\.region, name + "-region")
        Box().frame(width: px(20), height: px(20)).focusedValue(\.region, name + "-sibling")
    }.focusedSceneValue(\.scene, name)
}

/// Two drawn windows `A` and `B` (`A` key, `B` inactive) and a third, `C`, that publishes nothing.
@MainActor private struct Fixture {
    let app: App, windows: [String: Window], fakes: [String: FakePlatformWindow], log = Log()

    init() throws {
        let (app, platform) = try fakeApp()
        var windows: [String: Window] = [:], fakes: [String: FakePlatformWindow] = [:]
        func open<R: Element>(_ name: String, _ content: @escaping @MainActor () -> R) throws {
            windows[name] = try app.openWindow(title: name, size: Size(width: px(64), height: px(64)),
                                               startsDisplayLink: false, content: content)
            fakes[name] = try #require(platform.openedWindows.last)
        }
        try open("A") { content("A") }
        try open("B") { content("B") }
        try open("C") { Box().frame(width: px(20), height: px(20)).focusable() }
        let log = log
        app.commands {
            CommandMenu("Probe") {
                @FocusedValue(\.scene) var scene
                @FocusedValue(\.field) var field
                @FocusedValue(\.region) var region
                Button("scene=\(scene ?? "nil") field=\(field ?? "nil") region=\(region ?? "nil")") {
                    log.entries.append("scene=\(scene ?? "nil") field=\(field ?? "nil") region=\(region ?? "nil")")
                }
                .disabled(scene == nil)
            }
        }
        self.app = app
        self.windows = windows
        self.fakes = fakes
        for name in ["A", "B", "C"] {
            guard let window = windows[name] else { continue }
            window.drawFrameIfNeeded()
            window.drawFrameIfNeeded()
            window.focus(nil)   // the first draw seated the first focusable (`FC-E`)
            window.drawFrameIfNeeded()
        }
        makeKey("A")
    }

    func makeKey(_ name: String) {
        for (other, fake) in fakes { fake.simulateControlActiveStateChange(to: other == name ? .key : .inactive) }
    }

    func noKey() { for fake in fakes.values { fake.simulateControlActiveStateChange(to: .inactive) } }

    /// Focuses window `name`'s `n`th focusable (tab order), 0-based, and draws it.
    func focus(_ name: String, _ n: Int?) {
        guard let window = windows[name] else { return }
        window.focus(n.map { window.lastFocusRegistry.tabOrder[$0] })
        window.drawFrameIfNeeded()
    }

    /// The Probe menu's one item as `title|enabled`, evaluated now.
    var item: String {
        guard let menu = app.menuBarContent().first(where: { $0.title == "Probe" }),
              let item = menu.items.first else { return "no menu" }
        return "\(item.title)|\(item.isEnabled)"
    }

    /// Runs the Probe item's action as the platform's `perform` does and returns what it logged.
    func perform() -> String? {
        log.entries.removeAll()
        guard let menu = app.menuBarContent().first(where: { $0.title == "Probe" }), let item = menu.items.first else { return nil }
        app.menuBarActions[item.id]?()
        return log.entries.last
    }
}

/// **V1** (`FCV-A`, probe `S1`): a menu item's action reaches the key window's value, and the title read it too.
/// Mutation M2: have `App.keyWindowFocusedValues` return `FocusedValues()` -- V1, V2, V4, V7 and C3 redden.
@MainActor @Test func aMenuItemsActionReachesTheKeyWindowsValue() throws {
    let f = try Fixture()
    #expect(f.item == "scene=A field=nil region=nil|true")
    #expect(f.perform() == "scene=A field=nil region=nil", "the action saw the key window's value")
}

/// **V2** (`FCV-A`, probe `S5`, `S7`): switching the key window switches the value, and back. Mutation M1:
/// read the first window's values, not the key window's (`windows.first?.focusedValues`) -- V2, V3 and V4 redden.
@MainActor @Test func switchingTheKeyWindowSwitchesTheValue() throws {
    let f = try Fixture()
    f.makeKey("B")
    #expect(f.item == "scene=B field=nil region=nil|true")
    #expect(f.perform() == "scene=B field=nil region=nil")
    f.makeKey("A")
    #expect(f.perform() == "scene=A field=nil region=nil")
}

/// **V3** (`FCV-F`, probe `S8`, `S11`): a key window that publishes nothing, and no key window, read `nil` and the
/// `.disabled(value == nil)` item is disabled and runs nothing. Mutation M3: fall back to the first window when none
/// is key (`?? windows.first?.focusedValues`) -- the no-key arm reddens.
@MainActor @Test func withNoValueTheItemIsDisabled() throws {
    let f = try Fixture()
    f.makeKey("C")
    #expect(f.item == "scene=nil field=nil region=nil|false", "a key window with no values")
    f.noKey()
    #expect(f.item == "scene=nil field=nil region=nil|false", "no key window")
    #expect(f.perform() == nil)
}

/// **V4** (`FCV-A`, probe `S2`..`S4`): `focusedValue` follows focus inside the key window: the focused element's value,
/// a container around it, never a sibling's; resigning focus clears it while the scene value stays. Mutation M4: read
/// every site, not the focused chain -- the sibling's value shows and V4 reddens; mutation M5: ignore the focused
/// element (start the walk at `nil`) -- V4, V5 and V6 redden.
@MainActor @Test func aFocusedValueFollowsFocusWithinTheWindow() throws {
    let f = try Fixture()
    f.focus("A", 0)
    #expect(f.item == "scene=A field=A1 region=A-region|true")
    f.focus("A", 1)
    #expect(f.item == "scene=A field=A2 region=A-region|true", "focus moved within the window")
    f.focus("A", nil)
    #expect(f.item == "scene=A field=nil region=nil|true", "focus resigned: the scene value stays")
    f.focus("A", 0)
    f.makeKey("B")
    #expect(f.item == "scene=B field=nil region=nil|true", "another window's focus is not read")
    f.makeKey("A")
    #expect(f.item == "scene=A field=A1 region=A-region|true", "a window keeps its focus while not key (probe S7d)")
}

/// **V5** (`FCV-B`): a `focusedValue` on the focused chain wins over a `focusedSceneValue` of the same key, and the
/// scene value is read when focus is elsewhere; the later scene value in tree order wins over an earlier one.
/// Mutation M6: apply the scene values again after the chain -- V5 (and C3, whose scene value shows) redden.
@MainActor @Test func theFocusedValueBeatsTheSceneValueOfTheSameKey() throws {
    let (app, platform) = try fakeApp()
    let window = try app.openWindow(title: "W", size: Size(width: px(64), height: px(64)), startsDisplayLink: false) {
        Box {
            Box().frame(width: px(20), height: px(20)).focusable().focusedValue(\.field, "chain")
            Box().frame(width: px(20), height: px(20)).focusedSceneValue(\.field, "scene-1")
            Box().frame(width: px(20), height: px(20)).focusedSceneValue(\.field, "scene-2")
        }
    }
    _ = platform
    for _ in 0..<2 { window.drawFrameIfNeeded() }
    window.focus(nil); window.drawFrameIfNeeded()
    #expect(window.focusedValues.field == "scene-2", "no focus: the last scene value in tree order")
    window.focus(window.lastFocusRegistry.tabOrder[0]); window.drawFrameIfNeeded()
    #expect(window.focusedValues.field == "chain", "the focused chain's value over the scene's")
}

/// **V6** (`FCV-D`): `focusedValue` and `focusedSceneValue` written on one element, and the `.focused` binding, keep each
/// other; a class instance round-trips by identity; `nil` writes nothing. Mutation M7: let `.focused` replace the
/// target's values (`focusedValues: []` in `FocusBindingTarget.binding`) -- V6 reddens.
@MainActor @Test func writersOnOneElementJoinAndAClassValueKeepsItsIdentity() throws {
    let (app, _) = try fakeApp()
    let model = Model("m")
    let window = try app.openWindow(title: "W", size: Size(width: px(64), height: px(64)), startsDisplayLink: false) {
        Box().frame(width: px(20), height: px(20)).focusable()
            .focusedSceneValue(\.model, model).focusedValue(\.field, "f").focusedValue(\.region, nil)
            .focused(FocusState<Bool>().projectedValue)
    }
    for _ in 0..<2 { window.drawFrameIfNeeded() }
    let values = window.focusedValues
    #expect(values.model === model, "the same instance")
    #expect(values.field == "f", "the focused value, the window having seated focus on the box")
    #expect(values.region == nil, "nil publishes nothing")
}

/// **V7** (`FCV-E`): a `@FocusedValue` read outside a menu-bar evaluation is `nil` (divergence 258), and the bar
/// reads nothing while no command declares one. Mutation M8: keep the scope current after the evaluation (no restore) -- V7 reddens.
@MainActor @Test func aReadOutsideTheBarsEvaluationIsNil() throws {
    let f = try Fixture()
    @FocusedValue(\.scene) var scene
    #expect(f.item == "scene=A field=nil region=nil|true")
    #expect(scene == nil, "outside a bar evaluation")
}

/// **V8** (`FCV-G`, the proposal path): `focusedValue` on a stack joins one keyboard layer and publishes.
@MainActor @Test func aProposalChainPublishesToo() throws {
    let (app, _) = try fakeApp()
    let window = try app.openWindow(title: "W", size: Size(width: px(64), height: px(64)), startsDisplayLink: false) {
        VStack { Box().frame(width: px(20), height: px(20)) }.focusedSceneValue(\.scene, "stack").focusedValue(\.field, "x")
    }
    for _ in 0..<2 { window.drawFrameIfNeeded() }
    #expect(window.focusedValues.scene == "stack")
}
