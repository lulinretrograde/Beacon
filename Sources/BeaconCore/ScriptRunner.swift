import Foundation

public enum ScriptError: LocalizedError, Equatable {
    case notStarted(String)
    /// The exit code, and the end of what it wrote to stderr.
    case failed(code: Int32, message: String)
    case killed(signal: Int32, message: String)
    case timedOut(seconds: Double)

    public var errorDescription: String? {
        func text(_ what: String, _ message: String) -> String { message.isEmpty ? what : "\(what):\n\(message)" }
        switch self {
        case .notStarted(let reason): return "It couldn't be started: \(reason)"
        case .failed(let code, let message): return text("It ended with exit code \(code)", message)
        case .killed(let signal, let message): return text("It was ended by signal \(signal)", message)
        case .timedOut(let seconds): return "It was still running after \(String(format: "%g", seconds)) seconds and was stopped."
        }
    }
}

/// Runs shell commands and returns what they print.
public actor ScriptRunner {
    private var loginPath: Task<String, Never>?

    public init() {}

    /// Runs `command` in zsh, in the home folder. `argument` arrives as `$1`, never as code.
    public func run(_ command: String, argument: String = "", timeout: Double = 30) async throws -> String {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = await path()
        // An app started by macOS has no language set, and many tools would then garble anything but ASCII.
        if environment["LANG"] == nil, environment["LC_ALL"] == nil, environment["LC_CTYPE"] == nil { environment["LC_CTYPE"] = "UTF-8" }
        let all = environment
        return try await Self.background {
            try ChildProcess.run("/bin/zsh", ["zsh", "-c", command, "beacon", argument], environment: all, timeout: timeout)
        }
    }

    /// Reads the PATH again the next time, e.g. after a change in ~/.zprofile.
    public func forgetPath() { loginPath = nil }

    /// The PATH of the user's login shell. An app started by macOS has only the system's folders, without Homebrew.
    func path() async -> String {
        if let loginPath { return await loginPath.value }
        let task = Task { await Self.background { Self.readPath() } }
        loginPath = task
        return await task.value
    }

    /// The login shell does nothing but start `env`, which works in every shell, also in fish and csh.
    private static func readPath() -> String {
        let environment = ProcessInfo.processInfo.environment
        let fallback = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        guard let shell = getpwuid(getuid()).flatMap({ String(validatingCString: $0.pointee.pw_shell) }), !shell.isEmpty else { return fallback }
        let name = (shell as NSString).lastPathComponent
        // csh takes no other option next to -l; a name that begins with "-" makes it a login shell too.
        let arguments = name.hasSuffix("csh") ? ["-" + name, "-c", "/usr/bin/env"] : [name, "-l", "-c", "/usr/bin/env"]
        guard let output = try? ChildProcess.run(shell, arguments, environment: environment, timeout: 5) else { return fallback }
        // The shell's startup files may print something of their own before it.
        let path = output.split(separator: "\n").last { $0.hasPrefix("PATH=") }?.dropFirst(5)
        return path.flatMap { $0.isEmpty ? nil : String($0) } ?? fallback
    }

    /// Waiting for a process blocks its thread, so it gets one outside of Swift's own pool.
    private static func background<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue(label: "beacon.script", qos: .userInitiated).async { done.resume(with: Result(catching: work)) }
        }
    }

    private static func background<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in
            DispatchQueue(label: "beacon.script", qos: .userInitiated).async { done.resume(returning: work()) }
        }
    }
}

/// Runs one program to its end. It uses posix_spawn and not Foundation's Process, which can't start a
/// process group, and ending only the shell at the timeout would leave what it started running.
private enum ChildProcess {
    /// What is kept of stdout.
    static let outputLimit = 1 << 20
    /// What is kept of the end of stderr.
    static let messageLimit = 600

