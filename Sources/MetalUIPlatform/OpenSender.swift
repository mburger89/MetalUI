import Foundation

/// The application that asked for an open (ruling `AS-Z`), as macOS reported it: see `OpenRequest.sender`.
///
/// **A hint, not proof.** The bundle identifier and name are what that application's bundle declares, so any
/// application can declare another's: `com.apple.finder` alone does not show Finder asked. An app that trusts a
/// sender by name should also compare ``bundleURL`` (Finder's is `/System/Library/CoreServices/Finder.app`). No
/// code signature is checked. `/usr/bin/open` names neither the Terminal nor the application that ran it.
public struct OpenSender: Sendable, Equatable {
    /// The sender's bundle identifier; `nil` for a tool with no bundle.
    public var bundleIdentifier: String?
    /// The sender's localized name.
    public var name: String?
    /// Where the sender's bundle is.
    public var bundleURL: URL?
    /// The sender is this application: it asked itself.
    public var isCurrentApplication: Bool

    /// A sender with these values.
    public init(bundleIdentifier: String?, name: String?, bundleURL: URL?, isCurrentApplication: Bool) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.bundleURL = bundleURL
        self.isCurrentApplication = isCurrentApplication
    }
}
