import MetalUICore
import MetalUIPlatform
import MetalUIScene
import MetalUITextSystem

// iOS stage 2, `UT-A` (record 520): what a window keeps for text input when its platform hosts it. Everything here is `nil` or
// absent on a desktop window: `StateTable.textInput` is made by `Window.installTextInputHost()` only for a `TextInputHosting`
// platform that answers `hostsTextInput`.

/// What a hosted window keeps for text input; `nil` on `StateTable` everywhere else.
@MainActor final class TextInputRuntime {
    /// The platform window, which `Window` owns; clients hold the window weakly.
    let host: any TextInputHosting
    weak var window: Window?
    var client: (any TextInputClient)?
    /// The field the current `client` (or the last attempt to make one) is for, and its kind: a change of either makes a new client.
    var clientField: GlobalElementID?
    var clientKind: TextInputKind?
    /// What the host last saw: id, text hash and length, selection, marked range, caret rect, traits.
    var reported: TextInputSnapshot?
    /// True inside a call the host made: what changes then is not reported back.
    var isServingHost = false
    var overlap = KeyboardOverlap(height: Pixels(0), isMoving: false)
    /// Task 10's.
    var reveal: TextRevealRequest?
    /// Task 7's.
    var touch: TextTouchState?
    /// A test's substitute for the client factory (the real ones are Tasks 5, 6 and 12); `nil` in production.
    var testingClientFactory: (@MainActor (GlobalElementID, TextInputTarget) -> (any TextInputClient)?)?

    init(host: any TextInputHosting, window: Window) {
        self.host = host
        self.window = window
    }
}

/// What a hosted or joined field's prepaint leaves on its target. A desktop field never makes one.
struct HostedTextExtras {
    var metrics: TextInputMetrics?
    var joined: JoinedMember?
}

/// The hooks box of such a target; `TextInputTarget`'s initializers make it in place of the plain one when given `hosted:`.
final class HostedTextTargetHooks: TextTargetHooks {
    let extras: HostedTextExtras

    init(extras: HostedTextExtras, submit: (@MainActor () -> Void)?, sink: (@MainActor (Range<Int>, String) -> AnyHashable)?,
         code: CodeEditSession? = nil, vertical: Bool = false, external: ExternalTextInput? = nil, secure: Bool = false) {
        self.extras = extras
        super.init(submit: submit, sink: sink, code: code, vertical: vertical, external: external, secure: secure)
    }
}

/// Where a field's text is laid out, as its last prepaint recorded it: what a client needs to lay the *current* text out when UIKit
/// asks, before the next frame (spec §3.1).
struct TextInputMetrics {
    /// The text's own rect, window points, before render effects.
    var content: Bounds<Pixels>
    /// The field's.
    var bounds: Bounds<Pixels>
    var font: FontKey
    var system: any TextSystem
    /// nil: one line.
    var wrapWidth: Double?
    var traits: TextInputTraits
    /// The `scrollDismissesKeyboard` mode here, for a text that scrolls itself (`UT-I`).
    var dismissal: ScrollDismissesKeyboardMode.Kind = .automatic
}
