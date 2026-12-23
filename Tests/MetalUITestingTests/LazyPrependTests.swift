import Foundation
@testable import MetalUI
import MetalUITestSupport
import MetalUITesting
import Observation
import Testing

// Record 520 (`LZ-AC`): an insert at the start of a lazy container whose scroller sits at its top shows the new item, as
// SwiftUI's does (probe `docs/probes/swiftui-lazy-prepend.swift`, whose arm letters are quoted below). Items are 60 long
// with 0 spacing in a 200 x 200 window; ids 0..<20, the inserted ids 100 and up. Every answer is read from the FIRST
// frame after the insert: the scroller's offset (from where the items are drawn) and which item covers the leading edge.

@Observable @MainActor private final class Model {
    var items: [Int] = Array(0..<20)
}

@MainActor private final class Box {
    var id: Int?
    var writes = 0
    var binding: Binding<Int?> { Binding(get: { self.id }, set: { self.id = $0; self.writes += 1 }) }
}

@MainActor private final class Proxy {
    var proxy: ScrollViewProxy?
    func keep(_ proxy: ScrollViewProxy) -> Bool { self.proxy = proxy; return true }
}

private enum Axis2: CaseIterable { case horizontal, vertical }

private enum Modifier { case none, position, anchorStart, anchorBottom, anchorBottomInitial, targets }

private enum Shape { case stack, header, grid, nested, nestedRow }

extension TestWindow {
    /// One frame that draws the model as it now is. A write to an `@Observable` model dirties the window through a
    /// main-actor hop off Apple platforms (CI's Linux run), so a bare `tick()` there could draw nothing new.
    @MainActor fileprivate func redrawNow() {
        window.setNeedsRedraw()
        tick()
    }
}

@MainActor private struct Fixture {
    let window: TestWindow
    let model: Model
    let box: Box
    let proxy: Proxy
    let axis: Axis2
    let shape: Shape

    init(_ axis: Axis2, _ modifier: Modifier = .none, _ shape: Shape = .stack, count: Int = 20) throws {
        let model = Model()
        model.items = Array(0..<count)
        let box = Box()
        let proxy = Proxy()
        self.model = model; self.box = box; self.proxy = proxy; self.axis = axis; self.shape = shape
        let horizontal = axis == .horizontal
        let binding = box.binding
        window = try harnessWindow(size: sz(200, 200)) {
            VStack(spacing: Pixels(0)) {
                ScrollViewReader { reader in
                    let _: Bool = proxy.keep(reader) ?? true
                    Fixture.scroller(horizontal, modifier, shape, model, binding)
                }
            }
        }
        for _ in 0..<4 { window.tick() }
    }

    /// The item `i`: 60 along the scroll axis, its text centred in it.
    private static func item(_ i: Int, _ horizontal: Bool, across: Float) -> some ProposalElement {
        ProposalText("\(i)").frame(width: Pixels(horizontal ? 60 : across), height: Pixels(horizontal ? across : 60))
    }

