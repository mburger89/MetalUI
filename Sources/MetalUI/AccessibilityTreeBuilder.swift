import MetalUICore
import MetalUIPlatform

/// One build's answer: the tree, and what `Window` keeps beside it to dispatch
/// a request (plan task 12 part 2, lane 2, spec §5–§6).
struct AccessibilityBuild {
    var tree: AccessibilityTree
    /// Where a press (or an adjustment) on a published node that has no handler
    /// of its own goes, first entry first: a combined node's interactive
    /// descendants in tree order (`IX-V` item 2), and a child a plain
    /// container distributed its declared action to → that container (`IX-Y`
    /// item 1, arm A5).
    var redirects: [GlobalElementID: [GlobalElementID]] = [:]
    /// What each published custom action runs, index for index with the node's
    /// `AccessibilityNode.customActions`.
    var customActions: [GlobalElementID: [AccessibilityCustomActionTarget]] = [:]
    /// Whether the tree was built under modal isolation (`IX-X` item 3): a
    /// request naming an id it does not contain is then refused (`IX-Z` item 3).
    var isolatedOut = false
}

/// What one published custom action runs (`IX-Y` item 2, `IX-V` item 2).
enum AccessibilityCustomActionTarget: Equatable {
    /// The node's own `AccessibilityNamedAction` handler, with this name.
    case named(String)
    /// A combined node's interactive descendant's press.
    case press(GlobalElementID)
}

/// Builds the `AccessibilityTree` a window publishes from one frame's records
/// (spec `docs/superpowers/specs/2026-09-15-accessibility-bridge-design.md`,
/// lanes 1 and 3; plan task 12 part 2, spec `2026-09-29-accessibility-design.md`
/// §5). Called by `Window` once per drawn frame, and only while a client is
/// active (ruling AB-B).
///
/// **The steps, in order.** Collect one record per id (AB-O); parent each by
/// the nearest recorded ancestor in its portal (AB-C, AB-V); **isolate** a
/// modal subtree (`IX-X` item 3); derive actions from live handlers (AB-H,
/// `IX-Y`, `IX-Z`); then: **A** distribute a plain container's or wrapper's
/// label, value, hint, identifier, header and selected traits and declared
/// action to its children (AB-T, `IX-W`, `IX-X`, `IX-Y`), dropping an
/// `.ignore` element's children (`IX-V`); **B** resolve each node's text, label
/// and value by SwiftUI's static-text rules (AB-F, AB-G); **C** fold a button's
/// non-interactive descendants into its label and value (AB-G); **`.combine`**
/// each combining element, innermost first (`IX-V` item 2); finally map roles
/// and traits (AB-F, AB-L, `IX-X`) and copy geometry.
@MainActor
enum AccessibilityTreeBuilder {
    /// The tree alone — every caller but `Window`, which keeps the rest of
    /// `buildResult`'s answer to dispatch a request.
    static func build(emissions: [AXEmission],
                      focused: GlobalElementID?,
                      hitboxes: [Hitbox],
                      pressOnly: [GlobalElementID: @MainActor () -> Void] = [:],
                      focusRegistry: FocusRegistry,
                      menus: Set<GlobalElementID> = []) -> AccessibilityTree {
        buildResult(emissions: emissions, focused: focused, hitboxes: hitboxes, pressOnly: pressOnly,
                    focusRegistry: focusRegistry, menus: menus).tree
    }

    /// The text input target a client's write reaches (`AB-AI`): not a terminal's or a `CodeView`'s.
    private static func editableTarget(_ id: GlobalElementID, _ focusRegistry: FocusRegistry) -> TextInputTarget? {
        focusRegistry.textTarget(for: id).flatMap { $0.external == nil && $0.codeSession == nil ? $0 : nil }
    }

