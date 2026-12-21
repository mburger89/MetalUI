import MetalUICore
import MetalUILayout
import MetalUIPlatform

// Menus, popovers and tooltips, lane 3 — `.popover` on both vocabularies
// (rulings `MN-L`, `MN-M`, `MN-N`, `MN-O`, `MN-X`, `MN-Y`, `MN-Z`; spec
// `docs/superpowers/specs/2026-10-02-menus-popovers-design.md` §2.6, §3.7,
// §3.8). SwiftUI's side is `docs/probes/swiftui-menus-popovers.swift`, arms
// P1–P7.

/// An anchored popover — what `.popover(isPresented:attachmentAnchor:arrowEdge:content:)`,
/// `.popover(item:attachmentAnchor:arrowEdge:content:)` and the MetalUI-only
/// `anchoredOverlay(…)` return (rulings `MN-L`, `OV-A`).
///
/// **A wrapper on both vocabularies, one identity level**
/// (`DraggablePreviewModifier`'s recipe, `DN-J` item 3): `content` numbers
/// from 0 under its id and the popover's slot is cursor 1 — never `-1`, which
/// is `.overlay`'s (`MC-P`) — so only a caller of `.popover` gets a new level
/// and no existing id moves.
public struct PopoverModifier<Content: ElementGroup, PopoverContent: ElementGroup>: Element {
    /// The anchor: the element the popover points at.
    public var content: Content
    /// The popover's content and the name its chrome takes (`item:`'s id), or
    /// `nil` while dismissed — read fresh at each layout.
    var presented: @MainActor () -> (name: String?, content: PopoverContent)?
    /// Writes the binding `false` (or `nil`), from input (`MN-N`).
    var dismiss: @MainActor () -> Void
    /// What is presented and where (`OV-A`, `OV-B`): a popover against its
    /// attachment anchor, or a chrome-less overlay at a point.
    var kind: PopoverKind
    /// The rectangle of a ``CodeView``'s text this popover points at, resolved by the view in this build's prepaint
    /// (`CV-AQ`); `nil` for every other anchor.
    var textAnchor: CodeTextAnchorBox?

    init(content: Content, kind: PopoverKind,
         presented: @escaping @MainActor () -> (name: String?, content: PopoverContent)?,
         dismiss: @escaping @MainActor () -> Void, textAnchor: CodeTextAnchorBox? = nil) {
        self.content = content
        self.kind = kind
        self.textAnchor = textAnchor
        self.presented = presented
        self.dismiss = dismiss
    }

    /// What `requestLayout` hands the later phases: the anchor's layout and
    /// the popover's slot, its layout and (once prepainted) its prepaint.
    public struct Layout {
        var content: Content.GroupLayout
        var slot: PopoverSlot<PopoverContent>
        var slotLayout: PopoverSlot<PopoverContent>.GroupLayout
        var slotPrepaint: PopoverSlot<PopoverContent>.GroupPrepaint?
    }

    /// The wrapper's identity level is entered as every element's is, but **not counted as a request**
    /// (`Frame.elementRequests`) while the popover is closed: `layOutPopover` counts it once it presents
    /// (ruling `MN-AR`). The anchor's id, `@State` and node are the same open or closed, so opening never remounts it.
    public mutating func requestGroupLayout(under parent: GlobalElementID?, at cursor: inout Int,
                                            pass: inout LayoutPass)
        -> ([LayoutNodeID], SingleElementLayout<Self>) {
        let id = GlobalElementID.enteringGroupMember(self, name: elementID, under: parent,
                                                     at: &cursor, pass: &pass, counted: false)
        let (node, state) = requestLayout(id, pass: &pass)
        return ([node], SingleElementLayout(id: id, node: node, state: state))
    }

