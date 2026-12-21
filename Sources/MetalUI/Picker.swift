import MetalUICore
import MetalUILayout
import MetalUIPlatform

/// A `Picker`'s look — SwiftUI's call-site spelling, `.pickerStyle(.segmented)`,
/// over a **closed** set (ruling `DD-V` item 4). A struct with static members,
/// so turning it into SwiftUI's protocol later keeps every call site compiling.
///
/// **`.automatic` is the pop-up menu**, as SwiftUI's is on macOS (PK0 = PK1 `.menu`; PA0 `AXPopUpButton`; a toolbar's
/// automatic picker too, probe `swiftui-toolbar.swift` TB-A) — divergence 81 retired by `SR-B`, reversing `SV-P` item 1
/// (which kept the segmented look for no technical reason). `.menu` is offered since platform services (`SV-P`);
/// `.inline` since `BY-J`. A caller that wants the old look writes `.pickerStyle(.segmented)`. Pinned by
/// `theAutomaticPickerIsAPopUpMenu` and `aMenuPickerStyleCompiles`.
public struct PickerStyle: Sendable, Hashable {
    enum Kind: Sendable, Hashable { case segmented, radioGroup, menu }
    let kind: Kind

    /// The pop-up menu, as SwiftUI's automatic picker is on macOS (`SR-B`; it was segmented until then).
    public static let automatic = PickerStyle(kind: .menu)
    /// A recessed capsule of segments, each as wide as the widest (PA1) while the width allows; in less, an equal
    /// share never under a segment's own width, overflowing at the sum of the natural widths (`SR-G`).
    public static let segmented = PickerStyle(kind: .segmented)
    /// A leading-aligned column of radio rows, 6 apart (PK1, PK3).
    public static let radioGroup = PickerStyle(kind: .radioGroup)
    /// A pull-down button showing the selected option's title, as wide as the
    /// widest option's, that opens a menu of every option with the selected
    /// one checked; choosing one writes its tag (SwiftUI's `.menu`, `SV-P`;
    /// `P1`–`P5`). Options are recorded without laying them out, so hundreds
    /// cost one record each (`SV-P` item 3, `SV-AA`); an option whose content
    /// is not a `Text` is titled by its tag (divergence 128). Published as a
    /// `.popUpButton` (`SV-S`).
    public static let menu = PickerStyle(kind: .menu)
    /// SwiftUI's `.inline` (`BY-J`): every option shown in place. On macOS SwiftUI draws it as the radio group, and
    /// so does MetalUI — the same look as ``radioGroup``, byte for byte. The style stays a closed struct
    /// (`PickerStyle`'s protocol is carried, `BY-J`).
    public static let inline = PickerStyle(kind: .radioGroup)
}

/// SwiftUI's `Picker(_:selection:content:)` (ruling `DD-V`): a title and a set
/// of options, each an element marked with `.tag(_:)`; selecting an option
/// writes its tag to `selection`.
///
/// **Options are found through a picker scope, not by walking the content**
/// (`DD-V` item 2; an `ElementGroup` cannot be introspected): `Picker` pushes an
/// internal `PickerScope` around its content's layout, and each `TaggedElement`
/// inside reads the innermost, appends its tag (so the picker knows the order
/// for its arrows) and builds its option chrome. **Selection is by value
/// equality** of the tag with the binding's value, typed: a tag of another
/// type selects nothing. A press writes the option's tag (PA1, PA2); a
/// selection matching no tag selects nothing and writes nothing (PA3).
///
/// **Layout** (`DD-V` item 5): the title, 8, the options. Segmented: every
/// segment as wide as the widest (`textW + 24` before equalising, PA1, PK2)
/// while the width allows, in less an equal share never under a segment's own
/// width (`SR-G`, probe `swiftui-segmented-sizing.swift`), 24 tall by strut, in a
/// `.surfaceSecondary` capsule; a labelled one gives the control what the title's
/// ideal width leaves and the title the rest (`PickerTitleLayout`). Radio group: a
/// leading-aligned column 6 apart (PK3; PK1 reads 6.5, divergence 81), each row
/// a 14-point circle, 7, the label — `textW + 21` (PK2/PK3).
///
/// **Keys** (`DD-T`): focusable; ←/↑ select the previous option and →/↓ the
/// next, **without wrapping** — a caller's `.onKey` first, as on `Button`.
/// **Accessibility** (`DD-U`): the picker is a `.radioGroup` labelled by its
/// title through the partial fold (divergence 82: SwiftUI publishes the title
/// as a sibling static text), each option a `.radioButton` labelled by its
/// content, value `"1"` and the `.selected` trait on the chosen one.
///
/// **Option identifiers** (`SE-A`): an option publishes, in order, the first
/// `.accessibilityIdentifier` declared inside its content (put it on the
/// content, before `.tag`, e.g. `Text("A").accessibilityIdentifier("a").tag(x)`),
/// else `"<picker identifier>.<tag>"` where the tag is rendered with
/// `String(describing:)` (an enum case is its name) and the picker identifier is
/// the one declared directly on the `Picker` (`Picker(...){}.accessibilityIdentifier("mode")`
/// gives `"mode.alpha"`), else none. Pressing or clicking the option element
/// writes its tag.
///
/// **Structure.** An internal legacy `Box` row: `Text(title)` at 0, then the
/// options `Box` at 1, whose content is an `OptionRow` group over the caller's
/// content — each option's chrome `Box` numbering from 0 under the options
/// `Box`, its strut or circle at 0 and the content at 1 under it.
public struct Picker<SelectionValue: Hashable, Content: ElementGroup>: Element, StyledElement {
    public var style: Style
    public var decoration: Decoration
    public var elementID: ElementID?
    public var handlers: Handlers = Handlers()
    private var selection: Binding<SelectionValue>
    private var pickerStyle: PickerStyle = .automatic
    private var scope: PickerScope
    private var label: Text
    private var title: String { label.string }
    private var box: Box<PickerTitleRow<Pair<OptionalGroup<Text>, Box<OptionRow<Content>>>>>

    /// The menu style's structure (`SV-P` item 2): the title, then the
    /// pull-down button — built in `requestLayout` from `box`'s content.
    typealias MenuBox = Box<PickerTitleRow<Pair<OptionalGroup<Text>, PickerMenuButton<Content>>>>

