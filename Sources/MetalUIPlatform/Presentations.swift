import MetalUICore

// File dialogs and alerts at the platform seam (rulings `SV-B`, `SV-E`; spec
// `docs/superpowers/specs/2026-10-04-platform-services-design.md` §3). Values:
// `MetalUI` builds one of these from a `.fileImporter`/`.fileExporter`/
// `.alert` or a `FileDialogs` call and hands it to
// `PlatformWindow.presentFileDialog(_:)`/`presentAlert(_:)`; the platform shows
// it natively or declines, and answers later with a queued `InputEvent`
// (`.fileDialogResult`, `.alertResult`) naming the request's `token` — never
// inside the presenting call (`MN-C` item 4's reason). No closure and no
// Foundation type crosses the seam: a chosen file is a file-system path
// `String`, which `MetalUI` turns into a `URL`.

/// A file type at the seam (ruling `SV-E`): `ContentType` reduced to strings —
/// its uniform type identifier, every identifier it conforms to
/// (transitively), and the filename extensions that name it, preferred first.
/// AppKit maps it to a `UTType`; SDL filters by its extensions alone
/// (divergence 129).
public struct PlatformFileType: Sendable, Equatable {
    /// The uniform type identifier, e.g. `public.json`.
    public var identifier: String
    /// Every identifier this type conforms to, transitively; never contains
    /// `identifier` itself.
    public var conformsTo: [String]
    /// The filename extensions naming this type, without a dot, preferred
    /// first; empty when the type has none of its own (`public.data`).
    public var filenameExtensions: [String]
    /// A human-readable name for the type, e.g. `JSON`; `nil` when the type
    /// has none. A platform with no type system shows it as the filter's name
    /// (ruling `VD-G`).
    public var localizedDescription: String?

    /// A file type named `identifier`, conforming to `conformsTo`, named by
    /// `filenameExtensions`, described to a person by `localizedDescription`.
    public init(identifier: String, conformsTo: [String] = [], filenameExtensions: [String] = [],
                localizedDescription: String? = nil) {
        self.identifier = identifier
        self.conformsTo = conformsTo
        self.filenameExtensions = filenameExtensions
        self.localizedDescription = localizedDescription
    }

    /// Whether this is a directory type — `public.directory` or a type
    /// conforming to it, such as `public.folder` (ruling `SV-AM`). An open
    /// dialog allowing one chooses directories.
    public var isDirectory: Bool {
        identifier == "public.directory" || conformsTo.contains("public.directory")
    }
}

/// A request to show an open or save dialog (ruling `SV-B`), answered by
/// `InputEvent.fileDialogResult` carrying the same `token`.
public struct PlatformFileDialog: Sendable, Equatable {
    /// Which dialog.
    public enum Kind: Sendable, Equatable {
        /// Choose existing files or directories — one, or several when
        /// `allowsMultipleSelection`. Which of the two follows `allowedTypes`
        /// (`canChooseFiles`, `canChooseDirectories`; ruling `SV-AM`, which
        /// amends `SV-F`'s files only).
        case open(allowsMultipleSelection: Bool)
        /// Choose where to save, the name field holding `defaultFilename`.
        case save(defaultFilename: String?)
    }

    /// Names this request in its answer; unique among a window's requests.
    public var token: Int
    /// Which dialog.
    public var kind: Kind
    /// The types the dialog offers; empty offers every file.
    public var allowedTypes: [PlatformFileType]
    /// The dialog's title, where the platform shows one; `nil` for its own.
    public var title: String?
    /// The confirming button's title, where the platform takes one; `nil` for
    /// its own ("Open", "Save"). What `.fileDialogConfirmationLabel(_:)` sets
    /// (ruling `SV-AO`).
    public var prompt: String?
    /// The explanatory text the panel shows, where the platform takes one;
    /// `nil` for none. What `.fileDialogMessage(_:)` sets (ruling `SV-AO`):
    /// `NSSavePanel.message` on AppKit; SDL has no such field and shows it in
    /// the dialog's title (divergence 935).
    public var message: String?
    /// The directory the dialog starts in, as a file-system path; `nil` for
    /// the system's own (ruling `SV-AQ`). What `.fileDialogDefaultDirectory(_:)`
    /// and the `directory:` argument of `FileDialogs` set: `NSSavePanel.directoryURL`
    /// on AppKit, SDL's `default_location` elsewhere. A path that does not
    /// exist is passed through; the platform falls back.
    public var directory: String?

    /// A request `token` for a dialog of `kind` offering `allowedTypes`.
    public init(token: Int, kind: Kind, allowedTypes: [PlatformFileType] = [],
                title: String? = nil, prompt: String? = nil, message: String? = nil,
                directory: String? = nil) {
        self.token = token
        self.kind = kind
        self.allowedTypes = allowedTypes
        self.title = title
        self.prompt = prompt
        self.message = message
        self.directory = directory
    }

