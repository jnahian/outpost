import Foundation

/// Finds the newest Outpost release on GitHub and installs it over the running app.
enum Updater {
    struct Release: Decodable, Sendable {
        struct Asset: Decodable, Sendable {
            let name: String
            let browserDownloadUrl: URL
        }

        let tagName: String
        let draft: Bool
        let assets: [Asset]

        var version: String { tagName.hasPrefix("v") ? String(tagName.dropFirst()) : tagName }
        var dmg: URL? { assets.first { $0.name.hasSuffix(".dmg") }?.browserDownloadUrl }
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    static let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    /// The newest release with a DMG. GitHub's "latest" leaves out prereleases, so the whole list is read.
    static func newest() async throws -> Release? {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/jnahian/outpost/releases")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure(errorDescription: "GitHub answered \(status) for the release list.") }
        return try newest(in: data)
    }

    static func newest(in json: Data) throws -> Release? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode([Release].self, from: json)
            .filter { !$0.draft && $0.dmg != nil }
            .max { isNewer($1.version, than: $0.version) }
    }

    /// Semantic version order: 0.1.0-beta.2 < 0.1.0-beta.10 < 0.1.0 < 0.1.1.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        func split(_ version: String) -> (core: [Int], pre: [Substring]) {
            let halves = version.split(separator: "-", maxSplits: 1)
            let core = halves[0].split(separator: ".").map { Int($0) ?? 0 }
            return (core + Array(repeating: 0, count: max(0, 3 - core.count)), halves.count > 1 ? halves[1].split(separator: ".") : [])
        }
        let (new, old) = (split(candidate), split(current))
        if new.core != old.core { return old.core.lexicographicallyPrecedes(new.core) }
        if new.pre.isEmpty || old.pre.isEmpty { return new.pre.isEmpty && !old.pre.isEmpty }   // a release outranks its betas
        return old.pre.lexicographicallyPrecedes(new.pre) { a, b in
            switch (Int(a), Int(b)) {
            case let (x?, y?): x < y
            case (.some, nil): true   // numbers sort before words
            case (nil, .some): false
            case (nil, nil): a < b
            }
        }
    }

    /// Downloads the release's DMG and puts its Outpost.app in place of `app`.
    static func install(_ release: Release, over app: URL) async throws {
        // A build run from Xcode or DerivedData must not replace itself.
        guard app.deletingLastPathComponent().lastPathComponent == "Applications" else {
            throw Failure(errorDescription: "Outpost updates itself only when it runs from an Applications folder.")
        }
        guard let url = release.dmg else { throw Failure(errorDescription: "Release \(release.version) has no DMG.") }
        let (download, _) = try await URLSession.shared.download(from: url)
        let work = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let dmg = work.appendingPathComponent("Outpost.dmg"), mount = work.appendingPathComponent("mount")
        try FileManager.default.moveItem(at: download, to: dmg)
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        try await Tool.check(["hdiutil", "attach", "-nobrowse", "-readonly", "-mountpoint", mount.path, dmg.path])

        let staged = work.appendingPathComponent("Outpost.app")
        do {
            try FileManager.default.copyItem(at: mount.appendingPathComponent("Outpost.app"), to: staged)
            try await Tool.check(["hdiutil", "detach", mount.path])
        } catch {
            _ = try? await Tool.check(["hdiutil", "detach", mount.path])
            throw error
        }
        let bundle = Bundle(url: staged)
        guard bundle?.bundleIdentifier == Bundle.main.bundleIdentifier,
              bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == release.version else {
            throw Failure(errorDescription: "The \(release.version) download does not hold Outpost \(release.version).")
        }
        _ = try FileManager.default.replaceItemAt(app, withItemAt: staged)
    }

    /// Opens `app` again once this process has quit.
    static func relaunch(_ app: URL, inBackground: Bool) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while /bin/kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \(inBackground ? "-g " : "")\"$0\"", app.path]
        try process.run()
    }
}