    @ElementBuilder private static func content(_ horizontal: Bool, _ shape: Shape, _ model: Model,
                                                _ targets: Bool) -> some ProposalElementGroup {
        switch shape {
        case .stack:
            if horizontal {
                LazyHStack(spacing: Pixels(0)) { ForEach(model.items, id: \.self) { item($0, true, across: 200) } }
                    .scrollTargetLayout(isEnabled: targets)
            } else {
                LazyVStack(spacing: Pixels(0)) { ForEach(model.items, id: \.self) { item($0, false, across: 200) } }
                    .scrollTargetLayout(isEnabled: targets)
            }
        case .header:
            if horizontal {
                HStack(spacing: Pixels(0)) {
                    Color.red.frame(width: Pixels(40), height: Pixels(200))
                    LazyHStack(spacing: Pixels(0)) { ForEach(model.items, id: \.self) { item($0, true, across: 200) } }
                }
            } else {
                VStack(spacing: Pixels(0)) {
                    Color.red.frame(width: Pixels(200), height: Pixels(40))
                    LazyVStack(spacing: Pixels(0)) { ForEach(model.items, id: \.self) { item($0, false, across: 200) } }
                }
            }
        case .nested:
            // A header and a lazy stack, each a unit of an outer lazy stack (probe `n1`, `n2`).
            if horizontal {
                LazyHStack(spacing: Pixels(0)) {
                    Color.red.frame(width: Pixels(40), height: Pixels(200))
                    LazyHStack(spacing: Pixels(0)) { ForEach(model.items, id: \.self) { item($0, true, across: 200) } }
                }
            } else {
                LazyVStack(spacing: Pixels(0)) {
                    Color.red.frame(width: Pixels(200), height: Pixels(40))
                    LazyVStack(spacing: Pixels(0)) { ForEach(model.items, id: \.self) { item($0, false, across: 200) } }
                }
            }
        case .nestedRow:
            // The header and the stack in ONE unit of an outer lazy stack (probe `n3`, `n4`).
            if horizontal {
                LazyHStack(spacing: Pixels(0)) {
                    HStack(spacing: Pixels(0)) {
                        Color.red.frame(width: Pixels(40), height: Pixels(200))
                        LazyHStack(spacing: Pixels(0)) { ForEach(model.items, id: \.self) { item($0, true, across: 200) } }
                    }
                }
            } else {
                LazyVStack(spacing: Pixels(0)) {
                    VStack(spacing: Pixels(0)) {
                        Color.red.frame(width: Pixels(200), height: Pixels(40))
                        LazyVStack(spacing: Pixels(0)) { ForEach(model.items, id: \.self) { item($0, false, across: 200) } }
                    }
                }
            }
        case .grid:
            let tracks = [GridItem(.fixed(Pixels(100)), spacing: Pixels(0)), GridItem(.fixed(Pixels(100)), spacing: Pixels(0))]
            if horizontal {
                LazyHGrid(rows: tracks, spacing: Pixels(0)) { ForEach(model.items, id: \.self) { item($0, true, across: 100) } }
                    .scrollTargetLayout(isEnabled: targets)
            } else {
                LazyVGrid(columns: tracks, spacing: Pixels(0)) { ForEach(model.items, id: \.self) { item($0, false, across: 100) } }
                    .scrollTargetLayout(isEnabled: targets)
            }
        }
    }

    private static func scroller(_ horizontal: Bool, _ modifier: Modifier, _ shape: Shape, _ model: Model,
                                 _ binding: Binding<Int?>) -> some Element {
        let targets = modifier == .position || modifier == .targets
        var scroll = ProposalScrollView(horizontal ? .horizontal : .vertical) { content(horizontal, shape, model, targets) }
        switch modifier {
        case .position: scroll = scroll.scrollPosition(id: binding)
        case .anchorStart: scroll = scroll.defaultScrollAnchor(horizontal ? .leading : .top)
        case .anchorBottom: scroll = scroll.defaultScrollAnchor(horizontal ? .trailing : .bottom)
        case .anchorBottomInitial: scroll = scroll.defaultScrollAnchor(horizontal ? .trailing : .bottom, for: .initialOffset)
        case .none, .targets: break
        }
        return scroll
    }

    func scroll(_ points: Float) {
        window.scroll(at: pt(100, 100), byDeltaX: axis == .horizontal ? -points : 0,
                      deltaY: axis == .vertical ? -points : 0)
        for _ in 0..<4 { window.tick() }
    }

    /// Writes the app's own id into the position binding and settles.
    func write(_ id: Int?) {
        box.id = id
        window.window.setNeedsRedraw()
        for _ in 0..<4 { window.tick() }
    }

    /// The first frame after inserting `ids` at the start.
    func insert(_ ids: [Int] = [100]) {
        model.items.insert(contentsOf: ids, at: 0)
        window.redrawNow()
    }

    /// Where each drawn item starts along the scroll axis, relative to the viewport's leading edge.
    func starts() throws -> [Int: Int] {
        var result: [Int: Int] = [:]
        for element in try window.elements(role: .staticText) {
            guard let value = element.value, let id = Int(value) else { continue }
            let frame = element.frame
            let centre = axis == .horizontal ? frame.origin.x.value + frame.size.width.value / 2
                : frame.origin.y.value + frame.size.height.value / 2
            result[id] = Int((centre - 30).rounded())
        }
        return result
    }

    /// The items covering the leading edge (two for a grid line) as `id(start)`, or the first item when none reaches it.
    func lead() throws -> String {
        let all = try starts()
        var covering = all.filter { $0.value <= 0 && $0.value + 60 > 0 }
        if covering.isEmpty, let first = all.values.min() { covering = all.filter { $0.value == first } }
        return covering.sorted { $0.key < $1.key }.map { "\($0.key)(\($0.value))" }.joined(separator: "+")
    }

