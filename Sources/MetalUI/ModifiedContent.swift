import MetalUICore
import MetalUILayout

// ONE flat wrapper type for both modifier vocabularies (plan task 7, stage 11,
// ruling `LR-FV` in `docs/superpowers/2026-09-17-engine-replacement-decisions.md`;
// spec `docs/superpowers/specs/2026-09-25-engine-stage-11-design.md` §3).
//
// **What it unifies.** Until stage 11 there were two wrappers: the legacy
// path's `ModifiedElement<Content>` — `.padding(_:)` and every legacy `.frame`,
// flat since `MC-A`, a `StyledElement` — and the proposal path's
// `ModifiedContent<Content>`, one nested value per modifier, a
// `ProposalElement`. Both are now `ModifiedContent<Content, Modifier>`, the
// second parameter naming the chain's VOCABULARY (its layer type), not a
// single modifier: `ModifierLayer` for the legacy chain, `LayoutModifier` for
// the proposal chain. Both chains are flat whatever their length (plan task
// 3's "a representation that can nest without forcing callers to expose
// ever-growing types"), and `ModifiedElement<Content>` is a typealias.
//
// **Why the second parameter is a vocabulary** (`LR-FV`'s reasoning, the
// skeleton probe `docs/probes/stage-11-unified-modifier-skeleton/`): a
// one-parameter flat type would be `StyledElement` unconditionally and
// `ProposalElement` whenever its content is proposal content, and
// `.background(token)`, `.opacity`, `.border` and `.allowsHitTesting` are
// declared on both protocols with different results, so every proposal
// chain's decoration call would go ambiguous. With the vocabulary in the type,
// a legacy chain is never a `ProposalElementGroup` and a proposal chain never a
// `StyledElement`, so each spelling has one candidate.
//
// **What it keeps, exactly** — every existing id path, byte for byte (`LR-FV`
// item 3, spec §3.3):
//
// - a legacy chain runs `ModifiedElement`'s code (`MC-A`/`MC-C`), moved here:
//   each layer is what one `Box` around one child carried and contributes one
//   node, one identity level, one `$anim` slot, one hitbox registration and one
//   background fill, in the order nested `Box`es produce them;
// - a proposal layer's id is `.child(of: outer, at: 0, name: nil)`, which is
//   what entering a nested one-parameter `ModifiedContent` as a group member at
//   cursor 0 produced (`GlobalElementID.enteringGroupMember` with a `nil`
//   `elementID`);
// - proposal layers a legacy wrapper absorbed (`prefix`) sit innermost, where
//   `ModifiedElement<ModifiedContent<X>>` put its nested proposal chain.
//
// **The per-layer mirrors (`MC-B`, `LR-AA`)**: anything `Element`'s group
// defaults (`requestGroupLayout`/`prepaintGroup`/`paintGroup`) do per ELEMENT
// is done here per inner LAYER — the element bounds log, `display: none`
// accessibility suppression (`AB-O`), the hidden-node pointer-disable scope and
// paint skip (`LR-DH`). A nested proposal `ModifiedContent` got them from those
// defaults at every level; a flat proposal chain gets them from this recursion.
// **Any hook added to those defaults must be mirrored per layer here.** The
// one default not mirrored is the `@State` re-bind: a layer holds no `@State`.

/// A modifier chain's vocabulary: the layer type one `ModifiedContent` holds.
///
/// **Not for conformers.** Exactly two types conform — `ModifierLayer` (the
/// legacy wrappers, `.padding(_:)` and `.frame(...)` on a `StyledElement`) and
/// `LayoutModifier` (the proposal modifiers on a `ProposalElementGroup`). The
/// protocol is public only because it constrains `ModifiedContent`'s public
/// generic parameter, which makes its requirements public too. An external
/// conformer compiles and is **inert**: nothing public builds a
/// `ModifiedContent` over it (the memberwise initializer is internal and the
/// public `init(content:modifier:)` is constrained to `LayoutModifier`),
/// pinned by the plain-import guard
/// `anExternalModifierLayerKindCannotBuildAModifiedContent`. No access-control
/// spelling closes the conformance itself (spec §3.7).
@MainActor
public protocol ModifierLayerKind {
    /// The layer's own name among its siblings (`.id(_:)` on a legacy layer);
    /// always `nil` for a proposal layer, which has no `.id(_:)`.
    var _elementID: ElementID? { get set }

    /// Registers this layer's node(s) around `children` under `id` and returns
    /// the layer's one node. Mutating, because a legacy layer stores the
    /// animated style and decoration its later phases read.
    mutating func _requestLayout(_ id: GlobalElementID, children: [LayoutNodeID],
                                 pass: inout LayoutPass) -> LayoutNodeID

    /// Registers whatever this layer registers at `bounds` and runs `inside` —
    /// everything inside the layer — within whatever scope it opens.
    func _prepaint<R>(_ id: GlobalElementID, bounds: Bounds<Pixels>, pass: PrepaintPass,
                      inside: () -> R) -> R

