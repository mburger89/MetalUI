import MetalUICodeBuffer
import MetalUICore
import MetalUILayout
import MetalUIPlatform
import MetalUITextSystem

/// What a `CodeView` keeps between frames (`CV-O`): the scroll anchor, the pending wheel travel, the
/// horizontal offset and the width measured so far. Equatable, so a settled view re-stores what is there
/// through a **compared** write that bumps no version.
struct CodeViewState: Equatable {
    /// The top buffer row as a byte offset and the version it was taken at: mapped through the edits since by
    /// `CodeBuffer.map`, so lines inserted above do not move what the reader is looking at.
    var anchorOffset = 0
    var anchorVersion: UInt64?
    /// The anchor row as of the last write: the fallback when the buffer's edit log no longer reaches back.
    var anchorRow = 0
    /// Device pixels scrolled from the anchor row's top to the view's top. Positive: into the row and the
    /// virtual lines after it; negative: the view's top is in the virtual lines before the anchor row.
    var remainderPx = 0
    /// Wheel travel not yet folded into the anchor, in points (a function of input, never of a phase).
    var pendingY = 0.0
    var pendingX = 0.0
    /// The horizontal offset, whole device pixels.
    var scrollXPx = 0
    /// The widest line laid out so far, device pixels; only grows (`CV-O`).
    var measuredWidthPx = 0
    /// When the wheel last moved the view: the scroll indicators fade from it.
    var lastScrollTime = -Double.infinity
    /// The `revealSerial` last honoured; `nil` before the first laid-out frame, which honours only a pending reveal (`CV-BA`).
    var revealSeen: UInt64?
    /// The state `revealSeen` is a serial of (`CV-AY`): a view given another state reveals nothing for the change of serial.
    var revealSource: ObjectIdentifier?
    /// The `nearestRevealSerial` last taken in (`CV-BJ`): a change under the same state reveals the primary with the
    /// least scroll; the first frame only records it.
    var nearestSeen: UInt64?
    /// The scroll position last reported to the `CodeScrollState` / `onScroll` (device pixels); `nil` before
    /// the first frame. A frame whose position differs reports it after the build (`CV-T`).
    var reportedTopPx: Int?
    var reportedXPx = 0
    /// The `CodeScrollState.revision` last adopted; `nil` before the first frame, which adopts the state's value.
    var scrollRevisionSeen: UInt64?
    /// Whether the next frame must scroll the caret into view: set by every key, edit and caret move from input,
    /// left clear by the wheel and by a press so a scroll is not snapped back (`CV-X`).
    var revealsCaret = false
    /// The x, in points from the text origin, a run of vertical moves keeps returning to across short lines.
    var goalX: Double?
    /// The vertical motion's remembered x for each selection (`CV-BH`), parallel to the selections; allocated only
    /// while there is more than one, `nil` otherwise. `Double.nan` is a selection with none (the motion hit a document edge).
    var goalXs: [Double]?
    /// The selection state's `mutationSerial` when `goalXs` was written: any other write to the selections ends the run.
    var goalXsSerial: UInt64 = 0
    /// The unit the last press selected (0 character, 1 word, 2 line) and its range, which a drag keeps (`CV-Y`).
    var dragGranularity: UInt8 = 0
    var dragOriginLower = 0
    var dragOriginUpper = 0
    /// Whether a press began a drag that has not been released (`CV-AD`).
    var dragging = false
    /// What a ⌥ press (`CV-BK`) is so far: 0 none, 1 a toggle waiting for the release, 2 a column selection (the
    /// pointer crossed a grapheme or a row). `optionOffset` and `optionRow` are where the press landed (a buffer
    /// byte and row), `optionX` its x in points from the text origin, so a horizontal scroll moves it with the text.
    var optionMode: UInt8 = 0
    var optionOffset = 0
    var optionRow = 0
    var optionX = 0.0
    /// The input method's marked text, shown at `compositionOffset` (a buffer byte as of `compositionVersion`) and
    /// never in the buffer or its edit stream until committed (`CV-AA`).
    var composition = TextComposition.none
    var compositionOffset = 0
    var compositionVersion: UInt64 = 0
    /// What the caret's blink restarted at (`CV-AC`): the epoch is the frame time at which the caret last moved,
    /// an edit landed or the view gained focus; the caret is drawn for the first half second of each second after it.
    var blinkEpoch = 0.0
    var blinkSelection = 0..<0
    var blinkHead = 0
    /// The selection state's `mutationSerial` at the last restart (`CV-BG`): any selection moving restarts the blink.
    var blinkSerial: UInt64 = 0
    var blinkVersion: UInt64 = 0
    var blinkFocused = false
    var blinkComposition = ""
    /// A drag selection that left the view (`CV-AD`): written from input, a function of the frame time in every phase.
    var autoscroll: Autoscroll?
    /// The text hover's timers and phase (`CV-AS`); idle for a view with no handler.
    var hover = CodeHoverTrack()
    /// Whether the pointer is over the gutter (`CV-BN`): what shows the open fold chevrons. A draw parameter, written
    /// from input only when it changes and only by a view with a fold gutter that shows on hover.
    var gutterHovered = false

    /// Scrolling while a drag is held outside the view: from `baseTopPx` and `baseXPx` at `start`, at `vy` and `vx`
    /// points a second. The pointer (window points) keeps the selection's head under it.
    struct Autoscroll: Equatable {
        var start: Double
        var baseTopPx: Int
        var baseXPx: Int
        var vy: Double
        var vx: Double
        var pointerX: Double
        var pointerY: Double
    }
}

/// One frame's geometry and laid-out rows (`CV-N`): built in prepaint, read by paint and by the pointer
/// handlers, which keep the plan of the frame they were registered in.
final class CodeViewPlan {
    struct Row {
        let display: Int
        /// The buffer row; for a virtual line, the buffer row it sits before (`lineCount` after the last).
        let buffer: Int
        let isVirtual: Bool
        /// The row's top, in absolute device pixels of the view's coordinate space.
        let top: Int
        /// The line's bytes in the buffer; for a virtual line an empty range at the offset of its gap, which
        /// is what a press on it resolves to (virtual lines cannot be selected, `CV-S`).
        let range: Range<Int>
        /// The byte offset the layout's x origin and the styling's ranges count from.
        let textStart: Int
        let layout: CodeLineLayout
        let styling: CodeDecorations.LineStyling
        let tint: Color?
        let bar: Color?
        let label: CodeLineLayout?
        let labelWidthPx: Int
        let labelColor: Color?
        /// A virtual line's text (accessibility); `nil` for a buffer row.
        let virtualText: String?
        /// The app's tag of the row's decoration or virtual group (`CodeLineDecoration.tag`, `CodeVirtualRow.tag`).
        var tag: UInt64? = nil
        /// A virtual line's anchor buffer line (`CodeGutterHit.lines`); the row itself for a buffer row.
        var anchorLine = 0
        /// Where the input method's marked text sits in this row's layout, when it is the composing row (`CV-AA`).
        var marked: Marked? = nil
        /// The bar's owner (``CodeDecorations`` owner id; 0 the default) of a buffer row's decoration or a virtual group (`CV-AO`).
        var owner: UInt16 = 0
        /// A buffer row's gutter marker drawn in the lane (`CV-AP`): its layout, width, colour, tag and owner id.
        var laneMarker: CodeLineLayout? = nil
        var laneMarkerWidthPx = 0
        var laneMarkerColor: Color? = nil
        var markerTag: UInt64? = nil
        var markerOwner: UInt16 = 0
        /// Whether a buffer row has a marker (in the lane, or in place of its number).
        var hasMarker = false
        /// The `⋯` placeholder of a folded header (`CV-BM`); `nil` for every other row.
        var fold: CodeFoldMark? = nil
        /// The fold chevron lane's state for a buffer row (`CV-BN`): 0 none, 1 open (▾), 2 folded (▸).
        var chevron: UInt8 = 0
        /// A buffer row's change-lane mark, tag and owner id (`CV-BS`); `foldedChange` is the rows of a folded header
        /// whose hidden change the mark shows (as `.modified`).
        var changeBar: CodeChangeBar? = nil
        var changeTag: UInt64? = nil
        var changeOwner: UInt16 = 0
        var foldedChange: Range<Int>? = nil

        /// The marked text inserted into this row's layout for display.
        struct Marked {
            /// The byte offset in the buffer line where it was inserted, from the line's start.
            let at: Int
            let length: Int
            /// The bytes of the marked text before the input method's selection.
            let caretBytes: Int
            /// The marked text's selected bytes (empty for a caret), from the marked text's start.
            let selected: Range<Int>
        }

        /// A buffer byte (absolute) mapped to the byte of this row's layout: bytes after the marked text move.
        func layoutByte(_ byte: Int) -> Int {
            let local = byte - textStart
            guard let marked else { return local }
            return local > marked.at ? local + marked.length : local
        }
    }

