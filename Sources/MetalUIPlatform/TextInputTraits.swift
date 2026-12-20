import MetalUICore

// The keyboard's traits as the core and a platform both see them (iOS stage 2, `UT-G`, record 520). These types compile on
// every platform and do nothing where no keyboard is shown. Task 8 writes the doc comments of the public ones.

/// The keyboard a text field asks for. The case names are `UIKeyboardType`'s, since the core does not import UIKit.
public enum KeyboardType: Hashable, Sendable {
    /// The platform's default keyboard.
    case `default`
    /// A keyboard that types ASCII.
    case asciiCapable
    /// Numbers and punctuation.
    case numbersAndPunctuation
    /// A keyboard for web addresses.
    case URL
    /// A number pad.
    case numberPad
    /// A phone pad.
    case phonePad
    /// A name and phone number pad.
    case namePhonePad
    /// A keyboard for email addresses.
    case emailAddress
    /// A number pad with a decimal separator.
    case decimalPad
    /// A keyboard for posts on social networks.
    case twitter
    /// A keyboard for web searches.
    case webSearch
    /// An ASCII number pad.
    case asciiCapableNumberPad
}

/// What the keyboard's Return key says and does.
public struct SubmitLabel: Hashable, Sendable {
    package enum Kind: Hashable, Sendable { case done, go, send, join, route, search, `return`, next, `continue` }
    package let kind: Kind
    package init(kind: Kind) { self.kind = kind }

    /// A Done key.
    public static let done = SubmitLabel(kind: .done)
    /// A Go key.
    public static let go = SubmitLabel(kind: .go)
    /// A Send key.
    public static let send = SubmitLabel(kind: .send)
    /// A Join key.
    public static let join = SubmitLabel(kind: .join)
    /// A Route key.
    public static let route = SubmitLabel(kind: .route)
    /// A Search key.
    public static let search = SubmitLabel(kind: .search)
    /// A Return key.
    public static let `return` = SubmitLabel(kind: .return)
    /// A Next key.
    public static let next = SubmitLabel(kind: .next)
    /// A Continue key.
    public static let `continue` = SubmitLabel(kind: .continue)
}

/// When the keyboard capitalizes what is typed.
public struct TextInputAutocapitalization: Hashable, Sendable {
    package enum Kind: Hashable, Sendable { case never, words, sentences, characters }
    package let kind: Kind
    package init(kind: Kind) { self.kind = kind }

    /// Never.
    public static var never: TextInputAutocapitalization { TextInputAutocapitalization(kind: .never) }
    /// The first letter of every word.
    public static var words: TextInputAutocapitalization { TextInputAutocapitalization(kind: .words) }
    /// The first letter of every sentence.
    public static var sentences: TextInputAutocapitalization { TextInputAutocapitalization(kind: .sentences) }
    /// Every letter.
    public static var characters: TextInputAutocapitalization { TextInputAutocapitalization(kind: .characters) }
}

/// The traits a focused text asks its keyboard for. `nil` is the platform's own default; the flags below are on only where a kind of text
/// turns the platform's feature off. The defaults the core writes are those of SwiftUI's own fields (probe `IOS-P10`).
package struct TextInputTraits: Hashable, Sendable {
    package var keyboardType: KeyboardType = .default
    package var submitLabel: SubmitLabel?                        // nil: the field's own default
    package var autocapitalization: TextInputAutocapitalization? // nil: the platform's default
    /// `true`: autocorrection off. `false`: autocorrection on, which is not the platform's default (`nil`): SwiftUI's
    /// `autocorrectionDisabled(false)` sets the trait to yes.
    package var autocorrectionDisabled: Bool?
    package var isSecure = false
    package var isPlain = false                                  // code: no correction, no smart punctuation
    /// Spell checking, smart quotes, smart dashes, smart insert and delete, and inline prediction are off: a `SecureField`'s.
    package var spellCheckingDisabled = false
    package var smartQuotesDisabled = false
    package var smartDashesDisabled = false
    package var smartInsertDeleteDisabled = false
    package var inlinePredictionDisabled = false
    package var tint: Hsla?
    package init() {}
}
