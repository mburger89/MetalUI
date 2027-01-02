import MetalUICore

/// A highlighter's answer for one stretch of a code block: `style` over the UTF-8 byte `range` of the code.
///
/// Ranges are in bytes of the block's `code` (not characters or UTF-16 units), so a highlighter built on
/// tree-sitter or a byte scanner reports what it already has. The view sorts runs, clips overlaps (an earlier
/// run wins the bytes it covers) and snaps an end that falls inside a scalar down to the scalar's start.
/// MetalUI-only (SwiftUI has no block Markdown).
public struct MarkdownCodeRun: Hashable, Sendable {
    /// The UTF-8 byte range the style covers.
    public var range: Range<Int>
    /// The colours: a glyph colour, a background, or both. `CodeView` uses the same type.
    public var style: CodeStyle

    /// A run of `style` over the byte `range`.
    public init(range: Range<Int>, style: CodeStyle) {
        self.range = range
        self.style = style
    }
}

/// Colours the code of a Markdown code block (`BM-F`).
///
/// Set one with ``MarkdownView/codeHighlighter(_:)``; the default is plain text. The view holds it strongly and
/// compares it **by identity**, so changing the colours means giving the view another instance. It is called
/// while a fence's view is built, once per change of that fence (a block that did not change is not built
/// again) and never on a frame where nothing changed, so it must be a pure read of its arguments: no observed
/// writes and no state that makes the same call answer differently. `isClosed` is false while the fence is
/// still streaming in, so a highlighter can answer cheaply or defer. MetalUI-only.
public protocol MarkdownCodeHighlighter: AnyObject {
    /// The runs that colour `code`, in the language named by the fence's info string (`nil` when it has none).
    func highlight(code: String, language: String?, isClosed: Bool) -> [MarkdownCodeRun]
}

/// What a highlighter hands back for a line start so the view can ask for the runs after it later without the lines before
/// it (`BM-R`): opaque to the view, meaningful to the highlighter that made it, for the code as it was when it made it.
/// MetalUI-only.
public struct MarkdownCodeResumeState: Sendable {
    /// What the highlighter stored.
    public var value: any Sendable

    /// A state holding `value`.
    public init(_ value: any Sendable) {
        self.value = value
    }
}

/// A line start of the code and the state a highlighter stood in there (`BM-R`). MetalUI-only.
public struct MarkdownCodeCheckpoint: Sendable {
    /// The UTF-8 byte offset of the line start.
    public var offset: Int
    /// The highlighter's state there.
    public var state: MarkdownCodeResumeState

    /// A checkpoint at `offset`.
    public init(offset: Int, state: MarkdownCodeResumeState) {
        self.offset = offset
        self.state = state
    }
}

/// An incremental highlighter's answer: the runs from the requested line start on, the states at the requested later line
/// starts, and how far the runs are final (`BM-R`). MetalUI-only.
public struct MarkdownIncrementalRuns: Sendable {
    /// The runs from the requested start to the end of the code, as ``MarkdownCodeHighlighter/highlight(code:language:isClosed:)``
    /// would give them for the whole code, none starting before the requested start (a run that crosses it, or a
    /// checkpoint, is cut there).
    public var runs: [MarkdownCodeRun]
    /// The state at each requested offset the code reaches, ascending. A missing one only costs the view a longer
    /// re-highlight the next time.
    public var checkpoints: [MarkdownCodeCheckpoint]
    /// The byte offset before which appending text to the code cannot change a run: runs that end before it are final. The
    /// length of the code when no run looks ahead.
    public var settledThrough: Int

    /// An answer of `runs`, with `checkpoints`, final up to `settledThrough`.
    public init(runs: [MarkdownCodeRun], checkpoints: [MarkdownCodeCheckpoint], settledThrough: Int) {
        self.runs = runs
        self.checkpoints = checkpoints
        self.settledThrough = settledThrough
    }
}