    /// Paints this layer at `bounds` around `inside`, everything inside it.
    func _paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, pass: PaintPass,
                inside: () -> Void)

    /// A legacy wrapper appended to a chain of this vocabulary: the proposal
    /// prefix and the legacy layers the new chain holds inside its new
    /// outermost layer (ruling `LR-FV` item 4). A legacy chain keeps its
    /// prefix and appends; a proposal chain moves every layer into the prefix.
    static func _legacyStack(_ outermost: Self, _ inner: [Self], _ prefix: [LayoutModifier])
        -> (prefix: [LayoutModifier], layers: [ModifierLayer])

    /// `chain` with an `onKeyPress` handler added to a layer it already holds (ruling `KF-AE`): a legacy chain's
    /// outermost layer, a proposal chain's outermost `keyboard` layer or a new one. Framework entry point.
    static func _addingKeyPress<C: ElementGroup>(_ registration: KeyPressRegistration,
                                                 to chain: ModifiedContent<C, Self>) -> ModifiedContent<C, Self>
}

/// One flat modifier chain over `Content`, in one vocabulary: `ModifierLayer`
/// (legacy wrappers) or `LayoutModifier` (proposal modifiers). SwiftUI's name
/// and generic arity; the second parameter is the chain's layer TYPE, so a
/// chain is one `ModifiedContent<Base, Vocabulary>` however long it grows
/// (ruling `LR-FV`).
///
/// **Layers.** `outermost` is the layer a legacy chain's `StyledElement`
/// accessors read and write (so a `Self`-returning modifier written after a
/// wrapper configures that wrapper) and a proposal chain's `modifier`; `inner`
/// holds every other layer of the vocabulary, innermost first; `prefix` holds
/// proposal layers a legacy wrapper absorbed, innermost of all (always empty on
/// a proposal chain, and on a legacy chain unless generic code wrapped a
/// proposal chain in a legacy `.frame`). Together they are one list, *prefix,
/// inner, outermost*, which every phase walks from the outside in.
///
/// **Identity (rulings MC-C, `LR-FV` item 3)** — exactly the path nested
/// `Box`es, or nested one-parameter `ModifiedContent`s, produced: the
/// outermost layer takes the id its parent's cursor gives the whole element
/// (named by the outermost layer's `elementID`); each layer inside is
/// `.child(of: id(next outer), at: 0, name: layer._elementID)`; the content
/// numbers from 0 under the innermost layer. So `.id(_:)` names the layer it
/// follows, a layer's VALUES are not part of its identity, and a change in the
/// layer COUNT moves the content one level and resets its state
/// (`addingALayerAtRunTimeResetsTheWrappedElementsState`,
/// `changingALayersValueKeepsTheWrappedElementsState`). A layer added at run
/// time is adopted by the new outermost layer, which keeps the old outermost
/// id and its `$anim` baseline
/// (`aLayerAddedAtRunTimeIsAdoptedByTheNewOutermostLayer`).
///
/// **Storage (ruling MC-K).** The outermost layer inline and the rest in
/// arrays; an empty array owns no buffer, so a one-layer chain pays no array.
///
/// **A hole (rulings MC-A, `LR-FV`).** `ElementGroup._wrap(_:)` and
/// `ProposalElementGroup._wrapLayout(_:)` are requirements, so a conformer can
/// declare `LayerBase`/`ProposalBase` and forward them to another value; its
/// modifiers then silently drop the receiver. No access-control spelling
/// closes it.
public struct ModifiedContent<Content: ElementGroup, Modifier: ModifierLayerKind>: Element {
    /// The content type a legacy wrapper wraps, so a further wrapper flattens
    /// into this chain rather than nesting it (`MC-A`).
    public typealias LayerBase = Content

    /// `onKeyPress` joins the chain's own outermost layer, whichever vocabulary it is (ruling `KF-AE`).
    public typealias KeyPressed = ModifiedContent<Content, Modifier>

    /// A handler on the chain: its own layer's, no further element (ruling `KF-AE`).
    public func _addingKeyPress(_ registration: KeyPressRegistration) -> ModifiedContent<Content, Modifier> {
        Modifier._addingKeyPress(registration, to: self)
    }

    /// The chain's base content — never another `ModifiedContent` of the same
    /// chain (spec §3.4: until stage 11 a proposal chain's `content` was the
    /// next-inner `ModifiedContent`).
    public var content: Content
    /// The layer the element's accessors read and write.
    var outermost: Modifier
    /// Every other layer of this vocabulary, innermost first. Empty for a
    /// one-layer chain, and an empty array owns no buffer (ruling MC-K).
    var inner: [Modifier]
    /// Proposal layers a legacy wrapper absorbed, innermost of all (`LR-FV`
    /// item 4). Empty on every chain but a legacy wrapper written, in generic
    /// code, over a proposal chain.
    var prefix: [LayoutModifier]

    init(content: Content, outermost: Modifier, inner: [Modifier] = [],
         prefix: [LayoutModifier] = []) {
        self.content = content
        self.outermost = outermost
        self.inner = inner
        self.prefix = prefix
    }