    public mutating func requestLayout(_ id: GlobalElementID,
                                       pass: inout LayoutPass) -> (LayoutNodeID, Layout) {
        var cursor = 0
        let (children, contentLayout) = content.requestGroupLayout(under: id, at: &cursor, pass: &pass)
        precondition(children.count == 1, "a popover modifier requires one child")
        let (slot, slotLayout) = layOutPopover(id, at: &cursor, pass: &pass)
        return (children[0], Layout(content: contentLayout, slot: slot, slotLayout: slotLayout, slotPrepaint: nil))
    }

    /// The popover's slot at `cursor` (1): an evaluated optional produced only
    /// while presented **and** placeable. A popover needs the anchor the last
    /// frame recorded for this wrapper (`MN-M` item 2), resolved through its
    /// attachment anchor (`OV-B`); an overlay needs its point in the window
    /// (`overlayPoint`, `OV-K`). One with neither yet asks for one more frame
    /// and appears on it. Its placeholder joins no parent: this wrapper hands
    /// its parent the anchor's node alone (`DN-Y` item 2's footing).
    func layOutPopover(_ id: GlobalElementID, at cursor: inout Int,
                       pass: inout LayoutPass) -> (PopoverSlot<PopoverContent>, PopoverSlot<PopoverContent>.GroupLayout) {
        let frame = pass.frame
        var slot = PopoverSlot<PopoverContent>(nil)
        if let (name, body) = presented() {
            frame.elementRequests += 1   // a presenting wrapper is a request; a closed one is not (`MN-AR`)
            let previous = frame.previousPresentationAnchors[id]
            // Each kind builds its presentation in its own non-inlined function: the `AnchoredPresentation` temporaries of four
            // arms in one frame cost a debug build's recursive layout path stack a Windows worker (1 MiB) does not have (`HP-O`).
            switch kind {
            case .popover(let attachment, let edge): slot = popoverSlot(id, name, body, previous, attachment, edge, frame)
            case .overlay(let point, let space, let anchor): slot = overlaySlot(id, name, body, previous, point, space, anchor, frame)
            case .sheet(let onDismiss): slot = sheetSlot(id, body, previous, onDismiss)
            case .suggestion(let edge, let alignment, let spacing): slot = suggestionSlot(id, name, body, previous, edge, alignment, spacing, frame)
            }
        }
        let (_, layout) = slot.requestGroupLayout(under: id, at: &cursor, pass: &pass)
        return (slot, layout)
    }

    @inline(never)
    private func popoverSlot(_ id: GlobalElementID, _ name: String?, _ body: PopoverContent, _ previous: Bounds<Pixels>?,
                             _ attachment: PopoverAttachmentAnchor, _ edge: Edge, _ frame: Frame) -> PopoverSlot<PopoverContent> {
        guard let previous else { frame.requestAnotherFrame(); return PopoverSlot(nil) }
        let traits = frame.rootEnvironment.interfaceTraits   // `UC-I`: a desktop window answers `.desktop` and reads on
        let look = traits.idiom == .touch ? PopoverLook.touch : PopoverLook.desktop
        let compact = look.isTouch && traits.isHorizontallyCompact
        return PopoverSlot(AnchoredPresentation(
            content: Self.chrome(body, name: name, padding: look.padding, textAnchor: textAnchor), owner: id,
            anchor: previous,
            placement: compact ? .compactSheet : .popover(anchor: attachment.resolve(in: previous), edge: edge),
            chrome: true, consumesAnchorPress: textAnchor == nil, dismiss: dismiss, look: look))
    }

    @inline(never)
    private func overlaySlot(_ id: GlobalElementID, _ name: String?, _ body: PopoverContent, _ previous: Bounds<Pixels>?,
                             _ point: Point<Pixels>, _ space: CoordinateSpace, _ anchor: UnitPoint,
                             _ frame: Frame) -> PopoverSlot<PopoverContent> {
        guard let windowPoint = Self.overlayPoint(point, in: space, for: id, frame: frame) else {
            frame.requestAnotherFrame(); return PopoverSlot(nil)
        }
        let declarer = previous ?? Bounds(origin: windowPoint, size: Size(width: Pixels(0), height: Pixels(0)))
        return PopoverSlot(AnchoredPresentation(
            content: Self.chrome(body, name: name, padding: 0), owner: id, anchor: declarer,
            placement: .overlay(point: windowPoint, anchor: anchor),
            chrome: false, consumesAnchorPress: false, dismiss: dismiss))
    }

