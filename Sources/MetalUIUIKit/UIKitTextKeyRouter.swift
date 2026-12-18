#if canImport(UIKit)
import UIKit
import MetalUIPlatform

/// Which hardware keys UIKit gets while the text view is first responder (`UT-F`, spec §3.6).
///
/// A key that types text goes to UIKit, which returns it as `insertText`: that brings dead keys, input methods and key repeat. Every
/// other key and every chord goes to `UIKitHostView.handleKeyDown` as in stage 1, and to UIKit only if nothing claims it. While text
/// is marked UIKit gets every key first. UIKit does not repeat a key the app has claimed, so arrows, Backspace, the page keys and
/// forward Delete repeat on a timer here.
enum UIKitKeyRoute: Equatable {
    /// A modifier key: always the host's, which tracks the held modifiers.
    case modifier
    /// UIKit's alone.
    case uikit
    /// The host's first; UIKit's only when the host leaves it unclaimed.
    case host
}

/// The decisions of the router as pure functions over plain values (a `UIPress` cannot be made in a test).
enum UIKitKeyDecision {
    /// Where a key press goes.
    static func route(hidUsage: Int, characters: String, modifierFlags: UInt, isComposing: Bool) -> UIKitKeyRoute {
        if UIKitKeyMapping.modifier(forHIDUsage: hidUsage) != nil { return .modifier }
        if isComposing { return .uikit }
        if modifierFlags & (UIKitKeyMapping.commandFlag | UIKitKeyMapping.controlFlag) != 0 { return .host }
        if UIKitKeyMapping.specialCharacters(hidUsage: hidUsage, shift: false) != nil { return .host }
        if UIKitKeyMapping.isPrintable(characters) { return .uikit }
        // A dead key or the key of an input method has no characters yet and is a letter, digit or punctuation key.
        if characters.isEmpty, (4...56).contains(hidUsage) { return .uikit }
        return .host
    }

    /// Whether a claimed key repeats: the arrows, Backspace, forward Delete and the page keys.
    static func repeats(hidUsage: Int) -> Bool {
        switch hidUsage {
        case 79, 80, 81, 82, 42, 76, 75, 78: true
        default: false
        }
    }

    /// The delay before the first repeat and between the next ones.
    static let firstRepeatDelay: TimeInterval = 0.4
    static let repeatInterval: TimeInterval = 0.05
}

@MainActor
final class UIKitTextKeyRouter {
    private unowned let host: UIKitHostView