    /// A menu picker's box and its layout, on the heap (`BY-N`, `PE-K`): about 10 KB that a debug build would hold in
    /// every frame of the recursion and in each copy of the picker's layout. One owner: the picker's `Layout`.
    final class MenuState {
        var box: MenuBox
        var layout: MenuBox.Layout?
        init(box: MenuBox) { self.box = box }
    }

    public struct Layout {
        var inner: Inner
        enum Inner {
            case options(Box<PickerTitleRow<Pair<OptionalGroup<Text>, Box<OptionRow<Content>>>>>.Layout)
            case menu(MenuState)
        }
    }

    public struct PrepaintState {
        var inner: Inner
        enum Inner {
            case options(PickerTitleRow<Pair<OptionalGroup<Text>, Box<OptionRow<Content>>>>.GroupPrepaint)
            case menu(PickerTitleRow<Pair<OptionalGroup<Text>, PickerMenuButton<Content>>>.GroupPrepaint)
        }
    }

    /// A picker titled `title` whose options are `content`'s `.tag(_:)`ed
    /// elements; choosing one writes its tag to `selection`. SwiftUI's
    /// `Picker(_:selection:content:)`; the automatic style is the pop-up
    /// menu (`SR-B`).
    ///
    /// A literal title is parsed as inline Markdown (`SR-C`); a `String` value takes the disfavoured verbatim overload.
    public init(_ titleKey: LocalizedStringKey, selection: Binding<SelectionValue>,
                @ElementBuilder content: () -> Content) {
        self.init(label: Text(titleKey), selection: selection, content: content)
    }

