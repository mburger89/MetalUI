import Testing
@testable import MetalUIPlatform
import MetalUICore

@Suite struct TouchAccessibilityMapTests {
    /// **The page count rounds up and the end is the last page (`UV-D`).** Mutation: round the page count down (the 1000 / 400 case
    /// becomes 2 pages).
    @Test func thePageCountRoundsUpAndTheEndIsTheLastPage() {
        for (status, page, count) in [
            (AccessibilityScrollStatus(offset: 0, viewport: 400, content: 1000), 1, 3),
            (AccessibilityScrollStatus(offset: 400, viewport: 400, content: 1000), 2, 3),
            (AccessibilityScrollStatus(offset: 600, viewport: 400, content: 1000), 3, 3),
            (AccessibilityScrollStatus(offset: 0, viewport: 0, content: 0), 1, 1)
        ] {
            #expect(status.page == page, "page of \(status)")
            #expect(status.pageCount == count, "count of \(status)")
        }
    }

}

// MARK: - the map

private func id(_ name: String) -> AccessibilityNodeID { AccessibilityNodeID(name) }
private func key(_ name: String, _ facet: TouchAccessibilityKey.Facet = .node) -> TouchAccessibilityKey {
    TouchAccessibilityKey(id(name), facet)
}

/// A node whose children are named; a tree is `[name: node]` and its roots.
private func node(_ role: AccessibilityRole, _ label: String? = nil, value: String? = nil, _ children: [String] = [],
                  actions: AccessibilityActions = [], configure: (inout AccessibilityNode) -> Void = { _ in }) -> AccessibilityNode {
    var made = AccessibilityNode(role: role, label: label, value: value, actions: actions, children: children.map(id))
    configure(&made)
    return made
}

private func map(_ roots: [String], _ nodes: [String: AccessibilityNode]) -> TouchAccessibilityMap {
    TouchAccessibilityMap(AccessibilityTree(roots: roots.map(id), nodes: Dictionary(uniqueKeysWithValues: nodes.map { (id($0.key), $0.value) }),
                                            geometry: [:], focused: nil))
}

/// Every element of the map in order, depth first.
private func elements(_ map: TouchAccessibilityMap) -> [(TouchAccessibilityKey, TouchAccessibilityItem)] {
    var found: [(TouchAccessibilityKey, TouchAccessibilityItem)] = []
    func walk(_ keys: [TouchAccessibilityKey]) {
        for key in keys {
            guard let item = map.item(key) else { continue }
            if item.isElement { found.append((key, item)) } else { walk(item.children) }
        }
    }
    walk(map.roots)
    return found
}

private func only(_ name: String, _ item: AccessibilityNode, extra: [String: AccessibilityNode] = [:]) -> TouchAccessibilityItem {
    let made = map([name], [name: item].merging(extra) { first, _ in first })
    return made.item(key(name)) ?? TouchAccessibilityItem()
}

