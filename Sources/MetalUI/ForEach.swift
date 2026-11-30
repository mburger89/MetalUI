import MetalUICore
import MetalUILayout

/// SwiftUI's `ForEach`: one group of elements per item of an identified
/// collection (plan task 10, part 1, ruling `DD-B`).
///
/// ```swift
/// Column { ForEach(people) { person in Text(person.name) } }        // Identifiable
/// Column { ForEach(names, id: \.self) { name in Text(name) } }      // a key path
/// HStack { ForEach(0..<3) { i in Color.red } }                      // a range
/// ```
///
/// **One structural slot, one identity level per element.** The whole `ForEach`
/// takes ONE index of its container's cursor space, as a `for` loop's
/// `ArrayGroup` does (`ID-B`; probe F9: the trailing sibling keeps its state
/// when the `ForEach` shrinks). Under that slot each element is a scope NAMED by
/// its id — `String(describing: element[keyPath: id])` — under which the
/// element's content numbers from 0, the shape a `GridRow` and an `.id()` group
/// already have. So an element's `@State` follows its id through a reorder (F1)
/// and a middle removal (F6), stays with the position when the ids are indices
/// (F5), and is scoped to its `ForEach`: an id moved into another `ForEach` is
/// a new element (F10). An element of two members is one scope (F8).
///
/// **An element the `ForEach` stops producing is reset** (`DD-C`): the
/// `ForEach` notes its slot (`StateTable.noteLoop`), and the sweep resets every
/// element scope the slot held last frame and produced nowhere this frame —
/// `$focus`/`$ax` excepted — so an element that returns starts fresh (F2, F3,
/// F8). A `for` loop resets by the same rule. A `List` inside a SURVIVING
/// element keeps `TB-AH`'s retention for its rows (which are not the loop's
/// children).
///
/// **Duplicate ids: only the first element is produced** (F7, `DD-B` item 5),
/// where "duplicate" means equal in **value** (`FI-A`, SwiftUI's rule: probe
/// `swiftui-foreach-hashable-identity.swift` H1–H3). Ids that print alike and
/// differ in value are two elements with separate `@State`: for an id type whose
/// `String(describing:)` is not injective (a custom struct, an enum, an
/// `AnyHashable`) each element's scope also carries the id's value
/// (`IdentityKey`, `FI-B`); `Int`, `String`, `UUID` and the other
/// `DescriptionInjectiveID` types mint today's description-only names. A
/// floating-point id keeps a name dedupe so a NaN is produced once (`FI-K`).
/// **Divergence 79 is retired** (record §95). A `List`'s rows still carry the
/// description collision (its type doc; divergence 255, `FI-I`).
///
/// **The content closure runs during layout, once per produced element per
/// frame**, and what it built is threaded to prepaint and paint in the group
/// layout — never re-run, never stored on `self` (the rebuilt-between-phases
/// hazard `EitherGroup.mismatch` documents).
///
/// **Two entry points, sharing one production** (`produceElements`): the
/// untyped `requestGroupLayout` for a legacy container, and the typed
/// `requestProposalGroupLayout` when the content is proposal content. Only the
/// content registration and the `noteLoop` call are written twice, so each
/// entry's `noteLoop` is pinned on its own (mutations M1b and M1f).
///
/// **Over a binding** (part 2, `DD-AA`): `ForEach($items) { $item in … }` —
/// see `init(_:content:)` over a `Binding<C>` below.
public struct ForEach<Data: RandomAccessCollection, ID: Hashable, Content: ElementGroup>: ElementGroup {
    /// The collection, iterated in order each frame.
    public var data: Data
    /// Builds the content for one element of `data`.
    public var content: (Data.Element) -> Content

    /// The key path each element's id is read through (`\.id`, `\.self`, …).
    let idKeyPath: KeyPath<Data.Element, ID>