    /// A picker titled by the `StringProtocol` value `title`, shown verbatim (`SR-C`).
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, selection: Binding<SelectionValue>,
                                   @ElementBuilder content: () -> Content) {
        self.init(label: Text(verbatim: String(title)), selection: selection, content: content)
    }

    /// A picker whose title is the `Text` `label` builds — SwiftUI's `Picker(selection:content:label:)` (`DA-G`, probe
    /// `swiftui-menu-picker-label.swift` `P3`, `P5`). The label is drawn before the pop-up button as the title string
    /// is (`P1`) and `.labelsHidden()` removes it, naming the button instead (`P5`). Only a `Text` label is carried
    /// (divergence 264: SwiftUI shows a `Label`'s title and drops its icon, `P10`).
    public init(selection: Binding<SelectionValue>, @ElementBuilder content: () -> Content,
                @ElementBuilder label: () -> Text) {
        self.init(label: label(), selection: selection, content: content)
    }

    private init(label: Text, selection: Binding<SelectionValue>, @ElementBuilder content: () -> Content) {
        var style = Style()
        style.flexDirection = .row
        style.alignItems = .center
        style.gap = Axes(both: .pixels(Pixels(8)))
        self.style = style
        self.decoration = Decoration()
        self.selection = selection
        self.label = label
        self.scope = PickerScope(
            matches: { tag in (tag.base as? SelectionValue).map { $0 == selection.wrappedValue } ?? false },
            write: { tag in if let value = tag.base as? SelectionValue { selection.wrappedValue = value } })
        self.box = Box(style: style, content: PickerTitleRow(content: Pair(OptionalGroup(label), Box(content: OptionRow(content: content(),
                                                                                      equalWidth: true))), isSegmented: false))
    }

    /// This picker in `style` (SwiftUI's `.pickerStyle(_:)`).
    public func pickerStyle(_ style: PickerStyle) -> Picker {
        var copy = self
        copy.pickerStyle = style
        return copy
    }

    /// What a toolbar shows for this picker (ruling `MD-I` item 3,
    /// `Toolbar.swift`): its title, whether it is a menu, the scope that reads
    /// and writes its selection, and its options' content.
    var toolbarParts: (title: String, isMenu: Bool, scope: PickerScope, content: Content) {
        (title, pickerStyle.kind == .menu, scope, box.content.content.second.content.content)
    }

    public mutating func requestLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (LayoutNodeID, Layout) {
        if pickerStyle.kind == .menu { return requestMenuLayout(id, pass: &pass) }
        var options = Style()
        options.flexDirection = pickerStyle.kind == .segmented ? .row : .column
        switch pickerStyle.kind {
        case .segmented:
            let environment = pass.frame.environmentTop
            // `UC-K`: a touch window's segmented picker is UIKit's — taller, a padded track and a greedy width.
            let metrics = environment.usesTouchStyles ? SegmentMetrics.touch(environment.controlSize) : SegmentMetrics.desktop
            scope.touchSize = environment.usesTouchStyles ? environment.controlSize : nil
            let radii = Self.segmentRadii(environment.segmentedPickerShape, metrics: metrics)
            scope.thumbRadius = radii.thumb
            box.content.content.second.decoration = Decoration(background: metrics.trackFill, cornerRadius: Pixels(radii.track))
            if metrics.touch { options.padding = Edges(all: .pixels(Pixels(metrics.inset))) }
            box.content.content.second.content.fillsOffer = metrics.touch
        case .radioGroup:
            options.gap = Axes(both: .pixels(Pixels(6)))
            options.alignItems = .flexStart
            box.content.content.second.decoration = Decoration()
        case .menu:
            break
        }
        box.content.content.second.style = options
        box.content.content.second.content.equalWidth = pickerStyle.kind == .segmented
        box.content.isSegmented = pickerStyle.kind == .segmented
        box.style = style
        box.decoration = decoration
        let environment = pass.frame.environmentTop
        // The focus ring (`IX-H` item 2), unless the caller declared one.
        if box.decoration.focusBorder == nil { box.decoration.focusBorder = controlRing(environment) }
        // `labelsHidden()` (`LB-A`): no title row, so no gap; the slot stays reserved. A touch window's segmented picker shows
        // no title either (`UC-K`); it stays the group's accessibility label.
        box.content.content.first.wrapped = environment.labelsHidden || hidesTitle(environment) ? nil : label
        scope.kind = pickerStyle.kind
        scope.accent = controlAccent(environment)
        scope.tags.removeAll()
        scope.identifier = handlers.axNode.declarations.identifier
        PickerScope.stack.append(scope)
        defer { PickerScope.stack.removeLast() }
        let (node, inner) = box.requestLayout(id, pass: &pass)
        pass.frame.markControlSpacing(node)   // DS-H: a standard edge (probe DS7)
        return (node, Layout(inner: .options(inner)))
    }

    /// The segmented track's and selected segment's corner radii for `shape` (`SD-E`): 6 and 5 for `.automatic`; a
    /// capsule is half the segment row's 24 points; a rounded rectangle's radius for the track and one less for the
    /// segment, as the default's.
    static func segmentRadii(_ shape: ButtonBorderShape, metrics: SegmentMetrics = .desktop) -> (track: Float, thumb: Float) {
        let height = metrics.height
        switch shape.kind {
        case .automatic: return (metrics.trackRadius, metrics.thumbRadius)
        case .capsule, .circle: return (height / 2, metrics.cellHeight / 2)
        case .roundedRectangle(let radius):
            let track = min(radius ?? ButtonBorderShape.defaultRadius, height / 2)
            return (track, max(track - (metrics.inset > 0 ? metrics.inset : 1), 0))
        }
    }

    /// Whether this picker draws no title row on `environment`: a touch window's segmented picker (`UC-K`).
    private func hidesTitle(_ environment: EnvironmentValues) -> Bool {
        pickerStyle.kind == .segmented && environment.usesTouchStyles
    }

    /// The menu style (`SV-P` items 2–3): the title, 8, a `PickerMenuButton`
    /// over the caller's content — its options recorded, not laid out — and
    /// no focus or arrow keys on the picker itself (the button takes focus).
    private mutating func requestMenuLayout(_ id: GlobalElementID,
                                            pass: inout LayoutPass) -> (LayoutNodeID, Layout) {
        scope.kind = .menu
        scope.identifier = handlers.axNode.declarations.identifier   // `DA-F`: the pop-up button's, not the title's
        scope.options.removeAll(keepingCapacity: true)
        scope.tags.removeAll()
        let labelHidden = pass.frame.environmentTop.labelsHidden || pass.frame.environmentTop.usesTouchStyles   // `LB-A`, `UC-K`
        let state = makeMenuState(id, labelHidden: labelHidden)
        PickerScope.stack.append(scope)
        defer { PickerScope.stack.removeLast() }
        let (node, inner) = state.box.requestLayout(id, pass: &pass)
        state.layout = inner
        pass.frame.markControlSpacing(node)   // DS-H: a standard edge (probe DS7)
        return (node, Layout(inner: .menu(state)))
    }

    /// The menu style's box, built out of line (`BY-N`, `PE-K`): the caller's content is copied into the option sink's heap
    /// holder here, so none of those 12 KB temporaries stays in `requestMenuLayout`'s frame under the recursion.
    @inline(never)
    private func makeMenuState(_ id: GlobalElementID, labelHidden: Bool) -> MenuState {
        MenuState(box: MenuBox(style: style, decoration: decoration,
                // `BY-N`: the title row of the segmented picker (`SR-G`): the title at its ideal, the button the rest.
                content: PickerTitleRow(content: Pair(OptionalGroup(labelHidden ? nil : label),
                                                      PickerMenuButton(content: box.content.content.second.content.content,
                                                                       scope: scope, title: title, pickerID: id)),
                                        isSegmented: true)))
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                  layout: inout Layout, pass: inout PrepaintPass) -> PrepaintState {
        guard case .options(var optionsLayout) = layout.inner else {
            guard case .menu(let state) = layout.inner else { preconditionFailure() }
            // `DA-F`: the picker's identifier names the pop-up button alone (`PickerMenuButton` reads it from the
            // scope), so the generic box does not distribute it over the title text too (probe `M1`..`M6`).
            var boxHandlers = handlers
            boxHandlers.axNode.declarations.identifier = nil
            state.box.handlers = boxHandlers
            let prepaint = state.box.prepaint(id, bounds: bounds, layout: &state.layout.required, pass: &pass)
            return PrepaintState(inner: .menu(prepaint))
        }
        let scope = self.scope
        var composed = handlers
        composed.isFocusable = true
        let callerKey = handlers.onKey
        composed.onKey = { event in
            if let callerKey, callerKey(event) { return true }
            guard let direction = ControlKeys.pickerMove(event) else { return false }
            scope.move(direction)
            return true
        }
        if composed.axNode.role == .generic { composed.axNode.role = .radioGroup }
        // The title row is not laid out when hidden: the label moves onto the group (`LB-A` item 3).
        if pass.frame.environmentTop.labelsHidden || hidesTitle(pass.frame.environmentTop), composed.axNode.label == nil {
            composed.axNode.label = title
        }
        box.handlers = composed
        let prepaint = box.prepaint(id, bounds: bounds, layout: &optionsLayout, pass: &pass)
        layout.inner = .options(optionsLayout)
        return PrepaintState(inner: .options(prepaint))
    }

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                               prepaint: inout PrepaintState, pass: inout PaintPass) {
        switch (layout.inner, prepaint.inner) {
        case (.options(var inner), .options(var innerPrepaint)):
            // The disabled look (`IX-G` item 2): the whole subtree in one 0.5 scope.
            pass.paintControl(disabled: !pass.frame.environmentTop.isEnabled) {
                box.paint(id, bounds: bounds, layout: &inner, prepaint: &innerPrepaint, pass: &pass)
            }
            layout.inner = .options(inner)
            prepaint.inner = .options(innerPrepaint)
        case (.menu(let state), .menu(var innerPrepaint)):
            // The button is a `Button`: it paints its own disabled look.
            state.box.paint(id, bounds: bounds, layout: &state.layout.required, prepaint: &innerPrepaint, pass: &pass)
            prepaint.inner = .menu(innerPrepaint)
        default:
            preconditionFailure("Picker: the phase states disagree about the style")
        }
    }
}

