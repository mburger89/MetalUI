import Foundation
import Testing
import Observation
import MetalUITestSupport
import MetalUICore
import MetalUILayout
import MetalUIScene
import MetalUITesting
@testable import MetalUI

// `RK-AX` (record 545): a child occurrence that re-arms its session while the enclosing one's window is closed
// consumes the enclosing occurrence's armed session, and the next write to what the enclosing one read draws nothing.

@Observable @MainActor private final class FlagModel { var flag = false }

/// A click changes its own `@State`: it alone re-evaluates, after the enclosing occurrence's record settled.
private struct AppearingChild: Component, @MainActor Equatable {
    @State var appeared = false
    var content: some ElementGroup {
        Box().frame(width: Pixels(appeared ? 12 : 10), height: Pixels(10)).background(Color.blue)
            .onTapGesture { appeared.toggle() }
    }
    static func == (l: AppearingChild, r: AppearingChild) -> Bool { true }
}

/// A plain component that reads the model, between the two occurrences.
private struct PlainReader: Component {
    let model: FlagModel
    var content: some ElementGroup {
        VStack(spacing: 0) {
            Box().frame(width: Pixels(model.flag ? 60 : 30), height: Pixels(5))
                .background(Color.red)
            AppearingChild().equatable()
        }
    }
}

private struct EquatableRow: Component, @MainActor Equatable {
    let model: FlagModel
    var content: some ElementGroup { PlainReader(model: model) }
    static func == (l: EquatableRow, r: EquatableRow) -> Bool { l.model === r.model }
}

@MainActor @Test func aDescendantThatReArmsDoesNotConsumeTheEnclosingOccurrencesObservation() async throws {
    let model = FlagModel()
    let window = try TestWindow(size: Size(width: Pixels(100), height: Pixels(60))) {
        VStack(spacing: 0) { EquatableRow(model: model).equatable() }
    }
    for _ in 0..<4 { window.window.setNeedsRedraw(); window.tick() }
    func widths() -> [Float] { window.scene.rects.map { Float($0.bounds.size.width) } }
    #expect(widths().contains(30), "drawn before the write: \(widths())")
    let child = try #require(window.scene.rects.first { Float($0.bounds.size.width) == 10 })
    window.click(at: Point(x: Pixels(Float(child.bounds.origin.x) + 5), y: Pixels(Float(child.bounds.origin.y) + 5)))
    for _ in 0..<3 { window.window.setNeedsRedraw(); window.tick() }
    #expect(widths().contains(12), "the child's own state was drawn: \(widths())")
    model.flag = true
    for _ in 0..<4 { await Task.yield() }
    window.tick()
    #expect(widths().contains(60), "drawn after the write: \(widths())")
}

private struct ToggleRows: Component {
    let models: [FlagModel]
    var content: some ElementGroup {
        VStack(spacing: 0) { ForEach(0..<models.count) { index in EquatableRow(model: models[index]).equatable() } }
    }
}

private struct Cost: CustomStringConvertible, Equatable {
    var requests: Int
    var allocations: Int
    var misses: Int
    var description: String { "\(requests)/\(allocations)/m\(misses)" }
}

@MainActor private func measured(_ window: TestWindow, _ step: () throws -> Void = {}) async throws -> Cost {
    try step()
    for _ in 0..<4 { await Task.yield() }
    window.window.setNeedsRedraw()
    let allocations = try #require(countAllocations { window.tick() })
    let work = window.lastFrameWork
    return Cost(requests: work.elementRequests, allocations: allocations, misses: work.retainedMisses)
}

private struct Costs {
    var idle, write, settle: Cost
    var clicks: [Cost]
    var stream: [Cost]
    var all: String { "idle \(idle) write \(write) settle \(settle) click \(clicks) stream \(stream)" }
}

/// Eight rows through an idle frame, a frame after a write a row reads, and the frames around a click on one row's child.
/// With `consumes` off the window runs master's code (`Window.testingConsumesFiredSessions`).
@MainActor private func costs(consumes: Bool) async throws -> Costs {
    let models = (0..<8).map { _ in FlagModel() }
    let window = try TestWindow(size: Size(width: Pixels(200), height: Pixels(200))) {
        VStack(spacing: 0) { ToggleRows(models: models) }
    }
    window.window.testingConsumesFiredSessions = consumes
    for _ in 0..<4 { _ = try await measured(window) }
    let idle = try await measured(window)
    let write = try await measured(window) { models[3].flag = true }
    let settle = try await measured(window)
    let child = try #require(window.scene.rects.first { Float($0.bounds.size.width) == 10 })
    let point = Point(x: Pixels(Float(child.bounds.origin.x) + 5), y: Pixels(Float(child.bounds.origin.y) + 5))
    var clicks: [Cost] = []
    clicks.append(try await measured(window) { window.click(at: point) })
    for _ in 0..<3 { clicks.append(try await measured(window)) }
    var stream: [Cost] = []
    for _ in 0..<4 { stream.append(try await measured(window) { window.click(at: point) }) }
    return Costs(idle: idle, write: write, settle: settle, clicks: clicks, stream: stream)
}

/// Rows whose child never re-arms under a closed window cost master's requests and allocations. Master is a window of the
/// same process with `RK-AX` off: allocation counts differ between macOS builds, so no number is pinned. The one click
/// frame that rebuilds the consumed occurrence is bounded at 200 allocations over master's (149 measured, record 545).
/// Skipped under verify mode, which builds every frame twice.
@MainActor @Test(.enabled(if: !retainedVerifiesFromEnvironment)) func aDescendantThatNeverReArmsCostsWhatItDid() async throws {
    _ = try await costs(consumes: false)   // one-time allocations of the process, charged to neither side
    let master = try await costs(consumes: false)
    let now = try await costs(consumes: true)
    let all = "now \(now.all) | master \(master.all)"
    for run in [master, now] {
        #expect([run.idle, run.write, run.settle].map(\.requests) == [1, 4, 1], "\(all)")
        #expect(run.stream.map(\.requests) == [1, 1, 1, 1], "\(all)")
    }
    // The one frame that costs more than master's 1: the consumed occurrence is built again (`RK-AX`).
    #expect(master.clicks.map(\.requests) == [1, 1, 1, 1], "\(all)")
    #expect(now.clicks.map(\.requests) == [4, 1, 1, 1], "\(all)")
    // Allocation counts repeat only under one hash seed.
    guard ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" else { return }
    #expect(now.idle.allocations <= master.idle.allocations && now.write.allocations <= master.write.allocations
                && now.settle.allocations <= master.settle.allocations, "\(all)")
    #expect(now.clicks[0].allocations <= master.clicks[0].allocations + 200, "\(all)")
    #expect(zip(now.clicks.dropFirst(), master.clicks.dropFirst()).allSatisfy { $0.allocations <= $1.allocations }, "\(all)")
    #expect(zip(now.stream, master.stream).allSatisfy { $0.allocations <= $1.allocations }, "\(all)")
}
