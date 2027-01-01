import MetalUICore
import MetalUIMarkdown

/// A ready-made ``MarkdownCodeHighlighter`` for the languages chat replies fence most (`BM-Q`): Swift, Python,
/// JavaScript and TypeScript, JSON, shell and Markdown. Opt in with
/// `MarkdownView(..).codeHighlighter(BasicCodeHighlighter())`; the default stays plain text.
///
/// It reads the fence's info string (first word, any case): `swift`; `py`, `python`; `js`, `javascript`, `jsx`,
/// `ts`, `typescript`, `tsx`; `json`, `jsonc`; `sh`, `bash`, `zsh`, `shell`, `console`; `md`, `markdown`. Any other
/// language, or none, answers no runs (plain text). The lexer is one hand-written pass over the UTF-8 bytes with a
/// keyword table per language: not a parser, so it colours what a reader would, not what a compiler would (a
/// regular-expression literal is not told from a division, and with no ``Palette/interpolation`` a Swift string
/// interpolation is coloured as part of its string). It is linear in the code and ends at the end of the text or line on an unterminated string or comment,
/// so the same call is as cheap while a fence streams in (`isClosed` false) as after. It is a
/// ``MarkdownIncrementalCodeHighlighter``: the view resumes the lexer at the last line start it saw, so a streamed token
/// lexes the last chunk, not the fence (`BM-R`).
///
/// Colours come from ``Palette``, whose defaults carry a light and a dark value and so follow the window's
/// appearance. Like every highlighter it is compared by identity: keep one instance, and give the view another to
/// change the palette. MetalUI-only (SwiftUI has no block Markdown).
public final class BasicCodeHighlighter: MarkdownIncrementalCodeHighlighter, Sendable {
    /// The style of each kind of token; `nil` leaves that kind in the code block's own colour.
    public struct Palette: Hashable, Sendable {
        /// `func`, `if`, `return`, shell keywords, Swift and Python decorators and attributes.
        public var keyword: CodeStyle?
        /// A capitalised name (`String`, `HTTPClient`) and the primitive type names of TypeScript and Python.
        public var type: CodeStyle?
        /// A string literal, a template literal included.
        public var string: CodeStyle?
        /// A number: hex, binary, underscores, fractions, exponents.
        public var number: CodeStyle?
        /// A line or block comment.
        public var comment: CodeStyle?
        /// `true`, `false`, `nil`, `null`, `None`, `undefined`.
        public var literal: CodeStyle?
        /// A JSON key, a shell flag or assignment name.
        public var property: CodeStyle?
        /// Operators and brackets; `nil` (the default) colours none, which also skips finding them.
        public var punctuation: CodeStyle?
        /// A shell variable (`$x`, `${x}`).
        public var variable: CodeStyle?
        /// A shell command word.
        public var command: CodeStyle?
        /// A Markdown heading line.
        public var heading: CodeStyle?
        /// Markdown emphasis, `*a*` and `**a**`.
        public var emphasis: CodeStyle?
        /// Markdown inline code and fenced code.
        public var inlineCode: CodeStyle?
        /// A Markdown link, `[text](url)`.
        public var link: CodeStyle?

        // The richer kinds (`BM-X`). Each is `nil` by default, and a `nil` one draws its bytes as they are drawn without
        // it. Setting any of them also lexes more closely: brackets are followed to tell a declaration's names, and a
        // keyword or literal word right after a single `.` is a member rather than a keyword.

        /// A function's name, where it is declared and where it is called (a name right before `(`). `nil` leaves such a
        /// name as it is drawn otherwise, usually plain.
        public var function: CodeStyle?
        /// `@name`; `nil` draws it as ``keyword``.
        public var decorator: CodeStyle?
        /// A name in a declaration's list, or before `=` in a Python call; `nil` leaves it as drawn otherwise.
        public var parameter: CodeStyle?
        /// `= + - * / % < > ! & | ^ ~ ?`, `->`, `...`, and a shell's pipes and redirections; `nil` draws them as
        /// ``punctuation``.
        public var `operator`: CodeStyle?
        /// `self`, `this`, `super`, `cls` and names like `__name__`; `nil` draws the keywords among them as ``keyword``
        /// and leaves the others plain.
        public var selfReference: CodeStyle?
        /// A name of two or more capitals (`MAX_SIZE`); `nil` leaves it plain.
        public var constant: CodeStyle?
        /// An escape in a string (`\n`); `nil` draws it as ``string``.
        public var escape: CodeStyle?
        /// The marks round a value in a string (`{}` in a Python f-string, `\()` in Swift, `${}` in JavaScript). Set, the
        /// value between them is lexed as code and a shell variable in double quotes is a ``variable``; `nil` draws
        /// marks and value as ``string``.
        public var interpolation: CodeStyle?

        /// The default palette's styles; change a field to restyle one kind (`nil` leaves it uncoloured).
        public init() {
            keyword = Self.defaultStyle(0xCF222E, 0xFF7B72)
            type = Self.defaultStyle(0x953800, 0xFFA657)
            string = Self.defaultStyle(0x0A3069, 0xA5D6FF)
            number = Self.defaultStyle(0x0550AE, 0x79C0FF)
            comment = Self.defaultStyle(0x6E7781, 0x8B949E)
            literal = Self.defaultStyle(0x0550AE, 0x79C0FF)
            property = Self.defaultStyle(0x116329, 0x7EE787)
            punctuation = nil
            variable = Self.defaultStyle(0x953800, 0xFFA657)
            command = Self.defaultStyle(0x8250DF, 0xD2A8FF)
            heading = Self.defaultStyle(0x0550AE, 0x79C0FF)
            emphasis = Self.defaultStyle(0x953800, 0xFFA657)
            inlineCode = Self.defaultStyle(0x0A3069, 0xA5D6FF)
            link = Self.defaultStyle(0x0969DA, 0x58A6FF)
        }

