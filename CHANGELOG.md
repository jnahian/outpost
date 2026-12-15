# Changelog

## Unreleased

## 1.0.0-beta.7 - 2026-12-15

### Added

- Network: every connection on the Mac, inbound and outbound, with the process behind it, the host's name (from
  the TLS handshake or DNS), and the bytes each way, kept 90 days. Views by connection, process and host, a
  search and a range, and flags for a domain new to a process, an upload over 50 MB, and an unsigned binary. It
  needs a capture helper, installed once from the section with your password: a launchd daemon that runs
  Apple's tcpdump. No payload is stored.

## 1.0.0-beta.6 - 2026-12-10

### Changed

- The buttons in the menu bar popover show their name beside their icon again. The window keeps icon-only
  pills.

## 1.0.0-beta.5 - 2026-12-10

### Added

- A process started outside Outpost opens a log too: the file its output is redirected to, the pane of your
  own tmux it runs in, or a `.log` file it writes. When there is none, the pane says where its output goes.
- Projects can be added, edited and removed in the app: Add project in the Projects title row, and Edit (or Add to
  Outpost, for a project that is not in `projects.yml` yet) on the project's console. The editor writes the
  project's name, folder, processes, Docker services and environment to `projects.yml`.
- Docker › Volumes has a checkbox on each unused volume and a Prune for the ticked ones. Anonymous volumes start
  ticked; untick one to keep it, or tick a named one to prune it too.
- Updates show their progress: a banner in the window and the menu bar popover gives the bytes downloaded, the
  percentage and a bar, then "Installing…".
- Check for Updates asks Update Now, On Next Launch or Later. On Next Launch downloads the update and puts it in
  place when you quit Outpost; until then, Relaunch to Update in the banner, Settings and the Outpost menu
  installs it at once.

### Changed

- The Settings row at the bottom of the navigation has a gear icon and sits below the Colima button.
- Navigation rows and Settings pages have an icon before their name. Pill buttons show only an icon, with their
  name and key as a tooltip; Stop all on a project tile keeps its name, and
  the buttons on a process row in the console are text only.
- The project tiles sit in one row that scrolls sideways, so the console keeps its height however many projects
  there are.
- Views take every colour, size, spacing and radius from named tokens in `Theme.swift`, and share components for
  cards, tables, navigation rows, fields and errors. `DESIGN.md` is the reference for both, with the symbol for
  each action. Two 5 pt gaps became 6 pt; nothing else looks different.

## 1.0.0-beta.4 - 2026-12-09

### Added

- Health checks each configured project's Node version: what `.nvmrc`, `.node-version`, `.tool-versions` or
  `engines` in `package.json` asks for, against the Node a login shell runs in that folder.
- Health lists the keys `.env.example` has that `.env` and `.env.local` lack, per configured project. Only key
  names are shown.
- Health lists the Homebrew packages with a newer version, from `brew outdated` once a day.

### Changed

- Settings is split into pages, listed on the left of the Settings panel: General, Code folders, Tools,
  Docker, Stopping, Logs, Updates and Keyboard shortcuts.

## 1.0.0-beta.3 - 2026-12-09

### Added

- Docker's images, volumes, networks and build cache, as tabs in the Docker section, with their sizes, the
  containers that use each and their project. An image or volume no container uses has Remove; removing a
  volume asks first.

### Changed

- Settings is a section of the main window, opened from the row at the bottom of the sidebar, ⌘, or the
  popover, instead of a window of its own. Its key is `settings` in `keybindings.json`.
- A name that opens a log is blue and underlined under the pointer. A process Outpost didn't start has
  a white name, because Outpost has no log for it.

### Fixed

- A project in `projects.yml` had no Start button while anything else ran in its folder, such as an
  editor's helpers. It now shows amber with Start until Outpost runs all of its processes.
- A disabled button, such as Move to Trash while its project runs, now looks disabled.

## 1.0.0-beta.2 - 2026-12-09

### Added

- Services (⌘4): Homebrew's services with their ports, RAM and CPU, and start, stop and restart.
- Storage (⌘5): free disk, Docker's disk use with prune, and the build folders in your repositories by size,
  with Move to Trash.
- Health (⌘6): a checklist of the tools Outpost runs, Colima and Docker, `projects.yml`, memory, disk, and a
  stopped project's ports that something else holds, each with how to fix it.

## 1.0.0-beta.1 - 2026-12-09

The first 1.0 beta. From this one on, Outpost updates itself.

### Added

- Updates: Outpost installs a newer GitHub release and relaunches, checking every 6 hours. "Check for
  Updates…" in the Outpost menu and in Settings checks now. Turn it off with "Update automatically" in Settings.
  Updates from 0.1.0-beta.1 need one manual install, since that version has no updater.

### Changed

- The version is `1.0.0-beta.1`, and the app reports it in full, beta included, in place of `0.1.0`.
- The window's close, minimise and zoom buttons sit inside the navigation panel, and its rows line up with the
  content beside them.

## 0.1.0-beta.1 - 2026-12-09

The first beta.

### Added

- Keyboard shortcuts for the sections, the project list, the port search, the shown project and the log
  pane. `~/.config/outpost/keybindings.json` changes them without a relaunch.
- Settings window (⌘,) over `settings` in `projects.yml`: code folders, editor, terminal, Colima profile,
  the two confirmations, what Stop all stops, and the log cap.
- "Open in terminal" and "Open in editor" for a project.
- Restart for a started process, logs for containers, and a size cap on log files.
- Menu bar popover with the running projects, the top consumers, Start and Stop all, and launch at login.
- Log pane with terminal colours, search, pause and clear.
- Adopt, which writes an observed process into `projects.yml`.
- Cloudflare tunnels listed under the project that runs `cloudflared`.
- `projects.yml`, and Start for a configured project: processes run in tmux and outlive the app.
- Docker containers under their projects, and start and stop for the Colima VM.
- Project list and console with RAM and CPU, and Stop all.
- Ports view: every listening port with its process or container.
- The Glass design and `DESIGN.md`.