    static func buildResult(emissions: [AXEmission],
                            focused: GlobalElementID?,
                            hitboxes: [Hitbox],
                            pressOnly: [GlobalElementID: @MainActor () -> Void] = [:],
                            focusRegistry: FocusRegistry,
                            menus: Set<GlobalElementID> = [],
                            selection: (GlobalElementID, TextInputTarget, String) -> AccessibilityTextSelection? = { _, _, _ in nil }
    ) -> AccessibilityBuild {
        // 1. Collect. One record per id, at its first position with its last
        //    content (AB-O): two siblings given the same `.id(_:)` mint one
        //    `GlobalElementID`, and publishing it twice would give one element
        //    two places. **No area filter**: a zero-height labelled node is a
        //    real node (arm R6), and hidden content never recorded.
        var order: [GlobalElementID] = []
        var records: [GlobalElementID: AXEmission] = [:]
        order.reserveCapacity(emissions.count)
        var handsIdentifierDown = false
        for record in emissions where records.updateValue(record, forKey: record.id) == nil {
            order.append(record.id)
            if Self.handsIdentifierDown(record) { handsIdentifierDown = true }
        }
        // 1b. A scroller's own place for an identifier (`CI-A`, probe `swiftui-container-identifier.swift` `W1`..`W6`): only
        //     when a plain container declared one, so an app with none pays nothing.
        var pressable = Set<GlobalElementID>()
        var scrollerUnderDistributor = false
        for hitbox in hitboxes {
            if hitbox.handlers.onClick != nil { pressable.insert(hitbox.id) }
            // `DA-D`: is a scroller with no node of its own below a container that hands an identifier down? Read in the
            // loop that already walks the hitboxes, and only when such a container exists, so no other app pays for it.
            if handsIdentifierDown, !scrollerUnderDistributor, hitbox.scroll != nil,
               hitbox.scrollContent.width.value > 0 || hitbox.scrollContent.height.value > 0, records[hitbox.id] == nil {
                scrollerUnderDistributor = Self.hasDistributorAbove(hitbox.id, records)
            }
        }
        var standIns = Set<GlobalElementID>()
        if scrollerUnderDistributor {
            standIns = Self.addScrollerStandIns(hitboxes: hitboxes, order: &order, records: &records)
        }

        // 2. Parent. The nearest `GlobalElementID.parent` ancestor that recorded
        //    AND shares the record's portal (AB-C, AB-V); none makes a root. A
        //    second pass over `order`, so a parent recorded after its child
        //    still adopts it, and children land in record order — declaration
        //    order, which the ids alone cannot recover (TB-M).
        var roots: [GlobalElementID] = []
        var children: [GlobalElementID: [GlobalElementID]] = [:]
        for id in order {
            let record = records[required: id]
            let portal = record.portal
            // A record made inside a content list's row (`OG-F`) is parented by an ancestor that recorded inside the
            // SAME row, else by the row itself: a unit's content ids do not hang under the row's id.
            let adopter = record.adopter.flatMap { records[$0]?.portal == portal ? $0 : nil }
            var ancestor = id.parent
            while let candidate = ancestor,
                  records[candidate]?.portal != portal || (adopter != nil && records[candidate]?.adopter != record.adopter) {
                ancestor = candidate.parent
            }
            if let parent = ancestor ?? adopter {
                children[parent, default: []].append(id)
            } else {
                roots.append(id)
            }
        }

        // Modal isolation (`IX-X` item 3; SwiftUI M1–M3): a record declaring
        // `.isModal` — the one with the greatest `(layer, order)` of several —
        // is the only root, and everything outside its subtree is dropped.
        var result = AccessibilityBuild(tree: .empty)
        let modal = order.enumerated()
            .filter { records[required: $0.element].declared.declarations.traits.contains(.isModal) }
            .max { (records[required: $0.element].geometry.layer, $0.offset) < (records[required: $1.element].geometry.layer, $1.offset) }?
            .element
        if let modal {
            result.isolatedOut = true
            var kept = Set<GlobalElementID>()
            var pending = [modal]
            while let next = pending.popLast() {
                guard kept.insert(next).inserted else { continue }
                pending.append(contentsOf: children[next] ?? [])
            }
            roots = [modal]
            order = order.filter(kept.contains)
        }

        // 3. Actions are derived from live handlers, never declared (AB-H). A
        //    press is advertised where a click would find a handler — the
        //    frame's hitboxes — and, since plan task 12 part 2, where only
        //    `allowsHitTesting(false)` kept one from finding it (`IX-Z` item 1,
        //    arm B6), and where `accessibilityAction(_:)` registered one
        //    (`IX-Y` item 1, A1 — behind the one disabled gate, A7). Focus
        //    eligibility is the registry's, not a declaration (AB-J). A named
        //    action publishes its names only while its handler is registered.
        pressable.formUnion(pressOnly.keys)
        let adjustment = ObjectIdentifier(AccessibilityAdjustment.self)
        let defaultAction = ObjectIdentifier(AccessibilityDefaultAction.self)
        let namedAction = ObjectIdentifier(AccessibilityNamedAction.self)
        let disclosure = ObjectIdentifier(AccessibilityDisclosure.self)
        let splitter = ObjectIdentifier(SplitterAccessibility.self)
        var splitters: [GlobalElementID: SplitterAccessibility.Answer] = [:]
        var state: [GlobalElementID: Resolving] = [:]
        state.reserveCapacity(order.count)
        for (position, id) in order.enumerated() {
            let record = records[required: id]
            let declarations = record.declared.declarations
            var actions: AccessibilityActions = []
            if pressable.contains(id) || focusRegistry.actionHandler(for: id, type: defaultAction) != nil {
                actions.insert(.press)
            }
            if focusRegistry.actionHandler(for: id, type: adjustment) != nil {
                actions.formUnion([.increment, .decrement])
            }
            // A context menu a client may open (menus, `MN-G` item 2): from the
            // frame's declared menus, not a hitbox — still advertised under
            // `allowsHitTesting(false)` (`MN-U`) — and, as every action, not by
            // a disabled node.
            if menus.contains(id), record.isEnabled {
                actions.insert(.showMenu)
            }
            // An outline group row expands or collapses through its own handler (`OG-F`); a disabled list
            // registered none.
            if let outline = record.declared.outlineHint, outline.state == .collapsed || outline.state == .expanded,
               focusRegistry.actionHandler(for: id, type: disclosure) != nil {
                actions.insert(outline.state == .collapsed ? .expand : .collapse)
            }
            // An editable field or editor (`AB-AI`): its registered text input target (a disabled one registers none). Not
            // a terminal's or a `CodeView`'s, whose text no write here reaches.
            if editableTarget(id, focusRegistry) != nil { actions.insert(.setText) }
            let names = focusRegistry.actionHandler(for: id, type: namedAction) != nil ? declarations.actionNames : []
            // A split view's divider (`HS-K`): its value, range and orientation come from its own handler's answer; it
            // is settable while it can move, and a divider that cannot is disabled and advertises nothing.
            var value = record.declared.value
            if record.declared.roleHint == .splitter,
               let handler = focusRegistry.actionHandler(for: id, type: splitter) {
                let answer = SplitterAccessibility.Answer()
                handler(SplitterAccessibility(request: .query(answer)))
                splitters[id] = answer
                value = Self.formatted(answer.value)
                if answer.canMove, record.isEnabled { actions.insert(.setValue) }
            }
            state[id] = Resolving(record: record, position: position, role: record.declared.role,
                                  label: record.declared.label, value: value,
                                  hint: declarations.hint, identifier: declarations.identifier,
                                  actions: actions, isFocusable: focusRegistry.isFocusable(id),
                                  hasDeclaredAction: record.declaresAction,
                                  customActions: names, customTargets: names.map { .named($0) })
        }

        // A. Distribution (AB-T): top-down, so a chain of wrappers collapses
        //    from the outside in and the outer declaration wins.
        var placed: [GlobalElementID: [GlobalElementID]] = [:]
        let publishedRoots = distribute(roots, Inherited(), children: children, state: &state, standIns: standIns,
                                        placed: &placed, redirects: &result.redirects)

        // B. Text resolution (AB-F, AB-G), on every node that survived A.
        for index in state.indices { state.values[index].resolveText() }

        // C. Combination (AB-G), top-down over the distributed tree.
        combine(publishedRoots, placed: &placed, state: &state)

        // `.combine` (`IX-V` item 2), innermost first, so a combined element
        // inside another contributes its joined text (E10).
        for id in publishedRoots { combineElements(under: id, placed: &placed, state: &state, build: &result) }

        // Emit what is reachable from the roots after A and C.
        var nodes: [AccessibilityNodeID: AccessibilityNode] = [:]
        var geometry: [AccessibilityNodeID: AccessibilityGeometry] = [:]
        nodes.reserveCapacity(order.count)
        geometry.reserveCapacity(order.count)
        // A row a client may select directly (`IX-AA` item 1): a `.row` whose
        // published parent is a list with a registered `AccessibilityRowSelection`
        // handler — a `List(selection:)` that is enabled and not hidden. The
        // emit order visits a parent before its children.
        let rowSelection = ObjectIdentifier(AccessibilityRowSelection.self)
        var selectableRows = Set<GlobalElementID>()
        var disclosedBy: [GlobalElementID: GlobalElementID] = [:]
        // A cell-mode table's active cell by table body (`TBL-T`): where a focus on the body is published.
        var activeCells: [GlobalElementID: GlobalElementID] = [:]
        var pending = publishedRoots
        while let id = pending.popLast() {
            let node = state[required: id]
            let ordered = Self.tableOrdered(placed[id] ?? [], records: records)
            var kids = ordered.map(AccessibilityNodeID.init)
            pending.append(contentsOf: placed[id] ?? [])
            if node.record.declared.outlineHint?.state == .list {
                Self.deriveDisclosure(of: placed[id] ?? [], records: records, into: &disclosedBy)
            }
            if focusRegistry.actionHandler(for: id, type: rowSelection) != nil {
                selectableRows.formUnion(placed[id] ?? [])
            }
            let declared = node.record.declared
            let nodeID = AccessibilityNodeID(id)
            // Geometry is the record's (its last content), with `order` its
            // FIRST position: the key the AppKit hit test breaks layer ties on,
            // as click dispatch breaks them on registration order (AB-W).
            var placedGeometry = node.record.geometry
            placedGeometry.order = node.position
            // `.contain` over a text leaf (E9): a group, and the text as one
            // synthesized static-text child no request resolves.
            if declared.declarations.childBehavior == .contain, let text = node.record.text {
                let contained = AccessibilityNodeID(ContainedText(id: id))
                kids = [contained]
                nodes[contained] = AccessibilityNode(role: .staticText, value: text,
                                                     isEnabled: node.record.isEnabled)
                geometry[contained] = placedGeometry
            }
            let publishedRole = publishedRole(of: node)
            // A `Table`'s node, header cell or cell (`TBL-T`): the counts and indices its client reads.
            var columnCount: Int?, headerRowCount: Int?, columnIndex: Int?, rowIndex = declared.logicalIndex
            var sortDirection: AccessibilitySortDirection?, isActiveCell = false
            switch node.record.table {
            case .table(let columns, let headerRows): columnCount = columns; headerRowCount = headerRows
            case .columnHeader(let column, let sort): columnIndex = column; sortDirection = sort
            case .cell(let row, let column, let isActive, let table):
                columnIndex = column; rowIndex = row; isActiveCell = isActive
                if isActive { activeCells[table] = id }
            case .headerRow, nil: break
            }
            // An outline row (`OG-F`): its level, whether a group is open, the realised row it is disclosed by, and for
            // a group row the cell and triangle a client reads (`P-A`): the row's one child is the cell, which holds
            // the triangle first and then the row's own content.
            let outline = declared.outlineHint
            let isRow = publishedRole == .row ? outline : nil
            let isGroupRow = isRow.map { $0.state == .collapsed || $0.state == .expanded } ?? false
            if isGroupRow, let hint = isRow {
                let cell = AccessibilityNodeID(OutlineCell(row: id)), triangle = AccessibilityNodeID(OutlineTriangle(row: id))
                let enabled = node.record.isEnabled && !declared.traits.contains(.disabled)
                var triangleActions: AccessibilityActions = []
                if node.actions.contains(.expand) || node.actions.contains(.collapse) { triangleActions.insert(.press) }
                nodes[cell] = AccessibilityNode(role: .cell, isEnabled: enabled, children: [triangle] + kids)
                nodes[triangle] = AccessibilityNode(role: .disclosureTriangle, value: hint.state == .expanded ? "1" : "0",
                                                    isEnabled: enabled, actions: triangleActions)
                var hidden = placedGeometry
                hidden.visibleFrame = Bounds(origin: placedGeometry.frame.origin,
                                             size: Size(width: Pixels(0), height: Pixels(0)))   // a client's, never a hit test's
                geometry[cell] = hidden
                geometry[triangle] = hidden
                kids = [cell]
            }
            // An editable field's selection (`AB-AI`), asked for only where the node takes a text write.
            let editing = editableTarget(id, focusRegistry).flatMap { target in node.value.flatMap { selection(id, target, $0) } }
            nodes[nodeID] = AccessibilityNode(
                role: publishedRole,
                label: node.label,
                value: node.value,
                isSelected: declared.traits.contains(.selected) || declared.selectionHint
                    || node.traits.contains(.isSelected) || isActiveCell,
                isEnabled: node.record.isEnabled && !declared.traits.contains(.disabled)
                    && (splitters[id]?.canMove ?? true),
                isFocusable: node.isFocusable,
                actions: node.actions,
                children: kids,
                rowCount: declared.logicalCount,
                rowIndex: rowIndex,
                hint: node.hint,
                identifier: node.identifier ?? declared.declarations.derivedIdentifier,
                customActions: node.customActions,
                isSelectable: publishedRole == .row && selectableRows.contains(id) && node.record.table != .headerRow,
                isOutline: publishedRole == .table && outline?.state == .list,
                outlineLevel: isRow.map { Int($0.level) },
                isExpanded: isRow.flatMap { $0.state == .leaf ? nil : $0.state == .expanded },
                disclosedBy: isRow == nil ? nil : disclosedBy[id].map(AccessibilityNodeID.init),
                numericRange: publishedRole == .splitter ? splitters[id].map { 0...$0.total } : nil,
                orientation: publishedRole == .splitter
                    ? splitters[id].map { $0.isVertical ? .vertical : .horizontal } : nil,
                columnCount: columnCount, columnIndex: columnIndex, headerRowCount: headerRowCount,
                sortDirection: sortDirection, textSelection: node.record.textSelection ?? editing)
            if !node.customTargets.isEmpty { result.customActions[id] = node.customTargets }
            geometry[nodeID] = placedGeometry
        }

        // The window's focus after the frame's read-back, if it published —
        // so a focus outside a modal subtree publishes none.
        // A cell-mode table's focus is its active cell (`TBL-T`, cell-mode spec section 8): the table body holds the window's
        // focus, and the cell that keys act on is what a client reads as focused.
        let focusedID = focused.flatMap { activeCells[$0] ?? $0 }
        let published = focusedID.flatMap { nodes[AccessibilityNodeID($0)] == nil ? nil : AccessibilityNodeID($0) }
        result.tree = AccessibilityTree(roots: publishedRoots.map(AccessibilityNodeID.init), nodes: nodes,
                                        geometry: geometry, focused: published)
        return result
    }

