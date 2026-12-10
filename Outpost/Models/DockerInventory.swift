import Foundation

/// Docker's images, volumes, networks and build cache, from `/system/df` and `/networks`.
struct DockerInventory: Sendable {
    /// One row per tag, as `docker image ls` lists them.
    struct Image: Identifiable, Sendable {
        let id: String            // repo:tag, or the image ID when it has no tag
        let tag: String?
        let size: Int64
        let created: Date
        let project: String?      // the Compose project that built it, else those of the containers using it
        let users: [User]
    }

    struct Volume: Identifiable, Sendable {
        var id: String { name }
        let name: String
        let size: Int64?          // nil when Docker did not measure it
        let created: Date?
        let project: String?
        let users: [User]

        var anonymous: Bool { name.count == 64 && name.allSatisfy(\.isHexDigit) }
        /// Ticked for Prune until unticked: no container uses it and no Compose file names it.
        var prunedByDefault: Bool { users.isEmpty && anonymous }
    }

    struct Network: Identifiable, Sendable {
        let id: String
        let name: String
        let driver: String
        let created: Date?
        let project: String?
        let users: [User]
    }

    struct CacheEntry: Identifiable, Sendable {
        let id: String
        let type: String
        let description: String
        let size: Int64
        let inUse: Bool
        let lastUsed: Date?
    }

    /// A container that uses an image, a volume or a network. Docker refuses to remove what a stopped one uses too.
    struct User: Sendable {
        let name: String
        let running: Bool
    }

    var images: [Image] = []
    var volumes: [Volume] = []
    var networks: [Network] = []
    var buildCache: [CacheEntry] = []

    static func parse(df: Data, networks: Data) throws -> DockerInventory {
        struct DF: Decodable {
            let Images: [Image]?
            let Containers: [Container]?
            let Volumes: [Volume]?
            let BuildCache: [Cache]?

            struct Image: Decodable {
                let Id: String
                let RepoTags: [String]?
                let Created: Int64
                let Size: Int64
                let Labels: [String: String]?
            }
            struct Container: Decodable {
                let Names: [String]
                let ImageID: String?
                let State: String
                let Labels: [String: String]?
                let Mounts: [Mount]?
                let NetworkSettings: Settings?

                struct Mount: Decodable {
                    let `Type`: String
                    let Name: String?
                }
                struct Settings: Decodable {
                    let Networks: [String: Ignored]?
                }
                struct Ignored: Decodable {}
            }
            struct Volume: Decodable {
                let Name: String
                let CreatedAt: String?
                let Labels: [String: String]?
                let UsageData: Usage?

                struct Usage: Decodable {
                    let Size: Int64
                }
            }
            struct Cache: Decodable {
                let ID: String
                let `Type`: String
                let Description: String?
                let InUse: Bool
                let Size: Int64
                let LastUsedAt: String?
            }
        }
        struct Listed: Decodable {
            let Id: String
            let Name: String
            let Driver: String
            let Created: String?
            let Labels: [String: String]?
        }

        let decoded = try JSONDecoder().decode(DF.self, from: df)
        let listed = try JSONDecoder().decode([Listed].self, from: networks)
        let containers = decoded.Containers ?? []
        let projectKey = "com.docker.compose.project"

        // The containers that match, and the item's own Compose project or else theirs.
        func use(_ labels: [String: String]?, _ matches: (DF.Container) -> Bool) -> (users: [User], project: String?) {
            let using = containers.filter(matches)
            var projects: [String] = []
            for project in using.compactMap({ $0.Labels?[projectKey] }) where !projects.contains(project) { projects.append(project) }
            let users = using.map { User(name: String(($0.Names.first ?? "?").drop { $0 == "/" }), running: $0.State == "running") }
            return (users, labels?[projectKey] ?? (projects.isEmpty ? nil : projects.joined(separator: ", ")))
        }

        var inventory = DockerInventory()
        for image in decoded.Images ?? [] {
            let (users, project) = use(image.Labels) { $0.ImageID == image.Id }
            let tags = (image.RepoTags ?? []).filter { $0 != "<none>:<none>" }
            for tag in tags.isEmpty ? [nil] : tags.map(Optional.some) {
                inventory.images.append(Image(id: tag ?? image.Id, tag: tag, size: image.Size,
                                              created: Date(timeIntervalSince1970: TimeInterval(image.Created)), project: project, users: users))
            }
        }
        inventory.volumes = (decoded.Volumes ?? []).map { volume in
            let (users, project) = use(volume.Labels) { $0.Mounts?.contains { $0.Type == "volume" && $0.Name == volume.Name } ?? false }
            let size = volume.UsageData?.Size ?? -1
            return Volume(name: volume.Name, size: size < 0 ? nil : size, created: date(volume.CreatedAt), project: project, users: users)
        }
        inventory.networks = listed.map { network in
            let (users, project) = use(network.Labels) { $0.NetworkSettings?.Networks?[network.Name] != nil }
            return Network(id: network.Id, name: network.Name, driver: network.Driver, created: date(network.Created), project: project, users: users)
        }
        inventory.buildCache = (decoded.BuildCache ?? []).map {
            CacheEntry(id: $0.ID, type: $0.Type, description: $0.Description ?? "", size: $0.Size, inUse: $0.InUse, lastUsed: date($0.LastUsedAt))
        }
        inventory.images.sort { ($0.size, $1.id) > ($1.size, $0.id) }
        inventory.volumes.sort { ($0.size ?? -1, $1.name) > ($1.size ?? -1, $0.name) }
        inventory.networks.sort { $0.name < $1.name }
        inventory.buildCache.sort { ($0.size, $1.id) > ($1.size, $0.id) }
        return inventory
    }

    /// Docker writes up to nine digits of a second, which ISO8601DateFormatter refuses, so they are dropped.
    private static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        return ISO8601DateFormatter().date(from: text.replacing(/\.\d+/, with: ""))
    }
}