    /// A `ForEach` over `data`, each element identified by `id`.
    public init(_ data: Data, id: KeyPath<Data.Element, ID>,
                @ElementBuilder content: @escaping (Data.Element) -> Content) {
        self.data = data
        self.idKeyPath = id
        self.content = content
    }

    /// What each produced element built, threaded to prepaint and paint.
    public struct Layout {
        var members: [Member]
    }

    /// One produced element: the content its closure returned (mutated by its
    /// phases, so stored back) and that content's own group layout.
    struct Member {
        var content: Content
        var layout: Content.GroupLayout
        /// The element's scope, the unit it fades as by default (`XF-H`).
        let scope: GlobalElementID
        /// The element's id and layout nodes, kept only when a position scroller tracks it (`SP-B`).
        var target: (key: AnyHashable, nodes: [LayoutNodeID])?
    }

    /// The production both entries share: the slot, the per-frame dedupe (by
    /// value; by name only for a floating-point id, `FI-K`), each element's named scope and its
    /// `noteNamed`, and the content closure — with `register` laying out one
    /// element's content under its scope. Returns the slot and the extent for
    /// the caller's own `noteLoop`.
    private func produceElements<Node>(
        under parent: GlobalElementID?, at cursor: inout Int, pass: inout LayoutPass,
        layoutNode: (Node) -> LayoutNodeID,
        register: (inout Content, GlobalElementID, inout LayoutPass) -> ([Node], Content.GroupLayout)
    ) -> (slot: GlobalElementID, extent: Int, nodes: [Node], layout: Layout) {
        let slot = GlobalElementID(component: .positional(cursor), parent: parent)
        cursor += 1
        var seenIDs = Set<ID>()
        seenIDs.reserveCapacity(data.count)  // `PA-G`: sized, never a different name or key
        // `FI-B`: an id type whose description is not injective carries its
        // value in the component; `FI-K`: a floating-point id keeps the name
        // dedupe, since a NaN is unequal to itself. One metatype test each, per build.
        let needsKey = !(ID.self is DescriptionInjectiveID.Type)
        let dedupesNames = ID.self is any BinaryFloatingPoint.Type
        var seenNames = Set<String>()
        if dedupesNames { seenNames.reserveCapacity(data.count) }
        var offset = 0
        var nodes: [Node] = []
        nodes.reserveCapacity(data.count)  // `PA-G`: a child usually yields at least one node; a bound, not a promise
        var members: [Member] = []
        members.reserveCapacity(data.count)
        // `DD-K`: typed keys only while a `scrollTo` is pending — one flag read
        // per `ForEach` otherwise.
        let notesKeys = pass.frame.notesScrollKeys
        let notesTargets = pass.frame.notesScrollTargets   // `SP-B`
        var targeted = 0
        for element in data {
            let key = element[keyPath: idKeyPath]
            let name = String(describing: key)
            // `DD-B` item 5 (F7): a later element whose id, by value, already
            // appeared is not produced. Equal descriptions of unequal values are
            // both produced (`FI-A`, divergence 79 retired); only a
            // floating-point id also dedupes by name (`FI-K`).
            guard seenIDs.insert(key).inserted else { continue }
            if dedupesNames, !seenNames.insert(name).inserted { continue }
            let scope = GlobalElementID.child(
                of: slot, at: offset,
                name: ElementID(name: name, key: needsKey ? IdentityKey(AnyHashable(key)) : nil))
            pass.frame.stateTable.noteNamed(scope, at: offset)  // `ID-R`, the scope's own copy
            pass.frame.animationStore.transitions.noteLoopElement(scope, of: slot)  // `AN-AE`
            if notesKeys { pass.frame.noteScrollKey(scope, AnyHashable(key)) }
            offset += 1
            let marked = notesTargets ? pass.frame.scrollTargetForEachs : 0   // `SP-Q`
            var built = content(element)
            let (childNodes, childLayout) = register(&built, scope, &pass)
            nodes.append(contentsOf: childNodes)
            // An element whose content is itself a `ForEach` is not a target, the inner elements are (probe `TD4e`).
            let isTarget = notesTargets && pass.frame.scrollTargetForEachs == marked
            if isTarget { targeted += 1 }
            members.append(Member(content: built, layout: childLayout, scope: scope,
                                  target: isTarget ? (AnyHashable(key), childNodes.map(layoutNode)) : nil))
        }
        if targeted > 0 { pass.frame.scrollTargetForEachs &+= 1 }
        pass.frame.forEachIdentityWork.elements += offset  // `FI-B`, counted per element
        if needsKey { pass.frame.forEachIdentityWork.keyed += offset }
        return (slot, offset, nodes, Layout(members: members))
    }

