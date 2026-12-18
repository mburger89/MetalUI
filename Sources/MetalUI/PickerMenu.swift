import MetalUICore
import MetalUILayout
import MetalUIPlatform
import MetalUITextSystem

// Platform services, lane 3 — the menu `Picker`'s pull-down (rulings `SV-P`,
// `SV-AA`, `SV-S`, `SV-Q`; spec §4.3). `Picker.swift` owns the style and the
// option discovery; this file is the button: `Menu`'s chrome (a `Button` with a
// ` ⌄` indicator, `MN-H` item 1) whose label is an option sink — the caller's
// content, each `.tag`ged option recording itself and laying out nothing —
// followed by the selected option's title in a box as wide as the widest
// option's. The sink comes first, so the label reads this frame's options.

/// A menu picker's pull-down button (`SV-P` items 2, 4–6): `Menu`'s recipe —
/// the anchor recorded in prepaint, a click, Space (Return off Apple) or an
/// accessibility press opening the recorded options through
/// `Window.openPullDownMenu`, none of them while disabled (`Button`'s one
/// gate) — published as a `.popUpButton` labelled by the picker's title, its
/// value the selected option's title.
struct PickerMenuButton<Content: ElementGroup>: Element {
    typealias Chrome = Button<Pair<OptionSink<Content>, PickerMenuLabel>>
    var button: Chrome
    let scope: PickerScope
    let title: String

    init(content: Content, scope: PickerScope, title: String, pickerID: GlobalElementID) {
        self.scope = scope
        self.title = title
        let label = Pair(OptionSink(content: content), PickerMenuLabel(scope: scope, pickerID: pickerID))
        self.button = Button(action: {}) { label }
    }

    mutating func requestLayout(_ id: GlobalElementID, pass: inout LayoutPass)
        -> (LayoutNodeID, Chrome.LayoutState) {
        button.requestLayout(id, pass: &pass)
    }

    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Chrome.LayoutState,
                           pass: inout PrepaintPass) -> Chrome.PrepaintState {
        let presenter = pass.frame.menuPresenter
        let isEnabled = pass.frame.environmentTop.isEnabled
        let scope = scope
        pass.frame.recordPresentationAnchor(id, bounds: bounds)
        var composed = button.handlers
        composed.onClick = { [weak presenter] in
            // The options the last layout recorded, as toggles, the selected
            // one on (`P1` `state=on`) and highlighted on an in-window open
            // (`SV-Q`); choosing one writes its tag (`P1` pick=1).
            let selected = scope.options.firstIndex { scope.matches($0.tag) }
            presenter?.openPullDown(id, isEnabled: isEnabled, initialHighlight: selected, flipGap: 0) {
                MenuItems([PickerMenuOptions(scope: scope)])
            }
        }
        composed.axNode.popUpButtonHint = true   // SV-S: AXPopUpButton (P0–P3)
        composed.axNode.label = title
        composed.axNode.value = scope.selectedTitle
        if let identifier = scope.identifier { composed.axNode.declarations.identifier = identifier }   // `DA-F`
        button.handlers = composed
        return button.prepaint(id, bounds: bounds, layout: &layout, pass: &pass)
    }

    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Chrome.LayoutState,
                        prepaint: inout Chrome.PrepaintState, pass: inout PaintPass) {
        button.paint(id, bounds: bounds, layout: &layout, prepaint: &prepaint, pass: &pass)
    }
}

/// A menu picker's options as menu items, evaluated at open (`MN-D` item 4):
/// one toggle per recorded option, on for the selected one; choosing writes
/// the option's tag.
@MainActor
struct PickerMenuOptions: MenuContent {
    let nodes: [MenuNode]

    init(scope: PickerScope) {
        nodes = scope.options.map { option in
            let tag = option.tag
            return MenuNode(kind: .toggle, title: option.title, isEnabled: true, isOn: scope.matches(tag),
                            run: { scope.write(tag) }, help: option.help)
        }
    }

    func _menuNodes(in context: _MenuContext) -> _MenuNodes {
        _MenuNodes(nodes.map { node in
            var node = node
            node.isEnabled = context.isEnabled
            return node
        })
    }
}

