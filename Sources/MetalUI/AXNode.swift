import MetalUICore

/// The role synthesized accessibility metadata assigns to an element — spec
/// §9's "role" field, given a concrete enumeration.
///
/// **Deliberately small.** This task builds the shape `AXNode` carries, not the
/// full role vocabulary a platform bridge would eventually need; `.generic` is
/// what an element that declares nothing gets, and it is what makes an
/// undeclared `AXNode` compare equal to `AXNode()` (see `AXNode.isEmpty`).
public enum AXRole: Equatable, Sendable {
    case generic
    case button
    case text
    case image
    case container
    /// An editable line of text — `TextField` (ruling TI-C).
    case textField
    /// An editable line of masked text — `SecureField` (ruling `SCF-F`).
    case secureTextField
    /// Editable multi-line text — `TextEditor` (ruling TI-H).
    case textArea
    /// A checkbox — `Toggle` (ruling `DD-U` item 1; probe TA0 reads
    /// `AXCheckBox`). Folded like a button (`DD-U` item 2).
    case checkBox
    /// One option of a `Picker` (`DD-U` item 1; PA1/PA2 `AXRadioButton`).
    /// Folded like a button (`DD-U` item 2).
    case radioButton
    /// A `Picker` (`DD-U` item 1; PA1/PA2 `AXRadioGroup`). **Partially folded**
    /// (`DD-U` item 3): its non-interactive descendants' text is its label, its
    /// interactive descendants stay its children.
    case radioGroup
    /// A `Slider` (`DD-U` item 1; SA0 `AXSlider`).
    case slider
    /// A `Stepper` (`DD-U` item 1; STA0 `AXIncrementor`). Partially folded, as
    /// `radioGroup` is (`DD-U` item 3).
    case incrementor
}

/// One descriptive trait an accessibility client can read off a node — spec
/// §9's "traits" field, one case per trait rather than a single flag, on
/// `Handlers`' own precedent (`isFocusable`/`onKey` are two separate asks
/// because one flag could not tell them apart).
public enum AXTrait: Equatable, Hashable, Sendable {
    case selected
    case disabled
    case updatesFrequently
}

/// One action an accessibility client may invoke on a node — spec §9's
/// "actions" field.
///
/// **Descriptive only, and that is deliberate.** This carries no closure: a
/// node says which actions it supports, not how to run them. Wiring an
/// invocation back to a live handler — most naturally the same `Handlers`
/// dictionary `onAction(_:_:)` already writes — is the platform bridge's job
/// (design spec §9, "Bridge"), which this task's brief puts out of scope. That
/// keeps `AXNode` free of escaping closures, so it stays `Equatable` and needs
/// no `HandlerShape`-style projection of its own.
@available(*, deprecated, message: "declare an action with accessibilityAction(_:) or accessibilityAdjustableAction(_:); AXNode's actions are never read (AB-H)")
public enum AXActionKind: Equatable, Hashable, Sendable {
    case activate
    case increment
    case decrement
}

