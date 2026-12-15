# Outpost

A macOS app that shows what every local project is running and starts or stops a project's stack in one
click. It is a personal tool for one Mac: no accounts, no network service, no sandbox.

- **Projects**: each git repository with something running, with its processes, RAM, CPU, ports, Docker
  services and Cloudflare tunnels, and a live log for each started process, each container, and each other process whose output goes to a file or tmux.
- **Ports**: every listening port, the process or container behind it, and a Kill or Stop button.
- **Docker**: the Colima VM and its containers, with start, stop and restart, and Docker's images, volumes,
  networks and build cache with their sizes and the containers that use them.
- **Services**: Homebrew's services (`brew services`), such as MySQL or Redis, with their ports, RAM and CPU,
  and start, stop and restart.
- **Storage**: free disk, Docker's disk use with prune, and the build folders in your repositories
  (node_modules, dist, target and the like) by size, with Move to Trash.
- **Health**: a checklist of the tools Outpost runs, Colima and Docker, `projects.yml`, memory, disk, ports
  that a stopped project needs but something else holds, the Node version each project asks for, the keys
  its `.env` lacks, and outdated Homebrew packages, each with how to fix it.
- **Network**: every connection the Mac makes or takes, with its process, host and bytes each way, kept 90 days,
  and flags for what looks like a leak.
- **Menu bar**: a popover with the running projects, the top consumers, and Start and Stop all.

## Install