    /// The scroller's offset: from an old item still drawn, the items before it in the data and the header.
    func offset() throws -> Int {
        let all = try starts()
        let header = shape == .header || shape == .nested || shape == .nestedRow ? 40 : 0
        let perLine = shape == .grid ? 2 : 1
        let (id, start) = try #require(all.min { $0.key < $1.key })
        let index = try #require(model.items.firstIndex(of: id))
        return (index / perLine) * 60 + header - start
    }

    func state() throws -> String { "offset \(try offset()) lead \(try lead())" }
}

/// Arms `a`, `a2`, `c`, `d0`, `e`, `f`: at the top the new item is drawn on the first frame and the offset stays 0.
@Test(arguments: Axis2.allCases) @MainActor private func anInsertAtTheTopShowsTheNewItem(_ axis: Axis2) throws {
    for (name, modifier) in [("a", Modifier.none), ("e", .anchorStart), ("f", .targets), ("d0", .position)] {
        let f = try Fixture(axis, modifier)
        f.insert()
        #expect(try f.state() == "offset 0 lead 100(0)", "\(name)")
        for _ in 0..<4 { f.window.tick() }
        #expect(try f.state() == "offset 0 lead 100(0)", "\(name) settled")
        #expect(f.box.id == nil && f.box.writes == 0, "\(name): \(String(describing: f.box.id)) \(f.box.writes)")
    }
    let back = try Fixture(axis)
    back.scroll(330)
    back.scroll(-330)
    back.insert()
    #expect(try back.state() == "offset 0 lead 100(0)", "a2")
    let fits = try Fixture(axis, count: 2)
    fits.insert()
    #expect(try fits.state() == "offset 0 lead 100(0)", "c")
}

/// Arms `b`, `d`, `e2`, `f2`, `g`, `g2`: anywhere past the top the row on screen stays where it was.
@Test(arguments: Axis2.allCases) @MainActor private func anInsertPastTheTopKeepsWhatIsOnScreen(_ axis: Axis2) throws {
    for (name, modifier) in [("b", Modifier.none), ("e2", .anchorStart), ("f2", .targets), ("d", .position)] {
        let f = try Fixture(axis, modifier)
        f.scroll(330)
        let writes = f.box.writes
        let id = f.box.id
        f.insert()
        #expect(try f.state() == "offset 390 lead 5(-30)", "\(name)")
        for _ in 0..<4 { f.window.tick() }
        #expect(f.box.id == id && f.box.writes == writes, "\(name): \(String(describing: f.box.id))")
    }
    for (name, start) in [("g", 1), ("g2", 30)] {
        let f = try Fixture(axis)
        f.scroll(Float(start))
        f.insert()
        #expect(try f.state() == "offset \(start + 60) lead 0(\(-start))", "\(name)")
    }
}

/// Arms `d1`, `k`: a scroller whose position binding holds an id, the app's or one it reported, keeps that item at the top.
@Test(arguments: Axis2.allCases) @MainActor private func aHeldPositionKeepsItsItemAtTheTop(_ axis: Axis2) throws {
    let written = try Fixture(axis, .position)
    written.write(0)
    written.insert()
    #expect(try written.state() == "offset 60 lead 0(0)", "d1")
    for _ in 0..<4 { written.window.tick() }
    #expect(written.box.id == 0 && written.box.writes == 0, "\(String(describing: written.box.id)) \(written.box.writes)")
    let wheeled = try Fixture(axis, .position)
    wheeled.scroll(120)
    wheeled.scroll(-120)
    #expect(wheeled.box.id == 0, "\(String(describing: wheeled.box.id))")
    let writes = wheeled.box.writes
    wheeled.insert()
    #expect(try wheeled.state() == "offset 60 lead 0(0)", "k")
    for _ in 0..<4 { wheeled.window.tick() }
    #expect(wheeled.box.id == 0 && wheeled.box.writes == writes)
}

/// Arms `h`, `h1`, `h2`: a header before the stack. What matters is the STACK being scrolled, not the scroller: with the
/// offset inside the header (`h1`) the new item is shown and the offset kept.
@Test(arguments: Axis2.allCases) @MainActor private func aHeaderAboveTheStack(_ axis: Axis2) throws {
    let top = try Fixture(axis, .none, .header)
    top.insert()
    #expect(try top.state() == "offset 0 lead 100(40)", "h")
    let inside = try Fixture(axis, .none, .header)
    inside.scroll(20)
    inside.insert()
    #expect(try inside.state() == "offset 20 lead 100(20)", "h1")
    for _ in 0..<4 { inside.window.tick() }
    #expect(try inside.state() == "offset 20 lead 100(20)", "h1 settled")
    let edge = try Fixture(axis, .none, .header)
    edge.scroll(41)
    edge.insert()
    #expect(try edge.state() == "offset 101 lead 0(-1)", "one point into the stack")
    let middle = try Fixture(axis, .none, .header)
    middle.scroll(330)
    middle.insert()
    #expect(try middle.state() == "offset 390 lead 4(-50)", "h2")
}

