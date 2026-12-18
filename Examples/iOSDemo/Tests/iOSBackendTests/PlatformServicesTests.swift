#if os(iOS)
import Testing
import MetalUI
import MetalUIPlatform
import UIKit
import UniformTypeIdentifiers
@testable import MetalUIUIKit

@Suite @MainActor struct ClipboardTests {
    private func window() throws -> UIKitWindow {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        w.services.pasteboard = UIPasteboard.withUniqueName()
        return w
    }

    @Test func textAndItemsRoundTrip() throws {
        let w = try window()
        w.writeClipboard("hello")
        #expect(w.readClipboard() == "hello")
        let json = PasteboardType(identifier: "public.json", conformsTo: [])
        let note = PasteboardType(identifier: "com.example.note", conformsTo: [])
        let wrote = w.writeClipboard(items: [
            ClipboardItem(payloads: [ClipboardPayload(type: json, bytes: .now(Array("{}".utf8)))]),
            ClipboardItem(payloads: [ClipboardPayload(type: note, bytes: .later({ [1, 2, 3] }))])
        ])
        #expect(wrote)
        #expect(w.clipboardItems() == [["public.json"], ["com.example.note"]])
        #expect(w.readClipboard(item: 1, identifier: "com.example.note") == [1, 2, 3])
        #expect(w.readClipboard(item: 0, identifier: "com.example.note") == nil)
        #expect(w.readClipboard(identifier: "public.json") == Array("{}".utf8))
        #expect(!w.writeClipboard(items: []))
        #expect(w.readClipboard(identifier: "public.json") != nil)
    }

    @Test func theChangeHandlerFiresOnAWrite() throws {
        let w = try window()
        var fired = 0
        w.setClipboardChangeHandler { fired += 1 }
        w.writeClipboard("a")
        #expect(fired == 1)
        w.pollClipboardChange()
        #expect(fired == 1)
        w.services.pasteboard.string = "foreign"
        w.pollClipboardChange()
        #expect(fired == 2)
        w.setClipboardChangeHandler(nil)
        w.writeClipboard("b")
        #expect(fired == 2)
    }
}

@Suite @MainActor struct FileDialogTests {
    private let folder = PlatformFileType(identifier: "public.folder", conformsTo: ["public.directory", "public.item"],
                                          filenameExtensions: [])

    @Test func aFolderRequestAsksForFolders() throws {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        let dialog = PlatformFileDialog(token: 1, kind: .open(allowsMultipleSelection: true), allowedTypes: [folder],
                                        directory: "/tmp")
        #expect(UIKitWindow.documentPickerContentTypes(for: dialog) == [.folder])
        let picker = w.makeDocumentPicker(for: dialog)
        #expect(picker.allowsMultipleSelection)
        #expect(picker.directoryURL?.path == "/tmp")
        let files = PlatformFileDialog(token: 2, kind: .open(allowsMultipleSelection: false))
        #expect(UIKitWindow.documentPickerContentTypes(for: files) == [.item])
        #expect(!w.makeDocumentPicker(for: files).allowsMultipleSelection)
        let json = PlatformFileType(identifier: "public.json", conformsTo: ["public.data"], filenameExtensions: ["json"])
        let typed = PlatformFileDialog(token: 3, kind: .open(allowsMultipleSelection: false), allowedTypes: [json])
        #expect(UIKitWindow.documentPickerContentTypes(for: typed) == [.json])
    }
}

@Suite @MainActor struct AlertTests {
    @Test func buttonsKeepOrderAndRoles() throws {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        let alert = PlatformAlert(token: 1, title: "Quit?", message: "Unsaved", buttons: [
            PlatformAlertButton(title: "Save", isDefault: true),
            PlatformAlertButton(title: "Discard", isDestructive: true),
            PlatformAlertButton(title: "Cancel", isCancel: true)
        ])
        let controller = w.makeAlertController(for: alert)
        #expect(controller.preferredStyle == .alert)
        #expect(controller.title == "Quit?" && controller.message == "Unsaved")
        #expect(controller.actions.map(\.title) == ["Save", "Discard", "Cancel"])
        #expect(controller.actions.map(\.style) == [.default, .destructive, .cancel])
        #expect(controller.preferredAction === controller.actions[0])
    }

    @Test func aConfirmationDialogIsAnActionSheetAnchoredAtTheWindowCentre() throws {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        var request = PlatformAlert(token: 1, title: "T", message: nil, buttons: [PlatformAlertButton(title: "Go")])
        #expect(w.makeAlertController(for: request).preferredStyle == .alert)
        request.style = .confirmationDialog
        let sheet = w.makeAlertController(for: request)
        #expect(sheet.preferredStyle == .actionSheet)
        #expect(sheet.popoverPresentationController?.sourceView === w.hostView)
        #expect(sheet.popoverPresentationController?.sourceRect == CGRect(x: 195, y: 422, width: 0, height: 0))
    }

    @Test func pressingAnActionReportsItsIndexAndToken() {
        let event = UIKitWindow.alertResultEvent(token: 7, buttonIndex: 2)
        guard case .alertResult(let result) = event else { Issue.record("not an alertResult"); return }
        #expect(result == AlertResultEvent(token: 7, button: 2))
    }

    @Test func aDismissedAlertAnswersNothingAndFreesTheSlot() async throws {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        var answers: [InputEvent] = []
        w.onInput = { answers.append($0); return true }
        let alert = PlatformAlert(token: 7, title: "T", message: nil, buttons: [
            PlatformAlertButton(title: "A"), PlatformAlertButton(title: "B", isCancel: true)])
        #expect(w.presentAlert(alert))
        #expect(!w.presentAlert(PlatformAlert(token: 8, title: "U", message: nil, buttons: [])))
        w.dismissPresentation(token: 7)
        #expect(w.services.presentations.isEmpty)
        #expect(answers.isEmpty)
        try await Task.sleep(for: .milliseconds(100))
        #expect(answers.isEmpty)
    }
}
#endif
