import Foundation
import Observation
import MetalUICore
import MetalUILayout

/// What one writer does to the environment it inherits. Internal: the public
/// modifiers below are the only producers (ruling EV-U).
///
/// `.theme` is a case of its own, not a transform, because it is the one
/// write allowed to change `theme`: `Frame.scopedValues(applying:)` re-stamps
/// `theme` after every `.transform`, so a `\.self` write cannot reset it.
/// Nothing else is re-stamped (ruling EV-AA): a `\.self` write resets
/// `displayScale` to 1, as in SwiftUI.
enum EnvironmentWrite {
    case transform(@MainActor (inout EnvironmentValues) -> Void)
    case theme(Theme)
    /// `.preferredColorScheme(_:)` (ruling `CR-L`): changes no value; the
    /// scope reports it to the frame while its content builds.
    case preferredColorScheme(ColorScheme?)
    /// `.navigationTitle(_:)`, `.navigationDocument(_:)` and `.onOpenURL`
    /// (rulings `AS-D` item 6, `AS-G` item 1): change no value; each scope
    /// reports to the frame **after** its content builds (post-order).
    case navigationTitle(String)
    case navigationDocument(URL?)
    /// `.documentEdited(_:)` (ruling `AS-V`): the same, reported after its content builds (post-order).
    case documentEdited(Bool)
    /// `.navigationSubtitle(_:)` and `.windowDismissBehavior(_:)` (ruling `AE-C`): the same, except that the
    /// subtitle is reported **before** its content builds (pre-order, probe `N9`, `N12`, `N13`) and the
    /// dismiss behavior after it (post-order, probe `D2`…`D4`).
    case navigationSubtitle(String)
    case windowDismissBehavior(WindowInteractionBehavior)
    /// `.windowTitleBarMetrics(height:controlsLeading:)` (ruling `AS-R`): reported after its content builds
    /// (post-order), the first one winning.
    case windowTitleBarMetrics(TitleBarMetrics)
    case onOpenURL(@MainActor (URL) -> Void)
    /// `.onOpenRequest(perform:)` (ruling `AS-Z`): reported as `.onOpenURL` is.
    case onOpenRequest(@MainActor (OpenRequest) -> Void)
    /// `.containerBackground(_:for: .window)` (ruling `WB-A`): reported after its content builds (post-order),
    /// the first one winning.
    case windowBackdrop(WindowBackdropSpec)
    /// `.presentationBackground(...)` (rulings `BG-B`): changes no value; reports after its content builds,
    /// into the slot an enclosing presentation's bracket opened.
    case presentationBackground(PresentationBackgroundSpec)
}

/// What an `EnvironmentScope` carries between phases: the values it computed in
/// layout, and its content's own layout.
public struct EnvironmentScopeLayout<ContentLayout> {
    var values: EnvironmentValues
    var content: ContentLayout
}

