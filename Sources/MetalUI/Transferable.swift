import Foundation
import MetalUIPlatform

// Drag and drop's payload protocol (rulings `DN-B`, `DN-S`). MetalUI's own,
// because CoreTransferable exists only on Apple platforms and its
// representations are asynchronous, where MetalUI's drop path delivers items
// inside one input event on every platform. Evidence:
// `docs/probes/swiftui-drag-and-drop.swift`, group `T`.

/// A uniform type identifier and the identifiers it conforms to — UTType's
/// conformance reduced to what drag and drop matches on (ruling `DN-B` item 2).
///
/// Conformance is **transitive**: a type conforms to its declared parents and
/// to everything they conform to. Every built-in conforms to ``item``, and
/// every one but ``item`` to ``data``; a custom type does too unless declared
/// otherwise, since ``init(_:conformingTo:)`` defaults its parents to
/// `[.data]`.
public struct ContentType: Hashable, Sendable, CustomStringConvertible {
    // Equality and hashing ignore `localizedDescription` (ruling `VD-F`): a
    // type is its identifier, conformance and extensions, as UTType's is its
    // identifier; a label must not split a dictionary key.
    public static func == (lhs: ContentType, rhs: ContentType) -> Bool {
        lhs.identifier == rhs.identifier && lhs.conformance == rhs.conformance
            && lhs.filenameExtensions == rhs.filenameExtensions
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identifier)
        hasher.combine(conformance)
        hasher.combine(filenameExtensions)
    }

    /// The identifier, e.g. `public.utf8-plain-text`.
    public let identifier: String
    /// Every identifier this type conforms to, transitively; never contains
    /// ``identifier``.
    public let conformance: Set<String>
    /// The filename extensions naming this type, without a dot, preferred
    /// first (ruling `SV-E`); empty for a type with none of its own. Never
    /// inherited: `.utf8PlainText` has none although `.plainText` has `txt`.
    let filenameExtensions: [String]
    /// A human-readable name for this type, in English for the built-ins
    /// (ruling `VD-F`) — UTType's `localizedDescription`, settable here
    /// because MetalUI has no system type registry to read it from. `nil` for
    /// a custom type declared without one. A file dialog off Apple shows it
    /// as the filter's name (`VD-G`); it takes no part in `==` or hashing.
    public let localizedDescription: String?

    /// A type named `identifier` conforming to `parents` and, transitively,
    /// to everything they conform to, named on disk by `filenameExtensions`
    /// (without a dot, preferred first; ruling `SV-E`) — UTType's
    /// `filenameExtension`/`preferredFilenameExtension` reduced to a list. A
    /// file dialog filters by them where the platform has no type system
    /// (SDL, divergence 129). `localizedDescription` names the type to a
    /// person (ruling `VD-F`); `nil` has a file dialog show its extensions
    /// alone.
    public init(_ identifier: String, conformingTo parents: [ContentType] = [.data],
                filenameExtensions: [String] = [], localizedDescription: String? = nil) {
        self.identifier = identifier
        var all = Set<String>()
        for parent in parents {
            all.insert(parent.identifier)
            all.formUnion(parent.conformance)
        }
        all.remove(identifier)
        self.conformance = all
        self.filenameExtensions = filenameExtensions
        self.localizedDescription = localizedDescription
    }

    private init(root identifier: String, localizedDescription: String) {
        self.identifier = identifier
        self.conformance = []
        self.filenameExtensions = []
        self.localizedDescription = localizedDescription
    }

    /// The first of this type's filename extensions, or `nil` when it has none
    /// — UTType's `preferredFilenameExtension` (ruling `SV-E`).
    public var preferredFilenameExtension: String? { filenameExtensions.first }

    /// Whether this type is `other` or conforms to it.
    public func conforms(to other: ContentType) -> Bool {
        identifier == other.identifier || conformance.contains(other.identifier)
    }

    /// The identifier.
    public var description: String { identifier }

    /// `public.item`: the root; conforms to nothing.
    public static let item = ContentType(root: "public.item", localizedDescription: "Item")
    /// `public.data`: bytes. Conforms to ``item``.
    public static let data = ContentType("public.data", conformingTo: [.item], localizedDescription: "Data")
    /// `public.text`. Conforms to ``data``.
    public static let text = ContentType("public.text", conformingTo: [.data], localizedDescription: "Text")
    /// `public.plain-text`, named `txt`. Conforms to ``text``.
    public static let plainText = ContentType("public.plain-text", conformingTo: [.text],
                                              filenameExtensions: ["txt"], localizedDescription: "Plain text")
    /// `public.utf8-plain-text`, what a `String` drags as. Conforms to ``plainText``.
    public static let utf8PlainText = ContentType("public.utf8-plain-text", conformingTo: [.plainText],
                                                  localizedDescription: "Plain text (UTF-8)")
    /// `public.url`. Conforms to ``data``.
    public static let url = ContentType("public.url", conformingTo: [.data], localizedDescription: "URL")
    /// `public.file-url`. Conforms to ``url``.
    public static let fileURL = ContentType("public.file-url", conformingTo: [.url], localizedDescription: "File URL")
    /// `public.json`, named `json` — what the file dialogs of an app saving
    /// JSON offer (ruling `SV-E`). Conforms to ``text``, as UTType's does. A
    /// file importing both MetalUI and UniformTypeIdentifiers spells
    /// `ContentType.json` where `.json` is ambiguous.
    public static let json = ContentType("public.json", conformingTo: [.text], filenameExtensions: ["json"],
                                       localizedDescription: "JSON")

    /// `public.image`: any image format — UTType's `.image`. Conforms to ``data``. The parent
    /// ``png``, ``tiff`` and ``jpeg`` conform to, so `hasContent(of: .image)` is true for
    /// any of them (ruling `SOC-F`). A file importing both MetalUI and UniformTypeIdentifiers
    /// spells `ContentType.image` where `.image` is ambiguous (as `.json`).
    public static let image = ContentType("public.image", conformingTo: [.data], localizedDescription: "Image")
    /// `public.png`, named `png`. Conforms to ``image``.
    public static let png = ContentType("public.png", conformingTo: [.image], filenameExtensions: ["png"],
                                        localizedDescription: "PNG image")
    /// `public.tiff`, named `tiff` then `tif`. Conforms to ``image``.
    public static let tiff = ContentType("public.tiff", conformingTo: [.image],
                                         filenameExtensions: ["tiff", "tif"], localizedDescription: "TIFF image")
    /// `public.jpeg`, named `jpg` then `jpeg`. Conforms to ``image``.
    public static let jpeg = ContentType("public.jpeg", conformingTo: [.image],
                                         filenameExtensions: ["jpg", "jpeg"], localizedDescription: "JPEG image")

    /// `public.audiovisual-content`: sound, video or both — UTType's
    /// `.audiovisualContent` (ruling `SV-BE`). UTType's parents are `public.content`
    /// and `public.data`; MetalUI has no `public.content`, so, as ``image`` did,
    /// it conforms to ``data`` alone. A file importing both MetalUI and
    /// UniformTypeIdentifiers spells `ContentType.audiovisualContent` where
    /// `.audiovisualContent` is ambiguous.
    public static let audiovisualContent = ContentType("public.audiovisual-content", conformingTo: [.data],
                                                       localizedDescription: "Audio/Video")
    /// `public.movie`: a movie, with or without sound — UTType's `.movie`
    /// (ruling `SV-BE`). Conforms to ``audiovisualContent``. A file importing
    /// both MetalUI and UniformTypeIdentifiers spells `ContentType.movie`
    /// where `.movie` is ambiguous.
    public static let movie = ContentType("public.movie", conformingTo: [.audiovisualContent],
                                          localizedDescription: "Movie")
    /// `public.video`: video with no sound track assumed — UTType's `.video`
    /// (ruling `SV-BE`). Conforms to ``movie``, as UTType's does; it is not
    /// ``mpeg4Movie`` or ``quickTimeMovie``. A file importing both MetalUI and
    /// UniformTypeIdentifiers spells `ContentType.video` where `.video` is ambiguous.
    public static let video = ContentType("public.video", conformingTo: [.movie], localizedDescription: "Video")
    /// `public.mpeg-4`, named `mp4` then `mpg4` as UTType's tags are (ruling
    /// `SV-BE`). Conforms to ``movie``. A file importing both MetalUI and
    /// UniformTypeIdentifiers spells `ContentType.mpeg4Movie` where `.mpeg4Movie` is ambiguous.
    public static let mpeg4Movie = ContentType("public.mpeg-4", conformingTo: [.movie],
                                               filenameExtensions: ["mp4", "mpg4"],
                                               localizedDescription: "MPEG-4 movie")
    /// `com.apple.quicktime-movie`, named `mov` then `qt` as UTType's tags are
    /// (ruling `SV-BE`). Conforms to ``movie``. A file importing both MetalUI
    /// and UniformTypeIdentifiers spells `ContentType.quickTimeMovie` where
    /// `.quickTimeMovie` is ambiguous.
    public static let quickTimeMovie = ContentType("com.apple.quicktime-movie", conformingTo: [.movie],
                                                   filenameExtensions: ["mov", "qt"],
                                                   localizedDescription: "QuickTime movie")

    /// `public.directory`: a file-system directory, a folder or a package —
    /// UTType's `.directory` (ruling `SV-AM`). Conforms to ``item`` only, not
    /// to ``data``. An open dialog allowing it, or a type conforming to it,
    /// chooses directories.
    public static let directory = ContentType("public.directory", conformingTo: [.item],
                                              localizedDescription: "Directory")
    /// `public.folder`: a directory a person sees as a folder (not a
    /// package) — UTType's `.folder` (ruling `SV-AM`). Conforms to
    /// ``directory``. `.fileImporter(isPresented:allowedContentTypes: [.folder])`
    /// chooses a folder and completes with its URL; listed beside a file type
    /// it allows both on AppKit (on Linux and Windows a mixed list chooses
    /// files only, divergence 209).
    public static let folder = ContentType("public.folder", conformingTo: [.directory],
                                           localizedDescription: "Folder")

    /// Whether every one of `types` is a directory type (conforms to
    /// ``directory``) and there is at least one — an open dialog over them
    /// chooses directories only, so its chosen paths are directory URLs
    /// (ruling `SV-AM`). Mirrors `PlatformFileDialog.canChooseFiles`.
    static func choosesDirectoriesOnly(_ types: [ContentType]) -> Bool {
        !types.isEmpty && types.allSatisfy { $0.conforms(to: .directory) }
    }

    /// The seam's spelling of this type (ruling `DN-B` item 4), its
    /// conformance in a stable order.
    var pasteboardType: PasteboardType {
        PasteboardType(identifier: identifier, conformsTo: conformance.sorted())
    }

    /// The file-dialog seam's spelling of this type (ruling `SV-E`): its
    /// conformance in a stable (sorted) order and its extensions as declared.
    var platformFileType: PlatformFileType {
        PlatformFileType(identifier: identifier, conformsTo: conformance.sorted(),
                         filenameExtensions: filenameExtensions,
                         localizedDescription: localizedDescription)
    }
}