        /// The default palette: GitHub's light and dark code colours, chosen by the window's appearance.
        public static let `default` = Palette()

        static func defaultStyle(_ light: UInt32, _ dark: UInt32) -> CodeStyle {
            CodeStyle(foreground: Color(light: Color(hex: light), dark: Color(hex: dark)))
        }

        /// The style for a token kind, by the kind's raw value.
        fileprivate func styles() -> [CodeStyle?] {
            CodeTokenKind.allCases.map { kind in
                switch kind {
                case .keyword: keyword
                case .type: type
                case .string: string
                case .number: number
                case .comment: comment
                case .literal: literal
                case .property: property
                case .punctuation: punctuation
                case .variable: variable
                case .command: command
                case .heading: heading
                case .emphasis: emphasis
                case .code: inlineCode
                case .link: link
                case .function: function
                case .decorator: decorator
                case .parameter: parameter
                case .operator: `operator`
                case .selfReference: selfReference
                case .constant: constant
                case .escape: escape
                case .interpolation: interpolation
                }
            }
        }

        /// What the richer lexer is asked for, or nil when no richer kind has a style and the plain one will do.
        fileprivate func richOptions() -> CodeRichOptions? {
            guard function != nil || decorator != nil || parameter != nil || `operator` != nil || selfReference != nil
                    || constant != nil || escape != nil || interpolation != nil else { return nil }
            return CodeRichOptions(punctuation: punctuation != nil, values: interpolation != nil, escapes: escape != nil,
                                   plainMembers: function != nil)
        }
    }

    /// The palette this highlighter colours with.
    public let palette: Palette
    private let styles: [CodeStyle?]
    private let rich: CodeRichOptions?

    /// A highlighter colouring with `palette`.
    public init(palette: Palette = .default) {
        self.palette = palette
        styles = palette.styles()
        rich = palette.richOptions()
    }

    /// The runs that colour `code` in the language `language` names, in UTF-8 byte ranges; none for another language.
    public func highlight(code: String, language: String?, isClosed: Bool) -> [MarkdownCodeRun] {
        guard let lexed = CodeLanguage(infoString: language) else { return [] }
        if let rich { return runs(CodeLexer.lexRich(code, language: lexed, options: rich).tokens) }
        return runs(CodeLexer.lex(code, language: lexed, punctuation: palette.punctuation != nil).tokens)
    }

    /// The runs for `code` from the line start `start` on, resumed from the lexer state a call returned for it; the state at
    /// each of `offsets` comes with them. The lexer reads no further than the end of the text, so the runs are final
    /// except where a JSON string waits on a `:` (`settledThrough`).
    public func highlight(code: String, language: String?, isClosed: Bool, from start: Int, state: MarkdownCodeResumeState?,
                          checkpointsAt offsets: [Int]) -> MarkdownIncrementalRuns {
        guard let lexed = CodeLanguage(infoString: language) else {
            return MarkdownIncrementalRuns(runs: [], checkpoints: [], settledThrough: code.utf8.count)
        }
        if let rich { return richRuns(code, language: lexed, options: rich, from: start, state: state, checkpointsAt: offsets) }
        var resumeAt = start
        var lexState = CodeLexState.normal
        if let state {
            if let known = state.value as? CodeLexState { lexState = known } else { resumeAt = 0 }   // not ours: from the top
        }
        let result = CodeLexer.lex(code, language: lexed, punctuation: palette.punctuation != nil, from: resumeAt,
                                   state: lexState, checkpointsAt: offsets)
        return MarkdownIncrementalRuns(
            runs: runs(result.tokens),
            checkpoints: result.checkpoints.map { MarkdownCodeCheckpoint(offset: $0.offset, state: MarkdownCodeResumeState($0.state)) },
            settledThrough: result.settledThrough)
    }

    private func richRuns(_ code: String, language: CodeLanguage, options: CodeRichOptions, from start: Int,
                          state: MarkdownCodeResumeState?, checkpointsAt offsets: [Int]) -> MarkdownIncrementalRuns {
        var resumeAt = start
        var lexState = CodeRichState.normal
        if let state {
            if let known = state.value as? CodeRichState { lexState = known } else { resumeAt = 0 }   // not ours: from the top
        }
        let result = CodeLexer.lexRich(code, language: language, options: options, from: resumeAt, state: lexState,
                                       checkpointsAt: offsets)
        return MarkdownIncrementalRuns(
            runs: runs(result.tokens),
            checkpoints: result.checkpoints.map { MarkdownCodeCheckpoint(offset: $0.offset, state: MarkdownCodeResumeState($0.state)) },
            settledThrough: result.settledThrough)
    }

    private func runs(_ tokens: [CodeToken]) -> [MarkdownCodeRun] {
        var runs: [MarkdownCodeRun] = []
        runs.reserveCapacity(tokens.count)
        for token in tokens {
            var style = styles[Int(token.kind.rawValue)]
            if style == nil, let base = token.base { style = styles[Int(base.rawValue)] }
            if let style { runs.append(MarkdownCodeRun(range: token.range, style: style)) }
        }
        return runs
    }
}