/// A node in the accessibility tree MetalUI synthesizes for what it draws —
/// design spec §9's list, "taken as given" by this task's brief: role, label,
/// value, traits, actions, frame, and ordered children.
///
/// **One type, two lifetimes, and the second is not reachable from the
/// public API.** The same `AXNode` value is used both as *declared* data —
/// what `Handlers.axNode` carries between the moment a caller sets it and the
/// moment an element's `prepaint` runs — and as the *emitted* record
/// `Frame.axNodes` stores. `frame` and `children` are meaningless on the
/// declared half (an element does not know its own resolved bounds or its
/// children's ids until prepaint), so they are `internal(set)`: a caller
/// outside this module can read them but cannot write them, at construction
/// or afterwards — the public initializer below does not even accept them as
/// parameters. `PrepaintPass.emitAXNode(_:at:id:children:)` is the one place
/// that fills them in, on the way into `Frame.axNodes`, on
/// `PrepaintPass.insertHitbox`'s footing — prepaint is the only phase where
/// positions have resolved and nothing has been emitted yet.
///
/// **This is a fix, not the original shape.** The first version of this type
/// left both fields `public var`, reachable through the public initializer —
/// a caller could write `AXNode(role: .button, frame: someRect)`, or set
/// `.frame` after construction, and get a positioned-but-otherwise-empty node
/// through `isEmpty`'s gate below with no diagnostic. Review caught it with a
/// two-line probe: `var n = AXNode(); n.frame = someNonZeroRect;
/// #expect(!n.isEmpty)` passed. `internal(set)` closes it at the type level
/// rather than by widening `isEmpty`'s comparison — Tasks 6 and 7 extend this
/// type, and a caller-reachable footgun is cheaper to remove now than after
/// two more tasks build on the shape.
///
/// **Identity is not a stored field.** Spec §9 derives it from
/// `GlobalElementID`, and every call site already has one — `emitAXNode`
/// takes it as a parameter, the same way `insertHitbox` and `registerHandlers`
/// do, rather than storing it a second time inside the value it keys.
public struct AXNode: Equatable {
    /// The node's accessibility role.
    public var role: AXRole
    /// The accessible name a client reads; `nil` publishes none.
    public var label: String?
    /// The accessible value (a slider's position, a field's text); `nil`
    /// publishes none.
    public var value: String?
    /// Extra state the role does not carry, such as selected or disabled.
    public var traits: Set<AXTrait>
    /// **Deprecated** (plan task 12 part 2, `IX-Y` item 4): actions are derived
    /// from live handlers (AB-H), so this declared field is never read.
    @available(*, deprecated, message: "declare an action with accessibilityAction(_:) or accessibilityAdjustableAction(_:); AXNode's actions are never read (AB-H)")
    public var actions: Set<AXActionKind> = []

    /// The full count a virtualized container represents — spec §9's "3 of
    /// 500", the 500 half. `nil` for an ordinary node; a `List` sets it to
    /// `data.count` on its own emitted node regardless of how many rows are
    /// actually realized this frame (Task 7, `List.requestLayout`).
    ///
    /// **A normal declared field, on `role`/`label`'s footing — NOT
    /// `frame`/`children`/`isValid`'s.** Those three are `internal(set)`
    /// because `emitAXNode` overwrites them unconditionally from its own
    /// parameters, discarding whatever a declared value carried (see this
    /// type's own doc above). `logicalCount` is never touched by
    /// `emitAXNode` — it flows straight through from whatever the caller set,
    /// exactly as `role` and `label` do. Keeping it `public var` and on the
    /// public initializer is what lets an author of a *custom* virtualized
    /// element (not `List`) declare their own count the same way `List` does
    /// internally; making it `internal(set)` would block every caller outside
    /// this module from ever setting it, which is the wrong shape for data
    /// nobody but the declarer can supply.
    public var logicalCount: Int?

    /// The declarations plan task 12 part 2 added (`IX-V`…`IX-Y`): child
    /// behaviour, hidden, hint, identifier, added and removed traits, and named
    /// actions' names — **in one optional reference box** (`AXDeclarations`), so
    /// `AXNode` and `Handlers`, which holds one inline, grow by one pointer
    /// (spec §4; `IX-N`'s Windows stack budget; pinned by
    /// `theNewDeclarationsCostHandlersAtMostOnePointer`). Copied on write;
    /// `nil` and a box holding the defaults compare equal, so a declaration
    /// written back to its default leaves `isEmpty` true.
    var declarations: AXDeclarations {
        get { declarationsBox?.value ?? AXDeclarations() }
        set {
            if newValue == AXDeclarations() {
                declarationsBox = nil
            } else if declarationsBox != nil, isKnownUniquelyReferenced(&declarationsBox) {
                declarationsBox.required.value = newValue
            } else {
                declarationsBox = AXDeclarationsBox(newValue)
            }
        }
    }
    private var declarationsBox: AXDeclarationsBox?

