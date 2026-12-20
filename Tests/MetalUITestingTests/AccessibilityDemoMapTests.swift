import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIDemoContent
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 522, Task 6 (`UV-B`, `UV-C`, `UV-D`): the touch accessibility map and the core's scroll entry against the real demo
// trees, not hand-made ones. Counts and ids, never time. Every window has a client, so the tree is published every frame.

@MainActor private func settle(_ w: TestWindow, frames: Int = 6) { for _ in 0..<frames { w.window.setNeedsRedraw(); w.tick() } }
private let activeClient = HeadlessPlatformWindow.Options(accessibilityClientActive: true)
private let phone = sz(390, 844)
#if os(Windows)
private let windowsStack1MiB = true
#else
private let windowsStack1MiB = false
#endif

/// The demos with a touch tree worth checking, by name. Each builds its own window at the iPhone's size.
enum RealTree: String, CaseIterable, CustomTestStringConvertible {
    case demo, controls, table, lazy, menus, overlays, textInput, display, outlineInAScroller, selectableList
    var testDescription: String { rawValue }

    @MainActor func window() throws -> TestWindow {
        let w: TestWindow
        switch self {
        case .demo: w = try harnessWindow(size: phone, options: activeClient) { demoContent() }
        case .controls: w = try harnessWindow(size: phone, options: activeClient) { controlsDemoContent() }
        case .table: w = try harnessWindow(size: phone, options: activeClient) { tableDemoContent() }
        case .lazy: w = try harnessWindow(size: phone, options: activeClient) { lazyContainersDemoContent() }
        case .menus: w = try harnessWindow(size: phone, options: activeClient) { menusDemoContent() }
        case .overlays: w = try harnessWindow(size: phone, options: activeClient) { overlaysDemoContent() }
        case .textInput: w = try harnessWindow(size: phone, options: activeClient) { textInputDemoContent() }
        case .display: w = try harnessWindow(size: phone, options: activeClient) { accessibilityDisplayDemoContent() }
        case .outlineInAScroller: w = try harnessWindow(size: phone, options: activeClient) { ProposalScrollView { outlineDemoContent() } }
        case .selectableList:
            w = try harnessWindow(size: phone, options: activeClient) {
                ProposalScrollView {
                    List(selection: Binding<Int?>(get: { 1 }, set: { _ in })) {
                        ForEach(Array(0..<4), id: \.self) { i in HStack { Text("Item \(i)"); Button("Go \(i)") { } }.tag(i) }
                    }
                }
            }
        }
        settle(w)
        return w
    }
}

/// Every key reachable from the roots, depth first, with its container.
private func reachable(_ map: TouchAccessibilityMap) -> [(key: TouchAccessibilityKey, item: TouchAccessibilityItem, parent: TouchAccessibilityKey?)] {
    var found: [(TouchAccessibilityKey, TouchAccessibilityItem, TouchAccessibilityKey?)] = []
    func walk(_ keys: [TouchAccessibilityKey], _ parent: TouchAccessibilityKey?) {
        for key in keys {
            guard let item = map.item(key) else { continue }
            found.append((key, item, parent))
            walk(item.children, key)
        }
    }
    walk(map.roots, nil)
    return found
}

/// **The real map is one tree, and each node is read once (`UV-B`, `UV-C`).** On every demo: a key has an item, appears once, and
/// `parent(of:)` is the container that lists it; a self element is the first child of its own node and its parent is that node; an
/// element has no children and a container is no element; the element for a node is a real element; a list row has no self
/// element (its content carries the press, so a self element read it twice). Mutation: allow the row's self element.
@Test(arguments: RealTree.allCases) @MainActor func theRealMapIsOneTreeAndEachNodeIsReadOnce(_ tree: RealTree) throws {
    let w = try tree.window()
    let published = w.window.accessibility.lastPublished
    let map = TouchAccessibilityMap(published)
    let all = reachable(map)
    #expect(!all.isEmpty, "\(tree) publishes something")
    #expect(Set(all.map(\.key)).count == all.count, "\(tree): no key is reachable twice")
    for entry in all {
        #expect(map.parent(of: entry.key) == entry.parent, "\(tree): parent of \(entry.key)")
        #expect(entry.item.isElement == entry.item.children.isEmpty || !entry.item.isElement, "\(tree): an element has no children")
        if entry.key.facet == .itself {
            #expect(entry.parent == TouchAccessibilityKey(entry.key.id), "\(tree): a self element hangs under its own node")
            #expect(map.item(TouchAccessibilityKey(entry.key.id))?.children.first == entry.key, "\(tree): and is first")
            #expect(entry.item.isElement)
            #expect(map.element(for: entry.key.id) == entry.key, "\(tree): the element for the node is its self element")
            #expect(published.nodes[entry.key.id]?.role != .row || published.nodes[entry.key.id]?.rowIndex != nil,
                    "\(tree): a list row has no self element")
        }
        if let element = map.element(for: entry.key.id), entry.key.facet == .node {
            #expect(map.item(element)?.isElement == true, "\(tree): the element for \(entry.key) is an element")
        }
    }
    for root in map.roots { #expect(map.parent(of: root) == nil, "\(tree): a root has no parent") }
}