@Suite struct TouchAccessibilityMapTreeTests {
    /// **Every role maps as spec 5.2's table says (`UV-B`).** Mutations: swap label and value for static text; drop
    /// `toggleButton`; drop the percent.
    @Test func everyRoleMapsAsTheTableSays() {
        func item(_ role: AccessibilityRole, _ label: String? = "L", _ value: String? = "V",
                  actions: AccessibilityActions = [], configure: (inout AccessibilityNode) -> Void = { _ in }) -> TouchAccessibilityItem {
            only("n", node(role, label, value: value, actions: actions, configure: configure))
        }
        // static text, heading, link: a nil label takes the value
        var text = item(.staticText, nil, "V")
        #expect(text.label == "V" && text.value == nil && text.traits == .staticText)
        text = item(.staticText, "L", "V")
        #expect(text.label == "L" && text.value == .text("V"))
        #expect(item(.heading, nil, "H").traits == [.header, .staticText] && item(.heading, nil, "H").label == "H")
        #expect(item(.link, nil, "u").traits == .link && item(.link, nil, "u").label == "u")
        #expect(item(.button).traits == .button)
        #expect(item(.image).traits == .image)
        #expect(item(.checkBox, "L", "1").traits == [.button, .toggleButton])
        #expect(item(.checkBox, "L", "1").value == .text("1"))
        let on = item(.radioButton, "L", "1")
        #expect(on.traits == [.button, .selected] && on.value == nil)
        #expect(item(.radioButton, "L", "0").traits == .button)
        #expect(item(.slider, "L", "40").traits == .adjustable && item(.slider, "L", "40").value == .text("40"))
        #expect(item(.textField, "Name", "Ann").traits == .textEntry && item(.textField, "Name", "Ann").label == "Name")
        let secret = item(.secureTextField, "Pass", "abc")
        #expect(secret.traits == [.textEntry, .secureTextEntry] && secret.value == .text("\u{2022}\u{2022}\u{2022}"))
        #expect(item(.textArea).traits == [.textEntry, .textArea])
        #expect(item(.menuButton).traits == .button)
        let pop = item(.popUpButton, "Flavor", "Choc")
        #expect(pop.traits == .button && pop.label == "Flavor, Choc" && pop.value == nil)
        #expect(item(.colorWell, "Color", "rgb 1 0 0.5 1").value == .color(red: 1, green: 0, blue: 0.5, opacity: 1))
        let triangle = item(.disclosureTriangle, "More", "1")
        #expect(triangle.traits == .button && triangle.isExpanded == true && triangle.value == nil)
        #expect(item(.disclosureTriangle, "More", "0").isExpanded == false)
        #expect(item(.progressIndicator, "P", "0.4").traits == .updatesFrequently)
        #expect(item(.progressIndicator, "P", "0.4").value == .percent(0.4))
        let busy = item(.busyIndicator, "B", nil)
        #expect(busy.traits == .updatesFrequently && busy.value == .text("1"))
        #expect(item(.splitter).traits == .adjustable)
        #expect(item(.menuItem).traits == .button)
        let check = item(.menuItemCheckBox, "L", "1")
        #expect(check.traits == [.button, .selected] && check.value == nil)
        let header = item(.columnHeader, "Name", nil, actions: .press) { $0.sortDirection = .descending }
        #expect(header.traits == [.button, .header] && header.value == .text("Descending"))
        #expect(item(.columnHeader, "Name", nil).traits == .header)
        #expect(item(.group, "G", nil).traits == [] && item(.group, "G", nil).isElement)
        // a leaf container role with something to say is an element; the rest are in the other tests
        #expect(item(.cell, "C", nil).isElement && item(.row, "R", nil).isElement)
        #expect(item(.table, "T", nil).isElement && item(.radioGroup, "G", nil).isElement)
        #expect(item(.menu, "M", nil).isElement && item(.popover, "P", nil).isElement)
        #expect(item(.sheet, "S", nil).isElement && item(.alert, "A", nil).isElement)
        // a node with an increment or a press the role does not say
        #expect(item(.staticText, "L", nil, actions: .increment).traits.contains(.adjustable))
        #expect(item(.group, "G", nil, actions: .press).traits == .button)
        #expect(item(.staticText, "L", nil, actions: .press).traits == .staticText)
    }

