import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// `UC-L` (the slider part): on a touch device a `Slider` is 31 tall with a 37 by 24 thumb (`IOS-S1`), a drag starts only on the
// thumb and the value does not jump to the finger (`IOS-SL1`), a press on the track does nothing, so a list of sliders scrolls.
// That the thumb keeps its distance to the finger while dragged is inferred, not measured (`IOS-SL1`'s note). Each test names
// the mutation that reddens it.

@MainActor private final class SliderLog {
    var value = 0.5
    var edits: [Bool] = []
    var binding: Binding<Double> { Binding(get: { self.value }, set: { self.value = $0 }) }
    func edit(_ begins: Bool) { edits.append(begins) }
}

private struct SliderRow: Component {
    let log: SliderLog
    var step: Double?
    var content: some ElementGroup {
        if let step {
            Slider(value: log.binding, in: 0...1, step: step) { log.edit($0) }.frame(width: Pixels(300))
        } else {
            Slider(value: log.binding, in: 0...1) { log.edit($0) }.frame(width: Pixels(300))
        }
    }
}

private struct ScrolledSlider: Component {
    let log: SliderLog
    var content: some ElementGroup {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Text("Row 0").frame(width: Pixels(300), height: Pixels(44))
                SliderRow(log: log)
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(300), height: Pixels(800))
            }
        }.frame(width: Pixels(300), height: Pixels(300))
    }
}