    /// How many layers the chain holds, the absorbed prefix included.
    var layerCount: Int { prefix.count + inner.count + 1 }

    /// The outermost layer's name: a legacy chain's `.id(_:)`, and always `nil`
    /// on a proposal chain. A legacy chain's settable `elementID` is
    /// `StyledElement`'s, in the extension below.
    public var elementID: ElementID? { outermost._elementID }

    /// Adds `layer` outside every existing one. On a legacy chain the old
    /// outermost layer moves in, keeping its values and its name — the `_wrap`
    /// witness that makes a chain APPEND rather than nest, through the
    /// requirement, so a `.padding` in generic code over a chain appends too
    /// (`aGenericWrapOverAChainIsIdenticalToTheFlatChainUnderTheProposalAuthority`).
    /// On a proposal chain every layer moves into the new chain's `prefix`,
    /// innermost, where `ModifiedElement<ModifiedContent<X>>` put it
    /// (`aLegacyWrapperAfterAProposalChainAbsorbsItAsItsInnermostLayers`).
    public func _wrap(_ layer: ModifierLayer) -> ModifiedContent<Content, ModifierLayer> {
        let (prefix, layers) = Modifier._legacyStack(outermost, inner, prefix)
        return ModifiedContent<Content, ModifierLayer>(content: content, outermost: layer,
                                                       inner: layers, prefix: prefix)
    }

    /// `_wrap(_:)` for a modifier written after a `LifecycleScope` over this chain (ruling `KF-AF`): this chain's
    /// layers and `layer` over its base wrapped in the scope, one chain.
    public func _wrapInScope(_ layer: ModifierLayer, scope: LifecycleScopeRegistration)
        -> ModifiedContent<LifecycleScope<Content>, ModifierLayer> {
        let (prefix, layers) = Modifier._legacyStack(outermost, inner, prefix)
        return ModifiedContent<LifecycleScope<Content>, ModifierLayer>(
            content: LifecycleScope(content: content, write: scope.write), outermost: layer,
            inner: layers, prefix: prefix)
    }

    /// This chain over `transform` of its base, the layers unchanged.
    func _rebased<New: ElementGroup>(_ transform: (Content) -> New) -> ModifiedContent<New, Modifier> {
        ModifiedContent<New, Modifier>(content: transform(content), outermost: outermost, inner: inner, prefix: prefix)
    }

    /// One inner layer's identity and node, carried from layout to the later
    /// phases.
    struct LayerPlacement {
        var id: GlobalElementID
        var node: LayoutNodeID
    }

    public struct Layout {
        /// The outermost layer's node.
        var node: LayoutNodeID
        /// Every inner layer's id and node — the prefix's, then `inner`'s —
        /// innermost first; empty for one layer.
        var inner: [LayerPlacement]
        var content: Content.GroupLayout
    }

    /// The id the content numbers under: the outermost layer's `id`, then one
    /// `.child(at: 0)` level per inner layer, named by that layer. Layout-only
    /// (both entries), so it notes each named inner layer at its position
    /// (`ID-R`: an `.id` written inside a wrapper that changes departs its old
    /// name).
    private func innermostID(_ id: GlobalElementID, table: StateTable) -> GlobalElementID {
        var innermostID = id
        for k in inner.indices.reversed() {
            innermostID = GlobalElementID.child(of: innermostID, at: 0, name: inner[k]._elementID)
            table.noteNamed(innermostID, at: 0)
        }
        for _ in prefix.indices {
            innermostID = GlobalElementID.child(of: innermostID, at: 0, name: nil)
        }
        return innermostID
    }

    /// The untyped entry — `Frame`'s root and a legacy parent: the content is
    /// registered through `requestGroupLayout`, then `wrapLayers`.
    public mutating func requestLayout(_ id: GlobalElementID,
                                       pass: inout LayoutPass) -> (LayoutNodeID, Layout) {
        let innermostID = innermostID(id, table: pass.frame.stateTable)
        // The content's own index space starts at 0 under the innermost layer,
        // as it does under a `Box`.
        var cursor = 0
        let laidOut = content.requestGroupLayout(under: innermostID, at: &cursor, pass: &pass)
        return finishLayout(id, innermostID: innermostID, laidOut, pass: &pass)
    }

    /// `requestLayout`'s tail, out of its frame (`HP-O`): that frame is live under the whole subtree's layout.
    @inline(never)
    private mutating func finishLayout(_ id: GlobalElementID, innermostID: GlobalElementID,
                                       _ laidOut: ([LayoutNodeID], Content.GroupLayout),
                                       pass: inout LayoutPass) -> (LayoutNodeID, Layout) {
        let (contentNodes, contentLayout) = laidOut
        let (node, placements) = wrapLayers(contentNodes, id: id, innermostID: innermostID, pass: &pass)
        return (node, Layout(node: node, inner: placements, content: contentLayout))
    }