    /// **No element hides an actionable descendant (`UV-B`).** Mutation: make a container with a press an element only.
    @Test func noElementHidesAnActionableDescendant() {
        let trees: [(roots: [String], nodes: [String: AccessibilityNode])] = [
            (["card"], ["card": node(.group, "Card", ["t", "b"], actions: .press), "t": node(.staticText, "Title"),
                        "b": node(.button, "Buy", actions: .press)]),
            (["b1"], ["b1": node(.button, "Outer", ["b2"], actions: .press), "b2": node(.button, "Inner", actions: .press)]),
            (["list"], ["list": node(.table, nil, ["row"]),
                        "row": node(.row, nil, ["x", "y"], actions: .press) { $0.isSelectable = true },
                        "x": node(.staticText, "X"), "y": node(.button, "Y", ["z"], actions: .press),
                        "z": node(.image, "Z", actions: .press)]),
            (["s"], ["s": node(.incrementor, "Qty", value: "2", ["up", "down"], actions: [.increment, .decrement]),
                     "up": node(.button, "+", actions: .press), "down": node(.button, "-", actions: .press)]),
            (["g"], ["g": node(.group, "Form", ["f"]), "f": node(.textField, "Name", actions: [])])
        ]
        for (roots, nodes) in trees {
            let made = map(roots, nodes)
            let seen = elements(made)
            for (name, source) in nodes where !source.actions.isEmpty || source.isFocusable {
                let reachable = seen.contains { $0.0.id == id(name) }
                let requested = seen.contains { entry in
                    [entry.1.activation, entry.1.increment, entry.1.decrement].contains { request in
                        switch request {
                        case .press(let target)?, .increment(let target)?, .decrement(let target)?, .focus(let target)?: target == id(name)
                        default: false
                        }
                    }
                }
                #expect(reachable || requested, "\(name) is hidden in \(roots)")
            }
        }
    }

    /// **A button around a button gives both; a text with links gives the sentence then each link; a tappable card is named by
    /// its texts (`UV-B` 5.1 item 3).** Mutation: drop the self element.
    @Test func aButtonAroundAButtonGivesBoth() {
        let made = map(["b1"], ["b1": node(.button, "Outer", ["b2"], actions: .press), "b2": node(.button, "Inner", actions: .press)])
        #expect(made.item(key("b1"))?.isElement == false)
        let all = elements(made)
        #expect(all.map { $0.1.label } == ["Outer", "Inner"])
        #expect(all[0].0 == key("b1", .itself) && all[1].0 == key("b2"))
        #expect(all[0].1.activation == .press(id("b1")) && all[1].1.activation == .press(id("b2")))
        #expect(made.parent(of: key("b2")) == key("b1"))
        #expect(made.parent(of: key("b1", .itself)) == key("b1"))
    }

    @Test func aTextWithLinksGivesTheSentenceThenEachLink() {
        let made = map(["t"], ["t": node(.staticText, "Read the terms and privacy", ["l1", "l2"]),
                               "l1": node(.link, "terms", actions: .press), "l2": node(.link, "privacy", actions: .press)])
        let all = elements(made)
        #expect(all.map { $0.1.label } == ["Read the terms and privacy", "terms", "privacy"])
        #expect(all.map { $0.1.traits } == [.staticText, .link, .link])
        #expect(made.element(for: id("t")) == key("t", .itself))
    }

    @Test func aTappableCardIsNamedByItsTexts() {
        let made = map(["card"], ["card": node(.group, nil, ["a", "b", "icon"], actions: .press), "a": node(.staticText, "Pro plan"),
                                  "b": node(.staticText, "$9"), "icon": node(.image, nil)])
        let own = made.item(key("card", .itself))
        #expect(own?.label == "Pro plan, $9" && own?.activation == .press(id("card")) && own?.traits == .button)
        #expect(made.item(key("card"))?.children.first == key("card", .itself))
    }

