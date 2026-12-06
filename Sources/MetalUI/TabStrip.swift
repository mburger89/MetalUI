import MetalUICore
import MetalUILayout

// `TabStrip`: a closable, reorderable tab strip for an editor's file panel (Alloy gap G4, record 238, prefix `TBS-`, see
// `docs/superpowers/2026-11-07-tab-strip-decisions.md`). MetalUI-only (class M): SwiftUI's `TabView` is a page switcher and has
// no closable strip. Built from existing views: a horizontal `ProposalScrollView` in a `ScrollViewReader`, one `Component` per
// tab, gestures for select, middle-click close and drag reorder.

/// One tab of a ``TabStrip``: what it shows and whether it can be closed.
///
/// A value, so a strip compares equal to its last build while the items do (``TabStrip`` is `Equatable` over its data).
public struct TabStripItem<ID: Hashable> {
    /// The tab's identity: what `selection` holds when it is selected and what ``TabStrip/onCloseTab(_:)`` is called with.
    public var id: ID
    /// The title, shown on one line and truncated at the tail when the tab reaches its maximum width.
    public var title: String
    /// A small leading image, drawn at 14 points in the tab's foreground; `nil` shows none.
    public var icon: Image?
    /// Whether the file has unsaved edits. A dirty tab shows a dot in its close slot while the pointer is away, and the
    /// close button while it is over the tab; a non-closable dirty tab keeps the dot.
    public var isDirty: Bool
    /// Whether the tab has a close button and answers a middle click.
    public var isClosable: Bool
    /// A colour drawn as a short bar before the title, for example the colour of the session that changed the file; `nil`
    /// draws none.
    public var accent: Color?
    /// The accessibility identifier of the tab's button, as `.accessibilityIdentifier(_:)` on it would set (AppKit
    /// `AXIdentifier`, AccessKit `author_id`), for a test or automation client to find the tab by; `nil` sets none. Never
    /// derived from ``id`` (`TBS-J`).
    public var accessibilityIdentifier: String?
    /// The accessibility identifier of the tab's close button, set the same way; `nil` sets none (`TBS-J`).
    public var closeAccessibilityIdentifier: String?

    /// A tab identified by `id` and titled `title`, with the optional accessibility identifiers of its button and of its
    /// close button.
    public init(id: ID, title: String, icon: Image? = nil, isDirty: Bool = false, isClosable: Bool = true,
                accent: Color? = nil, accessibilityIdentifier: String? = nil,
                closeAccessibilityIdentifier: String? = nil) {
        self.accessibilityIdentifier = accessibilityIdentifier
        self.closeAccessibilityIdentifier = closeAccessibilityIdentifier
        self.id = id
        self.title = title
        self.icon = icon
        self.isDirty = isDirty
        self.isClosable = isClosable
        self.accent = accent
    }

    /// Whether `other` draws and behaves as this item does (the icon by what it draws, bitmaps by texture identity).
    @MainActor func isSame(as other: TabStripItem<ID>) -> Bool {
        guard id == other.id, title == other.title, isDirty == other.isDirty, isClosable == other.isClosable,
              accent == other.accent, accessibilityIdentifier == other.accessibilityIdentifier,
              closeAccessibilityIdentifier == other.closeAccessibilityIdentifier else { return false }
        switch (icon, other.icon) {
        case (nil, nil): return true
        case (let a?, let b?): return a.isSameDrawing(as: b)
        default: return false
        }
    }
}

/// The shape a ``TabStrip`` draws its selected tab (and the hover wash) in (MetalUI-only, class M; ruling `TBS-M`).
public struct TabStripSelectionShape: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case rectangle
        case capsule
        case roundedRectangle(Float)
    }
    let kind: Kind

    /// Today's look: the cell's full-bleed rectangle between hairlines. The default.
    public static let rectangle = TabStripSelectionShape(kind: .rectangle)
    /// A pill: a capsule inset 4 points above and below and 3 at the sides of each tab's cell, with no hairlines.
    public static let capsule = TabStripSelectionShape(kind: .capsule)
    /// A rounded rectangle of corner `radius` points, inset as ``capsule`` is, with no hairlines.
    public static func roundedRectangle(radius: Pixels) -> TabStripSelectionShape {
        TabStripSelectionShape(kind: .roundedRectangle(max(radius.value, 0)))
    }
}

/// What a ``TabStrip`` paints its bar, or its selected tab, with (MetalUI-only, class M; ruling `TBS-N`).
public struct TabStripPaint: Hashable {
    enum Kind: Hashable {
        case automatic
        case clear
        case color(Color)
        case material(Material)
    }
    let kind: Kind

