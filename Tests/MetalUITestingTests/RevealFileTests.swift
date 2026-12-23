import Foundation
import MetalUI
import MetalUITesting
import Testing

// Record 521 (`AS-Y`): `\.revealFile` and `Window.revealFile(_:)` ask the window's platform to show a file. The
// headless window records each URL and answers whether it is a file that exists; **nothing is opened**. Plain imports:
// what an app's test target can write.

/// A temp file removed by the caller.
private func temporaryFile() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("metalui-reveal-\(UUID().uuidString) with space.txt")
    try Data("x".utf8).write(to: url)
    return url
}

private struct RevealRow: Component {
    let file: URL
    let log: HarnessLog
    @Environment(\.revealFile) var revealFile
    var content: some ElementGroup {
        Button("Show in Finder") { log.add("\(revealFile(file))") }
    }
}

/// **AS-Y 1.** A button's action reveals an existing file through the environment: recorded once, answered `true`.
/// Mutations: the getter hands the action no opener, or `URLOpener.reveal` answers `false` without asking (both
/// redden), the `revealFile` requirement dropped from `PlatformWindow` (the default answers, nothing recorded).
@Test @MainActor func aButtonRevealsAnExistingFileThroughTheEnvironment() throws {
    let file = try temporaryFile()
    defer { try? FileManager.default.removeItem(at: file) }
    let log = HarnessLog()
    let w = try harnessWindow { VStack { RevealRow(file: file, log: log) } }
    #expect(w.platformWindow.revealedFiles == [])
    try w.click(w.element(label: "Show in Finder"))
    #expect(w.platformWindow.revealedFiles == [file])
    #expect(log.entries == ["true"])
    #expect(w.platformWindow.openedURLs == [], "a reveal is not a link open")
}

/// **AS-Y 2.** A missing file, a non-file URL (even one whose path exists) and a removed file answer `false`; every
/// call is recorded, in order, as `openedURLs` records every open. Mutations: the headless existence check dropped
/// (the missing file answers `true`), its `isFileURL` check dropped (`https://…/` answers `true`), the recording
/// dropped.
@Test @MainActor func theWindowRefusesAMissingFileAndANonFileURLAndRecordsEveryCall() throws {
    let file = try temporaryFile()
    let w = try harnessWindow { VStack { Text("library") } }
    let missing = file.appendingPathExtension("missing")
    let web = try #require(URL(string: "https://example.com/"))
    #expect(w.window.revealFile(file) == true)
    #expect(w.window.revealFile(missing) == false)
    #expect(w.window.revealFile(web) == false)
    try FileManager.default.removeItem(at: file)
    #expect(w.window.revealFile(file) == false)
    #expect(w.platformWindow.revealedFiles == [file, missing, web, file])
}

/// **AS-Y 3.** An action read off a window has no opener and answers `false`.
@Test @MainActor func anActionReadOffAWindowAnswersFalse() throws {
    let file = try temporaryFile()
    defer { try? FileManager.default.removeItem(at: file) }
    #expect(EnvironmentValues().revealFile(file) == false)
}

@MainActor private final class Evaluations { var count = 0 }

private struct ReadingRow: Component, Equatable {
    let evaluations: Evaluations
    @Environment(\.revealFile) var revealFile
    var content: some ElementGroup {
        evaluations.count += 1
        return Text("row")
    }
    nonisolated static func == (lhs: ReadingRow, rhs: ReadingRow) -> Bool { true }
}

/// **AS-Y 4.** The action is `Equatable` by its window, so reading it does not stop an `.equatable()` row being
/// skipped. **Mutation:** the `Equatable` conformance removed (the reading is uncomparable: a second evaluation).
@Test @MainActor func anEquatableRowThatReadsTheActionIsStillSkipped() throws {
    let evaluations = Evaluations()
    let w = try harnessWindow { VStack { ReadingRow(evaluations: evaluations).equatable() } }
    let first = evaluations.count
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    #expect(evaluations.count == first, "\(evaluations.count) evaluations, \(first) before the redraws")
}