    @inline(never)
    private func sheetSlot(_ id: GlobalElementID, _ body: PopoverContent, _ previous: Bounds<Pixels>?,
                           _ onDismiss: (@MainActor () -> Void)?) -> PopoverSlot<PopoverContent> {
        // A sheet needs no anchor (`SV-AV`): it is placed against the window, so it appears the frame it is
        // presented in. The item's name is unused (`SV-AZ`).
        PopoverSlot(AnchoredPresentation(
            content: Self.chrome(body, name: nil, padding: 0, popoverHint: false, sheet: true), owner: id,
            anchor: previous ?? Bounds(origin: Point(x: Pixels(0), y: Pixels(0)),
                                       size: Size(width: Pixels(0), height: Pixels(0))),
            placement: .sheet, chrome: true, consumesAnchorPress: false, dismiss: dismiss,
            isModal: true, onDismiss: onDismiss))
    }

    @inline(never)
    private func suggestionSlot(_ id: GlobalElementID, _ name: String?, _ body: PopoverContent, _ previous: Bounds<Pixels>?,
                                _ edge: VerticalEdge, _ alignment: HorizontalAlignment, _ spacing: Float,
                                _ frame: Frame) -> PopoverSlot<PopoverContent> {
        guard let previous else { frame.requestAnotherFrame(); return PopoverSlot(nil) }
        return PopoverSlot(AnchoredPresentation(
            content: Self.chrome(body, name: name, padding: 0, popoverHint: false, textAnchor: textAnchor), owner: id,
            anchor: previous,
            placement: .suggestion(anchor: previous, edge: edge, alignment: alignment, spacing: spacing),
            chrome: false, consumesAnchorPress: false, dismiss: dismiss))
    }

    /// An overlay's point in the window (`OV-K`, `OV-N`, `OV-S`), or `nil`
    /// while it cannot be placed yet. The point is this layout's (read fresh);
    /// only its space's map comes from the last frame: `.global` is the point
    /// itself; `.local` and `.named` map through the space the declarer
    /// recorded in its last prepaint (`previousPresentationSpaces`), `.global`
    /// when it recorded none (a name no ancestor declares) or a degenerate one
    /// — and `nil`, one more frame, when the declarer was not laid out in the
    /// last frame at all (`OV-S`).
    static func overlayPoint(_ point: Point<Pixels>, in space: CoordinateSpace, for id: GlobalElementID,
                             frame: Frame) -> Point<Pixels>? {
        switch space {
        case .global:
            return point
        case .local, .named:
            guard frame.previousPresentationAnchors[id] != nil else { return nil }
            guard let recorded = frame.previousPresentationSpaces[id], recorded.toSpace != nil else { return point }
            return recorded.toWindow.apply(point)
        }
    }

