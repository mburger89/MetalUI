import Foundation
import MetalUICore
import MetalUILayout

// `HSplitView` / `VSplitView` (rulings `HS-A`...; `docs/superpowers/2026-10-30-split-view-decisions.md`).
// Panes in a row or column with a draggable divider between each pair. The pane
// limits are the panes' own `.frame(minWidth:idealWidth:maxWidth:)` answers, read
// by the layout at three proposals (0, nil, infinity) along the axis, a probe a frame
// answers by itself skipping the pane's content and the ideal skipped when the user's
// sizes leave it unread (`HS-M`); the sizes the user chose
// are one `@State` array written only by the divider's drag handler (`HS-D`).

// MARK: - The autosave seam

/// Where a split view keeps its pane sizes between runs (MetalUI-only, ruling `HS-G`).
///
/// ``HSplitView/splitViewAutosaveName(_:store:)`` names the entry; the store holds
/// the sizes in points, one per pane in declaration order. The default is
/// `UserDefaults.standard` under the key `MetalUI.SplitView.<name>`. A test passes
/// an in-memory conformer.
@MainActor
public protocol SplitViewAutosaveStore: AnyObject {
    /// The sizes stored under `name`, or `nil` when none were saved.
    func paneSizes(forName name: String) -> [Double]?
    /// Stores `sizes` under `name`, replacing any earlier entry.
    func setPaneSizes(_ sizes: [Double], forName name: String)
}

/// `UserDefaults.standard` under `MetalUI.SplitView.<name>` (`HS-G`).
@MainActor
final class UserDefaultsSplitViewStore: SplitViewAutosaveStore {
    static let shared = UserDefaultsSplitViewStore()

    static func key(_ name: String) -> String { "MetalUI.SplitView.\(name)" }

    func paneSizes(forName name: String) -> [Double]? {
        UserDefaults.standard.array(forKey: Self.key(name)) as? [Double]
    }

    func setPaneSizes(_ sizes: [Double], forName name: String) {
        UserDefaults.standard.set(sizes, forKey: Self.key(name))
    }
}

// MARK: - The solver (pure)

/// One pane's answers to the three limit proposals, along the split axis.
struct SplitPaneLimits: Equatable {
    var minimum: Double
    var ideal: Double
    var maximum: Double

    /// Orders the three: a maximum below the minimum rises to it, the ideal clamps between.
    init(minimum: Double, ideal: Double, maximum: Double) {
        let low = minimum.isFinite ? Swift.max(0, minimum) : 0
        let high = maximum.isFinite ? Swift.max(low, maximum) : .infinity
        self.minimum = low
        self.maximum = high
        self.ideal = Swift.min(Swift.max(ideal.isFinite ? ideal : low, low), high)
    }
}

/// Splits `available` points among panes (`HS-B`, `HS-C`).
enum SplitSolver {
    /// Each pane starts at its preferred size (the user's, when `preferred` has one entry per
    /// pane) else its ideal, clamped to its limits. A surplus then goes to the panes with an
    /// unbounded maximum, equally; a pane that reaches its maximum drops out and the rest take its
    /// share; what those cannot take goes to the bounded panes the same way. A deficit comes off
    /// the same groups in the same order, never below a minimum (minimums that do not fit overflow).
    static func solve(_ panes: [SplitPaneLimits], preferred: [Double]?, available: Double) -> [Double] {
        guard !panes.isEmpty else { return [] }
        let preferredSizes = preferred?.count == panes.count ? preferred : nil
        var sizes = panes.indices.map { index -> Double in
            let want = preferredSizes?[index] ?? panes[index].ideal
            return Swift.min(Swift.max(want, panes[index].minimum), panes[index].maximum)
        }
        var delta = available - sizes.reduce(0, +)
        guard delta.isFinite, abs(delta) > 1e-9 else { return sizes }
        let unbounded = panes.indices.filter { panes[$0].maximum.isInfinite }
        let bounded = panes.indices.filter { !panes[$0].maximum.isInfinite }
        func spread(over group: [Int]) {
            var active = group
            while abs(delta) > 1e-9, !active.isEmpty {
                let share = delta / Double(active.count)
                var next: [Int] = []
                var consumed = 0.0
                for index in active {
                    let wanted = sizes[index] + share
                    let clamped = Swift.min(Swift.max(wanted, panes[index].minimum), panes[index].maximum)
                    consumed += clamped - sizes[index]
                    sizes[index] = clamped
                    if clamped == wanted { next.append(index) }
                }
                delta -= consumed
                if next.count == active.count { break }
                active = next
            }
        }
        spread(over: unbounded)
        spread(over: bounded)
        return sizes
    }

