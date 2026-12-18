import Foundation
import MetalUITesting
import MetalUIPlatform
import MetalUITerminal
import Testing
@testable import MetalUI
@testable import MetalUITerminalUI

// Terminal phase 5.6 (`TRM-BH`): the view's accessibility node, headless on the portable text system. The value is the
// viewport's rows and is re-read after surface-only frames, so output keeps its 0-build, 0-request cost. Each test
// names the mutation it was shown red against.

extension TermRig {
    /// The terminal's text area node, read fresh from the window's last published tree.
    func textArea() throws -> TestElement {
        let nodes = try window.elements(role: .textArea)
        return try #require(nodes.first, "no text area node")
    }
    func areaValue() throws -> String { try textArea().value ?? "" }
}

/// **1** (`REQUIRED`, cost) With a client present, output frames stay surface-only: 0 builds, 0 element requests, no tree
/// build; the node's value changes through the refresh alone. Mutation: the wake calls `setNeedsRedraw` or the refresh
/// is replaced by a rebuild (builds 1).
@MainActor @Test func outputFramesStayZeroBuildWithAccessibility() async throws {
    let rig = try TermRig()
    await rig.settle()
    _ = try rig.textArea()   // the node exists before any output
    let a11y = rig.window.window.accessibility
    let builds = a11y.buildCount
    for i in 0..<5 {
        rig.feed("line \(i)\r\n")
        await rig.frame()
        let work = rig.window.lastFrameWork
        #expect(work.builds == 0 && work.elementRequests == 0 && work.surfaceOnlyFrames == 1,
                "frame \(i): \(work.builds) \(work.elementRequests) \(work.surfaceOnlyFrames)")
    }
    #expect(a11y.buildCount == builds, "no accessibility tree was built by output")
    #expect(try rig.areaValue().hasPrefix("line 0\nline 1\nline 2\nline 3\nline 4"), "the client still saw the output")
}

/// **2** The value is the viewport's rows, each with trailing blanks trimmed, joined by newlines; the node is a text area
/// labelled Terminal. Mutation: rows joined without trimming (a row's blanks appear), or the first row dropped.
@MainActor @Test func accessibilityValueIsTheVisibleRows() async throws {
    let rig = try TermRig()
    await rig.settle()
    rig.feed("hello   \r\n  world  \r\n\r\nlast")
    await rig.frame()
    let node = try rig.textArea()
    #expect(node.label == "Terminal")
    let lines = try rig.areaValue().split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    #expect(Array(lines.prefix(4)) == ["hello", "  world", "", "last"], "\(lines.prefix(4))")
    #expect(lines.count == rig.emulator.publishSnapshot().size.rows, "one line per viewport row: \(lines.count)")
    let rest = lines.dropFirst(4)
    #expect(rest.allSatisfy { $0.isEmpty })
}

/// **3** A fresh read after output and an idle run shows the new text. Mutation: the refresh is not called after a
/// surface-only frame (the value stays at the first build's).
@MainActor @Test func accessibilityValueFollowsOutput() async throws {
    let rig = try TermRig()
    await rig.settle()
    rig.feed("one")
    await rig.frame()
    #expect(try rig.areaValue().hasPrefix("one"))
    rig.feed("\r\ntwo")
    try await rig.window.runUntilIdle()
    #expect(try rig.areaValue().hasPrefix("one\ntwo"))
    rig.feed("\u{1b}[2J\u{1b}[Hcleared")
    await rig.frame()
    #expect(try rig.areaValue().hasPrefix("cleared\n"))
    let cleared = try rig.areaValue()
    #expect(!cleared.contains("two"))
}

/// **4** The alternate screen exposes the rows it shows, and the primary screen's return. Mutation: the value keeps the
/// rows of the screen the node was built on.
@MainActor @Test func alternateScreenExposesItsRows() async throws {
    let rig = try TermRig()
    await rig.settle()
    rig.feed("primary text")
    await rig.frame()
    rig.feed("\u{1b}[?1049h\u{1b}[HALT SCREEN")
    await rig.frame()
    var value = try rig.areaValue()
    #expect(value.hasPrefix("ALT SCREEN") && !value.contains("primary"), "\(value.prefix(30))")
    rig.feed("\u{1b}[?1049l")
    await rig.frame()
    value = try rig.areaValue()
    #expect(value.hasPrefix("primary text") && !value.contains("ALT"), "\(value.prefix(30))")
}