    /// The union of `nodes`' bounds, `nil` for an element that registered none.
    static func union(of nodes: [LayoutNodeID], pass: PrepaintPass) -> Bounds<Pixels>? {
        guard let first = nodes.first else { return nil }
        var minX = pass.bounds(of: first).origin.x.value, minY = pass.bounds(of: first).origin.y.value
        var maxX = minX, maxY = minY
        for node in nodes {
            let b = pass.bounds(of: node)
            minX = min(minX, b.origin.x.value); minY = min(minY, b.origin.y.value)
            maxX = max(maxX, b.origin.x.value + b.size.width.value)
            maxY = max(maxY, b.origin.y.value + b.size.height.value)
        }
        return Bounds(origin: Point(x: Pixels(minX), y: Pixels(minY)),
                      size: Size(width: Pixels(maxX - minX), height: Pixels(maxY - minY)))
    }

    public mutating func requestGroupLayout(under parent: GlobalElementID?,
                                            at cursor: inout Int,
                                            pass: inout LayoutPass) -> ([LayoutNodeID], Layout) {
        let produced = produceElements(under: parent, at: &cursor, pass: &pass, layoutNode: { $0 }) { built, scope, pass in
            var inner = 0
            return built.requestGroupLayout(under: scope, at: &inner, pass: &pass)
        }
        pass.frame.stateTable.noteLoop(produced.slot, extent: produced.extent)  // `DD-C`
        pass.frame.animationStore.transitions.noteLoop(produced.slot, animation: pass.frame.conditionalAnimation)  // `AN-AE`
        return (produced.nodes, produced.layout)
    }

    public mutating func prepaintGroup(layout: inout Layout,
                                       pass: inout PrepaintPass) -> [Content.GroupPrepaint] {
        var prepaints: [Content.GroupPrepaint] = []
        prepaints.reserveCapacity(layout.members.count)
        for index in layout.members.indices {
            var member = layout.members[index]
            if let target = member.target, !pass.frame.allElided(target.nodes), let bounds = Self.union(of: target.nodes, pass: pass) {
                pass.frame.noteScrollTarget(target.key, bounds: bounds)   // `SP-B`
            }
            prepaints.append(member.content.prepaintGroup(layout: &member.layout, pass: &pass))
            layout.members[index] = member
        }
        return prepaints
    }

    public mutating func paintGroup(layout: inout Layout,
                                    prepaint: inout [Content.GroupPrepaint],
                                    pass: inout PaintPass) {
        for index in layout.members.indices {
            var member = layout.members[index]
            let mark = pass.frame.beginConditionalUnit(member.scope)   // `XF-H`
            member.content.paintGroup(layout: &member.layout, prepaint: &prepaint[index], pass: &pass)
            pass.frame.endConditionalUnit(member.scope, mark)
            layout.members[index] = member
        }
    }
}

extension ForEach where ID == Data.Element.ID, Data.Element: Identifiable {
    /// A `ForEach` over `Identifiable` data, each element identified by its `id`.
    public init(_ data: Data, @ElementBuilder content: @escaping (Data.Element) -> Content) {
        self.init(data, id: \.id, content: content)
    }
}

extension ForEach where Data == Range<Int>, ID == Int {
    /// A `ForEach` over a constant range, each element identified by its index.
    public init(_ data: Range<Int>, @ElementBuilder content: @escaping (Int) -> Content) {
        self.init(data, id: \.self, content: content)
    }
}