    /// The new sizes when divider `index` (between panes `index` and `index + 1`) is dragged by
    /// `translation` from the sizes in `start` (`HS-D`): the pair keeps its total, each clamped to
    /// its limits; every other pane keeps its size.
    static func dragged(_ start: SplitDragSnapshot, by translation: Double) -> [Double] {
        let a = start.index, b = start.index + 1
        guard start.sizes.indices.contains(b), let range = movableRange(start) else { return start.sizes }
        let total = start.sizes[a] + start.sizes[b]
        var sizes = start.sizes
        sizes[a] = Swift.min(Swift.max(start.sizes[a] + translation, range.lowerBound), range.upperBound)
        sizes[b] = total - sizes[a]
        return sizes
    }

    /// The sizes the pane before divider `start.index` can take with its pair's total fixed: both panes within their
    /// limits (`HS-D`). `nil` when the limits leave no room (a drag then changes nothing).
    static func movableRange(_ start: SplitDragSnapshot) -> ClosedRange<Double>? {
        let a = start.index, b = start.index + 1
        guard start.sizes.indices.contains(b) else { return nil }
        let total = start.sizes[a] + start.sizes[b]
        let low = Swift.max(start.minimums[a], total - start.maximums[b])
        let high = Swift.min(start.maximums[a], total - start.minimums[b])
        return low <= high ? low...high : nil
    }
}

/// What a drag keeps from its first event: the sizes and limits the layout last placed.
struct SplitDragSnapshot: Equatable {
    var index: Int
    var sizes: [Double]
    var minimums: [Double]
    var maximums: [Double]
}

/// A split view's `@State` (`HS-D`): the sizes the user chose, and the drag in progress.
struct SplitModel {
    var sizes: [Double]?
    var drag: SplitDragSnapshot?
}

/// The sizes and limits the layout placed last, for the divider handlers registered with it.
/// The layout writes it and only input handlers read it (`HS-E`).
final class SplitReport: @unchecked Sendable {
    var sizes: [Double] = []
    var minimums: [Double] = []
    var maximums: [Double] = []

    func snapshot(at index: Int) -> SplitDragSnapshot? {
        guard sizes.indices.contains(index + 1) else { return nil }
        return SplitDragSnapshot(index: index, sizes: sizes, minimums: minimums, maximums: maximums)
    }
}

// MARK: - The layout

/// Panes first, then the dividers between them (`paneCount - 1` of them), along `axis`.
///
/// Not `Hashable`: it holds the report the layout writes, so it taints exactly its ancestors for
/// the layout memo (as `LazyStackLayout`) and runs every layout.
struct SplitLayout: ProposalLayout {
    var axis: ProposalStackAxis
    var paneCount: Int
    var preferred: [Double]?
    var thickness: Double
    var report: SplitReport

    private var horizontal: Bool { axis == .horizontal }

    private func proposal(main: Double?, cross: Double?) -> ProposedSize {
        horizontal ? ProposedSize(width: main, height: cross) : ProposedSize(width: cross, height: main)
    }

    private func crossOf(_ size: SizeD) -> Double { horizontal ? size.height : size.width }

    /// The panes' limits along the axis. `extent` answers one pane's main extent at a proposal; the ideal is read only when
    /// `needsIdeal` (`HS-M`): `SplitSolver.solve` starts from the user's sizes when it has one per pane and reads the ideal
    /// of no pane then. An unread ideal is the minimum (the initialiser clamps it there), a value nothing reads.
    private func limits(_ extent: (Int, ProposedSize) -> Double, cross: Double?, needsIdeal: Bool) -> [SplitPaneLimits] {
        (0..<paneCount).map { index in
            SplitPaneLimits(minimum: extent(index, proposal(main: 0, cross: cross)),
                            ideal: needsIdeal ? extent(index, proposal(main: nil, cross: cross)) : 0,
                            maximum: extent(index, proposal(main: .infinity, cross: cross)))
        }
    }

