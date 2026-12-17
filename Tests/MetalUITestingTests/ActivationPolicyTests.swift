import MetalUI
import MetalUIPlatform
import MetalUITesting
import Testing

// Activation policy and reopen on `App` (ruling `AS-W`, record 500), over the headless platform: the app
// forwards a policy to its platform on every assignment and routes the platform's reopen to `onReopen`.
// Plain imports, portable. Nothing here touches a frame path, so no steady-frame cost test (record 500).

/// `AS-W`. The default is `.regular` and building an app sends the platform no policy: an app that never
/// assigns one behaves as it did. Mutation: forward `.regular` at init, or default to `.accessory` -> red.
@MainActor
@Test func theDefaultPolicyIsRegularAndNothingIsSentUntilAssigned() throws {
    let test = try TestApp(textSystem: harnessTextSystem)
    #expect(test.app.activationPolicy == .regular)
    #expect(test.platform.activationPolicies.isEmpty)
}

/// `AS-W`. Each assignment reaches the platform at once, in order, and reads back.
/// Mutation: drop the forward in the setter -> red.
@MainActor
@Test func aPolicyAssignmentReachesThePlatformAtOnce() throws {
    let test = try TestApp(textSystem: harnessTextSystem)
    test.app.activationPolicy = .accessory
    #expect(test.app.activationPolicy == .accessory)
    test.app.activationPolicy = .regular
    test.app.activationPolicy = .prohibited
    #expect(test.platform.activationPolicies == [.accessory, .regular, .prohibited])
    #expect(test.app.activationPolicy == .prohibited)
}

/// `AS-W`. The platform's reopen reaches `onReopen` with the flag as given, each time; with no hook set nothing
/// happens. Mutation: pass `true` always, or never install the platform's handler -> red.
@MainActor
@Test func aReopenCallsOnReopenWithTheFlag() throws {
    let test = try TestApp(textSystem: harnessTextSystem)
    test.platform.simulateReopen(hasVisibleWindows: true)   // no hook: harmless
    var seen: [Bool] = []
    test.app.onReopen = { seen.append($0) }
    test.platform.simulateReopen(hasVisibleWindows: false)
    test.platform.simulateReopen(hasVisibleWindows: true)
    #expect(seen == [false, true])
    test.app.onReopen = nil
    test.platform.simulateReopen(hasVisibleWindows: false)
    #expect(seen == [false, true])
}

/// `AS-W`. A conformer that implements neither new requirement gets the defaults: the policy is dropped and a
/// handler is never called (SDL's case: stored by `App`, ignored by the platform).
/// Mutation: make the default `onReopen` store its value -> red.
@MainActor
@Test func aPlatformWithTheDefaultsStoresAndIgnores() {
    let platform = DefaultsOnlyPlatform()
    platform.setActivationPolicy(.accessory)
    platform.onReopen = { _ in Issue.record("the default platform never reopens") }
    #expect(platform.onReopen == nil)
}

/// A `Platform` that implements only what the protocol requires without a default.
@MainActor
private final class DefaultsOnlyPlatform: Platform {
    func openWindow(title: String, size: Size<Pixels>) throws -> any PlatformWindow {
        throw PlatformError.windowCreationFailed
    }
    func run() {}
    func setApplicationIcon(_ images: [ImageTexture]) {}
    func setMenuBar(_ menuBar: PlatformMenuBar) -> Bool { false }
    var onTerminateRequest: (() -> CloseRequestReply)?
    func replyToTerminateRequest(_ shouldTerminate: Bool) {}
    func terminate() {}
    func activate() {}
    var onOpenURLs: (([String]) -> Void)?
}