/// A writer: its content, run with one write applied to the environment it
/// inherits (rulings EV-A, EV-B, EV-V).
///
/// **Transparent to layout and to identity.** It contributes no layout node,
/// consumes no cursor index and mints no id: it forwards `parent` and `cursor`
/// to its content unchanged and returns the content's nodes unchanged —
/// `StyledComponent`'s shape (ruling CO-U). So `X()` and
/// `X().environment(\.k, v)` give `X` the same `GlobalElementID`, and a value
/// that changes between frames keeps the state below it, as probe D measured
/// in SwiftUI.
///
/// **The write runs once per frame, in layout.** `requestGroupLayout` computes
/// the scope's values from a copy of the current top and stores them;
/// `prepaintGroup` and `paintGroup` push those stored values and never run the
/// write again. So all three phases read identical values even when a
/// `transformEnvironment` closure reads a counter, a clock or a model
/// (ruling EV-V).
///
/// **Where it can and cannot go** (ruling EV-B). Over any `ElementGroup`: a
/// legacy element, proposal content, a `Component`, a builder group. Not as a
/// window root, `Deferred` content or a `List` row, each of which requires an
/// `Element` — write the scope outside instead. Over **legacy** content, not
/// directly before `.padding` or a handler modifier... **no longer true over an
/// `Element`** (ruling `ES-A`): a scope over a `StyledElement` is a `StyledElement`
/// forwarding to its content, so `Text("x").lineLimit(1).background(c).onClick {}`
/// compiles and the decoration lands on the content inside the scope. Over other
/// groups (a `Component`, a builder group) a `Self`-returning decoration after
/// the scope still does not compile. Over **proposal** content the proposal
/// `.padding(_:)` does compile after a scope; whether it sits inside or outside
/// the scope is not measured (ruling EV-X).
///
/// **`.frame(...)` may follow a scope** — both overloads,
/// `frame(width:height:alignment:)` and the flexible
/// `frame(minWidth:idealWidth:maxWidth:…)` plan task 4 added — because each is
/// declared on `ElementGroup` and returns a `StyledElement`, so any
/// `StyledElement` modifier may follow *it*. **Such a modifier sits OUTSIDE the scope**, as in
/// SwiftUI (ruling EV-X, probe `swiftui-disabled-ancestor-and-order.swift` O2,
/// O3, O6): in `X().theme(.dark).frame(width: 20, height: 20).background(.surface)`
/// the frame layer paints with the enclosing theme, and only `X` paints dark.
/// Nothing implements this: the frame layer registers and paints in its own
/// phases, outside its content's push. Pinned by the after-`.theme` arm of
/// `aScopedThemeRepaintsOnlyItsSubtreeAndDeferredKeepsItsDeclaringScope`.
public struct EnvironmentScope<Content: ElementGroup>: ElementGroup {
    var content: Content
    let write: EnvironmentWrite

    init(content: Content, write: EnvironmentWrite) {
        self.content = content
        self.write = write
    }

    public mutating func requestGroupLayout(under parent: GlobalElementID?,
                                            at cursor: inout Int,
                                            pass: inout LayoutPass)
        -> ([LayoutNodeID], EnvironmentScopeLayout<Content.GroupLayout>) {
        // The ONLY place the write runs (ruling EV-V). `parent` and `cursor`
        // are forwarded unchanged: a scope is not a level in the tree.
        let values = pass.frame.scopedValues(applying: write)
        let (nodes, layout) = reportingPreference(pass.frame, under: parent, at: cursor) {
            pass.frame.withEnvironment(values) {
                content.requestGroupLayout(under: parent, at: &cursor, pass: &pass)
            }
        }
        return (nodes, EnvironmentScopeLayout(values: values, content: layout))
    }

    /// Runs `body` under the frame's preference bookkeeping when this scope
    /// is a `.preferredColorScheme` (ruling `CR-L`) or a window preference
    /// (`AS-D`, `AS-G`), and plainly otherwise. Layout only: prepaint and
    /// paint report nothing.
    ///
    /// A window preference reports **after** `body`: a title or document
    /// only if none was reported yet this build — the first report in
    /// post-order, so an inner scope beats an outer one and the first of two
    /// siblings wins (probe `swiftui-app-shell.swift` `N2`, `N5`); an
    /// `.onOpenURL` appends its handler, owned by the scope's position
    /// `.child(of: parent, at: cursor)` (`cursor` as it was on entry).
    func reportingPreference<R>(_ frame: Frame, under parent: GlobalElementID?, at cursor: Int,
                                _ body: () -> R) -> R {
        reportingPreference(frame, owner: GlobalElementID.child(of: parent, at: cursor, name: nil), body)
    }

    /// The same, with the `.onOpenURL` owner given: the scope's position on
    /// the group path, the scope's own id on the `Element` path (`ES-B`).
    func reportingPreference<R>(_ frame: Frame, owner: GlobalElementID, _ body: () -> R) -> R {
        switch write {
        case .preferredColorScheme(let value):
            return frame.withColorSchemePreference(value, body)
        case .navigationTitle(let title):
            let result = body()
            frame.reportWindowPreference(.title(title))
            return result
        case .navigationSubtitle(let subtitle):
            frame.reportWindowPreference(.subtitle(subtitle))
            return body()
        case .windowDismissBehavior(let behavior):
            let result = body()
            frame.reportWindowPreference(.dismiss(behavior))
            return result
        case .windowTitleBarMetrics(let metrics):
            let result = body()
            frame.reportWindowPreference(.titleBarMetrics(metrics))
            return result
        case .windowBackdrop(let spec):
            let result = body()
            frame.reportWindowPreference(.backdrop(spec))
            return result
        case .navigationDocument(let url):
            let result = body()
            frame.reportWindowPreference(.document(url))
            return result
        case .documentEdited(let edited):
            let result = body()
            frame.reportWindowPreference(.edited(edited))
            return result
        case .onOpenURL(let action):
            let result = body()
            frame.reportWindowPreference(.openURL(OpenURLHandler(owner: owner, action: .url(action))))
            return result
        case .onOpenRequest(let action):
            let result = body()
            frame.reportWindowPreference(.openURL(OpenURLHandler(owner: owner, action: .request(action))))
            return result
        case .presentationBackground(let spec):
            let result = body()
            frame.reportPresentationBackground(spec)   // `BG-B`: innermost wins, only inside a presentation
            return result
        case .transform, .theme:
            return body()
        }
    }