    /// Whether `SplitSolver.solve` reads the panes' ideals: when `preferred` does not give every pane a size.
    private var solveReadsIdeals: Bool { preferred?.count != paneCount }

    private var dividersExtent: Double { Double(Swift.max(0, paneCount - 1)) * thickness }

    func sizeThatFits(proposal offer: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        let offeredMain = horizontal ? offer.width : offer.height
        let offeredCross = horizontal ? offer.height : offer.width
        let cross = offeredCross.flatMap { $0.isFinite ? $0 : nil }
        let measure: (Int, ProposedSize) -> SizeD = { subviews[$0].sizeThatFits($1).size }
        // `HS-M`: the ideals also give the main size of a nil or infinite proposal.
        let ideals = solveReadsIdeals || !(offeredMain?.isFinite ?? false)
        let paneLimits = limits({ subviews[$0].extent(horizontal: horizontal, $1) }, cross: cross, needsIdeal: ideals)
        // `HS-J`: SwiftUI's split view answers the proposal it is offered, infinity included (probe
        // `swiftui-nested-split-sizing.swift`), so a nested split view takes its share of its parent's axis. A nil
        // proposal keeps the sum of the panes' ideals (SwiftUI answers 0).
        let main: Double
        if let offeredMain, offeredMain.isFinite {
            main = offeredMain
        } else if offeredMain == .infinity {
            main = .infinity
        } else {
            main = paneLimits.map(\.ideal).reduce(0, +) + dividersExtent
        }
        let sizes = main.isFinite
            ? SplitSolver.solve(paneLimits, preferred: preferred, available: main - dividersExtent)
            : paneLimits.map(\.ideal)
        let answerCross: Double
        if offeredCross == .infinity {
            answerCross = .infinity
        } else if let cross {
            answerCross = cross
        } else {
            answerCross = sizes.indices.map {
                crossOf(measure($0, proposal(main: sizes[$0], cross: nil)))
            }.max() ?? 0
        }
        return LayoutMeasurement(size: horizontal ? SizeD(width: main, height: answerCross)
                                                  : SizeD(width: answerCross, height: main))
    }

    func placeSubviews(in bounds: LayoutRect, proposal offer: ProposedSize, subviews: PlacementSubviews) {
        let origin = horizontal ? bounds.x : bounds.y
        let main = horizontal ? bounds.width : bounds.height
        let cross = horizontal ? bounds.height : bounds.width
        let paneLimits = limits({ subviews[$0].extent(horizontal: horizontal, $1) }, cross: cross, needsIdeal: solveReadsIdeals)
        let sizes = SplitSolver.solve(paneLimits, preferred: preferred, available: main - dividersExtent)
        report.sizes = sizes
        report.minimums = paneLimits.map(\.minimum)
        report.maximums = paneLimits.map(\.maximum)
        var along = origin
        for index in 0..<paneCount {
            let at = horizontal ? Point(x: along, y: bounds.y) : Point(x: bounds.x, y: along)
            subviews[index].place(at: at, anchor: .topLeading, proposal: proposal(main: sizes[index], cross: cross))
            along += sizes[index]
            if index < paneCount - 1 {
                let divider = horizontal ? Point(x: along, y: bounds.y) : Point(x: bounds.x, y: along)
                subviews[paneCount + index].place(at: divider, anchor: .topLeading,
                                                  proposal: proposal(main: thickness, cross: cross))
                along += thickness
            }
        }
    }
}

// MARK: - The divider

/// What `splitViewDivider(_:thickness:)` writes (ruling `HS-I`): whether the divider draws its line and
/// the layout thickness it takes between its panes. The default is the divider as it always was.
struct SplitDividerStyle: Hashable, Sendable {
    var hidden = false
    var thickness: Double = SplitDivider.thickness
    /// The drag area's width: 6, or 20 on a touch window (`UC-H`).
    var hitExtent: Float = SplitDivider.hitExtent
}

private struct SplitDividerStyleKey: EnvironmentKey {
    static var defaultValue: SplitDividerStyle { SplitDividerStyle() }
}

extension EnvironmentValues {
    /// The enclosing `splitViewDivider(_:thickness:)`; internal.
    var splitDividerStyle: SplitDividerStyle {
        get { self[SplitDividerStyleKey.self] }
        set { self[SplitDividerStyleKey.self] = newValue }
    }
}