    /// The chrome's box (`MN-M` item 5): the content padded by `padding` (12
    /// for a popover, 0 for an overlay, `OV-A` item 1), named by `item:`'s id
    /// (`ID-R`), published as a `.popover` node (`MN-O`). A popover's panel —
    /// a `.surface` rounded rectangle (radius 10) with a 1-pt `.separator`
    /// border and the default shadow — is painted by `AnchoredPresentation` as
    /// one bordered rect (a legacy `Box` would paint its fill and border as two
    /// primitives, each with its own shadow).
    static func chrome(_ body: PopoverContent, name: String?, padding: Float,
                       popoverHint: Bool = true, sheet: Bool = false,
                       textAnchor: CodeTextAnchorBox? = nil) -> Box<PopoverContent> {
        var box = Box(content: body)
        if let textAnchor, textAnchor.kind == .popover {   // a text-anchored popover's panel tells the view's hover the pointer is in it (`CV-AS`)
            box.handlers.hover = HoverAttachment.hover({ [weak textAnchor] inside in
                MainActor.assumeIsolated { textAnchor?.hover?.panel(inside) }
            }, over: nil)
        }
        box.style.padding = Edges(all: .pixels(Pixels(padding)))
        box.elementID = name.map { ElementID($0) }
        box.handlers.axNode.popoverHint = popoverHint
        if sheet {   // a sheet's node: `.sheet`, isolating the tree to itself (`SV-BA`)
            box.handlers.axNode.roleHint = .sheet
            box.handlers.axNode.declarations.addedTraits.formUnion(.isModal)
        }
        return box
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                                  pass: inout PrepaintPass) -> Content.GroupPrepaint {
        let result = content.prepaintGroup(layout: &layout.content, pass: &pass)
        // The anchor map (`MN-M` item 2): this frame's bounds, for the next
        // frame's placement. A presented popover whose anchor moved asks for
        // one more frame, which places it at the new bounds.
        let frame = pass.frame
        let previous = frame.previousPresentationAnchors[id]
        if let rect = textAnchor?.windowRect {
            // A text anchor (`CV-AQ`): the view resolved it in window points this prepaint, so it is recorded as
            // window space (and journaled for retained replay, `RW-K`), never scrolled twice.
            frame.replayPresentationAnchor(id, windowBounds: rect)
        } else {
            frame.recordPresentationAnchor(id, bounds: bounds)
        }
        textAnchor?.isPresented = layout.slot.wrapped != nil   // the view's hover holds its end only while it is (`CV-AS`)
        if layout.slot.wrapped != nil, let previous, frame.presentationAnchors[id] != previous {
            frame.requestAnotherFrame()
        }
        // An overlay's space (`OV-K`, `OV-N`): recorded whether or not it is
        // presented, so a point written with its binding places in the frame
        // presenting the write. `.local` is this element's own space, effects
        // included; `.named` the innermost space so named (nothing when none
        // is, or it is degenerate: placed as `.global`). A presented overlay
        // whose space moved asks for one more frame, as a moved anchor does.
        if case .overlay(_, let space, _) = kind {
            switch space {
            case .global: break
            case .local: frame.recordPresentationSpace(frame.localSpace(of: bounds), for: id)
            case .named(let name):
                if let named = frame.namedSpace(name) { frame.recordPresentationSpace(named, for: id) }
            }
            if layout.slot.wrapped != nil, previous != nil,
               frame.presentationSpaces[id] != frame.previousPresentationSpaces[id] {
                frame.requestAnotherFrame()
            }
        }
        var slot = layout.slot
        var slotLayout = layout.slotLayout
        // A presented popover's content is a restoring scope (`MN-AS`): its focusables register under it, so a dismissal
        // that drops the focused field returns focus to the element focused when focus entered the popover.
        let slotPrepaint = slot.wrapped == nil
            ? slot.prepaintGroup(layout: &slotLayout, pass: &pass)
            : frame.withRestoreScope(RestoreScopeKey(owner: id, at: -1, depth: 0), taints: false) {
                slot.prepaintGroup(layout: &slotLayout, pass: &pass)
            }
        layout.slot = slot
        layout.slotLayout = slotLayout
        layout.slotPrepaint = slotPrepaint
        return result
    }

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                               prepaint: inout Content.GroupPrepaint, pass: inout PaintPass) {
        content.paintGroup(layout: &layout.content, prepaint: &prepaint, pass: &pass)
        if var slotPrepaint = layout.slotPrepaint {
            layout.slot.paintGroup(layout: &layout.slotLayout, prepaint: &slotPrepaint, pass: &pass)
            layout.slotPrepaint = slotPrepaint
        }
    }
}

