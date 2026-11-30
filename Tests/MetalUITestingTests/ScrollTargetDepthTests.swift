import Foundation
@testable import MetalUI
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import Testing

// Record 457 (`SP-Q`): which `ForEach` elements are scroll targets under `scrollTargetLayout()`, and what a binding of
// another type reads (probe `docs/probes/swiftui-scroll-target-depth.swift`, arms `TD1`..`TD5c`). The figures are the
// probe's: the ids SwiftUI wrote with four sections (Int 1...4) of a 40 point header and three 40 point rows in a 200 point
// window (content 640, the id changes at the midpoints 80, 240 and 400), and six rows of 100 (changes at 50, 150, 250, 350).

@MainActor private final class IntBox {
    var id: Int?
    var writes = 0
    var binding: Binding<Int?> { Binding(get: { self.id }, set: { self.id = $0; self.writes += 1 }) }
}

@MainActor private func settle(_ window: TestWindow, frames: Int = 4) {
    for _ in 0..<frames { window.tick() }
}

/// Scrolls to `offset` from the top and lets the frames run.
@MainActor private func scroll(_ window: TestWindow, to offset: Float) {
    window.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: 5000)
    settle(window)
    if offset > 0 { window.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -offset) }
    settle(window)
}

private enum Rows { case plain, strings, intsFrom100 }

/// Alloy's shape: sections of a header and three rows, the outer `ForEach` under `scrollTargetLayout()` on the outer stack,
/// the rows a nested `ForEach` whose ids are `rows` and whose stack carries a layout of its own if `innerLayout`.
@MainActor private func sections(_ box: IntBox, rows: Rows, innerLayout: Bool = false, outerLayout: Bool = true) throws -> TestWindow {
    let binding = box.binding
    return try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ProposalScrollView {
                VStack(spacing: Pixels(0)) {
                    ForEach(1...4, id: \.self) { section in
                        SectionBody(section: section, rows: rows, innerLayout: innerLayout)
                    }
                }.scrollTargetLayout(isEnabled: outerLayout)
            }.scrollPosition(id: binding)
        }
    }
}

private struct SectionBody: Component {
    let section: Int
    let rows: Rows
    let innerLayout: Bool
    var content: some ElementGroup {
        VStack(spacing: Pixels(0)) {
            ProposalText("header \(section)").frame(height: Pixels(40))
            switch rows {
            case .plain:
                ForEach(0..<3) { row in ProposalText("s\(section) r\(row)").frame(height: Pixels(40)) }
            case .strings:
                ForEach((0..<3).map { "s\(section)r\($0)" }, id: \.self) { name in ProposalText(name).frame(height: Pixels(40)) }
            case .intsFrom100:
                ForEach((0..<3).map { section * 100 + $0 + 1 }, id: \.self) { id in ProposalText("row \(id)").frame(height: Pixels(40)) }
            }
        }.scrollTargetLayout(isEnabled: innerLayout)
    }
}

private let sectionOffsets: [(Float, Int)] = [(70, 1), (90, 2), (200, 2), (230, 2), (250, 3), (390, 3), (410, 4), (440, 4)]

/// The ids the sections read at the offsets of `sectionOffsets`, one window.
@MainActor private func readSections(_ window: TestWindow, _ box: IntBox) -> [Int?] {
    settle(window)
    return sectionOffsets.map { offset, _ in scroll(window, to: offset); return box.id }
}

/// **SP-Q, `TD1` (Alloy's repro).** Sections with Int ids, rows with String ids in a nested `ForEach`: the binding follows the
/// sections (2 at 90 and at 200, where a row of section 2 starts at the viewport's top) and never goes nil or sticks on the first.
/// Mutation: `notesScrollTargets` back to a depth counter (`scrollTargetLimit` compare removed): the rows are targets, the
/// nearest one at 90 is a String and the Int binding drops it.
@Test @MainActor func nestedStringRowsDoNotStopTheBindingFollowingTheSections() throws {
    let box = IntBox()
    let window = try sections(box, rows: .strings)
    #expect(readSections(window, box) == sectionOffsets.map(\.1))
}

/// **SP-Q, `TD2`.** Rows with Int ids from a disjoint range are not targets either: no row id is ever read (a row of section 2 is
/// nearest at 200, and the binding reads 2). Mutation: as `TD1`.
@Test @MainActor func nestedIntRowsAreNeverTheBindingsValue() throws {
    let box = IntBox()
    let window = try sections(box, rows: .intsFrom100)
    #expect(readSections(window, box) == sectionOffsets.map(\.1))
    // a sweep: no value of the rows' range at any offset
    var seen = Set<Int>()
    for offset in stride(from: Float(0), through: 440, by: 20) { scroll(window, to: offset); if let id = box.id { seen.insert(id) } }
    #expect(seen == [1, 2, 3, 4], "\(seen.sorted())")
}