    /// The order nested `Box`es produce, node minting included: the content
    /// laid out under the innermost layer (by the caller), then each layer —
    /// innermost first — registered around the node inside it, through its
    /// vocabulary (`_requestLayout`: a legacy layer is lowered from its
    /// `animated(_:_:for:pass:)` style under its own id, a proposal layer
    /// registers its native wrapper). Shared by the untyped and the typed entry,
    /// so only the content-entry line is written twice (spec §3.2).
    mutating func wrapLayers(_ contentNodes: [LayoutNodeID], id: GlobalElementID,
                             innermostID: GlobalElementID,
                             pass: inout LayoutPass) -> (LayoutNodeID, [LayerPlacement]) {
        var children = contentNodes
        var placements: [LayerPlacement] = []
        let depth = prefix.count + inner.count
        guard depth > 0 else {
            return (outermost._requestLayout(id, children: children, pass: &pass), placements)
        }
        placements.reserveCapacity(depth)
        var layerID = innermostID
        for k in prefix.indices {
            // Layer d+1's id is layer d's parent, by `innermostID`'s construction.
            if k > 0, let parent = layerID.parent { layerID = parent }
            let node = prefix[k]._requestLayout(layerID, children: children, pass: &pass)
            placements.append(LayerPlacement(id: layerID, node: node))
            children = [node]
        }
        for k in inner.indices {
            if k > 0 || !prefix.isEmpty, let parent = layerID.parent { layerID = parent }
            let node = inner[k]._requestLayout(layerID, children: children, pass: &pass)
            placements.append(LayerPlacement(id: layerID, node: node))
            children = [node]
        }
        return (outermost._requestLayout(id, children: children, pass: &pass), placements)
    }

    /// Outermost layer first, then each layer inside it, then the content once:
    /// a nested handler registers later and so ranks above its container, as
    /// in `Box.prepaint`.
    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                  layout: inout Layout,
                                  pass: inout PrepaintPass) -> Content.GroupPrepaint {
        prepaintLayer(prefix.count + inner.count, id: id, bounds: bounds, layout: &layout, pass: &pass)
    }

    /// Registers layer `depth` (`prefix.count + inner.count` is the outermost,
    /// 0 the innermost) and then prepaints everything inside it, by recursion.
    ///
    /// **One call covers a layer's registration AND everything inside it**, so
    /// a hook that `Element.prepaintGroup` wraps around a whole element's
    /// prepaint is wrapped around this call per layer (the merge notes'
    /// AB-O mirroring). Written as a loop, the layers' registrations would run
    /// before any of their contents and no such scope would exist.
    private mutating func prepaintLayer(_ depth: Int, id: GlobalElementID, bounds: Bounds<Pixels>,
                                        layout: inout Layout,
                                        pass: inout PrepaintPass) -> Content.GroupPrepaint {
        // The outermost layer's `display: none` is `Element.prepaintGroup`'s
        // check; each inner layer mirrors it here, around its registration and
        // everything inside it (ruling AB-O, mirrored per layer at integration
        // as ruling MC-B requires). Deleting the wrap reddens
        // `aHiddenInnerModifierLayerSuppressesEverythingInsideIt`.
        guard depth < prefix.count + inner.count else {
            return prepaintLayerBody(depth, id: id, bounds: bounds, layout: &layout, pass: &pass)
        }
        // Stage 6b (ruling `LR-DH` item 4): the pointer-disable scope for an inner
        // layer a lowered `hidden()` put in `Frame.hiddenNodes`, mirrored here as the
        // suppression is.
        let node = layout.inner[depth].node
        return pass.frame.suppressingAccessibilityIfHidden(node) {
            pass.frame.disablingHitTestingIfHidden(node) {
                prepaintLayerBody(depth, id: id, bounds: bounds, layout: &layout, pass: &pass)
            }
        }
    }

    private mutating func prepaintLayerBody(_ depth: Int, id: GlobalElementID, bounds: Bounds<Pixels>,
                                            layout: inout Layout,
                                            pass: inout PrepaintPass) -> Content.GroupPrepaint {
        // Everything inside layer `depth`.
        func inside() -> Content.GroupPrepaint {
            guard depth > 0 else {
                return content.prepaintGroup(layout: &layout.content, pass: &pass)
            }
            let next = layout.inner[depth - 1]
            // The element bounds log, per inner layer — `Element.prepaintGroup`'s
            // recording mirrored here, as ruling MC-B requires of any hook in the
            // group defaults (plan task 7, ruling LR-D).
            pass.frame.recordElementBounds(next.id, pass.bounds(of: next.node))
            return prepaintLayer(depth - 1, id: next.id, bounds: pass.bounds(of: next.node),
                                 layout: &layout, pass: &pass)
        }
        // The layer's own work, by its vocabulary: a legacy layer through
        // `registerAndScope`, exactly as `Box.prepaint` is (so a layer that
        // declares `.clipped()` bounds the hitboxes inside it as well as the
        // pixels); a proposal layer opens its hit-testing or clip scope, or
        // none, and registers nothing.
        if depth < prefix.count {
            let layer = prefix[depth]
            return layer._prepaint(id, bounds: bounds, pass: pass, inside: inside)
        }
        let layer = depth == prefix.count + inner.count ? outermost : inner[depth - prefix.count]
        return layer._prepaint(id, bounds: bounds, pass: pass, inside: inside)
    }

    /// Outermost layer first, then each layer inside it, then the content once
    /// — **nested, not looped** (plan task 5's lane 2): an opacity and a clip
    /// are scopes that contain the layers inside them and the content, and
    /// `OM-V`'s border is emitted AFTER the layer's content, so a two-layer
    /// chain draws inner-then-outer borders as the recursion unwinds.
    ///
    /// **Background emission order** is outermost fill, then each inner fill
    /// from outermost in, then the content.
    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                               layout: inout Layout, prepaint: inout Content.GroupPrepaint,
                               pass: inout PaintPass) {
        paintLayer(prefix.count + inner.count, id: id, bounds: bounds, layout: &layout,
                   prepaint: &prepaint, pass: &pass)
    }

    /// Paints layer `depth` and everything inside it, by the recursion
    /// `prepaintLayer` mirrors.
    private mutating func paintLayer(_ depth: Int, id: GlobalElementID, bounds: Bounds<Pixels>,
                                     layout: inout Layout,
                                     prepaint: inout Content.GroupPrepaint,
                                     pass: inout PaintPass) {
        // Stage 6b (ruling `LR-DH` item 4): an inner layer a lowered `hidden()` put
        // in `Frame.hiddenNodes` paints nothing, and nothing inside it paints —
        // `Element.paintGroup`'s skip mirrored per layer (the outermost layer's node
        // is the element's, which `paintGroup` checks before calling `paint`).
        let depthCount = prefix.count + inner.count
        if depth < depthCount, pass.frame.hiddenNodes.contains(layout.inner[depth].node) { return }
        pass.frame.elementPaints += 1
        func inside() {
            guard depth > 0 else {
                // The innermost layer's id is the one the content is placed under (`XF-F`): a ghost anchored there
                // is the first thing drawn inside every layer's own paint.
                if pass.frame.hasGhostAnchors { pass.frame.paintAnchoredGhosts(at: id) }
                content.paintGroup(layout: &layout.content, prepaint: &prepaint, pass: &pass)
                return
            }
            let next = layout.inner[depth - 1]
            paintLayer(depth - 1, id: next.id, bounds: pass.bounds(of: next.node),
                       layout: &layout, prepaint: &prepaint, pass: &pass)
        }
        if let table = pass.frame.tree.safeAreaTable {   // `UK-H`: the layer a shape-style background grows for
            table.paintNode = depth < depthCount ? layout.inner[depth].node : layout.node
        }
        if depth < prefix.count {
            let layer = prefix[depth]
            layer._paint(id, bounds: bounds, pass: pass, inside: inside)
            return
        }
        let layer = depth == depthCount ? outermost : inner[depth - prefix.count]
        layer._paint(id, bounds: bounds, pass: pass, inside: inside)
    }
}