/// A value that can be dragged and dropped — MetalUI's own `Transferable`
/// (rulings `DN-B`, `DN-S`).
///
/// The call sites read as CoreTransferable's (`String.importedContentTypes()`,
/// `url.exportedContentTypes()`, `x.exported(as:)`,
/// `T(importing:contentType:)`), but every member is **synchronous,
/// non-throwing and optional-returning**: a drop is delivered inside one input
/// event. There is no `visibility:` parameter and no static
/// `exportedContentTypes()`, and SwiftUI's conformer spelling
/// (`static var transferRepresentation`) is **not offered** — a conformer
/// writes the four members (`DN-S` item 4). **Migration**: a file importing
/// both MetalUI and CoreTransferable spells `MetalUI.Transferable`; a ported
/// custom type rewrites its conformance; `String`, `URL` and `Data` need
/// nothing.
public protocol Transferable {
    /// The types this value exports as, most preferred first. An instance
    /// member: a web URL and a file URL export differently (probe `T4`).
    func exportedContentTypes() -> [ContentType]
    /// The types this type imports from, most preferred first.
    static func importedContentTypes() -> [ContentType]
    /// This value's bytes as `contentType`, or `nil` unless one of
    /// ``exportedContentTypes()`` conforms to it (`T5b`, `T6c`).
    func exported(as contentType: ContentType) -> Data?
    /// A value from `data`, which the drop path read for `contentType` — always
    /// one of ``importedContentTypes()``, never the type the item was offered
    /// as (ruling `DN-S` item 2). `nil` when the bytes do not decode.
    init?(importing data: Data, contentType: ContentType)
}

