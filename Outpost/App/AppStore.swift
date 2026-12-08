import Darwin
import Foundation
import Observation

@MainActor @Observable
final class AppStore {
    private(set) var projects: [Project] = []
    private(set) var other: [DevProcess] = []

    /// Rescans every 2 seconds until the calling task is cancelled.
    func run() async {
        while !Task.isCancelled {
            (projects, other) = await Task.detached {
                // The home folder stands in for settings.code_dirs until projects.yml exists (milestone 4).
                ProjectMapper.map(ProcessScanner.scan(), codeDirs: [FileManager.default.homeDirectoryForCurrentUser])
            }.value
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// SIGTERM, then SIGKILL if the process is still there 2 seconds later.
    func kill(_ pid: pid_t) {
        Darwin.kill(pid, SIGTERM)
        Task {
            try? await Task.sleep(for: .seconds(2))
            Darwin.kill(pid, SIGKILL)
        }
    }
}