    /// A realized row's index in its virtualized container's logical sequence —
    /// spec §9's "3 of 500", the 3 half (ruling AB-L).
    ///
    /// **A hint, never a declaration, and internal.** `List` sets it on each row
    /// it realizes, and only while a client is active and its window is bounded
    /// (AB-X). `Frame.registerHandlers` strips it before `isEmpty`'s gate, so a
    /// row hint never emits into `Frame.axNodes` and never writes a `$ax` slot
    /// (AB-U); it reaches a client only through the frame's accessibility
    /// record, where `AccessibilityTreeBuilder` maps it to `.row`. Not on the
    /// public initializer and not `public`, so a third-party virtualized
    /// container cannot publish row indices (AB-Q item 10).
    var logicalIndex: Int?

    /// **A selection hint, not a declaration** (ruling `DD-U` item 4): set on a
    /// selected `List(selection:)` row, published as
    /// `AccessibilityNode.isSelected`. Stripped by `Frame.registerHandlers`
    /// before `isEmpty`'s gate exactly as `logicalIndex` is (`AB-L`), so a
    /// selected row writes neither `Frame.axNodes` nor a `$ax` slot (`AB-U`) —
    /// retention and `TB-AH` do not move. Internal, like `logicalIndex`; a
    /// `Picker` option declares the public `.selected` trait instead.
    var selectionHint = false

    /// Whether this element's `onClick` is a selectable `List` row's selection
    /// click, which also runs when the press landed on a descendant whose arena
    /// holds a multi-click tap (G39, `DD-AJ`: `Window.owedRowSelection`). Here
    /// beside `selectionHint`, a Bool in `Handlers`' existing `axNode`, so
    /// `Handlers`' stored layout (`IX-N`) does not grow. Stripped by
    /// `Frame.registerHandlers` as `selectionHint` is: no `axNodes`, no `$ax`.
    var isSelectableRow = false

    /// The four Bool role hints below (`menuButtonHint`, `popUpButtonHint`, `popoverHint`, `colorWellHint`) packed into one
    /// byte, so the outline hint (`OG-F`) fits `AXNode`'s pinned size (121) and `Handlers`' exact 480. Internal.
    private var boolHints: UInt8 = 0

    /// **A role hint, not a declaration** (menus, ruling `MN-H` item 2): set by
    /// `Menu`'s pull-down button, published as `.menuButton` (SwiftUI's
    /// `AXMenuButton`, arm M1) where the node would otherwise be a `.button`.
    /// Stripped by `Frame.registerHandlers` before `isEmpty`'s gate exactly as
    /// `selectionHint` is, so it writes neither `Frame.axNodes` nor a `$ax`
    /// slot (`AB-U`). Internal.
    var menuButtonHint: Bool {
        get { boolHints & 1 != 0 }
        set { if newValue { boolHints |= 1 } else { boolHints &= ~1 } }
    }

    /// **A role hint, not a declaration** (platform services, ruling `SV-S`,
    /// `SV-P` item 5): set by a menu `Picker`'s pull-down button, published as
    /// `.popUpButton` (SwiftUI's `AXPopUpButton`, arms `P0`–`P3`) where the
    /// node would otherwise be a `.button`. Stripped by
    /// `Frame.registerHandlers` exactly as `menuButtonHint` is. Internal.
    var popUpButtonHint: Bool {
        get { boolHints & 2 != 0 }
        set { if newValue { boolHints |= 2 } else { boolHints &= ~2 } }
    }

    /// **A role hint, not a declaration** (menus, popovers and tooltips,
    /// ruling `MN-O`): set by a popover's chrome, published as `.popover`
    /// (SwiftUI's `AXPopover`, arm P2). Stripped by `Frame.registerHandlers`
    /// before `isEmpty`'s gate as `menuButtonHint` is, so the chrome writes
    /// neither `Frame.axNodes` nor a `$ax` slot (`AB-U`); it still makes the
    /// chrome's record, as a selection hint does. Internal.
    var popoverHint: Bool {
        get { boolHints & 4 != 0 }
        set { if newValue { boolHints |= 4 } else { boolHints &= ~4 } }
    }

    /// **A role hint, not a declaration** (C10, ruling `LK-G`, `LK-C` item 7):
    /// set by a `ColorPicker`'s well, published as `.colorWell` (SwiftUI's
    /// `AXColorWell`, probe `C1`) where the node would otherwise be a
    /// `.button`. Stripped by `Frame.registerHandlers` exactly as
    /// `popUpButtonHint` is. Internal.
    var colorWellHint: Bool {
        get { boolHints & 8 != 0 }
        set { if newValue { boolHints |= 8 } else { boolHints &= ~8 } }
    }