extension String: Transferable {
    /// `[utf8PlainText]` (probe `T1`).
    public func exportedContentTypes() -> [ContentType] { [.utf8PlainText] }
    /// `[utf8PlainText]` (probe `T1`); not `url` (`T7b`).
    public static func importedContentTypes() -> [ContentType] { [.utf8PlainText] }
    /// UTF-8, as `utf8PlainText` or any type it conforms to (`T5`, `T5b`).
    public func exported(as contentType: ContentType) -> Data? {
        guard exportedContentTypes().contains(where: { $0.conforms(to: contentType) }) else { return nil }
        return Data(utf8)
    }
    /// UTF-8 told `utf8PlainText` (`T7`); nothing else (`T7b`).
    public init?(importing data: Data, contentType: ContentType) {
        guard contentType == .utf8PlainText else { return nil }
        self.init(decoding: data, as: UTF8.self)
    }
}

extension URL: Transferable {
    /// A file URL `[url, fileURL]`, any other `[url]` (probe `T4`).
    public func exportedContentTypes() -> [ContentType] { isFileURL ? [.url, .fileURL] : [.url] }
    /// `[url, fileURL]` (probe `T2`); not plain text (`T7c`).
    public static func importedContentTypes() -> [ContentType] { [.url, .fileURL] }
    /// The absolute string in UTF-8 (`T6`, `T6b`); never plain text (`T6c`).
    public func exported(as contentType: ContentType) -> Data? {
        guard exportedContentTypes().contains(where: { $0.conforms(to: contentType) }) else { return nil }
        return Data(absoluteString.utf8)
    }
    /// An absolute string told `url` or `fileURL` (`T7d`).
    public init?(importing data: Data, contentType: ContentType) {
        guard contentType == .url || contentType == .fileURL else { return nil }
        self.init(string: String(decoding: data, as: UTF8.self))
    }
}

extension Data: Transferable {
    /// `[data]` (probe `T3`).
    public func exportedContentTypes() -> [ContentType] { [.data] }
    /// `[data]` (probe `T3`).
    public static func importedContentTypes() -> [ContentType] { [.data] }
    /// The bytes themselves, as `data` or `item`.
    public func exported(as contentType: ContentType) -> Data? {
        ContentType.data.conforms(to: contentType) ? self : nil
    }
    /// The bytes, told `data` only (`T7e`: CoreTransferable's `Data` refuses
    /// being told its bytes are `public.png`). A `Data` destination still
    /// takes any drop: the drop path matches by conformance and hands it
    /// `data` (`P16b`, `DN-S` item 2).
    public init?(importing data: Data, contentType: ContentType) {
        guard contentType == .data else { return nil }
        self = data
    }
}

extension Transferable {
    /// This value exported as every one of its types, for a drag session
    /// (ruling `DN-H`): one representation per exported type that exports.
    func dragRepresentations() -> [DragRepresentation] {
        exportedContentTypes().compactMap { type in
            exported(as: type).map { DragRepresentation(type: type.pasteboardType, bytes: [UInt8]($0)) }
        }
    }
}
