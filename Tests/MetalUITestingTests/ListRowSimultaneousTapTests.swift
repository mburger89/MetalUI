@testable import MetalUI
import MetalUIScene
import MetalUITesting
import MetalUITestSupport
import Foundation
import Testing

// A tap on a `List` row's child (ruling `DD-AK`, record 480, Alloy's file tree). `simultaneousGesture(TapGesture())` runs
// beside the row's own click: it fires on every click and the row still selects, so an app toggles a folder's `isExpanded`
// from the tap. A single-count `onTapGesture` keeps taking the click (G39, `DD-AJ`). SwiftUI's side is Alloy's report and
// the commonly reported macOS behaviour, NOT a measurement (`docs/probes/swiftui-list-row-click-app.swift` is the
// instrument for the human check `LRC`).
//
// The list is Alloy's shape: `List(selection:) { ForEach { DisclosureGroup(isExpanded:) } }` under `contextMenu(
// forSelectionType:menu:primaryAction:)`. Rows: A (closed: A/a), Z, M (closed: M/n).

private struct RNode: Identifiable {
    var id: String
    var kids: [RNode]?
}
private func N(_ id: String, _ kids: [RNode]? = nil) -> RNode { RNode(id: id, kids: kids) }
private func rTree() -> [RNode] { [N("A", [N("A/a")]), N("Z"), N("M", [N("M/n")])] }

private enum TapKind { case none, simultaneous, onTap, onTapTwo }

@MainActor private final class RModel {
    var open: Set<String> = []
    var selection: String?
    var multi: Set<String> = []
    var selectionWrites = 0
    var taps: [String] = []
    var primary: [[String]] = []
    var singleBinding: Binding<String?> {
        Binding(get: { self.selection }, set: { self.selection = $0; self.selectionWrites += 1 })
    }
    var multiBinding: Binding<Set<String>> {
        Binding(get: { self.multi }, set: { self.multi = $0; self.selectionWrites += 1 })
    }
    func binding(_ id: String) -> Binding<Bool> {
        Binding(get: { self.open.contains(id) }, set: { value in
            if value { self.open.insert(id) } else { self.open.remove(id) }
        })
    }
}

private struct RLabel: Component {
    let id: String
    let model: RModel
    let kind: TapKind
    let toggles: Bool
    @ElementBuilder var content: some ElementGroup {
        switch kind {
        case .none: ProposalText(id)
        case .simultaneous:
            ProposalText(id).simultaneousGesture(TapGesture().onEnded { tap() })
        case .onTap:
            ProposalText(id).onTapGesture { tap() }
        case .onTapTwo:
            ProposalText(id).onTapGesture(count: 2) { tap() }
        }
    }
    private func tap() {
        model.taps.append(id)
        if toggles { model.binding(id).wrappedValue.toggle() }
    }
}

private struct RRow: Component {
    let node: RNode
    let model: RModel
    let kind: TapKind
    @ElementBuilder var content: some ElementGroup {
        if let kids = node.kids {
            DisclosureGroup(isExpanded: model.binding(node.id)) {
                ForEach(kids) { RRow(node: $0, model: model, kind: kind) }
            } label: { RLabel(id: node.id, model: model, kind: kind, toggles: true) }
        } else {
            RLabel(id: node.id, model: model, kind: kind, toggles: false)
        }
    }
}

@MainActor private func rWindow(_ model: RModel, kind: TapKind, multi: Bool = false) throws -> TestWindow {
    let nodes = rTree()
    let action: @MainActor (Set<String>) -> Void = { model.primary.append($0.sorted()) }
    let window: TestWindow
    if multi {
        window = try harnessWindow(size: sz(300, 400)) {
            ProposalScrollView {
                List(selection: model.multiBinding) { ForEach(nodes) { RRow(node: $0, model: model, kind: kind) } }
                    .contextMenu(forSelectionType: String.self, menu: { _ in Button("Act") {} }, primaryAction: action)
            }
        }
    } else {
        window = try harnessWindow(size: sz(300, 400)) {
            ProposalScrollView {
                List(selection: model.singleBinding) { ForEach(nodes) { RRow(node: $0, model: model, kind: kind) } }
                    .contextMenu(forSelectionType: String.self, menu: { _ in Button("Act") {} }, primaryAction: action)
            }
        }
    }
    for _ in 0..<4 { window.tick() }
    return window
}