@MainActor private func sliderWindow<C: Component>(touch: Bool = true, _ content: @escaping @MainActor () -> C) throws -> TestWindow {
    let options: HeadlessPlatformWindow.Options = touch ? .init(interfaceTraits: .touch) : .init()
    let w = try harnessWindow(size: sz(300, 300), options: options) { VStack(spacing: 0) { content() } }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

/// The slider's frame and where its thumb's centre is at `fraction` of the travel.
@MainActor private func geometry(_ w: TestWindow, fraction: Double = 0.5) throws -> (frame: Bounds<Pixels>, centre: Double, y: Float) {
    let frame = try w.elements(role: .slider)[0].frame
    let minX = Double(frame.origin.x.value)
    return (frame, minX + 18.5 + fraction * (Double(frame.size.width.value) - 37), frame.origin.y.value + frame.size.height.value / 2)
}

private func at(_ x: Double, _ y: Float) -> Point<Pixels> { Point(x: Pixels(Float(x)), y: Pixels(y)) }

/// **A touch slider is 31 tall with a 37 by 24 thumb** (`IOS-S1`). Mutation: the touch height and thumb constants left at the
/// desktop's 16 and 20.
@Test @MainActor func aTouchSliderIsThirtyOneTallWithAThirtySevenThumb() throws {
    let w = try sliderWindow { SliderRow(log: SliderLog()) }
    let g = try geometry(w)
    #expect(g.frame.size.height.value == 31)
    let thumbs = rects(w, height: 24).filter { $0.bounds.size.width == 37 }
    #expect(thumbs.count == 1, "one 37 x 24 thumb: \(rects(w, height: 24).map(xywh))")
    #expect(try #require(thumbs.first).bounds.origin.x == Float(g.centre - 18.5), "centred on the value")
}

/// **A press on the track does nothing**: no value, no edit callback. Mutation: `takesPress` always true.
@Test @MainActor func aPressOnTheTrackDoesNothing() throws {
    let log = SliderLog()
    let w = try sliderWindow { SliderRow(log: log) }
    let g = try geometry(w)
    w.tap(at: at(g.centre - 100, g.y))
    w.tap(at: at(g.centre + 100, g.y))
    #expect(log.value == 0.5, "\(log.value)")
    #expect(log.edits.isEmpty, "\(log.edits)")
}

/// **A press on the thumb does not move it**, and the edit pairs up. Mutation: the press writes the value under the finger.
@Test @MainActor func aPressOnTheThumbDoesNotMoveIt() throws {
    let log = SliderLog()
    let w = try sliderWindow { SliderRow(log: log) }
    let g = try geometry(w)
    w.touchDown(at: at(g.centre + 12, g.y))
    #expect(log.value == 0.5 && log.edits == [true], "\(log.value) \(log.edits)")
    w.touchUp(at: at(g.centre + 12, g.y))
    #expect(log.value == 0.5, "\(log.value)")
    #expect(log.edits == [true, false], "\(log.edits)")
}

/// **The thumb keeps its distance to the finger**: pressed 15 points off its centre and dragged 60 on, the thumb has moved 60.
/// Mutation: the drag writes the value under the finger, without the distance.
@Test @MainActor func theThumbKeepsItsDistanceToTheFinger() throws {
    let log = SliderLog()
    let w = try sliderWindow { SliderRow(log: log) }
    let g = try geometry(w)
    w.touchDown(at: at(g.centre + 15, g.y))
    w.touchMove(to: at(g.centre + 75, g.y))
    let expected = 0.5 + 60 / (300 - 37.0)
    #expect(abs(log.value - expected) < 0.002, "\(log.value) against \(expected)")
    w.touchUp(at: at(g.centre + 75, g.y))
    #expect(abs(log.value - expected) < 0.002, "the release writes nothing more: \(log.value)")
}

/// **A drag on the track scrolls the list**, and writes nothing. Mutation: `blocksScroll` from `valueTrack` alone.
@Test @MainActor func aDragOnTheTrackScrollsTheList() throws {
    let log = SliderLog()
    let w = try sliderWindow { ScrolledSlider(log: log) }
    let g = try geometry(w)
    let before = try w.element(label: "Row 0").frame.origin.y.value
    w.touchDown(at: at(g.centre - 100, g.y))
    w.touchMove(to: at(g.centre - 100, g.y - 60))
    w.touchMove(to: at(g.centre - 100, g.y - 80))
    w.touchUp(at: at(g.centre - 100, g.y - 80))
    let after = try w.element(label: "Row 0").frame.origin.y.value
    #expect(after < before - 40, "the list scrolled: \(before) to \(after)")
    #expect(log.value == 0.5 && log.edits.isEmpty, "\(log.value) \(log.edits)")
}

/// **A drag from the thumb does not scroll the list.** Mutation: `blocksScroll` never set.
@Test @MainActor func aDragFromTheThumbDoesNotScrollTheList() throws {
    let log = SliderLog()
    let w = try sliderWindow { ScrolledSlider(log: log) }
    let g = try geometry(w)
    let before = try w.element(label: "Row 0").frame.origin.y.value
    w.touchDown(at: at(g.centre, g.y))
    w.touchMove(to: at(g.centre + 30, g.y - 60))
    w.touchMove(to: at(g.centre + 60, g.y - 80))
    w.touchUp(at: at(g.centre + 60, g.y - 80))
    let after = try w.element(label: "Row 0").frame.origin.y.value
    #expect(after == before, "the list stayed: \(before) to \(after)")
    #expect(log.value > 0.55, "the thumb followed: \(log.value)")
    #expect(log.edits == [true, false], "\(log.edits)")
}

/// **The edit callbacks pair up**: one begin and one end per taken press, none for a press that is not taken. Mutation: the
/// window's end of the edit not kept for a touch press.
@Test @MainActor func theEditCallbacksPairUp() throws {
    let log = SliderLog()
    let w = try sliderWindow { SliderRow(log: log) }
    let g = try geometry(w)
    w.tap(at: at(g.centre - 100, g.y))
    #expect(log.edits.isEmpty, "\(log.edits)")
    w.touchDown(at: at(g.centre, g.y))
    w.touchMove(to: at(g.centre + 20, g.y))
    w.touchMove(to: at(g.centre + 40, g.y))
    #expect(log.edits == [true], "one begin however long the drag: \(log.edits)")
    w.touchUp(at: at(g.centre + 40, g.y))
    #expect(log.edits == [true, false], "\(log.edits)")
    let thumb = g.centre + 40   // the thumb followed the drag
    w.touchDown(at: at(thumb, g.y))
    #expect(log.edits == [true, false, true], "\(log.edits)")
    w.touchCancel(at: at(thumb, g.y))
    w.touchDown(at: at(thumb, g.y))
    w.touchUp(at: at(thumb, g.y))
    #expect(log.edits == [true, false, true, false, true, false], "a cancelled touch leaves no stuck edit: \(log.edits)")
}

/// **A step snaps the dragged value** to the grid. Mutation: the step dropped from the touch target.
@Test @MainActor func aStepSnaps() throws {
    let log = SliderLog()
    let w = try sliderWindow { SliderRow(log: log, step: 0.25) }
    let g = try geometry(w)
    w.touchDown(at: at(g.centre, g.y))
    w.touchMove(to: at(g.centre + 0.2 * 263, g.y))   // raw 0.7
    #expect(log.value == 0.75, "\(log.value)")
    w.touchUp(at: at(g.centre + 0.2 * 263, g.y))
}

/// **`Handlers` and the target keep their size**: the thumb flag and fraction sit in `step`'s padding. Mutation: a stored
/// `Double` on `ValueTrackTarget`.
@Test func handlersKeepTheirSize() {
    #expect(MemoryLayout<Handlers>.size == 480, "\(MemoryLayout<Handlers>.size)")
    #expect(MemoryLayout<ValueTrackTarget>.size == 72, "\(MemoryLayout<ValueTrackTarget>.size)")
}

/// **A desktop press still jumps to the pointer** and a drag follows it, with no touch traits. Mutation: `thumbOnly` set on the
/// desktop's target.
@Test @MainActor func aDesktopPressStillJumps() throws {
    let log = SliderLog()
    let w = try sliderWindow(touch: false) { SliderRow(log: log) }
    let g = try geometry(w)
    #expect(g.frame.size.height.value == 16)
    let x = Double(g.frame.origin.x.value) + 40
    w.click(at: at(x, g.y))
    #expect(abs(log.value - (40 - 10) / (300 - 20.0)) < 0.001, "\(log.value)")
    #expect(log.edits == [true, false], "\(log.edits)")
}

// MARK: cost

private struct Counts: Equatable, CustomStringConvertible {
    var requests = 0, allocations = 0
    var description: String { "requests \(requests), allocations \(allocations)" }
}

@MainActor private func idleCounts(touch: Bool, drag: Bool) throws -> Counts {
    let log = SliderLog()
    let w = try sliderWindow(touch: touch) { SliderRow(log: log) }
    defer { withExtendedLifetime(w) {} }
    for _ in 0..<5 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let g = try geometry(w)
    if drag { w.click(at: at(g.centre - 30, g.y)); w.window.setNeedsRedraw(); w.advance(by: 0.05) }   // warm, as the others are
    #if canImport(Darwin)
    let allocations = try #require(countAllocations {
        if drag { w.click(at: at(g.centre + 30, g.y)) }
        w.window.setNeedsRedraw(); w.advance(by: 0.05)
    })
    #else
    // The allocation counter is libmalloc's: off Darwin only the element requests are measured and the allocation count reads 0.
    if drag { w.click(at: at(g.centre + 30, g.y)) }
    w.window.setNeedsRedraw(); w.advance(by: 0.05)
    let allocations = 0
    #endif
    return Counts(requests: w.lastFrameWork.elementRequests, allocations: allocations)
}