    /// **A role hint, not a declaration** (C10 lane 2, rulings `LK-G`,
    /// `LK-E` item 5, `LK-V` item 6): set by a `ProgressView`'s indicator,
    /// published as `.progressIndicator` (determinate, probe `V7`) or
    /// `.busyIndicator` (indeterminate, `V8`) where the node would otherwise be
    /// a `.group`. Stripped by `Frame.registerHandlers` exactly as
    /// `popoverHint` is, and like it makes the indicator's record. Internal.
    var roleHint: AXRoleHint?

    /// **An outline hint, not a declaration** (hierarchical lists, ruling `OG-F`): set on an outline `List`'s own node
    /// (`.list`) and on each of its realised rows (the row's disclosure level and whether it is a group, open or
    /// closed), so a client reads the row's `AXDisclosureLevel`/`AXDisclosing` and a tree reads its `TREE_ITEM`'s level
    /// and `expanded`. **Packed in three bytes** (`AXOutlineHint`) so `AXNode` and `Handlers` stay under their pinned
    /// sizes (declared after `roleHint`, in the bytes the packed Bool hints freed; alignment 1, so no padding). Stripped by
    /// `Frame.registerHandlers` as the other hints are, so it writes neither `Frame.axNodes` nor a `$ax` slot (`AB-U`).
    /// The disclosed-by row is not stored: the builder derives it from the levels of the realised
    /// rows in order. Internal.
    var outlineHint: AXOutlineHint?

    /// The resolved bounds, absolute to the root — meaningless, and fixed at
    /// zero, until `emitAXNode` fills it in from `prepaint`'s own resolved
    /// geometry. Settable only from inside this module; see this type's own
    /// doc.
    public internal(set) var frame: Bounds<Pixels> = Bounds(
        origin: Point(x: .zero, y: .zero), size: Size(width: .zero, height: .zero))

    /// This node's children, in declaration order, by their own
    /// `GlobalElementID` — meant to let a consumer look each one up in
    /// `Frame.axNodes` to walk the tree, without this array duplicating the
    /// child records themselves. Settable only from inside this module.
    ///
    /// **In production this is ALWAYS `[]`, and no caller fills it in — a
    /// correction of what this doc used to say (Task 7's review).** The
    /// earlier wording read as though `emitAXNode` populates this from real
    /// child ids; it does not, because nothing ever hands it any. The one
    /// production caller, `Frame.registerHandlers` (reached from `Box`, `Stack` and
    /// `Text`'s `prepaint`), always passes `children: []` (see
    /// its own doc), and the reason is not an oversight left for `emitAXNode`
    /// to close: `ElementGroup.requestGroupLayout` hands a container a flat
    /// `[LayoutNodeID]` rather than a `GlobalElementID` per child, so a
    /// container has no ids to pass in the first place. Reconstructing order
    /// from `Frame.axNodes`' own keys does not work either — Task 5's review
    /// found it provably ambiguous: `GlobalElementID.child(of:at:name:)` is
    /// `name.map(PathComponent.named) ?? .positional(index)`, so the index is
    /// discarded whenever a name is given, and two containers with the same
    /// named children in opposite declaration orders produce an identical set
    /// of ids — there is no order left to recover. Closing this needs an
    /// `ElementGroup` associated-type change (an API that hands back ids
    /// alongside layout nodes), which is out of this milestone's scope; see
    /// `List`'s own type doc for the consequence this leaves for `List`
    /// specifically, and Task 7's report for the measurement (a production
    /// 500-row `List` emits exactly one `AXNode`, its own container, with
    /// zero row nodes and `children.count == 0`, whether or not the rows
    /// carry `onClick`).
    public internal(set) var children: [GlobalElementID] = []