    /// A `Table` node's children with the header row first, and a row's (or the header's) cells by column (`TBL-T`): the records
    /// come in prepaint order, which paints frozen cells after the scrolled ones and the header after every row. Stable; a node with
    /// no table child keeps its order untouched.
    private static func tableOrdered(_ ids: [GlobalElementID], records: [GlobalElementID: AXEmission]) -> [GlobalElementID] {
        guard ids.count > 1 else { return ids }
        var needsOrder = false
        for id in ids {
            switch records[id]?.table {
            case .headerRow, .cell, .columnHeader: needsOrder = true
            case .table, nil: break
            }
            if needsOrder { break }
        }
        guard needsOrder else { return ids }
        // The header row sorts before every row (-2), cells by column, anything else (the editor) keeps its place after its
        // siblings of the same key.
        func key(_ id: GlobalElementID) -> Int {
            switch records[id]?.table {
            case .headerRow: return -2
            case .cell(_, let column, _, _), .columnHeader(let column, _): return column
            case .table, nil: return -1
            }
        }
        let headerFirst = ids.contains { records[$0]?.table == .headerRow }
        if headerFirst {
            return ids.enumerated().sorted { a, b in
                let (ka, kb) = (key(a.element) == -2 ? 0 : 1, key(b.element) == -2 ? 0 : 1)
                return ka != kb ? ka < kb : a.offset < b.offset
            }.map(\.element)
        }
        return ids.enumerated().sorted { a, b in
            let (ka, kb) = (key(a.element), key(b.element))
            return ka != kb ? ka < kb : a.offset < b.offset
        }.map(\.element)
    }

