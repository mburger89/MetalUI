// Not on iOS or iPadOS (ruling `UK-A`): the SDK has no pty and an app may not spawn a shell.
#if !os(Windows) && !os(iOS)

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import CPseudoTerminal
import Dispatch
import Foundation

/// A child process on a pseudo-terminal (macOS and Linux; ruling `TRM-K`; Windows is `PseudoTerminal+Windows.swift`).
///
/// The child is a session leader whose controlling terminal is the pty and
/// which owns exactly the file descriptors 0-2. Read it from the
/// ``onReadable(queue:_:)`` handler, write to it at any time from any thread,
/// and call ``close()`` when done: a pty that is never closed keeps its master
/// descriptor until the child exits and is reaped.
///
/// Nothing here installs a `SIGCHLD` handler: the child is reaped by a dispatch
/// process source (macOS) or a `pidfd` read source (Linux 5.3+; a shared
/// polling reaper below that).
public final class PseudoTerminal: @unchecked Sendable {
    /// The mechanism that started the child; tests pin each one.
    package enum Mechanism: Sendable {
        /// `posix_spawn` where sound, else `fork`.
        case automatic
        /// `posix_spawn` only.
        case posixSpawn
        /// The async-signal-safe `fork` path only.
        case fork
    }

    private let master: Int32
    private let pid: Int32
    /// The mechanism that ran.
    package let mechanismUsed: Mechanism

    private let lock = NSLock()
    private var closed = false
    private var status: ExitStatus?
    private var waiters: [CheckedContinuation<ExitStatus, Never>] = []
    private var reaped = false

    private var readSource: DispatchSourceRead?
    private var endOfFile = false
    private var readSuspended = false

    private let writeQueue: DispatchQueue
    private var writeSource: DispatchSourceWrite?
    private var writeSourceResumed = false
    /// One `write` call: its bytes and, for ``write(_:completion:)``, what to run when they have left.
    private struct WriteEntry {
        var bytes: [UInt8]
        var completion: (@Sendable () -> Void)?
    }
    private var pending: [WriteEntry] = []   // writeQueue only
    private var writeClosed = false      // writeQueue only: `close()`'s block has run
    private var pendingHead = 0           // bytes of pending[0] already written
    /// Closes the master when the last source using it has finished. A source's cancel handler holds this, not
    /// the pty, so it still closes the descriptor after the pty is gone.
    private let gate: DescriptorGate

    private var reapSource: DispatchSourceProtocol?

    private init(master: Int32, pid: Int32, mechanism: Mechanism, sharedReaper: Bool) {
        self.master = master
        self.gate = DescriptorGate(master)
        self.pid = pid
        self.mechanismUsed = mechanism
        self.writeQueue = DispatchQueue(label: "MetalUITerminal.PseudoTerminal.write")
        startWriteSource()
        startReaper(sharedReaper: sharedReaper)
    }

    // Does `close()`'s work without letting `self` escape: a block queued from here would retain a deinitializing
    // object and trap, and every block that held the pty has already finished or been released. Nothing else
    // reaches the fields, so no lock is taken.
    deinit {
        closed = true
        let read = readSource
        if readSuspended { read?.cancel(); read?.resume() } else { read?.cancel() }
        let teardown = DropTeardown(writeSource: writeSource, writeSourceResumed: writeSourceResumed,
                                    dropped: pending.compactMap(\.completion), reapSource: reapSource, pid: pid)
        writeQueue.async { teardown.finishWrites() }
        if teardown.reapSource != nil {
            // The weak handler would find no pty: reap the child here so it does not stay a zombie.
            teardown.reapSource?.setEventHandler { teardown.reapIfExited() }
            if !reaped { teardown.reapIfExited() }
        }
    }