/// The colour of the 1-pixel edge the selected segment of a segmented `Picker` draws inside its
/// pill (MetalUI-only, ruling `SD-D`, Alloy G31). The default is the `SD-C` colour:
/// `Theme.textPrimary` at 0.10 in a light scheme and 0.12 in a dark one, the alphas of AppKit's
/// `separatorColor`. Both halves are token-relative colours, resolved at paint against the
/// element's theme, so the default follows a theme's `textPrimary`. An app that needs a stronger
/// edge (for example 3:1 non-text contrast) overrides it per theme variant:
///
/// ```swift
/// window.lightTheme[SegmentedThumbEdge.self] = Color(.textPrimary).opacity(0.45)
/// ```
public enum SegmentedThumbEdge: ThemeColorKey {
    /// `.textPrimary` at 0.10 (light) or 0.12 (dark).
    public static let defaultValue = Color(light: Color.textPrimary.opacity(0.10), dark: Color.textPrimary.opacity(0.12))
}

/// The innermost `Picker`'s selection, style and option order, read by each
/// `TaggedElement` inside it during layout (`DD-V` item 2).
///
/// **A class**, so the tags a frame's options append are the ones the picker's
/// arrow handler — built in the same frame's prepaint — reads at input time.
/// **A `@MainActor` static stack**, pushed by `Picker.requestLayout` around its
/// content and popped by `defer`, so it is balanced on every exit. An option
/// pushes `nil` around its own content (a barrier), so a tag nested inside an
/// option is transparent rather than a second option. Only layout reads it:
/// an option's choice of chrome is carried to prepaint and paint in its layout
/// state, so the stack is not pushed around those phases.
@MainActor
final class PickerScope {
    /// The selected segment's fill (`SD-A`, `SD-B`): `.surface` in a light scheme (white on the
    /// grey track, unchanged); in a dark scheme `.textPrimary` at 0.18 over the track, so the pill
    /// is lighter than the track the way AppKit's is. `.surface` is darker than
    /// `.surfaceSecondary` in the dark theme, which made the selected segment read as less
    /// selected. Chosen by scheme from existing tokens, so a custom `Theme` needs no new token.
    static let selectedSegmentFill = Color(light: .surface, dark: Color.textPrimary.opacity(0.18))

    /// The selected segment's hairline edge (`SD-C`, `SD-D`): the app palette colour
    /// ``SegmentedThumbEdge``, so a theme can override it; its default is the `SD-C` colour.
    static let selectedSegmentEdge = Color(SegmentedThumbEdge.self)

    static var stack: [PickerScope?] = []
    static var current: PickerScope? { stack.last ?? nil }

    let matches: @MainActor (AnyHashable) -> Bool
    let write: @MainActor (AnyHashable) -> Void
    var kind: PickerStyle.Kind = .segmented
    /// The control size of a touch window's segmented picker (`UC-K`), `nil` on a desktop window. One byte beside `kind`,
    /// where `SegmentMetrics` (20 bytes) as a field made every desktop frame's scope bigger (`aDesktopFrameCostsWhatItDid`).
    var touchSize: ControlSize?
    /// A segmented picker's measures (`UC-K`).
    var metrics: SegmentMetrics { touchSize.map(SegmentMetrics.touch) ?? .desktop }
    /// The selected segment's corner radius (`SD-E`; 5 unless `.segmentedPickerShape`).
    var thumbRadius: Float = 5
    /// The selected radio's fill: `.accent` in the key window, `.separator`
    /// otherwise (`controlAccent(_:)`, `IX-H` item 1). A segmented picker's
    /// selected segment is `.surface` in every window — it has no accent.
    var accent: Color = Color(.accent)
    /// The picker's own `.accessibilityIdentifier`, when it declared one: the
    /// prefix of each option's derived identifier (`SE-A`).
    var identifier: String?
    /// This frame's options' tags, in declaration order.
    var tags: [AnyHashable] = []
    /// A menu picker's options as recorded this frame — tag, title and the option's `.help` — in
    /// declaration order (`SV-P` item 3, `SE-D`). Empty for the other styles.
    var options: [(tag: AnyHashable, title: String, help: String?)] = []

    /// The selected option's title, or `""` when no tag matches (`P5`).
    var selectedTitle: String { options.first { matches($0.tag) }?.title ?? "" }

    init(matches: @escaping @MainActor (AnyHashable) -> Bool,
         write: @escaping @MainActor (AnyHashable) -> Void) {
        self.matches = matches
        self.write = write
    }

    /// Selects the previous or next option, **without wrapping** (`DD-T` item
    /// 2); at an end it writes nothing. With nothing selected, forward selects
    /// the first option and backward the last.
    func move(_ direction: ControlKeys.Direction) {
        guard !tags.isEmpty else { return }
        let target: Int
        if let current = tags.firstIndex(where: matches) {
            target = direction == .forward ? current + 1 : current - 1
        } else {
            target = direction == .forward ? 0 : tags.count - 1
        }
        guard tags.indices.contains(target) else { return }
        write(tags[target])
    }
}

/// A `Picker`'s options container's content (`DD-V` item 5). **Segmented**
/// (`equalWidth`): it consumes and plans its options' lowered records, as
/// `ListRows` does, and places them with `EqualWidthRow` — every segment as
/// wide as the widest (PA1). Each is planned as a child of a column whose
/// `alignItems` stretches, so a segment's width is a greedy frame **aliased as
/// its rect** (`LR-AC`): its fill, hitbox and accessibility frame are the
/// equalised width, not its own. **Radio group**: it hands its content's nodes
/// to the enclosing column `Box` unchanged.
///
/// Its record is registered under site `box`: it is part of the picker's
/// options `Box`, which consumes it, and a report can be reached only through
/// its options, which are internal `Box`es declaring no item field.
struct OptionRow<Content: ElementGroup>: ElementGroup {
    /// The caller's options, on the heap with copy-on-write (`BY-N`, `PE-K`): three options are about 12 KB, which made a
    /// `Picker` 16 KB, and a debug build holds a stack slot for every copy of a builder value in every frame of a tree.
    private var heap: HeapContent<Content>
    var content: Content {
        get { heap.content }
        _modify { yield &heap.content }
    }
    var equalWidth: Bool
    /// A touch window's segmented picker takes the whole offer (`UC-K`).
    var fillsOffer = false

    init(content: Content, equalWidth: Bool) {
        heap = HeapContent(content)
        self.equalWidth = equalWidth
    }

