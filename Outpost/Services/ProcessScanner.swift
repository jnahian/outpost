import Darwin
import Foundation

/// Lists the current user's processes with working directory and listening TCP ports, through libproc.
enum ProcessScanner {
    static func scan() -> [DevProcess] {
        let uid = getuid()
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride)))
        let found = pids.prefix(max(count, 0)).compactMap { process($0, uid: uid) }

        // Forked workers share one listening socket. Its port goes to a single holder: one whose parent
        // does not hold it too, lowest PID first. Ten nginx workers then show as one row.
        var holders: [UInt64: [pid_t]] = [:]
        for (process, sockets) in found {
            for socket in sockets { holders[socket.id, default: []].append(process.id) }
        }
        let parents = Dictionary(uniqueKeysWithValues: found.map { ($0.process.id, $0.process.parent) })
        return found.map { process, sockets in
            var process = process
            let owned = sockets.filter { socket in
                let pids = holders[socket.id, default: []]
                return pids.filter { !pids.contains(parents[$0] ?? 0) }.min() == process.id
            }
            process.ports = Set(owned.map(\.port)).sorted()   // IPv4 and IPv6 sockets are still one port
            return process
        }
    }

    private static func process(_ pid: pid_t, uid: uid_t) -> (process: DevProcess, sockets: [ListeningSocket])? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_uid == uid else { return nil }

        var vnode = proc_vnodepathinfo()
        let vnodeSize = Int32(MemoryLayout<proc_vnodepathinfo>.stride)
        var cwd: URL?
        if proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &vnode, vnodeSize) == vnodeSize {
            cwd = URL(fileURLWithPath: string(vnode.pvi_cdir.vip_path), isDirectory: true)
        }

        let name = string(info.pbi_name)
        let process = DevProcess(
            id: pid,
            parent: pid_t(info.pbi_ppid),
            name: name.isEmpty ? string(info.pbi_comm) : name,
            cwd: cwd,
            ports: [],
            startedAt: Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec))
        )
        return (process, listeningSockets(pid))
    }

    private struct ListeningSocket {
        let id: UInt64     // kernel socket identity, equal across processes that share the socket
        let port: UInt16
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
