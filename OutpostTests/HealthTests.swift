import Foundation
import Testing
@testable import Outpost

@Test func readsComposeHostPorts() {
    let yaml = """
    services:
      db:
        image: postgres:16
        ports:
          - "5434:5432"
          - 127.0.0.1:6380:6379/tcp
          - "9000"
          - "${API_PORT:-8080}:8080"
      cache:
        image: redis:7
        ports: ["6374:6379"]
    """
    #expect(Health.composePorts(yaml, services: nil).sorted() == [5434, 6374, 6380])
    #expect(Health.composePorts(yaml, services: ["cache"]) == [6374])
    #expect(Health.composePorts("not: [compose", services: nil).isEmpty)
}

@Test func readsPortsFromEnv() {
    #expect(Health.envPorts(["PORT": "3000", "API_PORT": "4000", "PORTAL": "x", "HOST": "0.0.0.0", "DB_PORT": "${X}"]).sorted() == [3000, 4000])
}

@Test func matchesNodeRanges() {
    let node = [24, 22, 2]
    #expect(Health.satisfies(node, ">=22.20.0") == true)
    #expect(Health.satisfies(node, ">=22") == true)
    #expect(Health.satisfies(node, ">=20.19 <22 || >=22.12") == true)
    #expect(Health.satisfies([21, 0, 0], ">=20.19 <22 || >=22.12") == true)
    #expect(Health.satisfies([22, 11, 0], ">=20.19 <22 || >=22.12") == false)
    #expect(Health.satisfies(node, "^20.0.0") == false)
    #expect(Health.satisfies([20, 9, 1], "^20.0.0") == true)
    #expect(Health.satisfies([20, 9, 1], "~20.9") == true)
    #expect(Health.satisfies([20, 10, 0], "~20.9") == false)
    #expect(Health.satisfies([20, 10, 0], "<=20.9") == false)
    #expect(Health.satisfies([20, 9, 9], "<=20.9") == true)
    #expect(Health.satisfies([21, 0, 0], ">20") == true)
    #expect(Health.satisfies([20, 9, 9], ">20") == false)
    #expect(Health.satisfies([20, 9, 9], "20.x") == true)
    #expect(Health.satisfies(node, "*") == true)
    // Version files: a partial version is any version under it, a whole one only itself.
    #expect(Health.satisfies(node, "24") == true)
    #expect(Health.satisfies(node, "v24.22.2") == true)
    #expect(Health.satisfies(node, "24.8.0") == false)
    #expect(Health.satisfies(node, "22") == false)
    // What it cannot read is skipped, never a warning.
    for range in ["lts/*", "lts/iron", "node", "system", ">= 18", "1.2.3 - 2.3.4", "22.0.0-rc.1", "=>20", "1.2.3.4"] {
        #expect(Health.satisfies(node, range) == nil, "\(range)")
    }
}

@Test func readsNodeVersionFiles() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try "# pinned\n24.8.0\n".write(to: folder.appendingPathComponent(".nvmrc"), atomically: true, encoding: .utf8)
    try "python 3.12.1\nnodejs 22.1.0 20.0.0\n".write(to: folder.appendingPathComponent(".tool-versions"), atomically: true, encoding: .utf8)
    try #"{"engines": {"node": ">=22.20.0", "pnpm": ">=11"}}"#.write(to: folder.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
    let wanted = Health.nodeWanted(in: folder)
    #expect(wanted.map(\.file) == [".nvmrc", ".tool-versions", "package.json"])
    #expect(wanted.map(\.range) == ["24.8.0", "22.1.0", ">=22.20.0"])
}

@Test func readsEnvKeysOnly() {
    let env = """
    # Database
    DATABASE_URL=postgres://localhost/app
    export API_KEY = "abc"
    PRIVATE_KEY="-----BEGIN KEY-----
    MIIBVQIBADANBgkqhkiG9w0BAQEFAASCAT8wggE7AgEAAkEAq7BFUpkGp3+XQx3A=
    -----END KEY-----"
    EMPTY=
    not a line
    lower_case.dotted=1
    """
    #expect(Health.envKeys(env) == ["DATABASE_URL", "API_KEY", "PRIVATE_KEY", "EMPTY"])
}

@Test func readsBrewOutdated() throws {
    let json = """
    {"formulae": [{"name": "age", "installed_versions": ["1.3.2"], "current_version": "1.4.0", "pinned": false, "pinned_version": null}],
     "casks": [{"name": "tabularis", "installed_versions": ["0.9"], "current_version": "1.0", "pinned": false, "pinned_version": null}]}
    """
    #expect(try Health.outdated(json) == ["age", "tabularis"])
    #expect(throws: (any Error).self) { try Health.outdated("Warning: not json") }
}
