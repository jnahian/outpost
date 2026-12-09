import Foundation
import Testing
@testable import Outpost

@Test func readsDockerDiskUsage() throws {
    let lines = try DiskUsage.parseDocker("""
    {"Active":"5","Reclaimable":"1.078GB (33%)","Size":"3.206GB","TotalCount":"9","Type":"Images"}
    {"Active":"0","Reclaimable":"65.54kB","Size":"383.7MB","TotalCount":"16","Type":"Build Cache"}
    """)
    #expect(lines.map(\.type) == ["Images", "Build Cache"])
    #expect(lines[0].reclaimable == "1.078GB (33%)")
    #expect(lines[1].totalCount == "16")
}

@Test func keepsOnlyIgnoredBuildFolders() {
    let folders = DiskUsage.buildFolders(in: """
    .env
    .husky/_/
    node_modules/
    apps/web/.next/
    apps/web/node_modules/
    secrets/
    dist
    packages/types/dist/
    """)
    #expect(folders == ["node_modules/", "apps/web/.next/", "apps/web/node_modules/", "packages/types/dist/"])
}
