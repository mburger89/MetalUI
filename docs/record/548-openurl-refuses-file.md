# 548 — The default `openURL` action refuses `file:` URLs

2026-12-29, branch `fix/openurl-refuse-file`, from master `23a24366b`. Ruling `LI-I` (the text-links decisions doc),
class A, no divergence.
Merged up onto master `2b41da5c` (records 542 and 545 and `metaluiVersion` 0.2.0).

## The gap

The default `openURL` action handed any URL with a scheme to the platform (`NSWorkspace.open`, `SDL_OpenURL`), so a
Markdown link in untrusted text (an LLM reply) could open a local file or start an app. The `LI-` doc claimed
SwiftUI's `openURL` does the same; that was never measured.

## Probe

`docs/probes/swiftui-openurl-default-schemes.swift` (sandboxed, `NSWorkspace` opens recorded and none performed, two
identical runs): SwiftUI's default answers `accepted=false` for `file:` and calls no open; it opens `https`, custom
schemes, `x-apple.systempreferences:`, `vnc:` and `smb:`. A custom action's `.systemAction` opens `file:`.

## The change

`OpenURLAction.system` answers `.discarded` when the URL's scheme, lower-cased, is `file`, else `.systemAction`. No
platform, seam or public-API change.

- In the default action, not the platform: an app's `.systemAction` still opens `file:`, and `SDLWindow.revealFile`
  opens a folder through the platform's `openURL` with a `file:` URL.
- **`TerminalView` is covered too**: its OSC 8 and detected links run the same environment action, so `file://`
  hyperlinks in terminal output (`ls --hyperlink`, compiler paths) open nothing unless the app installs an action.
  Kept on purpose: terminal output is untrusted. Apps that want them write
  `.environment(\.openURL, OpenURLAction { url in .systemAction })`.

**Not changed** (SwiftUI opens them all): `smb:`, `afp:`, `nfs:`, `vnc:`, `ssh:`, `telnet:`,
`x-apple.systempreferences:`, `shortcuts:`, `itms-services:` and app-registered schemes. An app showing untrusted text
filters these in its own action.

## Tests

`OpenURLFileRefusalTests` (3), `OpenURLFileRefusalCostTests` (1), `TerminalFileLinkTests` (1), all over the headless
window's `openedURLs`: nothing is opened. Before the change the terminal test and the in-code test failed (two issues each); the link test's first
version could not tell the link from its one-link paragraph and was fixed, and the mutation "everything opened" is the
red run for it.

## Mutations

Each reddened named tests, then was restored:

- scheme compared case-sensitively: `theDefaultActionRefusesAFileLink` (`FILE:`);
- every URL refused: `aFileLinkInTerminalOutputOpensNothingByDefault`, `theDefaultActionRefusesAFileLink`, `theDefaultActionRefusesAFileURLOpenedInCode` (the https and custom-scheme controls);
- the refusal moved after the action, into `callAsFunction`: `anAppsOwnSystemActionStillOpensAFileURL`.

## Cost

The test is one string comparison when a link is opened; no frame reads it. A settled redraw of twenty linked rows asks 41 element requests, master's (read by this test on master's
sources before the change), and allocates 29,219 against the same-process control's 29,223 (an app-written
`.systemAction` action), the same two numbers before and after the change.