    /// Whether the dialog chooses directories (ruling `SV-AM`): an open
    /// dialog with a directory type among `allowedTypes`
    /// (`PlatformFileType.isDirectory`, e.g. `public.folder`) — NSOpenPanel's
    /// `canChooseDirectories`. Never a save dialog; never an empty list or
    /// `public.item`, which allow every *file*.
    public var canChooseDirectories: Bool {
        guard case .open = kind else { return false }
        return allowedTypes.contains(where: \.isDirectory)
    }

    /// Whether the dialog chooses files (ruling `SV-AM`): a save dialog, or an
    /// open dialog whose `allowedTypes` are empty or hold a type that is not a
    /// directory type — `false` only for an open dialog over directory types
    /// alone (`[.folder]`), whose chosen paths are directories.
    /// NSOpenPanel's `canChooseFiles`.
    public var canChooseFiles: Bool {
        guard case .open = kind else { return true }
        return allowedTypes.isEmpty || allowedTypes.contains(where: { !$0.isDirectory })
    }
}

/// A file dialog's answer (ruling `SV-B` item 2), delivered as
/// `InputEvent.fileDialogResult` after `presentFileDialog(_:)` returned.
public struct FileDialogResultEvent: Sendable, Equatable {
    /// How the dialog ended.
    public enum Outcome: Sendable, Equatable {
        /// The user chose these files — file-system paths, never empty.
        case chosen([String])
        /// The user cancelled.
        case cancelled
        /// The platform could not show or complete the dialog; the message is
        /// the platform's (SDL's `SDL_GetError()`).
        case failed(String)
    }

    /// The answered request's `PlatformFileDialog.token`.
    public var token: Int
    /// How the dialog ended.
    public var outcome: Outcome

    /// The answer `outcome` to request `token`.
    public init(token: Int, outcome: Outcome) {
        self.token = token
        self.outcome = outcome
    }
}

/// One button of a `PlatformAlert` (rulings `SV-I` item 3, `SV-X`): its title
/// and the roles `AlertButtons.resolve` gave it. At most one button is the
/// default (Return) and at most one the cancel button (Escape).
public struct PlatformAlertButton: Sendable, Equatable {
    /// The button's title.
    public var title: String
    /// Whether the button's action is destructive (shown in red on AppKit).
    public var isDestructive: Bool
    /// Whether Return presses it.
    public var isDefault: Bool
    /// Whether Escape presses it.
    public var isCancel: Bool

    /// A button titled `title` with the given roles.
    public init(title: String, isDestructive: Bool = false, isDefault: Bool = false, isCancel: Bool = false) {
        self.title = title
        self.isDestructive = isDestructive
        self.isDefault = isDefault
        self.isCancel = isCancel
    }
}

/// How a `PlatformAlert` is presented (ruling `UK-I`): a platform with one alert form (AppKit's
/// `NSAlert`, SDL's drawn alert) ignores it; UIKit shows a confirmation dialog as an action sheet.
public enum PlatformAlertStyle: Sendable, Equatable {
    /// An alert (`.alert`).
    case alert
    /// A confirmation dialog (`.confirmationDialog`).
    case confirmationDialog
}

/// A request to show an alert (rulings `SV-B`, `SV-J`), answered by
/// `InputEvent.alertResult` carrying the same `token`.
public struct PlatformAlert: Sendable, Equatable {
    /// Names this request in its answer; unique among a window's requests.
    public var token: Int
    /// The alert's title.
    public var title: String
    /// The text under the title, if any.
    public var message: String?
    /// The buttons in display order — the order AppKit adds them to an
    /// `NSAlert` (two side by side, the first on the trailing side; three or
    /// more stacked top-down).
    public var buttons: [PlatformAlertButton]
    /// Whether this is an alert or a confirmation dialog; `.alert` by default.
    public var style: PlatformAlertStyle

    /// A request `token` for an alert titled `title`.
    public init(token: Int, title: String, message: String?, buttons: [PlatformAlertButton],
                style: PlatformAlertStyle = .alert) {
        self.style = style
        self.token = token
        self.title = title
        self.message = message
        self.buttons = buttons
    }
}

/// An alert's answer (ruling `SV-B` item 2), delivered as
/// `InputEvent.alertResult` after `presentAlert(_:)` returned.
public struct AlertResultEvent: Sendable, Equatable {
    /// The answered request's `PlatformAlert.token`.
    public var token: Int
    /// The pressed button's index in `PlatformAlert.buttons`; `nil` when the
    /// alert was dismissed without a button.
    public var button: Int?

    /// The answer `button` to request `token`.
    public init(token: Int, button: Int?) {
        self.token = token
        self.button = button
    }
}