    /// **A row hands its selection, actions and press to its content (`UV-B` 5.3).** Mutations: give the row's press to the
    /// button; leak into the nested list.
    @Test func aRowHandsItsSelectionActionsAndPressToItsContent() {
        let nodes: [String: AccessibilityNode] = [
            "row": node(.row, nil, ["t1", "t2", "btn", "inner"]) {
                $0.isSelected = true
                $0.isSelectable = true
                $0.customActions = ["Archive"]
            },
            "t1": node(.staticText, "Title"), "t2": node(.staticText, "Sub"),
            "btn": node(.button, "Open", actions: .press) { $0.customActions = ["Mine"] },
            "inner": node(.table, nil, ["row2"]),
            "row2": node(.row, nil, ["t3"]),
            "t3": node(.staticText, "Nested")
        ]
        let made = map(["row"], nodes)
        let all = Dictionary(uniqueKeysWithValues: elements(made).map { ($0.0.id, $0.1) })
        for name in ["t1", "t2", "btn"] {
            #expect(all[id(name)]?.traits.contains(.selected) == true, "\(name) selected")
        }
        #expect(all[id("t1")]?.activation == .select(id("row")))
        #expect(all[id("t2")]?.activation == .select(id("row")))
        #expect(all[id("btn")]?.activation == .press(id("btn")))
        #expect(all[id("t1")]?.customActions == [.init(name: "Archive", request: .customAction(id("row"), 0))])
        #expect(all[id("btn")]?.customActions.map(\.name) == ["Mine", "Archive"])
        #expect(all[id("btn")]?.customActions.last?.request == .customAction(id("row"), 0))
        // a row in a nested list takes only its own
        #expect(all[id("t3")]?.traits.contains(.selected) == false)
        #expect(all[id("t3")]?.customActions.isEmpty == true && all[id("t3")]?.activation == nil)
    }

    /// **An outline row says expanded once and hides its triangle and cell (`UV-B` 5.1 item 1, 5.3).** Mutation: keep the cell.
    @Test func anOutlineRowSaysExpandedOnceAndHidesItsTriangle() {
        let nodes: [String: AccessibilityNode] = [
            "row": node(.row, nil, ["cell"], actions: .collapse) { $0.outlineLevel = 0; $0.isExpanded = true },
            "cell": node(.cell, nil, ["tri", "t1", "t2"]),
            "tri": node(.disclosureTriangle, nil, value: "1", actions: .press),
            "t1": node(.staticText, "Folder"), "t2": node(.staticText, "3 items")
        ]
        let made = map(["row"], nodes)
        let all = elements(made)
        #expect(all.map { $0.0.id } == [id("t1"), id("t2")])
        #expect(all.map { $0.1.isExpanded } == [true, nil])
        #expect(all[0].1.activation == .collapse(id("row")) && all[0].1.traits.contains(.button))
        #expect(made.item(key("cell")) == nil && made.item(key("tri")) == nil)
        #expect(made.element(for: id("cell")) == key("t1"))
        #expect(made.element(for: id("tri")) == key("t1"))
        #expect(made.parent(of: key("t1")) == key("row"))
    }

    /// **A stepper is Decrement then Increment, naming the stepper (`UV-B` 5.1 item 4).** Mutation: swap them.
    @Test func aStepperIsDecrementThenIncrement() {
        let nodes: [String: AccessibilityNode] = [
            "s": node(.incrementor, "Quantity", value: "2", ["inc", "dec"], actions: [.increment, .decrement]),
            "inc": node(.button, "+", actions: .press), "dec": node(.button, "-", actions: .press)
        ]
        let made = map(["s"], nodes)
        #expect(made.item(key("s"))?.isElement == false)
        let all = elements(made)
        #expect(all.map { $0.1.label } == ["Quantity, Decrement", "Quantity, Increment"])
        #expect(all.map { $0.1.value } == [.text("2"), .text("2")])
        #expect(all.map { $0.1.activation } == [.decrement(id("s")), .increment(id("s"))])
        #expect(all.allSatisfy { $0.1.traits == .button })
        // at its limit the half is disabled
        let limit = map(["s"], nodes.merging(["s": node(.incrementor, "Quantity", value: "5", ["inc", "dec"], actions: .decrement)]) { $1 })
        #expect(elements(limit)[1].1.traits.contains(.notEnabled) && elements(limit)[1].1.activation == nil)
        // with no buttons it is one adjustable element
        let bare = only("b", node(.incrementor, "Qty", value: "3", actions: [.increment, .decrement]))
        #expect(bare.isElement && bare.traits == .adjustable && bare.increment == .increment(id("b")) && bare.decrement == .decrement(id("b")))
    }