    /// Where underlines sit; set in prepaint only while some run underlines (`CV-AM`).
    var underlineMetrics: CodeUnderlineMetrics?
    var scale: Float = 1
    var snapshot: CodeSnapshot
    var rows: [Row] = []
    /// The rows that intersect the viewport (the rest are overscan, shaped and not painted).
    var shownFrom = 0, shownTo = 0
    var font: FontKey
    var pitchPx = 1
    var originX = 0, originY = 0, widthPx = 0, heightPx = 0
    var gutterPx = 0, padPx = 0
    var topPx = 0, maxTopPx = 0
    /// The vertical scroll-content margins, device pixels (`CV-AU`): row 0 sits `insetTopPx` below the view's top at
    /// scroll 0, the last row ends `insetBottomPx` above its bottom at the end, and rows draw under both. Zero is the
    /// unmargined view exactly.
    var insetTopPx = 0, insetBottomPx = 0
    /// The scroll-indicator margins, points (`CV-AU`).
    var indicatorInset: (start: Double, end: Double) = (0, 0)
    /// The height between the margins, device pixels: what a reveal and a page treat as the visible area.
    var visibleHeightPx: Int { max(pitchPx, heightPx - insetTopPx - insetBottomPx) }
    var scrollXPx = 0, maxScrollXPx = 0
    var selection: Range<Int> = 0..<0
    /// Whether the view's window is the key window (`CV-BB`): with the view focused, the selection draws in
    /// ``CodeTheme/selection``, else in ``CodeTheme/inactiveSelection``.
    var windowIsKey = true
    /// The primary selection's moving end.
    var head = 0
    /// With several selections (`CV-BG`): the state's sorted array (no copy), the primary's index in it, and the
    /// index range of those touching the shown rows. Empty with one selection, which `selection` and `head` carry.
    var allSelections: [CodeSelection] = []
    /// The running snippet's placeholders (`CV-BR`); `nil` for a view whose state has no session, which is all a frame pays.
    var snippet: SnippetSession?
    var primaryIndex = 0
    var visibleSelections = 0..<0
    var spaceAdvance = 0.0
    /// One buffer row's layout from the text now, through the line cache: what a key's vertical motion and caret
    /// x read in input, where the frame's own rows may be older than the buffer (`CV-X`).
    var layoutRow: (Int, CodeSnapshot) -> CodeLineLayout = { _, _ in fatalError("CodeViewPlan.layoutRow is set by makePlan") }
    /// The rows and tag of the gutter bar over a buffer row (`CodeDecorations`), read at click time (`CV-AB`).
    var gutterBarOf: (Int) -> (lines: Range<Int>, tag: UInt64?, owner: UInt16)? = { _ in nil }
    /// The rows and tag of the change-lane mark over a buffer row, read at click time (`CV-BS`).
    var changeBarOf: (Int) -> (lines: Range<Int>, tag: UInt64?, owner: UInt16)? = { _ in nil }
    /// The change lane's width in device pixels (0 when none is reserved, `CV-BS`).
    var changePx = 0
    /// The owner an id names, `nil` for the default (`CV-AO`).
    var ownerOf: (UInt16) -> CodeDecorationOwner? = { _ in nil }
    /// The width of the marker lane at the gutter's left, device pixels; 0 when none is reserved (`CV-AP`).
    var laneWidthPx = 0
    /// Whether markers replace the line number (the lane is off by the app's choice, `CV-AP`).
    var markersReplaceNumbers = false
    /// The caret's blink: whether this frame draws it, and when the next toggle is (`CV-AC`).
    var caretVisible = true
    /// While a drag autoscrolls, the selection the frame computed from the pointer and the frame time (`CV-AD`).
    var liveDragSelection: CodeSelection?
    /// The column selection a held ⌥ drag has now (`CV-BK`), as `liveDragSelection` is for a plain drag.
    var liveColumnSelections: (selections: [CodeSelection], primary: Int)?
    /// The hidden-row overlay and its fold state (`CV-BM`); `nil` for a view with none folded.
    var foldLayout: CodeFoldLayout?
    var foldState: CodeFoldState?
    /// The fold chevron lane (`CV-BN`): its width in device pixels (0 when none is reserved), the two glyphs shaped once
    /// per font, whether open ones are shown (the pointer is over the gutter) and the app's `onToggle`.
    var chevronPx = 0
    var chevronOpen: CodeLineLayout?
    var chevronFolded: CodeLineLayout?
    var chevronsShown = false
    var foldToggle: (@MainActor (Int) -> Void)?
    /// The row map the frame laid out over, for the scroll row <-> line conversions of `CodeViewGeometry` (`CV-BM`).
    var rowMap: CodeRowMap?

    init(snapshot: CodeSnapshot, font: FontKey) {
        self.snapshot = snapshot
        self.font = font
    }

    /// The x of the text origin (column 0 of every line), absolute device pixels.
    var textOriginX: Int { originX + gutterPx + padPx - scrollXPx }

    // MARK: Hit testing

    /// The byte offset nearest `point`, in window points as the window's hit test hands them over (the rows and the
    /// origin are in the same space). A virtual line resolves to the start of the buffer
    /// row it sits before: it is not text of the buffer.
    func offset(at point: Point<Pixels>) -> Int { hit(at: point).offset }

    /// The index in `rows` of the row at `point`'s y: the first row above the first, the last below the last.
    func rowIndex(at point: Point<Pixels>) -> Int {
        let y = Int((Double(point.y.value) * Double(scale)).rounded(.down))
        var index = 0
        if y >= rows[0].top {
            index = rows.count - 1
            var i = 0
            while i < rows.count {
                if y >= rows[i].top && y < rows[i].top + pitchPx { index = i; break }
                i += 1
            }
        }
        return index
    }

    /// What is under `point` (bounds space, as ``offset(at:)``): the nearest caret boundary (what a press places), the
    /// grapheme under the point, the buffer row and the region (`CV-AK`).
    func hit(at point: Point<Pixels>) -> CodeHit {
        guard !rows.isEmpty else { return CodeHit(offset: 0, character: nil, row: nil, region: .pastLineEnd) }
        let row = rows[rowIndex(at: point)]
        let x = Int((Double(point.x.value) * Double(scale)).rounded(.down))
        let local = Double(x - textOriginX) / Double(scale)
        var byte = max(0, row.layout.byte(atX: local))
        /// A layout byte (marked text inserted) to the buffer line's: a point in the marked text is its start.
        func unmarked(_ layoutByte: Int) -> Int {
            guard let marked = row.marked else { return layoutByte }
            return layoutByte >= marked.at + marked.length ? layoutByte - marked.length : min(layoutByte, marked.at)
        }
        byte = unmarked(byte)
        let offset = row.range.lowerBound + min(byte, row.range.count)
        let rowIndex = row.isVirtual ? nil : row.buffer
        if gutterPx > 0 && x - originX < gutterPx {
            return CodeHit(offset: offset, character: nil, row: rowIndex, region: .gutter)
        }
        if row.isVirtual { return CodeHit(offset: offset, character: nil, row: nil, region: .virtualRow) }
        if let mark = row.fold, x >= textOriginX + mark.offsetPx, x < textOriginX + mark.offsetPx + mark.widthPx {
            return CodeHit(offset: offset, character: nil, row: rowIndex, region: .pastLineEnd, foldedLines: mark.lines)   // `CV-BM`
        }
        let layout = row.layout
        guard layout.caretX.count > 1, local < layout.caretX[layout.caretX.count - 1] else {
            return CodeHit(offset: offset, character: nil, row: rowIndex, region: .pastLineEnd)
        }
        guard local >= layout.caretX[0] else { return CodeHit(offset: offset, character: nil, row: rowIndex, region: .text) }
        var lo = 0, hi = layout.caretX.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if layout.caretX[mid] <= local { lo = mid } else { hi = mid - 1 }
        }
        let from = unmarked(layout.windowStart + layout.boundaries[lo])
        let to = unmarked(layout.windowStart + layout.boundaries[lo + 1])
        let base = row.range.lowerBound
        let character = from < to ? (base + min(from, row.range.count))..<(base + min(to, row.range.count)) : nil
        return CodeHit(offset: offset, character: character, row: rowIndex, region: .text)
    }

    /// The rectangles of `range` (buffer bytes) over the shown rows, one per row segment, in bounds space points; the
    /// line break is not covered. An empty range is a zero-width rect at its position (`CV-AJ`).
    func rects(forBounds range: Range<Int>) -> [Bounds<Pixels>] {
        var out: [Bounds<Pixels>] = []
        var i = shownFrom
        while i < shownTo {
            let row = rows[i]
            i += 1
            guard !row.isVirtual else { continue }
            let lo = max(range.lowerBound, row.range.lowerBound), hi = min(range.upperBound, row.range.upperBound)
            guard lo < hi || (range.isEmpty && lo == hi) else { continue }
            let x0 = xPx(row, byte: lo), x1 = xPx(row, byte: hi)
            out.append(Bounds(origin: Point(x: Pixels(Float(x0) / scale), y: Pixels(Float(row.top) / scale)),
                              size: Size(width: Pixels(Float(max(0, x1 - x0)) / scale), height: Pixels(Float(pitchPx) / scale))))
        }
        return out
    }

    /// The device-pixel x of byte `byte` of `row`'s line, as the painter places it.
    func xPx(_ row: Row, byte: Int) -> Int {
        xPx(row, layoutByte: row.layoutByte(byte))
    }

    /// The device-pixel x of byte `local` of `row`'s layout (marked text included).
    func xPx(_ row: Row, layoutByte local: Int) -> Int {
        let points = row.layout.x(ofByte: local)
            ?? (local < row.layout.windowStart ? row.layout.caretX.first : row.layout.caretX.last) ?? 0
        return textOriginX + Int((points * Double(scale)).rounded())
    }

    /// Where the caret is drawn: its x and the top of its row, device pixels; `nil` when its row is not among
    /// the frame's rows.
    func caretPosition() -> (x: Int, top: Int)? {
        var i = 0
        return caretPosition(at: head, primary: true, from: &i)
    }

    /// Where a caret at byte `at` is drawn, scanning the rows from `i` on (carets ascend, so a sweep of them scans the
    /// rows once). Only the primary's caret sits in marked text (`CV-BG`).
    func caretPosition(at byte: Int, primary: Bool, from i: inout Int) -> (x: Int, top: Int)? {
        while i < rows.count {
            let row = rows[i]
            if !row.isVirtual && row.range.lowerBound <= byte && byte <= row.range.upperBound {
                if primary, let marked = row.marked { return (xPx(row, layoutByte: marked.at + marked.caretBytes), row.top) }
                return (xPx(row, byte: byte), row.top)
            }
            if !row.isVirtual && row.range.upperBound < byte { i += 1 } else if row.isVirtual { i += 1 } else { return nil }
        }
        return nil
    }

    /// Whether `point` (window points) is in the gutter.
    func isInGutter(_ point: Point<Pixels>) -> Bool {
        gutterPx > 0 && Int((Double(point.x.value) * Double(scale)).rounded(.down)) - originX < gutterPx
    }

    /// The selection a drag has at `offset`, for the press's `origin` and unit (0 character, 1 word, 2 line).
    func dragSelection(to offset: Int, origin: Range<Int>, granularity: UInt8) -> CodeSelection {
        if granularity == 0 { return CodeSelection(anchor: origin.lowerBound, head: offset) }
        let unit = granularity == 1 ? self.unit(atWord: offset) : self.unit(atLine: offset)
        return unit.lowerBound < origin.lowerBound
            ? CodeSelection(anchor: origin.upperBound, head: unit.lowerBound)
            : CodeSelection(anchor: origin.lowerBound, head: max(origin.upperBound, unit.upperBound))
    }

    /// The x of `point` in points from the text origin: what a ⌥ press remembers (`CV-BK`).
    func textX(of point: Point<Pixels>) -> Double {
        (Double(point.x.value) * Double(scale) - Double(textOriginX)) / Double(scale)
    }

    /// The buffer row a ⌥ gesture means at `point` (`CV-BK`): the row's own; for a virtual row the buffer row before
    /// it when `towards` is below, the one it sits before otherwise (a virtual row is never selected).
    func columnRow(at point: Point<Pixels>, towards other: Int?) -> Int {
        let row = rows[rowIndex(at: point)]
        let last = max(0, snapshot.lineCount - 1)
        guard row.isVirtual else { return min(row.buffer, last) }
        let below = other.map { row.buffer > $0 } ?? false
        return min(max(0, below ? row.buffer - 1 : row.buffer), last)
    }

    /// The selections of a column drag (`CV-BK`): one per buffer row from `pressRow` to `pointerRow` that `hidden`
    /// does not hide (virtual rows are no buffer rows; the pointer's own row is a shown row once the view lays out
    /// its fold state, `CV-BM`), the anchor at text x `pressX` and the head at `pointerX`, each
    /// clamped to the line. Rows with a laid-out line use its glyph positions; a row outside the frame's rows counts
    /// monospace columns. The pointer's row is the primary; past `limit` rows the ones nearest the press are dropped.
    /// Returned ascending, with the primary's index in that order.
    @MainActor func columnSelections(pressRow: Int, pressX: Double, pointerRow: Int, pointerX: Double, tabColumns: Int, limit: Int,
                          hidden: (Int) -> Bool) -> (selections: [CodeSelection], primary: Int) {
        let step = pointerRow >= pressRow ? 1 : -1
        var lines: [Int] = []
        var line = pressRow
        while true {
            // With the fold layout the pointer's row is a shown row (`rows` has no hidden ones, `CV-BM`), so the
            // exception below only serves a view whose fold state is registered but not laid out over.
            if !hidden(line) || (foldLayout == nil && line == pointerRow) { lines.append(line) }
            if line == pointerRow { break }
            line += step
        }
        if lines.count > limit { lines.removeFirst(lines.count - limit) }
        var shown: [Int: Int] = [:]
        for (i, row) in rows.enumerated() where !row.isVirtual { shown[row.buffer] = i }
        let space = max(spaceAdvance, 0.001)
        func offset(_ line: Int, _ x: Double) -> Int {
            if let i = shown[line] {
                let px = Double(textOriginX) + (x * Double(scale)).rounded() + 0.5
                return hit(at: Point(x: Pixels(Float(px / Double(scale))), y: Pixels(Float(rows[i].top) / scale))).offset
            }
            let range = snapshot.lineRange(line)
            let column = max(0, Int((x / space).rounded()))
            return range.lowerBound + CodeSelectionState.byteOffset(ofColumn: column, in: snapshot.text(in: range), tabWidth: max(1, tabColumns))
        }
        var out = lines.map { CodeSelection(anchor: offset($0, pressX), head: offset($0, pointerX)) }
        var primary = out.count - 1
        if step < 0 { out.reverse(); primary = 0 }
        return (out, primary)
    }

    /// The word, whitespace run or single symbol at `offset`, as a byte range.
    func unit(atWord offset: Int) -> Range<Int> {
        let row = snapshot.point(at: offset).row
        let line = snapshot.lineRange(row)
        let characters = Array(snapshot.text(in: line))
        var starts = [0]
        for character in characters { starts.append(starts[starts.count - 1] + character.utf8.count) }
        let rel = min(max(0, offset - line.lowerBound), line.count)
        guard !characters.isEmpty else { return line }
        var index = 0
        while index + 1 < characters.count, starts[index + 1] <= rel { index += 1 }
        func kind(_ c: Character) -> Int { TextEditing.isWordCharacter(c) ? 1 : c.isWhitespace ? 2 : 0 }
        let k = kind(characters[index])
        var lo = index, hi = index + 1
        if k != 0 {
            while lo > 0, kind(characters[lo - 1]) == k { lo -= 1 }
            while hi < characters.count, kind(characters[hi]) == k { hi += 1 }
        }
        return (line.lowerBound + starts[lo])..<(line.lowerBound + starts[hi])
    }

    /// The line at `offset`, its terminator included (so a triple-click selects the break too).
    func unit(atLine offset: Int) -> Range<Int> {
        let row = snapshot.point(at: offset).row
        let line = snapshot.lineRange(row)
        let end = row + 1 < snapshot.lineCount ? snapshot.offset(of: CodePoint(row: row + 1, column: 0)) : snapshot.utf8Count
        return line.lowerBound..<end
    }

    // MARK: Gutter bars

    /// The change lane's right edge, in window device pixels: left of the fold chevrons, and of the gutter bar's own
    /// column when there are no chevrons, so the two show side by side (`CV-BS`).
    var changeLaneRight: Int {
        originX + gutterPx - max(chevronPx, max(1, Int((4 * Double(scale)).rounded())))
    }

    /// The gutter bar under `point` (window points), or `nil`: a point in the bar's column (the bar widened by four
    /// points towards the line numbers) on a row that has one, a buffer row's decoration or a virtual line's group
    /// (`CV-AB`). A virtual line's bar is hit like any other: that is where a removed hunk's Revert lives.
    func gutterHit(at point: Point<Pixels>) -> CodeGutterHit? {
        guard gutterPx > 0 else { return nil }
        let x = Int((Double(point.x.value) * Double(scale)).rounded(.down))
        let y = Int((Double(point.y.value) * Double(scale)).rounded(.down))
        let barWidth = max(1, Int((3 * Double(scale)).rounded()))
        let reach = Int((4 * Double(scale)).rounded())
        let textLeft = originX + gutterPx
        guard x < textLeft, y >= originY, y < originY + heightPx else { return nil }
        let onBar = x >= textLeft - barWidth - reach - Int(Double(scale).rounded())
        // The change lane (`CV-BS`) and the points around it that still hit it.
        let slop = Int((2 * Double(scale)).rounded())
        let changeRight = changeLaneRight, changeLeft = changeRight - changePx
        let onChange = changePx > 0 && x >= changeLeft - slop && x < changeRight + slop
        // The marker's own place: the lane, or the number column when markers replace the numbers (`CV-AP`).
        let onMarker = !onBar && x >= originX && (laneWidthPx > 0 ? x < originX + laneWidthPx : markersReplaceNumbers)
        guard onBar || onMarker || onChange else { return nil }
        var i = shownFrom
        while i < shownTo {
            let row = rows[i]
            i += 1
            guard y >= row.top, y < row.top + pitchPx else { continue }
            if onChange, row.changeBar != nil, !row.isVirtual, x < changeRight || row.bar == nil {
                let lines = row.foldedChange ?? changeBarOf(row.buffer)?.lines ?? row.buffer..<(row.buffer + 1)
                return CodeGutterHit(lines: lines, tag: row.changeTag, source: .changeBar, displayRow: row.display,
                                     owner: ownerOf(row.changeOwner))
            }
            if onMarker {
                guard row.hasMarker, !row.isVirtual else { return nil }
                return CodeGutterHit(lines: row.buffer..<(row.buffer + 1), tag: row.markerTag, source: .gutterMarker,
                                     displayRow: row.display, owner: ownerOf(row.markerOwner))
            }
            guard row.bar != nil else { return nil }
            if row.isVirtual {
                return CodeGutterHit(lines: row.anchorLine..<(row.anchorLine + 1), tag: row.tag, source: .virtualRow, displayRow: row.display,
                                     owner: ownerOf(row.owner))
            }
            guard let bar = gutterBarOf(row.buffer) else { return nil }
            return CodeGutterHit(lines: bar.lines, tag: bar.tag, source: .lineDecoration, displayRow: row.display,
                                 owner: ownerOf(bar.owner))
        }
        return nil
    }

    // MARK: Accessibility

    /// Most bytes of text the accessibility node carries (`CV-U`).
    static let accessibilityCapBytes = 64 * 1024

    /// The text of the rows in the viewport, one line each, capped at 64 KB: what a screen reader is given
    /// as the view's value. Built only while a client is present, never the whole document.
    func accessibilityText() -> String {
        CodeViewStats.accessibilityTextBuilds += 1
        var out = ""
        var bytes = 0
        var i = shownFrom
        while i < shownTo {
            let row = rows[i]
            let line = row.virtualText ?? snapshot.text(in: row.range)
            let room = Self.accessibilityCapBytes - bytes
            if line.utf8.count + 1 > room {
                // Cut on a scalar boundary and stop.
                var used = 0
                for scalar in line.unicodeScalars {
                    let width = String(scalar).utf8.count
                    if used + width > max(0, room) { break }
                    out.unicodeScalars.append(scalar)
                    used += width
                }
                break
            }
            out += line
            out += "\n"
            bytes += line.utf8.count + 1
            i += 1
        }
        return out
    }
}

