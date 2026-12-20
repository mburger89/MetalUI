import Foundation
import MetalUI
import MetalUITestSupport
import MetalUITesting
import Testing

// Record 477 (probe `swiftui-container-identifier.swift`): where an `accessibilityIdentifier(_:)` written on a container lands.
// SwiftUI: on a VStack, Group or custom View it overwrites each descendant element's own identifier (`V1`..`V2`, `C1`, `P1`);
// on a ScrollView, however it is reached (behind `.frame`, `.padding`, a custom View, a VStack, written twice) it names the
// scroller's own AXScrollArea and every descendant keeps its own identifier and role (`S1`, `W1`..`W6`, `P2`, `P3`).

private struct Pair: Component {
    var content: some ElementGroup {
        VStack {
            Text("a").accessibilityIdentifier("a")
            Button("b") {}.accessibilityIdentifier("b")
        }
    }
}

private struct Scroller: Component {
    var content: some ElementGroup {
        ScrollView { Pair() }
    }
}

private struct Palette: Component {
    let combine: Bool
    var content: some ElementGroup {
        ScrollView {
            VStack {
                ForEach(0..<3, id: \.self) { index in
                    if combine {
                        Button("row\(index)") {}.accessibilityElement(children: .combine).accessibilityIdentifier("r\(index)")
                    } else {
                        Button("row\(index)") {}.accessibilityIdentifier("r\(index)")
                    }
                }
            }
        }
        .accessibilityIdentifier("palette")
    }
}

@MainActor private func expectScrollerNamed(_ window: TestWindow, _ name: String = "c") throws {
    let area = try window.element(identifier: name)
    let a = try window.element(identifier: "a")
    let b = try window.element(identifier: "b")
    #expect(a.role == AccessibilityRole.staticText)
    #expect(b.role == AccessibilityRole.button)
    #expect(try window.elements(where: { $0.identifier == name }).count == 1)
    #expect(area.role == AccessibilityRole.group)
    #expect(area.children.contains(a.id) && area.children.contains(b.id), "the scroller holds its content")
}

/// `S1`: the member form (SP-N), kept as the control.
@Test @MainActor func anIdentifierOnTheScrollViewItselfLeavesTheChildrenTheirs() throws {
    try expectScrollerNamed(harnessWindow { ScrollView { Pair() }.accessibilityIdentifier("c") })
}

/// `W1`: `.frame` between the scroller and the identifier. Mutation: the generic modifier distributes (reds this).
@Test @MainActor func anIdentifierAfterAFrameOnAScrollViewNamesTheScroller() throws {
    try expectScrollerNamed(harnessWindow { ScrollView { Pair() }.frame(width: 200, height: 200).accessibilityIdentifier("c") })
}

/// `W2`: `.padding` between.
@Test @MainActor func anIdentifierAfterAPaddingOnAScrollViewNamesTheScroller() throws {
    try expectScrollerNamed(harnessWindow { ScrollView { Pair() }.padding(4).accessibilityIdentifier("c") })
}

/// `W3`: a custom component whose body is the scroller.
@Test @MainActor func anIdentifierOnAComponentWrappingAScrollViewNamesTheScroller() throws {
    try expectScrollerNamed(harnessWindow { VStack { Scroller() }.accessibilityIdentifier("c") })
}

/// `W4`: a stack around the scroller.
@Test @MainActor func anIdentifierOnAStackAroundAScrollViewNamesTheScroller() throws {
    try expectScrollerNamed(harnessWindow { VStack { ScrollView { Pair() } }.accessibilityIdentifier("c") })
}

/// `W5`: written twice, the outer wins.
@Test @MainActor func theOuterOfTwoIdentifiersOnAScrollViewNamesTheScroller() throws {
    let window = try harnessWindow { ScrollView { Pair() }.accessibilityIdentifier("s").accessibilityIdentifier("c") }
    try expectScrollerNamed(window)
    #expect(throws: (any Error).self) { try window.element(identifier: "s") }
}

/// `W6`: `.frame` after the identifier.
@Test @MainActor func anIdentifierBeforeAFrameOnAScrollViewNamesTheScroller() throws {
    try expectScrollerNamed(harnessWindow { ScrollView { Pair() }.accessibilityIdentifier("c").frame(width: 200, height: 200) })
}