    /// A divider's size as the string a client reads: whole points without a fraction (`133`, as the probe read), else the
    /// shortest decimal.
    private static func formatted(_ points: Double) -> String {
        points == points.rounded() && abs(points) < 1e15 ? String(Int(points)) : String(points)
    }

    /// Each outline row's disclosed-by row among a list's published rows, in order (`OG-F`): the nearest preceding row
    /// of a lower level, when it is exactly one level up. A row's parent between it and the window's start is realised;
    /// a parent scrolled out of the window leaves no lower-level row before the child, so the child has none.
    private static func deriveDisclosure(of rows: [GlobalElementID], records: [GlobalElementID: AXEmission],
                                         into result: inout [GlobalElementID: GlobalElementID]) {
        var stack: [(level: Int, id: GlobalElementID)] = []
        for row in rows {
            guard let hint = records[row]?.declared.outlineHint, hint.state != .list else { continue }
            let level = Int(hint.level)
            while let top = stack.last, top.level >= level { stack.removeLast() }
            if let top = stack.last, top.level == level - 1 { result[row] = top.id }
            stack.append((level, row))
        }
    }

    /// One kept record while its label, value and role are being resolved.
    private struct Resolving {
        let record: AXEmission
        let position: Int
        var role: AXRole
        var label: String?
        var value: String?
        var hint: String?
        var identifier: String?
        var actions: AccessibilityActions
        let isFocusable: Bool
        /// Declared `accessibilityAction(_:)`, or had one distributed to it
        /// (A5): read as a button, labelled by its text (A1, A7).
        var hasDeclaredAction: Bool
        /// The `.isHeader`/`.isSelected` traits a container distributed (T9).
        var inheritedTraits: AccessibilityTraits = []
        var customActions: [String]
        var customTargets: [AccessibilityCustomActionTarget]
        /// A combined node's role, the first interactive descendant's, or a
        /// static text (`IX-V` item 2).
        var combinedRole: AccessibilityRole?

        init(record: AXEmission, position: Int, role: AXRole, label: String?, value: String?,
             hint: String?, identifier: String?, actions: AccessibilityActions, isFocusable: Bool,
             hasDeclaredAction: Bool, customActions: [String],
             customTargets: [AccessibilityCustomActionTarget]) {
            self.record = record
            self.position = position
            self.role = role
            self.label = label
            self.value = value
            self.hint = hint
            self.identifier = identifier
            self.actions = actions
            self.isFocusable = isFocusable
            self.hasDeclaredAction = hasDeclaredAction
            self.customActions = customActions
            self.customTargets = customTargets
        }

        var declarations: AXDeclarations { record.declared.declarations }