    /// Starts `executable` on a new pty of `size`.
    ///
    /// `env` is the child's whole environment and `argv` its whole argument
    /// vector (`argv[0]` included); nothing is defaulted. The child gets
    /// exactly the descriptors 0-2 and a new session whose controlling
    /// terminal is the pty.
    public static func spawn(executable: String, argv: [String], env: [String: String], cwd: String,
                             size: TerminalSize) throws(PseudoTerminalError) -> PseudoTerminal {
        try spawn(executable: executable, argv: argv, env: env, cwd: cwd, size: size, mechanism: .automatic)
    }

    package static func spawn(executable: String, argv: [String], env: [String: String], cwd: String,
                              size: TerminalSize, mechanism: Mechanism,
                              sharedReaper: Bool = false) throws(PseudoTerminalError) -> PseudoTerminal {
        // Everything the child needs is built before any fork.
        let args = argv.map { strdup($0) } + [nil]
        let vars = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            args.forEach { free($0) }
            vars.forEach { free($0) }
        }
        var result = cpt_result()
        let mode: Int32 = switch mechanism {
        case .automatic: Int32(CPT_AUTO)
        case .posixSpawn: Int32(CPT_POSIX_SPAWN)
        case .fork: Int32(CPT_FORK)
        }
        cpt_spawn(executable, args, vars, cwd, UInt16(clamping: size.cols), UInt16(clamping: size.rows), mode, &result)
        switch result.stage {
        case Int32(CPT_OK):
            let ran: Mechanism = result.mechanism == Int32(CPT_FORK) ? .fork : .posixSpawn
            return PseudoTerminal(master: result.master, pid: result.pid, mechanism: ran, sharedReaper: sharedReaper)
        case Int32(CPT_OPEN_FAILED):
            throw .openFailed(code: result.code)
        default:
            throw .spawnFailed(code: result.code)
        }
    }

    /// The child's process identifier (also its process group and session).
    public var processID: Int32 { pid }

    /// The master descriptor, for tests that watch it close.
    package var masterDescriptor: Int32 { master }

    // MARK: Reading

    /// Calls `handler` on `queue` whenever the pty has output or has ended.
    ///
    /// Call ``read(into:)`` from the handler until it returns 0. Replaces an
    /// earlier handler. After ``close()`` no handler runs.
    public func onReadable(queue: DispatchQueue, _ handler: @escaping @Sendable () -> Void) {
        lock.lock()
        if closed { lock.unlock(); return }
        let old = readSource
        readSource = nil
        let oldSuspended = readSuspended
        readSuspended = false
        lock.unlock()
        old?.cancel()
        if oldSuspended { old?.resume() }

        let source = DispatchSource.makeReadSource(fileDescriptor: master, queue: queue)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.lock.lock()
            if self.closed { self.lock.unlock(); return }
            if self.endOfFile {
                // Level-triggered: at end of file the source would fire forever.
                if !self.readSuspended {
                    self.readSuspended = true
                    self.readSource?.suspend()
                }
                self.lock.unlock()
                return
            }
            self.lock.unlock()
            handler()
        }
        source.setCancelHandler { [gate] in gate.finish() }
        lock.lock()
        if closed {
            lock.unlock()
            // Never resumed: a source needs no cancel handler to be released.
            return
        }
        gate.add()
        readSource = source
        lock.unlock()
        source.resume()
    }

    /// Reads available output into `buffer`.
    ///
    /// Returns the number of bytes read (more than 0), 0 when nothing is
    /// available now, or -1 at end of file (the child's side is closed, or the
    /// pty is closed).
    public func read(into buffer: UnsafeMutableRawBufferPointer) -> Int {
        guard let base = buffer.baseAddress, !buffer.isEmpty else { return 0 }
        // Under the lock so the descriptor cannot be closed (and reused) mid-read.
        lock.lock()
        defer { lock.unlock() }
        if closed || endOfFile { return -1 }
        while true {
            let n = sysRead(master, base, buffer.count)
            if n > 0 { return n }
            if n < 0 && errno == EINTR { continue }
            if n < 0 && errno == EAGAIN { return 0 }
            // 0 is end of file on macOS; EIO is Linux's; anything else ends the stream too.
            endOfFile = true
            return -1
        }
    }

    // MARK: Writing

    /// Queues `bytes` for the child.
    ///
    /// Returns at once whatever the child is doing; bytes are written in order
    /// and never dropped (until ``close()``).
    public func write(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        writeQueue.async { [self] in
            if isClosed { return }
            pending.append(WriteEntry(bytes: bytes, completion: nil))
            drainWrites()
        }
    }

    /// Queues `bytes` for the child and calls `completion` when they have left (ruling `TRM-BR`, amending `TRM-N`).
    ///
    /// Bytes are written in call order together with those of ``write(_:)``. `completion` runs exactly once: when
    /// the pty's master has accepted every byte of this call, or when they are dropped (the pty closed, the write
    /// failed, or the call came after ``close()``). Completions run in call order. It never runs inside this call
    /// and never while an internal lock is held, so it may call `write` again; it runs on an unspecified queue,
    /// so hop to your own. An empty `bytes` completes at once (asynchronously, after earlier entries). A child
    /// that does not read keeps the later completions from running: that is the back-pressure.
    public func write(_ bytes: [UInt8], completion: @escaping @Sendable () -> Void) {
        writeQueue.async { [self] in
            // After `close()` ran its block nothing is pending, so completing here keeps the order. Between
            // `closed` and that block the entry joins `pending` unsent, and the block completes it in turn.
            if writeClosed { completion(); return }
            pending.append(WriteEntry(bytes: bytes, completion: completion))
            if !isClosed { drainWrites() }
        }
    }

    // Writes queue only. A non-blocking write drains what the pty accepts; the
    // write source stays resumed only while something is pending. Completions of
    // the entries that left run after the drain, in order, outside every lock.
    private func drainWrites() {
        var finished: [@Sendable () -> Void] = []
        while let first = pending.first {
            let n = first.bytes.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return 0 }   // an empty entry has a completion
                return sysWrite(master, base + pendingHead, raw.count - pendingHead)
            }
            if n < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN { break }
                finished.append(contentsOf: pending.compactMap(\.completion))
                pending.removeAll()
                pendingHead = 0
                break
            }
            pendingHead += n
            if pendingHead == first.bytes.count {
                if let completion = first.completion { finished.append(completion) }
                pending.removeFirst()
                pendingHead = 0
            }
        }
        setWriteSourceActive(!pending.isEmpty)
        for completion in finished { completion() }
    }

    private func setWriteSourceActive(_ active: Bool) {
        guard let source = writeSource, active != writeSourceResumed else { return }
        writeSourceResumed = active
        if active { source.resume() } else { source.suspend() }
    }

    private func startWriteSource() {
        let source = DispatchSource.makeWriteSource(fileDescriptor: master, queue: writeQueue)
        source.setEventHandler { [weak self] in self?.drainWrites() }
        source.setCancelHandler { [gate] in gate.finish() }
        gate.add()
        writeSource = source   // created suspended: `writeSourceResumed` is false
    }

    // MARK: Control

    /// Sets the pty's size, which the kernel reports to the child (`SIGWINCH`).
    public func resize(cols: Int, rows: Int) {
        let size = TerminalSize(cols: cols, rows: rows)
        lock.lock()
        defer { lock.unlock() }
        if closed { return }
        _ = cpt_set_size(master, UInt16(clamping: size.cols), UInt16(clamping: size.rows))
    }

    /// Sends `signal` to the child's process group; a no-op after the child is reaped.
    public func signalGroup(_ signal: Signal) {
        lock.lock()
        defer { lock.unlock() }
        if reaped { return }
        _ = killpg(pid, signal.number)
    }

    /// The pty's foreground process group, or `nil` when it cannot be read
    /// (closed, or the child has gone).
    public func foregroundProcessGroup() -> Int32? {
        lock.lock()
        defer { lock.unlock() }
        if closed { return nil }
        let group = cpt_foreground_group(master)
        return group > 0 ? group : nil
    }

    /// How the child ended; waits for it, and is the same value on every call.
    public var exitStatus: ExitStatus {
        get async {
            await withCheckedContinuation { continuation in
                lock.lock()
                if let status {
                    lock.unlock()
                    continuation.resume(returning: status)
                } else {
                    waiters.append(continuation)
                    lock.unlock()
                }
            }
        }
    }

    /// Stops readiness callbacks and closes the master; idempotent.
    ///
    /// The child receives the hangup a closed master causes. It is still
    /// reaped (``exitStatus`` still resolves), and no signal is sent after the reap.
    public func close() {
        lock.lock()
        if closed { lock.unlock(); return }
        closed = true
        let read = readSource
        readSource = nil
        let wasSuspended = readSuspended
        readSuspended = false
        lock.unlock()
        read?.cancel()
        if wasSuspended { read?.resume() }   // a suspended source cannot run its cancel handler
        writeQueue.async { [self] in
            let dropped = pending.compactMap(\.completion)
            pending.removeAll()
            pendingHead = 0
            writeClosed = true
            defer { for completion in dropped { completion() } }
            guard let source = writeSource else { return }
            writeSource = nil
            // A suspended source must be resumed before it can be cancelled.
            source.cancel()
            if !writeSourceResumed { source.resume() }
            writeSourceResumed = true
        }
    }

    private var isClosed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return closed
    }

    // MARK: Reaping

    // `sharedReaper` forces Linux's below-5.3 fallback so a test can run it; macOS has one mechanism.
    private func startReaper(sharedReaper: Bool) {
        #if canImport(Darwin)
        _ = sharedReaper
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: reaperQueue)
        source.setEventHandler { [weak self] in self?.tryReap() }
        reapSource = source
        source.resume()
        tryReap()   // the child may have gone before the source existed
        #else
        let fd = sharedReaper ? -1 : cpt_pidfd_open(pid)
        if fd >= 0 {
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: reaperQueue)
            source.setEventHandler { [weak self] in self?.tryReap() }
            source.setCancelHandler { _ = sysClose(fd) }
            reapSource = source
            source.resume()
        } else {
            SharedReaper.shared.add(self)
        }
        tryReap()
        #endif
    }

    /// Reaps the child if it has exited; true once it has been.
    @discardableResult
    func tryReap() -> Bool {
        lock.lock()
        if reaped { lock.unlock(); return true }
        var raw: Int32 = 0
        let r = waitpid(pid, &raw, WNOHANG)
        if r == 0 { lock.unlock(); return false }
        let outcome: ExitStatus
        if r < 0 {
            // ECHILD: someone else reaped it; report a generic failure rather than hang.
            outcome = .exited(-1)
        } else if (raw & 0x7f) == 0 {
            outcome = .exited((raw >> 8) & 0xff)
        } else {
            outcome = .signaled(raw & 0x7f)
        }
        reaped = true
        status = outcome
        let waiting = waiters
        waiters = []
        let source = reapSource
        reapSource = nil
        lock.unlock()
        source?.cancel()
        for continuation in waiting { continuation.resume(returning: outcome) }
        return true
    }
}