/// A highlighter that can resume at a line start, so a fence that streams in is coloured from where it last ended and
/// not from its first byte (`BM-R`).
///
/// The view calls this instead of the whole-fence ``MarkdownCodeHighlighter/highlight(code:language:isClosed:)`` when the
/// code now begins with every byte it had at the last call (same language and `isClosed`), passing the state this
/// highlighter returned for the start of the last chunk; any other change, and a first call, are from 0 with no state. It
/// shares the whole-fence call's rules: pure, no state of its own, and the answer for a text must not depend on the way it
/// was reached. MetalUI-only.
public protocol MarkdownIncrementalCodeHighlighter: MarkdownCodeHighlighter {
    /// The runs for the code from the line start `start` on (0, with a `nil` state, for all of it), given the `state` this
    /// highlighter returned for that line start, with the state at each of `offsets` (ascending line starts after `start`).
    func highlight(code: String, language: String?, isClosed: Bool, from start: Int, state: MarkdownCodeResumeState?,
                   checkpointsAt offsets: [Int]) -> MarkdownIncrementalRuns
}

/// The pure part of a code block: run normalisation and the cut into chunks of at most 32 lines (`BM-H`).
enum MarkdownCodeSlicing {
    /// Lines per chunk. A streaming token changes only the last chunk, so it shapes at most this many lines
    /// whatever the fence's length.
    static let linesPerChunk = 32

    /// A run inside one chunk, in UTF-8 bytes from the chunk's start.
    struct ChunkRun: Hashable {
        var range: Range<Int>
        var style: CodeStyle
    }

    /// Up to 32 lines of a fence and the runs that colour them.
    struct Chunk: Hashable {
        var index: Int
        var text: String
        var runs: [ChunkRun]
    }

    /// `runs` sorted by start, clipped to `0 ..< byteCount` and against each other, snapped down to scalar
    /// boundaries, with empty runs dropped.
    static func normalized(_ runs: [MarkdownCodeRun], in bytes: [UInt8]) -> [MarkdownCodeRun] {
        bytes.withUnsafeBufferPointer { normalized(runs, in: $0, from: 0) }
    }

