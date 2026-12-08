import Darwin
import Foundation

/// Lists the current user's processes with working directory, memory, CPU and listening TCP ports, through libproc.
actor ProcessScanner {
    // CPU is a rate: keep each PID's CPU time from the last scan and report the difference.
    private var previousCPU: [pid_t: UInt64] = [:]
    private var previousScan: UInt64 = 0

    private struct Sample {
        var process: DevProcess
        let sockets: [ListeningSocket]
        let cpuNanoseconds: UInt64
    }

    private struct ListeningSocket {
        let id: UInt64     // kernel socket identity, equal across processes that share the socket
        let port: UInt16
    }

    func scan() -> [DevProcess] {
        let uid = getuid()
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride)))
        let now = DispatchTime.now().uptimeNanoseconds
        let found = pids.prefix(max(count, 0)).compactMap { Self.sample($0, uid: uid) }

        let elapsed = previousScan == 0 ? 0 : now - previousScan
        let before = previousCPU
        previousScan = now
        previousCPU = Dictionary(uniqueKeysWithValues: found.map { ($0.process.id, $0.cpuNanoseconds) })

        // Forked workers share one listening socket. Its port goes to a single holder: one whose parent
        // does not hold it too, lowest PID first. Ten nginx workers then show as one row.
        var holders: [UInt64: [pid_t]] = [:]
        for sample in found {
            for socket in sample.sockets { holders[socket.id, default: []].append(sample.process.id) }
        }
        let parents = Dictionary(uniqueKeysWithValues: found.map { ($0.process.id, $0.process.parent) })
        return found.map { sample in
            var process = sample.process
            let owned = sample.sockets.filter { socket in
                let pids = holders[socket.id, default: []]
                return pids.filter { !pids.contains(parents[$0] ?? 0) }.min() == process.id
            }
            process.ports = Set(owned.map(\.port)).sorted()   // IPv4 and IPv6 sockets are still one port
            if elapsed > 0, let earlier = before[process.id], sample.cpuNanoseconds >= earlier {
                process.cpuPercent = Double(sample.cpuNanoseconds - earlier) / Double(elapsed) * 100
            }
            return process
        }
    }

    private static func sample(_ pid: pid_t, uid: uid_t) -> Sample? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_uid == uid else { return nil }

        var vnode = proc_vnodepathinfo()
        let vnodeSize = Int32(MemoryLayout<proc_vnodepathinfo>.stride)
        var cwd: URL?
        if proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &vnode, vnodeSize) == vnodeSize {
            cwd = URL(fileURLWithPath: string(vnode.pvi_cdir.vip_path), isDirectory: true)
        }

        var usage = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }

        var name = string(info.pbi_name)
        if name.isEmpty { name = string(info.pbi_comm) }
        let process = DevProcess(
            id: pid,
            parent: pid_t(info.pbi_ppid),
            name: name,
            command: command(pid) ?? name,
            cwd: cwd,
            ports: [],
            memoryBytes: usage.ri_phys_footprint,
            cpuPercent: 0,
            startedAt: Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec))
        )
        // rusage reports CPU time in Mach ticks, which are not nanoseconds on Apple silicon.
        let ticks = usage.ri_user_time + usage.ri_system_time
        return Sample(process: process, sockets: listeningSockets(pid),
                      cpuNanoseconds: ticks * UInt64(timebase.numer) / UInt64(timebase.denom))
    }

    private static let timebase: mach_timebase_info_data_t = {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return timebase
    }()

    /// The argument list, joined with spaces. KERN_PROCARGS2 is: argc, the executable path, NUL padding, the arguments.
    private static func command(_ pid: pid_t) -> String? {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return nil }
        let argc = Int(buffer.withUnsafeBytes { $0.load(as: Int32.self) })
        let arguments = buffer[4..<size].drop { $0 != 0 }.drop { $0 == 0 }
            .split(separator: 0, omittingEmptySubsequences: false).prefix(argc)
        let command = arguments.map { String(decoding: $0, as: UTF8.self) }.joined(separator: " ")
        return command.isEmpty ? nil : command
    }

    private static func listeningSockets(_ pid: pid_t) -> [ListeningSocket] {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return [] }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / stride)
        let used = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, bytes)

        var sockets: [ListeningSocket] = []
        for fd in fds.prefix(max(Int(used), 0) / stride) where fd.proc_fdtype == PROX_FDTYPE_SOCKET {
            var socket = socket_fdinfo()
            let socketSize = Int32(MemoryLayout<socket_fdinfo>.stride)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &socket, socketSize) == socketSize,
                  socket.psi.soi_kind == SOCKINFO_TCP,
                  socket.psi.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN else { continue }
            let port = socket.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport   // network byte order
            sockets.append(ListeningSocket(id: socket.psi.soi_so, port: UInt16(bigEndian: UInt16(truncatingIfNeeded: port))))
        }
        return sockets
    }

    /// A fixed-size C char array, imported as a tuple, to a String.
    private static func string<T>(_ chars: T) -> String {
        withUnsafeBytes(of: chars) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
