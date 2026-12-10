import Foundation
import Testing
@testable import Outpost

@Test func readsDockerInventory() throws {
    let df = #"""
    {"LayersSize": 100,
     "Images": [
      {"Id": "sha256:aaa", "RepoTags": ["postgres:16", "db:latest"], "Created": 1700000000, "Size": 400, "Labels": null},
      {"Id": "sha256:bbbbbbbbbbbbbbbbbbbb", "RepoTags": ["<none>:<none>"], "Created": 1700000000, "Size": 50, "Labels": null},
      {"Id": "sha256:ccc", "RepoTags": null, "Created": 1700000000, "Size": 10,
       "Labels": {"com.docker.compose.project": "shop"}}],
     "Containers": [
      {"Id": "1", "Names": ["/shop-db-1"], "Image": "postgres:16", "ImageID": "sha256:aaa", "State": "exited",
       "Labels": {"com.docker.compose.project": "shop"},
       "Mounts": [{"Type": "volume", "Name": "shop_data"}, {"Type": "bind", "Source": "/tmp"}],
       "NetworkSettings": {"Networks": {"shop_default": {"IPAddress": "172.18.0.2"}}}}],
     "Volumes": [
      {"Name": "shop_data", "CreatedAt": "2026-11-02T12:29:17+06:00", "Labels": null, "UsageData": {"RefCount": 1, "Size": 2000}},
      {"Name": "f3571c4b400b752b4ff2ebf98fd494bb9a0099b98f7bcffec20632923ecb0f8f", "CreatedAt": "2026-11-02T12:29:17+06:00",
       "Labels": null, "UsageData": {"RefCount": 0, "Size": -1}}],
     "BuildCache": [
      {"ID": "x1", "Type": "regular", "Description": "mount / from exec /bin/sh -c npm ci", "InUse": false, "Shared": false,
       "Size": 8192, "CreatedAt": "2026-11-02T06:30:44.351150692Z", "LastUsedAt": "2026-11-02T06:30:56.74217302Z", "UsageCount": 1},
      {"ID": "x2", "Type": "source.local", "InUse": true, "Size": 10, "LastUsedAt": null}]}
    """#
    let networks = #"""
    [{"Name": "bridge", "Id": "n1", "Driver": "bridge", "Created": "2026-11-29T12:44:25.557258087+06:00", "Labels": {}, "Containers": {}},
     {"Name": "shop_default", "Id": "n2", "Driver": "bridge", "Created": "2026-11-02T12:30:56.772907817+06:00",
      "Labels": {"com.docker.compose.project": "shop"}, "Containers": {}}]
    """#
    let inventory = try DockerInventory.parse(df: Data(df.utf8), networks: Data(networks.utf8))

    // One row per tag; an untagged image is listed by its ID, whichever way Docker says it has no tag.
    #expect(inventory.images.map(\.id) == ["db:latest", "postgres:16", "sha256:bbbbbbbbbbbbbbbbbbbb", "sha256:ccc"])
    #expect(inventory.images[0].users.map(\.name) == ["shop-db-1"])
    #expect(inventory.images[0].users[0].running == false)
    #expect(inventory.images[0].project == "shop")            // from the container using it
    #expect(inventory.images[3].project == "shop")            // from its own label
    #expect(inventory.images[2].tag == nil && inventory.images[2].users.isEmpty)

    #expect(inventory.volumes.map(\.name) == ["shop_data", "f3571c4b400b752b4ff2ebf98fd494bb9a0099b98f7bcffec20632923ecb0f8f"])
    #expect(inventory.volumes[0].users.map(\.name) == ["shop-db-1"])
    #expect(inventory.volumes[0].project == "shop")
    #expect(inventory.volumes[0].created != nil)
    #expect(inventory.volumes[1].size == nil)                 // -1: not measured
    #expect(inventory.volumes[1].anonymous && !inventory.volumes[0].anonymous)
    #expect(inventory.volumes[1].prunedByDefault && !inventory.volumes[0].prunedByDefault)   // unused and anonymous

    #expect(inventory.networks.map(\.name) == ["bridge", "shop_default"])
    #expect(inventory.networks[1].users.map(\.name) == ["shop-db-1"])
    #expect(inventory.networks[0].created != nil)             // nine digits of a second

    #expect(inventory.buildCache.map(\.id) == ["x1", "x2"])
    #expect(inventory.buildCache[0].lastUsed != nil)
    #expect(inventory.buildCache[1].lastUsed == nil && inventory.buildCache[1].inUse)
}