    /// ``normalized(_:in:)`` for the bytes of a chunk run starting at the line start `start`: nothing is kept before it.
    static func normalized(_ runs: [MarkdownCodeRun], in bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> [MarkdownCodeRun] {
        if runs.isEmpty { return [] }
        let sorted = runs.sorted { $0.range.lowerBound != $1.range.lowerBound
            ? $0.range.lowerBound < $1.range.lowerBound : $0.range.upperBound < $1.range.upperBound }
        var out: [MarkdownCodeRun] = []
        out.reserveCapacity(sorted.count)
        var cursor = start
        var next = 0
        while next < sorted.count {
            let run = sorted[next]
            next += 1
            var lo = max(run.range.lowerBound, cursor), hi = min(run.range.upperBound, bytes.count)
            while lo > cursor, lo < bytes.count, bytes[lo] & 0xC0 == 0x80 { lo -= 1 }
            while hi > lo, hi < bytes.count, bytes[hi] & 0xC0 == 0x80 { hi -= 1 }
            if hi <= lo { continue }
            out.append(MarkdownCodeRun(range: lo..<hi, style: run.style))
            cursor = hi
        }
        return out
    }

    /// `code` cut into chunks of at most ``linesPerChunk`` lines, each with the normalised `runs` that fall in
    /// it.
    static func chunks(code: String, runs: [MarkdownCodeRun], linesPerChunk: Int = MarkdownCodeSlicing.linesPerChunk)
        -> [Chunk] {
        let bytes = Array(code.utf8)
        let normal = normalized(runs, in: bytes)
        var starts = [0]
        var line = 0
        var i = 0
        while i < bytes.count {
            if bytes[i] == 10 {
                line += 1
                if line % linesPerChunk == 0 { starts.append(i + 1) }
            }
            i += 1
        }
        var chunks: [Chunk] = []
        chunks.reserveCapacity(starts.count)
        var first = 0   // the first run that can still reach a later chunk
        var index = 0
        while index < starts.count {
            let start = starts[index]
            let end = index + 1 < starts.count ? starts[index + 1] - 1 : bytes.count
            while first < normal.count, normal[first].range.upperBound <= start { first += 1 }
            var local: [ChunkRun] = []
            var k = first
            while k < normal.count, normal[k].range.lowerBound < end {
                let r = normal[k].range
                local.append(ChunkRun(range: (max(r.lowerBound, start) - start)..<(min(r.upperBound, end) - start),
                                      style: normal[k].style))
                k += 1
            }
            chunks.append(Chunk(index: index, text: String(decoding: bytes[start..<end], as: UTF8.self), runs: local))
            index += 1
        }
        return chunks
    }

    /// The chunk starts of `bytes` from the chunk start `start` on: `start` itself, then the start of every 32nd line after it.
    static func chunkStarts(in bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> [Int] {
        var starts = [start]
        var line = 0
        var i = start
        while i < bytes.count {
            if bytes[i] == 10 {
                line += 1
                if line.isMultiple(of: linesPerChunk) { starts.append(i + 1) }
            }
            i += 1
        }
        return starts
    }

    /// Whether `text` is the bytes `range` of `bytes`.
    static func bytes(_ bytes: UnsafeBufferPointer<UInt8>, _ range: Range<Int>, equal text: String) -> Bool {
        var text = text
        return text.withUTF8 { other in
            guard other.count == range.count else { return false }
            let a = UnsafeRawBufferPointer(rebasing: UnsafeRawBufferPointer(bytes)[range]), b = UnsafeRawBufferPointer(other)
            var i = 0
            while i + 8 <= a.count {   // eight bytes at a time
                if a.loadUnaligned(fromByteOffset: i, as: UInt64.self) != b.loadUnaligned(fromByteOffset: i, as: UInt64.self) { return false }
                i += 8
            }
            while i < a.count {
                if a[i] != b[i] { return false }
                i += 1
            }
            return true
        }
    }

    /// The chunks of `bytes` that start at `starts` (the first numbered `firstIndex`), each with the `normal` runs that fall
    /// in it. A chunk with the text and runs of `old[index]` is that very value, so comparing it is by identity and no
    /// string is made for it. (`while` loops: a `for` over a sequence costs an allocation a step in a debug build, which the
    /// cost pins read.)
    static func chunks(in bytes: UnsafeBufferPointer<UInt8>, starts: [Int], firstIndex: Int, normal: [MarkdownCodeRun],
                       reusing old: [Chunk]) -> [Chunk] {
        var chunks: [Chunk] = []
        chunks.reserveCapacity(starts.count)
        var first = 0   // the first run that can still reach a later chunk
        var offset = 0
        while offset < starts.count {
            let start = starts[offset]
            let index = firstIndex + offset
            let end = offset + 1 < starts.count ? starts[offset + 1] - 1 : bytes.count
            while first < normal.count, normal[first].range.upperBound <= start { first += 1 }
            var local: [ChunkRun] = []
            var k = first
            while k < normal.count, normal[k].range.lowerBound < end {
                let r = normal[k].range
                local.append(ChunkRun(range: (max(r.lowerBound, start) - start)..<(min(r.upperBound, end) - start),
                                      style: normal[k].style))
                k += 1
            }
            if index < old.count, old[index].runs == local, Self.bytes(bytes, start..<end, equal: old[index].text) {
                chunks.append(old[index])
            } else {
                chunks.append(Chunk(index: index, text: String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<end]), as: UTF8.self),
                                    runs: local))
            }
            offset += 1
        }
        return chunks
    }

    /// The styled content of a chunk: runs with a colour or background are their own segments.
    static func textContent(_ chunk: Chunk) -> TextContent {
        if chunk.runs.isEmpty { return .plain(chunk.text) }
        let bytes = Array(chunk.text.utf8)
        var requests: [TextRunRequest] = []
        var at = 0
        func slice(_ lo: Int, _ hi: Int) -> String { String(decoding: bytes[lo..<hi], as: UTF8.self) }
        for run in chunk.runs {
            if run.range.lowerBound > at { requests.append(TextRunRequest(string: slice(at, run.range.lowerBound))) }
            requests.append(TextRunRequest(string: slice(run.range.lowerBound, run.range.upperBound),
                                           foreground: run.style.foreground, background: run.style.background))
            at = run.range.upperBound
        }
        if at < bytes.count { requests.append(TextRunRequest(string: slice(at, bytes.count))) }
        return collapsedTextContent(requests)
    }
}

