import Foundation

/// A font file an app supplies for the code points the terminal's own font lacks (`TRM-BS`): Nerd Font symbols
/// (the powerline git-branch U+E0A0, Font Awesome, Devicons, Material Design icons) draw as an empty box in a
/// monospace face that has none, on every platform.
///
/// The terminal asks for it only for a cluster whose own font and the platform's cascade have no glyph (CoreText's
/// "LastResort" box, or the portable system's missing glyph), and only the first time such a cluster is drawn: the
/// file is read and registered then, once per process, never at launch and never when every cluster is covered. A
/// terminal given none costs what it did before. Fonts are tried in order; the first with a glyph draws it, in the
/// terminal's regular weight (a bold or italic cell uses the same glyph) at the terminal's size, on the primary
/// font's baseline, in the cell's foreground colour.
///
/// The font joins no other text: on macOS it is registered for this process by name only, on the portable system
/// outside its cascade. Get *Symbols Nerd Font Mono* from the Nerd Fonts project's "NerdFontsSymbolsOnly" release (nerdfonts.com); an app
/// that ships the font must check and comply with the licenses included in that release. Bundle it in your app and set
/// its URL on the palette:
///
/// ```swift
/// var theme = TerminalPalette.xterm
/// theme.fallbackFonts = [TerminalFallbackFont(contentsOf: bundledSymbolsURL)]
/// TerminalView(snapshotSource: source, theme: theme, ...)
/// ```
///
/// Not supplied by MetalUI itself (a bundled font would cost every app its size). Covers macOS, Linux and Windows.
public struct TerminalFallbackFont: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case url(URL)
        case data([UInt8])
    }
    let source: Source

    /// The font file at `url` (TrueType or OpenType), read when a cluster first needs it.
    public init(contentsOf url: URL) { source = .url(url) }

    /// The font file's bytes, for an app that holds them already.
    public init(data: [UInt8]) { source = .data(data) }

    /// The file's bytes, read now; nil when a URL cannot be read.
    func bytes() -> [UInt8]? {
        switch source {
        case .url(let url): (try? Data(contentsOf: url)).map { [UInt8]($0) }
        case .data(let data): data
        }
    }
}
