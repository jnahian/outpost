import Foundation

/// The disk dev work fills: Docker's images, containers, volumes and build cache, and the build folders in
/// each repository.
enum DiskUsage {
    /// One line of `docker system df`, with Docker's own formatting of the sizes.
    struct Docker: Decodable, Sendable, Identifiable {
        let type: String          // Images, Containers, Local Volumes, Build Cache
        let totalCount: String
        let active: String
        let size: String
        let reclaimable: String

        var id: String { type }

        enum CodingKeys: String, CodingKey {
            case type = "Type", totalCount = "TotalCount", active = "Active", size = "Size", reclaimable = "Reclaimable"
        }
    }

    /// A git-ignored folder that an install or a build puts back.
    struct Folder: Sendable, Identifiable {
        let repository: URL
        let url: URL
        let modified: Date?
        var bytes: UInt64?        // nil until measured

        var id: URL { url }
    }

    private static let folderNames: Set<String> = ["node_modules", "vendor", ".next", ".nuxt", ".svelte-kit", ".turbo", ".parcel-cache",
                                                   "dist", "build", "out", "target", "coverage", ".venv", "Pods"]

    static func docker(socket: String) async throws -> [Docker] {
        try parseDocker(try await Tool.check(["docker", "system", "df", "--format", "{{json .}}"], environment: ["DOCKER_HOST": "unix://" + socket]))
    }

    static func parseDocker(_ output: String) throws -> [Docker] {
        try output.split(separator: "\n").map { try JSONDecoder().decode(Docker.self, from: Data($0.utf8)) }
    }

    /// Removes what no container uses, of one `docker system df` line's type.
    static func prune(_ type: String, socket: String) async throws {
        let command = switch type {
        case "Images": ["image", "prune", "--all"]
        case "Containers": ["container", "prune"]
        case "Local Volumes": ["volume", "prune", "--all"]
        default: ["builder", "prune", "--all"]
        }
        try await Tool.check(["docker"] + command + ["--force"], environment: ["DOCKER_HOST": "unix://" + socket])
    }

    /// The git repositories in the code folders, three levels down at most.
    static func repositories(in folders: [URL]) -> [URL] {
        var found: [URL] = []
        for folder in folders {
            if FileManager.default.fileExists(atPath: folder.appendingPathComponent(".git").path) {
                found.append(folder)
                continue
            }
            guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in walk where (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                if FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) {
                    found.append(url)
                    walk.skipDescendants()
                } else if walk.level >= 3 || ["Library", "node_modules"].contains(url.lastPathComponent) {
                    walk.skipDescendants()
                }
            }
        }
        return found
    }

    static func folders(in repository: URL) async -> [Folder] {
        let listed = (try? await Tool.check(["git", "-C", repository.path, "ls-files", "--others", "--ignored", "--exclude-standard", "--directory"])) ?? ""
        return buildFolders(in: listed).map { path in
            let url = repository.appendingPathComponent(path, isDirectory: true)
            return Folder(repository: repository, url: url, modified: try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        }
    }

    /// The ignored folders, from `git ls-files --directory`, whose name says they hold build output.
    /// Matching the name as well keeps out ignored folders that are not regenerated, such as one holding secrets.
    static func buildFolders(in listed: String) -> [String] {
        listed.split(separator: "\n").map(String.init).filter { $0.hasSuffix("/") && folderNames.contains(URL(fileURLWithPath: $0).lastPathComponent) }
    }

    /// The size on disk. du still prints a total when it cannot read part of the folder.
    static func size(of folder: URL) async -> UInt64? {
        let output = (try? await Tool.run(["du", "-sk", folder.path]))?.output ?? ""
        return output.split(separator: "\n").last?.split(separator: "\t").first.flatMap { UInt64($0) }.map { $0 * 1024 }
    }
}