extension PopoverModifier: ProposalElementGroup, ProposalElement where Content: ProposalElementGroup {
    /// `requestGroupLayout`'s proposal twin: the identity level uncounted while closed (`MN-AR`).
    public mutating func requestProposalGroupLayout(under parent: GlobalElementID?, at cursor: inout Int,
                                                    pass: inout LayoutPass)
        -> ([ProposalNodeID], SingleElementLayout<Self>) {
        let id = GlobalElementID.enteringGroupMember(self, name: elementID, under: parent,
                                                     at: &cursor, pass: &pass, counted: false)
        let (node, state) = requestProposalLayout(id, pass: &pass)
        return ([node], SingleElementLayout(id: id, node: node.layoutNodeID, state: state))
    }

    public mutating func requestProposalLayout(_ id: GlobalElementID,
                                               pass: inout LayoutPass) -> (ProposalNodeID, Layout) {
        var cursor = 0
        let (children, contentLayout) = content.requestProposalGroupLayout(under: id, at: &cursor,
                                                                           pass: &pass)
        precondition(children.count == 1, "a popover modifier requires one native child")
        let (slot, slotLayout) = layOutPopover(id, at: &cursor, pass: &pass)
        return (children[0], Layout(content: contentLayout, slot: slot, slotLayout: slotLayout, slotPrepaint: nil))
    }
}

/// A popover's slot: an evaluated optional (`ID-C`) holding the anchored
/// presentation of the chrome.
typealias PopoverSlot<P: ElementGroup> = OptionalGroup<AnchoredPresentation<Box<P>>>

/// The chrome's look (`MN-M` item 5), every constant here.
enum PopoverChrome {
    static let cornerRadius: Float = 10
    static let padding: Float = 12
    static let shadowRadius: Float = 8
    static let shadowY: Float = 2
}

/// What a `PopoverModifier` presents and where (rulings `OV-A`, `OV-B`).
enum PopoverKind {
    /// `.popover`: the chrome against the attachment anchor, on the edge's
    /// side (`nil` is `.top`, P7).
    case popover(PopoverAttachmentAnchor, Edge)
    /// `anchoredOverlay`: no chrome, the content's `anchor` unit point at
    /// `point` in `space`.
    case overlay(point: Point<Pixels>, space: CoordinateSpace, anchor: UnitPoint)
    /// `suggestionOverlay`: no chrome, no key or focus capture, no dismissal; against the
    /// declarer's frame on a vertical edge (`SOC-A`).
    case suggestion(edge: VerticalEdge, alignment: HorizontalAlignment, spacing: Float)
    /// `sheet`: modal chrome centred in the window, its `onDismiss` run after it closes (`SV-AU`..`SV-AW`).
    case sheet(onDismiss: (@MainActor () -> Void)?)
}

/// `isPresented:`'s presentation: the content while the binding is `true`.
func presenting<P>(_ isPresented: Binding<Bool>, _ content: @escaping @MainActor () -> P)
    -> @MainActor () -> (name: String?, content: P)? {
    { isPresented.wrappedValue ? (nil, content()) : nil }
}

/// `item:`'s presentation: the item's content, named by its id (`ID-R`).
func presenting<Item: Identifiable, P>(_ item: Binding<Item?>, _ content: @escaping @MainActor (Item) -> P)
    -> @MainActor () -> (name: String?, content: P)? {
    { item.wrappedValue.map { ("\($0.id)", content($0)) } }
}