extension ElementGroup {
    /// How the dividers of the ``HSplitView`` or ``VSplitView`` this modifies, and of any split view
    /// inside it, look and take room (MetalUI-only, ruling `HS-I`: SwiftUI has no spelling, as for
    /// ``windowTitleBarMetrics(height:controlsLeading:)``). Write it on the split view, after
    /// ``HSplitView/splitViewAutosaveName(_:store:)``.
    ///
    /// `.hidden` draws no line (no draw call at all) and keeps the drag and the resize pointer;
    /// `.automatic` and `.visible` draw the 1-point `.separator` line. `thickness` is the divider's
    /// layout thickness in points: the panes are spaced by it (`nil` keeps 1, and a negative value
    /// is 0). The hit area is `max(thickness, 6)` points centred on the divider, so a thinner
    /// divider keeps its 6-point hit area, overlapping the panes, and a gutter of 0 has a 6-point
    /// hit area straddling the boundary. A line, when drawn, fills the thickness. Changing either
    /// value relayouts the split view and keeps the panes' identity and state.
    public func splitViewDivider(_ visibility: Visibility = .automatic, thickness: CGFloat? = nil)
        -> EnvironmentScope<Self> {
        let style = SplitDividerStyle(hidden: visibility == .hidden,
                                      thickness: Swift.max(0, thickness.map { Double($0) } ?? SplitDivider.thickness))
        return EnvironmentScope(content: self, write: .transform { $0.splitDividerStyle = style })
    }
}

/// One divider: by default a 1-point `.separator` line with a 6-point hit area centred on it that takes the
/// resize pointer and the drag (`HS-F`); `splitViewDivider(_:thickness:)` hides the line and sets the
/// thickness (`HS-I`), the hit area then being `max(thickness, 6)`. The hit area is an overlay, so it takes
/// no layout room and overlaps the neighbouring panes; the dividers register after the panes and so rank
/// above them.
struct SplitDivider: Component, ProposalElementGroup {
    nonisolated static let thickness: Double = 1
    nonisolated static let hitExtent: Float = 6

    var axis: ProposalStackAxis
    var style = SplitDividerStyle()
    /// The accessibility element's handler (`HS-K`): answers a query, sets the size of the pane before the divider.
    var accessibility: ActionHandler? = nil
    /// The element's `AXIdentifier` (`HS-K`), from `splitViewDividerIdentifier(_:)`.
    var identifier: String? = nil
    var onChanged: @MainActor (DragGesture.Value) -> Void
    var onEnded: @MainActor (DragGesture.Value) -> Void
    var onCancelled: @MainActor () -> Void

    var content: some ProposalElementGroup {
        let vertical = axis == .horizontal   // a row of panes has vertical dividers
        let drag = DragGesture(minimumDistance: Pixels(0))
            .onChanged(onChanged).onEnded(onEnded).onCancelled(onCancelled)
        let thickness = Pixels(Float(style.thickness))
        let hit = Pixels(Swift.max(style.hitExtent, Float(style.thickness)))
        let line: Color = style.hidden ? .clear : Color(.separator)
        return line
            .frame(width: vertical ? thickness : nil,
                   height: vertical ? nil : thickness)
            .overlay {
                SplitDividerHitArea(
                    content: Color.clear.frame(width: vertical ? hit : nil, height: vertical ? nil : hit),
                    drag: drag, pointer: vertical ? .columnResize : .rowResize,
                    accessibility: accessibility, identifier: identifier)
            }
    }
}

/// A divider's 6-point hit area (`HS-K`, `HS-L`): the drag gesture, the resize pointer and the `AXSplitter` element on ONE
/// wrapper. Each of those written as a modifier is a wrapper element entered, and counted in `Frame.elementRequests`, on
/// every frame; the accessibility one made a split view's steady frame cost one request per divider more than before
/// (record 326). Like `GestureModifier`, no layout node of its own and one child numbered from 0 under its id.
struct SplitDividerHitArea<Content: ProposalElementGroup>: Element {
    var content: Content
    var drag: DragGesture
    var pointer: PointerStyle
    var accessibility: ActionHandler?
    var identifier: String?

    struct Layout { var content: Content.GroupLayout }