    mutating func requestGroupLayout(under parent: GlobalElementID?, at cursor: inout Int,
                                     pass: inout LayoutPass) -> ([LayoutNodeID], Content.GroupLayout) {
        let (nodes, layout) = content.requestGroupLayout(under: parent, at: &cursor, pass: &pass)
        guard equalWidth else { return (nodes, layout) }
        let received = nodes.map { pass.frame.lowering.consume($0) }
        var planningParent = Style()
        planningParent.flexDirection = .column
        planningParent.size.width = .length(.pixels(Pixels(0)))  // no one-child elision (as `ListRows`)
        var fields: [UnlowerableField] = []
        let plans = pass.planLegacyItems(received, parent: planningParent, parentKind: .flex(isRow: false),
                                         parentSite: .box, fields: &fields)
        let node: LayoutNodeID
        if fields.isEmpty {
            node = pass.frame.requestNativeLayout(EqualWidthRow(fillsOffer: fillsOffer),
                                                  children: pass.registerLegacyItems(nodes, plans))
        } else {
            for field in fields.dropLast() { pass.frame.noteUnlowerable(field) }
            node = pass.frame.unlowerable(fields[fields.count - 1])
        }
        let recorded = pass.recordLoweredItem(node, animated: Style(), declared: Style(), site: .box,
                                              contentAlignment: .topLeading, kind: .leaf)
        return ([recorded], layout)
    }

    mutating func prepaintGroup(layout: inout Content.GroupLayout,
                                pass: inout PrepaintPass) -> Content.GroupPrepaint {
        content.prepaintGroup(layout: &layout, pass: &pass)
    }

    mutating func paintGroup(layout: inout Content.GroupLayout, prepaint: inout Content.GroupPrepaint,
                             pass: inout PaintPass) {
        content.paintGroup(layout: &layout, prepaint: &prepaint, pass: &pass)
    }
}

/// A value held on the heap with copy-on-write semantics (`BY-N`): copies share the storage until one writes, so a large
/// generic value (a picker's options) costs a pointer in each builder temporary and layout frame, and a write through
/// one copy never shows in another.
struct HeapContent<Value> {
    private final class Holder {
        var value: Value
        init(_ value: Value) { self.value = value }
    }
    private var holder: Holder

    init(_ value: Value) { holder = Holder(value) }

    var content: Value {
        get { holder.value }
        _modify {
            if !isKnownUniquelyReferenced(&holder) { holder = Holder(holder.value) }
            yield &holder.value
        }
    }
}

/// A segmented `Picker`'s title and options row (`SR-G`): when `isSegmented` and the content holds the
/// two nodes (title, options) it consumes and plans them as a flex row, as `OptionRow` does, and lays
/// them out with `PickerTitleLayout`. A radio group, a menu or a `labelsHidden()` picker (one node)
/// passes its nodes through unchanged to the enclosing `Box`, with the identity numbering unchanged.
struct PickerTitleRow<Content: ElementGroup>: ElementGroup {
    var content: Content
    var isSegmented: Bool
    typealias GroupPrepaint = Content.GroupPrepaint

    mutating func requestGroupLayout(under parent: GlobalElementID?, at cursor: inout Int,
                                     pass: inout LayoutPass) -> ([LayoutNodeID], Content.GroupLayout) {
        let (nodes, layout) = content.requestGroupLayout(under: parent, at: &cursor, pass: &pass)
        guard isSegmented, nodes.count == 2 else { return (nodes, layout) }
        let received = nodes.map { pass.frame.lowering.consume($0) }
        var planningParent = Style()
        planningParent.flexDirection = .row
        planningParent.alignItems = .center
        planningParent.size.width = .length(.pixels(Pixels(0)))
        var fields: [UnlowerableField] = []
        let plans = pass.planLegacyItems(received, parent: planningParent, parentKind: .flex(isRow: true),
                                         parentSite: .box, fields: &fields)
        let node: LayoutNodeID
        if fields.isEmpty {
            node = pass.frame.requestNativeLayout(PickerTitleLayout(), children: pass.registerLegacyItems(nodes, plans))
        } else {
            for field in fields.dropLast() { pass.frame.noteUnlowerable(field) }
            node = pass.frame.unlowerable(fields[fields.count - 1])
        }
        let recorded = pass.recordLoweredItem(node, animated: Style(), declared: Style(), site: .box,
                                              contentAlignment: .topLeading, kind: .leaf)
        return ([recorded], layout)
    }
    mutating func prepaintGroup(layout: inout Content.GroupLayout, pass: inout PrepaintPass) -> Content.GroupPrepaint {
        content.prepaintGroup(layout: &layout, pass: &pass)
    }
    mutating func paintGroup(layout: inout Content.GroupLayout, prepaint: inout Content.GroupPrepaint, pass: inout PaintPass) {
        content.paintGroup(layout: &layout, prepaint: &prepaint, pass: &pass)
    }
}

/// SwiftUI's labelled segmented picker (`SR-G`, probe `swiftui-segmented-sizing.swift` SG3): the title, 8,
/// the control, centred vertically. The control is proposed what the title's ideal width leaves; if the
/// remainder is short of the title, the title is proposed the remainder and the control is proposed what
/// the title's answer leaves. No width (nil or infinite): both ideal.
struct PickerTitleLayout: ProposalLayout {
    private static let gap = 8.0
    private func solve(_ width: Double?, height: Double?, title: (ProposedSize) -> SizeD, control: (ProposedSize) -> SizeD)
        -> (titleWidth: Double?, title: SizeD, control: SizeD) {
        let ideal = title(ProposedSize(width: nil, height: height))
        guard let width, width.isFinite else {
            return (nil, ideal, control(ProposedSize(width: nil, height: nil)))
        }
        let first = control(ProposedSize(width: Swift.max(0, width - Self.gap - ideal.width), height: nil))
        let left = width - Self.gap - first.width
        if left >= ideal.width { return (nil, ideal, first) }
        let squeezed = Swift.max(0, left)
        let t = title(ProposedSize(width: squeezed, height: height))
        let c = control(ProposedSize(width: Swift.max(0, width - Self.gap - t.width), height: nil))
        return (squeezed, t, c)
    }