extension StyledElement {
    /// Presents `content` in a popover anchored to this element while
    /// `isPresented` is `true` — SwiftUI's
    /// `popover(isPresented:attachmentAnchor:arrowEdge:content:)` (rulings
    /// `MN-L`, `MN-X`, `OV-B`; probe arms P1, P7, A1–A7).
    ///
    /// **Attachment** (`OV-B`): `attachmentAnchor` names the rect the popover
    /// points at — `.rect(.bounds)`, the default, this element's bounds;
    /// `.rect(.rect(r))` a rect in this element's own space; `.point(p)` a
    /// zero-size rect at a unit point of its bounds (divergence 225: the rect
    /// source is a `Bounds<Pixels>`, not an `Anchor<CGRect>.Source`).
    ///
    /// **Placement** (`MN-M`): on `arrowEdge`'s side of the attachment rect, 8 pt
    /// away, centred along the other axis; `nil` is `.top`, SwiftUI's default
    /// on macOS (P7). It flips to the opposite edge when it does not fit
    /// inside the window and does there, and is then clamped inside the
    /// window with an 8-pt margin — divergence 111: SwiftUI's popover is its
    /// own window, extends past the presenting one and flips against the
    /// screen (P1, P5). **No arrow is drawn** (divergence 112): the chrome is a
    /// `.surface` rounded rectangle (radius 10) with a `.separator` border and
    /// the default shadow, its content padded by 12.
    ///
    /// **Dismissal** (`MN-N`, `MN-Y`): a press outside every open popover
    /// writes `isPresented` `false` from input and then reaches what it lands
    /// on (P4a); a press anywhere on this element itself — whatever the
    /// attachment anchor — dismisses and is consumed, so
    /// a toggling `Button` closes the popover; Escape dismisses the topmost
    /// popover before the keymap sees it. A press, wheel or drop on the
    /// popover never reaches what lies beneath it (`MN-Z`).
    ///
    /// The popover is a presentation on a higher layer, laid out against the
    /// window (`LR-CH`'s footing), published as a `.popover` node that
    /// isolates nothing (`MN-O`; P2, P2b). Its content's `@State` starts fresh
    /// at each presentation (`ID-C`). One identity level, for its caller only
    /// (`PopoverModifier`). It appears on the frame after this element was
    /// first laid out, and follows it within one frame when it moves.
    public func popover<P: ElementGroup>(isPresented: Binding<Bool>,
                                         attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                         arrowEdge: Edge? = nil,
                                         @ElementBuilder content: @escaping @MainActor () -> P)
        -> PopoverModifier<Self, P> {
        PopoverModifier(content: self, kind: .popover(attachmentAnchor, arrowEdge ?? .top),
                        presented: presenting(isPresented, content), dismiss: { isPresented.wrappedValue = false })
    }

    /// Presents a popover built from `item` while it is non-`nil` — SwiftUI's
    /// `popover(item:attachmentAnchor:arrowEdge:content:)` (`MN-L` item 1,
    /// `OV-B`; probe arms P6, T12). A different item's id starts its content
    /// fresh (`ID-R`); dismissal writes `nil`. Everything else is
    /// `popover(isPresented:attachmentAnchor:arrowEdge:content:)`'s.
    public func popover<Item: Identifiable, P: ElementGroup>(item: Binding<Item?>,
                                                             attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                                             arrowEdge: Edge? = nil,
                                                             @ElementBuilder content: @escaping @MainActor (Item) -> P)
        -> PopoverModifier<Self, P> {
        PopoverModifier(content: self, kind: .popover(attachmentAnchor, arrowEdge ?? .top),
                        presented: presenting(item, content), dismiss: { item.wrappedValue = nil })
    }
}

extension ProposalElementGroup {
    /// `StyledElement.popover(isPresented:attachmentAnchor:arrowEdge:content:)` on the proposal
    /// path: the same wrapper, one identity level (`MN-L` item 2).
    public func popover<P: ElementGroup>(isPresented: Binding<Bool>,
                                         attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                         arrowEdge: Edge? = nil,
                                         @ElementBuilder content: @escaping @MainActor () -> P)
        -> PopoverModifier<Self, P> {
        PopoverModifier(content: self, kind: .popover(attachmentAnchor, arrowEdge ?? .top),
                        presented: presenting(isPresented, content), dismiss: { isPresented.wrappedValue = false })
    }