    @Test func aMenuOrAnAlertHidesTheRest() {
        let nodes: [String: AccessibilityNode] = [
            "page": node(.group, "Page", ["b"]), "b": node(.button, "Go", actions: .press),
            "menu": node(.menu, nil, ["i1"]), "i1": node(.menuItem, "Copy", actions: .press)
        ]
        let made = map(["page", "menu"], nodes)
        #expect(made.roots == [key("menu")] && made.modalRoot == id("menu"))
        #expect(made.item(key("b")) == nil)
        let alert = map(["page", "alert"], nodes.merging(["alert": node(.alert, "Delete?", value: "Cannot undo", ["ok"]),
                                                         "ok": node(.button, "OK", actions: .press)]) { $1 })
        #expect(alert.modalRoot == id("alert") && alert.roots == [key("alert")])
        let plain = map(["page"], nodes)
        #expect(plain.modalRoot == nil && plain.roots == [key("page")])
        // a menu that is not the last root hides nothing
        #expect(map(["menu", "page"], nodes).modalRoot == nil)
    }

    @Test func aSheetIsModalAndAPopoverIsNot() {
        let nodes: [String: AccessibilityNode] = [
            "sheet": node(.sheet, "Settings", ["a"]), "a": node(.button, "A", actions: .press),
            "pop": node(.popover, nil, ["b"]), "b": node(.button, "B", actions: .press)
        ]
        let made = map(["sheet", "pop"], nodes)
        #expect(made.item(key("sheet"))?.isModal == true && made.item(key("pop"))?.isModal == false)
        #expect(made.modalRoot == nil)
        #expect(made.item(key("sheet"))?.container == .semanticGroup && made.item(key("sheet"))?.label == "Settings")
    }

    @Test func anAlertsTitleAndMessageComeFirst() {
        let made = map(["alert"], ["alert": node(.alert, "Delete?", value: "Cannot undo", ["ok", "no"]),
                                   "ok": node(.button, "OK", actions: .press), "no": node(.button, "Cancel", actions: .press)])
        let all = elements(made)
        #expect(all.map { $0.1.label } == ["Delete?", "OK", "Cancel"])
        #expect(all[0].1.value == .text("Cannot undo") && all[0].1.traits == .staticText)
        #expect(made.item(key("alert"))?.isModal == true)
    }

    /// **A data table carries its counts, and cells their positions; the header row has no row index (`UV-B` 5.4).**
    @Test func aDataTableCarriesItsCountsAndCellPositions() {
        let nodes: [String: AccessibilityNode] = [
            "t": node(.table, nil, ["hr", "r0"]) { $0.rowCount = 40; $0.columnCount = 2; $0.headerRowCount = 1 },
            "hr": node(.row, nil, ["h0", "h1"]),
            "h0": node(.columnHeader, "Name", actions: .press) { $0.columnIndex = 0 },
            "h1": node(.columnHeader, "Size") { $0.columnIndex = 1 },
            "r0": node(.row, nil, ["c0", "c1"]) { $0.rowIndex = 0; $0.isSelectable = true },
            "c0": node(.cell, nil, ["x"]) { $0.columnIndex = 0; $0.rowIndex = 0 }, "x": node(.staticText, "alpha"),
            "c1": node(.cell, nil, ["y", "ybtn"]) { $0.columnIndex = 1; $0.rowIndex = 0 },
            "y": node(.staticText, "9 KB"), "ybtn": node(.button, "Info", actions: .press)
        ]
        let made = map(["t"], nodes)
        let table = made.item(key("t"))
        #expect(table?.container == .dataTable && table?.rowCount == 40 && table?.columnCount == 2)
        #expect(made.item(key("hr"))?.rowIndex == nil && made.item(key("hr"))?.container == TouchAccessibilityContainer.none)
        #expect(made.item(key("h0"))?.rowIndex == nil && made.item(key("h0"))?.columnIndex == 0)
        #expect(made.item(key("h1"))?.columnIndex == 1)
        let cell = made.item(key("c0"))
        #expect(cell?.isElement == true && cell?.label == "alpha" && cell?.rowIndex == 0 && cell?.columnIndex == 0)
        #expect(cell?.activation == .select(id("r0")))
        // a cell with an actionable descendant is a container
        #expect(made.item(key("c1"))?.isElement == false && made.item(key("c1"))?.columnIndex == 1)
        #expect(made.item(key("r0"))?.rowIndex == 0 && made.item(key("c1"))?.rowIndex == 0)
        #expect(made.item(key("ybtn"))?.rowIndex == 0)
        // a list's table is a plain group
        #expect(map(["t"], ["t": node(.table, nil, ["r"]), "r": node(.row, "R")]).item(key("t"))?.container == .semanticGroup)
    }