/// Counts the sources that use the master and closes it when the last one has finished; a pty closed before any
/// read handler was installed has only the write source.
private final class DescriptorGate: @unchecked Sendable {
    private let lock = NSLock()
    private let master: Int32
    private var users = 0

    init(_ master: Int32) { self.master = master }

    func add() { lock.lock(); users += 1; lock.unlock() }

    func finish() {
        lock.lock()
        users -= 1
        let last = users == 0
        lock.unlock()
        if last { _ = sysClose(master) }
    }
}

/// What `deinit` hands to blocks that outlive the pty. Dispatch's source types are not `Sendable` on Linux, so
/// they travel inside this class, as the pty itself does.
private final class DropTeardown: @unchecked Sendable {
    let writeSource: DispatchSourceWrite?
    let writeSourceResumed: Bool
    let dropped: [@Sendable () -> Void]
    let reapSource: DispatchSourceProtocol?
    let pid: Int32

    init(writeSource: DispatchSourceWrite?, writeSourceResumed: Bool, dropped: [@Sendable () -> Void],
         reapSource: DispatchSourceProtocol?, pid: Int32) {
        self.writeSource = writeSource
        self.writeSourceResumed = writeSourceResumed
        self.dropped = dropped
        self.reapSource = reapSource
        self.pid = pid
    }

