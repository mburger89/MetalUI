import MetalUICore
import MetalUILayout

/// A native SwiftUI-style background attachment: `.background(alignment:content:)`.
///
/// Laid out exactly as ``OverlayModifier``: the background content is proposed
/// the primary's resolved size, placed at that proposal and positioned by its
/// answer and `alignment` (probe A9, K5e, K5h, R4), and never changes the
/// primary's reported size. Several background views are one centred `ZStack`
/// that `alignment` positions; none leaves the primary alone (A11b). Ruling CN-K.
///
/// **Prepaints AND paints `background` before `content`.** Painting first puts
/// it beneath; prepainting first registers its hitboxes first, so the
/// primary's rank above them in `topmostOpaqueHitbox` and a click over both
/// reaches the primary (overlay-presentation probe H1). A primary with no
/// click handler does not block a clickable background beneath it, where
/// SwiftUI's view does (H3) — the kind of difference divergence 23 records.
///
/// **Identity** is `OverlayModifier`'s (ruling MC-P): the primary numbers from
/// 0 under this modifier's id, the background content from 0 under
/// `.child(of: id, at: -1, name: nil)`, so the content's state does not depend
/// on how many indices the primary consumed.
///
/// **Either side may be legacy content** (plan task 8, ruling `ID-J`):
/// `OverlayModifier`'s `LR-FX` recipe line for line — two entries (the untyped
/// `requestLayout` through `requestGroupLayout`; the typed
/// `requestProposalLayout` through `requestProposalGroupLayout`, only when both
/// sides are proposal content), one shared background-side id
/// (`backgroundSide(of:)`) and one shared `attach`, which passes both sides
/// through `lowerAttachmentChildren` (a legacy record consumed and planned as a
/// frame layer's child is, a presentation placeholder dropped, a proposal node
/// unwrapped). A primary of zero nodes (a presentation) or several (a
/// multi-member `Component`) traps naming its count — divergence 73: SwiftUI
/// attaches one background per member of a `Group` (probe G3/G4), MetalUI keeps
/// a modifier one layer (`MC-A`, `ID-I` item 3). Pinned by
/// `LegacyBackgroundTests`: both sides' lowering by
/// `aLegacyBackgroundLowersBothSidesAsAFrameLayerDoes` (dropping either call
/// reports `box.flexGrow.unconsumed` or `box.margin.unconsumed`; `ID-Q` item
/// 6), the side id by B3.2, the count trap by B3.3.
public struct BackgroundModifier<Content: ElementGroup, Background: ElementGroup>: Element {
    /// The primary, which sizes the pair.
    public var content: Content
    /// The background, offered the primary's size and painted beneath it.
    public var background: Background
    /// Where the background sits within the primary's bounds.
    public var alignment: ProposalAlignment
    /// Whether the background is grown under the window's bars (`UK-H`, probe `IOS-A4a`): set by the shape-style
    /// overloads and not by `background { }` (`A4b`). A layout node is added only in a window that has insets.
    var extendsUnderBars = false

    /// A background behind `content`, SwiftUI's
    /// `.background(alignment:content:)` (`ID-J`). A primary of zero or several
    /// nodes traps naming the count (divergence 73).
    public init(content: Content, alignment: ProposalAlignment = .center,
                @ElementBuilder background: () -> Background) {
        self.content = content
        self.background = background()
        self.alignment = alignment
    }

    public struct Layout {
        var node: LayoutNodeID
        var content: Content.GroupLayout
        var background: Background.GroupLayout
    }

    /// The untyped entry — `Frame`'s root and a legacy parent: both sides
    /// through `requestGroupLayout`, then the shared `attach`.
    public mutating func requestLayout(_ id: GlobalElementID,
                                       pass: inout LayoutPass) -> (LayoutNodeID, Layout) {
        var contentCursor = 0
        let (contentNodes, contentLayout) = content.requestGroupLayout(under: id, at: &contentCursor,
                                                                       pass: &pass)
        var backgroundCursor = 0
        let (backgroundNodes, backgroundLayout) = background.requestGroupLayout(under: Self.backgroundSide(of: id),
                                                                                at: &backgroundCursor,
                                                                                pass: &pass)
        let node = attach(contentNodes, backgroundNodes, pass: &pass)
        return (node, Layout(node: node, content: contentLayout, background: backgroundLayout))
    }

    /// The id the background side numbers under: `MC-P`'s `-1`, which no
    /// cursor can produce.
    static func backgroundSide(of id: GlobalElementID) -> GlobalElementID {
        GlobalElementID.child(of: id, at: -1, name: nil)
    }