    /// **A disabled element offers nothing (`UV-B`).** Mutation: ignore `isEnabled`.
    @Test func aDisabledElementOffersNothing() {
        let button = only("b", node(.button, "Buy", actions: [.press, .showMenu]) { $0.isEnabled = false; $0.customActions = ["A"] })
        #expect(button.traits == [.button, .notEnabled] && button.activation == nil && button.customActions.isEmpty)
        let slider = only("s", node(.slider, "V", value: "1", actions: [.increment, .decrement]) { $0.isEnabled = false })
        #expect(slider.increment == nil && slider.decrement == nil && slider.traits.contains(.notEnabled))
        // a disabled row disables its content
        let made = map(["row"], ["row": node(.row, nil, ["t"]) { $0.isEnabled = false; $0.isSelectable = true }, "t": node(.staticText, "T")])
        #expect(made.item(key("t"))?.traits.contains(.notEnabled) == true && made.item(key("t"))?.activation == nil)
    }

    @Test func aNamelessLeafGroupIsNotShown() {
        for role: AccessibilityRole in [.group, .row, .cell, .table, .menu, .popover, .sheet, .alert, .radioGroup] {
            let made = map(["root"], ["root": node(.group, nil, ["n"]), "n": node(role)])
            #expect(made.item(key("n")) == nil, "\(role)")
            #expect(elements(made).isEmpty)
        }
        // with a label, a value, a hint, an action or an identifier it is
        for configure: (inout AccessibilityNode) -> Void in [{ $0.label = "L" }, { $0.value = "V" }, { $0.hint = "H" },
                                                             { $0.identifier = "I" }, { $0.actions = .press }, { $0.customActions = ["A"] }] {
            #expect(only("n", node(.group, configure: configure)).isElement)
        }
    }

    @Test func aContextMenuIsACustomActionUnlessItIsTheOnlyOne() {
        let both = only("n", node(.button, "Doc", actions: [.press, .showMenu]))
        #expect(both.activation == .press(id("n")))
        #expect(both.customActions == [.init(name: "Show Menu", request: .showMenu(id("n")))])
        let menuOnly = only("n", node(.group, "Doc", actions: .showMenu))
        #expect(menuOnly.activation == .showMenu(id("n")) && menuOnly.customActions.isEmpty)
        // declared actions come before the menu, last declared first (as SwiftUI lists them); the request keeps its index
        let several = only("n", node(.button, "Doc", actions: [.press, .showMenu]) { $0.customActions = ["A", "B"] })
        #expect(several.customActions.map(\.name) == ["B", "A", "Show Menu"])
        #expect(several.customActions[0].request == .customAction(id("n"), 1))
    }

    @Test func aTextFieldPressesToFocusAndASecureOneNeverSaysItsText() {
        let field = only("f", node(.textField, "Name", value: "Ann"))
        #expect(field.activation == .focus(id("f")))
        let focusable = only("g", node(.group, "Canvas") { $0.isFocusable = true })
        #expect(focusable.activation == .focus(id("g")))
    }

    /// **The element for a node is its first (`UV-B`).** A container gives its first element, a folded cell the row's content.
    @Test func theElementForANodeIsItsFirst() {
        let made = map(["g"], ["g": node(.group, "G", ["a", "b"]), "a": node(.staticText, "A"), "b": node(.button, "B", actions: .press)])
        #expect(made.element(for: id("g")) == key("a"))
        #expect(made.element(for: id("b")) == key("b"))
        #expect(made.element(for: id("missing")) == nil)
        let hidden = map(["g"], ["g": node(.group, nil, ["e"]), "e": node(.group)])
        #expect(hidden.element(for: id("g")) == nil && hidden.element(for: id("e")) == nil)
    }