/// `S2`/`S1b`: a scroller whose children have none still has the id on itself only, and a child with none stays anonymous.
@Test @MainActor func aScrollViewIdentifierIsNotInheritedByChildrenWithNone() throws {
    let window = try harnessWindow { ScrollView { VStack { Text("a"); Button("b") {} } }.frame(width: 200, height: 200).accessibilityIdentifier("c") }
    #expect(try window.elements(where: { $0.identifier == "c" }).count == 1)
}

/// `P2`/`P3`: the palette shape: every row keeps its id and its button role, with no `.combine`.
@Test(arguments: [false, true]) @MainActor func aPaletteOfIdentifiedButtonsKeepsEachIdAndRole(combine: Bool) throws {
    let window = try harnessWindow { VStack { Palette(combine: combine) } }
    _ = try window.element(identifier: "palette")
    for index in 0..<3 {
        let row = try window.element(identifier: "r\(index)")
        #expect(row.role == AccessibilityRole.button)
    }
}

/// `V1`/`G1`/`C1`/`V2`: a stack or custom view overwrites (SwiftUI does; `DA-A`), kept as the control.
@Test @MainActor func aStackIdentifierStillOverwritesItsChildren() throws {
    let window = try harnessWindow { VStack { Pair() }.accessibilityIdentifier("c") }
    #expect(try window.elements(where: { $0.identifier == "c" }).count == 2)
    #expect(throws: (any Error).self) { try window.element(identifier: "a") }
}

/// `P1`: a palette of identified buttons under a stack identifier all read the stack's id and stay buttons.
@Test @MainActor func aStackOfIdentifiedButtonsUnderAStackIdentifierReadsTheContainersIdAndKeepsTheRole() throws {
    let window = try harnessWindow {
        VStack { ForEach(0..<3, id: \.self) { Button("row\($0)") {}.accessibilityIdentifier("r\($0)") } }.accessibilityIdentifier("c")
    }
    let all = try window.elements(where: { $0.identifier == "c" })
    #expect(all.count == 3)
    #expect(all.allSatisfy { $0.role == AccessibilityRole.button })
}

// MARK: - Cost

/// A scroller of rows, with `ids` (an identifier on each row, none on a container) or none.
private struct CostRows: Component {
    let ids: Bool
    var content: some ElementGroup {
        ScrollView {
            VStack {
                ForEach(0..<12, id: \.self) { index in
                    if ids { Text("row \(index)").accessibilityIdentifier("r\(index)") } else { Text("row \(index)") }
                }
            }
        }
    }
}

/// **DA-D, the cost rule.** An app with no container identifier, with or without an accessibility client, costs master's element requests
/// (an idle frame) and no more allocations than master's measured at this fixture: the stand-ins are looked for only when a plain
/// container declared an identifier. Mutation: look for them always (`handsIdentifierDown` forced `true`) adds allocations while a client collects.
@Test(arguments: [false, true], [false, true]) @MainActor func aScrollerWithNoContainerIdentifierCostsWhatItDid(ids: Bool, client: Bool) throws {
    let window = try harnessWindow(size: sz(300, 200), options: .init(accessibilityClientActive: client)) { VStack { CostRows(ids: ids) } }
    for _ in 0..<3 { window.window.setNeedsRedraw(); window.tick() }
    window.resetFrameWork()
    window.window.setNeedsRedraw(); window.tick()
    #expect(window.lastFrameWork.elementRequests == 14, "requests \(window.lastFrameWork.elementRequests)")
    #if canImport(Darwin)
    // Master's, measured at this fixture on `64af4b2e`: 1765, 2320, 1865, 2357 (`<=`: a few differ between machines).
    let ceiling = switch (ids, client) { case (false, false): 1765; case (false, true): 2320; case (true, false): 1865; case (true, true): 2357 }
    let allocations = try #require(countAllocations { window.window.setNeedsRedraw(); window.tick() })
    #expect(allocations <= ceiling, "allocations \(allocations) against master's \(ceiling)")
    #endif
}

/// A scroller that no identifier reaches publishes no node of its own, though another container in the window declared one
/// (the stand-in is dropped). Mutation: publish a stand-in that inherited nothing.
@Test @MainActor func aScrollerBesideAnIdentifiedContainerPublishesNoNodeOfItsOwn() throws {
    let window = try harnessWindow {
        VStack {
            VStack { Text("q") }.accessibilityIdentifier("c")
            ScrollView { Text("z") }
        }
    }
    #expect(try window.elements(where: { $0.role == AccessibilityRole.group }).isEmpty)
    _ = try window.element(identifier: "c")
}