    /// On the write queue: cancels the write source, then runs the dropped completions in order.
    func finishWrites() {
        if let writeSource {
            // A suspended source must be resumed before it can be cancelled.
            writeSource.cancel()
            if !writeSourceResumed { writeSource.resume() }
        }
        for completion in dropped { completion() }
    }

    /// Reaps the child if it has exited and then cancels the reap source.
    func reapIfExited() {
        var raw: Int32 = 0
        if waitpid(pid, &raw, WNOHANG) != 0 { reapSource?.cancel() }
    }
}

private let reaperQueue = DispatchQueue(label: "MetalUITerminal.PseudoTerminal.reap")

/// The fallback below Linux 5.3: one timer polls every unreaped child.
private final class SharedReaper: @unchecked Sendable {
    static let shared = SharedReaper()
    private let lock = NSLock()
    private var terminals: [PseudoTerminal] = []
    private var timer: DispatchSourceTimer?

    func add(_ terminal: PseudoTerminal) {
        lock.lock()
        defer { lock.unlock() }
        terminals.append(terminal)
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: reaperQueue)
        t.schedule(deadline: .now() + .milliseconds(20), repeating: .milliseconds(20))
        t.setEventHandler { [self] in poll() }
        timer = t
        t.resume()
    }

    private func poll() {
        lock.lock()
        let current = terminals
        lock.unlock()
        let done = current.filter { $0.tryReap() }
        lock.lock()
        terminals.removeAll { t in done.contains { $0 === t } }
        if terminals.isEmpty { timer?.cancel(); timer = nil }
        lock.unlock()
    }
}

