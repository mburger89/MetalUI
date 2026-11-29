import Testing
import Foundation
import Observation
import MetalUICore
import MetalUIPlatform
@testable import MetalUI

// An alert button's action runs BEFORE `isPresented = false` (ruling `SV-AS`,
// amending `SV-I` item 4). SwiftUI's side: `docs/probes/swiftui-alert-action-order.swift`
// arm `A8b`: for an alert and a confirmationDialog the action runs first, reads
// the binding still `true` and the object the setter clears still set, then the
// setter writes `false`. The shape is Alloy's Quit prompt: the binding's setter
// answers (and clears) the prompt, and the button's action answers it too, so a
// setter that ran first swallowed the action.

@Observable @MainActor private final class AOModel {
    /// What the setter clears on `false`: non-nil exactly while presented.
    var payload: String? = "prompt"
    var log: [String] = []
    var binding: Binding<Bool> {
        Binding(get: { self.payload != nil },
                set: { value in
                    self.log.append("set(\(value))")
                    if !value { self.payload = nil }
                })
    }
    /// A button's action, as Alloy's `answerQuitPrompt(true)`: it only does
    /// its work while the prompt it answers is still there.
    func answer(_ name: String) {
        log.append("\(name): getter=\(binding.wrappedValue) payload=\(payload ?? "nil")")
    }
}

private func aoKey(_ c: String) -> InputEvent {
    .keyDown(KeyEvent(charactersIgnoringModifiers: c, characters: c, modifiers: [], timestamp: 0))
}

private enum Spelling: CaseIterable { case alert, confirmationDialog }

@MainActor private func aoTree(_ m: AOModel, _ spelling: Spelling) -> some Element {
    Column {
        switch spelling {
        case .alert:
            psLeaf().alert("Quit?", isPresented: m.binding) {
                Button("Quit") { m.answer("Quit") }
                Button("Cancel", role: .cancel) { m.answer("Cancel") }
            }
        case .confirmationDialog:
            psLeaf().confirmationDialog("Quit?", isPresented: m.binding) {
                Button("Quit") { m.answer("Quit") }
                Button("Cancel", role: .cancel) { m.answer("Cancel") }
            }
        }
    }
}

private let ran = ["Quit: getter=true payload=prompt", "set(false)"]

/// The native result path (an `NSAlert` sheet answering `.alertResult`), both
/// spellings, both buttons: the action sees the binding true and its payload;
/// the write follows. Mutation: write `isPresented = false` before the action
/// in `handleAlertResult` (the actions read `getter=false payload=nil`).
@MainActor
@Test(arguments: Spelling.allCases)
private func aNativeAlertButtonRunsItsActionBeforeIsPresentedIsCleared(spelling: Spelling) throws {
    for (index, name) in [(0, "Quit"), (1, "Cancel")] {
        let m = AOModel()
        let (window, platform) = try makeFakeWindowOnDefaultDevice(size: 200) { aoTree(m, spelling) }
        platform.presentsAlertsNatively = true
        window.drawFrameIfNeeded()
        let alert = try #require(platform.presentedAlerts.first)
        platform.simulateInput(.alertResult(AlertResultEvent(token: alert.token, button: index)))
        #expect(m.log == ["\(name): getter=true payload=prompt", "set(false)"], "\(spelling) \(name): \(m.log)")
        withExtendedLifetime(window) {}
    }
}

/// The drawn alert, through `chooseAlertButton`, the keyboard (Return on the
/// default button, Escape on the cancel button) and the accessibility press.
/// Mutation: as above.
@MainActor
@Test(arguments: Spelling.allCases)
private func aDrawnAlertButtonRunsItsActionBeforeIsPresentedIsCleared(spelling: Spelling) throws {
    func drawn() throws -> (AOModel, Window, FakePlatformWindow) {
        let m = AOModel()
        let (window, platform) = try makeFakeWindowOnDefaultDevice(size: 400) { aoTree(m, spelling) }
        platform.presentsAlertsNatively = false
        window.drawFrameIfNeeded()
        try #require(window.drawnAlert != nil)
        return (m, window, platform)
    }
    do {
        let (m, window, _) = try drawn()
        window.chooseAlertButton(0)
        #expect(m.log == ran, "chooseAlertButton: \(m.log)")
        withExtendedLifetime(window) {}
    }
    do {
        let (m, window, platform) = try drawn()
        platform.simulateInput(aoKey("\r"))
        #expect(m.log == ran, "Return: \(m.log)")
        withExtendedLifetime(window) {}
    }
    do {
        let (m, window, platform) = try drawn()
        platform.simulateInput(aoKey("\u{1b}"))
        #expect(m.log == ["Cancel: getter=true payload=prompt", "set(false)"], "Escape: \(m.log)")
        withExtendedLifetime(window) {}
    }
    do {
        let (m, window, _) = try drawn()
        window.chooseAlertButton(nil)
        #expect(m.log == ["set(false)"], "dismissed: no action: \(m.log)")
        withExtendedLifetime(window) {}
    }
}

/// `isPresented` set false while shown dismisses with no action, and a
/// synthesized button runs none (`A9`, `A5`): unchanged by the order.
@MainActor
@Test func aSynthesizedButtonAndAnExternalDismissalRunNoAction() throws {
    let m = AOModel()
    let (window, platform) = try makeFakeWindowOnDefaultDevice(size: 200) {
        Column {
            psLeaf().alert("Unsaved", isPresented: m.binding) {
                Button("Discard", role: .destructive) { m.answer("Discard") }
            }
        }
    }
    platform.presentsAlertsNatively = true
    window.drawFrameIfNeeded()
    let alert = try #require(platform.presentedAlerts.first)
    #expect(alert.buttons.map(\.title) == ["Discard", "Cancel"])
    platform.simulateInput(.alertResult(AlertResultEvent(token: alert.token, button: 1)))
    #expect(m.log == ["set(false)"], "the synthesized Cancel runs nothing: \(m.log)")

    m.log = []
    m.payload = "again"
    window.drawFrameIfNeeded()
    let second = try #require(platform.presentedAlerts.last)
    m.payload = nil
    window.drawFrameIfNeeded()
    #expect(platform.dismissedPresentations.contains(second.token))
    platform.simulateInput(.alertResult(AlertResultEvent(token: second.token, button: 0)))
    #expect(m.log.isEmpty, "dismissed while shown: no action: \(m.log)")
    withExtendedLifetime(window) {}
}

/// Steady-frame cost: an idle frame with the alert modifier and nothing
/// presented costs the same element requests before an alert is presented and
/// answered as after (the answer path adds nothing to a frame).
@MainActor
@Test func anIdleFrameCostsTheSameBeforeAndAfterAnAlertIsAnswered() throws {
    let m = AOModel()
    m.payload = nil
    let (window, platform) = try makeFakeWindowOnDefaultDevice(size: 200) { aoTree(m, .alert) }
    platform.presentsAlertsNatively = true
    var requests = -1
    window.testingOnFrameAdopted { requests = $0.elementRequests }
    window.drawFrameIfNeeded()
    psRedraw(window)
    let before = requests
    m.payload = "prompt"
    window.drawFrameIfNeeded()
    let alert = try #require(platform.presentedAlerts.first)
    platform.simulateInput(.alertResult(AlertResultEvent(token: alert.token, button: 0)))
    window.drawFrameIfNeeded()
    psRedraw(window)
    psRedraw(window)
    #expect(before > 0 && requests == before, "\(requests) vs \(before)")
    withExtendedLifetime(window) {}
}