/// **The default demo is readable (`UV-B`):** every element has a label or a value, and the stepper and the list are there.
/// Mutation: drop a label in the map (the first assertion names it).
@Test @MainActor func everyElementOfTheDefaultDemoHasALabelOrAValue() throws {
    let w = try RealTree.demo.window()
    let map = TouchAccessibilityMap(w.window.accessibility.lastPublished)
    let elements = reachable(map).filter { $0.item.isElement }
    #expect(elements.count > 10)
    for entry in elements {
        #expect(entry.item.label != nil || entry.item.value != nil, "nameless element \(entry.key)")
    }
    let labels = elements.compactMap(\.item.label)
    #expect(labels.contains("Increment") && labels.contains("Decrement"))
    #expect(labels.contains { $0.hasPrefix("Row 1 of 500") })
}

/// **A selectable list's rows are their content, once each (`UV-B` 5.3).** Alloy-shaped rows: a text and a button. Three elements
/// per row would be a self element, the text and the button. The text carries the row's selection and press, the button its own.
/// Mutation: allow the row's self element.
@Test @MainActor func aSelectableListRowIsItsContentOnce() throws {
    let w = try RealTree.selectableList.window()
    let map = TouchAccessibilityMap(w.window.accessibility.lastPublished)
    let elements = reachable(map).filter { $0.item.isElement }
    #expect(elements.map { $0.item.label } == ["Item 0", "Go 0", "Item 1", "Go 1", "Item 2", "Go 2", "Item 3", "Go 3"])
    let text = try #require(elements.first { $0.item.label == "Item 1" })
    #expect(text.item.traits == [.staticText, .selected])
    let rowNode = try #require(map.parent(of: text.key)).id
    #expect(rowNode != text.key.id && text.item.activation == .press(rowNode), "the text carries its row's press: \(String(describing: text.item.activation))")
    let button = try #require(elements.first { $0.item.label == "Go 1" })
    #expect(button.item.activation == .press(button.key.id), "the button keeps its own press")
}

/// **An outline row's first element is a button and a header and says expanded (spec 2.3, `UV-B`).** The real demo tree in a
/// scroller. The folder's other elements and the files are not headers; a collapsed folder says collapsed. Mutation: drop `.header`.
@Test @MainActor func anOutlineFolderIsAHeaderThatSaysExpanded() throws {
    let w = try RealTree.outlineInAScroller.window()
    let map = TouchAccessibilityMap(w.window.accessibility.lastPublished)
    let elements = reachable(map).filter { $0.item.isElement }
    let folder = try #require(elements.first { $0.item.label == "module0" }).item
    #expect(folder.isExpanded == true && folder.traits.isSuperset(of: [.button, .header, .staticText]), "got \(folder.traits)")
    #expect(folder.customActions.map(\.name).contains("Collapse") || folder.customActions.map(\.name).contains("Expand") || folder.activation != nil)
    let file = try #require(elements.first { $0.item.label == "file0.swift" }).item
    #expect(!file.traits.contains(.header) && file.isExpanded == nil, "got \(file.traits)")
}

