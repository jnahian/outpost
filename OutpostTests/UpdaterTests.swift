import Foundation
import Testing
@testable import Outpost

@Test func ordersVersionsWithBetas() {
    #expect(Updater.isNewer("0.1.0-beta.2", than: "0.1.0-beta.1"))
    #expect(Updater.isNewer("0.1.0-beta.10", than: "0.1.0-beta.9"))
    #expect(Updater.isNewer("0.1.0", than: "0.1.0-beta.10"))
    #expect(Updater.isNewer("0.1.1-beta.1", than: "0.1.0"))
    #expect(Updater.isNewer("0.10.0", than: "0.9.0"))
    #expect(Updater.isNewer("0.1.0-rc.1", than: "0.1.0-beta.3"))
    #expect(Updater.isNewer("0.1.0-beta.1", than: "0.1.0-beta"))
    #expect(!Updater.isNewer("0.1.0-beta.1", than: "0.1.0"))
    #expect(!Updater.isNewer("0.1.0-beta.1", than: "0.1.0-beta.1"))
    #expect(!Updater.isNewer("0.1", than: "0.1.0"))
}

@Test func picksTheNewestReleaseWithADMG() throws {
    let json = Data("""
    [
      {"tag_name": "v0.2.0", "draft": true, "assets": [{"name": "Outpost-0.2.0.dmg", "browser_download_url": "https://example.com/0.2.0.dmg"}]},
      {"tag_name": "v0.1.0", "draft": false, "assets": [{"name": "notes.txt", "browser_download_url": "https://example.com/notes.txt"}]},
      {"tag_name": "v0.1.0-beta.10", "draft": false, "assets": [{"name": "Outpost-0.1.0-beta.10.dmg", "browser_download_url": "https://example.com/b10.dmg"}]},
      {"tag_name": "v0.1.0-beta.9", "draft": false, "assets": [{"name": "Outpost-0.1.0-beta.9.dmg", "browser_download_url": "https://example.com/b9.dmg"}]}
    ]
    """.utf8)
    let release = try #require(try Updater.newest(in: json))
    #expect(release.version == "0.1.0-beta.10")
    #expect(release.dmg == URL(string: "https://example.com/b10.dmg"))
}