/// `ModifiedElement<Content>` — the legacy vocabulary's chain (ruling
/// `LR-FV` item 1). **Undeprecated**: every `ModifiedElement<X>` annotation,
/// `extension ModifiedElement` and `ElementGroup._wrap`'s signature still
/// compile. It stays undeprecated by ruling (`CX-C` item 3, plan task 15): it
/// names a spelling, has no behaviour of its own, and deprecating it would
/// warn at every annotation for a spelling choice. `String(describing:)` of
/// the type prints
/// `ModifiedContent<X, ModifierLayer>`.
public typealias ModifiedElement<Content: ElementGroup> = ModifiedContent<Content, ModifierLayer>

// MARK: - The legacy vocabulary

extension ModifiedContent where Modifier == ModifierLayer {
    init(content: Content, layer: ModifierLayer) {
        self.init(content: content, outermost: layer)
    }
}

extension ModifiedContent: StyledElement where Modifier == ModifierLayer {
    public var style: Style {
        get { outermost.style }
        set { outermost.style = newValue }
    }

    public var decoration: Decoration {
        get { outermost.decoration }
        set { outermost.decoration = newValue }
    }

    public var handlers: Handlers {
        get { outermost.handlers }
        set { outermost.handlers = newValue }
    }

    public var elementID: ElementID? {
        get { outermost.elementID }
        set { outermost.elementID = newValue }
    }
}

extension ModifierLayerKind {
    /// An external conformer cannot build a `ModifiedContent` (spec §3.7), so its `onKeyPress` has no chain to join:
    /// the default returns the chain unchanged (ruling `KF-AE`). Both of MetalUI's kinds implement it.
    public static func _addingKeyPress<C: ElementGroup>(_ registration: KeyPressRegistration,
                                                        to chain: ModifiedContent<C, Self>) -> ModifiedContent<C, Self> {
        chain
    }
}

extension ModifierLayer: ModifierLayerKind {
    /// The legacy chain's `StyledElement.onKeyPress`: the outermost layer's handlers.
    public static func _addingKeyPress<C: ElementGroup>(_ registration: KeyPressRegistration,
                                                        to chain: ModifiedContent<C, ModifierLayer>)
        -> ModifiedContent<C, ModifierLayer> {
        return chain.addingKeyPress(registration.handler)
    }