    /// Whether this node was produced by the last **completed** frame —
    /// design spec §9's requirement that a handle an AX client still holds
    /// reports itself **invalid** once its element stops being produced,
    /// rather than vanishing or dangling. Meaningless, and fixed at `true`,
    /// on every value this type has carried until now: an `AXNode` fresh out
    /// of `Frame.axNodes` for the frame that emitted it was, by construction,
    /// just produced, and a declared value (`Handlers.axNode`, before
    /// emission) has no notion of validity yet either. `Frame.axNode(for:)`
    /// is the one reader that can make this `false` — a durable lookup,
    /// separate from `Frame.axNodes`, that resolves against
    /// `StateTable.isLive` rather than a second liveness notion of its own.
    /// See that method's own doc for the mechanism, and `AXNodeTests.swift`
    /// for the two-sided pin (a node still being produced reports valid; one
    /// that stopped reports invalid, without vanishing).
    ///
    /// **Not the same question as "is this node current right now", and the
    /// gap is a full frame, one-directional.** `StateTable.isLive` answers as
    /// of the last `sweep()`, which runs at the END of a frame
    /// (`Frame.render`) — so an element that vanishes *during* a frame (its
    /// `prepaint` simply does not run this time) still reads `isValid == true`
    /// for the whole of that frame, because nothing has swept yet to notice.
    /// The next frame's sweep is what flips it. This is a **read lag, not a
    /// wrong answer that self-corrects wrong**: it can only ever report valid
    /// one frame too long, never invalid too early, and it converges within
    /// one frame. See `Frame.axNode(for:)`'s own doc for the measured
    /// timeline and why this is documented rather than fixed.
    public internal(set) var isValid: Bool = true

    /// No `frame:`/`children:`/`isValid:` parameters, deliberately — see this
    /// type's own doc on why a caller cannot supply any of the three.
    /// `logicalCount` IS a parameter here, on `role`/`label`'s footing rather
    /// than theirs — see its own doc above.
    ///
    /// **`actions:` moved to a deprecated overload** (plan task 12 part 2,
    /// `IX-Y` item 4, `IX-AF` item 2): this initialiser never names the field,
    /// whose stored default is `[]`.
    public init(role: AXRole = .generic, label: String? = nil, value: String? = nil,
                traits: Set<AXTrait> = [], logicalCount: Int? = nil) {
        self.role = role
        self.label = label
        self.value = value
        self.traits = traits
        self.logicalCount = logicalCount
    }

    /// The pre-`IX-Y` spelling. **`actions:` has no default** (`IX-AF` item 2):
    /// with one, `AXNode(role:label:)` would be ambiguous between the two
    /// initialisers.
    @available(*, deprecated, message: "declare an action with accessibilityAction(_:) or accessibilityAdjustableAction(_:); AXNode's actions are never read (AB-H)")
    public init(role: AXRole = .generic, label: String? = nil, value: String? = nil,
                traits: Set<AXTrait> = [], actions: Set<AXActionKind>,
                logicalCount: Int? = nil) {
        self.init(role: role, label: label, value: value, traits: traits, logicalCount: logicalCount)
        self.actions = actions
    }

    /// Whether this is the value an element gets by declaring nothing —
    /// `Handlers`' own "empty means not a hit target" rule, one type over. A
    /// `Box` whose `handlers.axNode` is still this value emits no `AXNode` at
    /// all; see `Frame.registerHandlers`.
    ///
    /// **Safe to compare as a whole value BECAUSE `frame`/`children`/`isValid`
    /// cannot vary on a declared value** — `internal(set)` is what makes that
    /// true rather than this property scoping itself to the six declarable
    /// fields by hand. A resolved value read back out of `Frame.axNodes` or
    /// `Frame.axNode(for:)` is never checked with this — `Frame.registerHandlers` calls
    /// it only on the declared `handlers.axNode`, before emission.
    public var isEmpty: Bool { self == AXNode() }

    /// A control's own node under what its author declared (`DA-C`): `role` while still
    /// `.generic`, `label` and `value` while `nil`. Declarations (identifier, hint, child
    /// behaviour) are kept and never make the control lose its role or text.
    mutating func fillControl(role: AXRole, label: String?, value: String?) {
        if self.role == .generic { self.role = role }
        if self.label == nil { self.label = label }
        if self.value == nil { self.value = value }
    }
}