/// The centre of the label text named `name` (a label with a gesture is a hitbox of its own text's size).
@MainActor private func labelPoint(_ window: TestWindow, _ name: String) -> Point<Pixels> {
    guard let element = (try? window.elements(role: .staticText))?.first(where: { $0.value == name }) else {
        Issue.record("no label \(name)")
        return pt(0, 0)
    }
    return pt(element.frame.origin.x.value + element.frame.size.width.value / 2,
              element.frame.origin.y.value + element.frame.size.height.value / 2)
}

@MainActor private func settle(_ window: TestWindow) { for _ in 0..<3 { window.tick() } }

/// **LRC-1.** A simultaneous tap on a group's label selects the row and toggles it on the first click, and a second click
/// on the now selected row toggles it again (the selection writes nothing: it did not change). Alloy's shape.
/// Mutations: `leavesRowSelectionToTheRow` returning `holdsMultiClickTap` only (the row never selects, the first test
/// line fails); the simultaneous leaf failing after the row's click (the second click's tap is missing).
@Test @MainActor func aSimultaneousTapSelectsAndFiresOnEveryClick() throws {
    let model = RModel()
    let window = try rWindow(model, kind: .simultaneous)
    window.click(at: labelPoint(window, "A")); settle(window)
    #expect(model.selection == "A", "the first click selects: \(String(describing: model.selection))")
    #expect(model.taps == ["A"], "the tap fires: \(model.taps)")
    #expect(model.open == ["A"], "and toggles the folder open: \(model.open)")
    #expect(model.selectionWrites == 1)
    window.advance(by: 2)
    window.click(at: labelPoint(window, "A")); settle(window)
    #expect(model.taps == ["A", "A"], "a click on the selected row still reaches the tap: \(model.taps)")
    #expect(model.open.isEmpty, "and toggles it closed: \(model.open)")
    #expect(model.selection == "A" && model.selectionWrites == 1, "the selection is written once: \(model.selectionWrites)")
    withExtendedLifetime(window) {}
}

/// **LRC-2.** A double click runs the tap on each click, selects once and runs the `primaryAction` once, with the row.
/// Mutation: the row's click not run for the second press (no primaryAction).
@Test @MainActor func aDoubleClickWithASimultaneousTapStillRunsThePrimaryAction() throws {
    let model = RModel()
    let window = try rWindow(model, kind: .simultaneous)
    window.doubleClick(at: labelPoint(window, "Z")); settle(window)
    #expect(model.selection == "Z" && model.selectionWrites == 1, "selected once: \(model.selectionWrites)")
    #expect(model.primary == [["Z"]], "the primary action ran once with the row: \(model.primary)")
    #expect(model.taps == ["Z", "Z"], "the tap fired for each click: \(model.taps)")
    withExtendedLifetime(window) {}
}

/// **LRC-3.** ⌘-click extends and ⇧-click ranges as without the tap, and the tap fires on each.
/// Mutation: the row's click run without the press's modifiers.
@Test @MainActor func commandAndShiftClicksStillExtendTheSelectionUnderASimultaneousTap() throws {
    let model = RModel()
    let window = try rWindow(model, kind: .simultaneous, multi: true)
    window.click(at: labelPoint(window, "A")); settle(window)
    #expect(model.multi == ["A"])
    // The toggle modifier is the platform's: Command on macOS, Control elsewhere (`ControlKeys.selectionToggleModifier`).
    let toggle: EventModifiers = ControlKeys.selectionToggleModifier() == .command ? .command : .control
    window.click(at: labelPoint(window, "M"), modifierFlags: toggle); settle(window)
    #expect(model.multi == ["A", "M"], "the toggle-click extends: \(model.multi)")
    window.click(at: labelPoint(window, "A"), modifierFlags: .shift); settle(window)
    #expect(model.multi.contains("A") && model.multi.contains("M"), "shift-click keeps the range: \(model.multi)")
    #expect(model.taps.count == 3, "each click ran the tap: \(model.taps)")
    withExtendedLifetime(window) {}
}

