import Foundation

// Quick Look at the seam (ruling `SV-BD`, record 512; probe
// `docs/probes/swiftui-quick-look-preview.swift`). `Window` reconciles the
// `.quickLookPreview` records after the frame and asks its platform to show,
// move or hide the one shared preview; the platform answers, from input, with
// `InputEvent.quickLook`.

/// What the window asks its platform to preview (ruling `SV-BD`): the files, in
/// order, and the one shown. Equal values mean "nothing to change".
public struct PlatformQuickLook: Sendable, Equatable {
    /// The files, as file URLs; never empty.
    public var urls: [URL]
    /// The shown file's index in ``urls``.
    public var index: Int

    /// A preview of `urls` showing the one at `index`.
    public init(urls: [URL], index: Int) {
        self.urls = urls
        self.index = index
    }
}

/// What a platform's preview did on its own (ruling `SV-BD`), delivered as
/// `InputEvent.quickLook` — never as an answer to the window's own show, move
/// or hide.
public enum QuickLookEvent: Sendable, Equatable {
    /// The user moved to the file at this index of the shown list.
    case index(Int)
    /// The preview closed, or another owner took it.
    case closed
}

extension PlatformWindow {
    /// Shows `preview` — opening the platform's preview, or replacing what it
    /// shows — and answers whether it could (ruling `SV-BD`). `false` (the
    /// default: SDL has no Quick Look) makes `Window` write the binding `nil`.
    /// AppKit drives the shared `QLPreviewPanel` and later reports the user's
    /// closing and paging as `InputEvent.quickLook`.
    public func showQuickLook(_ preview: PlatformQuickLook) -> Bool { false }

    /// Closes the preview `showQuickLook(_:)` opened, with no event (ruling
    /// `SV-BD`). The default: nothing to close.
    public func hideQuickLook() {}
}
