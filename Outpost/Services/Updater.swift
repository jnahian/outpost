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

    /// Downloads the release's DMG into a new folder beside `app`. `progress` gets the bytes received and the total,
    /// when the server sends one.
    static func download(_ release: Release, beside app: URL, progress: @escaping @MainActor @Sendable (Int64, Int64?) -> Void) async throws -> URL {
        // A build run from Xcode or DerivedData must not replace itself.
        guard app.deletingLastPathComponent().lastPathComponent == "Applications" else {
            throw Failure(errorDescription: "Outpost updates itself only when it runs from an Applications folder.")
        }
        guard let url = release.dmg else { throw Failure(errorDescription: "Release \(release.version) has no DMG.") }
        let work = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        let dmg = work.appendingPathComponent("Outpost.dmg")
        do {
            try await download(url, to: dmg, progress: progress)
        } catch {
            try? FileManager.default.removeItem(at: work)
            throw error
        }
        return dmg
    }

    /// Copies the Outpost.app out of a downloaded DMG into the DMG's folder, ready for `replace`.
    static func unpack(_ dmg: URL, holding release: Release) async throws -> URL {
        let work = dmg.deletingLastPathComponent()
        do {
            let mount = work.appendingPathComponent("mount"), staged = work.appendingPathComponent("Outpost.app")
            try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
            try await Tool.check(["hdiutil", "attach", "-nobrowse", "-readonly", "-mountpoint", mount.path, dmg.path])
            do {
                try FileManager.default.copyItem(at: mount.appendingPathComponent("Outpost.app"), to: staged)
                try await Tool.check(["hdiutil", "detach", mount.path])
            } catch {
                _ = try? await Tool.check(["hdiutil", "detach", mount.path])
                throw error
            }
            try? FileManager.default.removeItem(at: dmg)
            let bundle = Bundle(url: staged)
            guard bundle?.bundleIdentifier == Bundle.main.bundleIdentifier,
                  bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == release.version else {
                throw Failure(errorDescription: "The \(release.version) download does not hold Outpost \(release.version).")
            }
            return staged
        } catch {
            try? FileManager.default.removeItem(at: work)
            throw error
        }
    }

    /// Puts a staged Outpost.app in place of `app` and removes the folder it was staged in.
    static func replace(_ app: URL, with staged: URL) throws {
        defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }
        _ = try FileManager.default.replaceItemAt(app, withItemAt: staged)
    }

    /// `URLSession.download(from:)` reports no progress, so the task is polled while it runs.
    private static func download(_ url: URL, to file: URL, progress: @escaping @MainActor @Sendable (Int64, Int64?) -> Void) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            let task = URLSession.shared.downloadTask(with: url) { temporary, response, error in
                // The temporary file is deleted when this returns, so it is moved here.
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if let error { return done.resume(throwing: error) }
                guard let temporary, status == 200 else {
                    return done.resume(throwing: Failure(errorDescription: "GitHub answered \(status) for the download."))
                }
                done.resume(with: Result { try FileManager.default.moveItem(at: temporary, to: file) })
            }
            task.resume()
            Task {
                while task.state == .running {
                    let total = task.countOfBytesExpectedToReceive
                    await progress(task.countOfBytesReceived, total > 0 ? total : nil)
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        }
    }

    /// Opens `app` again once this process has quit.
    static func relaunch(_ app: URL, inBackground: Bool) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while /bin/kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \(inBackground ? "-g " : "")\"$0\"", app.path]
        try process.run()
    }
}