    /// The layer's own `.id(_:)` name, read when the chain mints its ids
    /// (`MC-C`).
    public var _elementID: ElementID? {
        get { elementID }
        set { elementID = newValue }
    }

    /// `ModifiedElement.requestLayout`'s per-layer body, moved: `lowered` before
    /// `animated`, so the `$anim` baseline holds the style the layer registers
    /// with (ruling CN-N); then the layer lowers onto kernel nodes from its
    /// animated style, checked against `declared` (plan task 7, rulings LR-C,
    /// `LR-H`).
    public mutating func _requestLayout(_ id: GlobalElementID, children: [LayoutNodeID],
                                        pass: inout LayoutPass) -> LayoutNodeID {
        style = lowered(style, childCount: children.count)
        let declared = style
        (style, decoration) = animated(style, decoration, for: id, pass: &pass)
        return pass.lowerLegacyLayer(self, declared: declared, children: children)
    }

    /// Through `registerAndScope`, exactly as `Box.prepaint` is: the hitbox,
    /// focus, accessibility record and the disabled gate, and the clip scope.
    public func _prepaint<R>(_ id: GlobalElementID, bounds: Bounds<Pixels>, pass: PrepaintPass,
                             inside: () -> R) -> R {
        pass.registerAndScope(handlers, decoration, at: bounds, for: id, content: inside)
    }

    /// Background before `inside`, border after it (`OM-V`), inside the opacity
    /// and clip scopes the decoration declares.
    public func _paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, pass: PaintPass,
                       inside: () -> Void) {
        // `UK-H`: `paintLayer` set the table's node for this very layer just before this call.
        pass.paintDecoration(decoration, in: bounds, for: id, growing: pass.frame.tree.safeAreaTable?.paintNode, content: inside)
    }

    /// Splits a legacy chain's layers for the phases: absorbed proposal layers
    /// first, then the legacy layers, outermost last (`LR-FV`).
    public static func _legacyStack(_ outermost: ModifierLayer, _ inner: [ModifierLayer],
                                    _ prefix: [LayoutModifier])
        -> (prefix: [LayoutModifier], layers: [ModifierLayer]) {
        var layers = inner
        layers.append(outermost)
        return (prefix, layers)
    }
}

// MARK: - The proposal vocabulary

extension ModifiedContent where Modifier == LayoutModifier {
    /// The outermost proposal modifier.
    public var modifier: LayoutModifier {
        get { outermost }
        set { outermost = newValue }
    }
}

extension ModifiedContent where Content: ProposalElementGroup, Modifier == LayoutModifier {
    /// One proposal modifier over `content`. Over an existing chain this
    /// NESTS — `ModifiedContent<ModifiedContent<X, LayoutModifier>,
    /// LayoutModifier>` — with the same ids as the flat chain (spec §3.3); the
    /// modifier methods append instead, through `_wrapLayout`.
    public init(content: Content, modifier: LayoutModifier) {
        self.init(content: content, outermost: modifier)
    }
}

extension ModifiedContent: ProposalElementGroup, ProposalElement
    where Content: ProposalElementGroup, Modifier == LayoutModifier {
    /// A proposal modifier written after this chain appends a layer to it
    /// rather than nesting it (ruling `LR-FV` item 4, `MC-A`'s `LayerBase`
    /// mirrored).
    public typealias ProposalBase = Content

    /// Appends a proposal layer to this chain as its new outermost, rather than
    /// nesting (`LR-FV` item 4).
    public func _wrapLayout(_ modifier: LayoutModifier) -> ModifiedContent<Content, LayoutModifier> {
        var copy = self
        copy.inner.append(copy.outermost)
        copy.outermost = modifier
        return copy
    }

    /// `_wrapLayout(_:)` for a modifier written after a `LifecycleScope` over this chain (`KF-AF`).
    public func _wrapLayoutInScope(_ modifier: LayoutModifier, scope: LifecycleScopeRegistration)
        -> ModifiedContent<LifecycleScope<Content>, LayoutModifier> {
        var copy = ModifiedContent<LifecycleScope<Content>, LayoutModifier>(
            content: LifecycleScope(content: content, write: scope.write), outermost: outermost,
            inner: inner, prefix: prefix)
        copy.inner.append(copy.outermost)
        copy.outermost = modifier
        return copy
    }

    /// The typed entry — a proposal parent: the content is registered through
    /// `requestProposalGroupLayout`, then the shared `wrapLayers`.
    public mutating func requestProposalLayout(_ id: GlobalElementID,
                                               pass: inout LayoutPass) -> (ProposalNodeID, Layout) {
        let innermostID = innermostID(id, table: pass.frame.stateTable)
        var cursor = 0
        let (children, contentLayout) = content.requestProposalGroupLayout(under: innermostID,
                                                                           at: &cursor, pass: &pass)
        let (node, placements) = wrapLayers(children.map(\.layoutNodeID), id: id,
                                            innermostID: innermostID, pass: &pass)
        return (ProposalNodeID(node), Layout(node: node, inner: placements, content: contentLayout))
    }
}