        /// The node's declared traits plus what a container distributed to it.
        var traits: AccessibilityTraits { declarations.traits.union(inheritedTraits) }

        /// Has a derived action or is focusable: what stops a button folding
        /// its descendants (AB-G), and what `.combine` takes a role from.
        var isInteractive: Bool { !actions.isEmpty || isFocusable }

        /// A plain generic node that declared something to hand down and has a
        /// kept child (AB-T; `IX-W` item 2, `IX-X` item 2, `IX-Y` item 1). **Not
        /// clickable, focusable or adjustable**: a click target is a button and
        /// keeps its label (arm R5); focusable and adjustable are a recorded
        /// divergence (SwiftUI distributes from both, arms C1, C5), because
        /// actions route by the node's own id and focus needs a node to land on.
        /// A row hint or a logical count is a list's, never a wrapper's. **Nor
        /// an element that declared a child behaviour** (`.contain` keeps its
        /// label, E5), **a modal one**, or one whose role a trait sets. **Nor a
        /// text** (`LI-J`): a linked text's children are its links, and it keeps
        /// what it declared.
        func distributes(hasChildren: Bool) -> Bool {
            let handsDown = label != nil || value != nil || hint != nil || identifier != nil
                || !traits.isDisjoint(with: [.isHeader, .isSelected]) || hasDeclaredAction
            return role == .generic && record.declared.logicalCount == nil && record.declared.logicalIndex == nil
                && !record.isClickable && record.text == nil && !isFocusable && !actions.contains(.increment)
                && declarations.childBehavior == nil && declarations.addedTraits
                    .isDisjoint(with: [.isModal, .isButton, .isLink, .isImage, .isStaticText])
                && handsDown && hasChildren
        }

        /// Step B (AB-F, AB-G; arms 1, 3, 5, 8, 10a, 11, R1, R2, R4, R12, R18).
        /// A button — clickable, or declaring an action (A1, A7) — reads its
        /// string as its label; so do a heading and a link (T1, T6) and the
        /// `.isButton` trait (T2). A `.contain` element's text is its
        /// synthesized child's (E9), not its own.
        mutating func resolveText() {
            let isButtonLike = record.isClickable || hasDeclaredAction
            if let text = record.text, declarations.childBehavior != .contain {
                if isButtonLike || !traits.isDisjoint(with: [.isButton, .isHeader, .isLink]) {
                    label = label ?? text                   // a button reads its string
                } else if value == nil {
                    value = label ?? text                   // a static text's label is its value
                    label = nil
                } else {
                    label = label ?? text                   // a value keeps the string as the label
                }
                if role == .generic { role = isButtonLike ? .button : .text }
            } else if role == .generic, isButtonLike {
                role = .button
            }
        }
    }

    /// A plain generic element that declared an identifier: its distribution overwrites its descendants' (`DA-D`).
    private static func handsIdentifierDown(_ record: AXEmission) -> Bool {
        let declarations = record.declared.declarations
        return declarations.identifier != nil && declarations.childBehavior == nil && record.declared.role == .generic
            && !record.isClickable && record.text == nil
    }

    /// Whether a container that hands an identifier down encloses `id` (`DA-D`).
    private static func hasDistributorAbove(_ id: GlobalElementID, _ records: [GlobalElementID: AXEmission]) -> Bool {
        var ancestor = id.parent
        while let candidate = ancestor {
            if let record = records[candidate], handsIdentifierDown(record) { return true }
            ancestor = candidate.parent
        }
        return false
    }

    /// Records a stand-in for each built-in scroller that published no node and has recorded content (`CI-A`): a plain
    /// container's identifier lands on the scroller, as SwiftUI's lands on the `AXScrollArea`, and its content keeps its own.
    /// A stand-in is a group (`.contain`) placed just before its first descendant; the distribution drops it unless an
    /// identifier reaches it. Returns the stand-ins' ids.
    private static func addScrollerStandIns(hitboxes: [Hitbox], order: inout [GlobalElementID],
                                            records: inout [GlobalElementID: AXEmission]) -> Set<GlobalElementID> {
        var scrollers: [GlobalElementID: Hitbox] = [:]
        for hitbox in hitboxes where hitbox.scroll != nil && records[hitbox.id] == nil
            && (hitbox.scrollContent.width.value > 0 || hitbox.scrollContent.height.value > 0) {
            if scrollers[hitbox.id] == nil { scrollers[hitbox.id] = hitbox }
        }
        guard !scrollers.isEmpty else { return [] }
        var firstBelow: [GlobalElementID: Int] = [:]
        for (index, id) in order.enumerated() {
            var ancestor = id.parent
            while let candidate = ancestor {
                if scrollers[candidate] != nil, firstBelow[candidate] == nil { firstBelow[candidate] = index }
                ancestor = candidate.parent
            }
        }
        guard !firstBelow.isEmpty else { return [] }
        var inserted = firstBelow.map { ($0.value, $0.key) }.sorted { $0.0 < $1.0 }
        var rebuilt: [GlobalElementID] = []
        rebuilt.reserveCapacity(order.count + inserted.count)
        var standIns = Set<GlobalElementID>()
        for (index, id) in order.enumerated() {
            while let next = inserted.first, next.0 == index {
                inserted.removeFirst()
                guard let hitbox = scrollers[next.1] else { continue }
                var declared = AXNode()
                declared.declarations.childBehavior = .contain
                records[next.1] = AXEmission(id: next.1, declared: declared, text: nil, isClickable: false, isEnabled: true,
                                             synthesizes: false, portal: records[required: id].portal,
                                             geometry: AccessibilityGeometry(frame: hitbox.bounds, visibleFrame: hitbox.bounds,
                                                                             layer: hitbox.layer))
                rebuilt.append(next.1)
                standIns.insert(next.1)
            }
            rebuilt.append(id)
        }
        order = rebuilt
        return standIns
    }