    mutating func requestProposalLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (ProposalNodeID, Layout) {
        var cursor = 0
        let (children, contentLayout) = content.requestProposalGroupLayout(under: id, at: &cursor, pass: &pass)
        precondition(children.count == 1, "a divider hit area requires one native child")
        return (children[0], Layout(content: contentLayout))
    }

    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                           pass: inout PrepaintPass) -> Content.GroupPrepaint {
        var handlers = Handlers()
        handlers.gestures = [GestureAttachment(drag, priority: .normal)]
        handlers.pointer = PointerAttachment.style(pointer, over: nil)
        handlers.axNode.roleHint = .splitter
        if let accessibility { handlers.actions[ObjectIdentifier(SplitterAccessibility.self)] = accessibility }
        if let identifier { handlers.axNode.declarations.identifier = identifier }
        let frame = pass.frame
        return frame.sharingRegistrationsWithEffects(at: bounds, register: {
            pass.registerHandlers(handlers, at: bounds, id: id, accessibleText: nil, synthesizesAccessibility: true)
        }, content: { content.prepaintGroup(layout: &layout.content, pass: &pass) })
    }

    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                        prepaint: inout Content.GroupPrepaint, pass: inout PaintPass) {
        content.paintGroup(layout: &layout.content, prepaint: &prepaint, pass: &pass)
    }
}

extension SplitDividerHitArea: ProposalElement {}

// MARK: - The engine both public types share

/// The one implementation behind `HSplitView` and `VSplitView`.
@MainActor
struct SplitEngine<Content: ProposalElementGroup> {
    var panes: Content
    var axis: ProposalStackAxis
    var autosaveName: String?
    var store: (any SplitViewAutosaveStore)?
    /// `splitViewDividerIdentifier(_:)`: the prefix of each divider's accessibility identifier (`HS-K`).
    var dividerIdentifier: String?
    var dividers = ArrayGroup<SplitDivider>([])

    struct Layout {
        var node: ProposalNodeID
        var panes: Content.GroupLayout
        var dividers: ArrayGroup<SplitDivider>.GroupLayout
    }

    struct Prepaint {
        var panes: Content.GroupPrepaint
        var dividers: ArrayGroup<SplitDivider>.GroupPrepaint
    }

    private var effectiveStore: any SplitViewAutosaveStore { store ?? UserDefaultsSplitViewStore.shared }

    mutating func requestLayout(_ id: GlobalElementID, model: Binding<SplitModel>,
                                pass: inout LayoutPass) -> (ProposalNodeID, Layout) {
        var cursor = 0
        let stackAxis: ProposalStackAxis = axis
        let (paneNodes, paneLayout) = pass.frame.withStackAxis(stackAxis) {
            panes.requestProposalGroupLayout(under: id, at: &cursor, pass: &pass)
        }
        let report = SplitReport()
        let name = autosaveName
        let store = effectiveStore
        let axis = self.axis
        var style = pass.frame.environmentTop.splitDividerStyle
        if pass.frame.environmentTop.usesTouchStyles { style.hitExtent = TouchSmallControls.dividerHitExtent }   // `UC-H`
        let prefix = dividerIdentifier
        dividers = ArrayGroup((0..<Swift.max(0, paneNodes.count - 1)).map { index in
            SplitDivider(axis: axis, style: style,
                         accessibility: { action in
                             Self.accessibility(trapCast(action) as SplitterAccessibility, index: index, axis: axis, report: report,
                                                name: name, store: store, model: model)
                         },
                         identifier: prefix.map { "\($0).\(index)" },
                         onChanged: { Self.dragChanged($0, index: index, axis: axis, report: report, model: model) },
                         onEnded: { Self.dragEnded($0, axis: axis, name: name, store: store, model: model) },
                         onCancelled: { var m = model.wrappedValue; m.drag = nil; model.wrappedValue = m })
        })
        let (dividerNodes, dividerLayout) = dividers.requestProposalGroupLayout(under: id, at: &cursor, pass: &pass)
        var preferred = model.wrappedValue.sizes
        if preferred == nil, let name { preferred = store.paneSizes(forName: name) }
        let layout = SplitLayout(axis: axis, paneCount: paneNodes.count, preferred: preferred,
                                 thickness: style.thickness, report: report)
        let node = pass.requestNativeLayout(layout, children: paneNodes + dividerNodes)
        return (node, Layout(node: node, panes: paneLayout, dividers: dividerLayout))
    }

