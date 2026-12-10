import Foundation
import Testing
@testable import Outpost

@Test func parsesBothProcessForms() throws {
    let config = try ConfigStore.parse("""
    settings:
      code_dirs: [~/code]
      colima_profile: work
      terminal: iTerm
    projects:
      shop:
        path: /tmp/shop/
        processes:
          web: pnpm dev
          worker: { cmd: pnpm worker, cwd: apps/worker }
        docker:
          compose: docker-compose.yml
          services: [postgres]
        env:
          PORT: 3000
    """)
    let shop = try #require(config.projects?["shop"])
    #expect(config.settings?.codeDirs == ["~/code"])
    #expect(config.settings?.colimaProfile == "work")
    #expect(config.settings?.terminal == "iTerm")
    #expect(shop.root.path == "/tmp/shop")
    #expect(shop.processes?["web"]?.cmd == "pnpm dev")
    #expect(shop.processes?["worker"]?.cwd == "apps/worker")
    #expect(shop.docker?.services == ["postgres"])
    #expect(shop.env == ["PORT": "3000"])
}

@Test func reportsTheLineOfASyntaxError() {
    do {
        _ = try ConfigStore.parse("projects:\n  shop: [")
        Issue.record("a broken file parsed")
    } catch {
        #expect(ConfigStore.describe(error).hasPrefix("3:1:"))
    }
}

@Test func startsListsAndStopsATmuxWindow() async throws {
    let supervisor = Supervisor(socket: "outpost-test")
    try await supervisor.start("web", command: "sleep 60", in: URL(fileURLWithPath: "/tmp"), environment: ["A": "b"], project: "outpost-test")
    try await supervisor.start("worker", command: "sleep 60", in: URL(fileURLWithPath: "/tmp"), environment: [:], project: "outpost-test")
    let windows = await supervisor.windows()
    #expect(windows.map(\.name) == ["web", "worker"])
    #expect(Set(windows.map(\.session)) == ["outpost-test"])
    for window in windows { await supervisor.stop(window) }
    #expect(await supervisor.windows().isEmpty)
}

@Test func setsAndRemovesASetting() throws {
    let yaml = "settings:\n  code_dirs: [~/code]\nprojects:\n  shop:\n    path: /tmp/shop\n"
    let changed = try ConfigStore.setting("confirm_stop_all", to: "false", in: yaml)
    let config = try ConfigStore.parse(changed)
    #expect(config.settings?.confirmStopAll == false)
    #expect(config.settings?.codeDirs == ["~/code"])
    #expect(config.projects?["shop"]?.path == "/tmp/shop")
    #expect(try ConfigStore.parse(ConfigStore.setting("log_cap_mb", to: "20", in: "")).settings?.logCapMB == 20)

    let removed = try ConfigStore.setting("code_dirs", to: nil, in: yaml)
    #expect(try ConfigStore.parse(removed).settings == nil)
    #expect(try ConfigStore.parse(removed).projects?.count == 1)
}

@Test func parsesKeys() {
    #expect(Keybindings.parse("cmd+shift+c")?.label == "⇧⌘C")
    #expect(Keybindings.parse("Shift + Cmd + C")?.label == "⇧⌘C")
    #expect(Keybindings.parse("space")?.label == "Space")
    #expect(Keybindings.parse("opt+left")?.label == "⌥←")
    #expect(Keybindings.parse("cmd+.")?.label == "⌘.")
    #expect(Keybindings.parse("cmd+,")?.label == "⌘,")
    #expect(Keybindings.parse("") == nil)
    #expect(Keybindings.parse("cmd+") == nil)
    #expect(Keybindings.parse("hyper+k") == nil)
    #expect(Keybindings.parse("cmd+foo") == nil)

    let keys = Keybindings(custom: ["start": "cmd+b", "stop_all": "", "open_port": "cmd+oops", "launch": "cmd+l"])
    #expect(keys.label(.start) == "⌘B")
    #expect(keys.label(.stopAll) == "none")
    #expect(keys.label(.openEditor) == "⌘E")
    #expect(keys.problems == ["launch is not an action", "open_port: \"cmd+oops\" is not a key"])
    #expect((try? JSONDecoder().decode([String: String].self, from: Keybindings.template))?.count == KeyAction.allCases.count)
}

@Test func addsRenamesAndRemovesAProject() throws {
    let yaml = "settings:\n  code_dirs: [~/code]\nprojects:\n  shop:\n    path: /tmp\n    processes:\n      web: pnpm dev\n"
    var draft = ProjectDraft(name: "shop", path: "/tmp", config: try ConfigStore.parse(yaml).projects?["shop"])
    #expect(draft.original == "shop")
    draft.name = "store"
    draft.processes.append(ProjectDraft.Process(name: "worker", cmd: "pnpm worker", cwd: "apps/worker"))
    draft.processes.append(ProjectDraft.Process())   // a blank row is left out
    draft.compose = "docker-compose.yml"
    draft.services = "postgres, redis"
    draft.env = [ProjectDraft.Variable(key: "PORT", value: "3000"), ProjectDraft.Variable(key: "DEBUG", value: "true")]
    #expect(draft.problem(among: try ConfigStore.parse(yaml).projects ?? [:]) == nil)

    let renamed = try ConfigStore.parse(ConfigStore.project("store", to: draft.node, renaming: "shop", in: yaml))
    #expect(renamed.settings?.codeDirs == ["~/code"])
    #expect(renamed.projects?["shop"] == nil)
    let store = try #require(renamed.projects?["store"])
    #expect(store.path == "/tmp")
    #expect(store.processes?.count == 2)
    #expect(store.processes?["web"]?.cmd == "pnpm dev")
    #expect(store.processes?["worker"]?.cwd == "apps/worker")
    #expect(store.docker?.services == ["postgres", "redis"])
    #expect(store.env == ["PORT": "3000", "DEBUG": "true"])

    let removed = try ConfigStore.parse(ConfigStore.project("shop", to: nil, in: yaml))
    #expect(removed.projects == nil)
    #expect(removed.settings?.codeDirs == ["~/code"])
}

@Test func refusesADraftThatCannotBeSaved() throws {
    let projects = try ConfigStore.parse("projects:\n  shop:\n    path: /tmp\n").projects ?? [:]
    #expect(ProjectDraft(path: "/tmp").problem(among: projects) == "Give the project a name.")
    #expect(ProjectDraft(name: "shop", path: "/usr").problem(among: projects) == "Another project is called shop.")
    #expect(ProjectDraft(name: "blog", path: "/tmp").problem(among: projects) == "shop already has this folder.")
    #expect(ProjectDraft(name: "blog", path: "/no/such/folder").problem(among: projects) == "/no/such/folder is not a folder.")
    var draft = ProjectDraft(name: "blog", path: "/usr")
    draft.processes = [ProjectDraft.Process(name: "web", cmd: "")]
    #expect(draft.problem(among: projects) == "A process needs both a name and a command.")
}