/// **5** With no client nothing is read and no node is published, however much output arrives. Mutation: the declaration
/// is not gated on the collecting flag (reads become nonzero).
@MainActor @Test func noClientReadsNothing() async throws {
    let rig = try TermRig(accessibility: false)
    await rig.settle()
    for i in 0..<5 { rig.feed("x\(i)\r\n"); await rig.frame() }
    #expect(rig.model.accessibilityReads == 0)
    let live = try TermRig()
    await live.settle()
    live.feed("x"); await live.frame()
    #expect(live.model.accessibilityReads > 0)
}

/// **6** A host's `.accessibilityLabel` (the terminal's title) replaces the default label. Mutation: the view's own label
/// wins over the host's.
@MainActor @Test func aHostLabelReplacesTheDefault() async throws {
    let emulator = TerminalEmulator(cols: 80, rows: 24)
    let source = TerminalSnapshotSource(emulator: emulator, queue: .main)
    let window = try TestWindow(size: Size(width: Pixels(400), height: Pixels(300)), textSystem: { portableSystem() }) {
        VStack(spacing: 0) {
            TerminalView(snapshotSource: source, theme: .xterm, accessibilityLabel: "vim notes.txt",
                         onInput: { _ in }, onResize: { _ in }, onLink: { _ in nil })
        }
    }
    window.runsSurfaceDraws = true
    window.tick()
    let area = try #require(try window.elements(role: .textArea).first)
    #expect(area.label == "vim notes.txt", "\(String(describing: area.label))")
}

/// **7** (cost) The steady frame of a view with a client present costs what it costs with none (literals as on master).
/// Mutation: the declaration adds an element request (a wrapper element).
@MainActor @Test func aSteadyFrameCostsTheSameWithOrWithoutAClient() async throws {
    var costs: [FrameWork] = []
    for accessibility in [false, true] {
        let rig = try TermRig(accessibility: accessibility)
        await rig.settle()
        rig.window.window.setNeedsRedraw(); rig.window.tick()
        costs.append(rig.window.lastFrameWork)
    }
    for cost in costs {
        #expect(cost.elementRequests == 2 && cost.builds == 1, "requests \(cost.elementRequests) builds \(cost.builds) hits \(cost.retainedHits) misses \(cost.retainedMisses) ineligible \(cost.retainedIneligible)")
    }
    #expect(costs[0].retainedHits == costs[1].retainedHits && costs[0].retainedMisses == costs[1].retainedMisses
            && costs[0].retainedIneligible == costs[1].retainedIneligible)
}

/// **8** A frame in which the terminal's subtree replays its prepaint (an unrelated sibling changed, the terminal neither
/// focused nor hovered) registers the live value again from the ledger, beside the re-appended node. The window's entry is
/// forgotten first (as a refresh forgets one whose node the published tree lacked), so only the replay can restore it: the
/// next surface-only frame then refreshes the node. Mutation: drop the ledger capture (`ledger.liveValues` is never filled
/// or replayed) - the entry stays forgotten and the value stays at what the replayed frame read.
@MainActor @Test func aRetainedPrepaintReplayKeepsTheLiveValue() async throws {
    let emulator = TerminalEmulator(cols: 80, rows: 24)
    let source = TerminalSnapshotSource(emulator: emulator, queue: .main)
    let window = try TestWindow(size: Size(width: Pixels(400), height: Pixels(340)),
                                options: .init(accessibilityClientActive: true), textSystem: { portableSystem() }) {
        VStack(spacing: 0) {
            SiblingCounter()
            TerminalView(snapshotSource: source, theme: .xterm, onInput: { _ in }, onResize: { _ in }, onLink: { _ in nil })
        }
    }
    window.runsSurfaceDraws = true
    func pump() async { for _ in 0..<20 { await Task.yield() } }
    await pump()
    for _ in 0..<3 { window.tick(); window.advance(by: 0.05); await pump() }
    window.window.focus(nil)   // a focused or hovered terminal never replays prepaint (`RK-E`)
    window.tick()
    func clickSibling() throws {
        let button = try #require(try window.elements(role: .button).first)
        window.resetFrameWork()
        try window.click(button)
        window.tick()
    }
    try clickSibling()   // the first frame after a focus change builds and records the ledger
    try clickSibling()
    window.window.accessibility.forgetLiveValuesForTesting()
    try clickSibling()
    let replays = window.lastFrameWork.retainedPrepaintHits
    #expect(replays > 0, "the terminal's prepaint replayed on a sibling-only frame: \(replays)")
    Array("after replay".utf8).withUnsafeBytes { source.feed($0) }
    await pump()
    window.advance(by: 0.05)
    await pump()
    let area = try #require(try window.elements(role: .textArea).first)
    #expect((area.value ?? "").hasPrefix("after replay"), "\(String(describing: area.value?.prefix(30)))")
}