/// Counters for the view's pins (`CV-U`): plain, single-threaded, meaningful in a test only.
package enum CodeViewStats {
    /// How many times a plan built the accessibility value.
    nonisolated(unsafe) package static var accessibilityTextBuilds = 0
}

extension CodeView {
    /// Long lines are shaped as a column window (`CV-M`): lines over this many bytes.
    static let longLineBytes = 4096

    // MARK: The plan

    @MainActor
    func makePlan(_ id: GlobalElementID, bounds: Bounds<Pixels>, stored: CodeViewState, // swiftlint:disable:this cyclomatic_complexity function_body_length - one pass that plans every CodeView feature, kept in one place so the passes agree
                  environment: EnvironmentValues, frame: Frame) -> (CodeViewPlan, CodeViewState) {
        let focused = frame.focusedElement == id
        let system = frame.textSystem
        let scale = frame.scaleFactor
        let scaleD = Double(scale)
        let font = resolvedFont(in: environment, system: system)
        decorations.sync()
        _ = decorations.revision     // observed: a decoration change redraws
        let snap = buffer.snapshot()   // observed: an edit redraws
        let cache = decorations.lineCache
        cache.begin(frame)
        let metrics = cache.metrics(of: font, system: system)
        let shapedBefore = cache.shapedTotal, runsBefore = decorations.runsVisited

        // Geometry in whole device pixels (`CV-N`).
        let pitchPx = max(1, Int((metrics.height * scaleD).rounded()))
        let plan = CodeViewPlan(snapshot: snap, font: font)
        plan.scale = scale
        plan.windowIsKey = environment.controlActiveState == .key
        plan.pitchPx = pitchPx
        plan.originX = Int((Double(bounds.origin.x.value) * scaleD).rounded())
        plan.originY = Int((Double(bounds.origin.y.value) * scaleD).rounded())
        plan.widthPx = Int((Double(bounds.size.width.value) * scaleD).rounded())
        plan.heightPx = Int((Double(bounds.size.height.value) * scaleD).rounded())
        plan.padPx = Int((6 * scaleD).rounded())
        do {   // `CV-AU`: the environment's vertical margins; unset reads zero and changes nothing below
            let margins = frame.contentMarginsInEffect
            plan.insetTopPx = max(0, Int((Double(margins.scrollContent.top.value) * scaleD).rounded()))
            plan.insetBottomPx = max(0, Int((Double(margins.scrollContent.bottom.value) * scaleD).rounded()))
            plan.indicatorInset = (Double(margins.scrollIndicators.top.value), Double(margins.scrollIndicators.bottom.value))
        }
        plan.spaceAdvance = metrics.space
        if decorations.hasUnderlines { plan.underlineMetrics = cache.underlineMetrics(of: font, scale: scale, system: system) }
        let digits = max(2, String(snap.lineCount).count)
        let digitPx = Int((metrics.digit * scaleD).rounded(.up))
        // The marker lane (`CV-AP`): reserved from the first frame (`true`), from the first marker ever given (the
        // default), or never (`false`, markers replace numbers). A pure function of the view and the decorations'
        // sticky flag, so the text moves by the lane's width at most once. Never read when the view is measured.
        let laneOn = markerLane == true || (markerLane == nil && decorations.markersEverSet)
        plan.laneWidthPx = laneOn ? max(1, Int((metrics.space * Double(markerLaneAdvances) * scaleD).rounded(.up))) : 0
        plan.markersReplaceNumbers = markerLane == false
        let numbersPx = showsNumbers ? digits * digitPx + 2 * plan.padPx : 0
        // The fold chevron lane (`CV-BN`): two space advances between the numbers and the text, reserved only when the
        // view has both a fold gutter and a fold state; a pure function of the view, so the text never moves with hover.
        let chevronLane = foldGutterConfig != nil && foldStateObject != nil
        plan.chevronPx = chevronLane ? max(1, Int((metrics.space * 2 * scaleD).rounded(.up))) : 0
        // The change lane (`CV-BS`): 4 pt (a 3 pt bar and a 1 pt gap) between the numbers and the chevrons; reserved from
        // the first frame (`true`), from the first change bar ever given (the default) or never (`false`).
        let changeOn = changeLaneReserved == true || (changeLaneReserved == nil && decorations.changeBarsEverSet)
        plan.changePx = changeOn ? max(1, Int((4 * scaleD).rounded())) : 0
        plan.gutterPx = numbersPx + plan.laneWidthPx + plan.chevronPx + plan.changePx + (laneOn && numbersPx == 0 ? plan.padPx : 0)
        let source = selectionSource
        source.viewIndentSpaces = indentsWithSpaces ? tabColumns : 0   // a snippet inserted with no indent unit takes the view's (`CV-BQ`)
        if source.isSnippetActive { plan.snippet = source.snippet }   // observed: the session starting or ending redraws (`CV-BR`)
        let all = source.selections   // observed; the state's own array, not a copy
        let primaryIndex = source.primaryIndex
        let primary = all[primaryIndex]
        plan.selection = primary.range
        plan.head = primary.head
        if all.count > 1 {   // `CV-BG`: with one selection every line below is the scalar path
            plan.allSelections = all
            plan.primaryIndex = primaryIndex
        }
        let textViewPx = max(1, plan.widthPx - plan.gutterPx - plan.padPx)

        var state = stored
        // The input method's marked text (`CV-AA`): mapped through edits that landed since, or dropped.
        var marked: (offset: Int, composition: TextComposition)?
        if !state.composition.text.isEmpty {
            var offset = state.compositionOffset
            var alive = true
            if state.compositionVersion != snap.version {
                if let moved = buffer.map(offset, from: state.compositionVersion, bias: .before) {
                    offset = moved
                    state.compositionOffset = moved
                    state.compositionVersion = snap.version
                } else {
                    alive = false
                }
            }
            if alive {
                let markedOffset = min(max(0, offset), snap.utf8Count)
                marked = (markedOffset, state.composition)
                plan.selection = markedOffset..<markedOffset   // the selection a commit replaces is not drawn
                plan.head = markedOffset
            } else {
                state.composition = .none
            }
        }
        // The one place a display row becomes a buffer row or a virtual line (`CV-S`), less the rows a fold hides (`CV-BM`).
        var foldLayout: CodeFoldLayout?
        if let foldState = foldStateObject {
            _ = foldState.folded   // observed: folding or unfolding redraws
            foldLayout = CodeFoldLayout.of(foldState, map: decorations.rowMap)
            plan.foldState = foldState
            plan.foldLayout = foldLayout
        }
        var foldable: [Range<Int>] = []
        if let config = foldGutterConfig, let foldState = foldStateObject {   // `CV-BN`
            foldable = foldState.foldableRanges   // observed: new ranges redraw
            plan.foldToggle = config.onToggle
            plan.chevronsShown = stored.gutterHovered
            if !foldable.isEmpty {
                plan.chevronOpen = cache.marker("\u{25BE}", font: font, system: system, scale: scale, spaceAdvance: metrics.space)
                plan.chevronFolded = cache.marker("\u{25B8}", font: font, system: system, scale: scale, spaceAdvance: metrics.space)
            }
        }
        plan.rowMap = decorations.rowMap
        let map = CodeRowSpace(decorations.rowMap, fold: foldLayout)
        let bufferRows = snap.lineCount
        let displayRows = map.displayRowCount
        plan.maxTopPx = max(0, displayRows * pitchPx + plan.insetTopPx + plan.insetBottomPx - plan.heightPx)

        // The anchor (a buffer row), mapped through the edits since it was taken.
        var anchorRow = 0
        if let version = state.anchorVersion {
            if version == snap.version {
                anchorRow = snap.point(at: min(state.anchorOffset, snap.utf8Count)).row
            } else if let moved = buffer.map(state.anchorOffset, from: version, bias: .before) {   // text inserted at the anchor stays in view
                anchorRow = snap.point(at: min(moved, snap.utf8Count)).row
            } else {
                anchorRow = state.anchorRow
            }
        }
        anchorRow = min(max(0, anchorRow), max(0, bufferRows - 1))
        // A view that has not been laid out starts at the very top (virtual lines before the first row included).
        var topPx = state.anchorVersion == nil ? 0 : map.displayRow(ofBufferRow: anchorRow) * pitchPx + state.remainderPx

        // A position assigned to the scroll state is adopted before this frame's wheel travel (`CV-T`).
        var adopted = false
        if let scroll = scrollStateObject {
            let revision = scroll.revision   // observed: an assignment wakes the view, its own reports do not
            if state.scrollRevisionSeen != revision {
                let target = scroll.current
                topPx = Int((max(0, target.row) * Double(pitchPx)).rounded())
                state.scrollXPx = Int((max(0, target.x) * scaleD).rounded())
                state.pendingX = 0
                state.pendingY = 0
                state.scrollRevisionSeen = revision
                adopted = true
            }
        }

        // Wheel travel folds in; the fraction of a device pixel stays pending.
        let dy = state.pendingY * scaleD
        let wholeY = Int(dy.rounded(.towardZero))
        topPx += wholeY
        state.pendingY = (dy - Double(wholeY)) / scaleD
        let dx = state.pendingX * scaleD
        let wholeX = Int(dx.rounded(.towardZero))
        state.scrollXPx += wholeX
        state.pendingX = (dx - Double(wholeX)) / scaleD

        // A drag held outside the view scrolls by the frame's time (`CV-AD`): the offsets are a pure function of
        // the state input wrote and `frame.timestamp`, so repeating a phase repeats its answer.
        let autoscroll = state.dragging ? state.autoscroll : nil
        if let auto = autoscroll {
            let elapsed = max(0, frame.timestamp - auto.start)
            topPx = auto.baseTopPx + Int((auto.vy * elapsed * scaleD).rounded())
            state.scrollXPx = auto.baseXPx + Int((auto.vx * elapsed * scaleD).rounded())
            state.pendingX = 0
            state.pendingY = 0
        }

        // `select(_:reveal: true)` centres the head's row (`CV-P`). A view mounting honours a reveal no view has taken
        // in yet (pending), at its first frame with a viewport (`CV-BA`); a mounted view honours a serial that moved
        // under the same state, and a swapped state reveals nothing (`CV-AY`).
        let serial = source.revealSerial
        let sourceID = ObjectIdentifier(source)
        var nearestReveal = false
        if state.revealSeen == nil && (plan.widthPx <= 0 || plan.heightPx <= 0) {
            // not laid out with a real viewport yet: leave the reveal pending for the first frame that has one
        } else {
            let reveals: Bool
            if let seen = state.revealSeen {
                reveals = seen != serial && state.revealSource == sourceID
            } else {
                reveals = serial != source.revealHandledSerial || (source.revealHandledFrame === frame && serial != 0)
            }
            if reveals {
                let head = snap.point(at: min(primary.head, snap.utf8Count)).row
                topPx = map.displayRow(ofBufferRow: head) * pitchPx - (plan.visibleHeightPx - pitchPx) / 2   // `CV-AU`: centred between the margins
            }
            if source.revealHandledSerial != serial {
                source.revealHandledSerial = serial
                source.revealHandledFrame = frame
            }
            let nearest = source.nearestRevealSerial
            if let seen = state.nearestSeen { nearestReveal = seen != nearest && state.revealSource == sourceID }
            state.nearestSeen = nearest
            state.revealSeen = serial
            state.revealSource = sourceID
        }
        // A key or an edit asked for the caret to be in view (`CV-X`): the least scroll that shows its row.
        let revealsCaret = state.revealsCaret || nearestReveal   // `CV-BJ`: a selection helper asks the same least-scroll reveal
        let headRow = snap.point(at: min(primary.head, snap.utf8Count)).row
        if revealsCaret {
            state.revealsCaret = false
            let rowTop = map.displayRow(ofBufferRow: headRow) * pitchPx
            if rowTop < topPx {
                topPx = rowTop
            } else if rowTop + pitchPx > topPx + plan.visibleHeightPx {   // `CV-AU`: out from under the bottom margin
                topPx = rowTop + pitchPx - plan.visibleHeightPx
            }
        }
        topPx = min(max(0, topPx), plan.maxTopPx)
        plan.topPx = topPx
        let firstRow = topPx / pitchPx
        // The new anchor: the buffer row the first display row shows, or sits before.
        var anchorBuffer = 0
        switch map.row(atDisplay: firstRow) {
        case .buffer(let row): anchorBuffer = row
        case .virtual(_, _, let gap): anchorBuffer = min(gap, max(0, bufferRows - 1))
        }
        anchorBuffer = min(max(0, anchorBuffer), max(0, bufferRows - 1))
        state.anchorRow = anchorBuffer
        state.anchorOffset = snap.lineRange(anchorBuffer).lowerBound
        state.anchorVersion = snap.version
        state.remainderPx = topPx - map.displayRow(ofBufferRow: anchorBuffer) * pitchPx

        // One buffer row's layout from the text now, through the cache: the rows below, the caret's reveal and
        // (kept on the plan) a key's vertical motion all go through it (`CV-X`).
        let advancePx = max(1.0, metrics.space * scaleD)
        let view = self
        // Faces (`CV-BY`): resolved only for a line that is shaped, and only when some run sets one.
        let faces: CodeFaces? = decorations.hasFaces
            ? CodeFaces(font: { code in cache.face(code, base: font, request: view.fontDescriptor(in: environment), system: system) },
                        baselinePx: { cache.underlineMetrics(of: font, scale: scale, system: system).baselinePx })
            : nil
        func layoutOfRow(_ row: Int, _ snapshot: CodeSnapshot, _ scrollXPx: Int) -> CodeLineLayout {
            view.decorations.sync()
            let range = snapshot.lineRange(row)
            let styling = view.decorations.stylingOfLine(range)
            return view.lineLayout(bytes: snapshot.utf8(in: range), knownHash: nil, parts: styling.foreground, digest: styling.digest,
                                   font: font, system: system, scale: scale, cache: cache, spaceAdvance: metrics.space,
                                   scrollXPx: scrollXPx, textViewPx: textViewPx, advancePx: advancePx, faces: faces)
        }

        // Horizontal extent: estimated from the longest line, corrected upward by what was laid out.
        var revealX: Int?
        if revealsCaret {
            let layout = layoutOfRow(headRow, snap, state.scrollXPx)
            let local = min(primary.head, snap.utf8Count) - snap.lineRange(headRow).lowerBound
            let points = layout.x(ofByte: local) ?? (local < layout.windowStart ? layout.caretX.first : layout.caretX.last) ?? 0
            let reveal = Int((points * scaleD).rounded())
            revealX = reveal
            state.measuredWidthPx = max(state.measuredWidthPx, reveal + 1)
        }
        let estimate = Int((Double(snap.longestLineScalars) * metrics.space * scaleD).rounded(.up))
        plan.maxScrollXPx = max(0, max(estimate, state.measuredWidthPx) + plan.padPx - textViewPx)
        if let x = revealX {
            let margin = Int((3 * advancePx).rounded())
            if x < state.scrollXPx + margin {
                state.scrollXPx = max(0, x - margin)
            } else if x > state.scrollXPx + textViewPx - margin {
                state.scrollXPx = x - textViewPx + margin
            }
        }
        state.scrollXPx = min(max(0, state.scrollXPx), plan.maxScrollXPx)
        plan.scrollXPx = state.scrollXPx
        if let auto = autoscroll {   // the display link keeps running while the view can still move; at a limit it rests
            let movingY = (auto.vy < 0 && topPx > 0) || (auto.vy > 0 && topPx < plan.maxTopPx)
            let movingX = (auto.vx < 0 && state.scrollXPx > 0) || (auto.vx > 0 && state.scrollXPx < plan.maxScrollXPx)
            if movingY || movingX { frame.noteActiveAnimation() }
        }
        let settledScrollX = state.scrollXPx
        plan.layoutRow = { row, snapshot in layoutOfRow(row, snapshot, settledScrollX) }
        let decorationsForHits = decorations
        plan.gutterBarOf = { row in decorationsForHits.gutterBar(overRow: row) }
        plan.changeBarOf = { row in decorationsForHits.changeBar(overRow: row) }
        plan.ownerOf = { id in decorationsForHits.owner(ofID: id) }

        // The rows: the visible ones and one of overscan each side.
        // `CV-AU`: a display row's screen y is `insetTop + row * pitch - topPx`, so the first row that can show (under the
        // top margin included) is the one at `topPx - insetTop`, negative while the margin is uncovered. Unset: `firstRow`.
        let drawBase = topPx - plan.insetTopPx
        let drawFirst = drawBase >= 0 ? drawBase / pitchPx : -((-drawBase + pitchPx - 1) / pitchPx)
        let remainder = drawBase - drawFirst * pitchPx
        let visible = (plan.heightPx + remainder + pitchPx - 1) / pitchPx
        let lower = max(0, drawFirst - 1), upper = min(displayRows, drawFirst + visible + 1)
        var widest = 0
        let decorated = showsNumbers
        plan.rows.reserveCapacity(max(0, upper - lower))
        // The buffer rows the window shows, found with one seek and a forward scan (`CV-AH`).
        var windowFirst = Int.max, windowLast = -1
        if lower < upper {
            for edge in [lower, upper - 1] {
                switch map.row(atDisplay: edge) {
                case .buffer(let row): windowFirst = min(windowFirst, row); windowLast = max(windowLast, row)
                case .virtual(_, _, let gap): windowFirst = min(windowFirst, gap); windowLast = max(windowLast, gap)
                }
            }
        }
        let windowRanges = windowLast >= windowFirst ? snap.lineRanges(rows: windowFirst..<(windowLast + 1)) : []
        func rangeOf(_ row: Int) -> Range<Int> {
            let at = row - windowFirst
            return at >= 0 && at < windowRanges.count ? windowRanges[at] : snap.lineRange(row)
        }
        var display = lower
        while display < upper {
            let top = plan.originY + (display - drawFirst) * pitchPx - remainder
            switch map.row(atDisplay: display) {
            case .buffer(let row):
                let range = rangeOf(row)
                var styling = decorations.stylingOfLine(range)
                var bytes = snap.utf8(in: range)
                var rowMarked: CodeViewPlan.Row.Marked?
                // Only the composing row is laid out with the marked text in it: one cache miss (`CV-AA`).
                if let marked, marked.offset >= range.lowerBound, marked.offset <= range.upperBound, bytes.count <= Self.longLineBytes {
                    let at = marked.offset - range.lowerBound
                    let inserted = Array(marked.composition.text.utf8)
                    bytes.insert(contentsOf: inserted, at: at)
                    styling.foreground = Self.splittingParts(styling.foreground, at: at, inserting: inserted.count)
                    styling.digest = CodeDecorations.digest(of: styling.foreground)
                    let characters = marked.composition.text
                    let low = marked.composition.selection.lowerBound, high = marked.composition.selection.upperBound
                    let before = characters.prefix(low).utf8.count
                    rowMarked = .init(at: at, length: inserted.count, caretBytes: before,
                                      selected: before..<(before + characters.dropFirst(low).prefix(high - low).utf8.count))
                }
                let layout = lineLayout(bytes: bytes, knownHash: nil, parts: styling.foreground, digest: styling.digest,
                                        font: font, system: system, scale: scale, cache: cache, spaceAdvance: metrics.space,
                                        scrollXPx: state.scrollXPx, textViewPx: textViewPx, advancePx: advancePx, faces: faces)
                widest = max(widest, Int((layout.width * scaleD).rounded(.up)))
                var label: CodeLineLayout?
                var labelWidth = 0
                var payload = decorations.lineDecoration(row: row)
                var foldMark: CodeFoldMark?
                var foldedChange: Range<Int>?
                if let foldLayout, let k = foldLayout.spans.spanIndex(headedBy: row) {   // a folded header (`CV-BM`)
                    let end = foldLayout.spans.ends[k]
                    if let strongest = decorations.strongestMarker(in: row..<end) {   // the hidden rows' strongest marker
                        var merged = payload ?? LineDecorationPayload()
                        merged.marker = strongest.marker; merged.markerTag = strongest.markerTag; merged.markerOwner = strongest.markerOwner
                        payload = merged
                    }
                    if plan.changePx > 0, payload?.changeBar == nil, let hidden = decorations.firstChange(in: (row + 1)..<end),
                       let hiddenBar = hidden.changeBar {   // `CV-BS`: the first hidden change shows as .modified
                        var merged = payload ?? LineDecorationPayload()
                        merged.changeBar = .modified(hiddenBar.color); merged.changeTag = hidden.changeTag; merged.changeOwner = hidden.changeOwner
                        payload = merged
                        foldedChange = foldLayout.spans.folds[k]
                    }
                    let gap = max(1, Int((metrics.space * scaleD).rounded()))
                    let glyphs = cache.marker("\u{22EF}", font: font, system: system, scale: scale, spaceAdvance: metrics.space)
                    let endPoints = layout.x(ofByte: bytes.count) ?? (bytes.count < layout.windowStart ? layout.caretX.first : layout.caretX.last) ?? 0
                    foldMark = CodeFoldMark(lines: foldLayout.spans.folds[k], glyphs: glyphs,
                                            offsetPx: Int((endPoints * scaleD).rounded()) + gap / 2, gapPx: gap,
                                            glyphWidthPx: Int((glyphs.width * scaleD).rounded()))
                }
                var chevron: UInt8 = 0
                if !foldable.isEmpty, plan.chevronPx > 0, CodeViewPlan.foldableIndex(startingAt: row, in: foldable) != nil {   // `CV-BN`
                    chevron = foldLayout?.spans.spanIndex(headedBy: row) != nil ? 2 : 1
                }
                let marker = payload?.marker.flatMap { $0.text.isEmpty ? nil : $0 }
                var laneMarker: CodeLineLayout?
                var laneMarkerWidth = 0
                if let marker, plan.laneWidthPx > 0 {
                    let made = cache.marker(marker.text, font: font, system: system, scale: scale, spaceAdvance: metrics.space)
                    laneMarker = made
                    laneMarkerWidth = Int((made.width * scaleD).rounded())
                }
                var labelColor: Color?
                if decorated {
                    if let marker, plan.markersReplaceNumbers {   // the marker takes the number's place
                        let made = cache.marker(marker.text, font: font, system: system, scale: scale, spaceAdvance: metrics.space)
                        label = made
                        labelWidth = Int((made.width * scaleD).rounded())
                        labelColor = marker.color
                    } else {
                        let made = cache.number(row + 1, font: font, system: system, scale: scale, spaceAdvance: metrics.space)
                        label = made
                        labelWidth = Int((made.width * scaleD).rounded())
                    }
                }
                plan.rows.append(.init(display: display, buffer: row, isVirtual: false, top: top, range: range, textStart: range.lowerBound,
                                       layout: layout, styling: styling, tint: payload?.background, bar: payload?.gutterBar,
                                       label: label, labelWidthPx: labelWidth, labelColor: labelColor, virtualText: nil,
                                       tag: payload?.tag, anchorLine: row, marked: rowMarked, owner: payload?.owner ?? 0,
                                       laneMarker: laneMarker, laneMarkerWidthPx: laneMarkerWidth, laneMarkerColor: marker?.color,
                                       markerTag: payload?.markerTag, markerOwner: payload?.markerOwner ?? 0,
                                       hasMarker: marker != nil && (plan.laneWidthPx > 0 || plan.markersReplaceNumbers), fold: foldMark, chevron: chevron,
                                       changeBar: plan.changePx > 0 ? payload?.changeBar : nil, changeTag: payload?.changeTag,
                                       changeOwner: payload?.changeOwner ?? 0, foldedChange: foldedChange))
            case .virtual(let group, let lineIndex, let gap):
                let line = group.lines[lineIndex]
                let layout = lineLayout(bytes: line.bytes, knownHash: line.hash, parts: line.styling.foreground, digest: line.styling.digest,
                                        font: font, system: system, scale: scale, cache: cache, spaceAdvance: metrics.space,
                                        scrollXPx: state.scrollXPx, textViewPx: textViewPx, advancePx: advancePx, faces: faces)
                widest = max(widest, Int((layout.width * scaleD).rounded(.up)))
                var label: CodeLineLayout?
                var labelWidth = 0
                if decorated, let marker = line.marker, !marker.text.isEmpty {
                    let made = cache.marker(marker.text, font: font, system: system, scale: scale, spaceAdvance: metrics.space)
                    label = made
                    labelWidth = Int((made.width * scaleD).rounded())
                }
                let start = gap < bufferRows ? rangeOf(gap).lowerBound : snap.utf8Count
                plan.rows.append(.init(display: display, buffer: gap, isVirtual: true, top: top, range: start..<start, textStart: 0,
                                       layout: layout, styling: line.styling, tint: group.background, bar: group.gutterBar,
                                       label: label, labelWidthPx: labelWidth, labelColor: line.marker?.color, virtualText: line.text,
                                       tag: group.tag, anchorLine: group.anchoredAfter ? max(0, gap - 1) : gap, owner: group.owner))
            }
            display += 1
        }
        state.measuredWidthPx = max(state.measuredWidthPx, widest)
        var from = 0
        while from < plan.rows.count, plan.rows[from].top + pitchPx <= plan.originY { from += 1 }
        var to = from
        while to < plan.rows.count, plan.rows[to].top < plan.originY + plan.heightPx { to += 1 }
        plan.shownFrom = from
        plan.shownTo = to
        if !plan.allSelections.isEmpty {
            plan.visibleSelections = Self.selections(plan.allSelections, touching: plan.rows[from..<to], visited: &frame.codeWork.selectionsVisited)
        }

        frame.codeWork.linesShaped += cache.shapedTotal - shapedBefore
        frame.codeWork.highlightRunsVisited += decorations.runsVisited - runsBefore

        // The scroll position is reported after the build, outside every phase (`CV-T`).
        if scrollStateObject != nil || onScrollAction != nil {
            if state.reportedTopPx != topPx || state.reportedXPx != state.scrollXPx {
                let silent = adopted || state.reportedTopPx == nil
                state.reportedTopPx = topPx
                state.reportedXPx = state.scrollXPx
                let position = CodeScrollPosition(row: Double(topPx) / Double(pitchPx), x: Double(state.scrollXPx) / scaleD)
                let scroll = scrollStateObject, action = onScrollAction
                frame.animationStore.lifecycle.enqueue(LifecycleEvent(owner: id, action: {
                    MainActor.assumeIsolated {
                        scroll?.publish(position)
                        if !silent { action?(position) }
                    }
                }, departed: nil))
            }
        }

        // The provider is asked after the frame, outside every phase, for the rows shown or a viewport off.
        if decorations.highlightProvider != nil {
            let wanted = max(0, anchorBuffer - visible)..<min(snap.lineCount, anchorBuffer + 2 * visible + 1)
            if let rows = decorations.rowsNeedingHighlights(in: wanted, snapshot: snap), decorations.shouldRequest(rows) {
                let decorations = self.decorations
                frame.animationStore.lifecycle.enqueue(LifecycleEvent(owner: id, action: { [weak decorations] in
                    guard let decorations, let provider = decorations.highlightProvider else { return }
                    provider.decorations(decorations, needHighlightsForRows: rows, in: decorations.buffer.snapshot())
                }, departed: nil))
            }
        }
        // The selection a held drag has now, from the pointer and the scroll of this frame (`CV-AD`).
        if autoscroll != nil, state.dragging, state.optionMode == 0, let auto = autoscroll {
            let topPoint = Double(plan.originY), bottomPoint = Double(plan.originY + plan.heightPx - 1)
            let y = min(max(auto.pointerY * scaleD, topPoint), bottomPoint) / scaleD
            let offset = plan.offset(at: Point(x: Pixels(Float(auto.pointerX)), y: Pixels(Float(y))))
            let live = plan.dragSelection(to: offset, origin: state.dragOriginLower..<state.dragOriginUpper,
                                          granularity: state.dragGranularity)
            plan.liveDragSelection = live
            plan.selection = live.range
            plan.head = live.head
        }
        // The column selection a held ⌥ drag has now (`CV-BK`): the same, for every selection of the column.
        if autoscroll != nil, state.dragging, state.optionMode == 2, let auto = autoscroll, !plan.rows.isEmpty {
            let topPoint = Double(plan.originY), bottomPoint = Double(plan.originY + plan.heightPx - 1)
            let y = min(max(auto.pointerY * scaleD, topPoint), bottomPoint) / scaleD
            let point = Point(x: Pixels(Float(auto.pointerX)), y: Pixels(Float(y)))
            let live = plan.columnSelections(pressRow: state.optionRow, pressX: state.optionX,
                                             pointerRow: plan.columnRow(at: point, towards: state.optionRow),
                                             pointerX: plan.textX(of: point), tabColumns: tabColumns,
                                             limit: CodeSelectionState.selectionLimit, hidden: source.isFoldHidden(line:))
            plan.liveColumnSelections = live
            plan.allSelections = live.selections.count > 1 ? live.selections : []
            plan.primaryIndex = live.primary
            plan.selection = live.selections[live.primary].range
            plan.head = live.selections[live.primary].head
            plan.visibleSelections = 0..<0
            if !plan.allSelections.isEmpty {
                plan.visibleSelections = Self.selections(plan.allSelections, touching: plan.rows[from..<to], visited: &frame.codeWork.selectionsVisited)
            }
        }
        // The caret's blink restarts when it moves, an edit lands, the marked text changes or the view gains focus (`CV-AC`).
        if caretBlink == .on {
            let serial = source.mutationSerial
            let moved = state.blinkSelection != plan.selection || state.blinkHead != plan.head || state.blinkVersion != snap.version
                || state.blinkFocused != focused || state.blinkComposition != state.composition.text || state.blinkSerial != serial
            if moved {
                state.blinkSelection = plan.selection
                state.blinkHead = plan.head
                state.blinkVersion = snap.version
                state.blinkFocused = focused
                state.blinkComposition = state.composition.text
                state.blinkSerial = serial
                state.blinkEpoch = frame.timestamp
            }
        }
        return (plan, state)
    }