    /// `StyledElement.popover(item:attachmentAnchor:arrowEdge:content:)` on the proposal path.
    public func popover<Item: Identifiable, P: ElementGroup>(item: Binding<Item?>,
                                                             attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                                             arrowEdge: Edge? = nil,
                                                             @ElementBuilder content: @escaping @MainActor (Item) -> P)
        -> PopoverModifier<Self, P> {
        PopoverModifier(content: self, kind: .popover(attachmentAnchor, arrowEdge ?? .top),
                        presented: presenting(item, content), dismiss: { item.wrappedValue = nil })
    }
}

extension PopoverModifier {
    /// A second `.popover` on a popover's result, so `view.popover(..).popover(..)` chains on the legacy vocabulary
    /// as SwiftUI's does (`MN-AX`, record 485): one more `PopoverModifier` level around this one, its identity level
    /// for its caller only. The wrapped popover's anchor, `@State` and node are the same open or closed, so adding
    /// or removing a popover below does not move the content's id. Where this type is also a
    /// ``ProposalElementGroup`` the concrete overload is the one chosen; the wrapper it builds is the same.
    public func popover<P: ElementGroup>(isPresented: Binding<Bool>,
                                         attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                         arrowEdge: Edge? = nil,
                                         @ElementBuilder content: @escaping @MainActor () -> P)
        -> PopoverModifier<Self, P> {
        PopoverModifier<Self, P>(content: self, kind: .popover(attachmentAnchor, arrowEdge ?? .top),
                                 presented: presenting(isPresented, content), dismiss: { isPresented.wrappedValue = false })
    }

    /// `popover(isPresented:attachmentAnchor:arrowEdge:content:)` with an item, on a popover's result (`MN-AX`).
    public func popover<Item: Identifiable, P: ElementGroup>(item: Binding<Item?>,
                                                             attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                                             arrowEdge: Edge? = nil,
                                                             @ElementBuilder content: @escaping @MainActor (Item) -> P)
        -> PopoverModifier<Self, P> {
        PopoverModifier<Self, P>(content: self, kind: .popover(attachmentAnchor, arrowEdge ?? .top),
                                 presented: presenting(item, content), dismiss: { item.wrappedValue = nil })
    }
}

// MARK: - Window's popover stage (spec §3.8)

extension Window {
    /// SwiftUI presents one popover per anchor, the outermost of a chain (`MN-AX`, probe
    /// `swiftui-popover-chain.swift` `S1`..`S4`, `B1`..`B3`), so the others are written closed from here, under their
    /// declarer's dispatch. For a popover that appeared in this frame (`new`) and another on the same anchor (a
    /// wrapper chained directly around the other: one owner's id an ancestor of the other's, the same recorded
    /// anchor rect, both plain anchored popovers, `consumesAnchorPress`; a text-anchored popover, `CV-BC`, and the
    /// overlays keep presenting together): an inner one open or opening beside a `new` outer one is dismissed
    /// (`S1`, `S3`, and `B1`..`B3` where SwiftUI keeps the inner binding `true` and shows only the outer: divergence
    /// 259), and a `new` inner one beside an outer one already open is dismissed along with it (`S2`, `S4`).
    /// Runs only while two or more popovers are open; an app with one or none pays nothing.
    func supersedeChainedPopovers(before: [OpenPopover]) {
        let opened = lastOpenPopovers.filter { new in new.consumesAnchorPress && !before.contains { $0.id == new.id } }
        guard !opened.isEmpty else { return }
        var dismissed: [OpenPopover] = []
        func dismiss(_ popover: OpenPopover) {
            if !dismissed.contains(where: { $0.id == popover.id }) { dismissed.append(popover) }
        }
        for new in opened {
            for other in lastOpenPopovers where other.id != new.id && other.consumesAnchorPress && other.anchor == new.anchor {
                if Self.descends(other.id, from: new.id) {
                    dismiss(other)
                } else if Self.descends(new.id, from: other.id), before.contains(where: { $0.id == other.id }) {
                    dismiss(other)
                    dismiss(new)
                }
            }
        }
        for popover in dismissed { StateDispatch.dispatching(to: popover.id) { popover.dismiss() } }
    }