private struct SiblingCounter: Component {
    @State private var count = 0
    var content: some ProposalElementGroup {
        VStack(spacing: 0) { Button("n\(count)") { count += 1 } }
    }
}

/// **9** (`TRM-BQ`) A full frame that replays the terminal's retained prepaint hands the client the rows as they are now, not
/// the rows the ledger was made with. Found by `METALUI_VERIFY_RETAINED=1` (`accessibility records (1 vs 1)`: the replayed
/// record held "" where a fresh prepaint read the viewport's blank rows). Mutation: drop the re-read in
/// `Frame.replayPrepaintLedger` (the value stays the first build's until the next surface-only frame; red in plain mode).
@MainActor @Test func aReplayedFrameHandsTheClientTheCurrentRows() async throws {
    let rig = try TermRig()
    await rig.settle()
    rig.feed("hello\r\nworld")
    await rig.frame()
    #expect(try rig.areaValue().hasPrefix("hello\nworld"), "the surface-only refresh saw the output")
    var replayed = 0
    for _ in 0..<3 {
        rig.window.window.setNeedsRedraw()
        rig.window.tick()
        await rig.frame()
        replayed += rig.window.lastFrameWork.retainedPrepaintHits
    }
    #expect(replayed > 0, "the frames replayed the retained terminal")
    let value = try rig.areaValue()
    #expect(value.hasPrefix("hello\nworld"), "after full frames: \(value.prefix(20).debugDescription)")
}

/// **10** (`TRM-BQ`, cost) The re-read costs one rows string per replayed full frame while a client is present and nothing
/// otherwise: a client's full frames and blink frames request exactly the elements a client-less window's do, a client-less
/// window reads no rows over full frames, and an idle frame requests nothing. Mutation: revert the re-read (a client's reads
/// are 0, not 1 to 3), read the value with no client (the client-less reads become nonzero), or request elements to refresh
/// it (the equality of requests breaks).
@MainActor @Test func theReplayRereadCostsNothingWithoutAClientAndNoRequestsWithOne() async throws {
    func steps(_ rig: TermRig) async -> (full: [Int], blink: [Int], idle: [Int], reads: Int) {
        await rig.settle()
        rig.feed("hello")
        await rig.frame()
        let start = rig.model.accessibilityReads
        var full: [Int] = [], blink: [Int] = [], idle: [Int] = []
        for _ in 0..<3 {
            rig.window.window.setNeedsRedraw(); rig.window.tick(); await rig.frame()
            full.append(rig.window.lastFrameWork.elementRequests)
        }
        let reads = rig.model.accessibilityReads - start
        for _ in 0..<3 { await rig.frame(0.6); blink.append(rig.window.lastFrameWork.elementRequests) }
        for _ in 0..<3 { await rig.frame(0.0); idle.append(rig.window.lastFrameWork.elementRequests) }
        return (full, blink, idle, reads)
    }
    let with = await steps(try TermRig()), without = await steps(try TermRig(accessibility: false))
    #expect(with.full == without.full, "full frames: \(with.full) vs \(without.full)")
    #expect(with.blink == without.blink, "blink frames: \(with.blink) vs \(without.blink)")
    #expect(with.idle == without.idle && with.idle.allSatisfy { $0 == 0 }, "idle frames: \(with.idle) vs \(without.idle)")
    #expect(without.reads == 0, "no client, no reads: \(without.reads)")
    // Verify mode runs every replay fresh as well, so each full frame reads twice there.
    let verifying = ProcessInfo.processInfo.environment["METALUI_VERIFY_RETAINED"] != nil
    #expect(with.reads >= 1 && with.reads <= (verifying ? 6 : 3), "one read per replayed full frame at most: \(with.reads)")
}