extension ForEach: ProposalElementGroup where Content: ProposalElementGroup {
    /// The typed entry: `produceElements` with the typed registration, and its
    /// own `noteLoop` (pinned by
    /// `aForEachInsideAProposalStackPlacesEveryElementAndResetsItsDroppedTail`,
    /// mutation M1f).
    public mutating func requestProposalGroupLayout(under parent: GlobalElementID?,
                                                    at cursor: inout Int,
                                                    pass: inout LayoutPass) -> ([ProposalNodeID], Layout) {
        let produced = produceElements(under: parent, at: &cursor, pass: &pass, layoutNode: \.layoutNodeID) { built, scope, pass in
            var inner = 0
            return built.requestProposalGroupLayout(under: scope, at: &inner, pass: &pass)
        }
        pass.frame.stateTable.noteLoop(produced.slot, extent: produced.extent)  // `DD-C`, the copy's own
        pass.frame.animationStore.transitions.noteLoop(produced.slot, animation: pass.frame.conditionalAnimation)  // `AN-AE`, the copy's own
        return (produced.nodes, produced.layout)
    }
}

extension ForEach {
    /// A `ForEach` over a binding to a collection, handing each element a
    /// binding to itself — SwiftUI's `ForEach($items) { $item in … }` (ruling
    /// `DD-AA`).
    ///
    /// Each element keeps `DD-B`'s identity (its `id`, one named scope under
    /// the `ForEach`'s slot) and receives a `Binding<C.Element>` that reads and
    /// writes `data.wrappedValue[index]` at call time. **A binding kept past a
    /// change of the collection** — a handler captured last frame — checks that
    /// the element at its index still carries its id: if not, a write is
    /// dropped and a read returns the last value it read. SwiftUI's answer for a
    /// stale element binding is unprobed, so that rule is MetalUI's own
    /// (`DD-AA`; no divergence is claimed).
    ///
    /// The collection is read once, here, when the `ForEach` is built — in a
    /// body, during layout — to make one slot per element.
    public init<C: MutableCollection & RandomAccessCollection>(
        _ data: Binding<C>, @ElementBuilder content: @escaping (Binding<C.Element>) -> Content)
        where C.Element: Identifiable, ID == C.Element.ID, Data == [ForEachBindingSlot<C>] {
        let collection = data.wrappedValue
        let slots = collection.indices.map { index in
            ForEachBindingSlot<C>(index: index, id: collection[index].id,
                                  last: ForEachBindingSlot<C>.LastRead(collection[index]))
        }
        self.init(slots, id: \.id) { slot in content(slot.binding(through: data)) }
    }
}

/// One element of a ``ForEach`` over a binding: its index, its id and the last
/// value its binding read (ruling `DD-AA`). Opaque outside the framework.
public struct ForEachBindingSlot<C: MutableCollection & RandomAccessCollection> where C.Element: Identifiable {
    let index: C.Index
    let id: C.Element.ID
    let last: LastRead

    /// The last value an element binding read — returned once its index holds
    /// another element.
    final class LastRead {
        var value: C.Element
        init(_ value: C.Element) { self.value = value }
    }

    /// The element's binding: live while `index` still holds `id`, stale after.
    @MainActor
    func binding(through data: Binding<C>) -> Binding<C.Element> {
        let index = self.index, id = self.id, last = self.last
        func current(_ collection: C) -> C.Element? {
            guard collection.indices.contains(index) else { return nil }
            let element = collection[index]
            return element.id == id ? element : nil
        }
        return Binding(get: {
            if let element = current(data.wrappedValue) { last.value = element }
            return last.value
        }, set: { newValue in
            var collection = data.wrappedValue
            guard current(collection) != nil else { return }
            collection[index] = newValue
            last.value = newValue
            data.wrappedValue = collection
        })
    }
}