    private static func descends(_ id: GlobalElementID, from ancestor: GlobalElementID) -> Bool {
        var cursor: GlobalElementID? = id.parent
        while let current = cursor { if current == ancestor { return true }; cursor = current.parent }
        return false
    }

    /// The popovers' stage (rulings `MN-N`, `MN-Y`), between the open menu's
    /// and the context menu's:
    ///
    /// - a press (any button) walks the open popovers topmost first and,
    ///   while the point is outside the current one, dismisses it — the
    ///   binding written from input under its declarer's dispatch (`ID-F`) —
    ///   then **passes on** to the rest of dispatch (P4a, `MN-Y` item 1),
    ///   unless it landed on a dismissed popover's own anchor: that press is
    ///   consumed with its release, so a toggling anchor closes (`MN-Y` item 2)
    ///   — never an overlay's declarer, which hears the press (`OV-A` item 3);
    ///   overlays share this stack and these rules otherwise;
    /// - Escape with no modifiers dismisses the topmost popover, before the
    ///   keymap (`MN-N` item 2).
    func dispatchPopovers(_ event: InputEvent) -> Bool {
        switch event {
        case .mouseUp where popoverClaimsRelease == false, .rightMouseUp where popoverClaimsRelease == true:
            popoverClaimsRelease = nil
            return true
        case .mouseDown(let mouse), .rightMouseDown(let mouse):
            var onAnchor = false
            while let top = lastOpenPopovers.last, !top.isModal, !top.holds(mouse.position) {
                lastOpenPopovers.removeLast()
                StateDispatch.dispatching(to: top.id) { top.dismiss() }
                if top.consumesAnchorPress && top.anchor.contains(mouse.position) { onAnchor = true }
            }
            // A sheet takes every press outside it and is never dismissed by one (`SV-AU`; probe `S2`).
            if let top = lastOpenPopovers.last, top.isModal, !top.bounds.contains(mouse.position) {
                releasePressForMenu()
                if case .rightMouseDown = event { popoverClaimsRelease = true } else { popoverClaimsRelease = false }
                return true
            }
            guard onAnchor else { return false }
            releasePressForMenu()   // never drawn pressed, never a click on release
            if case .rightMouseDown = event { popoverClaimsRelease = true } else { popoverClaimsRelease = false }
            return true
        // An other button's press outside dismisses too (spec §1.4 item 3,
        // `MN-Y` item 1) and always passes on: it clicks nothing, so an
        // anchor has no release to consume.
        case .otherMouseDown(let mouse):
            while let top = lastOpenPopovers.last, !top.isModal, !top.holds(mouse.position) {
                lastOpenPopovers.removeLast()
                StateDispatch.dispatching(to: top.id) { top.dismiss() }
            }
            if let top = lastOpenPopovers.last, top.isModal, !top.bounds.contains(mouse.position) { return true }
            return false
        case .keyDown(let key) where key.charactersIgnoringModifiers == "\u{1b}" && key.modifiers.isEmpty:
            guard let top = lastOpenPopovers.last else { return false }
            // A sheet's own `.cancelAction` button takes Escape (probe `S3`: it ran and the sheet closed through it); the
            // sheet closes by itself only when it has none (`SV-AX`).
            if top.isModal, lastFocusRegistry.shortcut(matching: key) != nil { return false }
            lastOpenPopovers.removeLast()
            StateDispatch.dispatching(to: top.id) { top.dismiss() }
            return true
        default:
            return false
        }
    }
}