/// **LRC-4.** A single-count `onTapGesture` takes the click, as before: the tap fires and the row does not select;
/// a count-2 tap still lets the row select on a single click (G39, `DD-AJ`). Mutation: `leavesRowSelectionToTheRow` true
/// for any live tap (the first expectation fails).
@Test @MainActor func aSingleCountOnTapGestureStillTakesTheClickAndACountTwoOneDoesNot() throws {
    let model = RModel()
    let window = try rWindow(model, kind: .onTap)
    window.click(at: labelPoint(window, "A")); settle(window)
    #expect(model.taps == ["A"] && model.selection == nil, "taps \(model.taps), selection \(String(describing: model.selection))")

    let two = RModel()
    let twoWindow = try rWindow(two, kind: .onTapTwo)
    twoWindow.click(at: labelPoint(twoWindow, "A")); settle(twoWindow)
    twoWindow.advance(by: 2)
    #expect(two.selection == "A" && two.taps.isEmpty, "G39: \(String(describing: two.selection)) \(two.taps)")
    withExtendedLifetime((window, twoWindow)) {}
}

/// **LRC-5.** A row without any gesture behaves as before: click selects, no tap, no toggle (the control).
@Test @MainActor func aRowWithNoGestureSelectsAndTogglesNothing() throws {
    let model = RModel()
    let window = try rWindow(model, kind: .none)
    window.click(at: labelPoint(window, "A")); settle(window)
    #expect(model.selection == "A" && model.taps.isEmpty && model.open.isEmpty)
    withExtendedLifetime(window) {}
}

/// **LRC-6.** The chevron alone still toggles a group: no selection, no tap (the control that the tap is the label's).
@Test @MainActor func theChevronAloneStillTogglesWithoutSelectingOrTapping() throws {
    let model = RModel()
    let window = try rWindow(model, kind: .simultaneous)
    // the chevron sits in the 25 point cell left of the label
    let label = labelPoint(window, "A")
    let text = try #require((try window.elements(role: .staticText)).first { $0.value == "A" })
    window.click(at: pt(text.frame.origin.x.value - 10, label.y.value)); settle(window)
    #expect(model.open == ["A"] && model.selection == nil && model.taps.isEmpty,
            "open \(model.open) selection \(String(describing: model.selection)) taps \(model.taps)")
    withExtendedLifetime(window) {}
}

#if canImport(Darwin)
/// **LRC-7.** A list whose rows carry no gesture costs what it cost before: the idle frame and a row click ask for the
/// same element requests (pinned exact, master's) and no more allocations (master's, measured before the change).
/// Mutation: `owedRowSelection` scanning the hitboxes on every press (the click's requests stay, its allocations do not).
@Test @MainActor func aListWithNoGestureCostsWhatItDid() throws {
    let model = RModel()
    let window = try rWindow(model, kind: .none)
    window.tick()
    let idle = window.lastFrameWork.elementRequests
    var idleAllocations = 0
    let measuredIdle = countAllocations { window.tick() }
    idleAllocations = measuredIdle ?? 0
    let point = labelPoint(window, "Z")
    let click = countAllocations { window.click(at: point) }
    let clickRequests = window.lastFrameWork.elementRequests
    print("LRC-7 idle requests \(idle) allocations \(idleAllocations); click requests \(clickRequests) allocations \(click ?? -1)")
    #expect(idle == lrcMasterIdleRequests, "idle requests \(idle)")
    #expect(clickRequests == lrcMasterClickRequests, "click requests \(clickRequests)")
    // Allocation counts move by a hundred between runs unless hashing is deterministic (`SWIFT_DETERMINISTIC_HASHING=1`).
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(idleAllocations <= lrcMasterIdleAllocations, "idle allocations \(idleAllocations)")
        #expect((click ?? Int.max) <= lrcMasterClickAllocations, "click allocations \(String(describing: click))")
    }
    withExtendedLifetime(window) {}
}
private let lrcMasterIdleRequests = 12
private let lrcMasterClickRequests = 12
private let lrcMasterIdleAllocations = 0
private let lrcMasterClickAllocations = 3083
#endif
