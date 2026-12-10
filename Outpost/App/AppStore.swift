import AppKit
import Darwin
import Observation
import Yams

@MainActor @Observable
final class AppStore {
    private(set) var projects: [Project] = []
    private(set) var other: [DevProcess] = []
    private(set) var containers: [Container] = []
    private(set) var colima: ColimaStatus?
    private(set) var colimaError: String?      // raw CLI output when status, start or stop fails
    private(set) var colimaBusy = false
    private(set) var config = Config()
    private(set) var configError: String?      // projects.yml does not parse; the last good config stays in use
    private(set) var keys = Keybindings()
    private(set) var keysError: String?        // keybindings.json does not parse; the last good keys stay in use
    private(set) var startError: String?       // what tmux or docker printed when the last start failed
    private(set) var starting: Set<Project.ID> = []
    private(set) var services: [BrewServices.Service] = []
    private(set) var servicesBusy: Set<String> = []   // the services with a start, stop or restart under way
    private(set) var servicesError: String?   // what brew printed when listing or changing a service failed
    private(set) var dockerDisk: [DiskUsage.Docker] = []
    private(set) var buildFolders: [DiskUsage.Folder] = []
    private(set) var measuring = false         // build folders are being found and measured
    private(set) var pruning: Set<String> = []   // the docker system df lines being pruned
    private(set) var storageError: String?     // docker system df, a prune or a move to the Trash failed
    private(set) var inventory: DockerInventory?    // nil until the Docker section shows more than containers
    private(set) var inventoryError: String?   // listing, or removing an image or a volume, failed
    private(set) var removing: Set<String> = []   // the images and volumes being removed
    private(set) var checks: [Health.Check] = []
    private(set) var update: UpdateState?      // a check, download or install under way, or an update waiting for the quit
    private(set) var updateError: String?      // the last update check or install failed
    private(set) var captureInstalled = CaptureHelper.installed
    private(set) var capturing = false         // the helper wrote a capture file in the last minute
    private(set) var captureBusy = false       // the helper is being installed or removed
    private(set) var networkError: String?     // installing or removing the helper failed
    private(set) var connections: [NetworkLog.Connection] = []
    private(set) var networkProcesses: [NetworkLog.Summary] = []
    private(set) var networkHosts: [NetworkLog.Summary] = []
    private(set) var networkFlags: [NetworkLog.Flag] = []
    private(set) var recentFlags = 0           // flags raised in the last 24 hours, the navigation's count
    var networkTab = NetworkTab.connections
    var networkRange = NetworkRange.day
    var networkSearch = ""
    var windowVisible = false                  // the scan slows down while only the menu bar shows
    var section = WindowSection.projects       // what the window shows; the menu and the popover can open Settings
    var editing: ProjectDraft?                 // the project editor shows while it is set

    private var staged: URL?                   // the next version's Outpost.app, put in place when Outpost quits
    private var processes: [DevProcess] = []
    private var stats: [String: (memoryBytes: UInt64, cpuPercent: Double)] = [:]
    private var brewOutdated: (checked: Date, names: [String]?)?   // brew outdated runs at most once a day
    private var windows: [Supervisor.Window] = []
    private var configModified: Date?
    private var keysModified: Date?
    private let networkLog = NetworkLog()
    private let scanner = ProcessScanner()
    private let supervisor = Supervisor()
    private let colimaService: ColimaService
    private let docker: DockerClient
    private let dockerSocket: String