    // MARK: Task 6, found on the real demo trees

    /// **A list row with a press is its content, not an extra element (`UV-B` 5.1 item 3, 5.3).** The real `List` tree
    /// (`controls` and the outline demo) has a press on each row; the row's content already carries it, so a self element
    /// read the row twice ("Row 0, button", then "Row 0"). SwiftUI exposes a row's content elements only. A data table's row
    /// keeps its element: its cells take no actions, so the row's custom actions need a carrier.
    /// Mutation: allow the self element for `.row` again (the first assertion).
    @Test func aListRowWithAPressIsItsContentNotAnExtraElement() {
        let nodes: [String: AccessibilityNode] = [
            "row": node(.row, nil, ["t"], actions: .press) { $0.isSelectable = true; $0.customActions = ["Archive"] },
            "t": node(.staticText, "Row 0")
        ]
        let made = map(["row"], nodes)
        #expect(made.item(key("row", .itself)) == nil, "no self element")
        let all = elements(made)
        #expect(all.map { $0.0 } == [key("t")] && all[0].1.activation == .press(id("row")))
        #expect(all[0].1.customActions.map(\.name) == ["Archive"])
        // a row of a data table still has its element
        let table = map(["t"], ["t": node(.table, nil, ["r"]) { $0.rowCount = 1; $0.columnCount = 1 },
                                "r": node(.row, nil, ["c"], actions: .press) { $0.rowIndex = 0; $0.customActions = ["Archive"] },
                                "c": node(.cell, "Cell") { $0.rowIndex = 0; $0.columnIndex = 0 }])
        #expect(table.item(key("r", .itself))?.customActions.map(\.name) == ["Archive"])
    }

    /// **Named actions are listed last declared first, as SwiftUI lists them (spec 2.3).** The request keeps the declared
    /// index. Mutation: list them in declared order.
    @Test func customActionsAreListedLastDeclaredFirst() {
        let item = only("n", node(.button, "Doc", actions: [.press, .showMenu]) { $0.customActions = ["A", "B", "C"] })
        #expect(item.customActions.map(\.name) == ["C", "B", "A", "Show Menu"])
        #expect(item.customActions.map(\.request) == [.customAction(id("n"), 2), .customAction(id("n"), 1), .customAction(id("n"), 0),
                                                       .showMenu(id("n"))])
        // a row's own actions are reversed too, after the element's own
        let nodes: [String: AccessibilityNode] = [
            "row": node(.row, nil, ["t"]) { $0.isSelectable = true; $0.customActions = ["X", "Y"] },
            "t": node(.staticText, "T") { $0.customActions = ["P", "Q"] }
        ]
        let content = map(["row"], nodes).item(key("t"))
        #expect(content?.customActions.map(\.name) == ["Q", "P", "Y", "X"])
    }

    /// **An outline row's content is a header as well as a button (spec 2.3: SwiftUI gives button and header).** The first
    /// element only, with the expanded status; a plain row's content is no header. Mutation: drop `.header`.
    @Test func anOutlineRowsFirstElementIsAHeader() {
        let nodes: [String: AccessibilityNode] = [
            "row": node(.row, nil, ["cell"], actions: .collapse) { $0.outlineLevel = 0; $0.isExpanded = true },
            "cell": node(.cell, nil, ["tri", "t1", "t2"]),
            "tri": node(.disclosureTriangle, nil, value: "1", actions: .press),
            "t1": node(.staticText, "Folder"), "t2": node(.staticText, "3 items")
        ]
        let all = elements(map(["row"], nodes))
        #expect(all[0].1.traits == [.staticText, .button, .header])
        #expect(all[1].1.traits == [.staticText, .button], "no header on the second")
        // a row whose press is a plain press (the real outline demo's) gets the button too
        let pressed = map(["row"], ["row": node(.row, nil, ["t"], actions: [.press, .collapse]) { $0.outlineLevel = 0; $0.isExpanded = true; $0.isSelectable = true },
                                    "t": node(.staticText, "Folder")])
        #expect(pressed.item(key("t"))?.traits == [.staticText, .button, .header] && pressed.item(key("t"))?.activation == .press(id("row")))
        let leaf = map(["row"], ["row": node(.row, "File") { $0.outlineLevel = 1; $0.isSelectable = true }])
        #expect(leaf.item(key("row"))?.traits.contains(.header) == false, "a leaf outline row has nothing to expand")
        let plain = map(["row"], ["row": node(.row, nil, ["t"]) { $0.isSelectable = true }, "t": node(.staticText, "T")])
        #expect(plain.item(key("t"))?.traits == .staticText)
    }
}