/// **SP-Q, `TD3`.** A `scrollTargetLayout()` on the nested stack too does not make its rows targets: SwiftUI configures the
/// outermost layout (probe `TD3`: Int and String rows, never read). Mutation: the layout entry always sets the limit
/// (the inner layout wins and the rows are targets).
@Test @MainActor func aLayoutOnTheNestedStackDoesNotMakeItsRowsTargets() throws {
    for rows in [Rows.intsFrom100, .strings] {
        let box = IntBox()
        let window = try sections(box, rows: rows, innerLayout: true)
        #expect(readSections(window, box) == sectionOffsets.map(\.1), "\(rows)")
    }
}

/// **SP-Q, `TD3b`.** With no outer layout, a layout on the nested stack makes its three rows targets (101...303 in the probe, a
/// new id every 40 points from the middle of the row before); the sections are not. Mutation: the layout opens only at depth 0
/// (the inner layouts are ignored: the binding stays nil).
@Test @MainActor func aLayoutOnTheNestedStackAloneMakesItsRowsTargets() throws {
    let box = IntBox()
    let window = try sections(box, rows: .intsFrom100, innerLayout: true, outerLayout: false)
    settle(window)
    var seen = Set<Int>()
    for offset in stride(from: Float(0), through: 440, by: 10) { scroll(window, to: offset); if let id = box.id { seen.insert(id) } }
    #expect(seen == [101, 102, 103, 201, 202, 203, 301, 302, 303], "\(seen.sorted())")
    scroll(window, to: 100)   // row 102 starts at 80 and 103 at 120 in section 1: nearest to 100 is 102 (tie, the earlier)
    #expect(box.id == 102 || box.id == 103, "\(String(describing: box.id))")
}

/// The window of `TD4`: six rows of 100 in a 200 point window, `content` laying out the rows' `ForEach` in the shape under test.
@MainActor private func sixRows<Content: ElementGroup>(_ box: IntBox, @ElementBuilder _ content: @escaping () -> Content) throws -> TestWindow {
    let binding = box.binding
    return try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ProposalScrollView {
                VStack(spacing: Pixels(0)) { content() }.scrollTargetLayout()
            }.scrollPosition(id: binding)
        }
    }
}

private let sixRowOffsets: [(Float, Int)] = [(40, 1), (60, 2), (140, 2), (160, 3), (240, 3), (260, 4), (340, 4), (360, 5), (400, 5)]

@MainActor private func readSixRows(_ window: TestWindow, _ box: IntBox) -> [Int?] {
    settle(window)
    return sixRowOffsets.map { offset, _ in scroll(window, to: offset); return box.id }
}

private struct SixRows: Component {
    var content: some ElementGroup {
        ForEach(1...6, id: \.self) { id in ProposalText("r\(id)").frame(height: Pixels(100)) }
    }
}

/// **SP-Q, `TD4a`, `TD4d`, `TD4e`, `TD4f`.** A `ForEach` that is a direct child of the layout's container is a target: plain
/// (the control), under an `if`, inside another `ForEach`, and in a component's content. Mutation: the compare in
/// `notesScrollTargets` is `==` the limit minus one (every one of these reads nil).
@Test @MainActor func aForEachAtTheContainersLevelIsATargetThroughAnIfAComponentAndAForEach() throws {
    let expected = sixRowOffsets.map(\.1)
    var shapes: [(String, IntBox, TestWindow)] = []
    let direct = IntBox()
    shapes.append(("direct", direct, try sixRows(direct) { ForEach(1...6, id: \.self) { ProposalText("r\($0)").frame(height: Pixels(100)) } }))
    let branch = IntBox()
    shapes.append(("if", branch, try sixRows(branch) {
        if branch.writes >= 0 { ForEach(1...6, id: \.self) { ProposalText("r\($0)").frame(height: Pixels(100)) } }
    }))
    let nested = IntBox()
    shapes.append(("ForEach in ForEach", nested, try sixRows(nested) {
        ForEach(0..<2, id: \.self) { outer in
            ForEach((1...3).map { $0 + outer * 3 }, id: \.self) { ProposalText("r\($0)").frame(height: Pixels(100)) }
        }
    }))
    let component = IntBox()
    shapes.append(("component", component, try sixRows(component) { SixRows() }))
    for (name, box, window) in shapes {
        #expect(readSixRows(window, box) == expected, "\(name)")
    }
}

