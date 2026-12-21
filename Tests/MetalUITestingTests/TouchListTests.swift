import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// `UC-E`: on a touch window a content `List` draws SwiftUI's iPad sidebar look and a standalone `DisclosureGroup` its iOS row
// (spec §3.3; probe `swiftui-ios-list-popover.swift` `IOS-L4`, `L5`, `IOS-D`). Each test names the mutation that reddens it.

private struct TNode: Identifiable {
    var id: String
    var kids: [TNode]?
}
private func tree() -> [TNode] {
    [TNode(id: "Top", kids: [TNode(id: "Kid"), TNode(id: "Sub", kids: [TNode(id: "Deep")])]), TNode(id: "Flat")]
}

@MainActor private final class TModel {
    var open: Set<String> = ["Top", "Sub"]
    var selection: String?
    var toggles = 0
    func binding(_ id: String) -> Binding<Bool> {
        Binding(get: { self.open.contains(id) }, set: { value in
            self.toggles += 1
            if value { self.open.insert(id) } else { self.open.remove(id) }
        })
    }
    var selected: Binding<String?> { Binding(get: { self.selection }, set: { self.selection = $0 }) }
}

private struct TRow: Component {
    let node: TNode
    let model: TModel
    @ElementBuilder var content: some ElementGroup {
        if let kids = node.kids {
            DisclosureGroup(isExpanded: model.binding(node.id)) {
                ForEach(kids) { TRow(node: $0, model: model) }
            } label: { Text(node.id) }
        } else {
            Text(node.id)
        }
    }
}

@MainActor private func listWindow(_ model: TModel, traits: PlatformInterfaceTraits = .touch, selecting: Bool = true,
                                   width: Float = 300) throws -> TestWindow {
    let nodes = tree()
    let w = try harnessWindow(size: sz(width, 500), options: .init(interfaceTraits: traits)) {
        ProposalScrollView {
            if selecting {
                List(selection: model.selected) { ForEach(nodes) { TRow(node: $0, model: model) } }
            } else {
                List { ForEach(nodes) { TRow(node: $0, model: model) } }
            }
        }
    }
    for _ in 0..<4 { w.tick() }
    return w
}

@MainActor private func label(_ w: TestWindow, _ name: String) throws -> TestElement {
    let found = try w.elements(role: .staticText).first { $0.value == name }
    return try #require(found, "no label \(name)")
}

@MainActor private func centre(_ element: TestElement) -> Point<Pixels> {
    pt(element.frame.origin.x.value + element.frame.size.width.value / 2, element.frame.origin.y.value + element.frame.size.height.value / 2)
}

@MainActor private func soft(_ body: () throws -> String) -> String { (try? body()) ?? "?" }

/// **Rows are 52 high and labels sit at 32, 52 and 72** (`IOS-L4`, `L5`): a group's label and a leaf's at depth 0 are both at 32,
/// 20 more for each level. Mutation: the desktop's 12-point indent in `ListRowMetrics.touch`.
@Test @MainActor func rowsAre52AndLabelsIndentBy20() throws {
    let w = try listWindow(TModel())
    let names = ["Top", "Kid", "Sub", "Deep", "Flat"]
    let frames = try names.map { try label(w, $0).frame }
    #expect(frames[0].origin.x.value == 32, "Top at \(frames[0].origin.x)")
    #expect(frames[1].origin.x.value == 52, "Kid at \(frames[1].origin.x)")
    #expect(frames[2].origin.x.value == 52, "Sub at \(frames[2].origin.x)")
    #expect(frames[3].origin.x.value == 72, "Deep at \(frames[3].origin.x)")
    #expect(frames[4].origin.x.value == 32, "Flat at \(frames[4].origin.x)")
    let centres = frames.map { $0.origin.y.value + $0.size.height.value / 2 }
    for index in 1..<centres.count {
        #expect(abs((centres[index] - centres[index - 1]) - 52) < 0.6, "row \(index) is \(centres[index] - centres[index - 1]) below the last")
    }
    let desktop = try listWindow(TModel(), traits: .desktop)
    let desktopFrames = try names.map { try label(desktop, $0).frame }
    #expect(desktopFrames[1].origin.x.value - desktopFrames[0].origin.x.value != 20, "a desktop list keeps its own indent")
    let desktopCentres = desktopFrames.map { $0.origin.y.value + $0.size.height.value / 2 }
    #expect(abs((desktopCentres[1] - desktopCentres[0]) - 32) < 0.6, "a desktop row is 32 high")
}