/// **A desktop slider costs what it did**: an idle frame and a frame after a click, the literals measured on this task's base
/// commit by the same bodies. Mutation: the touch branch read without the `usesTouchStyles` condition (`let touch = true` in
/// `requestLayout`, `prepaint` and `paint`): the two counts stay inside their bounds, so the frame's height and the thumb's rect
/// are pinned too and redden it (recorded: the counts-only version stayed green under the mutation, run alone).
@Test @MainActor func aDesktopSliderCostsWhatItDid() throws {
    let idle = try idleCounts(touch: false, drag: false)
    let click = try idleCounts(touch: false, drag: true)
    #expect(idle.requests == 2 && idle.allocations <= 282, "base 2 and 282: \(idle)")
    // A click's count depends on what earlier tests of the process warmed (639 after them, 698 alone): the larger is the bound.
    #expect(click.requests == 2 && click.allocations <= 698, "base 2 and 698 alone: \(click)")
    // The drawing: counts alone do not see a touch look drawn in a desktop window (a mutation reading the touch branch
    // without the idiom left both counts inside their bounds, run alone), so the thumb's drawn rect and the frame are pinned as well.
    let log = SliderLog()
    let w = try sliderWindow(touch: false) { SliderRow(log: log) }
    let frame = try w.elements(role: .slider)[0].frame
    #expect(frame.size.height.value == 16, "a desktop slider is 16 tall: \(frame)")
    let widths = w.allRects.map { $0.bounds.size.width }
    #expect(widths.contains(20) && !widths.contains(37), "the desktop thumb is 20 wide, never the touch 37: \(widths)")
}