    init() {
        configModified = ConfigStore.modified()
        var loaded = Config()
        do { loaded = try ConfigStore.load() } catch { configError = ConfigStore.describe(error) }
        config = loaded
        // The Colima profile is read once: changing it in projects.yml takes effect at the next launch.
        let profile = loaded.settings?.colimaProfile ?? "default"
        dockerSocket = NSHomeDirectory() + "/.colima/\(profile)/docker.sock"
        colimaService = ColimaService(profile: profile)
        docker = DockerClient(socketPath: dockerSocket)
        reloadKeys()
        // An update chosen for the next launch goes in place as Outpost quits, so the next open starts it.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.installStaged() }
        }
    }

    /// Keeps everything fresh until the calling task is cancelled.
    func run() async {
        async let scanning: Void = scanLoop()
        async let watching: Void = dockerLoop()
        async let measuring: Void = statsLoop()
        async let polling: Void = colimaLoop()
        async let reloading: Void = configLoop()
        async let updating: Void = updateLoop()
        async let listing: Void = servicesLoop()
        async let checking: Void = healthLoop()
        async let recording: Void = networkLoop()
        _ = await (scanning, watching, measuring, polling, reloading, updating, listing, checking, recording)
    }

    /// Reads the capture helper's files every 10 seconds, window or not, so they never pile up.
    private func networkLoop() async {
        // The tests run inside the app, which must not read and delete the real capture files.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        while !Task.isCancelled {
            await networkLog.ingest()
            captureInstalled = CaptureHelper.installed
            capturing = CaptureHelper.capturing
            recentFlags = await networkLog.flags(since: .now.addingTimeInterval(-86_400), matching: "").count
            if windowVisible, section == .network { await refreshNetwork() }
            try? await Task.sleep(for: .seconds(10))
        }
    }

    /// The shown Network list, for the chosen range and search.
    func refreshNetwork() async {
        let since = Date.now.addingTimeInterval(-networkRange.seconds)
        let search = networkSearch.trimmingCharacters(in: .whitespaces)
        switch networkTab {
        case .connections: connections = await networkLog.connections(since: since, matching: search)
        case .processes: networkProcesses = await networkLog.processes(since: since, matching: search)
        case .hosts: networkHosts = await networkLog.hosts(since: since, matching: search)
        case .flags: networkFlags = await networkLog.flags(since: since, matching: search)
        }
    }

    /// Installs or removes the capture helper. macOS asks for an administrator's password either way.
    func toggleCaptureHelper() {
        let installing = !captureInstalled
        if !installing, !alert("Remove the capture helper?", "Outpost stops recording connections. What it recorded stays for 90 days.",
                               buttons: ["Remove", "Cancel"]) { return }
        captureBusy = true
        Task {
            do {
                if installing { try await CaptureHelper.install() } else { try await CaptureHelper.remove() }
                networkError = nil
            } catch {
                networkError = error.localizedDescription
            }
            captureInstalled = CaptureHelper.installed
            captureBusy = false
        }
    }

    /// Runs the health checks every 30 seconds while the window is open: they start five tools, a login shell in
    /// each project folder that asks for a Node version, and brew once a day.
    private func healthLoop() async {
        while !Task.isCancelled {
            if windowVisible { await refreshHealth() }
            try? await Task.sleep(for: .seconds(windowVisible ? 30 : 2))
        }
    }

    func refreshHealth() async {
        typealias Check = Health.Check
        // Four names and a count of the rest, when there are more than five.
        func list(_ names: [String]) -> String {
            names.count > 5 ? names.prefix(4).joined(separator: ", ") + " and \(names.count - 4) more" : names.joined(separator: ", ")
        }
        // Each configured project's root, and the folders its processes run in.
        let places = (config.projects ?? [:]).flatMap { name, project in
            let root = project.root.path
            let folders = Set([root] + (project.processes ?? [:]).values.compactMap { $0.cwd.map { project.root.appendingPathComponent($0).standardizedFileURL.path } })
            return folders.map { folder in
                let url = URL(fileURLWithPath: folder, isDirectory: true)
                return (project: name, folder: url, prefix: folder == root ? "" : String(folder.dropFirst(root.count + 1)) + "/", node: Health.nodeWanted(in: url))
            }
        }.sorted { ($0.project, $0.prefix) < ($1.project, $1.prefix) }
        async let nodes = Health.nodes(in: places.filter { !$0.node.isEmpty }.map(\.folder))
        let brewDue = brewOutdated.map { $0.checked.timeIntervalSinceNow < -86_400 } ?? true
        async let outdated = brewDue ? Health.outdated() : nil
        async let tmux = Health.version(["tmux", "-V"])
        async let compose = Health.version(["docker", "compose", "version", "--short"])
        async let colimaVersion = Health.version(["colima", "version"])
        async let cloudflared = Health.version(["cloudflared", "--version"])
        async let engine = Health.version(["docker", "info", "--format", "{{.ServerVersion}}"], environment: ["DOCKER_HOST": "unix://" + dockerSocket])
        if colima == nil, colimaError == nil { await refreshColima() }   // the first check can come before the Colima loop's

        var found = [
            await tmux.map { Check(name: "tmux", level: .ok, detail: $0) }
                ?? Check(name: "tmux", level: .failing, detail: "Not found. Start runs a project's processes in tmux.", fix: "brew install tmux"),
            await compose.map { Check(name: "Docker Compose", level: .ok, detail: "Compose \($0)") }
                ?? Check(name: "Docker Compose", level: .warning, detail: "Not found. Start needs it for a project's Docker services.", fix: "brew install docker docker-compose"),
        ]
        if await colimaVersion == nil {
            found.append(Check(name: "Colima", level: .warning, detail: "Not found. Outpost runs Docker in Colima.", fix: "brew install colima"))
        } else if let colima, colima.running {
            found.append(Check(name: "Colima", level: .ok, detail: "Running, profile \(colima.profile)"))
        } else if let colimaError {
            found.append(Check(name: "Colima", level: .failing, detail: colimaError))
        } else {
            found.append(Check(name: "Colima", level: .warning, detail: "Stopped. The Colima button starts it."))
        }
        if let version = await engine {
            found.append(Check(name: "Docker", level: .ok, detail: "Docker \(version) answers"))
        } else {
            found.append(colima?.running == true
                ? Check(name: "Docker", level: .failing, detail: "Colima runs, but Docker does not answer on \(dockerSocket).")
                : Check(name: "Docker", level: .off, detail: "Waits for Colima."))
        }
        found.append(await cloudflared.map { Check(name: "cloudflared", level: .ok, detail: $0) }
            ?? Check(name: "cloudflared", level: .off, detail: "Not installed. Only needed to list tunnels.", fix: "brew install cloudflared"))

        if let configError {
            found.append(Check(name: "projects.yml", level: .failing, detail: "Does not parse: \(configError). Outpost uses the last good version."))
        } else if ConfigStore.modified() == nil {
            found.append(Check(name: "projects.yml", level: .off, detail: "Not created yet. A project gets a Start button from an entry in it."))
        } else {
            found.append(Check(name: "projects.yml", level: .ok, detail: config.projects?.count == 1 ? "1 project" : "\(config.projects?.count ?? 0) projects"))
        }

        let memory = Health.memory()
        let swap = Int64(memory.swapUsed).formatted(.byteCount(style: .memory))
        let memoryCheck = switch memory.pressure {
        case ...1: Check(name: "Memory", level: .ok, detail: "Normal pressure, \(swap) of swap in use")
        case 2: Check(name: "Memory", level: .warning, detail: "High pressure, \(swap) of swap in use. Quitting what you do not need frees it.")
        default: Check(name: "Memory", level: .failing, detail: "Critical pressure, \(swap) of swap in use. Quitting what you do not need frees it.")
        }
        found.append(memoryCheck)

        if let disk = Health.freeDisk() {
            let free = "\(disk.available.formatted(.byteCount(style: .file))) free of \(disk.total.formatted(.byteCount(style: .file)))"
            found.append(disk.available < 10_000_000_000 ? Check(name: "Disk", level: .failing, detail: free + ". The Storage section shows what can go.")
                : disk.available * 100 < disk.total * 15 ? Check(name: "Disk", level: .warning, detail: free + ". The Storage section shows what can go.")
                : Check(name: "Disk", level: .ok, detail: free))
        }

        // A stopped project's ports, from its env and its Compose file, that something else holds now.
        var conflicts: [Check] = []
        for project in projects where project.state == .stopped {
            guard let config = project.config else { continue }
            var wanted = Health.envPorts(config.env)
            if let docker = config.docker, let yaml = try? String(contentsOf: project.id.appendingPathComponent(docker.compose), encoding: .utf8) {
                wanted += Health.composePorts(yaml, services: docker.services)
            }
            for port in Set(wanted).sorted() {
                guard let holder = portRows.first(where: { $0.port == port }) else { continue }
                conflicts.append(Check(name: "Port \(port)", level: .warning, detail: "\(project.name) needs it, and \(holder.name) (\(holder.project)) holds it."))
            }
        }
        found += conflicts.isEmpty ? [Check(name: "Ports", level: .ok, detail: "No stopped project's port is taken.")] : conflicts

        // A Node version a project's files ask for that a login shell there does not run. A range Health cannot read is skipped.
        let running = await nodes
        var versions: [Check] = []
        for place in places where !place.node.isEmpty {
            guard let node = running[place.folder] else {
                let files = place.node.map { place.prefix + $0.file }.joined(separator: ", ")
                versions.append(Check(name: "Node", level: .warning, detail: "\(place.project) asks for Node in \(files), and a login shell there finds none."))
                continue
            }
            for wanted in place.node where Health.satisfies(node, wanted.range) == false {
                let active = node.map(String.init).joined(separator: ".")
                versions.append(Check(name: "Node", level: .warning, detail: "\(place.project) asks for Node \(wanted.range) in \(place.prefix)\(wanted.file), and a login shell there runs \(active)."))
            }
        }
        found += !versions.isEmpty ? versions
            : places.contains { !$0.node.isEmpty } ? [Check(name: "Node", level: .ok, detail: "Each project runs the Node version it asks for.")]
            : [Check(name: "Node", level: .off, detail: "No project in projects.yml asks for a Node version.")]

        // The keys .env.example lists that neither .env nor .env.local sets. Only names are read out, never values.
        let examples = places.compactMap { place in
            (try? String(contentsOf: place.folder.appendingPathComponent(".env.example"), encoding: .utf8)).map { (place, $0) }
        }
        var drift: [Check] = []
        for (place, example) in examples {
            let local = [".env", ".env.local"].compactMap { try? String(contentsOf: place.folder.appendingPathComponent($0), encoding: .utf8) }
            let missing = Health.envKeys(example).subtracting(local.flatMap(Health.envKeys)).sorted()
            if local.isEmpty {
                let folder = (place.folder.path as NSString).abbreviatingWithTildeInPath
                drift.append(Check(name: ".env", level: .warning, detail: "\(place.project) has \(place.prefix).env.example but no .env.",
                                   fix: "cp \(folder)/.env.example \(folder)/.env"))
            } else if !missing.isEmpty {
                drift.append(Check(name: ".env", level: .warning, detail: "\(place.project)'s \(place.prefix).env lacks \(list(missing)), which .env.example lists."))
            }
        }
        found += !drift.isEmpty ? drift
            : !examples.isEmpty ? [Check(name: ".env", level: .ok, detail: "Each project's .env has the keys its .env.example lists.")]
            : [Check(name: ".env", level: .off, detail: "No project in projects.yml has a .env.example.")]

        // Outdated packages are listed, never warned about.
        if brewDue { brewOutdated = (.now, await outdated) }
        if let names = brewOutdated?.names {
            found.append(names.isEmpty ? Check(name: "Homebrew", level: .ok, detail: "Every package is up to date.")
                : Check(name: "Homebrew", level: .ok, detail: "\(names.count == 1 ? "1 package has" : "\(names.count) packages have") a newer version: \(list(names)).", fix: "brew upgrade"))
        } else {
            found.append(Check(name: "Homebrew", level: .off, detail: "brew outdated did not run. The Services section needs Homebrew too."))
        }
        checks = found
    }

    /// Lists Homebrew's services every 10 seconds while the window is open: brew takes about a second.
    private func servicesLoop() async {
        while !Task.isCancelled {
            if windowVisible { await refreshServices() }
            try? await Task.sleep(for: .seconds(windowVisible ? 10 : 2))
        }
    }

    private func refreshServices() async {
        do {
            services = try await BrewServices.list()
            servicesError = nil
        } catch {
            servicesError = error.localizedDescription
        }
    }

    func perform(_ action: ContainerAction, on service: BrewServices.Service) {
        // Stopping the colima service stops the VM, as the Colima button does, so it asks the same way.
        if service.name == "colima", action != .start, config.settings?.confirmColimaStop ?? true,
           !alert("Stop Colima?", "Every container stops with it.", buttons: ["Stop Colima", "Cancel"]) { return }
        guard servicesBusy.insert(service.name).inserted else { return }
        Task {
            var failure: String?
            do { try await BrewServices.perform(action, on: service.name) } catch { failure = "\(service.name): \(error.localizedDescription)" }
            await refreshServices()
            if let failure { servicesError = failure }   // shown until the next listing
            servicesBusy.remove(service.name)
        }
    }

    /// Docker's disk use, and the build folders when they have not been measured yet.
    func refreshStorage() async {
        if buildFolders.isEmpty { measureBuildFolders() }
        do {
            dockerDisk = try await DiskUsage.docker(socket: dockerSocket)
            storageError = nil
        } catch {
            storageError = error.localizedDescription
        }
    }

    /// Finds the build folders in the code folders, then measures them one by one: a node_modules takes about a second.
    func measureBuildFolders() {
        guard !measuring else { return }
        measuring = true
        let codeDirs = codeDirs
        Task {
            var found: [DiskUsage.Folder] = []
            let repositories = await Task.detached { DiskUsage.repositories(in: codeDirs) }.value
            for repository in repositories { found += await DiskUsage.folders(in: repository) }
            buildFolders = found
            for folder in found {
                let bytes = await DiskUsage.size(of: folder.url)
                if let index = buildFolders.firstIndex(where: { $0.id == folder.id }) { buildFolders[index].bytes = bytes }
            }
            measuring = false
        }
    }

    func prune(_ line: DiskUsage.Docker) {
        let effect = switch line.type {
        case "Images": "Removes every image no container uses. A project downloads its images again when it starts."
        case "Containers": "Removes every stopped container. A project's Start creates its containers again."
        case "Local Volumes": "Deletes every volume no container uses, and the data in it, such as the database of a project whose containers were removed. This cannot be undone."
        default: "Removes Docker's build cache. The next image build takes longer."
        }
        guard alert("Prune \(line.type.lowercased())?", "\(effect)\n\nFrees \(line.reclaimable).", buttons: ["Prune", "Cancel"]),
              pruning.insert(line.type).inserted else { return }
        Task {
            var failure: String?
            do { try await DiskUsage.prune(line.type, socket: dockerSocket) } catch { failure = error.localizedDescription }
            await refreshStorage()
            if let failure { storageError = failure }   // shown until the next refresh
            pruning.remove(line.type)
        }
    }

    func refreshInventory() async {
        do {
            inventory = try await docker.inventory()
            inventoryError = nil
        } catch is CancellationError {   // the tab changed or the window closed mid-request
        } catch {
            inventoryError = error.localizedDescription
        }
    }

    /// Removes the tag, and the image with its last tag, as `docker image rm` does.
    func remove(_ image: DockerInventory.Image) {
        remove(image.id, ["image", "rm", image.id])
    }

    func remove(_ volume: DockerInventory.Volume) {
        let frees = volume.size.map { "\n\nFrees \($0.formatted(.byteCount(style: .file)))." } ?? ""
        guard alert("Remove volume \(volume.anonymous ? String(volume.name.prefix(12)) : volume.name)?",
                    "Deletes the data in it, such as a project's database. This cannot be undone.\(frees)",
                    buttons: ["Remove", "Cancel"]) else { return }
        remove(volume.name, ["volume", "rm", volume.name])
    }

    /// Removes the volumes ticked in the Volumes list, in one `docker volume rm`.
    func prune(_ volumes: [DockerInventory.Volume]) {
        let bytes = volumes.compactMap(\.size).reduce(0, +)
        guard alert("Prune \(volumes.count) \(volumes.count == 1 ? "volume" : "volumes")?",
                    "Deletes the data in them. This cannot be undone.\n\nFrees \(bytes.formatted(.byteCount(style: .file))).",
                    buttons: ["Prune", "Cancel"]) else { return }
        remove(volumes.map(\.name), ["volume", "rm"] + volumes.map(\.name))
    }

    private func remove(_ id: String, _ command: [String]) {
        remove([id], command)
    }

    private func remove(_ ids: [String], _ command: [String]) {
        guard removing.isDisjoint(with: ids) else { return }
        removing.formUnion(ids)
        Task {
            var failure: String?
            do { try await Tool.check(["docker"] + command, environment: ["DOCKER_HOST": "unix://" + dockerSocket]) } catch { failure = error.localizedDescription }
            await refreshInventory()
            if let failure { inventoryError = failure }   // shown until the next refresh
            removing.subtract(ids)
        }
    }

    func moveToTrash(_ folder: DiskUsage.Folder) {
        do {
            try FileManager.default.trashItem(at: folder.url, resultingItemURL: nil)
            buildFolders.removeAll { $0.id == folder.id }
        } catch {
            storageError = "\(folder.url.path): \(error.localizedDescription)"
        }
    }

    /// A process and every process under it: a Homebrew service's wrapper starts the process that holds its port.
    func processTree(of pid: pid_t) -> [DevProcess] {
        var tree = processes.filter { $0.id == pid }
        var index = 0
        while index < tree.count {
            tree += processes.filter { $0.parent == tree[index].id }
            index += 1
        }
        return tree
    }

    private func updateLoop() async {
        try? await Task.sleep(for: .seconds(60))   // at login the network may not be up yet
        while !Task.isCancelled {
            if config.settings?.autoUpdate ?? true { checkForUpdates(asking: false) }
            try? await Task.sleep(for: .seconds(6 * 3600))
        }
    }

    enum UpdateState: Equatable {
        case checking
        case downloading(version: String, received: Int64, total: Int64?)
        case installing(version: String)
        case ready(version: String)   // downloaded and unpacked; it goes in place when Outpost quits
    }

    /// A check, download or install is under way.
    var updating: Bool {
        guard let update else { return false }
        if case .ready = update { return false }
        return true
    }

    /// Looks for a newer release, downloads it, then installs it and relaunches, or keeps it for the next launch.
    /// Asking, it reports what it found and lets the user pick when it installs; the timed check installs at once.
    func checkForUpdates(asking: Bool = true) {
        guard update == nil else { return }
        update = .checking
        Task {
            do {
                guard let release = try await Updater.newest(), Updater.isNewer(release.version, than: Updater.currentVersion) else {
                    update = nil
                    updateError = nil
                    if asking { _ = alert("Outpost is up to date", "Version \(Updater.currentVersion) is the newest release.", buttons: ["OK"]) }
                    return
                }
                var now = true
                if asking {
                    switch choice("Outpost \(release.version) is available",
                                  "You have \(Updater.currentVersion). Update Now relaunches Outpost once it is downloaded; started projects keep running. On Next Launch installs it when you quit Outpost.",
                                  buttons: ["Update Now", "On Next Launch", "Later"]) {
                    case 0: now = true
                    case 1: now = false
                    default: update = nil; return
                    }
                }
                let version = release.version, app = Bundle.main.bundleURL
                update = .downloading(version: version, received: 0, total: nil)
                let dmg = try await Updater.download(release, beside: app) { received, total in
                    guard case .downloading = self.update else { return }   // a last poll can land after the download ends
                    self.update = .downloading(version: version, received: received, total: total)
                }
                update = .installing(version: version)
                let unpacked = try await Updater.unpack(dmg, holding: release)
                if now {
                    try Updater.replace(app, with: unpacked)
                    try Updater.relaunch(app, inBackground: !asking)
                    NSApp.terminate(nil)
                } else {
                    staged = unpacked
                    update = .ready(version: version)
                }
                updateError = nil
            } catch {
                update = nil
                updateError = error.localizedDescription
                if asking { _ = alert("Outpost could not update", error.localizedDescription, buttons: ["OK"]) }
            }
        }
    }

    /// Installs the update kept for the next launch now, and relaunches.
    func relaunchToUpdate() {
        guard let unpacked = staged else { return }
        do {
            staged = nil
            try Updater.replace(Bundle.main.bundleURL, with: unpacked)
            try Updater.relaunch(Bundle.main.bundleURL, inBackground: false)
            NSApp.terminate(nil)
        } catch {
            update = nil
            updateError = error.localizedDescription
        }
    }

    private func installStaged() {
        guard let unpacked = staged else { return }
        staged = nil
        try? Updater.replace(Bundle.main.bundleURL, with: unpacked)
    }

    /// True when the first button is chosen.
    private func alert(_ title: String, _ text: String, buttons: [String]) -> Bool {
        choice(title, text, buttons: buttons) == 0
    }

    /// The index of the button chosen.
    private func choice(_ title: String, _ text: String, buttons: [String]) -> Int {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        for button in buttons { alert.addButton(withTitle: button) }
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }

    /// Reloads projects.yml when it is saved.
    private func configLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            if Keybindings.modified() != keysModified { reloadKeys() }
            let modified = ConfigStore.modified()
            guard modified != configModified else { continue }
            configModified = modified
            do {
                config = try ConfigStore.load()
                configError = nil
                await remap()
            } catch {
                configError = ConfigStore.describe(error)
            }
        }
    }

    private func reloadKeys() {
        keysModified = Keybindings.modified()
        do {
            keys = try Keybindings.load()
            keysError = nil
        } catch {
            keysError = "not a JSON object of names and keys"
        }
    }

    /// Opens keybindings.json in the default app, written with the defaults first when it does not exist.
    func editKeys() {
        if !FileManager.default.fileExists(atPath: Keybindings.url.path) {
            try? FileManager.default.createDirectory(at: Keybindings.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Keybindings.template.write(to: Keybindings.url)
        }
        NSWorkspace.shared.open(Keybindings.url)
    }

    private func scanLoop() async {
        while !Task.isCancelled {
            processes = await scanner.scan()
            windows = await supervisor.windows()
            let (supervisor, supervised) = (supervisor, windows)
            let cap = UInt64(max(1, config.settings?.logCapMB ?? 10)) << 20
            await Task.detached { supervisor.trimLogs(of: supervised, cap: cap) }.value
            await remap()
            try? await Task.sleep(for: .seconds(windowVisible ? 2 : 5))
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

    /// Without settings.code_dirs, any repo in the home folder counts.
    private var codeDirs: [URL] {
        config.settings?.codeDirs?.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).standardizedFileURL }
            ?? [FileManager.default.homeDirectoryForCurrentUser]
    }

    private func remap() async {
        let (processes, containers, windows, configured, codeDirs) = (processes, containers, windows, config.projects ?? [:], codeDirs)
        (projects, other) = await Task.detached {
            ProjectMapper.map(processes, containers: containers, codeDirs: codeDirs, config: configured, windows: windows)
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

    /// Starts the configured processes that are not up yet, then the project's Docker services.
    func start(_ project: Project) {
        guard let config = project.config, starting.insert(project.id).inserted else { return }
        startError = nil
        let up = Set(project.processes.compactMap(\.window?.name))
        Task {
            do {
                for (name, spec) in (config.processes ?? [:]).sorted(by: { $0.key < $1.key }) where !up.contains(name) {
                    try await supervisor.start(name, command: spec.cmd, in: spec.cwd.map { URL(fileURLWithPath: $0, relativeTo: project.id) } ?? project.id,
                                               environment: config.env ?? [:], project: project.name)
                }
                if let docker = config.docker {
                    try await Tool.check(["docker", "compose", "-f", docker.compose, "up", "-d"] + (docker.services ?? []),
                                         in: project.id, environment: ["DOCKER_HOST": "unix://" + dockerSocket])
                }
            } catch {
                startError = "\(project.name): \(error.localizedDescription)"
            }
            starting.remove(project.id)
        }
    }

    /// Ctrl-C in its tmux window, for a process Outpost started.
    func stop(_ process: DevProcess) {
        guard let window = process.window else { return }
        Task { await supervisor.stop(window) }
    }

    /// Stops a supervised process and starts it again from its entry in projects.yml.
    func restart(_ process: DevProcess, in project: Project) {
        guard let window = process.window, let spec = project.config?.processes?[window.name] else { return }
        Task {
            await supervisor.stop(window)
            do {
                try await supervisor.start(window.name, command: spec.cmd, in: spec.cwd.map { URL(fileURLWithPath: $0, relativeTo: project.id) } ?? project.id,
                                           environment: project.config?.env ?? [:], project: project.name)
            } catch {
                startError = "\(project.name): \(error.localizedDescription)"
            }
        }
    }

    func containerLog(_ id: String, since: Int) async -> String? {
        try? await docker.logs(id, since: since)
    }

    func externalLog(_ pid: pid_t) async -> ExternalLog.Source { await ExternalLog.find(pid) }

    func paneLog(socket: String, pane: String) async -> String? { await ExternalLog.capture(socket: socket, pane: pane) }

    func stopAll(_ project: Project) {
        let processes = stoppableProcesses(of: project)
        for process in processes { stop(process) }
        kill(processes.filter { $0.window == nil }.map(\.id))
        for container in stoppableContainers(of: project) { perform(.stop, on: container) }
    }

    /// Every process of the project, or only the ones Outpost started when settings.stop_all is supervised.
    func stoppableProcesses(of project: Project) -> [DevProcess] {
        config.settings?.stopAll == "supervised" ? project.processes.filter { $0.window != nil } : project.processes
    }

    /// The project's running containers, minus the services another running project names in its config.
    func stoppableContainers(of project: Project) -> [Container] {
        let claims = projects.filter { $0.id != project.id && $0.state != .stopped }.compactMap { other in
            other.config?.docker.map { (directory: other.id.appendingPathComponent($0.compose).standardizedFileURL.deletingLastPathComponent().path, services: $0.services) }
        }
        return project.containers.filter { container in
            container.isRunning && !claims.contains {
                $0.directory == container.workingDir?.standardizedFileURL.path && ($0.services?.contains(container.service ?? "") ?? true)
            }
        }
    }

    /// Whether projects.yml already has this observed process's command.
    func isAdopted(_ process: DevProcess, in project: Project) -> Bool {
        project.config?.processes?.values.contains { $0.cmd == process.command } ?? false
    }

    /// Writes an observed process into projects.yml, so the project can be started from Outpost next time.
    func adopt(_ process: DevProcess, in project: Project) {
        let root = project.id.path
        var cwd = process.cwd?.path
        if cwd == root { cwd = nil } else if let path = cwd, path.hasPrefix(root + "/") { cwd = String(path.dropFirst(root.count + 1)) }
        do {
            let yaml = (try? String(contentsOf: ConfigStore.url, encoding: .utf8)) ?? ""
            let updated = try ConfigStore.adding(process: process.name, cmd: process.command, cwd: cwd, to: project.name,
                                                 at: (root as NSString).abbreviatingWithTildeInPath, in: yaml)
            try FileManager.default.createDirectory(at: ConfigStore.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try updated.write(to: ConfigStore.url, atomically: true, encoding: .utf8)   // the config loop reloads it
        } catch {
            startError = "projects.yml: \(ConfigStore.describe(error))"
        }
    }

    /// Changes one key under settings in projects.yml, or removes it when the value is nil.
    func set(_ key: String, to value: (any NodeRepresentable)?) {
        do {
            let yaml = (try? String(contentsOf: ConfigStore.url, encoding: .utf8)) ?? ""
            let updated = try ConfigStore.setting(key, to: value?.represented(), in: yaml)
            try FileManager.default.createDirectory(at: ConfigStore.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try updated.write(to: ConfigStore.url, atomically: true, encoding: .utf8)
            // Loaded here, not by the config loop a second later, so the control that changed it does not jump back.
            config = try ConfigStore.parse(updated)
            configModified = ConfigStore.modified()
            Task { await remap() }
        } catch {
            startError = "projects.yml: \(ConfigStore.describe(error))"
        }
    }

    /// Writes the editor's project into projects.yml, under its new name when it was renamed. Returns what failed.
    func save(_ draft: ProjectDraft) -> String? {
        let failed = writeProject(draft.name.trimmingCharacters(in: .whitespaces), to: draft.node, renaming: draft.original)
        if failed == nil { editing = nil }
        return failed
    }

    /// Takes a project out of projects.yml after asking. Its folder, and whatever it runs, stay.
    func remove(project name: String) -> String? {
        guard alert("Remove \(name) from Outpost?", "Its entry in projects.yml is deleted. The folder stays, and anything it runs keeps running.",
                    buttons: ["Remove", "Cancel"]) else { return nil }
        let failed = writeProject(name, to: nil)
        if failed == nil { editing = nil }
        return failed
    }

    private func writeProject(_ name: String, to entry: Node?, renaming old: String? = nil) -> String? {
        do {
            let yaml = (try? String(contentsOf: ConfigStore.url, encoding: .utf8)) ?? ""
            let updated = try ConfigStore.project(name, to: entry, renaming: old == name ? nil : old, in: yaml)
            try FileManager.default.createDirectory(at: ConfigStore.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try updated.write(to: ConfigStore.url, atomically: true, encoding: .utf8)
            // Loaded here, like `set`, so the list shows the change as the editor closes.
            config = try ConfigStore.parse(updated)
            configModified = ConfigStore.modified()
            Task { await remap() }
            return nil
        } catch {
            return "projects.yml: \(ConfigStore.describe(error))"
        }
    }

    /// Opens the project folder in the app named by settings.terminal, or in Terminal.
    func openInTerminal(_ project: Project) {
        let terminal = config.settings?.terminal ?? "Terminal"
        Task {
            do { try await Tool.check(["open", "-a", terminal, project.id.path]) } catch { startError = "\(terminal): \(error.localizedDescription)" }
        }
    }

    func openInEditor(_ project: Project) {
        let editor = config.settings?.editor ?? "code"
        Task {
            do { try await Tool.check([editor, project.id.path]) } catch { startError = "\(editor): \(error.localizedDescription)" }
        }
    }

    func toggleColima() {
        guard let colima, !colimaBusy else { return }
        if colima.running, config.settings?.confirmColimaStop ?? true {
            // An alert, not a dialog on a view: the button is in the window, the Docker page and the popover.
            let alert = NSAlert()
            alert.messageText = "Stop Colima?"
            alert.informativeText = "Every container stops with it."
            alert.addButton(withTitle: "Stop Colima")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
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
