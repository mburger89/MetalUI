import Foundation

/// Shows a file in the system's file viewer — MetalUI's `\.revealFile` (ruling `AS-Y`; SwiftUI has no such
/// action). On macOS the file is selected in Finder; on Linux and Windows its folder is opened and the file is
/// not selected.
///
/// ```swift
/// @Environment(\.revealFile) private var revealFile
/// Button("Show in Finder") { revealFile(file) }
/// ```
///
/// Code that holds a window calls `Window.revealFile(_:)` instead.
public struct RevealFileAction: Equatable {
    /// The window's opener, the same stamp `\.openURL` uses (`LI-D`); `nil` off a window.
    let opener: URLOpener?

    /// The same window's action. **Comparable, unlike `OpenURLAction`** (it holds no closure), so a
    /// `.equatable()` component that reads `\.revealFile` is still skipped and replayed.
    public static func == (lhs: RevealFileAction, rhs: RevealFileAction) -> Bool { lhs.opener === rhs.opener }

    /// Asks the window's platform to show `url`, and answers whether the request was made: `false` off a window,
    /// for a URL that is not a file URL, for one that names nothing, and on a platform with no file viewer.
    @MainActor
    @discardableResult
    public func callAsFunction(_ url: URL) -> Bool { opener?.reveal(url) ?? false }
}

extension EnvironmentValues {
    /// Shows a file in the system's file viewer, in the window that reads it (ruling `AS-Y`, MetalUI-only).
    public var revealFile: RevealFileAction { RevealFileAction(opener: self[URLOpenerKey.self]) }
}
