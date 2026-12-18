import MetalUICore
import MetalUILayout

// Spec §4.6. A hand-written type erasure for `Element`, and the three things
// that do **not** work in its place. Each is recorded with the mechanism that
// makes it fail, not with a toolchain version — a mechanism can be re-checked,
// and two of the three are re-checked on every run by the guards named below.
//
// **1. `any Element` cannot drive the pipeline.** `requestLayout` on an
// `inout any Element` type-checks, but `prepaint` does not:
//
//     error: member 'prepaint' cannot be used on value of type 'any Element'
//     [#ExistentialMemberAccess]
//
// The mechanism is SE-0309's: a member is usable on an existential only when
// its associated types appear in **covariant** (result) position, where the
// compiler can erase them to their upper bound. `requestLayout` returns its
// `LayoutState` and nothing more, so it opens; `prepaint` and `paint` take
// theirs as parameters, and a parameter needs the *caller* to name the type,
// which is exactly what an existential has hidden.
//
// **§4.6 attributes this to `inout` specifically, and that is narrower than
// what is true.** Measured, on a protocol reduced to the shape and nothing
// else: a plain by-value associated-type parameter is rejected with the
// identical diagnostic. So dropping `inout` from `Element.prepaint` would not
// bring the existential back and would not make this file redundant — only
// removing the associated type from the parameter list would. Both halves are
// compiled on every run:
// `anAssociatedTypeInParameterPositionBlocksExistentialUseEvenWithoutInout` and
// `aCovariantAssociatedTypeCanBeUsedOnAnExistential`, alongside
// `prepaintCannotBeCalledOnAnExistentialElement` itself, in
// `ErasureCompileGuards.swift`.
//
// **2. The box must be a `struct`.** With a class box, two copies of one
// `AnyElement` — `Row { sep; sep }` — refer to a single box and therefore to a
// single `LayoutState`: the second `requestLayout` overwrites the first's, both
// copies then prepaint and paint against the second's state, and the first is
// laid out at the wrong bounds. There is no error and no diagnostic; the frame
// is simply wrong. Pinned by `twoCopiesOfOneElementDoNotShareLayoutState` in
// `PipelineTests.swift`, which reports `[2, 2]` instead of `[1, 2]` the moment
// `AnyElementBox` becomes a class.
//
// `ElementObject` is deliberately **not** constrained to `AnyObject`. That one
// word is all it would take to make the class box legal again, so its absence
// is load-bearing and is itself pinned, by
// `aStructCanConformToElementObject`.
//
// **3. gpui's move-only `Box<dyn ElementObject>` has no Swift equivalent.**
// `struct AnyElement: ~Copyable` compiles on its own, but `[AnyElement]` does
// not: `Array`'s `Element` parameter carries an implicit `Copyable`
// requirement, so a noncopyable type cannot be stored in one —
// `error: type 'AnyElement' does not conform to protocol 'Copyable'`. Rust's
// `Vec<Box<dyn ElementObject>>` needs no such conformance because move is the
// default there. The mechanism is the stdlib's generic requirement, not a
// missing feature of any particular compiler release; pinned by
// `aNoncopyableElementCannotBeStoredInAnArray`, which measures it on a bare struct
// so the guard survives any change to `AnyElement` itself.
//
// **Allocation.** §4.6's first mitigation is that result builders preserve
// concrete types: `Column { Label(…); Button(…) }` builds a statically-typed
// `Column<Pair<Label, Button>>` and boxes nothing. That builder exists as of
// Task 4, and so does this file's way into it — `extension AnyElement:
// ElementGroup` in `ElementGroup.swift`, the one conformance in the module that
// boxes. It is reached only by writing `AnyElement(…)` out by hand; nothing in
// `ElementBuilder` produces one. `theBuilderPreservesConcreteTypesRatherThanBoxing`
// and its two siblings in `ElementLayoutTests.swift` are the guards, and they
// assert on `type(of:)` because that is the only kind of assertion that can see
// the difference. (Measured once: a builder that boxes everything reddened those
// three and no behavioural test at all, out of 303. Re-run for R4-1a on the
// current tree it does not build — `PullDownMenu.swift:45` — and boxing every
// child would also move every path one level, `ER-A`: the earlier "moves no path"
// is refuted, see `ElementBuilder.swift`.)
//
// **The mutation that measures that has to be spelled carefully.** Adding
// `buildExpression<E: Element>(_:) -> AnyElement` alone does not compile, because
// `anExplicitAnyElementIsStillAcceptedAsAChild` puts an `AnyElement` in a builder
// block and the generic overload then demands `AnyElement: Element`. Pair it with
// a non-generic `buildExpression(_ e: AnyElement) -> AnyElement`.

