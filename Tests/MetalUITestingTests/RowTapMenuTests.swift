@testable import MetalUI
import MetalUIScene
import MetalUITesting
import MetalUITestSupport
import Foundation
import Testing

// Two gaps Alloy found adopting `DD-AK` (record 483, ruling `DD-AL`).
//
// 1. A tap gesture on a `List` row's label made the label's hitbox opaque, so a secondary press over it read the cover as
//    unrelated and the row's `contextMenu(forSelectionType:)` never opened (the list's root menu did). SwiftUI's tap never
//    consumes a right click, so a hitbox opaque only for primary-button gestures passes the press to the region under it.
// 2. `.equatable()` took no gesture, so Alloy wrapped the label in a one-child `HStack`. `EquatableComponent` now takes
//    `simultaneousGesture`, `gesture`, `highPriorityGesture` and `onTapGesture` directly.
//
// The list is Alloy's file tree: a content `List` of `DisclosureGroup` rows under `contextMenu(forSelectionType:)`; the
// label is an `.equatable()` component that reads `backgroundProminence` (the selection text colour's source, `OG-Q`).

private struct TNode: Identifiable {
    var id: String
    var kids: [TNode]?
}
private func tNode(_ id: String, _ kids: [TNode]? = nil) -> TNode { TNode(id: id, kids: kids) }
private func tTree() -> [TNode] { [tNode("A", [tNode("A/a")]), tNode("Z"), tNode("M", [tNode("M/n")])] }

/// How a label is spelled.
private enum Spelling {
    /// `.equatable()` alone: a control.
    case bare
    case plain
    /// `.equatable().simultaneousGesture(...)`: the new spelling.
    case direct
    /// `HStack { .equatable() }.simultaneousGesture(...)`: Alloy's workaround.
    case wrapped
}

@MainActor private final class TModel {
    var open: Set<String> = []
    var selection: String?
    var taps: [String] = []
    var menus: [[String]] = []
    var evaluations: [String: Int] = [:]
    var prominence: [String: BackgroundProminence] = [:]
    func binding(_ id: String) -> Binding<Bool> {
        Binding(get: { self.open.contains(id) }, set: { value in
            if value { self.open.insert(id) } else { self.open.remove(id) }
        })
    }
    var selectionBinding: Binding<String?> { Binding(get: { self.selection }, set: { self.selection = $0 }) }
}

/// Alloy's `FileTreeLabel`: equal while the name is, reads the row's prominence, counts its evaluations.
private struct TLabel: Component, @MainActor Equatable {
    let name: String
    let model: TModel
    @Environment(\.backgroundProminence) var prominence
    static func == (a: TLabel, b: TLabel) -> Bool { a.name == b.name }
    var content: some ElementGroup {
        let _: Void = {
            model.evaluations[name, default: 0] += 1
            model.prominence[name] = prominence
        }()
        ProposalText(name)
    }
}

private struct TLabelHost: Component {
    let node: TNode
    let model: TModel
    let spelling: Spelling
    @ElementBuilder var content: some ElementGroup {
        switch spelling {
        case .plain:
            TLabel(name: node.id, model: model)
        case .bare:
            TLabel(name: node.id, model: model).equatable()
        case .direct:
            TLabel(name: node.id, model: model).equatable().simultaneousGesture(TapGesture().onEnded { toggle() })
        case .wrapped:
            HStack { TLabel(name: node.id, model: model).equatable() }
                .simultaneousGesture(TapGesture().onEnded { toggle() })
        }
    }
    private func toggle() {
        model.taps.append(node.id)
        if node.kids != nil { model.binding(node.id).wrappedValue.toggle() }
    }
}

private struct TRow: Component {
    let node: TNode
    let model: TModel
    let spelling: Spelling
    @ElementBuilder var content: some ElementGroup {
        if let kids = node.kids {
            DisclosureGroup(isExpanded: model.binding(node.id)) {
                ForEach(kids) { TRow(node: $0, model: model, spelling: spelling) }
            } label: { TLabelHost(node: node, model: model, spelling: spelling) }
        } else {
            TLabelHost(node: node, model: model, spelling: spelling)
        }
    }
}

@MainActor private func tWindow(_ model: TModel, _ spelling: Spelling) throws -> TestWindow {
    let nodes = tTree()
    @MainActor func menu(_ ids: Set<String>) -> some MenuContent {
        _ = model.menus.append(ids.sorted())
        return Button("Act") {}
    }
    let window = try harnessWindow(size: sz(300, 400)) {
        ProposalScrollView {
            List(selection: model.selectionBinding) { ForEach(nodes) { TRow(node: $0, model: model, spelling: spelling) } }
                .contextMenu(forSelectionType: String.self, menu: menu, primaryAction: { _ in })
        }
    }
    for _ in 0..<4 { window.tick() }
    return window
}