    /// What an enclosing distributor hands down (AB-T): each field overwrites
    /// a node's own, so the outer declaration wins.
    private struct Inherited {
        var label: String?
        var value: String?
        var hint: String?
        var identifier: String?
        var traits: AccessibilityTraits = []
        /// The distributor whose declared action a child's press runs (A5).
        var action: GlobalElementID?
    }

    /// Step A: returns the ids that take `ids`' places, recording each kept
    /// node's children in `placed`. An `.ignore` element keeps none (E1, E2,
    /// E12).
    private static func distribute(_ ids: [GlobalElementID], _ inherited: Inherited,
                                   children: [GlobalElementID: [GlobalElementID]],
                                   state: inout [GlobalElementID: Resolving],
                                   standIns: Set<GlobalElementID>,
                                   placed: inout [GlobalElementID: [GlobalElementID]],
                                   redirects: inout [GlobalElementID: [GlobalElementID]]) -> [GlobalElementID] {
        var result: [GlobalElementID] = []
        result.reserveCapacity(ids.count)
        for id in ids {
            if standIns.contains(id) {
                // A scroller that declared nothing (`CI-A`): it takes an inherited identifier as its own and keeps its
                // content's, and with none it is not a node at all.
                let kids = children[id] ?? []
                if let identifier = inherited.identifier {
                    state[required: id].identifier = identifier
                    placed[id] = distribute(kids, Inherited(), children: children, state: &state, standIns: standIns,
                                            placed: &placed, redirects: &redirects)
                    result.append(id)
                } else {
                    state[id] = nil
                    result.append(contentsOf: distribute(kids, inherited, children: children, state: &state,
                                                         standIns: standIns, placed: &placed, redirects: &redirects))
                }
                continue
            }
            if let label = inherited.label { state[required: id].label = label }
            if let value = inherited.value { state[required: id].value = value }
            if let hint = inherited.hint { state[required: id].hint = hint }
            if let identifier = inherited.identifier { state[required: id].identifier = identifier }
            state[required: id].inheritedTraits.formUnion(inherited.traits)
            if let action = inherited.action {
                state[required: id].actions.insert(.press)
                state[required: id].hasDeclaredAction = true
                redirects[id] = [action]
            }
            var kids = state[required: id].declarations.childBehavior == .ignore ? [] : (children[id] ?? [])
            let node = state[required: id]
            // `LI-J`: a label replaces a linked text's string, and its link elements go with it.
            if node.record.text != nil, node.label != nil {
                kids.removeAll { state[required: $0].declarations.addedTraits.contains(.isLink) }
            }
            if node.distributes(hasChildren: !kids.isEmpty) {
                let handed = Inherited(label: node.label, value: node.value, hint: node.hint,
                                       identifier: node.identifier,
                                       traits: node.traits.intersection([.isHeader, .isSelected]),
                                       action: node.hasDeclaredAction ? id : nil)
                result.append(contentsOf: distribute(kids, handed, children: children, state: &state,
                                                     standIns: standIns, placed: &placed, redirects: &redirects))
                state[id] = nil
            } else {
                placed[id] = distribute(kids, Inherited(), children: children, state: &state, standIns: standIns,
                                        placed: &placed, redirects: &redirects)
                result.append(id)
            }
        }
        return result
    }

    /// Step C: a button whose descendants are all non-interactive publishes no
    /// children, and takes their label and value contributions where it has
    /// none of its own (AB-G). A button with an interactive descendant keeps
    /// its children and its label, `nil` included (the recorded divergence
    /// from arm R7). Portal content is a root, so it is never a descendant.
    ///
    /// **A check box and a radio button fold exactly as a button does** (ruling
    /// `DD-U` item 2; TA0, PA1, PA2 read kids=0): a `Toggle`'s and a `Picker`
    /// option's label content becomes their label. **An incrementor and a
    /// radio group fold partially** (`DD-U` item 3): their non-interactive
    /// descendants' text becomes the label (when none is declared) and is not
    /// published, and their interactive descendants — a stepper's arrow
    /// halves, a picker's options — stay as children, each then combined in
    /// its own right. So a `Stepper`'s or `Picker`'s title labels the control
    /// itself, where SwiftUI publishes it as a sibling static text beside an
    /// unlabelled control (divergence 82).
    ///
    /// **It reads the role before any trait** (`IX-X` item 2): a clickable
    /// element with `.isButton` removed folds as a button and only then
    /// publishes as a group, keeping the folded label (T3p).
    private static func combine(_ ids: [GlobalElementID],
                                placed: inout [GlobalElementID: [GlobalElementID]],
                                state: inout [GlobalElementID: Resolving]) {
        for id in ids {
            let kids = placed[id] ?? []
            switch role(of: state[required: id]) {
            case .button, .checkBox, .radioButton, .columnHeader:
                var descendants: [GlobalElementID] = []
                var stack = Array(kids.reversed())
                var foldable = true
                while let next = stack.popLast() {
                    guard !state[required: next].isInteractive else { foldable = false; break }
                    descendants.append(next)
                    stack.append(contentsOf: (placed[next] ?? []).reversed())
                }
                if foldable {
                    takeLabelAndValue(from: descendants, into: id, state: &state)
                    // A radio button (a `Picker` option) takes the first identifier
                    // its content declared when it has none (`SE-A`).
                    if role(of: state[required: id]) == .radioButton, state[required: id].identifier == nil {
                        state[required: id].identifier = descendants.compactMap { state[required: $0].identifier }.first
                    }
                    placed[id] = []
                    continue
                }
            case .incrementor, .radioGroup:
                // Walk in tree order: an interactive node — or a control that
                // is not interactive only because it is disabled (a disabled
                // picker's options publish DISABLED, PA4) — is kept, its subtree
                // untouched; any other node contributes and is dropped, and its
                // own children are walked in its place.
                var kept: [GlobalElementID] = []
                var folded: [GlobalElementID] = []
                var stack = Array(kids.reversed())
                while let next = stack.popLast() {
                    let node = state[required: next]
                    let isControl = node.isInteractive || (role(of: node) != .staticText && role(of: node) != .group)
                    if isControl {
                        kept.append(next)
                    } else {
                        folded.append(next)
                        stack.append(contentsOf: (placed[next] ?? []).reversed())
                    }
                }
                takeLabelAndValue(from: folded, into: id, state: &state, value: false)
                placed[id] = kept
                combine(kept, placed: &placed, state: &state)
                continue
            default:
                break
            }
            combine(kids, placed: &placed, state: &state)
        }
    }

