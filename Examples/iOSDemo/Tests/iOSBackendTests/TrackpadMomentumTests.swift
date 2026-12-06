#if os(iOS)
import Testing
import MetalUI
import MetalUIPlatform
import UIKit
@testable import MetalUIUIKit

@MainActor
@Suite struct TrackpadMomentumTests {
    private func run(velocity: Point<Double>, until frames: Int = 600) -> [ScrollEvent] {
        var events: [ScrollEvent] = []
        let momentum = UIKitScrollMomentum { events.append($0) }
        momentum.start(velocity: velocity, at: Point(x: Pixels(10), y: Pixels(20)), modifiers: [], time: 100)
        var t = 100.0
        for _ in 0..<frames where momentum.isRunning { t += 1.0 / 60; momentum.step(at: t) }
        return events
    }

    @Test func momentumFollowsTheDecelerationFormula() {
        let events = run(velocity: Point(x: 0, y: 800))
        let sum = events.reduce(0.0) { $0 + Double($1.delta.y.value) }
        let limit = ScrollDeceleration(velocity: 800, rate: UIKitScrollMomentum.normalRate).offset(at: .infinity)
        #expect(abs(sum - limit) < 1, "emitted \(sum), the glide covers \(limit)")
        #expect(events.allSatisfy { $0.delta.x == 0 && $0.isPrecise && $0.phase == .none })
        #expect(events.first?.momentumPhase == .began)
        #expect(events.last?.momentumPhase == .ended)
        #expect(events.last?.delta.y == 0)
        #expect(events.dropFirst().dropLast().allSatisfy { $0.momentumPhase == .changed })
    }

    @Test func aNegativeVelocityGlidesBackwardsOnBothAxes() {
        let events = run(velocity: Point(x: -400, y: -300))
        #expect(events.reduce(0.0) { $0 + Double($1.delta.x.value) } < -150)
        #expect(events.reduce(0.0) { $0 + Double($1.delta.y.value) } < -100)
    }

    @Test func aSlowLiftStartsNoGlide() {
        #expect(run(velocity: Point(x: 0.2, y: -0.4)).isEmpty)
    }

    @Test func aNewGestureStopsMomentum() throws {
        let window = try UIKitTestSupport.window(points: CGSize(width: 400, height: 300), scale: 2)
        let view = window.hostView
        var events: [ScrollEvent] = []
        view.onInput = { if case .scrollWheel(let e) = $0 { events.append(e) }; return true }
        let p = Point(x: Pixels(50), y: Pixels(50))
        view.handleScroll(state: .began, translation: .zero, velocity: .zero, position: p, modifiers: [], timestamp: 1)
        view.handleScroll(state: .changed, translation: CGPoint(x: 0, y: 30), velocity: .zero, position: p, modifiers: [], timestamp: 1.01)
        view.handleScroll(state: .ended, translation: CGPoint(x: 0, y: 30), velocity: CGPoint(x: 0, y: 900), position: p, modifiers: [], timestamp: 1.02)
        #expect(view.momentum.isRunning)
        view.momentum.step(at: 1.05)
        view.momentum.step(at: 1.07)
        let before = events.count
        // The fingers come down again.
        view.handleScroll(state: .began, translation: .zero, velocity: .zero, position: p, modifiers: [], timestamp: 1.1)
        #expect(!view.momentum.isRunning)
        #expect(events[before].momentumPhase == .ended)
        #expect(events[before + 1].phase == .began)
        let after = events.count
        view.momentum.step(at: 1.2)
        #expect(events.count == after, "a stopped glide emits nothing")
        view.stopMomentum()
    }

    @MainActor @Test func aPanReportsDeltasThatSumToItsTranslation() throws {
        let window = try UIKitTestSupport.window(points: CGSize(width: 400, height: 300), scale: 2)
        let view = window.hostView
        var events: [ScrollEvent] = []
        view.onInput = { if case .scrollWheel(let e) = $0 { events.append(e) }; return true }
        let p = Point(x: Pixels(5), y: Pixels(6))
        view.handleScroll(state: .began, translation: CGPoint(x: 0, y: 4), velocity: .zero, position: p, modifiers: [.shift], timestamp: 1)
        view.handleScroll(state: .changed, translation: CGPoint(x: 3, y: 10), velocity: .zero, position: p, modifiers: [.shift], timestamp: 1.1)
        view.handleScroll(state: .ended, translation: CGPoint(x: 3, y: 10), velocity: .zero, position: p, modifiers: [.shift], timestamp: 1.2)
        #expect(events.map(\.phase) == [.began, .changed, .ended])
        #expect(events.reduce(0.0) { $0 + Double($1.delta.y.value) } == 10)
        #expect(events.reduce(0.0) { $0 + Double($1.delta.x.value) } == 3)
        #expect(events.allSatisfy { $0.isPrecise && $0.momentumPhase == .none && $0.modifiers == [.shift] })
        #expect(!view.momentum.isRunning)
    }
}
#endif