    static func run(_ program: String, _ arguments: [String], environment: [String: String], timeout: Double) throws -> String {
        var out: [Int32] = [-1, -1], err: [Int32] = [-1, -1]
        guard pipe(&out) == 0 else { throw ScriptError.notStarted(reason(errno)) }
        defer { out.forEach(closeIfOpen) }
        guard pipe(&err) == 0 else { throw ScriptError.notStarted(reason(errno)) }
        defer { err.forEach(closeIfOpen) }

        let pid = try spawn(program, arguments, environment, out: out[1], err: err[1])
        // Otherwise the pipes would never end.
        close(out[1]); out[1] = -1
        close(err[1]); err[1] = -1

        let start = DispatchTime.now().uptimeNanoseconds
        func elapsed() -> Double { Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9 }
        var output = Data(), message = Data(), isCut = false
        var exited: Double?, stopped: Double?
        while true {
            // Read while it runs: a full pipe would stop it forever.
            let reading = [out[0], err[0]].filter { $0 >= 0 }
            var fds = reading.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
            poll(&fds, nfds_t(fds.count), 10)
            for fd in fds where fd.revents != 0 {
                var buffer = [UInt8](repeating: 0, count: 1 << 16)
                let count = read(fd.fd, &buffer, buffer.count)
                if count <= 0 {
                    if count < 0, errno == EINTR || errno == EAGAIN { continue }
                    close(fd.fd)
                    if fd.fd == out[0] { out[0] = -1 } else { err[0] = -1 }
                } else if fd.fd == out[0] {
                    let room = outputLimit - output.count
                    output.append(contentsOf: buffer[..<min(count, room)])
                    if count > room { isCut = true }
                } else {
                    message.append(contentsOf: buffer[..<count])
                    if message.count > messageLimit * 8 { message = Data(message.suffix(messageLimit * 4)) }
                }
            }

            let now = elapsed()
            if exited == nil, hasExited(pid) { exited = now }
            if let stopped {
                // A second to clean up, then no more asking.
                if now - stopped > 1 || (exited != nil && kill(-pid, 0) != 0) { break }
            } else if let exited {
                // Something left running in the background may hold the pipes open; don't wait for it.
                if (out[0] < 0 && err[0] < 0) || now - exited > 0.3 { break }
            } else if now > timeout {
                stopped = now
                kill(-pid, SIGTERM)
            }
        }
        // Until waitpid, the number can't belong to anything else.
        if stopped != nil { kill(-pid, SIGKILL) }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0, errno == EINTR {}

        if stopped != nil { throw ScriptError.timedOut(seconds: timeout) }
        let end = String(String(decoding: message, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).suffix(messageLimit))
        let signal = status & 0x7F, code = (status >> 8) & 0xFF
        if signal != 0 { throw ScriptError.killed(signal: signal, message: end) }
        if code != 0 { throw ScriptError.failed(code: code, message: end) }
        var text = String(decoding: output, as: UTF8.self)
        if isCut {
            while text.last == "\u{FFFD}" { text.removeLast() } // a character cut in half
        } else if text.last?.isNewline == true {
            text.removeLast()
        }
        return text
    }

    private static func spawn(_ program: String, _ arguments: [String], _ environment: [String: String], out: Int32, err: Int32) throws -> pid_t {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, out, 1)
        posix_spawn_file_actions_adddup2(&actions, err, 2)
        posix_spawn_file_actions_addchdir_np(&actions, FileManager.default.homeDirectoryForCurrentUser.path)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // A process group of its own, normal signals, and none of Beacon's open files.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attributes, 0)
        var signals = sigset_t()
        sigemptyset(&signals)
        posix_spawnattr_setsigmask(&attributes, &signals)
        sigfillset(&signals)
        posix_spawnattr_setsigdefault(&attributes, &signals)

        // C strings end at a zero byte, so one in the text would cut it off.
        let argv = arguments.map { strdup($0.replacingOccurrences(of: "\0", with: "")) } + [nil]
        let envp = environment.map { strdup("\($0)=\($1)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }
        var pid: pid_t = 0
        let result = posix_spawn(&pid, program, &actions, &attributes, argv, envp)
        guard result == 0 else { throw ScriptError.notStarted(reason(result)) }
        return pid
    }

    /// Looks without reaping it, so that its number stays taken.
    private static func hasExited(_ pid: pid_t) -> Bool {
        var info = siginfo_t()
        return waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT) == 0 && info.si_pid == pid
    }

    private static func closeIfOpen(_ fd: Int32) { if fd >= 0 { close(fd) } }
    private static func reason(_ code: Int32) -> String { String(cString: strerror(code)) }
}