/// **The selection is a capsule of the row, inset 16** (`IOS-L5`), and a taller row's is still a capsule (its radius half its
/// height, not the fixed 26). Mutations: the desktop's inset 10; `highlightIsCapsule` false (a fixed radius). A fixed radius 8
/// alone changes nothing, the capsule overwriting it.
@Test @MainActor func theSelectionIsACapsuleInset16() throws {
    let model = TModel()
    model.selection = "Kid"
    let w = try listWindow(model)
    let big = try listWindow(model, traits: PlatformInterfaceTraits(idiom: .touch, textSize: .accessibility5))
    let tall = try #require(big.allRects.first { $0.cornerRadii.topLeft > 26 && $0.bounds.size.height > 60 }, "no tall capsule")
    #expect(tall.cornerRadii.topLeft == tall.bounds.size.height / 2, "radius \(tall.cornerRadii.topLeft) height \(tall.bounds.size.height)")
    let accent = Color(.accent).resolved(theme: w.window.theme, scheme: .light).toRgba()
    let fills = w.allRects.filter { rect in
        let c = Hsla(h: rect.background.h, s: rect.background.s, l: rect.background.l, a: rect.background.a).toRgba()
        return rect.background.a > 0.9 && abs(c.r - accent.r) < 0.02 && abs(c.g - accent.g) < 0.02 && abs(c.b - accent.b) < 0.02
            && rect.bounds.size.height > 20 && rect.bounds.size.height < 80
    }
    let fill = try #require(fills.first, "no accent fill among \(w.allRects.count) rects")
    #expect(fill.bounds.origin.x == 16 && fill.bounds.size.width == 300 - 32, "x \(fill.bounds.origin.x) width \(fill.bounds.size.width)")
    #expect(fill.bounds.size.height == 52, "height \(fill.bounds.size.height)")
    #expect(fill.cornerRadii.topLeft == 26, "radius \(fill.cornerRadii.topLeft)")
}

/// **A press on the chevron toggles and a press elsewhere selects** (`IOS-L4`; the chevron cell is 44 wide, its centre 22 from
/// the capsule's trailing edge). Mutation: the chevron cell takes no click (or the row takes every click).
@Test @MainActor func aTapOnTheChevronTogglesAndOnTheRowSelects() throws {
    let model = TModel()
    let w = try listWindow(model)
    let top = try label(w, "Top")
    let y = top.frame.origin.y.value + top.frame.size.height.value / 2
    w.click(at: pt(300 - 16 - 22, y))
    #expect(model.toggles == 1 && !model.open.contains("Top"), "the chevron toggled: \(model.toggles) \(model.open)")
    #expect(model.selection == nil, "and did not select: \(String(describing: model.selection))")
    for _ in 0..<4 { w.tick() }
    let again = try label(w, "Top")
    w.click(at: centre(again))
    #expect(model.selection == "Top", "a press on the label selects: \(String(describing: model.selection))")
    #expect(model.toggles == 1, "and does not toggle: \(model.toggles)")
}

/// **In a list with no selection a press on the whole group row toggles** (`UC-E`). Mutation: no whole-row click.
@Test @MainActor func aTapOnAGroupRowWithNoSelectionToggles() throws {
    let model = TModel()
    let w = try listWindow(model, selecting: false)
    w.click(at: centre(try label(w, "Top")))
    #expect(model.toggles == 1 && !model.open.contains("Top"), "\(model.toggles) \(model.open)")
    for _ in 0..<4 { w.tick() }
    let top = try label(w, "Top")
    w.click(at: pt(150, top.frame.origin.y.value + top.frame.size.height.value / 2))   // the empty middle of the row
    #expect(model.toggles == 2 && model.open.contains("Top"), "an empty part of the row toggles too: \(model.toggles)")
}