    /// The fold's contribution, in tree order: each descendant's label, or its
    /// value when it has none, joined into `id`'s label where it has none; and
    /// (with `value`) each labelled descendant's value into `id`'s value (a
    /// plain text's value is its string, which already went to the label). A
    /// partial fold takes no value: an incrementor's value is its own number.
    private static func takeLabelAndValue(from descendants: [GlobalElementID], into id: GlobalElementID,
                                          state: inout [GlobalElementID: Resolving], value: Bool = true) {
        let labels = descendants.compactMap { state[required: $0].label ?? state[required: $0].value }
        let values = descendants.compactMap { state[required: $0].label == nil ? nil : state[required: $0].value }
        if state[required: id].label == nil, !labels.isEmpty { state[required: id].label = labels.joined(separator: ", ") }
        if value, state[required: id].value == nil, !values.isEmpty { state[required: id].value = values.joined(separator: ", ") }
    }

    /// `.combine` (`IX-V` item 2, `IX-AI`; SwiftUI E3, E6–E8, E10, E11,
    /// E14–E21, E18p), post-order. In tree order, a non-interactive descendant
    /// contributes its label (or value) and, when labelled, its value, and is
    /// walked into; no interactive descendant is walked into, and only the
    /// LEAD among them (see the branch) contributes its label, when it carries
    /// no value (E6 `A, B`; E7 `A` beside the toggle's `1`). With none
    /// interactive the node is a static text, the join resolved as a static
    /// text's (a value, or the label where a descendant carried a value); with
    /// one or more, the interactive descendants merge as the branch says. A
    /// declared label replaces the join (E8). Children are dropped.
    private static func combineElements(under id: GlobalElementID,
                                        placed: inout [GlobalElementID: [GlobalElementID]],
                                        state: inout [GlobalElementID: Resolving],
                                        build: inout AccessibilityBuild) {
        for child in placed[id] ?? [] {
            combineElements(under: child, placed: &placed, state: &state, build: &build)
        }
        guard state[required: id].declarations.childBehavior == .combine else { return }
        // Tree order: a non-interactive descendant's text, or the slot of an
        // interactive one (not walked into), whose label is decided after.
        enum Entry { case text(String), control(GlobalElementID) }
        var entries: [Entry] = []
        var values: [String] = []
        var interactive: [GlobalElementID] = []
        var stack = Array((placed[id] ?? []).reversed())
        while let next = stack.popLast() {
            let node = state[required: next]
            if node.isInteractive {
                entries.append(.control(next))
                interactive.append(next)
            } else {
                if let text = node.label ?? node.value { entries.append(.text(text)) }
                if node.label != nil, let value = node.value { values.append(value) }
                stack.append(contentsOf: (placed[next] ?? []).reversed())
            }
        }
        // Mixed kinds MERGE rather than copy one child (`IX-AI`; SwiftUI E6,
        // E7, E14–E21, E18p). The LEAD — whose label joins when it carries no
        // value, whose actions the node takes, and whom a press reaches — is
        // the first child that presses, else the first that is not adjustable
        // (a slider is skipped, E18p; a text field yields to a button, E20).
        // The role is the highest-ranked child's, ties to the first; the value
        // the LAST child's that carries one; an adjustable child adds its
        // increment and decrement, and an adjustment reaches it (`Window`);
        // only a child that presses is a custom action. `redirects` lists the
        // lead first, so a press reaches it.
        let pressing = interactive.filter { state[required: $0].actions.contains(.press) }
        let adjustable = interactive.filter { isAdjustable(state[required: $0]) }
        let leadID = pressing.first ?? interactive.first(where: { !isAdjustable(state[required: $0]) }) ?? interactive.first
        let texts = entries.compactMap { entry -> String? in
            switch entry {
            case .text(let text): return text
            case .control(let child):
                guard child == leadID, state[required: child].value == nil else { return nil }
                return state[required: child].label
            }
        }
        let joined = state[required: id].label ?? (texts.isEmpty ? nil : texts.joined(separator: ", "))
        if let leadID {
            let lead = state[required: leadID]
            let roles = interactive.map { publishedRole(of: state[required: $0]) }
            var combinedRole = roles[0]
            for role in roles.dropFirst() where combinedRoleRank(role) > combinedRoleRank(combinedRole) {
                combinedRole = role
            }
            state[required: id].combinedRole = combinedRole
            state[required: id].actions.formUnion(lead.actions)
            for child in adjustable {
                state[required: id].actions.formUnion(state[required: child].actions.intersection([.increment, .decrement]))
            }
            state[required: id].label = joined
            state[required: id].value = state[required: id].value
                ?? interactive.last(where: { state[required: $0].value != nil }).flatMap { state[required: $0].value }
            state[required: id].customActions += pressing.map { state[required: $0].label ?? state[required: $0].value ?? "" }
            state[required: id].customTargets += pressing.map { .press($0) }
            build.redirects[id] = [leadID] + interactive.filter { $0 != leadID }
        } else {
            // A clickable or focusable element that combines its own text stays what it is (`CI-B`, probe
            // `swiftui-container-identifier.swift` `P3`: a `Button` with `.combine` is still an `AXButton`).
            state[required: id].combinedRole = state[required: id].isInteractive ? publishedRole(of: state[required: id]) : .staticText
            let value = state[required: id].value ?? (values.isEmpty ? nil : values.joined(separator: ", "))
            if let value {
                state[required: id].label = joined
                state[required: id].value = value
            } else {
                state[required: id].label = nil
                state[required: id].value = joined
            }
        }
        placed[id] = []
    }

