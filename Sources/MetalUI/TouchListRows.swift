import MetalUICore
import MetalUILayout

// The iOS list rows and disclosure chevrons (`UC-E`, spec §3.3): on a touch window a content `List` draws SwiftUI's iPad sidebar
// look (`docs/probes/swiftui-ios-list-popover.swift`, `IOS-L4`, `L5`) and a standalone `DisclosureGroup` its iOS row (`IOS-D`).

/// A content list's row geometry (`UC-E`): the numbers `ListRowChrome` reads. `.desktop` is the macOS sidebar's (`P-L1`..`P-L4`).
struct ListRowMetrics: Equatable {
    /// A row is at least this high.
    var rowHeight: Double
    /// The first row sits this far below the list's top.
    var topInset: Double
    /// Each level of depth indents by this much.
    var indentPerLevel: Double
    /// A leaf's label x at depth 0 in a list with a hierarchy.
    var hierarchicalLeading: Double
    /// A row's label x in a list with no hierarchy.
    var flatLeading: Double
    /// The chevron cell's width.
    var chevronCell: Double
    /// The selection highlight's inset from the list's edge on each side.
    var highlightInset: Double
    /// The highlight's corner radius, unless it is a capsule.
    var highlightRadius: Double
    /// Whether the highlight is a capsule of the row's own height.
    var highlightIsCapsule: Bool
    /// Whether the chevron is at the trailing edge, after the label, and the label starts at the same x as a leaf's.
    var isChevronTrailing: Bool
    /// How far a row's content stops short of the list's trailing edge.
    var trailingInset: Double

    static let desktop = ListRowMetrics(
        rowHeight: 32, topInset: 10, indentPerLevel: 12, hierarchicalLeading: 25, flatLeading: 16, chevronCell: 13,
        highlightInset: 10, highlightRadius: 8, highlightIsCapsule: false, isChevronTrailing: false, trailingInset: 0)

    /// `IOS-L4`, `L5`: 52-point rows, labels at 32 and 20 more per level, a capsule inset 16, a trailing 44-point chevron cell whose
    /// centre is 22 from the capsule's edge.
    static let touch = ListRowMetrics(
        rowHeight: 52, topInset: 10, indentPerLevel: 20, hierarchicalLeading: 32, flatLeading: 32, chevronCell: 44,
        highlightInset: 16, highlightRadius: 26, highlightIsCapsule: true, isChevronTrailing: true, trailingInset: 16)

    /// Where a row's content starts: a label row's chevron cell at `12 + 12 * depth` on the desktop, any other row at
    /// `25 + 12 * depth` in a list with a hierarchy and 16 in a flat one; on touch a header and a leaf alike.
    func leading(depth: Int, isHeader: Bool, hierarchical: Bool) -> Double {
        if isHeader && !isChevronTrailing { return 12 + indentPerLevel * Double(depth) }
        return hierarchical ? hierarchicalLeading + indentPerLevel * Double(depth) : flatLeading
    }
}

/// The chevron of a touch disclosure row: the accent colour, white over a selected row (`.increased`).
struct TouchDisclosureChevron: Component {
    let isExpanded: Bool
    let width: Double
    @Environment(\.backgroundProminence) var prominence
    @Environment(\.tint) var tint

    var content: some ElementGroup {
        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(prominence == .increased ? Color.white : (tint ?? Color(.accent)))
            .frame(width: Pixels(Float(width)))
            .accessibilityHidden(true)
    }
}

extension DisclosureGroupBody {
    /// The label row inside a touch content `List` (`UC-E`): the label, then the chevron at the trailing edge in a 44-point cell. A
    /// press on the cell toggles, a press elsewhere is the list's and selects; in a list with no selection the whole row toggles.
    /// A ⌥-click on the chevron cascades, as on the desktop.
    @ElementBuilder func touchListHeader(cascade: (@MainActor (Bool) -> Void)?, metrics: ListRowMetrics,
                                         wholeRowToggles: Bool) -> some ElementGroup {
        let open = isExpanded
        let toggle = self.toggle
        let cell = TouchDisclosureChevron(isExpanded: open, width: metrics.chevronCell)
            .frame(height: Pixels(Float(metrics.rowHeight)))
            .onClick {
                if let cascade, ClickDispatch.modifiers == .option { cascade(!open) } else { toggle() }
            }
        // `if`/`else` branches, not a modifier that may be a no-op: a row click written here would swallow the list's own
        // selection press, so the whole-row toggle exists only in a list with no selection.
        if wholeRowToggles {
            Box {
                HStack(alignment: .center, spacing: Pixels(0)) {
                    label
                    Spacer()
                    cell
                }
            }
            .onClick { toggle() }
        } else {
            HStack(alignment: .center, spacing: Pixels(0)) {
                label
                Spacer()
                cell
            }
        }
    }
}

extension DisclosureGroupBody {
    /// `lazyTreeFlattenBody` inside a touch content `List` (`UC-E`): the same units, the label row being `touchListHeader`. A
    /// copy rather than a branch of the desktop's function, whose allocations a desktop list's pin holds.
    func touchListFlattenBody(into sources: inout [any LazyUnitSource], parent: GlobalElementID,
                              pass: inout LayoutPass) -> Bool {
        var cursor = sources.count
        let id = enterComponent(under: parent, at: &cursor, pass: &pass)
        let stack = GlobalElementID.child(of: id, at: 0, name: nil)
        var marked = self
        marked.inputMark = id   // `OG-P`
        let body = marked
        let request = OutlineCascade.context?.request
        let disclosure = LazyDisclosure(
            isExpanded: { body.isExpanded },
            set: { want in if body.isExpanded != want { body.toggle() } },
            cascade: { want in
                if let request { request(id, want) } else if body.isExpanded != want { body.toggle() }
            })
        var level: [any LazyUnitSource] = [
            LazyLegacyStaticSource(
                group: marked.touchListHeader(cascade: disclosure.cascade, metrics: ListRowChrome.metrics,
                                              wholeRowToggles: ListRowChrome.rowToggles),
                marksHeader: true, disclosure: disclosure)]
        let slot = GlobalElementID(component: .positional(1), parent: stack)
        let cascade = OutlineCascade.direction(for: id)
        var open = isExpanded
        if let cascade, let context = OutlineCascade.context {
            if cascade != open {
                context.queue(id) { if body.isExpanded != cascade { body.toggle() } }
            }
            if cascade { open = true }
        }
        if open {
            pass.frame.stateTable.noteProduced(slot)
            pass.frame.lazyWork.contentEvaluations += 1
            guard var nested = OutlineCascade.forcing(cascade, { lazyNestedTable(makeContent(), scope: slot, pass: &pass).map { LazyNestedSource(scope: slot, table: $0) } })
            else { return false }
            nested.depthStep = 1
            level.append(nested)
        } else {
            pass.frame.stateTable.noteAbsent(slot)
            level.append(LazyEmptySource())
        }
        let table = LazyUnitTable(level)
        table.begin(parent: stack, pass: &pass)
        sources.append(LazyNestedSource(scope: stack, table: table))
        return true
    }
}