    /// Starts a one-shot timer and returns what cancels it; a test replaces it with a clock it drives.
    var schedule: (TimeInterval, @escaping @MainActor () -> Void) -> () -> Void = { delay, fire in
        let timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated { fire() } }
        return { timer.invalidate() }
    }
    /// The time of a repeated key; a test replaces it.
    var now: () -> Double = { ProcessInfo.processInfo.systemUptime }

    private enum Entry { case uikit, host(taken: Bool), both }
    private var entries: [Int: Entry] = [:]

    private struct Repeating {
        var hid: Int
        var characters: String
        var charactersIgnoringModifiers: String
        var modifierFlags: UInt
        var cancel: () -> Void
    }
    private var repeating: Repeating?

    init(host: UIKitHostView) {
        self.host = host
    }

    /// Returns the presses UIKit must get (`super`); the rest were taken.
    func began(_ presses: Set<UIPress>, client: any TextInputClient) -> Set<UIPress> {
        let composing = client.markedRange != nil
        var forUIKit = Set<UIPress>()
        for press in presses {
            guard let key = press.key else { forUIKit.insert(press); continue }
            if beganKey(hidUsage: key.keyCode.rawValue, characters: key.characters, charactersIgnoringModifiers: key.charactersIgnoringModifiers,
                        modifierFlags: UInt(bitPattern: key.modifierFlags.rawValue), timestamp: press.timestamp, isComposing: composing) {
                forUIKit.insert(press)
            }
        }
        return forUIKit
    }

    func ended(_ presses: Set<UIPress>) -> Set<UIPress> {
        var forUIKit = Set<UIPress>()
        for press in presses {
            guard let key = press.key else { forUIKit.insert(press); continue }
            if endedKey(hidUsage: key.keyCode.rawValue, characters: key.characters, charactersIgnoringModifiers: key.charactersIgnoringModifiers,
                        modifierFlags: UInt(bitPattern: key.modifierFlags.rawValue), timestamp: press.timestamp) {
                forUIKit.insert(press)
            }
        }
        return forUIKit
    }

    func cancelled(_ presses: Set<UIPress>) {
        for press in presses {
            guard let key = press.key else { continue }
            cancelledKey(hidUsage: key.keyCode.rawValue, characters: key.characters, charactersIgnoringModifiers: key.charactersIgnoringModifiers,
                         modifierFlags: UInt(bitPattern: key.modifierFlags.rawValue), timestamp: press.timestamp)
        }
    }

    // MARK: One key

    /// A key went down. Returns whether UIKit must get it.
    func beganKey(hidUsage: Int, characters: String, charactersIgnoringModifiers: String, modifierFlags: UInt, timestamp: Double,
                  isComposing: Bool) -> Bool {
        stopRepeat()   // any other key changes the repeat
        switch UIKitKeyDecision.route(hidUsage: hidUsage, characters: characters, modifierFlags: modifierFlags, isComposing: isComposing) {
        case .modifier:
            host.handleKeyDown(hidUsage: hidUsage, characters: characters, charactersIgnoringModifiers: charactersIgnoringModifiers,
                               modifierFlags: modifierFlags, timestamp: timestamp)
            if isComposing { entries[hidUsage] = .both; return true }   // an input method may read Shift
            entries[hidUsage] = .host(taken: true)
            return false
        case .uikit:
            entries[hidUsage] = .uikit
            return true
        case .host:
            let taken = host.handleKeyDown(hidUsage: hidUsage, characters: characters,
                                           charactersIgnoringModifiers: charactersIgnoringModifiers, modifierFlags: modifierFlags,
                                           timestamp: timestamp)
            entries[hidUsage] = .host(taken: taken)
            if taken, UIKitKeyDecision.repeats(hidUsage: hidUsage) {
                startRepeat(hidUsage, characters, charactersIgnoringModifiers, modifierFlags, after: UIKitKeyDecision.firstRepeatDelay)
            }
            return !taken
        }
    }

    /// A key came up. Returns whether UIKit must get it: a press that went to UIKit has its end sent there too.
    func endedKey(hidUsage: Int, characters: String, charactersIgnoringModifiers: String, modifierFlags: UInt, timestamp: Double) -> Bool {
        if repeating?.hid == hidUsage { stopRepeat() }
        let entry = entries.removeValue(forKey: hidUsage)
        switch entry {
        case .uikit:
            return true
        case .host(let taken):
            host.handleKeyUp(hidUsage: hidUsage, characters: characters, charactersIgnoringModifiers: charactersIgnoringModifiers,
                             modifierFlags: modifierFlags, timestamp: timestamp)
            return !taken
        case .both:
            host.handleKeyUp(hidUsage: hidUsage, characters: characters, charactersIgnoringModifiers: charactersIgnoringModifiers,
                             modifierFlags: modifierFlags, timestamp: timestamp)
            return true
        case nil:
            // No key-down was seen here (it came before the text view took over): the host's own bookkeeping decides.
            return !host.handleKeyUp(hidUsage: hidUsage, characters: characters, charactersIgnoringModifiers: charactersIgnoringModifiers,
                                     modifierFlags: modifierFlags, timestamp: timestamp)
        }
    }

    func cancelledKey(hidUsage: Int, characters: String, charactersIgnoringModifiers: String, modifierFlags: UInt, timestamp: Double) {
        if repeating?.hid == hidUsage { stopRepeat() }
        switch entries.removeValue(forKey: hidUsage) {
        case .uikit: break
        default:
            host.handleKeyUp(hidUsage: hidUsage, characters: characters, charactersIgnoringModifiers: charactersIgnoringModifiers,
                             modifierFlags: modifierFlags, timestamp: timestamp)
        }
    }

    // MARK: Repeat

    private func startRepeat(_ hid: Int, _ characters: String, _ ignoring: String, _ flags: UInt, after delay: TimeInterval) {
        let cancel = schedule(delay) { [weak self] in self?.repeatFired(hid) }
        repeating = Repeating(hid: hid, characters: characters, charactersIgnoringModifiers: ignoring, modifierFlags: flags, cancel: cancel)
    }

    private func repeatFired(_ hid: Int) {
        guard let current = repeating, current.hid == hid else { return }
        let taken = host.handleKeyDown(hidUsage: hid, characters: current.characters,
                                       charactersIgnoringModifiers: current.charactersIgnoringModifiers,
                                       modifierFlags: current.modifierFlags, timestamp: now())
        guard taken else { stopRepeat(); return }
        startRepeat(hid, current.characters, current.charactersIgnoringModifiers, current.modifierFlags, after: UIKitKeyDecision.repeatInterval)
    }

    private func stopRepeat() {
        repeating?.cancel()
        repeating = nil
    }

    /// Whether a key is repeating now; a test reads it.
    var isRepeating: Bool { repeating != nil }
}
#endif