    /// A divider's accessibility element (`HS-K`). A query reads the sizes the layout placed last; a set moves the divider
    /// as a drag does (`SplitSolver.dragged`, so the panes' limits hold), writes the sizes as state and, once, the autosave
    /// entry. A value above the pair's total is ignored, as `NSSplitViewSplitter` ignores one (probe); one below the
    /// pane's minimum clamps to it.
    private static func accessibility(_ action: SplitterAccessibility, index: Int, axis: ProposalStackAxis,
                                      report: SplitReport, name: String?, store: any SplitViewAutosaveStore,
                                      model: Binding<SplitModel>) {
        guard let snapshot = report.snapshot(at: index) else {
            if case .query(let answer) = action.request { answer.isVertical = axis == .horizontal }
            return
        }
        let total = snapshot.sizes[index] + snapshot.sizes[index + 1]
        switch action.request {
        case .query(let answer):
            answer.value = snapshot.sizes[index]
            answer.total = total
            answer.isVertical = axis == .horizontal
            answer.canMove = SplitSolver.movableRange(snapshot).map { $0.lowerBound < $0.upperBound } ?? false
        case .set(let value):
            guard value <= total else { return }
            let sizes = SplitSolver.dragged(snapshot, by: value - snapshot.sizes[index])
            guard sizes != snapshot.sizes else { return }
            var state = model.wrappedValue
            state.sizes = sizes
            model.wrappedValue = state
            if let name { store.setPaneSizes(sizes, forName: name) }
        }
    }

    /// Writes state from input only (the first event keeps the snapshot, later ones the sizes).
    private static func dragChanged(_ value: DragGesture.Value, index: Int, axis: ProposalStackAxis,
                                    report: SplitReport, model: Binding<SplitModel>) {
        var state = model.wrappedValue
        let snapshot: SplitDragSnapshot
        if let held = state.drag, held.index == index {
            snapshot = held
        } else {
            guard let fresh = report.snapshot(at: index) else { return }
            snapshot = fresh
            state.drag = fresh
        }
        let translation = Double(axis == .horizontal ? value.translation.width.value : value.translation.height.value)
        if translation != 0 { state.sizes = SplitSolver.dragged(snapshot, by: translation) }
        model.wrappedValue = state
    }

    private static func dragEnded(_ value: DragGesture.Value, axis: ProposalStackAxis, name: String?,
                                  store: any SplitViewAutosaveStore, model: Binding<SplitModel>) {
        var state = model.wrappedValue
        state.drag = nil
        model.wrappedValue = state
        let moved = (axis == .horizontal ? value.translation.width.value : value.translation.height.value) != 0
        if moved, let name, let sizes = state.sizes { store.setPaneSizes(sizes, forName: name) }
    }

    mutating func prepaint(layout: inout Layout, pass: inout PrepaintPass) -> Prepaint {
        Prepaint(panes: panes.prepaintGroup(layout: &layout.panes, pass: &pass),
                 dividers: dividers.prepaintGroup(layout: &layout.dividers, pass: &pass))
    }

    mutating func paint(layout: inout Layout, prepaint: inout Prepaint, pass: inout PaintPass) {
        panes.paintGroup(layout: &layout.panes, prepaint: &prepaint.panes, pass: &pass)
        dividers.paintGroup(layout: &layout.dividers, prepaint: &prepaint.dividers, pass: &pass)
    }
}

// MARK: - The public views

/// Panes side by side with a draggable divider between each pair — SwiftUI's `HSplitView`.
///
/// Each pane's limits are its own `.frame(minWidth:idealWidth:maxWidth:)`; the panes start at
/// their ideal widths, panes with an unbounded maximum take the surplus or deficit when the
/// split view resizes. A 1-point `.separator` divider with a 6-point hit area sits between
/// panes, shows the column-resize pointer on hover, and resizes its two neighbours when
/// dragged, within their limits. The sizes are view state and survive a rebuild; name them
/// with ``splitViewAutosaveName(_:store:)`` to keep them between runs.
public struct HSplitView<Content: ProposalElementGroup>: Element, ProposalElement {
    var engine: SplitEngine<Content>
    @State var model = SplitModel()