    public mutating func prepaintGroup(layout: inout EnvironmentScopeLayout<Content.GroupLayout>,
                                       pass: inout PrepaintPass) -> Content.GroupPrepaint {
        // The values layout stored, not the write run again (ruling EV-V).
        pass.frame.withEnvironment(layout.values) {
            content.prepaintGroup(layout: &layout.content, pass: &pass)
        }
    }

    public mutating func paintGroup(layout: inout EnvironmentScopeLayout<Content.GroupLayout>,
                                    prepaint: inout Content.GroupPrepaint,
                                    pass: inout PaintPass) {
        pass.frame.withEnvironment(layout.values) {
            content.paintGroup(layout: &layout.content, prepaint: &prepaint, pass: &pass)
        }
    }
}

/// A scope over proposal content is proposal content.
///
/// **The typed entry is a copy of `requestGroupLayout` above, so it is pinned
/// on its own** (rulings EV-W item 1, MC-H): it resolves the write once, pushes
/// the values around `content.requestProposalGroupLayout`, and forwards
/// `parent` and `cursor` unchanged. A bare forward skips the layout-phase push
/// (the layout slot of `proposalContentReadsTheEnvironmentThroughAScopeInEveryPhase`
/// reads 0); a cursor bump or a value-keyed parent reddens
/// `aScopeOverProposalContentContributesNoNodeAndConsumesNoIndex` and
/// `aProposalStateCounterKeepsItsCountAcrossAChangingScope`; calling the content
/// twice reddens the proposal `EnvironmentScope` arm of
/// `everyModifierWrapperDelegatesEachPhaseExactlyOnce` (record §13).
extension EnvironmentScope: ProposalElementGroup where Content: ProposalElementGroup {
    public mutating func requestProposalGroupLayout(under parent: GlobalElementID?,
                                                    at cursor: inout Int,
                                                    pass: inout LayoutPass)
        -> ([ProposalNodeID], EnvironmentScopeLayout<Content.GroupLayout>) {
        let values = pass.frame.scopedValues(applying: write)      // once (EV-V)
        let (nodes, layout) = reportingPreference(pass.frame, under: parent, at: cursor) {   // CR-L, AS-D: this entry's own report
            pass.frame.withEnvironment(values) {                     // the push (EV-A)
                content.requestProposalGroupLayout(under: parent, at: &cursor, pass: &pass)
            }                                                        // parent, cursor unchanged (EV-B)
        }
        return (nodes, EnvironmentScopeLayout(values: values, content: layout))
    }
}