    /// Today's look: the bar is `.surfaceSecondary`, the selected tab `.background` (`TBS-I`). The default.
    public static var automatic: TabStripPaint { TabStripPaint(kind: .automatic) }
    /// Paints nothing: no rectangle is drawn, so whatever is behind the strip (a glass bar, a window backdrop) shows through.
    public static var clear: TabStripPaint { TabStripPaint(kind: .clear) }
    /// A flat `color` (a `Color(.token)`, an opacity, a themed colour).
    public static func color(_ color: Color) -> TabStripPaint { TabStripPaint(kind: .color(color)) }
    /// A `material`, drawn as it is anywhere else (its tint and its backdrop record).
    public static func material(_ material: Material) -> TabStripPaint { TabStripPaint(kind: .material(material)) }
}

/// The measures of a tab strip, in points.
enum TabStripMetrics {
    static let barHeight: Float = 32
    static let minTabWidth: Float = 96
    static let maxTabWidth: Float = 220
    static let closeSlot: Float = 18
    /// The side of the close glyph's frame (`TabStripCloseSlot`).
    static let closeGlyph: Float = 16
    /// How far a shaped selected tab's fill is inset from its cell, above and below and at the sides (`TBS-M`).
    static let fillInsetY: Float = 4
    static let fillInsetX: Float = 3
    /// The least distance the close glyph's frame keeps from a shaped fill's curve and edges (`TBS-R`).
    static let closeClearance: Float = 2

    /// The gap the close slot keeps from a cell's trailing edge for `shape` (`TBS-R`): the least whole number of points that
    /// puts the whole close glyph frame inside the selected tab's fill with ``closeClearance`` to spare. The fill ends in a
    /// corner of radius `r` (a capsule's is half its height). The glyph's frame is centred in the cell (on a whole point), so its corner lies
    /// `dy` from the corner arc's centre and must stay within `r - clearance` of it: that fixes how far the frame's edge
    /// may lie from the fill's edge (`r - sqrt((r - clearance)^2 - dy^2)`, never less than the clearance). A rectangle has no
    /// fill to keep inside: 0, today's spacing.
    static func closeTrailingInset(for shape: TabStripSelectionShape) -> Float {
        let fillHeight = barHeight - 1 - 2 * fillInsetY
        let radius: Float
        switch shape.kind {
        case .rectangle: return 0
        case .capsule: radius = fillHeight / 2
        case .roundedRectangle(let r): radius = Swift.min(r, fillHeight / 2)
        }
        // The glyph's frame sits on a whole-point row (7.5 rounds to 8 in a 31-point cell), so its nearer edge to the fill's
        // top or bottom is the smaller of the two gaps; the corner on that side is the one nearest the arc.
        let top = ((barHeight - 1 - closeGlyph) / 2).rounded()
        let gap = Swift.min(top - fillInsetY, (barHeight - 1 - top - closeGlyph) - fillInsetY)
        let cornerAboveArcCentre = radius - gap
        var edge = closeClearance
        if cornerAboveArcCentre > 0 {
            let arc = radius - closeClearance
            edge = Swift.max(edge, radius - (arc * arc - cornerAboveArcCentre * cornerAboveArcCentre).squareRoot())
        }
        // The glyph is centred in the slot, so the slot's own margin is part of the distance.
        return (fillInsetX + edge - (closeSlot - closeGlyph) / 2).rounded(.up)
    }
    /// The width of an ``OverflowTabStrip``'s "More tabs" button (`TBS-S`).
    static let overflowButton: Float = 28
    static let iconSide: Float = 14
    /// A drag shorter than this begins nothing: a click stays a click.
    static let dragSlop: Float = 4
}

/// One tab's width: its content's natural width clamped to the strip's minimum and maximum, whatever the proposal, with the
/// content laid out at that width so a long title truncates (a flexible frame under an unspecified proposal would clamp the
/// frame and let the title overflow it).
struct TabStripWidthLayout: ProposalLayout {
    static func width(natural: Double) -> Double {
        Swift.min(Swift.max(natural, Double(TabStripMetrics.minTabWidth)), Double(TabStripMetrics.maxTabWidth))
    }

    func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        guard !subviews.isEmpty else { return LayoutMeasurement(size: SizeD(width: Double(TabStripMetrics.minTabWidth), height: 0)) }
        let natural = subviews[0].sizeThatFits(ProposedSize(width: nil, height: proposal.height)).size.width
        let width = Self.width(natural: natural)
        let height = subviews[0].sizeThatFits(ProposedSize(width: width, height: proposal.height)).size.height
        return LayoutMeasurement(size: SizeD(width: width, height: height))
    }

    func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        guard !subviews.isEmpty else { return }
        subviews[0].place(at: Point(x: bounds.x, y: bounds.y), anchor: .topLeading,
                          proposal: ProposedSize(width: bounds.width, height: bounds.height))
    }
}