    /// A split view of `content`'s panes, left to right (SwiftUI's `HSplitView.init(content:)`).
    public init(@ProposalContentBuilder content: () -> Content) {
        engine = SplitEngine(panes: content(), axis: .horizontal)
    }

    /// Saves the pane sizes under `name` when a divider drag ends and restores them when the view
    /// is built (MetalUI-only, ruling `HS-G`). `store` defaults to `UserDefaults.standard` under
    /// the key `MetalUI.SplitView.<name>`; pass an in-memory conformer in a test. Write it
    /// directly on the split view, before other modifiers.
    public func splitViewAutosaveName(_ name: String, store: (any SplitViewAutosaveStore)? = nil) -> Self {
        var copy = self
        copy.engine.autosaveName = name
        copy.engine.store = store
        return copy
    }

    /// Gives each divider an accessibility identifier, `prefix` then `.` then its index from 0 (MetalUI-only, ruling
    /// `HS-K`): SwiftUI exposes no way to name a split view's divider (probe `swiftui-split-divider-ax.swift`, arm I), and
    /// `.accessibilityIdentifier` on the split view does not reach it. Published as `AXIdentifier` (AppKit) and
    /// `author_id` (AccessKit). Write it directly on the split view, before other modifiers.
    public func splitViewDividerIdentifier(_ prefix: String) -> Self {
        var copy = self
        copy.engine.dividerIdentifier = prefix
        return copy
    }

    /// The split view's layout record.
    public struct Layout { var engine: SplitEngine<Content>.Layout }
    /// The split view's prepaint record.
    public struct Prepaint { var engine: SplitEngine<Content>.Prepaint }

    public mutating func requestProposalLayout(_ id: GlobalElementID,
                                               pass: inout LayoutPass) -> (ProposalNodeID, Layout) {
        let (node, layout) = engine.requestLayout(id, model: $model, pass: &pass)
        return (node, Layout(engine: layout))
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                                  pass: inout PrepaintPass) -> Prepaint {
        Prepaint(engine: engine.prepaint(layout: &layout.engine, pass: &pass))
    }

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                               prepaint: inout Prepaint, pass: inout PaintPass) {
        engine.paint(layout: &layout.engine, prepaint: &prepaint.engine, pass: &pass)
    }
}

/// Panes stacked with a draggable divider between each pair — SwiftUI's `VSplitView`.
///
/// ``HSplitView`` turned a quarter: limits come from `.frame(minHeight:idealHeight:maxHeight:)`,
/// the dividers are horizontal and show the row-resize pointer.
public struct VSplitView<Content: ProposalElementGroup>: Element, ProposalElement {
    var engine: SplitEngine<Content>
    @State var model = SplitModel()

    /// A split view of `content`'s panes, top to bottom (SwiftUI's `VSplitView.init(content:)`).
    public init(@ProposalContentBuilder content: () -> Content) {
        engine = SplitEngine(panes: content(), axis: .vertical)
    }

    /// As ``HSplitView/splitViewAutosaveName(_:store:)``.
    public func splitViewAutosaveName(_ name: String, store: (any SplitViewAutosaveStore)? = nil) -> Self {
        var copy = self
        copy.engine.autosaveName = name
        copy.engine.store = store
        return copy
    }

    /// As ``HSplitView/splitViewDividerIdentifier(_:)``.
    public func splitViewDividerIdentifier(_ prefix: String) -> Self {
        var copy = self
        copy.engine.dividerIdentifier = prefix
        return copy
    }

    /// The split view's layout record.
    public struct Layout { var engine: SplitEngine<Content>.Layout }
    /// The split view's prepaint record.
    public struct Prepaint { var engine: SplitEngine<Content>.Prepaint }

    public mutating func requestProposalLayout(_ id: GlobalElementID,
                                               pass: inout LayoutPass) -> (ProposalNodeID, Layout) {
        let (node, layout) = engine.requestLayout(id, model: $model, pass: &pass)
        return (node, Layout(engine: layout))
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                                  pass: inout PrepaintPass) -> Prepaint {
        Prepaint(engine: engine.prepaint(layout: &layout.engine, pass: &pass))
    }

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                               prepaint: inout Prepaint, pass: inout PaintPass) {
        engine.paint(layout: &layout.engine, prepaint: &prepaint.engine, pass: &pass)
    }
}
