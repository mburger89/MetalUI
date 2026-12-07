import MetalUI
import MetalUIScene
import MetalUITextSystem

// The text a frame drew, as strings (ruling `HT-AF`): the scene's glyphs carry atlas keys, never characters, so the strings are
// taken from the text system as it places them, during the frames a test has asked to record and in no others.

/// One run a frame placed: its string and where its first glyph's pen sat, in device pixels.
struct DrawnTextRun {
    let string: String
    let x: Int
    let baselineY: Int
}

/// The recording `TestWindow.recordsDrawnText` turns on: the runs of the last frame that drew, and what to restore on turning off.
@MainActor
final class DrawnTextCapture {
    var runs: [DrawnTextRun] = []
    /// Whether `.equatable()` occurrences retained their paint before the recording stopped them (`testingRetainedSubtrees`).
    let retainedBefore: Bool

    init(retainedBefore: Bool) { self.retainedBefore = retainedBefore }
}

extension TestWindow {
    /// Whether the window records the text its frames draw, for ``drawnText(in:)`` and ``allDrawnText`` — off by default.
    ///
    /// Turning it on makes one fresh frame that draws everything (the window is marked dirty and ticked once, which counts in
    /// ``framesDrawn`` and ``lastFrameWork``) and, while it stays on, stops `.equatable()` occurrences replaying their
    /// retained paint, so that **every frame places all of its text again and the recording is complete**
    /// (`Window.testingRetainedSubtrees`, the memo-off arm the retained suites compare against; the scene is the same).
    /// Frames cost more while it is on, by the text work retention saves; a test that pins a frame's cost leaves it off.
    /// Turning it off restores retention and forgets the recording. MetalUI-only (`HT-B`, `HT-AF`).
    public var recordsDrawnText: Bool {
        get { drawnTextCapture != nil }
        set {
            if newValue, drawnTextCapture == nil {
                drawnTextCapture = DrawnTextCapture(retainedBefore: window.testingRetainedSubtrees)
                window.testingRetainedSubtrees = false
                window.setNeedsRedraw()
                tick()
            } else if !newValue, let capture = drawnTextCapture {
                window.testingRetainedSubtrees = capture.retainedBefore
                drawnTextCapture = nil
            }
        }
    }

    /// The strings the last frame that drew placed inside `element`'s frame, one per text run, in the order the frame placed
    /// them (paint order: a container's children in order, a `ZStack`'s back to front). A run belongs to the element whose
    /// ``TestElement/frame`` holds the pen position of its first glyph **where it is drawn** (window points times the scale
    /// factor, against device pixels): the position is taken through the scroll translation and every `.offset`,
    /// `.scaleEffect`, rotation or 3D effect open around the text (`Frame.windowPosition`, `HT-AG`), so a card in a panned or
    /// zoomed layer answers its own text, and a container answers every text inside it and an element that drew no text answers `[]`.
    ///
    /// **What it covers**: every run a text system placed for the frame — a `Text` and `ProposalText`, a control's label, a
    /// `TextField`'s text or placeholder, a menu, alert or tooltip the window draws, rich and styled text, a `CodeView`'s lines
    /// — which is all text drawn into the scene, the strings exactly as laid out (a truncated text answers its whole string,
    /// as it was placed, with the ellipsis the system adds not in it; a wrapped text answers one string). A string with no
    /// glyph (empty, only a space) was drawn as nothing and is left out. **What it does not**: text a `GPUSurface`'s `draw`
    /// closure writes (`HT-Q`, not in the headless scene); a run whose effect map is degenerate or behind the eye, which is
    /// left where it was placed; and, under a rotation, the pen of the first glyph is the point read, which can sit on the
    /// rotated frame's bounding-box edge. Throws
    /// ``TestHarnessError/notRecorded(_:)`` unless ``recordsDrawnText`` is on and a frame has drawn since.
    public func drawnText(in element: TestElement) throws -> [String] {
        let capture = try drawnTextRecording()
        let scale = platformWindow.scaleFactor
        let frame = element.frame
        let left = Int((Float(frame.origin.x.value) * scale).rounded(.down))
        let top = Int((Float(frame.origin.y.value) * scale).rounded(.down))
        let right = Int(((Float(frame.origin.x.value) + Float(frame.size.width.value)) * scale).rounded(.up))
        let bottom = Int(((Float(frame.origin.y.value) + Float(frame.size.height.value)) * scale).rounded(.up))
        return capture.runs.filter { run in
            run.x >= left && run.x < right && run.baselineY > top && run.baselineY <= bottom
        }.map(\.string)
    }

    /// Every string the last frame that drew placed, in order, as ``drawnText(in:)`` reads one element's. Throws
    /// ``TestHarnessError/notRecorded(_:)`` as it does.
    public var allDrawnText: [String] {
        get throws { try drawnTextRecording().runs.map(\.string) }
    }

    private func drawnTextRecording() throws -> DrawnTextCapture {
        guard let capture = drawnTextCapture else { throw TestHarnessError.notRecorded("drawn text (set recordsDrawnText first)") }
        return capture
    }

    /// ``tick()`` with the text tap installed for the one frame it draws; the recording is replaced only by a frame that drew.
    func captureTick() {
        let collector = DrawnTextCollector()
        let framesBefore = window.framesDrawn
        let previous = TextPlacementTap.sink
        TextPlacementTap.sink = { [collector] string, glyphs in
            guard let first = glyphs.first else { return }
            // Where the run is drawn, in window pixels: the paint's translation and effects applied (`HT-AG`).
            let at = TextPlacementTap.locate?(first.pixelX, first.baselineY)
            collector.runs.append(DrawnTextRun(string: string, x: at.map { Int($0.x.rounded()) } ?? first.pixelX,
                                               baselineY: at.map { Int($0.y.rounded()) } ?? first.baselineY))
        }
        platformWindow.simulateTick(timestamp: now)
        TextPlacementTap.sink = previous
        TextPlacementTap.locate = nil
        if window.framesDrawn != framesBefore { drawnTextCapture?.runs = collector.runs }
    }
}

/// The runs one frame's tap collects (a class: the tap's closure outlives the call that makes it).
private final class DrawnTextCollector {
    var runs: [DrawnTextRun] = []
}