/// **A content `List` with no scroll context publishes its table and no rows, and with one it publishes them (`AB-X` rule 1; note 6).**
/// The outline demo's `List` sits in no scroller, so VoiceOver finds an empty list however many frames pass; wrapped in one it has its
/// rows. The glyph count shows the rows are drawn in both. A finding for the closeout, not a change: the core's ruling.
@Test @MainActor func aContentListWithNoScrollContextPublishesNoRowsAtAnyFrame() throws {
    for frames in [1, 6, 40] {
        let bare = try harnessWindow(size: phone, options: activeClient) { outlineDemoContent() }
        settle(bare, frames: frames)
        let tree = bare.window.accessibility.lastPublished
        #expect(!tree.nodes.values.contains { $0.role == .row }, "no rows after \(frames) frames")
        #expect(bare.allGlyphs.count > 100, "yet the rows are drawn")
        let wrapped = try harnessWindow(size: phone, options: activeClient) { ProposalScrollView { outlineDemoContent() } }
        settle(wrapped, frames: frames)
        #expect(wrapped.window.accessibility.lastPublished.nodes.values.contains { $0.role == .row }, "rows after \(frames) frames in a scroller")
    }
}

/// **A real data table keeps its counts, its header row and its cell positions (`UV-B` 5.4).** Mutation: drop a column index.
@Test @MainActor func theRealTableIsADataTable() throws {
    let w = try RealTree.table.window()
    let published = w.window.accessibility.lastPublished
    let map = TouchAccessibilityMap(published)
    let all = reachable(map)
    let table = try #require(all.first { $0.item.container == .dataTable })
    #expect((table.item.rowCount ?? 0) > 100 && (table.item.columnCount ?? 0) > 2)
    let headers = all.filter { published.nodes[$0.key.id]?.role == .columnHeader }
    #expect(headers.count >= 3)
    #expect(headers.allSatisfy { $0.item.rowIndex == nil && $0.item.columnIndex != nil && $0.item.traits.contains(.header) })
    let cells = all.filter { $0.item.isElement && published.nodes[$0.key.id]?.role == .cell }
    #expect(cells.count > 10)
    #expect(cells.allSatisfy { $0.item.rowIndex != nil && $0.item.columnIndex != nil })
    // a row of a data table keeps its own element, which carries the row's actions
    let rowElement = try #require(all.first { $0.key.facet == .itself && published.nodes[$0.key.id]?.role == .row })
    #expect(rowElement.item.rowIndex != nil && rowElement.item.activation != nil)
}

// MARK: - the scroll entry on the real demo

/// The offset of the first scroller that has anything to scroll.
@MainActor private func firstScrollOffset(_ w: TestWindow) throws -> Double {
    let box = try #require(w.window.lastHitboxes.first { $0.scroll != nil && $0.scrollContent.height.value + $0.scrollContent.width.value > 0 })
    return try #require(w.window.stateTable.peek(box.id, as: ScrollState.self)).offset
}

/// **A reveal in the real demo's list finds the list's scroller and shows the row (`UV-D`).** The last realised row is beyond the fold.
/// **No real tree needs the published-parent walk** (Task 6, note 5): a census of every node beyond the fold in ten real demo trees
/// revealed the same nodes with the walk replaced by `nil` (the differences were the census's own ordering), and this test passes
/// without it.
@Test @MainActor func aRevealOfTheDemosLastRealisedRowScrollsTheList() throws {
    let w = try RealTree.demo.window()
    let tree = w.window.accessibility.lastPublished
    let rows = tree.nodes.filter { $0.value.value?.hasPrefix("Row ") == true || $0.value.label?.hasPrefix("Row ") == true }
    let last = try #require(rows.max { (tree.geometry[$0.key]?.frame.minY.value ?? 0) < (tree.geometry[$1.key]?.frame.minY.value ?? 0) })
    let viewportBottom = tree.geometry.values.map { $0.visibleFrame.maxY.value }.max() ?? 0
    #expect(tree.geometry[last.key]?.frame.minY.value ?? 0 >= viewportBottom, "the row lies beyond what shows")
    let before = try firstScrollOffset(w)
    let status = w.window.handleAccessibilityScroll(.reveal(last.key))
    settle(w, frames: 3)
    #expect(status != nil, "the scroller was found")
    #expect(try firstScrollOffset(w) > before)
    let after = w.window.accessibility.lastPublished
    let frame = try #require(after.geometry[last.key]).visibleFrame
    #expect(frame.size.height.value > 0, "and the row shows now")
}