extension ElementGroup {
    /// Sets one environment value for this content and everything below it.
    ///
    /// The nearest writer wins: `X().environment(\.k, 2).environment(\.k, 1)`
    /// reads 2 (ruling EV-A, probe A2). A plain write replaces whatever a
    /// transform above it computed (A8).
    public func environment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>,
                               _ value: V) -> EnvironmentScope<Self> {
        EnvironmentScope(content: self, write: .transform { $0[keyPath: keyPath] = value })
    }

    /// Provides `object` to this content and everything below it, read with
    /// `@Environment(T.self)` — SwiftUI's `environment(_:)` for an `@Observable`
    /// object (port gaps, medium, ruling `MD-H`; probe
    /// `swiftui-environment-object.swift`). Keyed by the **static** type `T`:
    /// `.environment(sub)` is found as `Sub`, `.environment(sub as Base)` as
    /// `Base` (`K1`–`K2b`). The nearest writer wins (`N1`); `nil` removes an
    /// object provided above (`W1`). Like every scope it is layout- and
    /// identity-transparent, and as a window root's restriction (`EV-B`) write
    /// it inside the root's first container.
    public func environment<T: AnyObject & Observable>(_ object: T?) -> EnvironmentScope<Self> {
        EnvironmentScope(content: self, write: .transform { $0.setObject(object, as: T.self) })
    }

    /// Transforms one environment value, starting from what this content
    /// inherits: a `+10` inside a `+100` reads 110 (ruling EV-A, probe A7).
    ///
    /// The closure runs **once per frame**, in layout (ruling EV-V).
    public func transformEnvironment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>,
                                        transform: @escaping @MainActor (inout V) -> Void)
        -> EnvironmentScope<Self> {
        EnvironmentScope(content: self, write: .transform { transform(&$0[keyPath: keyPath]) })
    }

    /// Disables interaction with this content and everything below it when
    /// `disabled` is true.
    ///
    /// **An AND with what it inherits, not a plain write** (ruling EV-D, probe
    /// `swiftui-environment-scoping.swift` B): `.disabled(false)` inside a
    /// disabled ancestor stays disabled (B3, B6), while a raw
    /// `.environment(\.isEnabled, true)` written below one re-enables (B5).
    ///
    /// What "disabled" does is decided in one place, `Frame.registerHandlers`,
    /// which reads the resulting `isEnabled` (rulings EV-E, EV-F, EV-T): no
    /// hitbox, so a click reaches an enabled ancestor or what lies under the
    /// target; no focus, action handlers, raw `onKey` or `keyContext`; and the
    /// `.disabled` trait on a declared accessibility node. A wrapper written
    /// AFTER the scope sits outside it: `X().disabled(true).frame(width: 40,
    /// height: 40).onClick {}` fires (ruling EV-X, probe O2). A `Self`-returning
    /// modifier written directly after it lands inside it (`ES-A`):
    /// `X().disabled(true).onClick {}` does not fire, as in SwiftUI.
    public func disabled(_ disabled: Bool) -> EnvironmentScope<Self> {
        transformEnvironment(\.isEnabled) { $0 = $0 && !disabled }
    }

    /// Sets `dynamicTypeSize`. Carried; changes no built-in text size, as in
    /// SwiftUI on macOS (ruling EV-I).
    public func dynamicTypeSize(_ size: DynamicTypeSize) -> EnvironmentScope<Self> {
        environment(\.dynamicTypeSize, size)
    }

    /// Sets `controlSize`, SwiftUI's spelling of
    /// `.environment(\.controlSize, size)` (ruling EV-AC, probe
    /// `swiftui-environment-control-state.swift` Z1). Read by `Button`'s
    /// chrome and by the default font of every text element (TE-F; divergence
    /// 76, amended).
    public func controlSize(_ size: ControlSize) -> EnvironmentScope<Self> {
        environment(\.controlSize, size)
    }

    /// Resolves every token below against `theme` — the only public theme
    /// writer (ruling EV-G).
    ///
    /// Still **paint-only**: the scoped theme is read through `PaintPass.theme`
    /// and nowhere else. A `Deferred` declared inside the scope keeps it; a
    /// portal escapes clip, offset and layer, not scope.
    public func theme(_ theme: Theme) -> EnvironmentScope<Self> {
        EnvironmentScope(content: self, write: .theme(theme))
    }

    /// Sets the preferred colour scheme for the **whole window** this content
    /// is in — SwiftUI's `preferredColorScheme(_:)` (ruling `CR-L`, probe
    /// `swiftui-colour.swift` `P1`): every element in the window, siblings
    /// included, builds in it, and the platform window is asked to present it
    /// (`NSWindow.appearance` on AppKit). `nil` expresses no preference: the
    /// window's own `Window.preferredColorScheme`, else the platform's
    /// appearance.
    ///
    /// **SwiftUI's reduction** (probes `P3`…`P7`): an outer modifier replaces
    /// its content's value, `nil` included; among siblings the first non-nil
    /// wins. A preference in the main tree beats one inside a popover or a
    /// `Deferred` presentation root (`CR-T`).
    ///
    /// **When it applies**: on a window's first frame, before anything is
    /// presented (`CR-Q`); afterwards on the frame after the one that changed
    /// it. Transparent to layout and identity, like every scope; it is not an
    /// environment write — to change a subtree's scheme, write
    /// `.environment(\.colorScheme, …)`.
    public func preferredColorScheme(_ colorScheme: ColorScheme?) -> EnvironmentScope<Self> {
        EnvironmentScope(content: self, write: .preferredColorScheme(colorScheme))
    }
}