/// The type-erased face of `Element`: the three phases with every associated
/// type removed.
///
/// **Not `AnyObject`, on purpose** — see the note at the top of this file. A
/// conforming *value* type is what gives each `AnyElement` copy its own
/// `LayoutState`.
///
/// The phase states do not appear here at all. They are held by the conformer
/// between calls, which is what lets these signatures be existential-friendly
/// where `Element`'s are not.
@MainActor
public protocol ElementObject {
    /// The erased element's local identity (§4.3).
    var elementID: ElementID? { get }

    /// Runs the erased element's `requestLayout` and **stores** the
    /// `LayoutState` it returned.
    mutating func requestLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> LayoutNodeID

    /// Runs `prepaint` against the stored `LayoutState` and stores the
    /// `PrepaintState` it returned.
    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                           pass: inout PrepaintPass)

    /// Runs `paint` against both stored states.
    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, pass: inout PaintPass)
}

/// Holds one concrete element together with the state its phases hand forward.
///
/// **A `struct`, and the whole erasure depends on it.** See fact 2 at the top
/// of this file: a class here makes two copies of one `AnyElement` share a
/// single `LayoutState`, silently.
///
/// The states are `Optional` because the box cannot express "layout has run" in
/// the type system the way the pass structs express "this phase may paint" —
/// so calling `prepaint` before `requestLayout` compiles here and traps at
/// runtime.
///
/// **Phase *ordering* is enforced by `Frame.render`, not by the type system,
/// and that was already true before the erasure.** It is tempting to write that
/// the out-of-order call "would not compile on a concrete `Element`, because
/// the caller could not have produced the `inout LayoutState`" — measured
/// false. An element whose `LayoutState` is a type the caller can construct
/// (`Int`, say) lets any caller write `var l = 0` and call `prepaint` directly,
/// and it builds clean. The associated type is opaque only to code that cannot
/// see the conformance; `Frame.render` and every container can.
///
/// What the erasure actually changes is narrower: on a concrete element the
/// out-of-order call needs a fabricated state value, which is at least a
/// visible act at the call site, while through the box it is an ordinary-looking
/// call. Both are runtime, neither is a compile error. The real containment is
/// that nothing outside `MetalUI` can drive any phase at all, because it cannot
/// obtain a pass — see `codeOutsideTheFrameworkCannotFabricateAPaintPass`.
@MainActor
public struct AnyElementBox<E: Element>: ElementObject {
    var element: E
    var layoutState: E.LayoutState?
    var prepaintState: E.PrepaintState?

    /// Boxes `element`; `AnyElement` holds one of these behind `ElementObject`.
    public init(_ element: E) { self.element = element }

    public var elementID: ElementID? { element.elementID }

    public mutating func requestLayout(_ id: GlobalElementID,
                                       pass: inout LayoutPass) -> LayoutNodeID {
        // **Binds `@State` and `@Environment`** (plan task 8, ruling ID-E): the
        // box is generic over the concrete element, so the `Mirror` that
        // `AnyElement` itself cannot offer is available here. Bound in all
        // three phases, as `Element`'s group defaults do, so one erased value
        // placed twice reads its own occurrence in each. Pinned by
        // `stateInsideAnAnyElementPersistsAcrossFrames` and
        // `stateInsideAnAnyElementIsReboundForPrepaintAndPaint`.
        StateBinder.bind(element, in: pass.frame, id: id)
        let (node, state) = element.requestLayout(id, pass: &pass)
        layoutState = state
        return node
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                  pass: inout PrepaintPass) {
        guard var layout = layoutState else {
            preconditionFailure("AnyElement.prepaint before requestLayout: no LayoutState to pass")
        }
        StateBinder.bind(element, in: pass.frame, id: id)   // ID-E: re-bind per phase
        // Written back because `Element.prepaint` takes its layout state
        // `inout` — §4.1 threads it that way so an element can mutate it in
        // place rather than copy it, and dropping the write-back would discard
        // that mutation before `paint` ever sees it.
        prepaintState = element.prepaint(id, bounds: bounds, layout: &layout, pass: &pass)
        layoutState = layout
    }

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                               pass: inout PaintPass) {
        guard var layout = layoutState else {
            preconditionFailure("AnyElement.paint before requestLayout: no LayoutState to pass")
        }
        guard var prepaint = prepaintState else {
            preconditionFailure("AnyElement.paint before prepaint: no PrepaintState to pass")
        }
        StateBinder.bind(element, in: pass.frame, id: id)   // ID-E: re-bind per phase
        element.paint(id, bounds: bounds, layout: &layout, prepaint: &prepaint, pass: &pass)
        layoutState = layout
        prepaintState = prepaint
    }
}

