import Foundation
import MetalUI
import MetalUITesting
import Testing

// `LI-I` (record 548): the default `openURL` action refuses `file:` URLs, as SwiftUI's does (probe
// `swiftui-openurl-default-schemes.swift`). Read off `HeadlessPlatformWindow.openedURLs`: nothing is opened.

private let fileURL = "file:///metalui-never-opened/a.command"

/// A button per URL that calls the environment's `openURL`, as an app's own code would.
private struct OpenButtons: Component {
    let urls: [(label: String, url: String)]
    @Environment(\.openURL) var openURL
    var content: some ElementGroup {
        VStack(spacing: Pixels(2)) {
            ForEach(Array(urls.indices), id: \.self) { index in
                Button(urls[index].label) { if let url = URL(string: urls[index].url) { openURL(url) } }
            }
        }
    }
}

/// **LI-I**, a link in untrusted Markdown: a `file:` destination in any case opens nothing under the default action;
/// the other schemes open as before. Mutations: the default returns `.systemAction` for everything (the file arms);
/// the scheme compared case-sensitively (`FILE:`); everything refused (the controls).
@Test @MainActor func theDefaultActionRefusesAFileLink() throws {
    let w = try harnessWindow {
        VStack {
            MarkdownView("a [file](\(fileURL))\n\nan [upper](FILE:///metalui-never-opened/b)\n\nthe [web](https://x.org/a)\n\n"
                         + "one [custom](metalui-probe-nobody://x)")
        }
    }
    try w.click(w.element(label: "file"))
    try w.click(w.element(label: "upper"))
    #expect(w.platformWindow.openedURLs == [], "a file link: \(w.platformWindow.openedURLs)")
    try w.click(w.element(label: "web"))
    try w.click(w.element(label: "custom"))
    #expect(w.platformWindow.openedURLs == ["https://x.org/a", "metalui-probe-nobody://x"], "\(w.platformWindow.openedURLs)")
}

/// **LI-I**, `openURL(url)` called by app code: the default refuses a `file:` URL there too.
/// Mutation: the refusal made in the link's click path instead of the default action.
@Test @MainActor func theDefaultActionRefusesAFileURLOpenedInCode() throws {
    let w = try harnessWindow {
        VStack { OpenButtons(urls: [("file", fileURL), ("web", "https://x.org/a"), ("settings", "x-apple.systempreferences:x")]) }
    }
    try w.click(w.element(label: "file"))
    #expect(w.platformWindow.openedURLs == [])
    try w.click(w.element(label: "web"))
    try w.click(w.element(label: "settings"))
    #expect(w.platformWindow.openedURLs == ["https://x.org/a", "x-apple.systempreferences:x"], "\(w.platformWindow.openedURLs)")
}

/// **LI-I**, opting back in: an app's own action answering `.systemAction` opens a `file:` URL, and so does
/// `.systemAction(_:)` naming one. Mutation: the refusal moved after the action (in `callAsFunction`).
@Test @MainActor func anAppsOwnSystemActionStillOpensAFileURL() throws {
    let w = try harnessWindow {
        VStack(spacing: Pixels(4)) {
            OpenButtons(urls: [("file", fileURL)])
                .environment(\.openURL, OpenURLAction { _ in .systemAction })
            OpenButtons(urls: [("redirected", "https://x.org/a")])
                .environment(\.openURL, OpenURLAction { _ in .systemAction(URL(fileURLWithPath: "/metalui-never-opened/a.command")) })
        }
    }
    try w.click(w.element(label: "file"))
    try w.click(w.element(label: "redirected"))
    #expect(w.platformWindow.openedURLs == [fileURL, fileURL], "\(w.platformWindow.openedURLs)")
}
