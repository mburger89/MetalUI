import Foundation
import MetalUITesting
import MetalUIPlatform
import Testing

@testable import MetalUI

/// **LI-I** (record 548): terminal output is untrusted, so a `file:` OSC 8 link opens nothing under the default
/// `openURL`; an https link opens as before. Mutation: the terminal calling the platform's opener itself.
@MainActor @Test func aFileLinkInTerminalOutputOpensNothingByDefault() async throws {
    let rig = try TermRig()
    await rig.settle()
    rig.feed("\u{1B}]8;;file:///metalui-never-opened/a.command\u{07}file\u{1B}]8;;\u{07} "
             + "\u{1B}]8;;https://osc.test/p\u{07}docs\u{1B}]8;;\u{07}\r\n")
    await rig.settle()
    rig.window.pressModifiers(Modifiers.primary)
    rig.window.click(at: rig.point(0, 2), modifierFlags: Modifiers.primary)
    #expect(rig.window.platformWindow.openedURLs == [], "\(rig.window.platformWindow.openedURLs)")
    rig.window.click(at: rig.point(0, 6), modifierFlags: Modifiers.primary)
    #expect(rig.window.platformWindow.openedURLs == ["https://osc.test/p"], "\(rig.window.platformWindow.openedURLs)")
}