    func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        let s = solve(proposal.width, height: proposal.height, title: { subviews[0].sizeThatFits($0).size }, control: { subviews[1].sizeThatFits($0).size })
        return LayoutMeasurement(size: SizeD(width: s.title.width + Self.gap + s.control.width,
                                             height: Swift.max(s.title.height, s.control.height)))
    }

    func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        let s = solve(proposal.width, height: proposal.height, title: { subviews[0].sizeThatFits($0).size }, control: { subviews[1].sizeThatFits($0).size })
        let midY = bounds.y + bounds.height / 2
        subviews[0].place(at: Point(x: bounds.x, y: midY - s.title.height / 2), anchor: .topLeading,
                          proposal: ProposedSize(width: s.titleWidth, height: nil))
        subviews[1].place(at: Point(x: bounds.x + s.title.width + Self.gap, y: midY - s.control.height / 2), anchor: .topLeading,
                          proposal: ProposedSize(width: s.control.width, height: nil))
    }
}

/// A segmented `Picker`'s options (`DD-V` item 5, amended by `SR-G`): every segment as wide as the
/// widest segment's ideal width while the proposal allows, else an equal share that is never less than
/// a segment's own ideal width (`NSSegmentedControl`'s distribution, probe `swiftui-segmented-sizing.swift`
/// SG2; PA1: Alpha, Beta, Gamma all 70). `widths(natural:available:)` is the one rule `sizeThatFits` and
/// `placeSubviews` share. Side by side from the leading edge, as tall as the tallest.
struct EqualWidthRow: ProposalLayout {
    /// Every segment an equal share of the offer, when it holds them all (`UC-K`).
    var fillsOffer = false
    private func naturals(_ subviews: MeasurementSubviews) -> [Double] {
        var out: [Double] = []
        for index in subviews.indices { out.append(subviews[index].sizeThatFits(ProposedSize(width: nil, height: nil)).size.width) }
        return out
    }
    private func naturals(_ subviews: PlacementSubviews) -> [Double] {
        var out: [Double] = []
        for index in subviews.indices { out.append(subviews[index].sizeThatFits(ProposedSize(width: nil, height: nil)).size.width) }
        return out
    }
    static func widths(natural: [Double], available: Double?, fillsOffer: Bool = false) -> [Double] {
        let widest = natural.max() ?? 0
        if fillsOffer, let available, available.isFinite, available >= widest * Double(natural.count) {
            return natural.map { _ in available / Double(natural.count) }
        }
        guard let available, available < widest * Double(natural.count) else { return natural.map { _ in widest } }
        var fixed = Array(repeating: false, count: natural.count)
        var remaining = available, open = natural.count
        var changed = true
        while changed, open > 0 {
            changed = false
            let share = remaining / Double(open)
            for index in natural.indices where !fixed[index] && natural[index] > share {
                fixed[index] = true; remaining -= natural[index]; open -= 1; changed = true
            }
        }
        let share = open > 0 ? remaining / Double(open) : 0
        return natural.indices.map { fixed[$0] ? natural[$0] : share }
    }

    func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        let finite = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let widths = Self.widths(natural: naturals(subviews), available: finite, fillsOffer: fillsOffer)
        var tallest = 0.0
        for index in subviews.indices {
            tallest = Swift.max(tallest, subviews[index].sizeThatFits(ProposedSize(width: widths[index], height: nil)).size.height)
        }
        return LayoutMeasurement(size: SizeD(width: widths.reduce(0, +), height: tallest))
    }

    func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        let widths = Self.widths(natural: naturals(subviews), available: bounds.width, fillsOffer: fillsOffer)
        var x = bounds.x
        for index in subviews.indices {
            subviews[index].place(at: Point(x: x, y: bounds.y), anchor: .topLeading,
                                  proposal: ProposedSize(width: widths[index], height: bounds.height))
            x += widths[index]
        }
    }
}

/// What `.tag(_:)` returns (ruling `DD-V` items 2 and 6). **Public only because
/// `.tag` returns it** (SwiftUI's returns `some View`); its initialiser is
/// internal.
///
/// **Inside a `Picker`** it is an option: during layout it reads the innermost
/// `PickerScope`, appends its tag, and builds its chrome — a segment `Box`
/// (horizontal padding 12, 24 tall by a zero-width strut, `.surface` when
/// selected, corner radius 5) or a radio row (a 14-point circle `Box`, corner
/// radius 7, `.accent` when selected or `.surface` with a `.separator` border,
/// 7, then the content). The chrome takes the option's slot, named by the
/// content's `.id` when it has one; its handlers write the tag on a click and
/// declare `.radioButton`, value `"1"`/`"0"`, `.selected` when chosen.
///
/// **Outside a picker it is transparent** (`DD-V` item 6; record §05's row: a
/// tag is stored and read by nothing there): it forwards **every** `Element`
/// requirement — the group entry, so the content takes the slot at its own id
/// with its own `@State` bound and its own lowered record passed through; the
/// three phases; and `elementID` — never only the phases (`DD-AC` item 5).
public struct TaggedElement<Content: Element>: Element {
    var content: Content
    var tag: AnyHashable
    /// The `.help` text written on the option's content, lifted onto a segmented option's chrome (`SE-C`).
    var help: String?
    private var chrome: Chrome?

    /// The option's title — the string of the content's `Text`, seen through the modifier wrappers
    /// around it (`optionText(of:)`, `SE-D`), else the tag's description (divergence 128): what a menu
    /// picker and a toolbar picker show for it.
    var optionTitle: String { optionText(of: content)?.string ?? String(describing: tag.base) }

    typealias Chrome = Box<Pair<Box<EmptyGroup>, Content>>

    init(content: Content, tag: AnyHashable, help: String? = nil) {
        self.content = content
        self.tag = tag
        self.help = help
    }

    public var elementID: ElementID? { content.elementID }

    /// Which way this frame's layout went, carried to prepaint and paint.
    public struct GroupLayout { var state: Either<Content.GroupLayout, SingleElementLayout<Chrome>> }
    public struct GroupPrepaint { var state: Either<Content.GroupPrepaint, Chrome.PrepaintState?> }
    public struct LayoutState { var state: Either<Content.LayoutState, Chrome.Layout> }
    public struct PrepaintState { var state: Either<Content.PrepaintState, Chrome.PrepaintState> }

    /// A bare (outside a picker) or option phase state — or a menu picker's
    /// recorded option, which laid nothing out and has no phases (`SV-P`
    /// item 3).
    enum Either<Bare, Option> {
        case bare(Bare)
        case option(Option)
        case recorded
    }