extension LayoutModifier: ModifierLayerKind {
    /// The proposal chain's fold (`KF-AD`): the handler joins the outermost `keyboard` layer, or adds one.
    public static func _addingKeyPress<C: ElementGroup>(_ registration: KeyPressRegistration,
                                                        to chain: ModifiedContent<C, LayoutModifier>)
        -> ModifiedContent<C, LayoutModifier> {
        var copy = chain
        if case var .keyboard(layer) = copy.outermost, layer.presses != nil {
            layer.add(registration.handler)
            copy.outermost = .keyboard(layer)
        } else {
            copy.inner.append(copy.outermost)
            copy.outermost = .keyboard(KeyboardLayer(presses: [registration.handler]))
        }
        return copy
    }

    /// A proposal layer has no `.id(_:)`: always `nil`, and a write is dropped.
    public var _elementID: ElementID? {
        get { nil }
        set { _ = newValue } // dropped on purpose: a proposal layer has no `.id(_:)`
    }

    /// The native wrapper this modifier registers around its one child — or
    /// the child itself, for a paint-only modifier. No `$anim` and no record:
    /// since plan task 13 (`AN-AB`) the layer first rewrites its numeric case
    /// to its animated value (`animate(for:pass:)`, tracks in the window's
    /// `AnimationStore`), so the native wrapper, the prepaint clip and paint
    /// all read one interpolated value.
    public mutating func _requestLayout(_ id: GlobalElementID, children: [LayoutNodeID],
                                        pass: inout LayoutPass) -> LayoutNodeID {
        animate(for: id, pass: &pass)
        return nativeWrapperNode(for: children.map(ProposalNodeID.init), pass: &pass).layoutNodeID
    }

    /// The hit-testing or clip scope, or none. **No** `registerHandlers`: a
    /// proposal layer registers no hitbox, focus or accessibility record.
    public func _prepaint<R>(_ id: GlobalElementID, bounds: Bounds<Pixels>, pass: PrepaintPass,
                             inside: () -> R) -> R {
        switch self {
        case let .allowsHitTesting(enabled):
            var result: R?
            pass.allowsHitTesting(enabled) { result = inside() }
            return scopeResult(result)
        case let .clip(cornerRadius):
            var result: R?
            pass.clipped(to: bounds, offsetBy: Point(x: Pixels(0), y: Pixels(0)),
                         cornerRadii: Corners(all: cornerRadius)) {
                result = inside()
            }
            return scopeResult(result)
        case let .clipShape(shape, style):
            let region = shape.geometry(in: bounds).clip(style: style)
            var result: R?
            pass.clipped(to: region.bounds, offsetBy: Point(x: Pixels(0), y: Pixels(0)),
                         cornerRadii: region.radii) {
                result = inside()
            }
            return scopeResult(result)
        case .rotationEffect, .scaleEffect, .offset, .rotation3DEffect, .projectionEffect:
            // Hitboxes and accessibility records inside follow the effect (`GX-I`).
            guard let effect = renderEffect else { preconditionFailure("a render-effect layer has an effect") }
            return pass.withRenderEffect(effect, bounds: bounds, inside)
        case let .glassEffect(glass, shape):
            // Inside a `GlassEffectContainer` the glass registers (shape, glass, rect, union tag) and the container
            // emits the merged blobs at its paint (`LG-I`); outside one this registers nothing.
            pass.frame.registerGlassMember(glass, shape: shape, bounds: bounds)
            return inside()
        case let .keyboard(layer):
            // `KeyboardModifier.prepaint`'s registration, at this layer's bounds (`KF-AD`).
            guard let handlers = layer.handlers else { return inside() }
            return pass.frame.sharingRegistrationsWithEffects(at: bounds, register: {
                pass.registerHandlers(handlers, at: bounds, id: id, accessibleText: nil,
                                      synthesizesAccessibility: false)
            }, content: inside)
        default:
            return inside()
        }
    }