/// The caller's content inside a menu picker's button, taking **one**
/// identity slot whatever the option count (`SV-P` item 3): its options record
/// themselves into the picker's scope and register no node; its children
/// number from 0 under the sink's own id.
struct OptionSink<Content: ElementGroup>: ElementGroup {
    /// The caller's content lives on the heap (`BY-N`, `PE-K`): a debug build holds a stack slot for every copy of a
    /// value this size (three options are about 12 KB) in every frame between here and the deepest leaf, and the sink is
    /// copied through the button, its label pair and the picker's box. A fresh holder is made per frame from the picker's
    /// own content, so a layout never writes through to the picker.
    private final class Holder {
        var content: Content
        init(_ content: Content) { self.content = content }
    }
    private let holder: Holder

    init(content: Content) { holder = Holder(content) }

    mutating func requestGroupLayout(under parent: GlobalElementID?, at cursor: inout Int,
                                     pass: inout LayoutPass) -> ([LayoutNodeID], Content.GroupLayout) {
        let id = GlobalElementID.child(of: parent, at: cursor, name: nil)
        cursor += 1
        var inner = 0
        return holder.content.requestGroupLayout(under: id, at: &inner, pass: &pass)
    }

    mutating func prepaintGroup(layout: inout Content.GroupLayout,
                                pass: inout PrepaintPass) -> Content.GroupPrepaint {
        holder.content.prepaintGroup(layout: &layout, pass: &pass)
    }

    mutating func paintGroup(layout: inout Content.GroupLayout, prepaint: inout Content.GroupPrepaint,
                             pass: inout PaintPass) {
        holder.content.paintGroup(layout: &layout, prepaint: &prepaint, pass: &pass)
    }
}

/// A menu picker's label (`SV-P` item 2, `SV-AA`): the selected option's
/// title — `""` when no tag matches (`P5`) — in a box as wide as the widest
/// option title, then ` ⌄` (hidden from accessibility, as `Menu`'s). The
/// width is measured through `Frame.textSystem` (`TS-A`) once per change of
/// the titles, the font or the scale (`PickerTitleWidths`).
struct PickerMenuLabel: Element {
    typealias Inner = Box<Pair<ModifiedElement<EnvironmentScope<Text>>, Box<EnvironmentScope<Text>>>>
    let scope: PickerScope
    let pickerID: GlobalElementID

    enum LayoutState {
        case desktop(Inner, Inner.Layout)
        /// A touch window's label (`UC-K`), erased and held by `PickerTitleWidths` (`touchLabel(for:)`): see `requestTouchLayout`.
        /// No payload, so the desktop's state keeps its size (an enum with a second payload added a tag, and a desktop
        /// frame paid for it: `aDesktopFrameCostsWhatItDid`).
        case touch
    }

    enum PrepaintState {
        case desktop(Inner.PrepaintState)
        case touch
    }