/// Which side of a tab the drop marker is drawn on.
enum TabStripDropEdge { case leading, trailing }

/// What a strip remembers about a drag in progress: the tab, and how far the pointer has moved along the strip.
struct TabStripDrag<ID: Hashable> {
    var id: ID
    var translation: Float
}

/// A closable, reorderable tab strip: the tabs of an editor's file panel (MetalUI-only, class M; Alloy gap G4).
///
/// ```swift
/// TabStrip(selection: $openFile, tabs: files.map {
///     TabStripItem(id: $0.id, title: $0.name, isDirty: $0.isEdited, accent: $0.sessionColor)
/// })
/// .onCloseTab { id in close(id) }
/// .onMoveTab { from, to in files.move(from: from, to: to) }
/// ```
///
/// **The strip owns the look and the pointer, the app owns the data and the keys.** A click on a tab writes `selection`; the
/// close button (× on a hovered or selected tab, the dirty dot while the pointer is away) and a middle click call
/// ``onCloseTab(_:)`` and change nothing else (the app removes the tab and moves `selection`); a drag past a few points
/// reorders and calls ``onMoveTab(_:)`` once, at the release. No key is bound: ⌃Tab, ⌘1–9 and ⌘W are the app's, through
/// `onKeyPress` or the keymap, writing `selection`.
///
/// **Overflow.** A tab keeps its natural width between 96 and 220 points (a longer title truncates at the tail) and the strip
/// scrolls sideways when the tabs are wider than it. A vertical wheel over the strip scrolls the page beneath, not the strip
/// (`XS-F`); a trackpad's sideways swipe scrolls the strip. The selected tab is scrolled into view whenever `selection`
/// changes, by the app or by a click, and once on appearing.
///
/// **Look.** The bar is `.surfaceSecondary` and the selected tab `.background` (the colour of the panel under it) unless
/// ``stripBackground(_:)`` and ``selectedTabFill(_:)`` say otherwise (`TBS-N`); the others
/// show a faint wash while hovered. Hairlines in `.separator` close each tab and the bar's lower edge. The dragged tab dims and
/// an `.accent` bar marks where it would land.
///
/// **Accessibility.** The strip is a group labelled "Tabs"; each tab is a button labelled with its title, selected when it
/// is, with the value "edited" when dirty, and pressing it selects. A closable tab has a second button labelled
/// "Close <title>" beside it.
///
/// The strip is `Equatable` over its data (the selection, the items' fields), so `.equatable()` replays it while nothing
/// changed; **the closures are not compared**, as `MarkdownView` does not compare its highlighter's calls: a handler that
/// captures changing state should read it from a model, not capture a copy.
public struct TabStrip<ID: Hashable>: Component, @MainActor Equatable {
    var selection: Binding<ID>
    var tabs: [TabStripItem<ID>]
    var closeHandler: (@MainActor (ID) -> Void)?
    var moveHandler: (@MainActor (Int, Int) -> Void)?
    var tabMenu: (@MainActor (ID) -> MenuItems)?
    var selectionShape: TabStripSelectionShape = .rectangle
    var barPaint: TabStripPaint = .automatic
    var selectedPaint: TabStripPaint = .automatic
    /// Each tab's laid-out width, written from `onGeometryChange` (a lifecycle action, never a phase): a drag finds the
    /// tab under the pointer from them.
    @State private var widths: [ID: Float] = [:]
    /// The drag in progress, written from the gesture's input.
    @State private var drag: TabStripDrag<ID>?

    /// A strip showing `tabs`, with the one whose id `selection` holds drawn selected.
    public init(selection: Binding<ID>, tabs: [TabStripItem<ID>]) {
        self.selection = selection
        self.tabs = tabs
    }

    /// Runs `action` with a tab's id when its close button is pressed or it is middle-clicked. The strip removes nothing and
    /// moves no selection: the app does both.
    public func onCloseTab(_ action: @escaping @MainActor (ID) -> Void) -> TabStrip<ID> {
        var copy = self
        copy.closeHandler = action
        return copy
    }

    /// Runs `action(from, to)` when a drag moves a tab: `from` is its index before, `to` the index it has after the move
    /// (`array.insert(array.remove(at: from), at: to)`), never equal to `from`. Called once, at the release.
    public func onMoveTab(_ action: @escaping @MainActor (_ from: Int, _ to: Int) -> Void) -> TabStrip<ID> {
        var copy = self
        copy.moveHandler = action
        return copy
    }

