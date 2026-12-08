import Darwin
import Foundation
import Observation

@MainActor @Observable
final class AppStore {
    private(set) var projects: [Project] = []
    private(set) var other: [DevProcess] = []
    private(set) var containers: [Container] = []
    private(set) var colima: ColimaStatus?
    private(set) var colimaError: String?      // raw CLI output when status, start or stop fails
    private(set) var colimaBusy = false

    private var processes: [DevProcess] = []
    private var stats: [String: (memoryBytes: UInt64, cpuPercent: Double)] = [:]
    private let scanner = ProcessScanner()
    // The default profile until projects.yml supplies settings.colima_profile (milestone 4).
    private let colimaService = ColimaService(profile: "default")
    private let docker = DockerClient(socketPath: NSHomeDirectory() + "/.colima/default/docker.sock")

    /// Keeps everything fresh until the calling task is cancelled.
    func run() async {
        async let scanning: Void = scanLoop()
        async let watching: Void = dockerLoop()
        async let measuring: Void = statsLoop()
        async let polling: Void = colimaLoop()
        _ = await (scanning, watching, measuring, polling)
    }

    private func scanLoop() async {
        while !Task.isCancelled {
            processes = await scanner.scan()
            await remap()
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// Lists containers, then again on every Docker event. Retries while the VM is down.
    private func dockerLoop() async {
        while !Task.isCancelled {
            do {
                try await refreshContainers()
                try await docker.watch { [weak self] in try? await self?.refreshContainers() }
            } catch {
                containers = []
                await remap()
            }
            try? await Task.sleep(for: .seconds(5))
        }
    }

    private func refreshContainers() async throws {
        containers = try await docker.containers().map(withStats)
        await remap()
    }

    private func statsLoop() async {
        while !Task.isCancelled {
            let running = containers.filter(\.isRunning).map(\.id)
            let docker = docker
            stats = await withTaskGroup(of: (String, (memoryBytes: UInt64, cpuPercent: Double)?).self) { group in
                for id in running { group.addTask { (id, try? await docker.stats(id)) } }
                var stats: [String: (memoryBytes: UInt64, cpuPercent: Double)] = [:]
                for await (id, sample) in group { stats[id] = sample }
                return stats
            }
            containers = containers.map(withStats)
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func withStats(_ container: Container) -> Container {
        var container = container
        container.memoryBytes = stats[container.id]?.memoryBytes
        container.cpuPercent = stats[container.id]?.cpuPercent
        return container
    }

    private func colimaLoop() async {
        while !Task.isCancelled {
            if !colimaBusy { await refreshColima() }
            try? await Task.sleep(for: .seconds(30))
        }
    }

    private func refreshColima() async {
        do {
            colima = try await colimaService.status()
            colimaError = nil
        } catch {
            colimaError = error.localizedDescription
        }
    }

    private func remap() async {
        let (processes, containers) = (processes, containers)
        (projects, other) = await Task.detached {
            // The home folder stands in for settings.code_dirs until projects.yml exists (milestone 4).
            ProjectMapper.map(processes, containers: containers, codeDirs: [FileManager.default.homeDirectoryForCurrentUser])
        }.value
    }

    /// SIGTERM, then SIGKILL for whatever is still there 2 seconds later.
    func kill(_ pids: [pid_t]) {
        for pid in pids { Darwin.kill(pid, SIGTERM) }
        Task {
            try? await Task.sleep(for: .seconds(2))
            for pid in pids { Darwin.kill(pid, SIGKILL) }
        }
    }

    func perform(_ action: ContainerAction, on container: Container) {
        Task { try? await docker.perform(action, on: container.id) }   // the event stream picks up the result
    }

    func stopAll(_ project: Project) {
        kill(project.processes.map(\.id))
        for container in project.containers where container.isRunning { perform(.stop, on: container) }
    }

    func toggleColima() {
        guard let colima, !colimaBusy else { return }
        colimaBusy = true
        Task {
            do {
                if colima.running { try await colimaService.stop() } else { try await colimaService.start() }
                await refreshColima()
            } catch {
                colimaError = error.localizedDescription
            }
            colimaBusy = false
        }
    }
}