/// **A popover's content over a short page does not scroll the page under it, on the real menus demo (`UV-D`, the layer test).**
/// The page's viewport is 120 points and the popover reaches below it. Mutation: drop the layer test in `scrollerIndex`.
@Test(.enabled(if: !windowsStack1MiB, "the whole menus demo inside a scroller needs 1 034 576 bytes of debug stack for its first frame (`StackMeter`, macOS arm64), over a Windows worker's 1 MiB (CI crashed at `layOutPopover`); the bare demo is 705 520 and is in the census")) @MainActor
func theMenusDemosPopoverDoesNotScrollItsPage() throws {
    let w = try harnessWindow(size: phone, options: activeClient) {
        ProposalScrollView { menusDemoContent() }.frame(width: Pixels(390), height: Pixels(120)).frame(width: Pixels(390), height: Pixels(844), alignment: .top)
    }
    settle(w)
    try w.performAccessibilityAction(.press, on: try w.element(label: "Show popover"))
    settle(w)
    let inside = try w.element(label: "A popover")
    let tree = w.window.accessibility.lastPublished
    let geometry = try #require(tree.geometry[inside.id])
    #expect(geometry.layer > 0, "its own layer")
    #expect(geometry.frame.maxY.value > 120, "it reaches below the page's viewport: \(geometry.frame)")
    let before = try firstScrollOffset(w)
    #expect(w.window.handleAccessibilityScroll(.reveal(inside.id)) == nil)
    #expect(try firstScrollOffset(w) == before)
}

/// **A page swipe in a real lazy list pages by a viewport, and the opposite swipe goes back (`UV-D`).** A node outside every
/// scroller (a section title) pages nothing, which is what real VoiceOver met when its cursor stood on one after a page: the answer
/// is `nil`, so UIKit tries the parent. Mutation: page `.above` as `.below`.
@Test @MainActor func aPageBelowThenAboveReturnsTheRealListAndATitleOutsideAScrollerPagesNothing() throws {
    let w = try RealTree.lazy.window()
    func node(_ prefix: String) throws -> AccessibilityNodeID {
        try #require(w.window.accessibility.lastPublished.nodes.first { ($0.value.label ?? $0.value.value ?? "").hasPrefix(prefix) }?.key)
    }
    func offset() throws -> Double {
        w.window.lastHitboxes.filter { $0.scroll != nil && $0.scrollContent.height.value > 0 }
            .reduce(0.0) { $0 + (w.window.stateTable.peek($1.id, as: ScrollState.self)?.offset ?? 0) }   // every scroller's, summed
    }
    // The stack section's second row, by its exact text: a prefix also names "Row 2500" (a button in the horizontal carousel, no
    // vertical scroller around it) and the other sections' rows, and the dictionary's order picked one of them.
    let row = try #require(w.window.accessibility.lastPublished.nodes.first { $0.value.label == nil && $0.value.value == "Row 2" }?.key)
    let start = try offset()
    #expect(w.window.handleAccessibilityScroll(.page(row, .below)) != nil)
    settle(w, frames: 3)
    let down = try offset()
    #expect(down > start)
    #expect(w.window.handleAccessibilityScroll(.page(row, .above)) != nil)
    settle(w, frames: 3)
    // Not `== start`: the real list's reported viewport is 18 points shorter once scrolled (a pinned header clips its top), so the
    // page back is one viewport of that, a finding of Task 6 (the page is not exactly reversible).
    #expect(try offset() < down, "the opposite page goes back")
    let title = try node("LazyHGrid")
    #expect(w.window.handleAccessibilityScroll(.page(title, .above)) == nil)
}

/// **A presented popover's layout frame stays small: the menus demo with its popover open lays out in a debug stack ceiling (`HP-O`,
/// record 522 "Fix after integration (CI, second run)").** `PopoverModifier.layOutPopover` sits on the recursive layout path, and one
/// function holding the `AnchoredPresentation` temporaries of all four kinds grew it until a Windows worker (1 MiB) overflowed.
/// `StackMeter` is a no-op in release, where the test is skipped. Read on macOS arm64: 782 848 bytes, 848 928 with the four kinds inline
/// in `layOutPopover` as before. **Mutation:** build the four kinds inline in `layOutPopover` again (reddens at 848 928).
@Test(.enabled(if: StackMeter.isEnabled)) @MainActor func aPresentedPopoverCostsALayoutFrameNotFour() throws {
    let (_, bytes, _) = try StackMeter.measuring { () throws -> TestWindow in
        let w = try harnessWindow(size: phone, options: activeClient) { menusDemoContent() }
        settle(w)
        try w.performAccessibilityAction(.press, on: try w.element(label: "Show popover"))
        settle(w)
        return w
    }
    #expect(bytes < 800_000, "bytes of stack with a popover open: \(bytes)")
}