Download the DMG of the newest release from [Releases](https://github.com/jnahian/outpost/releases), open it
and drag Outpost to Applications. Outpost is not notarized, so macOS blocks the first launch: open System
Settings, Privacy & Security, and choose "Open Anyway", or run
`xattr -dr com.apple.quarantine /Applications/Outpost.app`. From then on Outpost updates itself.

It runs on macOS 14.4 or later, on Apple silicon or Intel. tmux is needed to start projects; Colima and the
`docker` CLI for the Docker features.

## Requirements

- macOS 14.4 or later, Xcode 16 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), to regenerate the Xcode project
- [tmux](https://github.com/tmux/tmux), which runs the processes Outpost starts
- [Colima](https://github.com/abiosoft/colima) and the `docker` CLI, for the Docker features
- `cloudflared`, only if you want tunnels listed
- [Homebrew](https://brew.sh), for the Services section; Health's fixes are `brew install` commands

Outpost looks for these tools in `/opt/homebrew/bin` and `/usr/local/bin` first, then in its own `PATH`.

## Build and run

```sh
xcodegen generate   # only after adding or removing source files, or changing project.yml
open Outpost.xcodeproj
```

Run the `Outpost` scheme. From a terminal:

```sh
xcodebuild build -project Outpost.xcodeproj -scheme Outpost -destination 'platform=macOS' -derivedDataPath build
open build/Build/Products/Debug/Outpost.app
```

Tests:

```sh
xcodebuild test -project Outpost.xcodeproj -scheme Outpost -destination 'platform=macOS' -derivedDataPath build
```

The tests use Swift Testing, so the XCTest line "Executed 0 tests" is normal. The supervisor test starts a
tmux server on the socket `outpost-test` and leaves `~/Library/Logs/Outpost/outpost-test` behind.

## How it works

- **Observed projects.** Outpost scans processes every 2 seconds (5 with the window closed). A process belongs
  to the git repository its working directory is in, if that repository is inside one of your code folders.
  A container belongs to the repository its Compose project was started from. Nothing has to be configured
  for a project to show up.
- **Configured projects.** A project listed in `projects.yml` gets a Start button. Outpost runs each of its
  processes in tmux, on its own socket, with one session per project and one window per process. They keep
  running when Outpost quits, and Outpost finds them again at the next launch. Add project, in the Projects
  title row, and Edit on a project's console write its entry in `projects.yml` for you; the editor's Remove from
  Outpost deletes the entry and leaves the folder and anything running alone. A project cannot be renamed while
  processes Outpost started run under its name.
- **Logs.** Each started process writes to `~/Library/Logs/Outpost/<project>/<process>.log`. A start begins a
  fresh log. While Outpost runs it keeps each log under the cap in Settings.
- **Logs of other processes.** macOS lets no app read another process's terminal or pipe, so for a process
  Outpost did not start it shows the file its output is redirected to (a launchd or `brew services` log
  included), else the pane of your own tmux it runs in, else a `.log` file it has open for writing. Behind a
  pipe it looks at the parent, as `concurrently` or `turbo` reads its children's output. Otherwise the log
  pane says where the output goes.
- **A real terminal on a started process:** `tmux -L outpost attach -t <project>`.
- **Updates.** With `auto_update` on, every 6 hours Outpost reads the releases of `jnahian/outpost` on GitHub, betas included. When
  one is newer than itself, it downloads the DMG, replaces the app and relaunches. Started projects keep running
  in tmux. "Check for Updates…" in the Outpost menu and in Settings checks now and asks first: Update Now
  downloads, installs and relaunches; On Next Launch downloads it and puts it in place when you quit Outpost,
  with a Relaunch to Update button meanwhile. A banner in the window and the menu bar popover shows the download's
  progress. A copy outside an Applications folder, such as a build from Xcode, never replaces itself.
- **Services.** Outpost lists Homebrew's services every 10 seconds while its window is open. Start and Stop
  run `brew services start` and `stop`, which also turn the service's start at login on and off. A service
  that runs as root needs `sudo brew services`, so it has no buttons. Stopping the `colima` service asks first,
  like the Colima button.
- **Docker lists.** Images, Volumes, Networks and Build cache read Docker's `/system/df` and network list every
  10 seconds while one is shown. Remove runs `docker image rm` or `docker volume rm`. It is off while a
  container uses the item, a stopped one included, since Docker refuses then. Removing a volume asks first.
  Volumes has a checkbox on each unused volume, anonymous ones ticked from the start, and a Prune that runs one
  `docker volume rm` for the ticked ones after asking.
- **Storage.** Docker's lines are `docker system df`, and Prune runs `docker image`, `container`, `volume` or
  `builder prune` after asking. A build folder is a folder git ignores whose name says it holds build output:
  `node_modules`, `vendor`, `.next`, `.nuxt`, `.svelte-kit`, `.turbo`, `.parcel-cache`, `dist`, `build`, `out`,
  `target`, `coverage`, `.venv` or `Pods`. Outpost looks in each repository in your code folders, three levels
  down, and measures the folders the first time Storage opens. Move to Trash is off while the project runs.
- **Health.** The checks run every 30 seconds while the window is open. A stopped project's ports are the
  numbers in env keys ending in `PORT` and the host ports its Compose file publishes as `"5434:5432"`. The Node
  and `.env` checks look in each project's root and the folders its processes run in. Node compares what
  `.nvmrc`, `.node-version`, `.tool-versions` and `engines.node` in `package.json` ask for with what
  `node --version` prints in a login shell there, as Start runs it; a version alias such as `lts/iron` is
  skipped. `.env` lists the keys `.env.example` has that neither `.env` nor `.env.local` sets; values are never
  shown. `brew outdated` runs at most once a day, without updating Homebrew's index, and is never a warning.
- **Network.** Install capture helper, in the Network section, asks for your password once and installs the launchd
  daemon `local.outpost.capture` (`/Library/LaunchDaemons/local.outpost.capture.plist`). It runs Apple's
  `/usr/sbin/tcpdump` on `pktap,all`, which tags each packet with the process that sent or received it, drops to
  your user once the capture is open, and writes a file every 30 seconds to
  `/Library/Application Support/Outpost/capture`. Its filter keeps only TCP's SYN, FIN and RST, the start of a TLS
  handshake, QUIC's first packets and DNS answers; loopback is left out. Every 10 seconds Outpost reads the
  finished files, deletes them, and stores each connection in `~/Library/Application Support/Outpost/network.sqlite`:
  start and end, process (and the daemon that sent it for an app, such as `nsurlsessiond`), local and remote
  address and port, the host's name, and the bytes each way. Nothing of a payload is stored, and nothing is
  decrypted. The host's name is the one in the TLS ClientHello, or else the name DNS gave that address. Bytes come
  from TCP sequence numbers when each side sends its FIN, so an open connection shows "open", a reset one shows
  "-" for a side that sent no FIN, and QUIC shows none. A packet the kernel sent, or one from a process that has
  exited, goes to the app that looked the host up in DNS, marked "via DNS lookup"; pktap cuts process names at 16
  characters, and Outpost restores the whole name from the executable or a process seen earlier.
  Rows older than 90 days are deleted. Flags: a domain (`example.com` for `api.example.com`) a process has not reached
  before, once the process is past its first day (browsers, which reach a new domain with every site, and private, link-local and Tailscale addresses are left out); an upload over 50 MB in one connection; and a binary with no code signature or one that does not
  verify. Limits: a process gone before its file is read has no path or signature; a ClientHello split across two
  packets falls back to the DNS name; DNS over HTTPS hides the name; UDP other than QUIC and DNS is not recorded.
  Remove capture helper unloads the daemon and deletes its files; what was recorded stays.
- **Stop all** sends Ctrl-C to the processes Outpost started, SIGTERM then SIGKILL to the rest, and stops the
  project's containers. A container that another running project names in its config is left alone.

## Configuration

Both files are in `~/.config/outpost/` and are optional. Outpost reloads them when they are saved.

### projects.yml

```yaml
settings:
  code_dirs: [~/Projects, ~/work]

projects:
  shop:
    path: ~/Projects/shop
    processes:
      web: pnpm dev
      worker: { cmd: pnpm worker, cwd: apps/worker }
    docker:
      compose: docker-compose.yml
      services: [postgres, redis]
    env:
      PORT: "3000"
```

A project:

| Key | Meaning |
|---|---|
| `path` | The project's git root. Required. |
| `processes` | Name to command. Use `{ cmd, cwd }` to run from a subdirectory of the project. |
| `docker.compose` | A Compose file, relative to `path`. Start runs `docker compose up -d` on it. |
| `docker.services` | The services to start. Leave out for all of them. |
| `env` | Environment variables for the project's processes. |

Commands run in your login shell (`$SHELL -lic`), so version managers and `PATH` behave as in a terminal.

Settings, all optional. Settings in the window (the row at the bottom of the sidebar, or ⌘,) edits the same keys.

| Key | Default | Meaning |
|---|---|---|
| `code_dirs` | your home folder | Where repositories count as projects. |
| `editor` | `code` | The command "Open in editor" runs with the project folder. |
| `terminal` | `Terminal` | The app "Open in terminal" opens the project folder in. |
| `colima_profile` | `default` | Read once at launch. |
| `open_window_at_launch` | `true` | Open the window at launch even if it was closed at the last quit. |
| `confirm_colima_stop` | `true` | Ask before stopping the VM. |
| `confirm_stop_all` | `true` | Ask before Stop all. |
| `stop_all` | `everything` | `supervised` stops only the processes Outpost started, plus the containers. |
| `log_cap_mb` | `10` | The size a log is cut back at. |
| `auto_update` | `true` | Check for a newer release every 6 hours, install it and relaunch. |

A file that does not parse shows a banner and the last good config stays in use. Settings, the project editor and
the Adopt button rewrite the file, which drops its comments.

### keybindings.json

"Edit keybindings.json" in Settings creates the file with the defaults. An action left out keeps its
default, and an action set to `""` has no key.

```json
{
  "start": "cmd+b",
  "stop_all": ""
}
```

A key is zero or more of `cmd`, `shift`, `opt` and `ctrl`, then one character or one of `space`, `left`,
`right`, `up`, `down`, `esc`, `return`, `tab` and `delete`, joined with `+`.

| Action | Default | What it does |
|---|---|---|
| `projects`, `ports`, `docker`, `services`, `storage`, `health`, `network` | `cmd+1` to `cmd+7` | Show that section. |
| `previous_project`, `next_project` | `left`, `right` | Move through the project tiles. |
| `search_ports` | `cmd+f` | Show Ports and focus the search. |
| `settings` | `cmd+,` | Show Settings, opening the window if it is closed. |
| `start` | `cmd+r` | Start the shown project. |
| `stop_all` | `cmd+.` | Stop all in the shown project. |
| `open_editor`, `open_terminal` | `cmd+e`, `cmd+t` | Open the shown project's folder. |
| `open_port` | `cmd+o` | Open the shown project's first port in the browser. |
| `clear_log` | `cmd+k` | Clear the log pane. |
| `pause_log` | `space` | Pause or resume the log pane. |
| `copy_log` | `cmd+shift+c` | Copy the whole log. |
| `close_log` | `esc` | Close the log pane. |

A key without a modifier, such as `space`, types into a text field while one has focus.

## Source layout

| Path | Contents |
|---|---|
| `Outpost/App` | The app entry point and `AppStore`, the one store every view reads. |
| `Outpost/Models` | Projects, processes, containers, Docker's images, volumes and networks, and the two config files' types. |
| `Outpost/Services` | Process scanning, the tmux supervisor, Docker, Colima, Homebrew services, tunnels, `projects.yml`, updates, the capture helper and the network log. |
| `Outpost/Views` | The window, the popover, Settings, and `Theme.swift`. |
| `OutpostTests` | Unit tests. |
| `project.yml` | The XcodeGen definition of `Outpost.xcodeproj`. |
| `scripts/release.sh` | Cuts a release. See `CONTRIBUTING.md`. |
| `DESIGN.md` | The visual guideline. Read it before changing a view. |

## License

Apache License 2.0. See `LICENSE`.
