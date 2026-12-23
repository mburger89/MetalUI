import Foundation
import Metal
import MetalUIPlatform
import Testing
@testable import MetalUI
@testable import MetalUIAppKit

// Record 521 (`AS-Y`): the platform seam. **Nothing here calls `AppKitWindow.revealFile(_:)` on a file that exists**:
// it would bring Finder to the front. The part that can be tested is what is refused before `NSWorkspace`.

/// **AS-Y 5.** AppKit hands `NSWorkspace` only a file URL that names something: a file, or a directory. A missing
/// path and a non-file URL whose path exists are refused. Mutations: the existence check dropped (the missing path
/// reads non-nil), the `isFileURL` check dropped (`https://…/` reads non-nil).
@MainActor
@Test func appKitRevealsOnlyAFileURLThatExists() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("metalui-reveal-\(UUID().uuidString)")
    try Data("x".utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    #expect(AppKitWindow.revealTarget(for: file) == file)
    let directory = FileManager.default.temporaryDirectory
    #expect(AppKitWindow.revealTarget(for: directory) == directory)
    #expect(AppKitWindow.revealTarget(for: file.appendingPathExtension("missing")) == nil)
    let web = try #require(URL(string: "https://example.com/"))
    #expect(AppKitWindow.revealTarget(for: web) == nil, "its path \"/\" exists, but it is no file URL")
}

/// **AS-Y 6.** A conformer that writes no `revealFile` answers `false`, for an existing file too, and so does its
/// window. `FakePlatformWindow` is that conformer. **Mutation:** the default answering `true`.
@MainActor
@Test func aPlatformWindowWithoutAFileViewerAnswersFalse() throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let (window, platform) = try makeFakeWindow(device: device, size: 100) { Text("x") }
    let existing = FileManager.default.temporaryDirectory
    #expect((platform as any PlatformWindow).revealFile(existing) == false)
    #expect(window.revealFile(existing) == false)
}