/// Arms `n1`, `n2`: the stack is a unit of an outer lazy stack, so it asks the nest where the viewport's top is.
@Test(arguments: Axis2.allCases) @MainActor private func aNestedStackAsksWhetherItIsScrolledInto(_ axis: Axis2) throws {
    let above = try Fixture(axis, .none, .nested)
    above.scroll(20)
    above.insert()
    #expect(try above.state() == "offset 20 lead 100(20)", "n1")
    let into = try Fixture(axis, .none, .nested)
    into.scroll(330)
    into.insert()
    #expect(try into.state() == "offset 390 lead 4(-50)", "n2")
    // `n3`, divergence 268: under a header in the SAME unit the stack only knows the unit's start, so it keeps its row.
    // SwiftUI shows the new item with the offset kept.
    let sameUnit = try Fixture(axis, .none, .nestedRow)
    sameUnit.scroll(20)
    sameUnit.insert()
    #expect(try sameUnit.state() == "offset 80 lead 100(-40)", "n3, divergence 268")
    let row = try Fixture(axis, .none, .nestedRow)
    row.scroll(330)
    row.insert()
    #expect(try row.state() == "offset 390 lead 4(-50)", "n4")
}

/// Arms `i`..`i7`: lazy grids of two tracks over 40 items.
@Test(arguments: Axis2.allCases) @MainActor private func aLazyGridAtItsTopShowsTheNewItems(_ axis: Axis2) throws {
    for (name, ids) in [("i", [100]), ("i5", [100, 101])] {
        let f = try Fixture(axis, .none, .grid, count: 40)
        f.insert(ids)
        let expected = ids.count == 1 ? "0(0)+100(0)" : "100(0)+101(0)"
        #expect(try f.lead() == expected, "\(name)")
        #expect(try f.offset() == 0, "\(name)")
    }
    let one = try Fixture(axis, .none, .grid, count: 40)
    one.scroll(330)
    one.insert()
    #expect(try one.lead() == "9(-30)+10(-30)", "i2")
    let two = try Fixture(axis, .none, .grid, count: 40)
    two.scroll(330)
    two.insert([100, 101])
    #expect(try two.state() == "offset 390 lead 10(-30)+11(-30)", "i6")
    let written = try Fixture(axis, .position, .grid, count: 40)
    written.write(0)
    written.insert([100, 101])
    #expect(try written.state() == "offset 60 lead 0(0)+1(0)", "i7")
}

/// Arm `j1` and the pinned end: a bottom-anchored scroller keeps its row while it follows or is at its end; scrolled away
/// to its top it shows the new item, as SwiftUI's does.
@Test(arguments: Axis2.allCases) @MainActor private func anEndAnchoredScrollerHoldsOnlyAtItsEnd(_ axis: Axis2) throws {
    let pinned = try Fixture(axis, .anchorBottom)
    #expect(try pinned.offset() == 1000)
    pinned.insert()
    for _ in 0..<4 { pinned.window.tick() }
    #expect(try pinned.offset() == 1060, "pinned at the end")
    // Content that does not fill the viewport is at its end: the row stays, as before.
    let short = try Fixture(axis, .anchorBottom, count: 2)
    let start = try short.starts()[0]
    short.insert()
    for _ in 0..<4 { short.window.tick() }
    #expect(try short.starts()[0] == start, "short content keeps the last rows at the end")
    // At the end again but no longer following it (`.initialOffset` only), under a header the offset is still inside: the
    // end anchor holds the row although the stack is not scrolled into.
    let returned = try Fixture(axis, .anchorBottomInitial, .header, count: 3)
    #expect(try returned.offset() == 20)
    returned.scroll(-20)
    returned.scroll(20)
    returned.insert()
    #expect(try returned.state() == "offset 80 lead 100(-40)", "at the end, not following")
    let released = try Fixture(axis, .anchorBottom)
    released.scroll(-2000)
    #expect(try released.offset() == 0)
    released.insert()
    #expect(try released.state() == "offset 0 lead 100(0)", "j1")
    for _ in 0..<4 { released.window.tick() }
    #expect(try released.state() == "offset 0 lead 100(0)", "j1 settled")
}

