#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers
import MetalUIPlatform

// File dialogs on UIKit (ruling `UK-I`): a `UIDocumentPickerViewController`. Opening picks **in place**
// (`asCopy: false`), so the answer's paths are security-scoped URLs' paths and
// `startAccessingSecurityScopedResource()` has been called on each and is **left open** for the app
// (`docs/ios.md`); a save exports a temporary file named `defaultFilename` and answers the saved copy.

/// Answers a picker (the delegate is held by its `UIKitPresentation`).
@MainActor
final class UIKitDocumentPickerDelegate: NSObject, UIDocumentPickerDelegate {
    private let finish: @MainActor (FileDialogResultEvent.Outcome) -> Void

    init(finish: @escaping @MainActor (FileDialogResultEvent.Outcome) -> Void) { self.finish = finish }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        // Left open on purpose: the app reads the files after the dialog (`UK-I`).
        for url in urls { _ = url.startAccessingSecurityScopedResource() }
        finish(urls.isEmpty ? .cancelled : .chosen(urls.map(\.path)))
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(.cancelled) }
}

extension UIKitWindow {
    /// The content types an open picker for `dialog` offers: `.folder` for a directory request (plus
    /// any file types asked for), `.item` for none or `public.data`/`public.item`, else each type as
    /// the system knows it, else declared from its first extension.
    nonisolated static func documentPickerContentTypes(for dialog: PlatformFileDialog) -> [UTType] {
        var types: [UTType] = []
        if dialog.canChooseDirectories { types.append(.folder) }
        if dialog.canChooseFiles {
            let files = dialog.allowedTypes.filter { !$0.isDirectory }
            if files.contains(where: { $0.identifier == "public.data" || $0.identifier == "public.item" }) {
                types.append(.item)
            } else {
                for type in files {
                    if let known = UTType(type.identifier)
                        ?? type.filenameExtensions.first.flatMap({ UTType(filenameExtension: $0, conformingTo: .data) }) {
                        types.append(known)
                    }
                }
            }
        }
        return types.isEmpty ? [.item] : types
    }

    /// A temporary file named `dialog`'s default filename, the source a save picker exports from.
    private func exportSource(for dialog: PlatformFileDialog) -> (file: URL, directory: URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var name = "Untitled"
        if case .save(let defaultFilename) = dialog.kind, let defaultFilename, !defaultFilename.isEmpty {
            name = defaultFilename
        }
        let file = directory.appendingPathComponent(name)
        FileManager.default.createFile(atPath: file.path, contents: Data())
        return (file, directory)
    }

    /// The picker for `dialog`, configured and not shown: types from ``documentPickerContentTypes(for:)``,
    /// `allowsMultipleSelection` and `directoryURL` as asked, the title (or message) from the seam; UIKit's
    /// picker has no confirming-button title, so `prompt` is not shown.
    /// A save picker exports a temporary file; ``presentFileDialog(_:)`` removes it with the answer.
    func makeDocumentPicker(for dialog: PlatformFileDialog) -> UIDocumentPickerViewController {
        makeDocumentPickerAndSource(for: dialog).picker
    }

    private func makeDocumentPickerAndSource(for dialog: PlatformFileDialog)
        -> (picker: UIDocumentPickerViewController, temporaryDirectory: URL?) {
        let picker: UIDocumentPickerViewController
        var temporary: URL?
        switch dialog.kind {
        case .open(let allowsMultipleSelection):
            picker = UIDocumentPickerViewController(forOpeningContentTypes: Self.documentPickerContentTypes(for: dialog),
                                                    asCopy: false)
            picker.allowsMultipleSelection = allowsMultipleSelection
        case .save:
            let source = exportSource(for: dialog)
            temporary = source.directory
            picker = UIDocumentPickerViewController(forExporting: [source.file], asCopy: true)
        }
        if let directory = dialog.directory { picker.directoryURL = URL(fileURLWithPath: directory, isDirectory: true) }
        picker.title = dialog.title ?? dialog.message
        return (picker, temporary)
    }

    /// Shows `dialog` over the window's controller and answers `true`; the outcome (chosen paths of
    /// security-scoped URLs, or a cancel) is queued as `.fileDialogResult`. `false` while another
    /// presentation is shown or the view is in no window.
    func presentFileDialog(_ dialog: PlatformFileDialog) -> Bool {
        guard let presenter = presentingController(), presenter.presentedViewController == nil,
              services.presentations.isEmpty else { return false }
        let made = makeDocumentPickerAndSource(for: dialog)
        let token = dialog.token
        let delegate = UIKitDocumentPickerDelegate { [weak self] outcome in
            self?.answerPresentation(token: token) {
                .fileDialogResult(FileDialogResultEvent(token: token, outcome: outcome))
            }
        }
        made.picker.delegate = delegate
        services.presentations[token] = UIKitPresentation(controller: made.picker, retained: delegate,
                                                          temporaryDirectory: made.temporaryDirectory)
        presenter.present(made.picker, animated: true)
        return true
    }
}
#endif