    /// Gives every tab a context menu (`TBS-O`): `menu` is handed the tab's id at each open and builds that tab's items, as
    /// `contextMenu(menuItems:)`'s builder does (it may read `@State` and models freshly). A secondary press on a tab, its
    /// close slot included, opens it; Shift-F10 or the Menu key off Apple while the tab is focused, and an accessibility
    /// client's show-menu on the tab, open it too. **The press selects nothing** and closes nothing (Safari, Xcode and
    /// Chrome do not switch tabs on a right click): the menu's actions decide. A menu with no items opens nothing, so
    /// `menu` can answer per tab (no menu for a pinned file); empty bar space past the last tab has no menu. MetalUI-only.
    ///
    /// ```swift
    /// TabStrip(selection: $openFile, tabs: items)
    ///     .tabContextMenu { id in
    ///         Button("Split Right") { split(id, .right) }
    ///         Button("Split Down") { split(id, .down) }
    ///     }
    /// ```
    public func tabContextMenu<M: MenuContent>(@MenuContentBuilder _ menu: @escaping @MainActor (ID) -> M) -> TabStrip<ID> {
        var copy = self
        copy.tabMenu = { MenuItems([menu($0)]) }
        return copy
    }

    /// Draws the selected tab (and the hover wash) in `shape` (`TBS-M`): `.capsule` or `.roundedRectangle(radius:)` insets
    /// the fill in each cell and drops the tabs' hairlines; `.rectangle`, the default, is the full-bleed cell.
    public func selectedTabShape(_ shape: TabStripSelectionShape) -> TabStrip<ID> {
        var copy = self
        copy.selectionShape = shape
        return copy
    }

    /// Paints the bar behind the tabs with `paint` (`TBS-N`): `.automatic`, the default, is `.surfaceSecondary`; `.clear` draws
    /// no rectangle, for a strip inside a glass bar or over a window backdrop. The hairlines, the hover wash and the
    /// selected tab's fill are separate and unchanged.
    public func stripBackground(_ paint: TabStripPaint) -> TabStrip<ID> {
        var copy = self
        copy.barPaint = paint
        return copy
    }

    /// Fills the selected tab with `paint` (`TBS-N`) in whatever ``selectedTabShape(_:)`` draws it: `.automatic`, the
    /// default, is `.background`; `.clear` draws no fill, leaving only the ink to mark it. The hover wash of the other tabs is
    /// unchanged.
    public func selectedTabFill(_ paint: TabStripPaint) -> TabStrip<ID> {
        var copy = self
        copy.selectedPaint = paint
        return copy
    }

    /// Marks where the tabs do not fit (`TBS-S`, MetalUI-only, class M). With `.visible` each end of the strip whose tabs are cut
    /// off fades into the bar over its last 24 points (an end with nothing hidden past it stays clean), and while the tabs
    /// together are wider than the strip a trailing button labelled "More tabs" opens a menu of every tab, the selected one
    /// checked; choosing one selects it and scrolls it into view as a click does. `.automatic` and `.hidden` add neither.
    /// Neither AppKit's tab views nor SwiftUI's `ScrollView` mark clipped tabs (probe `appkit-tab-overflow.swift`), so this
    /// is MetalUI's own design, opt-in: **a strip that does not call this costs exactly what it did**. It returns an
    /// ``OverflowTabStrip``, so write it **last**, after ``onCloseTab(_:)``, ``onMoveTab(_:)`` and the other modifiers. The
    /// fade ramps to the bar's colour while that is opaque; over a clear bar, a material or a colour with alpha below 1 the tabs
    /// fade by alpha instead, to whatever lies behind the bar (`TBS-T`).
    public func tabOverflowIndicator(_ visibility: Visibility) -> OverflowTabStrip<ID> {
        OverflowTabStrip(strip: self, showsIndicator: visibility == .visible)
    }

    /// The index tab `from` would take if released with its pointer moved `translation` points along the strip, from the
    /// recorded widths: the number of other tabs whose middle lies left of the dragged tab's middle.
    static func destination(from: Int, translation: Float, tabs: [TabStripItem<ID>], widths: [ID: Float]) -> Int {
        guard tabs.indices.contains(from) else { return from }
        var x: Float = 0
        var mids: [Float] = []
        for tab in tabs {
            let w = widths[tab.id] ?? 0
            mids.append(x + w / 2)
            x += w
        }
        let centre = mids[from] + translation
        var to = 0
        for (index, mid) in mids.enumerated() where index != from && mid < centre { to += 1 }
        return to
    }