    /// The index range of `selections` (sorted, non-overlapping) that touch the byte span of `rows`' buffer rows,
    /// from two binary searches: O(log n + the range) however many selections there are (`CV-BG`). A selection
    /// touches the span when it ends at or after its start and begins at or before its end. `visited` is counted
    /// with each probe and each selection of the range.
    static func selections(_ selections: [CodeSelection], touching rows: ArraySlice<CodeViewPlan.Row>, visited: inout Int) -> Range<Int> {
        guard let first = rows.first(where: { !$0.isVirtual }), let last = rows.last(where: { !$0.isVirtual }) else { return 0..<0 }
        let low = first.range.lowerBound, high = last.range.upperBound
        // The first selection ending at or after `low`.
        var lo = 0, hi = selections.count
        while lo < hi {
            let mid = (lo + hi) / 2
            visited += 1
            if selections[mid].range.upperBound < low { lo = mid + 1 } else { hi = mid }
        }
        let start = lo
        // The first selection beginning after `high`.
        hi = selections.count
        while lo < hi {
            let mid = (lo + hi) / 2
            visited += 1
            if selections[mid].range.lowerBound <= high { lo = mid + 1 } else { hi = mid }
        }
        visited += lo - start
        return start..<lo
    }

    /// `parts` (a line's foreground partition) with an unstyled stretch of `length` bytes inserted at byte `at`.
    static func splittingParts(_ parts: [(bytes: Int, style: CodeStyleID?, face: UInt8)], at: Int,
                               inserting length: Int) -> [(bytes: Int, style: CodeStyleID?, face: UInt8)] {
        var out: [(bytes: Int, style: CodeStyleID?, face: UInt8)] = []
        out.reserveCapacity(parts.count + 2)
        var position = 0
        var done = false
        for part in parts {
            if !done && at == position {
                out.append((length, nil, 0))
                done = true
            }
            if !done && at < position + part.bytes {
                out.append((at - position, part.style, part.face))
                out.append((length, nil, 0))
                out.append((position + part.bytes - at, part.style, part.face))
                done = true
            } else {
                out.append(part)
            }
            position += part.bytes
        }
        if !done { out.append((length, nil, 0)) }
        return out
    }

