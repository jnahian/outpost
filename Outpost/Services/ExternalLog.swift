import Darwin
import Foundation

/// Finds where a process that Outpost did not start sends its output. macOS lets no other process read a
/// terminal or a pipe, so only a file, or a pane of the user's own tmux, can be shown.
enum ExternalLog {
    enum Source: Equatable, Sendable {
        case file(URL)
        case pane(socket: String, pane: String)   // a pane id (%N) on a tmux socket path
        case none(String)                          // why there is nothing to show
    }

    enum Descriptor: Equatable {
        case file(String), terminal(String), pipe, discarded, unknown
    }

    static func find(_ pid: pid_t) async -> Source {
        var pid = pid
        let pipe = Source.none("Its output goes into a pipe to another program, which Outpost cannot read.")
        // A program run by a wrapper (concurrently, turbo, npm) often writes into a pipe its parent reads.
        for _ in 0..<4 {
            let (stdout, stderr, logs) = descriptors(pid)
            var terminal: String?
            for descriptor in [stdout, stderr] {
                switch descriptor {
                case .file(let path): return .file(URL(fileURLWithPath: path))
                case .terminal(let path): terminal = terminal ?? path
                default: break
                }
            }
            if let terminal, let pane = await pane(of: terminal) { return pane }
            if let log = logs.first { return .file(URL(fileURLWithPath: log)) }
            if let terminal {
                return .none("Its output goes to a terminal window (\(terminal.replacingOccurrences(of: "/dev/", with: ""))), which Outpost cannot read. Send it to a file, or run it in tmux, to see it here.")
            }
            switch stdout {
            case .pipe where parent(of: pid) > 1: pid = parent(of: pid)
            case .pipe: return pipe
            case .discarded: return .none("Its output is discarded (/dev/null), and it has no log file open.")
            default: return .none("Outpost cannot tell where its output goes.")
            }
        }
        return pipe
    }

    /// The last 1,000 lines of a tmux pane, with their colours.
    static func capture(socket: String, pane: String) async -> String? {
        try? await Tool.check(["tmux", "-S", socket, "capture-pane", "-p", "-e", "-J", "-S", "-1000", "-t", pane],
                              environment: ["LC_CTYPE": "en_US.UTF-8"])
    }

    /// What to type in a terminal for the same output.
    static func command(for source: Source) -> String {
        switch source {
        case .file(let url): "tail -f \(url.path)"
        case .pane(let socket, let pane):
            URL(fileURLWithPath: socket).lastPathComponent == "default" ? "tmux attach -t \(pane)" : "tmux -S \(socket) attach -t \(pane)"
        case .none: ""
        }
    }

    /// The pane on any of the user's tmux servers whose terminal is `tty`. Outpost's own servers are left out.
    private static func pane(of tty: String) async -> Source? {
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMUX_TMPDIR"] ?? "/tmp")
            .appendingPathComponent("tmux-\(getuid())")
        let sockets = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in sockets where !name.hasPrefix("outpost") {
            let socket = directory.appendingPathComponent(name).path
            guard let output = try? await Tool.check(["tmux", "-S", socket, "list-panes", "-a", "-F", "#{pane_tty}\t#{pane_id}"],
                                                     environment: ["LC_CTYPE": "en_US.UTF-8"]),
                  let pane = paneID(of: tty, in: output) else { continue }
            return .pane(socket: socket, pane: pane)
        }
        return nil
    }

    /// Reads `list-panes -F '#{pane_tty}\t#{pane_id}'`.
    static func paneID(of tty: String, in output: String) -> String? {
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: "\t")
            if fields.count == 2, fields[0] == tty { return String(fields[1]) }
        }
        return nil
    }

    /// Where descriptors 1 and 2 point, and the .log files the process has open for writing.
    static func descriptors(_ pid: pid_t) -> (stdout: Descriptor, stderr: Descriptor, logs: [String]) {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return (.unknown, .unknown, []) }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / stride)
        let used = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, bytes)

        var (stdout, stderr) = (Descriptor.unknown, Descriptor.unknown)
        var logs: [String] = []
        for fd in fds.prefix(max(Int(used), 0) / stride) {
            var descriptor = Descriptor.unknown
            if fd.proc_fdtype == PROX_FDTYPE_PIPE {
                descriptor = .pipe
            } else if fd.proc_fdtype == PROX_FDTYPE_VNODE {
                var info = vnode_fdinfowithpath()
                let size = Int32(MemoryLayout<vnode_fdinfowithpath>.stride)
                guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, size) == size else { continue }
                let path = withUnsafeBytes(of: info.pvip.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
                let kind = info.pvip.vip_vi.vi_stat.vst_mode & S_IFMT
                let writable = info.pfi.fi_openflags & 0x2 != 0   // FWRITE: the kernel reports the file's F-flags, not open(2)'s
                descriptor = path == "/dev/null" ? .discarded
                    : kind == S_IFREG ? .file(path)
                    : kind == S_IFCHR && path.hasPrefix("/dev/tty") ? .terminal(path)
                    : .unknown
                if fd.proc_fd > 2, writable, kind == S_IFREG, path.hasSuffix(".log") { logs.append(path) }
            }
            if fd.proc_fd == 1 { stdout = descriptor } else if fd.proc_fd == 2 { stderr = descriptor }
        }
        return (stdout, stderr, logs)
    }

    private static func parent(of pid: pid_t) -> pid_t {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? pid_t(info.pbi_ppid) : 0
    }
}