/// What one streaming fence remembers between builds (`BM-R`): its chunks and the highlighter's state at the start of each,
/// so a token appended to the code re-cuts and re-highlights only the last chunk and the chunks before it are the same values
/// (the `ForEach` compares them by identity). A memo, not state: every answer is checked against the code it is asked for
/// (the bytes of the chunks held are compared with the start of the code), so asking twice, or in a rolled-back build,
/// answers the same, and a memo that is stale, shared or lost costs a longer cut and never a wrong chunk. It holds the
/// fence's own chunks and at most one state per chunk, and no copy of the code.
final class MarkdownFenceSlices {
    private var primed = false
    private var language: String?
    private var highlighter: (any MarkdownCodeHighlighter)?
    private var chunks: [MarkdownCodeSlicing.Chunk] = []
    /// The highlighter's state at the start of each chunk, kept only for an incremental highlighter; `nil` when it gave none
    /// (chunk 0 starts with none).
    private var states: [MarkdownCodeResumeState?] = []
    /// The offset before which appended text cannot change a run.
    private var settled = Int.max

    /// How many chunks and highlighter states the memo holds (for tests).
    var heldChunkCount: Int { chunks.count }
    var heldStateCount: Int {
        var count = 0
        var i = 0
        while i < states.count {
            if states[i] != nil { count += 1 }
            i += 1
        }
        return count
    }

    /// The chunks of `code` (a fence that is still open) coloured by `highlighter`.
    func chunks(code: String, language: String?, highlighter: (any MarkdownCodeHighlighter)?) -> [MarkdownCodeSlicing.Chunk] {
        var text = code
        return text.withUTF8 { bytes in
            slice(code, bytes, language: language, highlighter: highlighter)
        }
    }

    private func slice(_ code: String, _ bytes: UnsafeBufferPointer<UInt8>, language: String?,
                       highlighter: (any MarkdownCodeHighlighter)?) -> [MarkdownCodeSlicing.Chunk] {
        let incremental = highlighter as? any MarkdownIncrementalCodeHighlighter
        let sameKey = primed && self.language == language
            && markdownHighlighterIdentity(self.highlighter) == markdownHighlighterIdentity(highlighter)
        let old = sameKey ? chunks : []
        // How much of what is held still stands: all of it for the same code, up to the last chunk when the code only grew.
        var resume = 0
        var from = 0
        if !old.isEmpty {
            let held = extent(of: old, in: bytes)
            switch held.kind {
            case .same: return old
            case .grown where highlighter == nil || incremental != nil:
                resume = old.count - 1
                from = held.lastStart
                while resume > 0, from > settled || (incremental != nil && states[resume] == nil) {
                    resume -= 1
                    from = start(of: resume, in: old)
                }
            case .grown, .changed: break
            }
        }
        let tailStarts = MarkdownCodeSlicing.chunkStarts(in: bytes, from: from)
        var runs: [MarkdownCodeRun] = []
        var checkpoints: [MarkdownCodeCheckpoint] = []
        var settledThrough = Int.max
        if let incremental {
            let answer = incremental.highlight(code: code, language: language, isClosed: false, from: from,
                                               state: resume > 0 ? states[resume] : nil,
                                               checkpointsAt: Array(tailStarts.dropFirst()))
            runs = answer.runs
            checkpoints = answer.checkpoints
            settledThrough = answer.settledThrough
        } else if let highlighter {
            runs = highlighter.highlight(code: code, language: language, isClosed: false)
        }
        let normal = MarkdownCodeSlicing.normalized(runs, in: bytes, from: from)
        let tail = MarkdownCodeSlicing.chunks(in: bytes, starts: tailStarts, firstIndex: resume, normal: normal, reusing: old)
        if incremental != nil {
            var kept = Array(states.prefix(resume))
            var offset = 0
            var next = 0
            while offset < tailStarts.count {
                if offset == 0 {
                    kept.append(resume > 0 ? states[resume] : nil)
                } else {
                    while next < checkpoints.count, checkpoints[next].offset < tailStarts[offset] { next += 1 }
                    kept.append(next < checkpoints.count && checkpoints[next].offset == tailStarts[offset] ? checkpoints[next].state : nil)
                }
                offset += 1
            }
            states = kept
        } else {
            states = []
        }
        chunks = old   // the held array is ours again: no second reference stands in the way of the cut below
        chunks.removeSubrange(resume...)
        chunks.append(contentsOf: tail)
        settled = settledThrough
        primed = true
        self.language = language
        self.highlighter = highlighter
        return chunks
    }

