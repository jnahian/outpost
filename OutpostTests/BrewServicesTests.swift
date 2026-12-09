import Foundation
import Testing
@testable import Outpost

@Test func readsBrewServicesAfterAWarning() throws {
    let services = try BrewServices.parse("""
    Warning: Formula mysql@8.4 is keg-only.
    [
      {"name": "mysql@8.4", "status": "started", "user": "nahian", "pid": 3624, "running": true, "exit_code": null, "file": "/x.plist"},
      {"name": "dnsmasq", "status": "none", "user": "root", "pid": null, "running": false, "exit_code": null},
      {"name": "redis", "status": "error", "user": "nahian", "pid": null, "running": false, "exit_code": 78}
    ]
    """)
    #expect(services.map(\.name) == ["mysql@8.4", "dnsmasq", "redis"])
    #expect(services[0].pid == 3624)
    #expect(services.map(\.statusText) == ["running", "stopped as root", "exited with 78"])
    #expect(services.map(\.needsSudo) == [false, true, false])
}
