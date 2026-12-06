import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// Task 6 (`UK-F`): a second finger turns the touch session into a pinch that feeds `MagnifyGesture` through `.magnify`. The
// gesture's value is 1 plus the sum of the deltas, so each delta is the change in distance over the START distance. Each test
// names the mutation that reddens it.

@MainActor private final class PinchLog {
    var magnification: Double?
    var changes: [Double] = []
    var presses = 0
    var cancelled = 0
    var hovers = 0
    var looks: [Bool] = []
}

private struct LookStyle: ButtonStyle {
    let log: PinchLog
    func makeBody(configuration: Configuration) -> some ElementGroup {
        log.looks.append(configuration.isPressed)
        return configuration.label
    }
}

private struct PinchBox: Component {
    let log: PinchLog
    var content: some ElementGroup {
        Button("Go") { log.presses += 1 }.buttonStyle(LookStyle(log: log))
            .onHover { _ in log.hovers += 1 }
            .frame(width: Pixels(300), height: Pixels(300))
            .gesture(MagnifyGesture()
                .onChanged { log.changes.append($0.magnification) }
                .onEnded { log.magnification = $0.magnification })
    }
}

@MainActor private func pinchWindow(_ log: PinchLog) throws -> TestWindow {
    let w = try harnessWindow(size: sz(300, 300)) { VStack(spacing: 0) { PinchBox(log: log) } }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

/// Two fingers 100 points apart about (150, 150) spread to 200 over `steps` moves, then lift.
@MainActor private func spread(_ w: TestWindow, steps: Int, end: Float = 200, lift: Bool = true) {
    w.touchDown(at: pt(100, 150), id: 0)
    w.touchDown(at: pt(200, 150), id: 1)
    for step in 1...steps {
        let half = (100 + (end - 100) * Float(step) / Float(steps)) / 2
        w.touchMove(to: pt(150 - half, 150), id: 0)
        w.touchMove(to: pt(150 + half, 150), id: 1)
    }
    if lift {
        w.touchUp(at: pt(150 - end / 2, 150), id: 0)
        w.touchUp(at: pt(150 + end / 2, 150), id: 1)
    }
}

/// **Spreading doubles the magnification.** 100 to 200 points in seven steps gives 2.0 whatever the step count. Mutation: the
/// delta `distance / lastDistance - 1` (the sum overshoots: 2.17 for seven steps), or no `.ended`.
@Test @MainActor func twoFingersSpreadingFromOneHundredToTwoHundredPointsMagnifyTwice() throws {
    for steps in [1, 4, 7] {
        let log = PinchLog()
        let w = try pinchWindow(log)
        spread(w, steps: steps)
        let m = try #require(log.magnification, "the pinch ended (\(steps) steps)")
        #expect(abs(m - 2.0) <= 0.01, "\(m) after \(steps) steps")
        #expect(w.window.touchSession == nil)
    }
}

/// **A pinch cancels the first finger's press.** The button under the primary fires 0, and no hover callback hears of it.
/// Mutation: `cancelPress()` removed from `pinchTouch`.
@Test @MainActor func aPinchCancelsThePrimarysPress() throws {
    let log = PinchLog()
    let w = try pinchWindow(log)
    spread(w, steps: 3)
    #expect(log.looks.last == false, "and cancelled: the button does not stay pressed")
    #expect(w.window.active == nil)
    #expect(log.presses == 0)
    #expect(log.hovers == 0)
}

/// **A second finger during a scroll does nothing.** The scroll goes on and no magnify is sent. Mutation: the `.scrolling` state
/// accepted in `pinchTouch`.
@Test @MainActor func aSecondFingerDuringAScrollDoesNothing() throws {
    let log = PinchLog()
    let w = try harnessWindow(size: sz(200, 400)) {
        VStack(spacing: 0) {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(0..<40, id: \.self) { i in Text("Row \(i)").frame(width: Pixels(200), height: Pixels(44)) }
                }.gesture(MagnifyGesture().onChanged { _ in log.changes.append(0) }.onEnded { log.magnification = $0.magnification })
            }.frame(width: Pixels(200), height: Pixels(400))
        }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    w.touchDown(at: pt(100, 300))
    for step in 1...4 { w.advance(by: 0.02); w.touchMove(to: pt(100, 300 - 20 * Float(step))) }
    #expect(w.window.touchSession?.state == .scrolling)
    w.touchDown(at: pt(150, 300), id: 1)
    w.touchMove(to: pt(180, 300), id: 1)
    w.touchMove(to: pt(100, 200))
    #expect(w.window.touchSession?.state == .scrolling)
    #expect(w.window.touchSession?.pinch == nil)
    #expect(log.changes.isEmpty)
    w.touchUp(at: pt(180, 300), id: 1)
    #expect(w.window.touchSession?.state == .scrolling)
}

/// **Lifting one finger ends the pinch and the other presses nothing.** `.ended` arrives once, a later move of the remaining
/// finger changes nothing, and its lift fires no button. Mutation: the remaining finger's `.ended` sent as a mouse up, or the
/// session cleared at the first lift.
@Test @MainActor func liftingOneFingerEndsThePinchAndTheOtherDoesNotPress() throws {
    let log = PinchLog()
    let w = try pinchWindow(log)
    w.touchDown(at: pt(100, 150), id: 0)
    w.touchDown(at: pt(200, 150), id: 1)
    w.touchMove(to: pt(50, 150), id: 0)
    w.touchUp(at: pt(250, 150), id: 1)
    let ended = try #require(log.magnification)
    #expect(abs(ended - 1.5) <= 0.01, "\(ended)")
    log.magnification = nil
    let changes = log.changes.count
    w.touchMove(to: pt(100, 150), id: 0)
    #expect(log.changes.count == changes)
    #expect(w.window.touchSession != nil)
    w.touchUp(at: pt(100, 150), id: 0)
    #expect(log.magnification == nil)
    #expect(log.presses == 0)
    #expect(w.window.touchSession == nil)
    // A new tap works afterwards.
    w.tap(at: pt(150, 150))
    #expect(log.presses == 1)
}