@MainActor private func labelPoint(_ window: TestWindow, _ name: String) -> Point<Pixels> {
    guard let element = (try? window.elements(role: .staticText))?.first(where: { $0.value == name }) else {
        Issue.record("no label \(name)")
        return pt(0, 0)
    }
    return pt(element.frame.origin.x.value + element.frame.size.width.value / 2,
              element.frame.origin.y.value + element.frame.size.height.value / 2)
}

private func handlers(gestures: [GestureAttachment], click: Bool = false) -> Handlers {
    var handlers = Handlers()
    handlers.gestures = gestures
    if click { handlers.onClick = {} }
    return handlers
}

@MainActor private func settle(_ window: TestWindow) { for _ in 0..<3 { window.tick() } }

// MARK: - Gap 1: the menu

/// **RTM-1.** A secondary press on a folder label that carries a simultaneous tap opens the ROW's menu with the row as the
/// selection (not the list's root menu, whose set is empty); a tap that fires on the primary press does not fire on it.
/// Mutation: `contextualTarget`'s `where:` back to `$0.opaque || isRegion($0)` (the menu gets `[]`).
@Test @MainActor func aSecondaryPressOnALabelWithASimultaneousTapOpensTheRowsMenu() throws {
    for spelling in [Spelling.direct, .wrapped] {
        let model = TModel()
        let window = try tWindow(model, spelling)
        window.rightClick(at: labelPoint(window, "A"))
        #expect(model.menus == [["A"]], "\(spelling): the row's menu: \(model.menus)")
        #expect(window.platformWindow.presentedMenus.count == 1, "\(spelling): a menu opened")
        #expect(model.taps.isEmpty && model.selection == nil, "\(spelling): no tap, no selection: \(model.taps)")
        try window.dismissMenu()
        withExtendedLifetime(window) {}
    }
}

/// **RTM-2.** A tapped non-folder row gets its own menu and the list's empty space the root one. The first arm reddens with
/// the pass-through rule reverted (as RTM-1); the second is a control that stays green under every mutation.
@Test @MainActor func aPlainRowAndEmptySpaceKeepTheirMenus() throws {
    let model = TModel()
    let window = try tWindow(model, .direct)
    window.rightClick(at: labelPoint(window, "Z"))
    #expect(model.menus == [["Z"]], "a row whose label carries a tap: \(model.menus)")
    try window.dismissMenu()
    model.menus = []
    window.rightClick(at: pt(200, 4))
    #expect(model.menus == [[]], "empty space gets the root menu: \(model.menus)")
    withExtendedLifetime(window) {}
}

/// **RTM-3.** An exclusive `onTapGesture` passes the secondary press too (SwiftUI's tap never consumes a right click);
/// a secondary-button drag keeps the press (the gesture is the app's; a menu waits for its release, `CI-F`); a button
/// with an `onClick` over a menu region still covers it (`C14`). Mutation: `takesSecondaryButton` always false (the second
/// arm reddens); the predicate ignoring `onClick` (the third).
@Test @MainActor func onlyAGestureForTheSecondaryButtonOrAClickCoversAMenu() throws {
    let root = GlobalElementID(component: .positional(0), parent: nil)
    let region = GlobalElementID.child(of: root, at: 0, name: nil)
    let cover = GlobalElementID.child(of: root, at: 1, name: nil)
    @MainActor func opened(_ coverHandlers: Handlers) -> Bool {
        var below = Handlers()
        below.contextual = ContextualAttachment(locatedMenu: { _ in MenuItems([]) }, help: nil)
        let bounds = Bounds(origin: pt(0, 0), size: sz(100, 100))
        let boxes = [
            Hitbox(bounds: bounds, id: region, layer: 0, opaque: false, scroll: nil, handlers: below, origin: pt(0, 0), shape: nil),
            Hitbox(bounds: bounds, id: cover, layer: 0, opaque: true, scroll: nil, handlers: coverHandlers, origin: pt(0, 0), shape: nil)
        ]
        return Window.contextualTarget(in: boxes, at: pt(50, 50), where: { $0.menu != nil }) == 0
    }
    #expect(opened(handlers(gestures: [GestureAttachment(TapGesture(), priority: .normal)])),
            "an exclusive tap passes the press")
    #expect(!opened(handlers(gestures: [GestureAttachment(DragGesture(minimumDistance: 0, button: .secondary), priority: .normal)])),
            "a secondary drag covers")
    #expect(!opened(handlers(gestures: [GestureAttachment(TapGesture(), priority: .simultaneous)], click: true)), "an onClick covers")
}

// MARK: - Gap 2: gestures on an equatable component