    /// Both sides lowered (`lowerAttachmentChildren`), then the attachment.
    func attach(_ contentNodes: [LayoutNodeID], _ backgroundNodes: [LayoutNodeID],
                pass: inout LayoutPass) -> LayoutNodeID {
        let primary = pass.lowerAttachmentChildren(contentNodes)
        var secondary = pass.lowerAttachmentChildren(backgroundNodes)
        if extendsUnderBars, secondary.count == 1, pass.frame.rootEnvironment.safeAreaWindowInsets != nil {   // `UK-H`
            secondary = [pass.frame.requestNativeLayout(IgnoringSafeAreaLayout(edges: Edges(top: true, right: true, bottom: true, left: true)),
                                                        children: secondary)]
        }
        return pass.requestSecondaryContentAttachment(primary: primary, secondary: secondary,
                                                      alignment: alignment, modifier: "background")
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                                  pass: inout PrepaintPass) -> (Content.GroupPrepaint, Background.GroupPrepaint) {
        let behind = background.prepaintGroup(layout: &layout.background, pass: &pass)
        return (content.prepaintGroup(layout: &layout.content, pass: &pass), behind)
    }

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                               prepaint: inout (Content.GroupPrepaint, Background.GroupPrepaint),
                               pass: inout PaintPass) {
        background.paintGroup(layout: &layout.background, prepaint: &prepaint.1, pass: &pass)
        content.paintGroup(layout: &layout.content, prepaint: &prepaint.0, pass: &pass)
    }
}

extension BackgroundModifier: ProposalElementGroup, ProposalElement
    where Content: ProposalElementGroup, Background: ProposalElementGroup {
    /// The typed entry — a proposal parent: both sides through
    /// `requestProposalGroupLayout`, then the shared `attach`.
    public mutating func requestProposalLayout(_ id: GlobalElementID,
                                               pass: inout LayoutPass) -> (ProposalNodeID, Layout) {
        var contentCursor = 0
        let (contentNodes, contentLayout) = content.requestProposalGroupLayout(under: id, at: &contentCursor,
                                                                                pass: &pass)
        var backgroundCursor = 0
        let (backgroundNodes, backgroundLayout) =
            background.requestProposalGroupLayout(under: Self.backgroundSide(of: id), at: &backgroundCursor,
                                                  pass: &pass)
        let node = attach(contentNodes.map(\.layoutNodeID), backgroundNodes.map(\.layoutNodeID), pass: &pass)
        return (ProposalNodeID(node), Layout(node: node, content: contentLayout, background: backgroundLayout))
    }
}

extension ElementGroup {
    /// Places `content` behind this view, proposed this view's size and
    /// positioned by `alignment` (ruling CN-K). **One overload, on
    /// `ElementGroup`** (plan task 8, ruling `ID-J`, as `.overlay` is since
    /// `LR-FX`): a legacy primary or background is lowered as a frame layer's
    /// child; the result enters a proposal container only when both sides are
    /// proposal content. The `ColorToken` overload, `.background(_:)`, fills
    /// this view's bounds instead, and is still not offered on a `Component`.
    public func background<Background: ElementGroup>(alignment: ProposalAlignment = .center,
                                                     @ElementBuilder content: () -> Background)
        -> BackgroundModifier<Self, Background> {
        BackgroundModifier(content: self, alignment: alignment, background: content)
    }
}

extension ProposalElementGroup {
    /// Places `gradient` behind this view, filling its bounds — SwiftUI's
    /// `background(_:)` with a `LinearGradient` (`LK-R` item 2, probe G9): the
    /// gradient **view** as the background attachment, a greedy view proposed
    /// this view's size.
    public func background(_ gradient: LinearGradient) -> BackgroundModifier<Self, LinearGradient> {
        var modifier = BackgroundModifier(content: self) { gradient }
        modifier.extendsUnderBars = true
        return modifier
    }

    /// Places `gradient` behind this view, filling its bounds (`LK-R`).
    public func background(_ gradient: RadialGradient) -> BackgroundModifier<Self, RadialGradient> {
        var modifier = BackgroundModifier(content: self) { gradient }
        modifier.extendsUnderBars = true
        return modifier
    }
}

extension LayoutPass {
    /// The lowering `OverlayModifier` and `BackgroundModifier` share (ruling
    /// CN-K): exactly one primary node; no secondary node registers nothing and
    /// answers the primary; several are one kernel `overlay` (a `ZStack`)
    /// aligned `.center` whatever `alignment` is (probe K5g, K5h), which the
    /// attachment then positions with `alignment`.
    ///
    /// **Takes `LayoutNodeID`s since stage 11** (ruling `LR-FX`): a legacy
    /// overlay's sides are lowered legacy nodes, handed here by
    /// `OverlayModifier.attach` after `lowerAttachmentChildren`; a proposal
    /// modifier maps its `ProposalNodeID`s. The precondition's message is the
    /// named answer for a presentation primary (`got 0`) and a multi-member
    /// `Component` primary (`got 2`), pinned by exit tests
    /// `anOverlayOnAPresentationTrapsNamingItsPrimaryCount` and
    /// `aLegacyOverlayOnATwoMemberComponentTrapsNamingItsPrimaryCount`.
    mutating func requestSecondaryContentAttachment(primary: [LayoutNodeID], secondary: [LayoutNodeID],
                                                    alignment: ProposalAlignment,
                                                    modifier: String) -> LayoutNodeID {
        precondition(primary.count == 1,
                     "a native \(modifier) modifier requires one primary node, got \(primary.count)")
        let content: LayoutNodeID
        switch secondary.count {
        case 0: return primary[0]
        case 1: content = secondary[0]
        default: content = frame.requestNativeOverlay(children: secondary, alignment: .center)
        }
        return frame.requestNativeOverlayAttachment(child: primary[0], overlay: content, alignment: alignment)
    }
}