    /// Records this option in a menu picker's scope (`SV-P` item 3): its tag
    /// and its title — the content's `Text` string, else the tag's
    /// description (divergence 128).
    private func record(in scope: PickerScope) {
        scope.options.append((tag, optionTitle, help))
        scope.tags.append(tag)
    }

    /// A touch segment's label font (`UC-K`), written into the environment around its chrome; `nil` on a desktop window and
    /// for a radio. Read off the chrome (a segment is centred, only the selected one has a fill) and not stored: a field
    /// here made every option of every desktop picker bigger (`aDesktopFrameCostsWhatItDid`).
    private func segmentLabel(of chrome: Chrome, in environment: EnvironmentValues) -> TouchSegmentLabel? {
        guard environment.usesTouchStyles, chrome.style.justifyContent == .center else { return nil }
        return chrome.decoration.background == nil ? .regular : .selected
    }

    /// The option chrome for `scope`, or `nil` outside a picker.
    private mutating func makeChrome(_ scope: PickerScope) -> Chrome {
        let selected = scope.matches(tag)
        scope.tags.append(tag)
        var row = Style()
        row.flexDirection = .row
        row.alignItems = .center
        var lead = Style()
        var chrome: Chrome
        switch scope.kind {
        case .segmented:
            row.justifyContent = .center
            row.padding.left = .pixels(Pixels(12))
            row.padding.right = .pixels(Pixels(12))
            lead.size = Size(width: .length(.pixels(Pixels(0))), height: .length(.pixels(Pixels(scope.metrics.cellHeight))))
            // `UC-K`: a touch segment's thumb is `selectedSegment` with no edge; the track's padding insets it. Both
            // are built only for the selected segment, as before: a desktop picker costs what it did.
            let touch = scope.metrics.touch
            chrome = Box(style: row,
                         decoration: Decoration(background: selected ? (touch ? TouchPalette.selectedSegment : PickerScope.selectedSegmentFill) : nil,
                                                    cornerRadius: Pixels(scope.thumbRadius),
                                                    border: selected && !touch ? BorderStyle(PickerScope.selectedSegmentEdge, width: Pixels(1)) : nil),
                         content: Pair(Box(style: lead), content))
        case .menu:
            // Unreachable: a menu option records itself before any chrome.
            preconditionFailure("TaggedElement: a menu picker's option builds no chrome (SV-P item 3)")
        case .radioGroup:
            row.gap = Axes(both: .pixels(Pixels(7)))
            lead.size = Size(width: .length(.pixels(Pixels(14))), height: .length(.pixels(Pixels(14))))
            let circle = Decoration(background: selected ? scope.accent : .surface, cornerRadius: Pixels(7),
                                    border: selected ? nil : BorderStyle(.separator, width: Pixels(1)))
            chrome = Box(style: row, content: Pair(Box(style: lead, decoration: circle), content))
        }
        chrome.elementID = content.elementID
        let tag = self.tag
        chrome.handlers.onClick = { scope.write(tag) }
        chrome.handlers.axNode = AXNode(role: .radioButton, value: selected ? "1" : "0",
                                        traits: selected ? [.selected] : [])
        if scope.kind == .segmented, let help {
            // `SE-C`: a segment's tooltip over its whole hit area, and its AXHelp (SwiftUI's
            // `toolTip(forSegment:)`); a `.disabled` on the option is ignored there, so here.
            chrome.handlers.contextual = ContextualAttachment(locatedMenu: nil, help: help)
            chrome.handlers.axNode.declarations.hint = help
        }
        if let pickerIdentifier = scope.identifier {
            chrome.handlers.axNode.declarations.derivedIdentifier = "\(pickerIdentifier).\(tag.base)"
        }
        return chrome
    }

    /// Runs `body` with a barrier pushed, so a tag inside this option's content
    /// is transparent.
    private static func behindBarrier<T>(_ body: () -> T) -> T {
        PickerScope.stack.append(nil)
        defer { PickerScope.stack.removeLast() }
        return body()
    }

    public mutating func requestGroupLayout(under parent: GlobalElementID?, at cursor: inout Int,
                                            pass: inout LayoutPass) -> ([LayoutNodeID], GroupLayout) {
        guard let scope = PickerScope.current else {
            chrome = nil
            let (nodes, layout) = content.requestGroupLayout(under: parent, at: &cursor, pass: &pass)
            return (nodes, GroupLayout(state: .bare(layout)))
        }
        if scope.kind == .menu {
            // One identity slot, no node (`SV-P` item 3).
            chrome = nil
            record(in: scope)
            cursor += 1
            return ([], GroupLayout(state: .recorded))
        }
        var built = makeChrome(scope)
        let label = segmentLabel(of: built, in: pass.frame.environmentTop)
        let (nodes, layout) = Self.behindBarrier {
            if let label {   // a desktop segment takes no closure (the cost twin, `UC-K`)
                return pass.frame.withSegmentLabel(label) { built.requestGroupLayout(under: parent, at: &cursor, pass: &pass) }
            }
            return built.requestGroupLayout(under: parent, at: &cursor, pass: &pass)
        }
        chrome = built
        return (nodes, GroupLayout(state: .option(layout)))
    }

    public mutating func prepaintGroup(layout: inout GroupLayout, pass: inout PrepaintPass) -> GroupPrepaint {
        switch layout.state {
        case .bare(var inner):
            let prepaint = content.prepaintGroup(layout: &inner, pass: &pass)
            layout.state = .bare(inner)
            return GroupPrepaint(state: .bare(prepaint))
        case .option(var inner):
            guard var built = chrome else { preconditionFailure(Self.mismatch) }
            let prepaint = if let label = segmentLabel(of: built, in: pass.frame.environmentTop) {
                pass.frame.withSegmentLabel(label) { built.prepaintGroup(layout: &inner, pass: &pass) }
            } else {
                built.prepaintGroup(layout: &inner, pass: &pass)
            }
            chrome = built
            layout.state = .option(inner)
            return GroupPrepaint(state: .option(prepaint))
        case .recorded:
            return GroupPrepaint(state: .recorded)
        }
    }