/// **SP-Q, `TD4c`.** A `ForEach` inside a plain child `VStack` of the layout is not a target: the binding is never written.
/// Mutation: `notesScrollTargets` ignoring the stack depth (the control reads 1...5).
@Test @MainActor func aForEachInAPlainChildStackIsNotATarget() throws {
    let box = IntBox()
    let window = try sixRows(box) {
        VStack(spacing: Pixels(0)) { ForEach(1...6, id: \.self) { ProposalText("r\($0)").frame(height: Pixels(100)) } }
    }
    settle(window)
    for offset in stride(from: Float(0), through: 400, by: 20) { scroll(window, to: offset) }
    #expect(box.id == nil && box.writes == 0, "\(String(describing: box.id)), \(box.writes) writes")
}

/// **SP-Q, `TD3c`.** A layout nested under a plain stack of the scroll content works on its own: its six rows read 1...5 (the
/// sixth cannot reach the leading edge). Mutation: the layout opens only when the stack is empty.
@Test @MainActor func aLayoutUnderAPlainStackInTheScrollContentIsTheLayout() throws {
    let box = IntBox()
    let binding = box.binding
    let window = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ProposalScrollView {
                VStack(spacing: Pixels(0)) {
                    ProposalText("top").frame(height: Pixels(60))
                    VStack(spacing: Pixels(0)) {
                        ForEach(1...6, id: \.self) { ProposalText("r\($0)").frame(height: Pixels(100)) }
                    }.scrollTargetLayout()
                }
            }.scrollPosition(id: binding)
        }
    }
    settle(window)
    var seen = Set<Int>()
    for offset in stride(from: Float(0), through: 460, by: 20) { scroll(window, to: offset); if let id = box.id { seen.insert(id) } }
    #expect(seen == [1, 2, 3, 4, 5], "\(seen.sorted())")
}

/// **SP-Q, `TD1`, lazy.** Alloy's shape in a `LazyVStack` (the sections lazy units, each a stack with a nested `ForEach`): the
/// binding follows the sections as in the eager shape (Int rows from 100, so a noted row would be read). Mutation:
/// `notesScrollTargets` loses its stack compare (`scrollTargetLimit >= 0`).
@Test @MainActor func aLazyStacksNestedRowsAreNotTargetsEither() throws {
    let box = IntBox()
    let binding = box.binding
    let window = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ProposalScrollView {
                LazyVStack(spacing: Pixels(0)) {
                    ForEach(1...4, id: \.self) { SectionBody(section: $0, rows: .intsFrom100, innerLayout: false) }
                }.scrollTargetLayout()
            }.scrollPosition(id: binding)
        }
    }
    #expect(readSections(window, box) == sectionOffsets.map(\.1))
}

/// **SP-Q, `TD4c`, lazy.** A `LazyVStack` that is a child of the layout's stack is a nested container: its `ForEach` units are not
/// targets, the layout's own `ForEach` is. Mutation: `notesLazyScrollTargets` compares `<=` (the nested lazy stack's units are noted).
@Test @MainActor func aLazyStackInsideTheLayoutDoesNotMakeItsUnitsTargets() throws {
    let box = IntBox()
    let binding = box.binding
    let window = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ProposalScrollView {
                VStack(spacing: Pixels(0)) {
                    LazyVStack(spacing: Pixels(0)) {
                        ForEach(1...6, id: \.self) { ProposalText("r\($0)").frame(height: Pixels(100)) }
                    }
                }.scrollTargetLayout()
            }.scrollPosition(id: binding)
        }
    }
    settle(window)
    for offset in stride(from: Float(0), through: 400, by: 20) { scroll(window, to: offset) }
    #expect(box.id == nil && box.writes == 0, "\(String(describing: box.id)), \(box.writes) writes")
}

// MARK: the binding's type

@MainActor private final class StringBox {
    var id: String?
    var writes = 0
    var binding: Binding<String?> { Binding(get: { self.id }, set: { self.id = $0; self.writes += 1 }) }
}

/// **SP-Q, `TD5`.** Single level, String ids, an `Int?` binding: it stays nil, and is never written (a write of nil over a value
/// the app set would be a change). The control, a `String?` binding on the same content, reads a..e. Mutation: the report
/// without the type filter (the registry writes the target's id through the failed cast: `writes` 1 or more).
@Test @MainActor func targetsOfAnotherTypeNeverReachTheBinding() throws {
    let ids = ["a", "b", "c", "d", "e", "f"]
    let int = IntBox()
    let intBinding = int.binding
    let window = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ProposalScrollView {
                VStack(spacing: Pixels(0)) {
                    ForEach(ids, id: \.self) { ProposalText($0).frame(height: Pixels(100)) }
                }.scrollTargetLayout()
            }.scrollPosition(id: intBinding)
        }
    }
    settle(window)
    for offset in stride(from: Float(0), through: 400, by: 20) { scroll(window, to: offset) }
    #expect(int.id == nil && int.writes == 0, "\(String(describing: int.id)), \(int.writes) writes")
    let string = StringBox()
    let stringBinding = string.binding
    let control = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ProposalScrollView {
                VStack(spacing: Pixels(0)) {
                    ForEach(ids, id: \.self) { ProposalText($0).frame(height: Pixels(100)) }
                }.scrollTargetLayout()
            }.scrollPosition(id: stringBinding)
        }
    }
    settle(control)
    scroll(control, to: 160)
    #expect(string.id == "c")
    scroll(control, to: 360)
    #expect(string.id == "e")
}