/// **10** (`UT-N`) A focused terminal publishes its text area node as the tree's focus on a window that hosts text input (iOS): the focus
/// belongs to the `.focusable()` layer one level above the leaf that declares the node, and XCUITest's `typeText` and VoiceOver read the
/// focused element from the tree. A window with no text host keeps the desktop's tree (`focused` nil), and an unfocused terminal has none.
/// Mutation: drop the `adoptFocusedChildNode` call in `Window` (the first expectation reads nil), or run it on every window (the desktop
/// expectation reads the node).
@MainActor @Test func aFocusedTerminalIsTheTreesFocusOnATextHostOnly() async throws {
    for hosted in [true, false] {
        let rig = try TermRig(hostsTextInput: hosted)
        await rig.settle()
        rig.window.window.focus(nil)
        await rig.settle()
        let node = try rig.textArea()
        #expect(try rig.window.accessibilityTree.focused == nil, "hosted \(hosted): nothing is focused")
        rig.press(at: rig.point(3, 3))
        rig.release(at: rig.point(3, 3))
        await rig.settle()
        let focused = try rig.window.accessibilityTree.focused
        #expect(focused == (hosted ? node.id : nil), "hosted \(hosted): the focused terminal's tree focus is \(String(describing: focused))")
    }
}

/// **11** (`UT-N`) The adoption needs exactly one node directly under the focused element. Two or more (a dictionary's order would pick one
/// and the focus would flip between builds) adopt none; one adopts it on every call; a node under another element is not a child. The
/// build is made by hand (a node-less focus with several child nodes is not a shape the public views make).
/// Mutation: restore "the first match wins" in `adoptFocusedChildNode` (the two- and three-child arms read a node).
@MainActor @Test func aFocusedElementWithSeveralChildNodesAdoptsNone() async throws {
    let window = try TestWindow(size: Size(width: Pixels(100), height: Pixels(50)),
                                options: .init(accessibilityClientActive: true, hostsTextInput: true), textSystem: { portableSystem() }) {
        Text("host")
    }
    for _ in 0..<2 { window.tick(); window.advance(by: 0.05) }
    let focus = GlobalElementID(component: .positional(7), parent: GlobalElementID(component: .positional(0), parent: nil))
    let elsewhere = GlobalElementID(component: .positional(9), parent: nil)
    func node(_ parent: GlobalElementID, _ n: Int) -> AccessibilityNodeID {
        AccessibilityNodeID(GlobalElementID(component: .positional(n), parent: parent))
    }
    func adopted(children: Int, strangers: Int = 0) -> AccessibilityNodeID? {
        var nodes: [AccessibilityNodeID: AccessibilityNode] = [:]
        for n in 0..<children { nodes[node(focus, n)] = AccessibilityNode(role: .staticText) }
        for n in 0..<strangers { nodes[node(elsewhere, n)] = AccessibilityNode(role: .staticText) }
        var build = AccessibilityBuild(tree: AccessibilityTree(roots: [], nodes: nodes, geometry: [:], focused: nil))
        window.window.adoptFocusedChildNode(into: &build)
        return build.tree.focused
    }
    window.window.focus(focus)
    #expect(adopted(children: 0) == nil, "no child node adopts none")
    #expect(adopted(children: 1) == node(focus, 0), "exactly one child node is the focus")
    #expect(adopted(children: 1, strangers: 3) == node(focus, 0), "nodes under other elements do not count")
    #expect(adopted(children: 0, strangers: 2) == nil, "only strangers adopt none")
    for count in [2, 3, 8] {
        for _ in 0..<10 { #expect(adopted(children: count) == nil, "\(count) child nodes adopt none") }
    }
}