    /// A child `.combine` treats as a slider rather than a pressable control
    /// (`IX-AI`): it adjusts and does not press.
    private static func isAdjustable(_ node: Resolving) -> Bool {
        !node.actions.isDisjoint(with: [.increment, .decrement]) && !node.actions.contains(.press)
    }

    /// A combined node's role rank (`IX-AI`): SwiftUI ranks a slider over a
    /// checkbox over a button over a text field whatever their order
    /// (E15–E21). The incrementor beside the slider and the radio button
    /// beside the checkbox are MetalUI's choice, unprobed; every other role
    /// ranks with the text field.
    private static func combinedRoleRank(_ role: AccessibilityRole) -> Int {
        switch role {
        case .slider, .incrementor: return 3
        case .checkBox, .radioButton: return 2
        case .button: return 1
        default: return 0
        }
    }

    /// The role map (AB-F, AB-L). A `logicalCount` makes a table **whatever the
    /// declared role** (arm R16): `List` sets `.container` only when nothing
    /// else was declared, so a labelled list is `generic` and would otherwise
    /// publish as a group with no row count. A `logicalIndex` makes a row.
    /// Step B has already turned a clickable `generic` node into a button and a
    /// `generic` text into text. `.updatesFrequently` has no AppKit counterpart
    /// and is dropped.
    private static func role(of node: Resolving) -> AccessibilityRole {
        if node.record.declared.logicalCount != nil { return .table }
        if node.record.declared.logicalIndex != nil { return .row }
        // A `Table`'s own records (`TBL-T`): the header row is a row, a body cell a cell, a header cell a column header.
        switch node.record.table {
        case .headerRow: return .row
        case .cell: return .cell
        case .columnHeader: return .columnHeader
        case .table, nil: break
        }
        switch node.role {
        case .button: return .button
        case .text: return .staticText
        case .image: return .image
        case .textField: return .textField
        case .secureTextField: return .secureTextField
        case .textArea: return .textArea
        case .checkBox: return .checkBox
        case .radioButton: return .radioButton
        case .radioGroup: return .radioGroup
        case .slider: return .slider
        case .incrementor: return .incrementor
        case .container, .generic: return .group
        }
    }

    /// The published role: a combined node's, else `role(of:)` with the traits
    /// applied (`IX-X` item 2; SwiftUI T1–T11). **Each trait sets the role
    /// only**: a removed `.isButton` turns a button into a group (T3p — after
    /// step C folded it); `.isStaticText` makes a static text of a button, a
    /// group or a text; `.isImage` an image and `.isLink` a link of a group or
    /// a text (a link of a button too); `.isButton` a button and `.isHeader` a
    /// heading of a group or a text — so a header on a button stays a button
    /// (T11). `.isModal`, `.isSelected` and `.updatesFrequently` set no role.
    private static func publishedRole(of node: Resolving) -> AccessibilityRole {
        if let combined = node.combinedRole { return combined }
        var role = role(of: node)
        let traits = node.traits
        let plain: [AccessibilityRole] = [.group, .staticText]
        if node.declarations.removedTraits.contains(.isButton), role == .button { role = .group }
        if traits.contains(.isStaticText), plain.contains(role) || role == .button { role = .staticText }
        if traits.contains(.isImage), plain.contains(role) { role = .image }
        if traits.contains(.isLink), plain.contains(role) || role == .button { role = .link }
        if traits.contains(.isButton), plain.contains(role) { role = .button }
        if traits.contains(.isHeader), plain.contains(role) { role = .heading }
        // `Menu`'s pull-down button (`MN-H` item 2, M1): a button with the hint.
        if node.record.declared.menuButtonHint, role == .button { role = .menuButton }
        // A menu `Picker`'s pull-down (`SV-S`, `P0`–`P3`): a button with the hint.
        if node.record.declared.popUpButtonHint, role == .button { role = .popUpButton }
        // A popover's chrome (`MN-O`, P2): its group publishes as a popover.
        if node.record.declared.popoverHint, role == .group { role = .popover }
        // A `ColorPicker`'s well (`LK-G`, C1): a button with the hint.
        if node.record.declared.colorWellHint, role == .button { role = .colorWell }
        // A `DisclosureGroup`'s label row (`OG-F`): a button with the hint, its value `"1"` or `"0"`.
        if node.record.declared.roleHint == .disclosureTriangle, role == .button { role = .disclosureTriangle }
        // A split view's divider (`HS-K`): a group with the hint.
        if node.record.declared.roleHint == .splitter, role == .group { role = .splitter }
        // A sheet's panel (`SV-BA`): a group with the hint.
        if node.record.declared.roleHint == .sheet, role == .group { role = .sheet }
        // A `ProgressView`'s indicator (`LK-G`, V7, V8): a group with the hint.
        if let hint = node.record.declared.roleHint, hint != .disclosureTriangle, hint != .splitter, hint != .sheet, role == .group {
            role = hint == .determinate ? .progressIndicator : .busyIndicator
        }
        return role
    }
}

/// The key of the static-text child a `.contain` element over a text leaf
/// publishes (`IX-V` item 3, arm E9): a key no request resolves, because its
/// base is not a `GlobalElementID`, so the child has no actions.
struct ContainedText: Hashable {
    let id: GlobalElementID
}

/// The cell a group row of an outline publishes between itself and its disclosure triangle (`OG-F`, probe `P-A`): a key
/// no request resolves to an element, the row's own press and disclosure requests reaching the row instead.
struct OutlineCell: Hashable {
    let row: GlobalElementID
}

/// The disclosure triangle a group row of an outline publishes (`OG-F`, probe `P-A`): a press on it is the row's
/// expand or collapse, whichever the row is not yet.
struct OutlineTriangle: Hashable {
    let row: GlobalElementID
}
