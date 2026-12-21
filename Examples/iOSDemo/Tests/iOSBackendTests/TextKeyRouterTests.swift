#if os(iOS)
import Testing
import MetalUI
import UIKit
@testable import MetalUIUIKit

private let shift: UInt = UIKitKeyMapping.shiftFlag
private let command: UInt = UIKitKeyMapping.commandFlag
private let control: UInt = UIKitKeyMapping.controlFlag
private let option: UInt = UIKitKeyMapping.optionFlag

/// HID usages of the keys the table is about.
private enum Key {
    static let a = 4, e = 8, one = 30, `return` = 40, escape = 41, backspace = 42, tab = 43, space = 44
    static let f1 = 58, pageUp = 75, forwardDelete = 76, pageDown = 78, right = 79, left = 80, down = 81, up = 82
    static let keypadEnter = 88, keypadFive = 93, leftShift = 225, leftCommand = 227
}

@MainActor private final class Recorder {
    var events: [String] = []
    var claim = true
    static func hex(_ text: String) -> String { text.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: ",") }
    func input(_ event: InputEvent) -> Bool {
        switch event {
        case .keyDown(let key): events.append("down(\(Self.hex(key.characters)),repeat=\(key.isRepeat))"); return claim
        case .keyUp(let key): events.append("up(\(Self.hex(key.characters)))"); return claim
        case .modifiersChanged(let mods): events.append("mods(\(mods.rawValue))"); return true
        case .textInput(let text): events.append("text(\(text))"); return true
        default: return false
        }
    }
}

/// A router over a real host view, with a clock the test drives.
@MainActor private final class Rig {
    let recorder = Recorder()
    let router: UIKitTextKeyRouter
    var scheduled: [(delay: Double, fire: @MainActor () -> Void, state: Cancel)] = []
    final class Cancel { var cancelled = false }

    init() throws {
        let window = try UIKitTestSupport.window(points: CGSize(width: 300, height: 300), scale: 2)
        window.hostView.onInput = { [recorder] in recorder.input($0) }
        router = UIKitTextKeyRouter(host: window.hostView)
        withExtendedLifetime(window) {}
        keep.append(window)
        router.schedule = { [weak self] delay, fire in
            let state = Cancel()
            self?.scheduled.append((delay, fire, state))
            return { state.cancelled = true }
        }
        router.now = { 1 }
    }

    nonisolated(unsafe) private static var windows: [UIKitWindow] = []
    private var keep: [UIKitWindow] {
        get { Self.windows }
        set { Self.windows = newValue }
    }

    @discardableResult
    func down(_ hid: Int, _ characters: String = "", flags: UInt = 0, composing: Bool = false) -> Bool {
        router.beganKey(hidUsage: hid, characters: characters, charactersIgnoringModifiers: characters, modifierFlags: flags, timestamp: 0,
                        isComposing: composing)
    }

    @discardableResult
    func up(_ hid: Int, _ characters: String = "", flags: UInt = 0) -> Bool {
        router.endedKey(hidUsage: hid, characters: characters, charactersIgnoringModifiers: characters, modifierFlags: flags, timestamp: 0)
    }

    /// Fires the newest pending timer, as the clock would.
    func fireLast() {
        guard let last = scheduled.last, !last.state.cancelled else { return }
        last.fire()
    }
}

@MainActor
@Suite struct TextKeyRouterTests {
    private func route(_ hid: Int, _ characters: String = "", flags: UInt = 0, composing: Bool = false) -> UIKitKeyRoute {
        UIKitKeyDecision.route(hidUsage: hid, characters: characters, modifierFlags: flags, isComposing: composing)
    }

    @Test func theDecisionTable() {
        // Text goes to UIKit, which returns it as `insertText`.
        #expect(route(Key.a, "a") == .uikit)
        #expect(route(Key.a, "A", flags: shift) == .uikit)
        #expect(route(Key.space, " ") == .uikit)
        #expect(route(Key.one, "1") == .uikit)
        #expect(route(Key.keypadFive, "5") == .uikit)
        // Option-letters type text.
        #expect(route(Key.a, "å", flags: option) == .uikit)
        // A dead key has no characters yet.
        #expect(route(Key.e, "", flags: option) == .uikit)
        // Every other key and every chord is the host's first.
        for hid in [Key.return, Key.escape, Key.backspace, Key.tab, Key.right, Key.left, Key.down, Key.up, Key.pageUp, Key.pageDown,
                    Key.forwardDelete, Key.f1, Key.keypadEnter] {
            #expect(route(hid) == .host, "hid \(hid)")
        }
        #expect(route(Key.a, "a", flags: command) == .host)
        #expect(route(Key.a, "a", flags: control) == .host)
        #expect(route(Key.a, "c", flags: command | shift) == .host)
        #expect(route(Key.left, flags: option) == .host)
        // Modifiers are the host's, which tracks them.
        #expect(route(Key.leftShift) == .modifier)
        #expect(route(Key.leftCommand) == .modifier)
        // While text is marked UIKit gets every key but the modifiers.
        for hid in [Key.a, Key.return, Key.backspace, Key.left, Key.tab, Key.escape] {
            #expect(route(hid, hid == Key.a ? "a" : "", composing: true) == .uikit, "hid \(hid)")
        }
        #expect(route(Key.a, "a", flags: command, composing: true) == .uikit)
        #expect(route(Key.leftShift, composing: true) == .modifier)
    }