    public mutating func paintGroup(layout: inout GroupLayout, prepaint: inout GroupPrepaint,
                                    pass: inout PaintPass) {
        switch (layout.state, prepaint.state) {
        case (.bare(var inner), .bare(var innerPrepaint)):
            content.paintGroup(layout: &inner, prepaint: &innerPrepaint, pass: &pass)
            layout.state = .bare(inner)
            prepaint.state = .bare(innerPrepaint)
        case (.option(var inner), .option(var innerPrepaint)):
            guard var built = chrome else { preconditionFailure(Self.mismatch) }
            if let label = segmentLabel(of: built, in: pass.frame.environmentTop) {
                pass.frame.withSegmentLabel(label) { built.paintGroup(layout: &inner, prepaint: &innerPrepaint, pass: &pass) }
            } else {
                built.paintGroup(layout: &inner, prepaint: &innerPrepaint, pass: &pass)
            }
            chrome = built
            layout.state = .option(inner)
            prepaint.state = .option(innerPrepaint)
        case (.recorded, .recorded):
            break
        default:
            preconditionFailure(Self.mismatch)
        }
    }

    public mutating func requestLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (LayoutNodeID, LayoutState) {
        guard let scope = PickerScope.current else {
            chrome = nil
            let (node, state) = content.requestLayout(id, pass: &pass)
            return (node, LayoutState(state: .bare(state)))
        }
        if scope.kind == .menu {
            // The single entry must answer a node: one zero-size leaf (`SV-P` item 3).
            chrome = nil
            record(in: scope)
            let node = pass.frame.requestNativeLeaf { _ in LayoutMeasurement(size: SizeD(width: 0, height: 0)) }
            return (node, LayoutState(state: .recorded))
        }
        var built = makeChrome(scope)
        let label = segmentLabel(of: built, in: pass.frame.environmentTop)
        let (node, state) = Self.behindBarrier {
            if let label { return pass.frame.withSegmentLabel(label) { built.requestLayout(id, pass: &pass) } }
            return built.requestLayout(id, pass: &pass)
        }
        chrome = built
        return (node, LayoutState(state: .option(state)))
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout LayoutState,
                                  pass: inout PrepaintPass) -> PrepaintState {
        switch layout.state {
        case .bare(var inner):
            let prepaint = content.prepaint(id, bounds: bounds, layout: &inner, pass: &pass)
            layout.state = .bare(inner)
            return PrepaintState(state: .bare(prepaint))
        case .option(var inner):
            guard var built = chrome else { preconditionFailure(Self.mismatch) }
            let prepaint = if let label = segmentLabel(of: built, in: pass.frame.environmentTop) {
                pass.frame.withSegmentLabel(label) { built.prepaint(id, bounds: bounds, layout: &inner, pass: &pass) }
            } else {
                built.prepaint(id, bounds: bounds, layout: &inner, pass: &pass)
            }
            chrome = built
            layout.state = .option(inner)
            return PrepaintState(state: .option(prepaint))
        case .recorded:
            return PrepaintState(state: .recorded)
        }
    }

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout LayoutState,
                               prepaint: inout PrepaintState, pass: inout PaintPass) {
        switch (layout.state, prepaint.state) {
        case (.bare(var inner), .bare(var innerPrepaint)):
            content.paint(id, bounds: bounds, layout: &inner, prepaint: &innerPrepaint, pass: &pass)
            layout.state = .bare(inner)
            prepaint.state = .bare(innerPrepaint)
        case (.option(var inner), .option(var innerPrepaint)):
            guard var built = chrome else { preconditionFailure(Self.mismatch) }
            if let label = segmentLabel(of: built, in: pass.frame.environmentTop) {
                pass.frame.withSegmentLabel(label) { built.paint(id, bounds: bounds, layout: &inner, prepaint: &innerPrepaint, pass: &pass) }
            } else {
                built.paint(id, bounds: bounds, layout: &inner, prepaint: &innerPrepaint, pass: &pass)
            }
            chrome = built
            layout.state = .option(inner)
            prepaint.state = .option(innerPrepaint)
        case (.recorded, .recorded):
            break
        default:
            preconditionFailure(Self.mismatch)
        }
    }

    private static var mismatch: String {
        "TaggedElement: the phase state disagrees with the element about whether it is a picker option — "
            + "its content was rebuilt mid-frame"
    }
}

/// An element that wraps an option's content without changing its text, so the title can be read through it
/// (`SE-D`): an environment scope (`.disabled`, `.foregroundStyle`) or a modifier layer.
@MainActor
protocol OptionTextCarrying {
    var optionText: Text? { get }
}

extension EnvironmentScope: OptionTextCarrying {
    var optionText: Text? { MetalUI.optionText(of: content) }
}

extension ModifiedContent: OptionTextCarrying {
    var optionText: Text? { MetalUI.optionText(of: content) }
}

/// The `Text` an option's title is read from: the content itself, else the one inside its modifier wrappers
/// (one shared lookup for the menu picker, the toolbar picker and the segmented chrome's help); `nil` for an
/// option with no `Text`, whose title is its tag's description. A plain `Text` is one cast, as before.
@MainActor
func optionText<Content>(of content: Content) -> Text? {
    if let text = content as? Text { return text }
    return (content as? any OptionTextCarrying)?.optionText
}

extension Element {
    /// Marks this element as a `Picker` option whose selection value is
    /// `value` (SwiftUI's `.tag(_:)`, `DD-V` item 1). **Outside a picker it
    /// changes nothing** (`DD-V` item 6).
    public func tag<V: Hashable>(_ value: V) -> TaggedElement<Self> {
        TaggedElement(content: self, tag: AnyHashable(value))
    }
}

extension StyledElement {
    /// `Element.tag(_:)` for a styled option, which also takes the option's own `.help` text (`SE-C`): in a
    /// segmented `Picker`, `Text("B").help("Widen the pane").tag(1)` gives that whole segment the tooltip and its
    /// accessibility element the help, as SwiftUI's `toolTip(forSegment:)` and `AXHelp` do. A `.disabled` written on
    /// an option is ignored, as in SwiftUI. Elsewhere it is `tag(_:)`.
    public func tag<V: Hashable>(_ value: V) -> TaggedElement<Self> {
        TaggedElement(content: self, tag: AnyHashable(value), help: handlers.contextual?.help)
    }
}