/// **RTM-4.** `.equatable().simultaneousGesture(TapGesture())` fires on every click, selects the row and toggles the
/// folder, as the wrapped spelling does. Mutation: the extension's attachment priority `.normal` (the row stops selecting).
@Test @MainActor func aSimultaneousTapOnAnEquatableLabelFiresAndTheRowSelects() throws {
    for spelling in [Spelling.direct, .wrapped] {
        let model = TModel()
        let window = try tWindow(model, spelling)
        window.click(at: labelPoint(window, "A")); settle(window)
        #expect(model.selection == "A" && model.taps == ["A"] && model.open == ["A"],
                "\(spelling): selection \(String(describing: model.selection)) taps \(model.taps) open \(model.open)")
        window.advance(by: 2)
        window.click(at: labelPoint(window, "A")); settle(window)
        #expect(model.taps == ["A", "A"] && model.open.isEmpty, "\(spelling): \(model.taps) \(model.open)")
        withExtendedLifetime(window) {}
    }
}

/// **RTM-5.** Alloy's guard (a): after a selection change only the old and the new label's `content` ran, with the tap on
/// the label exactly as without it; the unselected ones were skipped. Counted as component evaluations. Mutation:
/// `EquatableComponent` evaluating `content` every frame (every visible label runs).
@Test @MainActor func aSelectionChangeRunsOnlyTheOldAndTheNewLabelWithTheTapAttached() throws {
    var counts: [Spelling: [String: Int]] = [:]
    for spelling in [Spelling.bare, .direct, .wrapped] {
        let model = TModel()
        let window = try tWindow(model, spelling)
        window.click(at: labelPoint(window, "A")); settle(window)
        window.advance(by: 2)
        model.evaluations = [:]
        window.click(at: labelPoint(window, "Z")); settle(window)
        #expect(model.selection == "Z")
        counts[spelling] = model.evaluations
        withExtendedLifetime(window) {}
    }
    #expect(counts[.bare]?.keys.sorted() == ["A", "Z"], "the control: \(String(describing: counts[.bare]))")
    #expect(counts[.wrapped] == counts[.bare], "Alloy's wrapper costs no more: \(String(describing: counts[.wrapped]))")
    #expect(counts[.direct] == counts[.bare], "direct: \(String(describing: counts[.direct])) against \(String(describing: counts[.bare]))")
}

/// **RTM-6.** Alloy's guard (b): the selected row's label reads `.increased` and the others `.standard`, with the tap on
/// the label. Mutation: the selected unit built outside `withIncreasedProminence`.
@Test @MainActor func theSelectedRowsEquatableLabelReadsIncreasedWithTheTapAttached() throws {
    for spelling in [Spelling.bare, .direct, .wrapped] {
        let model = TModel()
        let window = try tWindow(model, spelling)
        window.click(at: labelPoint(window, "Z")); settle(window)
        #expect(model.prominence["Z"] == .increased, "\(spelling): Z reads \(String(describing: model.prominence["Z"]))")
        #expect(model.prominence["A"] == .standard, "\(spelling): A reads \(String(describing: model.prominence["A"]))")
        withExtendedLifetime(window) {}
    }
}

#if canImport(Darwin)
/// **RTM-7.** A list whose labels carry no gesture costs what it cost before: the idle frame, a row click and a secondary
/// press ask master's element requests (exact) and no more allocations (`<=` master's, measured with the pass-through rule
/// reverted; pinned only under `SWIFT_DETERMINISTIC_HASHING=1`). Mutation: the predicate evaluated through an array
/// built per hitbox (allocations rise, requests stay).
@Test @MainActor func aLabelListWithNoGestureCostsWhatItDid() throws {
    let model = TModel()
    let window = try tWindow(model, .bare)
    window.tick()
    let idleAllocations = countAllocations { window.tick() } ?? 0
    let idle = window.lastFrameWork.elementRequests
    let click = countAllocations { window.click(at: labelPoint(window, "Z")) } ?? -1
    let clickRequests = window.lastFrameWork.elementRequests
    window.advance(by: 2)
    let secondary = countAllocations { window.rightClick(at: labelPoint(window, "A")) } ?? -1
    let secondaryRequests = window.lastFrameWork.elementRequests
    print("RTM-7 idle \(idle) / \(idleAllocations); click \(clickRequests) / \(click); secondary \(secondaryRequests) / \(secondary)")
    #expect(idle == rtmMasterIdleRequests, "idle requests \(idle)")
    #expect(clickRequests == rtmMasterClickRequests, "click requests \(clickRequests)")
    #expect(secondaryRequests == rtmMasterSecondaryRequests, "secondary requests \(secondaryRequests)")
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(idleAllocations <= rtmMasterIdleAllocations, "idle allocations \(idleAllocations)")
        #expect(click <= rtmMasterClickAllocations, "click allocations \(click)")
        #expect(secondary <= rtmMasterSecondaryAllocations, "secondary allocations \(secondary)")
    }
    try? window.dismissMenu()
    withExtendedLifetime(window) {}
}
private let rtmMasterIdleRequests = 12
private let rtmMasterClickRequests = 12
private let rtmMasterSecondaryRequests = 12
private let rtmMasterIdleAllocations = 0
private let rtmMasterClickAllocations = 3672
private let rtmMasterSecondaryAllocations = 3611
#endif