    @Test func aClaimedKeyEndsAtTheHostAndAnUnclaimedOneAlsoAtUIKit() throws {
        let rig = try Rig()
        #expect(rig.down(Key.left) == false)   // taken: UIKit does not get it
        #expect(rig.up(Key.left) == false)
        rig.recorder.claim = false
        #expect(rig.down(Key.tab, "\t") == true)   // nobody claimed it: UIKit gets the press
        #expect(rig.up(Key.tab, "\t") == true)     // and its end
        #expect(rig.down(Key.a, "a") == true)      // text: UIKit's, the host sees nothing
        #expect(rig.up(Key.a, "a") == true)
        #expect(rig.recorder.events == ["down(f702,repeat=false)", "up(f702)", "down(9,repeat=false)", "up(9)"])
    }

    @Test func aKeyUpWithNoKeyDownGoesToTheHost() throws {
        let rig = try Rig()
        #expect(rig.up(Key.right) == false)   // the host claims a key-up (its event answered true)
        rig.recorder.claim = false
        #expect(rig.up(Key.right) == true)
        #expect(rig.recorder.events.count == 2)
        #expect(!rig.router.isRepeating)
    }

    @Test func markedTextSendsEveryKeyToUIKit() throws {
        let rig = try Rig()
        #expect(rig.down(Key.left, composing: true))
        #expect(rig.down(Key.return, composing: true))
        #expect(rig.down(Key.a, "a", flags: command, composing: true))
        #expect(rig.recorder.events.isEmpty)
        #expect(rig.scheduled.isEmpty)
        // A modifier reaches the host (it tracks them) and UIKit.
        #expect(rig.down(Key.leftShift, composing: true))
        #expect(rig.recorder.events.count == 1)
        #expect(rig.up(Key.leftShift) == true)
        // Out of composing a modifier is the host's alone.
        #expect(rig.down(Key.leftShift) == false)
        #expect(rig.up(Key.leftShift) == false)
    }

    @Test func aClaimedArrowRepeatsAfterFourTenthsThenEveryFiftyMilliseconds() throws {
        let rig = try Rig()
        rig.down(Key.right)
        #expect(rig.router.isRepeating)
        #expect(rig.scheduled.map(\.delay) == [0.4])
        rig.fireLast()
        rig.fireLast()
        #expect(rig.scheduled.map(\.delay) == [0.4, 0.05, 0.05])
        // The first is the press; each later one is a repeat of it.
        #expect(rig.recorder.events == ["down(f703,repeat=false)", "down(f703,repeat=true)", "down(f703,repeat=true)"])
        rig.up(Key.right)
        #expect(!rig.router.isRepeating)
        #expect(rig.scheduled.last?.state.cancelled == true)
        let before = rig.recorder.events.count
        for item in rig.scheduled { item.fire() }   // a stale timer does nothing
        #expect(rig.recorder.events.count == before)
    }

    @Test func onlyTheEditingKeysRepeatAndAnotherKeyStopsIt() throws {
        let rig = try Rig()
        for hid in [Key.backspace, Key.forwardDelete, Key.pageUp, Key.pageDown, Key.up, Key.down, Key.left] {
            rig.down(hid)
            #expect(rig.router.isRepeating, "hid \(hid)")
            rig.up(hid)
        }
        for hid in [Key.return, Key.tab, Key.escape, Key.f1] {
            rig.down(hid)
            #expect(!rig.router.isRepeating, "hid \(hid)")
            rig.up(hid)
        }
        rig.down(Key.left)
        #expect(rig.router.isRepeating)
        rig.down(Key.a, "a")   // another key changes
        #expect(!rig.router.isRepeating)
        #expect(rig.scheduled.last?.state.cancelled == true)
        // An unclaimed key does not repeat: UIKit does it.
        rig.recorder.claim = false
        rig.up(Key.left); rig.up(Key.a, "a")
        rig.down(Key.right)
        #expect(!rig.router.isRepeating)
    }

    @Test func aRepeatStopsWhenTheWindowStopsClaimingIt() throws {
        let rig = try Rig()
        rig.down(Key.backspace)
        rig.recorder.claim = false
        rig.fireLast()
        #expect(!rig.router.isRepeating)
    }
}
#endif