    /// An opacity scope around `inside`; a fill before it; a clip around it; a
    /// border after it.
    public func _paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, pass: PaintPass,
                       inside: () -> Void) {
        switch self {
        case let .opacity(value):
            pass.opacity(value, inside)
        case let .background(token):
            // Plan task 13 (`AN-AB`): the token fades on a store track, theme
            // re-resolved per frame (`animatedColor`'s recipe).
            let color = storedAnimatedColor(token, at: layerAnimationKey(id, "background"), pass: pass)
            pass.fill(pass.frame.backgroundBounds(bounds), color: color, cornerRadii: Corners(all: Pixels(0)))   // `UK-H`: under the bars
            inside()
        case let .backgroundMaterial(material):
            // One backdrop record (`BB-A`); a change of material snaps.
            pass.fillMaterial(pass.frame.backgroundBounds(bounds), material: material)
            inside()
        case let .glassEffect(glass, shape):
            // One glass record behind the content (`LG-I`), or nothing where the enclosing container emits it.
            pass.paintGlassLayer(glass, shape: shape, bounds: bounds)
            inside()
        case let .clip(cornerRadius):
            pass.clipped(to: bounds, offsetBy: Point(x: Pixels(0), y: Pixels(0)),
                         cornerRadii: Corners(all: cornerRadius), inside)
        case let .clipShape(shape, style):
            pass.clipped(to: shape.geometry(in: bounds).clip(style: style), inside)
        case let .border(token, width, cornerRadius):
            inside()
            let color = storedAnimatedColor(token, at: layerAnimationKey(id, "border.colour"), pass: pass)
            pass.fill(bounds, color: .transparent, cornerRadii: Corners(all: cornerRadius),
                      borderColor: color, borderWidths: Edges(all: width))
        case .rotationEffect, .scaleEffect, .offset, .rotation3DEffect, .projectionEffect:
            guard let effect = renderEffect else { preconditionFailure("a render-effect layer has an effect") }
            pass.withRenderEffect(effect, bounds: bounds, inside)
        case let .shadow(token, radius, x, y):
            // The colour fades on a store track (`GX-J`, `AN-AB`'s colour
            // precedent); radius and offset were animated in layout.
            let color = storedAnimatedColor(token, at: layerAnimationKey(id, "shadow.colour"), pass: pass)
            pass.withShadow(color: color, radius: radius, x: x, y: y, inside)
        case let .blur(radius):
            // The radius was animated in layout (`LK-K` item 6).
            pass.withBlur(radius: radius, inside)
        case .compositingGroup:
            // Collects leaves only under an enclosing shadow or blur (`PF-E`).
            pass.withCompositingGroup(inside)
        default:
            inside()
        }
    }

    /// Splits a proposal chain's layers for the phases; a proposal chain has no
    /// absorbed prefix (`LR-FV`).
    public static func _legacyStack(_ outermost: LayoutModifier, _ inner: [LayoutModifier],
                                    _ prefix: [LayoutModifier])
        -> (prefix: [LayoutModifier], layers: [ModifierLayer]) {
        var absorbed = prefix
        absorbed.append(contentsOf: inner)
        absorbed.append(outermost)
        return (absorbed, [])
    }

    @MainActor
    private func nativeWrapperNode(for children: [ProposalNodeID], pass: inout LayoutPass) -> ProposalNodeID {
        precondition(children.count == 1,
                     "a native outer modifier must wrap exactly one native layout node")
        let child = children[0]
        switch self {
        case let .frame(width, height, alignment):
            return pass.requestNativeFrame(
                child: child,
                width: width.map { Double($0.value) }, height: height.map { Double($0.value) },
                alignment: alignment
            )
        case let .flexibleFrame(minWidth, idealWidth, maxWidth, minHeight, idealHeight, maxHeight, alignment):
            return pass.requestNativeFrame(
                child: child,
                minWidth: minWidth.map { Double($0.value) }, idealWidth: idealWidth.map { Double($0.value) },
                maxWidth: maxWidth.map { Double($0.value) },
                minHeight: minHeight.map { Double($0.value) }, idealHeight: idealHeight.map { Double($0.value) },
                maxHeight: maxHeight.map { Double($0.value) }, alignment: alignment
            )
        case let .padding(insets):
            return pass.requestNativePadding(
                child: child,
                insets: Edges(top: Double(insets.top.value), right: Double(insets.right.value),
                              bottom: Double(insets.bottom.value), left: Double(insets.left.value))
            )
        case let .fixedSize(horizontal, vertical):
            return pass.requestNativeFixedSize(child: child, horizontal: horizontal, vertical: vertical)
        case let .aspectRatio(ratio, contentMode):
            return pass.requestNativeAspectRatio(child: child, ratio: ratio, contentMode: contentMode)
        case let .layoutPriority(priority):
            let node = pass.requestNativeLayoutPriority(child: child, priority: priority)
            // A legacy container sees through the layer (port gaps, medium,
            // `MD-G`): the content's item record moves to the layer's node.
            pass.frame.lowering.forward(child.layoutNodeID, to: node.layoutNodeID, priority: priority)
            return node
        case .background, .backgroundMaterial, .glassEffect, .clip, .clipShape, .border, .opacity, .allowsHitTesting,
             .keyboard, .rotationEffect, .scaleEffect, .offset, .rotation3DEffect, .projectionEffect, .shadow, .blur, .compositingGroup:
            // A paint-only modifier has no independent layout footprint.
            // Returning the content node lets the layer observe its resolved
            // bounds during paint while preserving the layer's own identity level.
            return child
        }
    }
}

// MARK: - A decoration layer outside a scope (`ES-H`)

/// What a scope that keeps a decoration outside itself (`CoordinateSpaceScope`, `TransactionScope`; ruling
/// `ES-H`) carries between phases on the `Element` path: `plain` while no decoration was written after the scope,
/// and otherwise `layered`, the state of the one legacy layer (`ModifiedElement<Scope>`, a `.padding(0)` layer
/// carrying the decoration) that wraps the undecorated scope. `layered` is an existential because its type names
/// the scope itself, which a stored property of the scope's own state cannot spell.
public struct ScopeLayerState<Plain> {
    var plain: Plain?
    var layered: Any?
}