/// A heterogeneous `Element` for containers whose children are not known
/// statically (spec §4.6).
///
/// ```swift
/// let children = items.map { AnyElement(Row(item: $0)) }
/// ```
///
/// **Copying an `AnyElement` copies its element and its phase state**, because
/// `AnyElementBox` is a struct: two copies of one value are two independent
/// elements, which is what `Row { sep; sep }` requires. See fact 2 at the top
/// of this file for what a class box does instead.
///
/// The phases are `mutating`, so a container holding `[AnyElement]` must mutate
/// its children **in place** — `for i in children.indices { children[i].prepaint(…) }`.
/// `for child in children` does not compile, and that is the type system doing
/// the work rather than a convention this comment asks you to keep: the loop
/// variable is a `let`, so `error: cannot use mutating member on immutable
/// value` rejects the version that would have walked copies and dropped each
/// child's stored state. Measured, not assumed.
@MainActor
public struct AnyElement {
    var box: any ElementObject
    /// The wrapped element's metatype (`ER-A`): the key of the `$erased` level the group entry lays the element out under.
    let wrappedType: ObjectIdentifier

    /// Erases `element`'s type. `@State` and `@Environment` inside it still
    /// bind before every phase (`ID-E`).
    public init<E: Element>(_ element: E) {
        box = AnyElementBox(element)
        wrappedType = ObjectIdentifier(E.self)
    }

    /// The id the wrapped element runs its three phases under when the group entry places it at `id` (`ER-A`): a
    /// level below the position whose component carries the wrapped type's identity, so a different type is a
    /// different element (its `@State`, focus, `.task`, lifecycle keys and memos are new) and the same type is the
    /// same one. `.id("$erased")` has no key and cannot collide. A direct `requestLayout(_:pass:)` caller does not
    /// get this level and keeps the id it passes (`ER-B`).
    func contentID(under id: GlobalElementID) -> GlobalElementID {
        GlobalElementID.child(of: id, at: 0, name: ElementID(name: "$erased", key: IdentityKey(AnyHashable(wrappedType))))
    }

    /// The erased element's local identity (§4.3).
    public var elementID: ElementID? { box.elementID }

    /// **A direct caller owns its identity** (`ER-B`): this and the other two phases run the
    /// element under the id passed in, with no `$erased` level. The level (`contentID(under:)`)
    /// is minted by the group entry in `ElementGroup.swift`, so an `AnyElement` placed in a
    /// container is keyed by its wrapped type, and one a control lays out itself (a custom
    /// `Button`/`Toggle` style's label, a strip) keeps the control's id.
    public mutating func requestLayout(_ id: GlobalElementID,
                                       pass: inout LayoutPass) -> LayoutNodeID {
        box.requestLayout(id, pass: &pass)
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                  pass: inout PrepaintPass) {
        box.prepaint(id, bounds: bounds, pass: &pass)
    }

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                               pass: inout PaintPass) {
        box.paint(id, bounds: bounds, pass: &pass)
    }
}

/// An erased element whose handlers can be replaced after layout (internal). `Button`'s custom-style path lays its body out
/// inside one `Box` that carries the handlers the button had **at layout**; a `Menu` or a menu `Picker` writes its own
/// (the click that opens the menu, its accessibility role and value) in prepaint, as the built-in chrome's `Box` takes them
/// (`UC-F`: a touch window gives every button the custom path, so a pull-down no longer opened).
@MainActor protocol HandlerReplacing {
    mutating func replaceHandlers(_ handlers: Handlers)
}

extension AnyElementBox: HandlerReplacing where E: StyledElement {
    mutating func replaceHandlers(_ handlers: Handlers) { element.handlers = handlers }
}

extension AnyElement {
    /// Replaces the wrapped element's handlers when it has any; nothing otherwise.
    mutating func replaceHandlers(_ handlers: Handlers) {
        guard var replaceable = box as? any HandlerReplacing else { return }
        replaceable.replaceHandlers(handlers)
        if let boxed = replaceable as? any ElementObject { box = boxed }
    }
}