    /// One line's layout, from the cache or shaped (a long line only in its column window). `knownHash` is the
    /// hash of `bytes` when the caller has it (a virtual line's).
    @MainActor
    func lineLayout(bytes: [UInt8], knownHash: UInt64?, parts partsIn: [(bytes: Int, style: CodeStyleID?, face: UInt8)], digest digestIn: UInt64,
                            font: FontKey, system: any TextSystem, scale: Float, cache: CodeLineCache,
                            spaceAdvance: Double, scrollXPx: Int, textViewPx: Int, advancePx: Double,
                            faces: CodeFaces? = nil) -> CodeLineLayout {
        var windowStart = 0, windowEnd = bytes.count
        var windowX = 0.0
        var parts = partsIn
        var digest = digestIn
        if bytes.count > Self.longLineBytes {
            let first = max(0, Int(Double(scrollXPx) / advancePx) - 256) / 256 * 256
            let last = (Int(Double(scrollXPx + textViewPx) / advancePx) + 2 + 256 + 255) / 256 * 256
            var column = 0
            var start = bytes.count, end = bytes.count
            for index in bytes.indices where bytes[index] & 0xC0 != 0x80 {
                if column == first { start = index }
                if column == last { end = index; break }
                column += 1
            }
            if first == 0 { start = 0 }
            windowStart = start
            windowEnd = max(start, end)
            windowX = (Double(first) * spaceAdvance * Double(scale)).rounded() / Double(scale)
            parts = CodeDecorations.slice(parts, windowStart..<windowEnd)
            digest = CodeDecorations.digest(of: parts)
        }
        let whole = windowStart == 0 && windowEnd == bytes.count
        let hash = whole ? (knownHash ?? codeHash(bytes, windowStart, windowEnd)) : codeHash(bytes, windowStart, windowEnd)
        let key = CodeLineKey(textHash: hash, byteCount: windowEnd - windowStart, styleDigest: digest, font: font,
                              scaleBits: scale.bitPattern, tabColumns: tabColumns, system: ObjectIdentifier(system),
                              windowStart: whole ? 0 : windowStart, windowEnd: whole ? 0 : windowEnd)
        let tabs = tabColumns
        return cache.layout(key) {
            buildCodeLine(bytes: bytes[windowStart..<windowEnd], windowStart: windowStart, windowX: windowX, parts: parts, partOffset: 0,
                          font: font, scale: scale, tabColumns: tabs, spaceAdvance: spaceAdvance, system: system, faces: faces)
        }
    }