/// The declarations `AXNode` keeps behind one pointer (plan task 12 part 2,
/// spec §4). Every field counts toward `AXNode.isEmpty`, so writing any of them
/// declares a node and writes one `$ax` slot, as `accessibilityLabel` does
/// (AB-U, `IX-AF` item 3).
struct AXDeclarations: Equatable {
    /// `accessibilityElement(children:)` (`IX-V`).
    var childBehavior: AccessibilityChildBehavior?
    /// `accessibilityHidden(true)` (`IX-W` item 1): `false` is "not declared",
    /// so a later `(false)` on the same element undoes an earlier `(true)` (H4).
    var isHidden = false
    /// `accessibilityHint(_:)` (`IX-W` item 2).
    var hint: String?
    /// `accessibilityIdentifier(_:)` (`IX-W` item 2).
    var identifier: String?
    /// A fallback identifier a control derives for a node it publishes (a `Picker`
    /// segment's `<picker>.<tag>`, `SE-A`): used only when neither the node, a
    /// folded descendant nor a distributing ancestor supplied one.
    var derivedIdentifier: String?
    /// `accessibilityAddTraits(_:)`/`accessibilityRemoveTraits(_:)` (`IX-X`):
    /// a later write of the same trait to the other set moves it.
    var addedTraits: AccessibilityTraits = []
    var removedTraits: AccessibilityTraits = []
    /// `accessibilityAction(named:_:)`'s names, later-written first (A6).
    var actionNames: [String] = []

    /// The added traits less the removed ones.
    var traits: AccessibilityTraits { addedTraits.subtracting(removedTraits) }
}

/// `AXDeclarations`' reference box: a final class holding the struct, copied on
/// write by `AXNode.declarations`' setter.
final class AXDeclarationsBox: Equatable {
    var value: AXDeclarations
    init(_ value: AXDeclarations) { self.value = value }
    static func == (lhs: AXDeclarationsBox, rhs: AXDeclarationsBox) -> Bool { lhs.value == rhs.value }
}

/// Which role hint a node publishes through `AXNode.roleHint`: one of the two progress roles of a `ProgressView`'s
/// indicator (`LK-G`), or a `DisclosureGroup`'s label row (`OG-F`: published as `.disclosureTriangle` where the node
/// would otherwise be a `.button`, its value `"1"` expanded and `"0"` collapsed). **One field for both, deliberately:**
/// a seventh `Bool` on `AXNode` grew it past `theNewDeclarationsCostHandlersAtMostOnePointer`'s 121 bytes, and the
/// optional enum costs nothing. Stripped by `Frame.registerHandlers` as the other role hints are.
enum AXRoleHint: Equatable, Sendable {
    case determinate, busy
    /// A `DisclosureGroup`'s label row.
    case disclosureTriangle
    /// A split view's divider (`HS-K`): published as `.splitter` where the node would otherwise be a group, its value, range,
    /// orientation and enabled state read from its `SplitterAccessibility` handler at build time.
    case splitter
    /// A sheet's panel (`SV-BA`): published as `.sheet` where the node would otherwise be a group.
    case sheet
}

/// An outline list's accessibility hint (`OG-F`): packed into three bytes (`AXNode.outlineHint`).
struct AXOutlineHint: Equatable, Sendable {
    /// What the hinted node is in the outline.
    enum State: UInt8, Sendable {
        /// The outline `List`'s own node: a tree rather than a table.
        case list
        /// A row with no children to disclose.
        case leaf
        /// A group row, collapsed.
        case collapsed
        /// A group row, expanded.
        case expanded
    }

    /// The disclosure level of a row (0 for a root); 0 for the list. Stored as two bytes so the hint's alignment is 1 and
    /// it fits the bytes between the Bool hints without padding.
    private var levelHigh: UInt8
    private var levelLow: UInt8
    var state: State

    var level: Int { Int(levelHigh) << 8 | Int(levelLow) }

    init(level: Int, state: State) {
        let clamped = UInt16(clamping: level)
        self.levelHigh = UInt8(clamped >> 8)
        self.levelLow = UInt8(clamped & 0xFF)
        self.state = state
    }
}