// MARK: - hosted native views (iOS stage 5 L7, `UR-I`, `NV-I`)

private func mapWithNative(_ roots: [String], _ nodes: [String: AccessibilityNode], native: [String: UInt64]) -> TouchAccessibilityMap {
    var tree = AccessibilityTree(roots: roots.map(id), nodes: Dictionary(uniqueKeysWithValues: nodes.map { (id($0.key), $0.value) }),
                                 geometry: [:], focused: nil)
    tree.nativeViews = Dictionary(uniqueKeysWithValues: native.map { (id($0.key), NativeViewToken(rawValue: $0.value)) })
    return TouchAccessibilityMap(tree)
}

@Suite struct TouchAccessibilityMapNativeViewTests {
    /// **A hosted view's node is one element in its place among its siblings (`UR-I`).** The node is a bare group the core records
    /// for the view, which the map would drop as a label-less empty group. Mutation: ignore `nativeViews` in `build`.
    @Test func aHostedViewsNodeIsAnElementInItsPlaceAmongItsSiblings() {
        let nodes = [
            "page": node(.group, nil, ["above", "hosted", "below"]),
            "above": node(.button, "Above"),
            "hosted": node(.group),
            "below": node(.button, "Below")
        ]
        let made = mapWithNative(["page"], nodes, native: ["hosted": 7])
        let found = elements(made)
        #expect(found.map(\.0) == [key("above"), key("hosted"), key("below")])
        let item = found[1].1
        #expect(item.isElement && item.children.isEmpty && item.traits.isEmpty)
        #expect(item.activation == nil && item.customActions.isEmpty)
        let plain = elements(mapWithNative(["page"], nodes, native: [:]))
        #expect(plain.map(\.0) == [key("above"), key("below")], "without the entry the empty group is dropped, as before")
    }

    /// **A native node keeps no children and no traits whatever its role or content says (`UR-I`).** A hosted node that somehow
    /// carries a pressable child still reads as one element. Mutation: let the native node fall through to the group path.
    @Test func aHostedNodeHasNoChildrenOfItsOwn() {
        let nodes = [
            "hosted": node(.group, "Chart", ["inner"], actions: .press),
            "inner": node(.button, "Inner")
        ]
        let made = mapWithNative(["hosted"], nodes, native: ["hosted": 1])
        let found = elements(made)
        #expect(found.map(\.0) == [key("hosted")])
        #expect(found[0].1.label == "Chart")
        #expect(found[0].1.traits.isEmpty && found[0].1.children.isEmpty)
        #expect(made.item(key("inner")) == nil)
    }

    /// **A hidden hosted node is absent (`UR-I`).** The core drops a hidden node from the tree; a stale `nativeViews` entry for an id
    /// with no node makes no item and no root. Mutation: make an item for the entry without looking the node up.
    @Test func aHiddenHostedNodeIsAbsent() {
        let nodes = ["page": node(.group, nil, ["only"]), "only": node(.button, "Only")]
        let made = mapWithNative(["page"], nodes, native: ["gone": 3])
        #expect(elements(made).map(\.0) == [key("only")])
        #expect(made.item(key("gone")) == nil)
    }
}
