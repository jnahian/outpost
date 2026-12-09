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