    private enum Kind { case same, grown, changed }

    /// Whether `bytes` is the held code (`same`), starts with it (`grown`) or neither, and where its last chunk starts.
    private func extent(of old: [MarkdownCodeSlicing.Chunk], in bytes: UnsafeBufferPointer<UInt8>) -> (kind: Kind, lastStart: Int) {
        var position = 0
        var index = 0
        while index < old.count {
            let length = old[index].text.utf8.count
            guard position + length <= bytes.count, MarkdownCodeSlicing.bytes(bytes, position..<(position + length), equal: old[index].text)
            else { return (.changed, 0) }
            if index == old.count - 1 { return (position + length == bytes.count ? .same : .grown, position) }
            position += length
            guard position < bytes.count, bytes[position] == 10 else { return (.changed, 0) }
            position += 1
            index += 1
        }
        return (.changed, 0)
    }

    /// The offset where chunk `index` of `old` starts: the lengths and separators before it.
    private func start(of index: Int, in old: [MarkdownCodeSlicing.Chunk]) -> Int {
        var position = 0
        var i = 0
        while i < index {
            position += old[i].text.utf8.count + 1
            i += 1
        }
        return position
    }
}

/// The memos of the fences that are streaming, found by the block's ordinal (`BM-R`). **Not `@State`, and not a branch in the
/// view**: a fence that holds `@State` costs 33 allocations a frame more than one that does not even while it is skipped,
/// and an `if`/`else` between an open and a closed fence costs 22, so a closed fence on an idle frame would cost more than it
/// did; a fence that finds its memo here is the same elements as before. The store is bounded (the last `capacity` fences
/// that asked) and every memo is checked against the code it is asked for, so a collision between two fences, or a fence
/// whose memo was dropped, costs one whole cut and never a wrong chunk. A fence that closes drops its memo.
@MainActor
enum MarkdownFenceMemos {
    /// How many streaming fences are remembered: a window shows one or two at a time.
    static let capacity = 8

    struct Key: Hashable {
        let block: Int
        let codeIndex: Int
        let highlighter: ObjectIdentifier?
    }

    private static var memos: [Key: MarkdownFenceSlices] = [:]
    private static var order: [Key] = []

    /// How many fences are remembered (for tests).
    static var count: Int { memos.count }
    static var isEmpty: Bool { memos.isEmpty }

    /// The chunks of a fence: for an open one, from its memo; a closed fence is cut whole, as it always was, and drops its memo.
    static func chunks(key: Key, code: String, language: String?, isClosed: Bool,
                       highlighter: (any MarkdownCodeHighlighter)?) -> [MarkdownCodeSlicing.Chunk] {
        guard !isClosed else {
            if memos.removeValue(forKey: key) != nil { order.removeAll { $0 == key } }
            let runs = highlighter?.highlight(code: code, language: language, isClosed: true) ?? []
            return MarkdownCodeSlicing.chunks(code: code, runs: runs)
        }
        let memo: MarkdownFenceSlices
        if let held = memos[key] {
            memo = held
            if order.last != key {
                order.removeAll { $0 == key }
                order.append(key)
            }
        } else {
            memo = MarkdownFenceSlices()
            memos[key] = memo
            order.append(key)
            if order.count > capacity { memos.removeValue(forKey: order.removeFirst()) }
        }
        return memo.chunks(code: code, language: language, highlighter: highlighter)
    }

    /// Forgets every memo (for tests).
    static func removeAll() {
        memos = [:]
        order = []
    }
}

/// Up to 32 lines of a fence as one monospaced text (`BM-H`). Equatable, so a chunk whose lines and colours
/// did not change is not built again while the last chunk streams.
struct MarkdownCodeChunk: Component, ProposalElementGroup, @MainActor Equatable {
    let chunk: MarkdownCodeSlicing.Chunk
    let font: Font
    let foreground: Color?

    var content: some ProposalElementGroup {
        ProposalText(content: MarkdownCodeSlicing.textContent(chunk))
            .keyingRichLayout()
            .font(font)
            .foregroundColor(foreground)
    }