/// A two-axis scroller: a horizontal stack asks for ITS axis's offset, whatever the other is scrolled to.
@Test @MainActor func aTwoAxisScrollerAsksForTheStacksOwnAxis() throws {
    let rows = Rows()
    let window = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ProposalScrollView([.horizontal, .vertical]) {
                VStack(spacing: Pixels(0)) {
                    LazyHStack(spacing: Pixels(0)) {
                        ForEach(rows.items, id: \.self) { ProposalText("\($0)").frame(width: Pixels(60), height: Pixels(200)) }
                    }
                    Color.red.frame(width: Pixels(200), height: Pixels(600))
                }
            }
        }
    }
    for _ in 0..<4 { window.tick() }
    window.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -100)
    for _ in 0..<4 { window.tick() }
    rows.items.insert(100, at: 0)
    window.redrawNow()
    let new = try window.element(label: "100").frame
    #expect(new.origin.x.value + new.size.width.value / 2 == 30, "\(new)")
}

/// The horizontal slot asks about its own end: a two-axis scroller sitting at its bottom does not hold a horizontal
/// stack that is at its leading edge.
@Test @MainActor func aTwoAxisScrollersBottomDoesNotHoldItsHorizontalStack() throws {
    let rows = Rows()
    let window = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ProposalScrollView([.horizontal, .vertical]) {
                VStack(spacing: Pixels(0)) {
                    Color.red.frame(width: Pixels(200), height: Pixels(600))
                    LazyHStack(spacing: Pixels(0)) {
                        ForEach(rows.items, id: \.self) { ProposalText("\($0)").frame(width: Pixels(60), height: Pixels(200)) }
                    }
                }
            }.defaultScrollAnchor(.bottom)
        }
    }
    for _ in 0..<4 { window.tick() }
    window.scroll(at: pt(100, 100), byDeltaX: 4000, deltaY: 0)   // the horizontal axis back to its leading edge
    for _ in 0..<4 { window.tick() }
    rows.items.insert(100, at: 0)
    window.redrawNow()
    let new = try window.element(label: "100").frame
    #expect(new.origin.x.value + new.size.width.value / 2 == 30, "\(new)")
}

@Observable @MainActor private final class Rows {
    var items: [Int] = Array(0..<40)
}

/// Divergence 146 is unchanged: a content `List` at its top keeps the row on top where it was.
@Test @MainActor func aContentListAtItsTopStillKeepsItsRow() throws {
    let rows = Rows()
    let window = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ProposalScrollView {
                List { ForEach(rows.items, id: \.self) { ProposalText("\($0)") } }
            }
        }
    }
    for _ in 0..<4 { window.tick() }
    let before = try window.element(label: "0").frame.origin.y.value
    rows.items.insert(100, at: 0)
    window.redrawNow()
    for _ in 0..<3 { window.tick() }
    let after = try window.element(label: "0").frame.origin.y.value
    // The list scrolled by the new row's height, so row 0 is where it was, less the 10-point inset only the first row has.
    // Shown, the new row would put row 0 a whole row lower.
    #expect(after == before - 10, "\(before) \(after)")
}

/// The same two answers under `ScrollView` (not `ProposalScrollView`): each scroller sets the flag itself.
@Test(arguments: [false, true]) @MainActor func aLegacyScrollViewAnswersTheSame(_ held: Bool) throws {
    let rows = Rows()
    let box = Box()
    let binding = box.binding
    let window = try harnessWindow(size: sz(200, 200)) {
        ScrollView {
            LazyVStack(spacing: Pixels(0)) {
                ForEach(rows.items, id: \.self) { ProposalText("\($0)").frame(width: Pixels(200), height: Pixels(60)) }
            }.scrollTargetLayout()
        }.scrollPosition(id: binding)
    }
    for _ in 0..<4 { window.tick() }
    if held {
        box.id = 0
        window.window.setNeedsRedraw()
        for _ in 0..<4 { window.tick() }
    }
    rows.items.insert(100, at: 0)
    window.redrawNow()
    let frame = try window.element(label: held ? "0" : "100").frame
    #expect(frame.origin.y.value + frame.size.height.value / 2 == 30, "\(frame)")
}