    mutating func requestLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (LayoutNodeID, LayoutState) {
        let frame = pass.frame
        if frame.environmentTop.usesTouchStyles { return requestTouchLayout(id, pass: &pass) }
        let font = frame.textSystem.resolveFont(resolveTextStyle(TextStyleRequest(), in: frame.environmentTop)
            .descriptor)
        let titles = scope.options.map(\.title)
        let width = frame.pickerTitleWidths.width(for: pickerID, titles: titles, font: font,
                                                  scale: frame.scaleFactor) {
            Float(frame.textSystem.measure($0, font: font, wrappingAt: nil).widestLine)
        }
        // The title's ideal is its basis; it may give up the chevron's width, to at most 24 (the old floors for short
        // titles: the `Picker.menu` pin at 67), and truncates, so a squeezed picker shows a shorter value and keeps its
        // indicator (`BY-O`). The cap keeps a long option list from holding the capsule wide while the picker's own title
        // wraps (`BY-P`): SwiftUI shortens the capsule first.
        let indicator = frame.environmentTop.menuIndicatorText
        let chevronWidth = indicator.isEmpty ? 0
            : Float(frame.textSystem.measure(indicator, font: font, wrappingAt: nil).widestLine)
        let ideal = Pixels(width.rounded(.up)), floor = Pixels(min(24, max(0, width.rounded(.up) - chevronWidth)))
        var row = Style()
        row.flexDirection = .row
        row.alignItems = .center
        // `BY-N`: the chevron is one line, so a narrow button is 24 tall with it inline, never wrapped under the value.
        // `BY-O`: the chevron never shrinks (`flexShrink = 0`): under compression the title gives up width, never the indicator.
        var chevronStyle = Style()
        chevronStyle.flexShrink = 0
        var inner = Inner(style: row, content: Pair(Text(scope.selectedTitle).lineLimit(1)
                                                        .frame(minWidth: floor, idealWidth: ideal, maxWidth: ideal, alignment: .leading),
                                                    Box(style: chevronStyle,
                                                        content: Text(indicator).accessibilityHidden(true).lineLimit(1))))
        let (node, layout) = inner.requestLayout(id, pass: &pass)
        return (node, .desktop(inner, layout))
    }

    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout LayoutState,
                           pass: inout PrepaintPass) -> PrepaintState {
        switch layout {
        case .desktop(var inner, var innerLayout):
            let state = inner.prepaint(id, bounds: bounds, layout: &innerLayout, pass: &pass)
            layout = .desktop(inner, innerLayout)
            return .desktop(state)
        case .touch:
            pass.frame.pickerTitleWidths.touchLabel(for: pickerID)?.element.prepaint(id, bounds: bounds, pass: &pass)
            return .touch
        }
    }

    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout LayoutState,
                        prepaint: inout PrepaintState, pass: inout PaintPass) {
        switch (layout, prepaint) {
        case (.desktop(var inner, var innerLayout), .desktop(var state)):
            inner.paint(id, bounds: bounds, layout: &innerLayout, prepaint: &state, pass: &pass)
            layout = .desktop(inner, innerLayout)
            prepaint = .desktop(state)
        case (.touch, .touch):
            pass.frame.pickerTitleWidths.touchLabel(for: pickerID)?.element.paint(id, bounds: bounds, pass: &pass)
        default:
            preconditionFailure("PickerMenuLabel: the phase states disagree about the idiom")
        }
    }
}

/// The window-owned cache of each menu picker's widest option title
/// (`SV-AA`): keyed by the picker's id, valid while its titles (in order), its
/// resolved `FontKey` and the display scale are unchanged. Handed to every
/// frame (a `Frame` built outside a window gets a fresh one); entries no build
/// used are dropped after each build (`sweep`), so it holds only live pickers.
@MainActor
final class PickerTitleWidths {
    private struct Entry {
        var titles: [String]
        var font: FontKey
        var scale: Float
        var width: Float
    }

    private var entries: [GlobalElementID: Entry] = [:]
    /// The pickers a build used since the last sweep, each with its touch menu label when it has one (`UC-K`): the erased
    /// label a touch menu picker lays out is held here between its layout and its paint. One field, not two: a second one
    /// made this object (one per frame) bigger and every desktop frame's allocations with it
    /// (`aDesktopFrameCostsWhatItDid`).
    private var touched: [GlobalElementID: TouchLabelHolder?] = [:]

    func hold(touchLabel: TouchLabelHolder, for id: GlobalElementID) { touched.updateValue(touchLabel, forKey: id) }
    func touchLabel(for id: GlobalElementID) -> TouchLabelHolder? { touched[id] ?? nil }

    /// The widest of `titles` for `id`, measuring each through `measure` only
    /// when the key differs from the last one stored.
    func width(for id: GlobalElementID, titles: [String], font: FontKey, scale: Float,
               measure: (String) -> Float) -> Float {
        if touched.index(forKey: id) == nil { touched.updateValue(nil, forKey: id) }
        if let entry = entries[id], entry.font == font, entry.scale == scale, entry.titles == titles {
            return entry.width
        }
        var widest: Float = 0
        for title in titles { widest = max(widest, measure(title)) }
        entries[id] = Entry(titles: titles, font: font, scale: scale, width: widest)
        return widest
    }

    /// Drops the entries no build used since the last sweep.
    func sweep() {
        entries = entries.filter { touched.index(forKey: $0.key) != nil }
        touched.removeAll(keepingCapacity: true)
    }
}
