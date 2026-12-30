import Foundation
import MetalUIPlatform

/// One open the application was asked for (ruling `AS-Z`, MetalUI-only: SwiftUI's `onOpenURL` gives URLs only):
/// the URLs of one batch and the application that asked, for `.onOpenRequest` and `App.onOpenRequest`.
public struct OpenRequest: Sendable, Equatable {
    /// The documents and URLs, in order.
    public var urls: [URL]

    /// Who asked, or `nil` when macOS did not say. **Treat `nil` as unknown, never as the user.** macOS names the
    /// sender only while its process is still running: at a **cold launch from `/usr/bin/open`** (Terminal, or an
    /// application that runs it) the process has ended and this is `nil`; with the app already running it may
    /// still be `nil`, as `open` is not an application. Always `nil` on SDL (Linux, Windows) and for
    /// ``App/open(_:)-(\[URL\])``. A Finder double-click, a Dock drop, Spotlight and Open Recent are not yet
    /// measured (`docs/verification/human-checks.md`, `OSN`). See ``OpenSender`` on trusting a named sender.
    public var sender: OpenSender?

    /// A request for `urls` from `sender`.
    public init(urls: [URL], sender: OpenSender? = nil) {
        self.urls = urls
        self.sender = sender
    }
}
