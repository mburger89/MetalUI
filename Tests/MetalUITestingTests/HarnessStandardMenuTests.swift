import MetalUI
import MetalUITesting
import Testing

// `TestApp.performMenuBarItem` on a standard item (ruling `HT-AF` item 1, record 476): Close and Quit run what AppKit runs for
// them, Minimize and Zoom send the window action, and any other standard command throws naming its action. A standard item still
// never reaches `PlatformMenuBar.perform` (`HT-T` item 3): the harness simulates the platform's command instead. PLAIN imports.

/// An app with `count` windows, each asking `onClose` before it closes.
@MainActor private func appWithWindows(_ count: Int, onClose: @escaping @MainActor () -> CloseRequestReply = { .now })
    throws -> (TestApp, [TestWindow]) {
    let app = try TestApp(textSystem: harnessTextSystem)
    var windows: [TestWindow] = []
    for index in 0..<count {
        let window = try app.openWindow(size: sz(300, 200)) { Text("window \(index)") }
        window.window.onCloseRequest = onClose
        windows.append(window)
    }
    return (app, windows)
}

/// The application menu's Quit: its title carries the process's name, so it is found by its standard action.
@MainActor private func quitPath(_ app: TestApp) throws -> [String] {
    let menu = try #require(app.menuBar.first { $0.items.contains { $0.standardAction == .quit } })
    return [menu.title, try #require(menu.items.first { $0.standardAction == .quit }).title]
}

/// File ▸ Close is a close request: `onCloseRequest` is asked, a `.cancel` keeps the window, a `.now` closes it. Mutation:
/// `requestClose()` replaced by `close()` in the Close case (nobody is asked) reddens the first expectation.
@Test @MainActor func fileCloseAsksTheWindowsCloseRequest() throws {
    var asked = 0
    var reply = CloseRequestReply.cancel
    let (app, windows) = try appWithWindows(1) { asked += 1; return reply }
    try app.performMenuBarItem("File", "Close")
    #expect(asked == 1 && !windows[0].platformWindow.isClosed, "a cancelled close keeps the window")
    reply = .now
    try app.performMenuBarItem("File", "Close")
    #expect(asked == 2 && windows[0].platformWindow.isClosed)
}

/// Close acts on the key window, else the last one open; with every window closed the item is disabled, as AppKit's is.
/// Mutation: choosing `open.last` always reddens the key-window arm; choosing the first window reddens both.
@Test @MainActor func fileCloseActsOnTheKeyWindow() throws {
    let (app, windows) = try appWithWindows(2)
    try app.performMenuBarItem("File", "Close")
    #expect(!windows[0].platformWindow.isClosed && windows[1].platformWindow.isClosed, "no key window: the last one open")
    let (keyed, pair) = try appWithWindows(2)
    pair[0].window.makeKeyAndOrderFront()
    try keyed.performMenuBarItem("File", "Close")
    #expect(pair[0].platformWindow.isClosed && !pair[1].platformWindow.isClosed, "the key window, not the last one")
    try keyed.performMenuBarItem("File", "Close")
    #expect(pair[1].platformWindow.isClosed)
    #expect(throws: TestHarnessError.disabledMenuItem(["File", "Close"])) { try keyed.performMenuBarItem("File", "Close") }
}

/// Quit is the app's terminate request: `onTerminateRequest` is asked (a `.cancel` keeps every window), a `.later` is pending
/// until the app replies, and the platform's reply is the answer (`terminateReplies`). Mutation: Quit closing every window
/// directly, without asking, reddens the cancel arm.
@Test @MainActor func quitAsksTheAppsTerminateRequestAndAPendingOneIsAnswered() throws {
    let (app, windows) = try appWithWindows(2)
    var reply = CloseRequestReply.cancel
    var asked = 0
    app.app.onTerminateRequest = { asked += 1; return reply }
    try app.performMenuBarItem(quitPath(app)[0], quitPath(app)[1])
    #expect(asked == 1 && windows.allSatisfy { !$0.platformWindow.isClosed }, "a cancelled quit keeps every window")
    reply = .later
    try app.performMenuBarItem(quitPath(app)[0], quitPath(app)[1])
    #expect(asked == 2 && windows.allSatisfy { !$0.platformWindow.isClosed } && app.platform.terminateReplies.isEmpty)
    app.app.replyToTerminateRequest(true)
    #expect(app.platform.terminateReplies == [true] && windows.allSatisfy { $0.platformWindow.isClosed })
}

/// With no `onTerminateRequest`, Quit walks the windows asking each `onCloseRequest` in turn (`AS-C` item 2): the first refusal
/// cancels it, and approving all of them closes all of them. Mutation: Quit asking only the key window reddens the walk.
@Test @MainActor func quitWalksTheWindowsAsAQuitDoes() throws {
    var refuse = true
    let (app, windows) = try appWithWindows(2) { refuse ? .cancel : .now }
    try app.performMenuBarItem(quitPath(app)[0], quitPath(app)[1])
    #expect(windows.allSatisfy { !$0.platformWindow.isClosed })
    refuse = false
    try app.performMenuBarItem(quitPath(app)[0], quitPath(app)[1])
    #expect(windows.allSatisfy { $0.platformWindow.isClosed })
}

/// Minimize and Zoom send the platform's window action for the key window. Mutation: both sending `.minimize` reddens zoom.
@Test @MainActor func minimizeAndZoomSendTheWindowAction() throws {
    let (app, windows) = try appWithWindows(1)
    try app.performMenuBarItem("Window", "Minimize")
    try app.performMenuBarItem("Window", "Zoom")
    #expect(windows[0].windowActions == [.minimize, .toggleZoom])
}

/// A standard command the harness cannot simulate throws an error that names its action, and nothing ran; the bar still lists it.
/// Mutation: the default arm throwing `.noMenuItem` instead reddens the equality.
@Test @MainActor func aStandardItemTheHarnessCannotSimulateNamesItsAction() throws {
    let (app, windows) = try appWithWindows(1)
    let error = #expect(throws: TestHarnessError.unsupportedStandardMenuItem(["Edit", "Copy"], action: "copy")) {
        try app.performMenuBarItem("Edit", "Copy")
    }
    #expect(error?.description.contains("\"copy\"") == true)
    #expect(windows[0].windowActions.isEmpty && !windows[0].platformWindow.isClosed)
}