    static func == (l: MarkdownCodeChunk, r: MarkdownCodeChunk) -> Bool {
        l.chunk == r.chunk && l.font == r.font && l.foreground == r.foreground
    }
}

/// The chunks of a fence before its last, as one component (`BM-R`). Equatable on the chunk values, so while the last chunk
/// streams a frame skips this whole group as one occurrence instead of asking each of its chunks (a skipped occurrence still
/// costs a comparison, an identity and a layout record, and a fence of 100 KB has some 70). It grows by one chunk each 32
/// lines, which rebuilds the group; the chunks in it are still equatable children, so only the new one is built.
struct MarkdownSettledChunks: Component, ProposalElementGroup, @MainActor Equatable {
    let chunks: [MarkdownCodeSlicing.Chunk]
    let font: Font
    let foreground: Color?

    var content: some ProposalElementGroup {
        let font = font, foreground = foreground
        return VStack(alignment: .leading, spacing: Pixels(0)) {
            ForEach(chunks, id: \.index) { chunk in
                MarkdownCodeChunk(chunk: chunk, font: font, foreground: foreground).equatable()
            }
        }
    }

    static func == (l: MarkdownSettledChunks, r: MarkdownSettledChunks) -> Bool {
        l.chunks == r.chunks && l.font == r.font && l.foreground == r.foreground
    }
}

/// The column of a fence's chunks, spaced by the environment's `lineSpacing` (`TE-AZ`): each chunk is one text, so
/// without it the spacing would be missing wherever one chunk ends and the next begins. It reads the value from the
/// layout pass, so it declares no `@Environment` and is otherwise the stack it holds, under the same identity.
struct MarkdownChunkColumn<Content: ProposalElementGroup>: Element {
    var stack: VStack<Content>

    var elementID: ElementID? { nil }

    mutating func requestProposalLayout(_ id: GlobalElementID,
                                        pass: inout LayoutPass) -> (ProposalNodeID, VStack<Content>.Layout) {
        let spacing = pass.environment.lineSpacing
        stack.spacing = Pixels(spacing > 0 && spacing.isFinite ? Float(spacing) : 0)
        return stack.requestProposalLayout(id, pass: &pass)
    }

    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout VStack<Content>.Layout,
                           pass: inout PrepaintPass) -> Content.GroupPrepaint {
        stack.prepaint(id, bounds: bounds, layout: &layout, pass: &pass)
    }

    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout VStack<Content>.Layout,
                        prepaint: inout Content.GroupPrepaint, pass: inout PaintPass) {
        stack.paint(id, bounds: bounds, layout: &layout, prepaint: &prepaint, pass: &pass)
    }
}

extension MarkdownChunkColumn: ProposalElement {}

/// A fenced or indented code block: a rounded box around the chunks, in a horizontal scroller unless the theme
/// wraps (`BM-H`). Equatable on the block and the highlighter's identity, so the highlighter runs once per
/// change of this fence (`BM-F`). A fence that is still open takes its chunks from a memo of the code as it last was, so a
/// token re-cuts and re-colours the last chunk (`BM-R`).
struct MarkdownCodeFence: Component, ProposalElementGroup, @MainActor Equatable {
    let language: String?
    let code: String
    let isClosed: Bool
    let theme: MarkdownTheme
    let highlighter: (any MarkdownCodeHighlighter)?
    /// This fence's position among the document's code blocks (`BM-L`), the suffix of the button's identifier.
    let codeIndex: Int
    /// The block's ordinal among its siblings: with the position, what finds the fence's memo (`BM-R`).
    let blockID: Int
    /// Read by the copy button's action (`BM-K`); an environment reading, so the fence stays comparable by its
    /// stored values (`EE-A`).
    @Environment(\.clipboard) var clipboard

