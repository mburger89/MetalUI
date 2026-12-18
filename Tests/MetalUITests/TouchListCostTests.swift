import Testing
import Foundation
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import MetalUIPlatform
@testable import MetalUI

// What the iOS list rows cost a desktop window (`UC-E`, spec §2.3): nothing. The literals were measured on this branch's
// base `d4d9ee3f` (before the list engine read `usesTouchStyles`) with `SWIFT_DETERMINISTIC_HASHING=1`.

private struct Counts: Equatable, CustomStringConvertible {
    var requests = 0, allocations = 0
    var description: String { "requests \(requests), allocations \(allocations)" }
}

private struct Node: Identifiable {
    var id: Int
    var kids: [Node]?
}

private func nodes() -> [Node] { (0..<100).map { Node(id: $0, kids: $0.isMultiple(of: 5) ? [Node(id: 1000 + $0), Node(id: 2000 + $0)] : nil) } }

@MainActor private final class Open {
    var set: Set<Int> = [0, 5]
    func binding(_ id: Int) -> Binding<Bool> {
        Binding(get: { self.set.contains(id) }, set: { if $0 { self.set.insert(id) } else { self.set.remove(id) } })
    }
}

private struct Folder: Component {
    let node: Node
    let model: Open
    @ElementBuilder var content: some ElementGroup {
        if let kids = node.kids {
            DisclosureGroup(isExpanded: model.binding(node.id)) {
                ForEach(kids) { Folder(node: $0, model: model) }
            } label: { Text("Folder \(node.id)") }
        } else {
            Text("Row \(node.id)")
        }
    }
}

@MainActor private func makeWindow(_ model: Open, _ selection: Binding<Int?>) throws -> TestWindow {
    let rows = nodes()
    return try TestWindow(size: Size(width: Pixels(260), height: Pixels(400))) {
        ProposalScrollView {
            List(selection: selection) { ForEach(rows) { Folder(node: $0, model: model) } }
        }
    }
}

/// **The desktop twin**: a content list of 100 rows with disclosure groups, one selected, idle and after one scroll step.
/// Mutation: hand the touch metrics to the engine whatever the idiom (rows are 52 high and the request pins move); add a
/// request or an allocation to a desktop row (the literals).
@MainActor @Test func theDesktopListCostsWhatItDid() throws {
    let model = Open()
    var selected: Int? = 3
    let w = try makeWindow(model, Binding(get: { selected }, set: { selected = $0 }))
    defer { withExtendedLifetime(w) {} }
    for _ in 0..<5 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.advance(by: 0.05) })
    let idle = Counts(requests: w.lastFrameWork.elementRequests, allocations: allocations)
    var step = Counts()
    let stepAllocations = try #require(countAllocations {
        w.scroll(at: Point(x: Pixels(100), y: Pixels(100)), byDeltaX: 0, deltaY: -40)
        w.advance(by: 0.05)
    })
    step = Counts(requests: w.lastFrameWork.elementRequests, allocations: stepAllocations)
    // Measured on this branch's base `d4d9ee3f` (28 / 17588 idle, 29 / 35631 a scroll step); both exact on requests, at most the
    // base's allocations.
    #expect(idle.requests == 28, "base d4d9ee3f: 28: \(idle)")
    #expect(step.requests == 29, "base d4d9ee3f: 29: \(step)")
    // The allocation literals hold only under a fixed hash seed: CI's full run counted 17,615 and 35,688 with a random one (the same list on master
    // fails the same pins unhashed here), and 17,588 and 35,631 with `SWIFT_DETERMINISTIC_HASHING=1`, base and branch alike.
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(idle.allocations <= 17588, "base d4d9ee3f: 17588: \(idle)")
        #expect(step.allocations <= 35631, "base d4d9ee3f: 35631: \(step)")
    }
}