// MARK: - Decorations chain through a scope (ES-A)

/// What an `EnvironmentScope` over an `Element` carries between phases on the
/// `Element` path: the values layout computed and its content's own state.
public struct EnvironmentScopeElementState<ContentState> {
    var values: EnvironmentValues
    var content: ContentState
}

/// A scope over an element is an element, so a modifier written after it
/// compiles as in SwiftUI (`Text("x").lineLimit(1).padding(6)`, ruling `ES-A`).
///
/// **Every requirement forwards to the content**, so `.padding`, `.background`,
/// `.accessibilityIdentifier` and `.onClick` after a scope land on the content,
/// *inside* the scope. That is observably SwiftUI's order for every modifier
/// that reads none of the scope's value, and for `.disabled(true).onClick {}`
/// it matches too (the disabled environment covers the handler). The `Element`
/// phases are the scope's own work (push the values layout stored, report a
/// window preference) around the content's; the group entry points above are
/// unchanged, so a scope in a container keeps its transparency to layout and
/// identity (`EV-B`).
extension EnvironmentScope: Element where Content: Element {
    public typealias LayoutState = EnvironmentScopeElementState<Content.LayoutState>
    public typealias PrepaintState = Content.PrepaintState

    /// The content's name, so a scope entered as an element (erased in an `AnyElement`, say) is named as its
    /// content is (`ES-K`): without it `Element`'s default `nil` hid the name from `GlobalElementID.child`.
    public var elementID: ElementID? { content.elementID }

    public mutating func requestLayout(_ id: GlobalElementID, pass: inout LayoutPass)
        -> (LayoutNodeID, EnvironmentScopeElementState<Content.LayoutState>) {
        let values = pass.frame.scopedValues(applying: write)
        let (node, state) = reportingPreference(pass.frame, owner: id) {
            pass.frame.withEnvironment(values) {
                content.requestLayout(id, pass: &pass)
            }
        }
        return (node, EnvironmentScopeElementState(values: values, content: state))
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                  layout: inout EnvironmentScopeElementState<Content.LayoutState>,
                                  pass: inout PrepaintPass) -> Content.PrepaintState {
        pass.frame.withEnvironment(layout.values) {
            content.prepaint(id, bounds: bounds, layout: &layout.content, pass: &pass)
        }
    }

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                               layout: inout EnvironmentScopeElementState<Content.LayoutState>,
                               prepaint: inout Content.PrepaintState, pass: inout PaintPass) {
        pass.frame.withEnvironment(layout.values) {
            content.paint(id, bounds: bounds, layout: &layout.content, prepaint: &prepaint, pass: &pass)
        }
    }
}

extension EnvironmentScope: StyledElement where Content: StyledElement {
    public var style: Style {
        get { content.style }
        set { content.style = newValue }
    }
    public var decoration: Decoration {
        get { content.decoration }
        set { content.decoration = newValue }
    }
    public var elementID: ElementID? {
        get { content.elementID }
        set { content.elementID = newValue }
    }
    public var handlers: Handlers {
        get { content.handlers }
        set { content.handlers = newValue }
    }
}

extension EnvironmentScope {
    /// Names the scope **together with** its content, not the content inside it (ruling `ES-C`).
    /// A `StyledElement` keeps its own `id(_:) -> Self`; forwarding that through the scope would name the
    /// content under the scope's position-keyed entry, so a changed id would no longer be a new element
    /// to it. This member is the `ElementGroup` spelling, and it wins over the protocol extension's.
    public func id(_ name: String) -> IdentifiedGroup<Self> {
        IdentifiedGroup(content: self, name: ElementID(name))
    }
}