    /// The strip: a bar of tabs in a horizontal scroller over a rule (`TBS-B`).
    public var content: some ElementGroup {
        body(drag: drag, dragBinding: $drag, widths: $widths, fade: nil)
    }

    /// The strip over the states it reads: `content` over its own, `OverflowTabStrip` over its own (`TBS-S`). `fade` is how
    /// the scroller fades its clipped ends, `nil` for none.
    func body(drag: TabStripDrag<ID>?, dragBinding: Binding<TabStripDrag<ID>?>, widths: Binding<[ID: Float]>,
              fade: ScrollEdgeFade?) -> some ElementGroup {
        let tabs = tabs, selection = selection, closeHandler = closeHandler, moveHandler = moveHandler
        let tabMenu = tabMenu
        let menuFor: @MainActor (ID) -> (@MainActor () -> MenuItems)? = { id in
            guard let build = tabMenu else { return nil }
            return { build(id) }
        }
        let selected = selection.wrappedValue
        let shape = selectionShape, barPaint = barPaint, selectedPaint = selectedPaint
        let target = drag.flatMap { current in
            tabs.firstIndex { $0.id == current.id }.map { from in
                (from: from, to: Self.destination(from: from, translation: current.translation, tabs: tabs,
                                                  widths: widths.wrappedValue))
            }
        }
        return VStack(spacing: Pixels(0)) {
            ScrollViewReader { proxy in
                ProposalScrollView(.horizontal) {
                    HStack(spacing: Pixels(0)) {
                        ForEach(Array(tabs.enumerated()), id: \.element.id) { index, item in
                            TabStripTab(
                                item: item, isSelected: item.id == selected, shape: shape, selectedPaint: selectedPaint,
                                isDragSource: drag?.id == item.id,
                                dropEdge: Self.dropEdge(index: index, target: target),
                                select: { selection.wrappedValue = item.id },
                                close: { closeHandler?(item.id) },
                                menu: menuFor(item.id),
                                width: { widths.wrappedValue[item.id] = $0 },
                                dragChanged: { dragBinding.wrappedValue = TabStripDrag(id: item.id, translation: $0) },
                                dragEnded: { translation in
                                    dragBinding.wrappedValue = nil
                                    guard let from = tabs.firstIndex(where: { $0.id == item.id }) else { return }
                                    let to = Self.destination(from: from, translation: translation, tabs: tabs,
                                                              widths: widths.wrappedValue)
                                    if to != from { moveHandler?(from, to) }
                                },
                                dragCancelled: { dragBinding.wrappedValue = nil })
                        }
                    }
                }
                .scrollIndicators(.never)
                .scrollEdgeFade(fade)
                .onChange(of: selected, initial: true) { proxy.scrollTo(selected) }
            }
            .frame(height: Pixels(TabStripMetrics.barHeight - 1))
            Color(.separator).frame(height: Pixels(1))
        }
        .frame(height: Pixels(TabStripMetrics.barHeight))
        .background {
            switch barPaint.kind {
            case .automatic: Color(.surfaceSecondary)
            case .clear: EmptyGroup()
            case .color(let color): color
            case .material(let material): Rectangle().fill(material)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    /// The edge fade of a bar painted `paint` (`TBS-S`, `TBS-T`): the bar's own colour to ramp from, which the scroller uses
    /// while it resolves opaque; with none (a clear bar or a material) or a colour that is not opaque, the tabs themselves
    /// fade by alpha.
    static func edgeFade(for paint: TabStripPaint) -> ScrollEdgeFade {
        switch paint.kind {
        case .automatic: return ScrollEdgeFade(color: Color(.surfaceSecondary))
        case .color(let color): return ScrollEdgeFade(color: color)
        case .clear, .material: return ScrollEdgeFade(color: nil)
        }
    }

    /// Which side of tab `index` the drop marker is drawn on, if any: the leading edge of the destination when the dragged
    /// tab moves left, its trailing edge when it moves right.
    static func dropEdge(index: Int, target: (from: Int, to: Int)?) -> TabStripDropEdge? {
        guard let target, target.to != target.from, index == target.to else { return nil }
        return target.to < target.from ? .leading : .trailing
    }

    public static func == (l: TabStrip<ID>, r: TabStrip<ID>) -> Bool {
        guard l.selectionShape == r.selectionShape, l.barPaint == r.barPaint, l.selectedPaint == r.selectedPaint,
              l.selection.wrappedValue == r.selection.wrappedValue, l.tabs.count == r.tabs.count else { return false }
        for (a, b) in zip(l.tabs, r.tabs) where !a.isSame(as: b) { return false }
        return true
    }
}

extension ProposalScrollView {
    /// This scroller with `fade`, or unchanged for `nil` (`TBS-S`).
    func scrollEdgeFade(_ fade: ScrollEdgeFade?) -> Self {
        guard let fade else { return self }
        var copy = self
        copy.edgeFade = fade
        return copy
    }
}

/// A ``TabStrip`` that marks where its tabs do not fit (`TBS-S`, MetalUI-only, class M): what
/// ``TabStrip/tabOverflowIndicator(_:)`` returns. With the indicator on, a clipped end fades into the bar and a trailing
/// "More tabs" menu of every tab appears while the tabs are wider than the strip; with it off it is the strip it wraps.
///
/// It is a separate component so that a ``TabStrip`` without the modifier is the strip it always was: no branch, no field,
/// no cost. It takes no modifiers of the strip's: apply them before ``TabStrip/tabOverflowIndicator(_:)``. `Equatable` over
/// the strip's data and the visibility, as the strip is (the closures are not compared).
public struct OverflowTabStrip<ID: Hashable>: Component, @MainActor Equatable {
    var strip: TabStrip<ID>
    var showsIndicator: Bool
    @State private var widths: [ID: Float] = [:]
    @State private var drag: TabStripDrag<ID>?
    @State private var barWidth: Float = 0

    init(strip: TabStrip<ID>, showsIndicator: Bool) {
        self.strip = strip
        self.showsIndicator = showsIndicator
    }

    /// The strip, with its fade and "More tabs" button when the indicator is on.
    public var content: some ElementGroup {
        let strip = strip, shows = showsIndicator
        let widths = $widths, drag = drag, dragBinding = $drag
        let tabs = strip.tabs, selected = strip.selection.wrappedValue, selection = strip.selection
        let paint = strip.barPaint
        let fade = TabStrip<ID>.edgeFade(for: paint)
        let tabsWidth: Float = shows ? tabs.reduce(0) { $0 + (widths.wrappedValue[$1.id] ?? 0) } : 0
        // Measured on the whole bar, not the scroller the button narrows, so the button's appearing cannot flip its own condition.
        let overflows = shows && barWidth > 0 && tabsWidth > barWidth
        let bar = $barWidth
        if shows {
            HStack(spacing: Pixels(0)) {
                strip.body(drag: drag, dragBinding: dragBinding, widths: widths, fade: fade)
                if overflows {
                    VStack(spacing: Pixels(0)) {
                        Menu(content: {
                            for tab in tabs {
                                Toggle(tab.title, isOn: Binding(get: { tab.id == selected }, set: { _ in selection.wrappedValue = tab.id }))
                            }
                        }, label: { Text("\u{00BB}") })
                        .accessibilityLabel("More tabs")
                        .frame(width: Pixels(TabStripMetrics.overflowButton), height: Pixels(TabStripMetrics.barHeight - 1))
                        Color(.separator).frame(height: Pixels(1))
                    }
                    .frame(width: Pixels(TabStripMetrics.overflowButton), height: Pixels(TabStripMetrics.barHeight))
                    .background {
                        switch paint.kind {
                        case .automatic: Color(.surfaceSecondary)
                        case .clear: EmptyGroup()
                        case .color(let color): color
                        case .material(let material): Rectangle().fill(material)
                        }
                    }
                }
            }
            .onGeometryChange(for: Float.self, of: { $0.size.width.value }, action: { bar.wrappedValue = $0 })
        } else {
            strip
        }
    }

    public static func == (l: OverflowTabStrip<ID>, r: OverflowTabStrip<ID>) -> Bool {
        l.showsIndicator == r.showsIndicator && l.strip == r.strip
    }
}

/// One tab: a selectable body, a close slot, and the gestures that act on the whole tab.
struct TabStripTab<ID: Hashable>: Component {
    let item: TabStripItem<ID>
    let isSelected: Bool
    let shape: TabStripSelectionShape
    let selectedPaint: TabStripPaint
    let isDragSource: Bool
    let dropEdge: TabStripDropEdge?
    let select: @MainActor () -> Void
    let close: @MainActor () -> Void
    let menu: (@MainActor () -> MenuItems)?
    let width: @MainActor (Float) -> Void
    let dragChanged: @MainActor (Float) -> Void
    let dragEnded: @MainActor (Float) -> Void
    let dragCancelled: @MainActor () -> Void
    @State private var isHovered = false
    @State private var tabWidth: Float = 0

    var content: some ElementGroup {
        let isSelected = isSelected, isHovered = isHovered, hover = $isHovered, size = $tabWidth, tabWidth = tabWidth
        let item = item, close = close, width = width, menu = menu
        let dragChanged = dragChanged, dragEnded = dragEnded, dragCancelled = dragCancelled
        let ink = isSelected ? Color(.textPrimary) : Color.tabStripUnselectedInk
        let selectedFill: Color
        var material: Material?
        switch selectedPaint.kind {
        case .automatic: selectedFill = Color(.background)
        case .clear: selectedFill = Color.clear
        case .color(let color): selectedFill = color
        case .material(let m): selectedFill = Color.clear; material = m
        }
        let fill = isSelected ? selectedFill : (isHovered ? Color(.textPrimary).opacity(0.06) : Color.clear)
        let selectedMaterial = isSelected ? material : nil
        let shape = shape
        let closeInset = TabStripMetrics.closeTrailingInset(for: shape)
        let row = HStack(spacing: Pixels(0)) {
            TabStripLabel(item: item, isSelected: isSelected, menu: menu, select: select)
            if item.isClosable || item.isDirty {
                // A shaped strip insets the slot on every tab, so the glyph keeps its place when the selection moves (`TBS-R`);
                // the full-bleed cell keeps the slot at its edge.
                TabStripCloseSlot(item: item, showsClose: item.isClosable && (isHovered || isSelected),
                                  showsDot: item.isDirty && !(item.isClosable && isHovered), close: close,
                                  trailingInset: closeInset)
            }
        }
        let cell = TabStripWidthLayout()() {
            if shape.kind == .rectangle && selectedMaterial == nil {
                row   // the default: the cell's own rectangle fill, unchanged
            } else {
                // The pill or rounded fill under the cell's content (`TBS-M`).
                ZStack {
                    TabStripFill(shape: shape, fill: fill, material: selectedMaterial)
                    row
                }
            }
        }
        .foregroundStyle(ink)
        .frame(height: Pixels(TabStripMetrics.barHeight - 1))
        .background(shape.kind == .rectangle && selectedMaterial == nil ? fill : Color.clear)
        .overlay(alignment: .trailing) {
            if shape.kind == .rectangle { Color(.separator).frame(width: Pixels(1)) }
        }
        .overlay(alignment: dropEdge == .leading ? .leading : .trailing) {
            if dropEdge != nil { Color(.accent).frame(width: Pixels(2)) }
        }
        let interactive = cell
        .opacity(isDragSource ? 0.5 : 1)
        .onHover { hover.wrappedValue = $0 }
        .gesture(DragGesture(minimumDistance: Pixels(TabStripMetrics.dragSlop))
            .onChanged { dragChanged($0.translation.width.value) }
            .onEnded { dragEnded($0.translation.width.value) }
            .onCancelled { dragCancelled() })
        .gesture(DragGesture(minimumDistance: Pixels(0), button: .middle)
            .onEnded { value in
                let inside = value.location.x.value >= 0 && value.location.x.value <= tabWidth
                    && value.location.y.value >= 0 && value.location.y.value <= TabStripMetrics.barHeight
                if item.isClosable && inside { close() }
            }).tabContextMenu(menu)   // the menu rides this wrapper's registration: no element of its own (`TBS-Q`)
        .onGeometryChange(for: Float.self, of: { $0.size.width.value }, action: { measured in
            size.wrappedValue = measured
            width(measured)
        })
        return interactive
    }
}

/// The selectable part of a tab: accent bar, icon and title.
struct TabStripLabel<ID: Hashable>: Component {
    let item: TabStripItem<ID>
    let isSelected: Bool
    let menu: (@MainActor () -> MenuItems)?
    let select: @MainActor () -> Void

    var content: some ElementGroup {
        let item = item, select = select, menu = menu
        let body = HStack(spacing: Pixels(6)) {
            if let accent = item.accent {
                accent.frame(width: Pixels(3), height: Pixels(14))
            }
            if let icon = item.icon {
                icon.frame(width: Pixels(TabStripMetrics.iconSide), height: Pixels(TabStripMetrics.iconSide))
            }
            ProposalText(item.title).font(family: nil, size: 12).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: Pixels(0))
        }
        .padding(Edges(top: Pixels(0), right: Pixels(2), bottom: Pixels(0), left: Pixels(10)))
        .frame(maxWidth: Pixels.infinity, maxHeight: Pixels.infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { select() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select() }
        .tabContextMenu(menu)   // the same menu on the accessibility node, so a client's show-menu finds it (`TBS-O`)
        return VStack(spacing: Pixels(0)) {
            if let identifier = item.accessibilityIdentifier {
                if item.isDirty { body.accessibilityIdentifier(identifier).accessibilityValue("edited") }
                else { body.accessibilityIdentifier(identifier) }
            } else {
                if item.isDirty { body.accessibilityValue("edited") } else { body }
            }
        }
    }
}

/// The close slot: the dirty dot, or the close button.
struct TabStripCloseSlot<ID: Hashable>: Component {
    let item: TabStripItem<ID>
    let showsClose: Bool
    let showsDot: Bool
    let close: @MainActor () -> Void
    /// The gap between the slot and the cell's trailing edge (`TBS-R`); 0 draws no padding.
    let trailingInset: Float
    @State private var isHovered = false

    var content: some ElementGroup {
        let trailingInset = trailingInset
        let showsClose = showsClose, showsDot = showsDot, isHovered = isHovered, item = item, close = close
        let hover = $isHovered
        let body = ZStack {
            if showsDot {
                Circle().fill(Color(.textPrimary).opacity(0.7)).frame(width: Pixels(8), height: Pixels(8))
            } else if showsClose {
                Image(systemName: "xmark")
                    .frame(width: Pixels(TabStripMetrics.closeGlyph), height: Pixels(TabStripMetrics.closeGlyph))
                    .background(isHovered ? Color(.textPrimary).opacity(0.12) : Color.clear)
            }
        }
        .frame(width: Pixels(TabStripMetrics.closeSlot), height: Pixels(TabStripMetrics.barHeight - 1))
        .contentShape(Rectangle())
        .onHover { hover.wrappedValue = $0 }
        .onTapGesture { if item.isClosable { close() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Close \(item.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHidden(!item.isClosable)
        .accessibilityAction { if item.isClosable { close() } }
        return VStack(spacing: Pixels(0)) {
            if trailingInset > 0 {
                let padded = body.padding(Edges(top: Pixels(0), right: Pixels(trailingInset), bottom: Pixels(0), left: Pixels(0)))
                if let identifier = item.closeAccessibilityIdentifier { padded.accessibilityIdentifier(identifier) } else { padded }
            } else {
                if let identifier = item.closeAccessibilityIdentifier { body.accessibilityIdentifier(identifier) } else { body }
            }
        }
    }
}

/// A tab's fill when it is not the full-bleed rectangle: the shape inset in the cell (`TBS-M`).
struct TabStripFill: Component {
    let shape: TabStripSelectionShape
    let fill: Color
    let material: Material?

    var content: some ElementGroup {
        let fill = fill, material = material
        let (insetX, insetY) = (Pixels(TabStripMetrics.fillInsetX), Pixels(TabStripMetrics.fillInsetY))
        let inset = Edges(top: insetY, right: insetX, bottom: insetY, left: insetX)
        return VStack(spacing: Pixels(0)) {
            switch shape.kind {
            case .rectangle:
                // Only a material reaches here (a flat fill is the cell's own background): full bleed.
                if let material { Rectangle().fill(material) } else { Color.clear }
            case .capsule:
                if let material { Capsule().fill(material).padding(inset) } else { Capsule().fill(fill).padding(inset) }
            case .roundedRectangle(let radius):
                if let material { RoundedRectangle(cornerRadius: Pixels(radius)).fill(material).padding(inset) }
                else { RoundedRectangle(cornerRadius: Pixels(radius)).fill(fill).padding(inset) }
            }
        }
    }
}


extension GestureModifier {
    /// This gesture wrapper with a tab's context menu in its own registration (`TBS-Q`): no `ContextualModifier`, so no element
    /// request per frame. With no menu, the wrapper is unchanged and registers no contextual region (an outer
    /// `contextMenu` is not shadowed).
    func tabContextMenu(_ menu: (@MainActor () -> MenuItems)?) -> Self {
        guard let menu else { return self }
        var copy = self
        copy.contextual = ContextualAttachment(menu: menu, help: nil)
        return copy
    }
}

extension AccessibilityModifier {
    /// As `GestureModifier.tabContextMenu(_:)`, on the label's accessibility wrapper (so a client's show-menu finds it).
    func tabContextMenu(_ menu: (@MainActor () -> MenuItems)?) -> Self {
        guard let menu else { return self }
        return declaring { $0.contextual = ContextualAttachment(menu: menu, help: nil) }
    }
}

extension StyledElement {
    /// `ProposalElementGroup.tabContextMenu(_:)` on the element path: the menu when there is one, `self` otherwise (`TBS-O`).
    func tabContextMenu(_ menu: (@MainActor () -> MenuItems)?) -> Self {
        guard let menu else { return self }
        var copy = self
        copy.handlers.contextual = ContextualAttachment(menu: menu, help: handlers.contextual?.help)
        return copy
    }
}