#if canImport(Darwin)
private func sysRead(_ fd: Int32, _ p: UnsafeMutableRawPointer, _ n: Int) -> Int { Darwin.read(fd, p, n) }
private func sysWrite(_ fd: Int32, _ p: UnsafeRawPointer, _ n: Int) -> Int { Darwin.write(fd, p, n) }
private func sysClose(_ fd: Int32) -> Int32 { Darwin.close(fd) }
#elseif canImport(Glibc)
private func sysRead(_ fd: Int32, _ p: UnsafeMutableRawPointer, _ n: Int) -> Int { Glibc.read(fd, p, n) }
private func sysWrite(_ fd: Int32, _ p: UnsafeRawPointer, _ n: Int) -> Int { Glibc.write(fd, p, n) }
private func sysClose(_ fd: Int32) -> Int32 { Glibc.close(fd) }
#elseif canImport(Musl)
private func sysRead(_ fd: Int32, _ p: UnsafeMutableRawPointer, _ n: Int) -> Int { Musl.read(fd, p, n) }
private func sysWrite(_ fd: Int32, _ p: UnsafeRawPointer, _ n: Int) -> Int { Musl.write(fd, p, n) }
private func sysClose(_ fd: Int32) -> Int32 { Musl.close(fd) }
#endif

extension PseudoTerminal.Signal {
    var number: Int32 {
        switch self {
        case .hangup: SIGHUP
        case .interrupt: SIGINT
        case .terminate: SIGTERM
        case .kill: SIGKILL
        }
    }
}

#endif