/// **SP-Q, `TD5c`.** Int 1, String x, String y, Int 4, 5, 6 of 100 each with an `Int?` binding: the Strings are skipped, so 1 holds
/// until 150 (the middle of 1 and 4) and 4 leads from there, where a binding stuck on the last Int would hold 1 to 250.
/// Mutation: the filter is applied after the nearest is chosen (1 holds at 160).
@Test @MainActor func aTargetOfAnotherTypeIsSkippedNotAStopForTheNearest() throws {
    let box = IntBox()
    let binding = box.binding
    let window = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ProposalScrollView {
                VStack(spacing: Pixels(0)) {
                    ForEach([1], id: \.self) { ProposalText("r\($0)").frame(height: Pixels(100)) }
                    ForEach(["x", "y"], id: \.self) { ProposalText($0).frame(height: Pixels(100)) }
                    ForEach(4...6, id: \.self) { ProposalText("r\($0)").frame(height: Pixels(100)) }
                }.scrollTargetLayout()
            }.scrollPosition(id: binding)
        }
    }
    settle(window)
    scroll(window, to: 140); #expect(box.id == 1, "\(String(describing: box.id))")
    scroll(window, to: 160); #expect(box.id == 4, "\(String(describing: box.id))")
    scroll(window, to: 360); #expect(box.id == 5, "\(String(describing: box.id))")
}

// MARK: cost

/// The frame counts of Alloy's nested-sections shape, bound and unbound, idle and one wheel step (twice, so a second wheel step
/// is also measured). Run with `SWIFT_DETERMINISTIC_HASHING=1`; the pins are master's (`1030f5d9`, measured in a scratch
/// worktree with this very test, which uses no API the change added).
private struct Cost: Equatable { var requests: Int; var allocations: Int }

@MainActor private func nestedCost(bound: Bool) throws -> (idle: Cost, wheel: Cost) {
    let box = IntBox()
    let binding = box.binding
    let window = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            if bound {
                ProposalScrollView {
                    VStack(spacing: Pixels(0)) {
                        ForEach(1...4, id: \.self) { SectionBody(section: $0, rows: .strings, innerLayout: false) }
                    }.scrollTargetLayout()
                }.scrollPosition(id: binding)
            } else {
                ProposalScrollView {
                    VStack(spacing: Pixels(0)) {
                        ForEach(1...4, id: \.self) { SectionBody(section: $0, rows: .strings, innerLayout: false) }
                    }
                }
            }
        }
    }
    settle(window, frames: 8)
    func measure(_ body: () -> Void) throws -> Cost {
        var allocations = 0
        #if canImport(Darwin)
        allocations = try #require(countAllocations { body() })
        #else
        body()
        #endif
        return Cost(requests: window.lastFrameWork.elementRequests, allocations: allocations)
    }
    let idle = try measure { window.window.setNeedsRedraw(); window.tick() }
    _ = try measure { window.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -30) }
    let wheel = try measure { window.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -30) }
    return (idle, wheel)
}

/// **SP-Q.** Alloy's shape costs what master's did and no more: element requests equal and allocations at most master's in an idle
/// frame and a wheel step, with and without the position binding (a window that does not use `scrollPosition` pays nothing for
/// the new per-`ForEach` compare; the bound one notes fewer targets).
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds every frame twice, so allocations are not comparable")) @MainActor func aNestedSectionsFrameCostsNoMoreThanMasters() throws {
    let plain = try nestedCost(bound: false)
    let bound = try nestedCost(bound: true)
    #expect(plain.idle.requests == 38 && plain.wheel.requests == 38 && bound.idle.requests == 38 && bound.wheel.requests == 38,
            "requests: \(plain), \(bound)")
    #if canImport(Darwin)
    // Master's allocations (measured in a scratch worktree at `1030f5d9` with this test alone, `--no-parallel`).
    #expect(plain.idle.allocations <= 2970, "plain idle \(plain.idle.allocations)")
    #expect(plain.wheel.allocations <= 3175, "plain wheel \(plain.wheel.allocations)")
    #expect(bound.idle.allocations <= 3118, "bound idle \(bound.idle.allocations)")
    #expect(bound.wheel.allocations <= 3480, "bound wheel \(bound.wheel.allocations)")
    #endif
}
