import Foundation
import MetalUI
import MetalUIPlatform
import MetalUIScene
import MetalUITesting
import Testing

// `App.terminatesAfterLastWindowClosed` (ruling `AS-X`, record 502), over the headless platform: the last window's
// close ends the app unless the flag is false, and a windowless app keeps working. Plain imports, portable.
// Nothing here touches a frame path (the check runs in a window's close), so no steady-frame cost test (record 500's
// precedent); the idle arm pins that the closed window is released and asks for nothing.

@MainActor private func openSquare(_ app: App) throws -> Window {
    try app.openWindow(title: "AS-X", size: Size(width: Pixels(120), height: Pixels(80))) {
        Box().frame(width: Pixels(40), height: Pixels(40)).background(.accent)
    }
}

/// `AS-X`. The default is `true`, assigning forwards the opposite to the platform, and an app that never assigns
/// one ends on the last close as `AS-C` item 5 says. Mutation: default the flag to `false` -> red.
@Test @MainActor func theDefaultStillEndsTheAppOnTheLastClose() throws {
    let test = try TestApp(textSystem: harnessTextSystem)
    #expect(test.app.terminatesAfterLastWindowClosed)
    #expect(!test.platform.keepsRunningWithoutWindows)
    let window = try openSquare(test.app)
    let platformWindow = try #require(test.platform.openedWindows.last)
    platformWindow.close()
    #expect(test.platform.terminateCalls == 1)
    #expect(try #require(test.platform.openedWindows.last).isClosed)
    withExtendedLifetime(window) {}
}

/// `AS-X`. With `false` the last close does not call `platform.terminate()`, its platform window is closed, and the app
/// works: a window opened after (as `onReopen` would) draws, and its close ends nothing either.
/// Mutation: drop the `terminatesAfterLastWindowClosed` test in `windowDidClose` -> red.
@Test @MainActor func falseKeepsTheAppRunningAfterTheLastClose() throws {
    let test = try TestApp(textSystem: harnessTextSystem)
    test.app.terminatesAfterLastWindowClosed = false
    #expect(test.platform.keepsRunningWithoutWindows)
    let first = try openSquare(test.app)
    try #require(test.platform.openedWindows.last).close()
    #expect(test.platform.terminateCalls == 0)
    #expect(try #require(test.platform.openedWindows.last).isClosed)

    var reopened: Window?
    test.app.onReopen = { _ in reopened = try? openSquare(test.app) }
    test.platform.simulateReopen(hasVisibleWindows: false)
    let second = try #require(reopened)
    #expect(test.platform.openedWindows.count == 2)
    _ = second
    let platformWindow = try #require(test.platform.openedWindows.last)
    #expect(!platformWindow.isClosed)
    platformWindow.close()
    #expect(test.platform.terminateCalls == 0)
    withExtendedLifetime(first) {}
}

/// `AS-X`. Closing one of several is unchanged in both settings: no end, only the closed one is closed.
/// Mutation: end the app on every close when the flag is false -> red.
@Test @MainActor func closingOneOfSeveralIsUnchangedInBothSettings() throws {
    for flag in [true, false] {
        let test = try TestApp(textSystem: harnessTextSystem)
        test.app.terminatesAfterLastWindowClosed = flag
        let a = try openSquare(test.app)
        let b = try openSquare(test.app)
        try #require(test.platform.openedWindows.first).close()
        #expect(test.platform.terminateCalls == 0)
        #expect(!(try #require(test.platform.openedWindows.last).isClosed))
        withExtendedLifetime(a) {}
    }
}

/// `AS-X`. Termination asked for explicitly is unchanged with the flag false: `terminate()` of a windowless app
/// asks `onTerminateRequest` and ends through the platform; with windows open it closes each and ends once.
/// Mutation: make `terminate()` return early when the flag is false and no window is open -> red.
@Test @MainActor func terminateStillEndsAWindowlessAppAndAnOpenOne() throws {
    let test = try TestApp(textSystem: harnessTextSystem)
    test.app.terminatesAfterLastWindowClosed = false
    let window = try openSquare(test.app)
    try #require(test.platform.openedWindows.last).close()
    try #require(test.platform.terminateCalls == 0)
    var asked = 0
    test.app.onTerminateRequest = { asked += 1; return .now }
    test.app.terminate()
    #expect(asked == 1 && test.platform.terminateCalls == 1, "windowless")
    #expect(test.platform.simulateTerminateRequest() == .now, "the platform's own quit is answered")

    let other = try TestApp(textSystem: harnessTextSystem)
    other.app.terminatesAfterLastWindowClosed = false
    let open = try openSquare(other.app)
    other.app.terminate()
    #expect(other.platform.terminateCalls == 1, "with a window open: once, the walk's close adds none")
    withExtendedLifetime((window, open)) {}
}

/// `AS-X`. A `.cancel` from `onTerminateRequest` keeps a windowless app too, and a quit request while windowless
/// reaches the handler (it still works with no window). Mutation: skip the handler with no window -> red.
@Test @MainActor func onTerminateRequestWorksWithNoWindowOpen() throws {
    let test = try TestApp(textSystem: harnessTextSystem)
    test.app.terminatesAfterLastWindowClosed = false
    let window = try openSquare(test.app)
    try #require(test.platform.openedWindows.last).close()
    var answer = CloseRequestReply.cancel
    test.app.onTerminateRequest = { answer }
    test.app.terminate()
    #expect(test.platform.terminateCalls == 0)
    answer = .now
    test.app.terminate()
    #expect(test.platform.terminateCalls == 1)
    withExtendedLifetime(window) {}
}

/// `AS-X`, performance. A windowless app holds nothing: the closed `Window` is released on the next main-queue
/// turn and asks for no frame (the closed platform window presents no more). Mutation: keep the closed window in
/// the retired list or in `windows` -> red.
@Test @MainActor func aWindowlessAppReleasesTheClosedWindowAndDrawsNothing() async throws {
    let test = try TestApp(textSystem: harnessTextSystem)
    test.app.terminatesAfterLastWindowClosed = false
    weak var weakWindow: Window?
    var presented = 0
    do {
        let window = try openSquare(test.app)
        weakWindow = window
        let platformWindow = try #require(test.platform.openedWindows.last)
        platformWindow.close()
        presented = presentedFrames(platformWindow)
    }
    await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    #expect(weakWindow == nil, "the closed window is released")
    #expect(presentedFrames(try #require(test.platform.openedWindows.last)) == presented)
}

@MainActor private func presentedFrames(_ window: HeadlessPlatformWindow) -> Int {
    (window.renderer as? HeadlessWindowRenderer)?.framesPresented ?? -1
}