/// **A row grows with its text** (`IOS-F2`: a row is at least 52 and as tall as its label). Mutation: a fixed 52 height.
@Test @MainActor func aRowGrowsWithItsText() throws {
    let big = PlatformInterfaceTraits(idiom: .touch, textSize: .accessibility5)
    let w = try listWindow(TModel(), traits: big)
    let first = try label(w, "Top").frame, second = try label(w, "Kid").frame
    let pitch = (second.origin.y.value + second.size.height.value / 2) - (first.origin.y.value + first.size.height.value / 2)
    #expect(pitch > 60, "rows at accessibility5 are \(pitch) apart")
}

/// **Under right-to-left the chevron is at the other end from the label, as it is in a left-to-right list** (it mirrors).
/// Mutation: place the cell before the label whatever the direction.
@Test @MainActor func theChevronIsTrailingUnderRightToLeftToo() throws {
    let model = TModel()
    let w = try harnessWindow(size: sz(300, 500), options: .init(interfaceTraits: .touch)) {
        ProposalScrollView {
            List(selection: model.selected) { ForEach(tree()) { TRow(node: $0, model: model) } }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
    for _ in 0..<4 { w.tick() }
    let top = try label(w, "Top")
    let y = top.frame.origin.y.value + top.frame.size.height.value / 2
    // The label is at the right (leading) end and the chevron cell at the left: a press near the left edge toggles.
    #expect(top.frame.origin.x.value > 150, "the label starts at the right: \(top.frame.origin.x)")
    w.click(at: pt(16 + 22, y))
    #expect(model.toggles == 1, "the chevron is at the left, the trailing edge of a right-to-left row: \(model.toggles)")
}

/// **A group keeps its state and its ids on touch**, and the slot of its `@State` stays where the outline index looks for it
/// (a standalone group's own iOS row is not built yet, `UC-E`). Mutation: add a stored property before `local` in the body.
@Test @MainActor func aGroupKeepsItsStateAndItsIdsOnTouch() throws {
    #expect(DisclosureSlot.ordinal == 3, "the uncontrolled slot is the fourth stored property: \(DisclosureSlot.ordinal)")
    let w = try harnessWindow(size: sz(300, 300), options: .init(interfaceTraits: .touch)) {
        VStack(alignment: .leading, spacing: Pixels(0)) {
            DisclosureGroup("Advanced") { Text("Inside") }
        }
    }
    for _ in 0..<3 { w.tick() }
    let row = try #require(try w.elements(role: .disclosureTriangle).first)
    try w.click(row)
    for _ in 0..<3 { w.tick() }
    #expect((try? label(w, "Inside")) != nil)
    for _ in 0..<5 { w.window.setNeedsRedraw(); w.tick() }
    #expect((try? label(w, "Inside")) != nil, "the state survives redraws")
    #expect(try w.elements(role: .disclosureTriangle).first?.value == "1", "and the row publishes it open")
    w.setInterfaceTraits(.desktop)
    #expect((try? label(w, "Inside")) != nil, "and a change of idiom: the group stays open")
}

/// **A retained row is rebuilt when the traits change** (`UC-A`): a desktop list turned touch has 52-point rows. Mutation:
/// read the idiom outside the layout (a stale engine value).
@Test @MainActor func aRetainedRowIsRebuiltWhenTheTraitsChange() throws {
    let w = try listWindow(TModel(), traits: .desktop)
    let before = try label(w, "Kid").frame, beforeTop = try label(w, "Top").frame
    #expect(abs((before.origin.y.value - beforeTop.origin.y.value) - 32) < 0.6)
    w.setInterfaceTraits(.touch)
    for _ in 0..<3 { w.tick() }
    let after = try label(w, "Kid").frame, afterTop = try label(w, "Top").frame
    #expect(abs((after.origin.y.value - afterTop.origin.y.value) - 52) < 0.6, "\(after.origin.y.value - afterTop.origin.y.value)")
    #expect(afterTop.origin.x.value == 32)
}