    // MARK: Paint

    /// Whether the blink draws the caret at this frame's time (`CV-AC`): a pure function of `frame.timestamp` and the
    /// epoch input and prepaint stored, so no state is written here. It also asks the timeline store for a frame at
    /// the next toggle, and keeps retained paint from replaying a caret frozen in one phase.
    @MainActor
    func caretIsShown(_ id: GlobalElementID, pass: inout PaintPass) -> Bool {
        guard caretBlink == .on else { return true }
        let now = pass.frame.timestamp
        let epoch = pass.readState(id, initial: CodeViewState()).blinkEpoch
        let elapsed = now - epoch
        guard elapsed >= 0 else { return true }
        let halves = (elapsed / CodeCaretBlink.halfPeriod).rounded(.down)
        let visible = Int(halves) % 2 == 0
        pass.frame.animationStore.timeline.noteDeadline(atTimestamp: epoch + (halves + 1) * CodeCaretBlink.halfPeriod, frameTimestamp: now, owner: id,
                                                              stateTable: pass.frame.stateTable)
        pass.frame.taintRetention("codeCaretBlink")
        return visible
    }

    /// Draws `row`'s underlines (`CV-AM`, `CV-AN`). A straight line is whole-pixel rectangles: one for a solid
    /// pattern, the pattern's dashes otherwise, their cycle starting at the first column. A squiggle is one stroked
    /// path per run: whole periods from the period boundary at or before the run's start, counted from the first
    /// column, so its shape depends on the period count and the scale alone, the same stretch of any run scrolls by
    /// whole pixels (a raster-cache hit), and the run is cut by a clip.
    @MainActor
    func paintUnderlines(row: CodeViewPlan.Row, plan: CodeViewPlan, metrics: CodeUnderlineMetrics, tokens: Hsla,
                         pass: inout PaintPass) {
        let scale = plan.scale
        let scaleD = Double(scale)
        let decorations = decorations
        let zero = Point(x: Pixels(0), y: Pixels(0))
        let lineEnd = row.isVirtual ? Int.max : row.range.upperBound
        let spacePx = max(1, Int((plan.spaceAdvance * scaleD).rounded()))
        let baseline = row.top + metrics.baselinePx
        func x(_ byte: Int) -> Int {
            let local = row.layoutByte(byte)
            let points = row.layout.x(ofByte: local)
                ?? (local < row.layout.windowStart ? row.layout.caretX.first : row.layout.caretX.last) ?? 0
            return plan.textOriginX + Int((points * scaleD).rounded())
        }
        func box(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> Bounds<Pixels> {
            Bounds(origin: Point(x: Pixels(Float(x0) / scale), y: Pixels(Float(y0) / scale)),
                   size: Size(width: Pixels(Float(max(0, x1 - x0)) / scale), height: Pixels(Float(max(0, y1 - y0)) / scale)))
        }
        for entry in row.styling.underlines {
            let lo = entry.range.lowerBound, hi = entry.range.upperBound
            let x0 = x(min(lo, lineEnd))
            let x1 = x(min(hi, lineEnd)) + (hi > lineEnd ? spacePx : 0)
            guard x1 > x0 else { continue }
            // The colour: the underline's own, else the text colour where the run starts.
            let color: Hsla
            if let own = entry.underline.color {
                color = pass.resolve(own)
            } else {
                var position = row.textStart, found = tokens
                for part in row.styling.foreground {
                    if lo < position + part.bytes {
                        if let style = part.style, let foreground = decorations.style(style).foreground { found = pass.resolve(foreground) }
                        break
                    }
                    position += part.bytes
                }
                color = found
            }
            switch entry.underline.shape {
            case .line(let pattern):
                let thickness = max(1, Int((metrics.thickness * scaleD).rounded()))
                let top = baseline + Int((metrics.position * scaleD).rounded()) - thickness / 2
                if pattern == .solid {
                    pass.fill(box(x0, top, x1, top + thickness), color: color)
                } else {
                    let unit = linePatternUnit(thickness: metrics.thickness) * scaleD
                    for piece in linePatternSegments(pattern, unit: unit, origin: Double(plan.textOriginX),
                                                     from: Double(x0), to: Double(x1)) {
                        let a = Int(piece.min.rounded()), b = Int(piece.max.rounded())
                        if b > a { pass.fill(box(a, top, b, top + thickness), color: color) }
                    }
                }
            case .wavy:
                let size = metrics.fontSize / 12
                let period = max(2, Int((4 * size * scaleD).rounded()))
                let half = Double(period) / 2
                let amplitude = max(1.0, 1.5 * size * scaleD)   // centre to crest
                let thickness = max(1, Int(scaleD.rounded()))
                let centre = Double(baseline + Int((metrics.position * scaleD).rounded()))
                let origin = plan.textOriginX
                let firstPeriod = Int((Double(x0 - origin) / Double(period)).rounded(.down))
                let lastPeriod = Int((Double(x1 - origin) / Double(period)).rounded(.up))
                let periods = max(1, lastPeriod - firstPeriod)
                let startX = Double(origin + firstPeriod * period)
                func point(_ px: Double, _ py: Double) -> Point<Pixels> { Point(x: Pixels(Float(px / scaleD)), y: Pixels(Float(py / scaleD))) }
                let path = Path { p in
                    p.move(to: point(startX, centre + amplitude))
                    var h = 0
                    while h < periods * 2 {
                        let from = startX + Double(h) * half, rising = h % 2 == 0
                        let ya = centre + (rising ? amplitude : -amplitude), yb = centre + (rising ? -amplitude : amplitude)
                        p.addCurve(to: point(from + half, yb), control1: point(from + 0.3642 * half, ya),
                                   control2: point(from + 0.6358 * half, yb))
                        h += 1
                    }
                }
                let reach = Int(amplitude.rounded(.up)) + thickness
                pass.clipped(to: box(x0, Int(centre) - reach, x1, Int(centre) + reach + 1), offsetBy: zero) {
                    pass.drawPath(path, stroke: StrokeStyle(lineWidth: Pixels(Float(Double(thickness) / scaleD)), lineJoin: .round),
                                  color: color)
                }
            }
        }
    }

    @MainActor
    func paintContent(_ id: GlobalElementID, bounds: Bounds<Pixels>, plan: CodeViewPlan, pass: inout PaintPass) { // swiftlint:disable:this cyclomatic_complexity function_body_length - one paint pass over every CodeView layer, in paint order
        let scale = plan.scale
        let scaleD = Double(scale)
        let theme = decorations.theme
        let zero = Point(x: Pixels(0), y: Pixels(0))
        func rect(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> Bounds<Pixels> {
            Bounds(origin: Point(x: Pixels(Float(x0) / scale), y: Pixels(Float(y0) / scale)),
                   size: Size(width: Pixels(Float(max(0, x1 - x0)) / scale), height: Pixels(Float(max(0, y1 - y0)) / scale)))
        }
        let viewTop = plan.originY, viewBottom = plan.originY + plan.heightPx
        let textLeft = plan.originX + plan.gutterPx
        let textRight = plan.originX + plan.widthPx
        let from = plan.shownFrom, to = plan.shownTo
        let frame = pass.frame
        frame.codeWork.linesPainted += to - from

        pass.fill(bounds, color: pass.resolve(theme.background))
        pass.clipped(to: bounds, offsetBy: zero) {
            if let gutterBackground = theme.gutterBackground, plan.gutterPx > 0 {
                pass.fill(rect(plan.originX, viewTop, textLeft, viewBottom), color: pass.resolve(gutterBackground))
            }
            // 1. Line tints: consecutive rows with an equal tint are one rectangle.
            var index = from
            while index < to {
                guard let color = plan.rows[index].tint else {
                    index += 1
                    continue
                }
                var end = index
                while end + 1 < to, plan.rows[end + 1].tint == color { end += 1 }
                pass.fill(rect(plan.originX, plan.rows[index].top, textRight, plan.rows[end].top + plan.pitchPx), color: pass.resolve(color))
                index = end + 1
            }
            // 2. The current line: the caret's row, while nothing is selected (`CV-AE`).
            if let currentLine = theme.currentLine, plan.selection.isEmpty {
                var r = from
                while r < to {
                    let row = plan.rows[r]
                    if !row.isVirtual && plan.head >= row.range.lowerBound && plan.head <= row.range.upperBound {
                        pass.fill(rect(plan.originX, row.top, textRight, row.top + plan.pitchPx), color: pass.resolve(currentLine))
                        break
                    }
                    r += 1
                }
            }
            let findVisitedBefore = decorations.findMatchesVisited
            defer { frame.codeWork.findMatchesVisited += decorations.findMatchesVisited - findVisitedBefore }
            // The text region: backgrounds of runs, the selection and the glyphs.
            pass.clipped(to: rect(textLeft, viewTop, textRight, viewBottom), offsetBy: zero) {
                let tokens = pass.resolve(theme.foreground)
                let selectionColor = pass.resolve(plan.windowIsKey && pass.isFocused(id) ? theme.selection : theme.inactiveSelection)   // `CV-BB`
                let findColor = pass.resolve(theme.findMatch), currentFindColor = pass.resolve(theme.currentFindMatch)
                let currentMatch = decorations.currentMatch
                let currentBorder = currentMatch != nil ? theme.currentFindMatchBorder.map { pass.resolve($0) } : nil   // `CV-CC`
                let currentRange = currentBorder != nil ? currentMatch.map { decorations.match(at: $0) } : nil
                var colors: [Hsla] = []
                var selectionCursor = plan.visibleSelections.lowerBound
                var rowIndex = from
                while rowIndex < to {
                    let row = plan.rows[rowIndex]
                    rowIndex += 1
                    func x(_ byte: Int) -> Int {
                        let local = row.layoutByte(byte)
                        let points = row.layout.x(ofByte: local)
                            ?? (local < row.layout.windowStart ? row.layout.caretX.first : row.layout.caretX.last) ?? 0
                        return plan.textOriginX + Int((points * scaleD).rounded())
                    }
                    var b = 0
                    while b < row.styling.backgrounds.count {
                        let background = row.styling.backgrounds[b]
                        pass.fill(rect(x(background.range.lowerBound), row.top, x(background.range.upperBound), row.top + plan.pitchPx),
                                  color: pass.resolve(background.color))
                        b += 1
                    }
                    // 3. Find matches: only this row's, found by a binary search of the sorted matches (`CV-AE`).
                    if !row.isVirtual {
                        let span = decorations.findSpan(in: row.range)
                        var m = span.lowerBound
                        while m < span.upperBound {
                            let match = decorations.match(at: m)
                            let lo = max(match.lowerBound, row.range.lowerBound), hi = min(match.upperBound, row.range.upperBound)
                            if lo < hi {
                                pass.fill(rect(x(lo), row.top, x(hi), row.top + plan.pitchPx),
                                          color: m == currentMatch ? currentFindColor : findColor)
                            }
                            m += 1
                        }
                    }
                    // 3b. The non-current placeholders of a running snippet (`CV-BR`), found by binary search.
                    if let snippet = plan.snippet, let tint = theme.snippetPlaceholder, !row.isVirtual {
                        let color = pass.resolve(tint)
                        snippet.forEachTinted(in: row.range) { placeholder in
                            let lo = max(placeholder.lowerBound, row.range.lowerBound), hi = min(placeholder.upperBound, row.range.upperBound)
                            if lo < hi { pass.fill(rect(x(lo), row.top, x(hi), row.top + plan.pitchPx), color: color) }
                        }
                    }
                    // 4. The selection, with the line break's tail past the end of a selected line (buffer rows only).
                    @MainActor func paintSelection(_ selection: Range<Int>) {
                        let lo = max(selection.lowerBound, row.range.lowerBound), hi = min(selection.upperBound, row.range.upperBound)
                        let breaks = selection.lowerBound <= row.range.upperBound && selection.upperBound > row.range.upperBound
                            && row.buffer + 1 < plan.snapshot.lineCount
                        if lo < hi || breaks {
                            let x0 = x(min(lo, hi)), x1 = x(max(lo, hi)) + (breaks ? Int((4 * scaleD).rounded()) : 0)
                            pass.fill(rect(x0, row.top, x1, row.top + plan.pitchPx), color: selectionColor)
                        }
                    }
                    if !row.isVirtual {
                        if plan.allSelections.isEmpty {
                            if !plan.selection.isEmpty { paintSelection(plan.selection) }
                        } else {   // `CV-BG`: every selection touching this row, the primary as the frame has it
                            while selectionCursor < plan.visibleSelections.upperBound
                                    && plan.allSelections[selectionCursor].range.upperBound < row.range.lowerBound { selectionCursor += 1 }
                            var k = selectionCursor
                            while k < plan.visibleSelections.upperBound {
                                let selection = k == plan.primaryIndex ? plan.selection : plan.allSelections[k].range
                                if selection.lowerBound > row.range.upperBound && k != plan.primaryIndex { break }
                                if !selection.isEmpty { paintSelection(selection) }
                                k += 1
                            }
                        }
                    }
                    // 4b. The current match's border (`CV-CC`): this row's piece of it, over the find fills and the selection,
                    // under the glyphs, a 1 pt inset stroke of the fill's rect (square, as the fill).
                    if let border = currentBorder, let match = currentRange, !row.isVirtual {
                        let lo = max(match.lowerBound, row.range.lowerBound), hi = min(match.upperBound, row.range.upperBound)
                        if lo < hi {
                            pass.fill(rect(x(lo), row.top, x(hi), row.top + plan.pitchPx), color: .transparent,
                                      borderColor: border, borderWidths: Edges(all: Pixels(1)))
                        }
                    }
                    // 5. The glyphs, translated by whole device pixels.
                    colors.removeAll(keepingCapacity: true)
                    var p = 0
                    while p < row.styling.foreground.count {
                        let part = row.styling.foreground[p]
                        if let style = part.style, let foreground = decorations.style(style).foreground {
                            colors.append(pass.resolve(foreground))
                        } else {
                            colors.append(tokens)
                        }
                        p += 1
                    }
                    if colors.isEmpty { colors.append(tokens) }
                    let dx = plan.textOriginX
                    let glyphs = row.layout.glyphs, parts = row.layout.glyphParts
                    let lastColor = colors.count - 1
                    var emitted = 0
                    var g = 0
                    while g < glyphs.count {
                        let glyph = glyphs[g]
                        let px = glyph.pixelX + dx
                        if px >= textLeft - 4 * plan.pitchPx && px <= textRight {
                            pass.draw(TextGlyph(key: glyph.key, pixelX: px, baselineY: glyph.baselineY + row.top),
                                      color: colors[min(Int(parts[g]), lastColor)])
                            emitted += 1
                        }
                        g += 1
                    }
                    frame.codeWork.glyphsEmitted += emitted
                }
                // 6. Underlines, after every row's glyphs and backgrounds so a squiggle that reaches into the next row is
                // not covered by that row's tint (`CV-AM`).
                if let underlineMetrics = plan.underlineMetrics {
                    var r = from
                    while r < to {
                        let row = plan.rows[r]
                        r += 1
                        if !row.styling.underlines.isEmpty {
                            paintUnderlines(row: row, plan: plan, metrics: underlineMetrics, tokens: tokens, pass: &pass)
                        }
                    }
                }
                // 7. The input method's marked text: underlined, the selected clause doubly.
                var markedRow = from
                while markedRow < to {
                    let row = plan.rows[markedRow]
                    markedRow += 1
                    if let marked = row.marked {
                        func xl(_ local: Int) -> Int {
                            let points = row.layout.x(ofByte: local)
                                ?? (local < row.layout.windowStart ? row.layout.caretX.first : row.layout.caretX.last) ?? 0
                            return plan.textOriginX + Int((points * scaleD).rounded())
                        }
                        let thickness = max(1, Int(scaleD.rounded()))
                        let bottom = row.top + plan.pitchPx
                        pass.fill(rect(xl(marked.at), bottom - thickness, xl(marked.at + marked.length), bottom), color: tokens)
                        if !marked.selected.isEmpty {
                            pass.fill(rect(xl(marked.at + marked.selected.lowerBound), bottom - 2 * thickness,
                                           xl(marked.at + marked.selected.upperBound), bottom), color: tokens)
                        }
                    }
                }
                // 8. The caret: a bar a point wide at the head, while the view has focus and nothing is selected.
                if plan.allSelections.isEmpty {
                    if plan.selection.isEmpty, pass.isFocused(id), !pass.hostDrawsCaret(for: id), let caret = plan.caretPosition(), caretIsShown(id, pass: &pass) {   // the host draws the primary caret (`UT-C`)
                        let width = max(1, Int(scaleD.rounded()))
                        pass.fill(rect(caret.x, caret.top, caret.x + width, caret.top + plan.pitchPx),
                                  color: pass.resolve(theme.caret ?? theme.foreground))
                    }
                } else if pass.isFocused(id) {   // `CV-BG`: a caret for every visible empty selection, all in one blink phase
                    let hostDrawsPrimary = pass.hostDrawsCaret(for: id)
                    var shown: Bool?
                    var rowCursor = 0
                    var k = plan.visibleSelections.lowerBound
                    while k < plan.visibleSelections.upperBound {
                        let isPrimary = k == plan.primaryIndex
                        if isPrimary && hostDrawsPrimary { k += 1; continue }   // the host draws the primary caret (`UT-C`); the others stay MetalUI's
                        let selection = isPrimary ? plan.selection : plan.allSelections[k].range
                        let head = isPrimary ? plan.head : plan.allSelections[k].head
                        k += 1
                        guard selection.isEmpty else { continue }
                        var fresh = 0   // the primary may be out of order with the sweep (a drag, marked text)
                        guard let caret = isPrimary ? plan.caretPosition(at: head, primary: true, from: &fresh)
                                : plan.caretPosition(at: head, primary: false, from: &rowCursor) else { continue }
                        if shown == nil { shown = caretIsShown(id, pass: &pass) }
                        guard shown == true else { break }
                        let width = max(1, Int(scaleD.rounded()))
                        pass.fill(rect(caret.x, caret.top, caret.x + width, caret.top + plan.pitchPx),
                                  color: pass.resolve(theme.caret ?? theme.foreground))
                    }
                }
            }
            // 9. The gutter: numbers and markers, then the author bars.
            if plan.gutterPx > 0 {
                let numbers = pass.resolve(theme.gutterForeground)
                pass.clipped(to: rect(plan.originX, viewTop, textLeft, viewBottom), offsetBy: zero) {
                    var rowIndex = from
                    while rowIndex < to {
                        let row = plan.rows[rowIndex]
                        rowIndex += 1
                        if let marker = row.laneMarker {   // a marker in the lane, centred (`CV-AP`)
                            let color = row.laneMarkerColor.map { pass.resolve($0) } ?? numbers
                            let dx = plan.originX + (plan.laneWidthPx - row.laneMarkerWidthPx) / 2
                            let cut = row.laneMarkerWidthPx > plan.laneWidthPx   // `CV-BU`: a long marker is cut to the lane
                            if cut {
                                pass.clipped(to: rect(plan.originX, row.top, plan.originX + plan.laneWidthPx, row.top + plan.pitchPx), offsetBy: zero) {
                                    var g = 0
                                    while g < marker.glyphs.count {
                                        let glyph = marker.glyphs[g]
                                        pass.draw(TextGlyph(key: glyph.key, pixelX: glyph.pixelX + dx, baselineY: glyph.baselineY + row.top), color: color)
                                        g += 1
                                    }
                                }
                            } else {
                                var g = 0
                                while g < marker.glyphs.count {
                                    let glyph = marker.glyphs[g]
                                    pass.draw(TextGlyph(key: glyph.key, pixelX: glyph.pixelX + dx, baselineY: glyph.baselineY + row.top), color: color)
                                    g += 1
                                }
                            }
                        }
                        if row.chevron != 0, row.chevron == 2 || plan.chevronsShown,
                           let glyphs = row.chevron == 2 ? plan.chevronFolded : plan.chevronOpen {   // `CV-BN`: drawn by translation
                            let widthPx = Int((glyphs.width * scaleD).rounded())
                            let cx = textLeft - plan.chevronPx + (plan.chevronPx - widthPx) / 2
                            var g = 0
                            while g < glyphs.glyphs.count {
                                let glyph = glyphs.glyphs[g]
                                pass.draw(TextGlyph(key: glyph.key, pixelX: glyph.pixelX + cx, baselineY: glyph.baselineY + row.top), color: numbers)
                                g += 1
                            }
                        }
                        guard let label = row.label else { continue }
                        let color = row.labelColor.map { pass.resolve($0) } ?? numbers
                        let dx = textLeft - plan.chevronPx - plan.changePx - plan.padPx - row.labelWidthPx
                        var g = 0
                        while g < label.glyphs.count {
                            let glyph = label.glyphs[g]
                            pass.draw(TextGlyph(key: glyph.key, pixelX: glyph.pixelX + dx, baselineY: glyph.baselineY + row.top), color: color)
                            g += 1
                        }
                    }
                    if plan.changePx > 0 {   // `CV-BS`: the change lane, left of the chevrons and of the gutter bar's column
                        let laneLeft = plan.changeLaneRight - plan.changePx
                        let changeWidth = max(1, Int((3 * scaleD).rounded()))
                        var r = from
                        while r < to {
                            guard let mark = plan.rows[r].changeBar else { r += 1; continue }
                            if case .deletedAbove = mark {
                                // VS Code's triangle: a right-pointing wedge on the row's top edge, drawn as one-pixel
                                // strips (plain rect fills), its base on the lane's left and its tip a bar's width in.
                                let top = plan.rows[r].top
                                let half = max(2, changeWidth)
                                let color = pass.resolve(mark.color)
                                var k = -(half - 1)
                                while k <= half - 1 {
                                    let w = max(1, changeWidth * (half - abs(k)) / half)
                                    pass.fill(rect(laneLeft, top + k, laneLeft + w, top + k + 1), color: color)
                                    k += 1
                                }
                                r += 1
                                continue
                            }
                            var end = r
                            while end + 1 < to, plan.rows[end + 1].changeBar == mark { end += 1 }
                            pass.fill(rect(laneLeft, plan.rows[r].top, laneLeft + changeWidth, plan.rows[end].top + plan.pitchPx),
                                      color: pass.resolve(mark.color))
                            r = end + 1
                        }
                    }
                    let barWidth = max(1, Int((3 * scaleD).rounded()))
                    var i = from
                    while i < to {
                        guard let bar = plan.rows[i].bar else {
                            i += 1
                            continue
                        }
                        var end = i
                        while end + 1 < to, plan.rows[end + 1].bar == bar { end += 1 }
                        pass.fill(rect(textLeft - barWidth - Int(scaleD.rounded()), plan.rows[i].top, textLeft - Int(scaleD.rounded()),
                                       plan.rows[end].top + plan.pitchPx), color: pass.resolve(bar))
                        i = end + 1
                    }
                }
            }
        }
        // 10. The scroll indicators: numeric extents, faded from the last wheel (`CV-O`).
        let lastScroll = pass.readState(id, initial: CodeViewState()).lastScrollTime
        var vertical = ScrollChrome(axis: .vertical, cornerRadius: Pixels(0), indicatorVisibility: .automatic)
        vertical.indicatorInset = plan.indicatorInset   // `CV-AU`
        vertical.paintIndicator(bounds: bounds, offset: Double(plan.topPx) / scaleD,
                                content: Double(plan.maxTopPx + plan.heightPx) / scaleD, viewport: Double(plan.heightPx) / scaleD,
                                lastScroll: lastScroll, pass: &pass)
        let horizontal = ScrollChrome(axis: .horizontal, cornerRadius: Pixels(0), indicatorVisibility: .automatic)
        let textBounds = Bounds(origin: Point(x: Pixels(Float(textLeft) / scale), y: bounds.origin.y),
                                size: Size(width: Pixels(Float(textRight - textLeft) / scale), height: bounds.size.height))
        horizontal.paintIndicator(bounds: textBounds, offset: Double(plan.scrollXPx) / scaleD,
                                  content: Double(plan.maxScrollXPx + (textRight - textLeft)) / scaleD,
                                  viewport: Double(textRight - textLeft) / scaleD, lastScroll: lastScroll, pass: &pass)
    }
}
