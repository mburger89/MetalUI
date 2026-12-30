import Testing
import Foundation
import Metal
import MetalUICore
import MetalUIPlatform
@testable import MetalUI

// Record 550 (`AS-Z`): `.onOpenRequest` and `App.onOpenRequest` receive a whole batch with the application that
// asked, `Platform.openSender` read during the platform's `onOpenURLs` call. Routing is `AS-G`'s.

private func px(_ v: Float) -> Pixels { Pixels(v) }

private let mail = OpenSender(bundleIdentifier: "com.apple.mail", name: "Mail",
                              bundleURL: URL(fileURLWithPath: "/System/Applications/Mail.app"),
                              isCurrentApplication: false)

@MainActor private func names(_ request: OpenRequest) -> String {
    request.urls.map(\.lastPathComponent).joined(separator: "+") + " from \(request.sender?.name ?? "nil")"
}

/// Each request handler runs once per batch, before the URL handlers run once per URL, in reverse post-order, with
/// the platform's sender; the next batch, with none, reads nil. Mutations: the request delivered per URL; URL
/// handlers first; forward order; the sender not read.
@MainActor
@Test func anOpenRequestRunsOncePerBatchBeforeOnOpenURLAndCarriesTheSender() throws {
    let (app, platform) = try shellApp()
    let log = ShellLog()
    _ = try app.openWindow(title: "W", size: Size(width: px(64), height: px(64)), startsDisplayLink: false) {
        Column {
            Column {
                Box().frame(width: px(4), height: px(4))
                    .onOpenRequest { log.entries.append("inner \(names($0))") }
                    .onOpenURL { log.entries.append("url \($0.lastPathComponent)") }
            }
            .onOpenRequest { log.entries.append("outer \(names($0))") }
        }
    }
    platform.simulateOpenURLs(["file:///tmp/a", "file:///tmp/b"], sender: mail)
    #expect(log.entries == ["outer a+b from Mail", "inner a+b from Mail", "url a", "url b"], "\(log.entries)")
    log.entries.removeAll()
    platform.simulateOpenURLs(["file:///tmp/c"])
    #expect(log.entries == ["outer c from nil", "inner c from nil", "url c"], "\(log.entries)")
}

/// Either kind of handler makes a window the target; the key one first; none anywhere falls to `App.onOpenRequest`
/// (once) and `App.onOpenURL` (per URL). `App.open(_ urls:)` sends no sender, and an empty request runs nothing.
/// Mutations: only request handlers count; the app's hook not called; the empty guard removed.
@MainActor
@Test func anOpenRequestIsRoutedAsAnOpenURLIs() throws {
    let (app, platform) = try shellApp()
    let log = ShellLog()
    app.onOpenRequest = { log.entries.append("app request \(names($0))") }
    app.onOpenURL = { log.entries.append("app url \($0.lastPathComponent)") }
    let one = try #require(URL(string: "file:///tmp/1"))
    let two = try #require(URL(string: "file:///tmp/2"))
    app.open(OpenRequest(urls: [one, two], sender: mail))
    #expect(log.entries == ["app request 1+2 from Mail", "app url 1", "app url 2"], "\(log.entries)")
    log.entries.removeAll()
    app.open(OpenRequest(urls: [], sender: mail))
    #expect(log.entries.isEmpty, "\(log.entries)")
    app.open([one])
    #expect(log.entries == ["app request 1 from nil", "app url 1"], "\(log.entries)")
    log.entries.removeAll()

    _ = try app.openWindow(title: "URL", size: Size(width: px(64), height: px(64)), startsDisplayLink: false) {
        Column { Box().frame(width: px(4), height: px(4)).onOpenURL { _ in log.entries.append("A url") } }
    }
    let fakeA = try #require(platform.openedWindows.last)
    app.open(OpenRequest(urls: [one], sender: mail))
    #expect(log.entries == ["A url"], "a window with only a URL handler takes the open: \(log.entries)")
    log.entries.removeAll()

    _ = try app.openWindow(title: "Request", size: Size(width: px(64), height: px(64)), startsDisplayLink: false) {
        Column { Box().frame(width: px(4), height: px(4)).onOpenRequest { _ in log.entries.append("B request") } }
    }
    let fakeB = try #require(platform.openedWindows.last)
    fakeA.simulateControlActiveStateChange(to: .inactive)
    fakeB.simulateControlActiveStateChange(to: .key)
    app.open(OpenRequest(urls: [one], sender: mail))
    #expect(log.entries == ["B request"], "the key window: \(log.entries)")
}

/// The handler runs under its own occurrence's dispatch, so a `@State` write lands there. Mutation: no dispatch.
private struct RequestCounter: Component {
    let log: ShellLog
    @State var n = 0
    var content: some ElementGroup {
        log.entries.append("built \(n)")
        return Box().frame(width: px(10), height: px(10))
    }
}

@MainActor
@Test func anOnOpenRequestWritesItsOwnOccurrencesState() throws {
    let (app, platform) = try shellApp()
    let log = ShellLog()
    let window = try app.openWindow(title: "W", size: Size(width: px(64), height: px(64)),
                                    startsDisplayLink: false) {
        let counter = RequestCounter(log: log)
        return Column {
            counter.onOpenRequest { _ in counter.n += 1 }
            counter.onOpenRequest { _ in counter.n += 1 }
        }
    }
    platform.simulateOpenURLs(["file:///tmp/a"], sender: mail)
    log.entries.removeAll()
    window.setNeedsRedraw()
    window.drawFrameIfNeeded()
    #expect(Array(log.entries.suffix(2)) == ["built 1", "built 1"], "\(log.entries)")
}
