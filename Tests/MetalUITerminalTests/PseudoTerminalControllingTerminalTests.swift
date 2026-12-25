#if !os(Windows)
import Foundation
import Testing
@testable import MetalUITerminal

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// Ruling TRM-BY: the child's controlling terminal is the pty. Nothing here runs a child through `sh` or `bash`: bash
// opens its tty at startup and so takes a controlling terminal by itself, which hid a spawn that gave none
// (record 529). The children are a small C program compiled from this file, and `zsh -f`, which does not.

/// The probe. Every mode ends itself after a minute, so no child outlives a run that was cut off.
private let probeSource = #"""
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <unistd.h>

static volatile sig_atomic_t resized;
static void on_winch(int s) { (void)s; resized = 1; }

int main(int argc, char **argv) {
    const char *mode = argc > 1 ? argv[1] : "";
    alarm(60);
    if (!strcmp(mode, "ctty")) {
        /* Nothing here opens the pty itself: an ordinary open by a session leader would take it. */
        int tty = open("/dev/tty", O_RDWR | O_NOCTTY);
        printf("ctty pid=%d sid=%d fg=%d devtty=%d end\n", (int)getpid(), (int)getsid(0), (int)tcgetpgrp(0),
               tty >= 0);
    } else if (!strcmp(mode, "winch")) {
        sigset_t block, old;
        sigemptyset(&block);
        sigaddset(&block, SIGWINCH);
        sigprocmask(SIG_BLOCK, &block, &old);
        struct sigaction sa;
        memset(&sa, 0, sizeof sa);
        sa.sa_handler = on_winch;
        sigaction(SIGWINCH, &sa, NULL);
        printf("ready\n");
        fflush(stdout);
        while (!resized) sigsuspend(&old);
        struct winsize ws;
        ioctl(0, TIOCGWINSZ, &ws);
        printf("winch %d %d end\n", ws.ws_col, ws.ws_row);
    } else if (!strcmp(mode, "int")) {
        printf("ready\n");
        fflush(stdout);
        for (;;) pause();
    } else if (!strcmp(mode, "fds")) {
        printf("open:");
        for (int fd = 3; fd < 1024; fd++)
            if (fcntl(fd, F_GETFD) >= 0) printf(" %d", fd);
        printf(" end\n");
    } else {
        return 2;
    }
    return 0;
}
"""#

private func removeProbeDirectory() {
    try? FileManager.default.removeItem(atPath: probeDirectory)
}

private let probeDirectory = NSTemporaryDirectory() + "metalui-ctty-probe-\(getpid())"

/// The probe's path, compiled once per test process and removed when it ends.
private let probePath: Result<String, Error> = Result {
    try FileManager.default.createDirectory(atPath: probeDirectory, withIntermediateDirectories: true)
    atexit { removeProbeDirectory() }
    let source = probeDirectory + "/probe.c", binary = probeDirectory + "/probe"
    try probeSource.write(toFile: source, atomically: true, encoding: .utf8)
    // The Swift Linux images have `clang` and no `cc`.
    for name in ["clang", "cc"] {
        let compiler = Process()
        compiler.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        compiler.arguments = [name, source, "-o", binary]
        try compiler.run()
        compiler.waitUntilExit()
        if compiler.terminationStatus == 0 { return binary }
    }
    throw CocoaError(.executableLoad)
}

private let hasZsh = FileManager.default.isExecutableFile(atPath: "/bin/zsh")
private let everyMechanism: [PseudoTerminal.Mechanism] = [.automatic, .posixSpawn, .fork]

private func start(_ executable: String, _ argv: [String], _ mechanism: PseudoTerminal.Mechanism) throws -> PseudoTerminal {
    try PseudoTerminal.spawn(executable: executable, argv: argv, env: testEnvironment, cwd: "/",
                             size: TerminalSize(cols: 80, rows: 24), mechanism: mechanism)
}

private func probe(_ mode: String, _ mechanism: PseudoTerminal.Mechanism) throws -> PseudoTerminal {
    try start(try probePath.get(), ["probe", mode], mechanism)
}

private func zsh(_ script: String, _ mechanism: PseudoTerminal.Mechanism) throws -> PseudoTerminal {
    try start("/bin/zsh", ["zsh", "-f", "-c", script], mechanism)
}

/// Kills whatever is left and waits for the reap.
private func end(_ pty: PseudoTerminal) async {
    finish(pty)
    #expect(await exitStatus(of: pty) != nil, "the child was not reaped")
}

@Suite(.serialized) struct PseudoTerminalControllingTerminalTests {
    @Test(arguments: everyMechanism)
    func aPlainChildsControllingTerminalIsThePty(_ mechanism: PseudoTerminal.Mechanism) async throws {
        let pty = try probe("ctty", mechanism)
        let out = Capture(pty)
        #expect(out.waitFor(" end", timeout: 10))
        let pid = pty.processID
        #expect(out.text.contains("ctty pid=\(pid) sid=\(pid) fg=\(pid) devtty=1 end"), "\(out.text)")
        await end(pty)
    }

    @Test(arguments: everyMechanism)
    func aResizeSendsSIGWINCH(_ mechanism: PseudoTerminal.Mechanism) async throws {
        let pty = try probe("winch", mechanism)
        let out = Capture(pty)
        #expect(out.waitFor("ready", timeout: 10))
        pty.resize(cols: 123, rows: 45)
        #expect(out.waitFor("winch 123 45 end", timeout: 10), "\(out.text)")
        await end(pty)
    }

    @Test(arguments: everyMechanism)
    func controlCInterruptsTheForegroundChild(_ mechanism: PseudoTerminal.Mechanism) async throws {
        let pty = try probe("int", mechanism)
        let out = Capture(pty)
        #expect(out.waitFor("ready", timeout: 10))
        pty.write([3])
        #expect(await exitStatus(of: pty, timeout: 10) == .signaled(SIGINT), "\(out.text)")
        await end(pty)
    }

    #if os(macOS)
    // What Alloy saw: `ps` printed `??` for the shell's terminal.
    @Test(arguments: everyMechanism)
    func psNamesTheTerminalOfAZsh(_ mechanism: PseudoTerminal.Mechanism) async throws {
        let pty = try zsh("print \"tty $(tty) ps $(ps -o tty= -p $$) end\"", mechanism)
        let out = Capture(pty)
        #expect(out.waitFor(" end", timeout: 10))
        let words = out.text.split(whereSeparator: \.isWhitespace).map(String.init)
        #expect(words.count >= 5 && words[1].hasPrefix("/dev/ttys") && words[1] == "/dev/" + words[3], "\(out.text)")
        await end(pty)
    }
    #endif

    @Test(.enabled(if: hasZsh), arguments: everyMechanism)
    func aRunningZshTakesANewWidth(_ mechanism: PseudoTerminal.Mechanism) async throws {
        // The loop ends by itself after about 30 s.
        let script = "TRAPWINCH() { print \"winch $COLUMNS $LINES end\" }; print ready; "
            + "for i in {1..600}; do sleep 0.05; done"
        let pty = try zsh(script, mechanism)
        let out = Capture(pty)
        #expect(out.waitFor("ready", timeout: 10))
        pty.resize(cols: 123, rows: 45)
        #expect(out.waitFor("winch 123 45 end", timeout: 10), "\(out.text)")
        await end(pty)
    }

    @Test(.enabled(if: hasZsh), arguments: everyMechanism)
    func controlCInterruptsASleepUnderZsh(_ mechanism: PseudoTerminal.Mechanism) async throws {
        let pty = try zsh("print ready; sleep 30; print survived", mechanism)
        let out = Capture(pty)
        #expect(out.waitFor("ready", timeout: 10))
        pty.write([3])
        #expect(await exitStatus(of: pty, timeout: 10) == .signaled(SIGINT), "\(out.text)")
        #expect(!out.text.contains("survived"), "\(out.text)")
        await end(pty)
    }

    // The fork path closes the parent's descriptors itself; `onlyDescriptorsZeroToTwoReachTheChild` stops at 60.
    @Test(arguments: everyMechanism)
    func aHighDescriptorDoesNotReachTheChild(_ mechanism: PseudoTerminal.Mechanism) async throws {
        let base = open("/dev/null", O_RDONLY)
        let leaks = [3, 200, 700].map { fcntl(base, F_DUPFD, $0) }
        defer { leaks.forEach { close($0) }; close(base) }
        #expect(leaks[1] >= 200 && leaks[2] >= 700 && leaks[2] < 1024, "\(leaks)")
        let pty = try probe("fds", mechanism)
        let out = Capture(pty)
        #expect(out.waitFor(" end", timeout: 10))
        #expect(out.text.contains("open: end"), "\(out.text)")
        await end(pty)
    }
}
#endif