    var content: some ProposalElementGroup {
        let key = MarkdownFenceMemos.Key(block: blockID, codeIndex: codeIndex, highlighter: markdownHighlighterIdentity(highlighter))
        let chunks = MarkdownFenceMemos.chunks(key: key, code: code, language: language, isClosed: isClosed, highlighter: highlighter)
        let theme = theme
        let column = MarkdownChunkColumn(stack: VStack(alignment: .leading, spacing: Pixels(0)) {
            ForEach(chunks, id: \.index) { chunk in
                MarkdownCodeChunk(chunk: chunk, font: theme.codeFont, foreground: theme.codeForeground).equatable()
            }
        })
        let caption = theme.showsCodeLanguage ? language : nil
        let copyButton = theme.showsCodeCopyButton
        let clipboard = clipboard, code = code
        return VStack(alignment: .leading, spacing: Pixels(6)) {
            if let caption {
                ProposalText(verbatim: caption).font(theme.codeCaptionFont).foregroundColor(theme.codeCaptionForeground ?? .secondary)
            }
            if theme.codeWraps {
                column
            } else {
                ProposalScrollView(.horizontal) { column }
            }
        }
        .padding(theme.codeBlockPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: theme.codeBlockCornerRadius).fill(theme.codeBlockBackground)
        }
        .overlay(alignment: .topTrailing) {
            if copyButton {
                MarkdownCopyButton(code: code, clipboard: clipboard, font: theme.codeCaptionFont,
                                   foreground: theme.codeCaptionForeground ?? .secondary,
                                   identifier: theme.codeCopyButtonIdentifierPrefix.map { "\($0)\(codeIndex)" })
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(language ?? "Code")
    }

    static func == (l: MarkdownCodeFence, r: MarkdownCodeFence) -> Bool {
        l.codeIndex == r.codeIndex && l.blockID == r.blockID && l.code == r.code && l.language == r.language
            && l.isClosed == r.isClosed && l.theme == r.theme
            && markdownHighlighterIdentity(l.highlighter) == markdownHighlighterIdentity(r.highlighter)
    }
}

/// A highlighter's identity, `nil` for none: the view compares highlighters by instance.
func markdownHighlighterIdentity(_ highlighter: (any MarkdownCodeHighlighter)?) -> ObjectIdentifier? {
    guard let highlighter else { return nil }
    return ObjectIdentifier(highlighter)
}

/// The fence's copy button (`BM-K`, `BM-L`, `BM-U`). Its own component, so a press writes this `@State` and rebuilds the
/// button alone, never the fence's chunks. The press bumps `presses` from input; ``MarkdownCopyFeedback`` shows the
/// "copied" look for 1.5 s on the window's clock (which tests drive with ticks), and a press during the window restarts it.
struct MarkdownCopyButton: Component, ProposalElementGroup {
    let code: String
    let clipboard: Clipboard
    let font: Font
    /// The icon's colour, the theme's `codeCaptionForeground` or `.secondary` (`BM-W`).
    let foreground: Color
    let identifier: String?
    @State private var presses = 0

    var content: some ProposalElementGroup {
        let code = code, clipboard = clipboard, font = font, foreground = foreground, identifier = identifier
        return MarkdownCopyFeedback(presses: presses) { copied, notePress in
            let copy = {
                if clipboard.write(code) {
                    notePress()
                    presses += 1
                }
            }
            let help = copied ? "Copied" : "Copy code"
            var tapped = Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(font)
                .foregroundColor(foreground)
                .padding(Pixels(6))
                .onTapGesture { copy() }
            // The tooltip rides the tap's own registration, as a tab's menu does (`TBS-Q`): `.help` would wrap the
            // button in one more element (`BM-U`). The area is the whole button.
            tapped.contextual = ContextualAttachment(locatedMenu: nil, help: help)
            let button = tapped
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(copied ? "Copied" : "Copy code")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { copy() }
                .accessibilityHint(help)
            return identifier.map { button.accessibilityIdentifier($0) } ?? button
        }
    }
}

/// What a copy button remembers between builds (`BM-U`), in the window's animation store.
struct MarkdownCopyRecord: Equatable {
    /// The press count the last build saw.
    var presses: Int
    /// When the "copied" look ends; `nil` while it is not showing.
    var until: Double?

    /// How long the checkmark and "Copied" stay.
    static let seconds = 1.5

    /// The record after a build at `now`. A new press (re)starts the look. A button with no record (first built, or
    /// back after being culled) takes the count as it is and shows nothing.
    static func next(_ record: MarkdownCopyRecord?, presses: Int, now: Double) -> MarkdownCopyRecord {
        guard var record else { return MarkdownCopyRecord(presses: presses, until: nil) }
        if record.presses != presses {
            record.presses = presses
            record.until = now + seconds
        } else if let until = record.until, now >= until - 1e-9 {
            record.until = nil
        }
        return record
    }
}

/// Content told whether a press's "copied" look is showing (`BM-U`). Transparent, as a phase animator is: no node and no
/// identity level. While the look shows it asks for **one** frame at its end (``TimelineStore/noteDeadline``), so the wait
/// draws nothing, and taints retention in all three phases: in layout so that a replayed fence cannot drop that request, in
/// prepaint and paint so that no record holds the "copied" look (where its icon is the size of the other, as the bundled
/// ones are, nothing else would refuse the replay).
struct MarkdownCopyFeedback<Content: ProposalElementGroup>: ProposalElementGroup {
    let presses: Int
    /// Told whether the look is showing, and what a press calls before it counts itself.
    let content: (Bool, @escaping () -> Void) -> Content

    init(presses: Int, @ElementBuilder content: @escaping (Bool, @escaping () -> Void) -> Content) {
        self.presses = presses
        self.content = content
    }

    /// The record's key: a `$copied` slot under this position.
    private static func key(under parent: GlobalElementID?, at cursor: Int) -> GlobalElementID {
        let owner = GlobalElementID.child(of: parent, at: cursor, name: nil)
        return GlobalElementID.child(of: owner, at: 0, name: ElementID("$copied"))
    }

    /// The content for this build, and whether its look is showing. A button never pressed reads and writes nothing
    /// (a store entry is one more thing every retained record of its row carries); its press leaves the record the
    /// next build compares its count with.
    private func build(under parent: GlobalElementID?, at cursor: Int, frame: Frame) -> (Content, copied: Bool) {
        let store = frame.animationStore, presses = presses
        let copied = presses > 0 && self.copied(at: Self.key(under: parent, at: cursor), frame: frame)
        let built = content(copied) {
            store.set(MarkdownCopyRecord(presses: presses, until: nil), at: Self.key(under: parent, at: cursor))
        }
        return (built, copied)
    }

    private func copied(at key: GlobalElementID, frame: Frame) -> Bool {
        let store = frame.animationStore
        let record = MarkdownCopyRecord.next(store.value(at: key, as: MarkdownCopyRecord.self), presses: presses,
                                             now: frame.timestamp)
        store.set(record, at: key)
        guard let until = record.until else { return false }
        store.timeline.noteDeadline(atTimestamp: until, frameTimestamp: frame.timestamp, owner: key, stateTable: frame.stateTable)
        frame.taintRetention("markdownCopyFeedback")
        return true
    }

    struct Layout {
        var content: Content
        var contentLayout: Content.GroupLayout
        var copied: Bool
    }

    mutating func requestGroupLayout(under parent: GlobalElementID?, at cursor: inout Int,
                                     pass: inout LayoutPass) -> ([LayoutNodeID], Layout) {
        var (built, copied) = build(under: parent, at: cursor, frame: pass.frame)
        let (nodes, layout) = built.requestGroupLayout(under: parent, at: &cursor, pass: &pass)
        return (nodes, Layout(content: built, contentLayout: layout, copied: copied))
    }

    mutating func requestProposalGroupLayout(under parent: GlobalElementID?, at cursor: inout Int,
                                             pass: inout LayoutPass) -> ([ProposalNodeID], Layout) {
        var (built, copied) = build(under: parent, at: cursor, frame: pass.frame)
        let (nodes, layout) = built.requestProposalGroupLayout(under: parent, at: &cursor, pass: &pass)
        return (nodes, Layout(content: built, contentLayout: layout, copied: copied))
    }

    mutating func prepaintGroup(layout: inout Layout, pass: inout PrepaintPass) -> Content.GroupPrepaint {
        if layout.copied { pass.frame.taintRetention("markdownCopyFeedback") }
        return layout.content.prepaintGroup(layout: &layout.contentLayout, pass: &pass)
    }

    mutating func paintGroup(layout: inout Layout, prepaint: inout Content.GroupPrepaint, pass: inout PaintPass) {
        if layout.copied { pass.frame.taintRetention("markdownCopyFeedback") }
        layout.content.paintGroup(layout: &layout.contentLayout, prepaint: &prepaint, pass: &pass)
    }
}
