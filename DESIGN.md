# Outpost design guideline: Glass

Outpost is a dark console: translucent glass panels over a ground that glows, with dense data kept on
near-opaque panels so it stays readable. Source design: the Glass artboard at
https://claude.ai/artifact/SyCWwdnFmLxPJ1BhZ9Jn3N#artboard-Glass. Every token below lives in
`Outpost/Views/Theme.swift`; use those names, never raw values in a view.

## Rules

- **Dark only.** There is no light variant.
- **Glass for chrome, solid for data.** Navigation, project tiles and status cards are glass. Tables, the
  project console and the log sit on solid panels.
- **One pill button for every action.** Blue fill means "start something", red text means "destroy something",
  plain means everything else.
- **Colour carries state, never decoration.** Green is running, amber is in transition, grey is stopped.
- **Numbers and identifiers are monospaced** (ports, paths, commands, images), and digits elsewhere are tabular.
- **No emoji. Pills are icons, named by a tooltip.** A pill button shows only its SF Symbol
  (`Button(title, systemImage:)`) and its title as a tooltip, with the key after it when it has one ("Open in
  editor (⌘E)"). Stop all on a project tile keeps its title, and the pills on a process row in the console (Adopt, Kill,
  Restart, Stop) are text only. Navigation and Settings rows,
  and the system buttons in Settings, show icon and title.

## Colour

| Token | Value | Use |
| --- | --- | --- |
| `ground` | `#0B0F16` | Window ground, solid panels at 90% |
| `logGround` | `#05070B` | Log pane |
| `text` | `#F2F4F8` | Primary text |
| `secondary` | `#AAB2C0` | Labels, branch, CPU, PID, uptime, disabled navigation |
| `code` | `#DFE5EE` | Monospaced values on glass (ports on a tile, tunnel URL) |
| `link` | `#9CC4FF` | Names that open a log, port numbers in the Ports table |
| `primary` | `#1B66D9` | Fill of a Start button, with white text |
| `danger` | `#FFB4AB` | Text of Kill and Stop on a row, border `#F87171` at 45%, and the dot of a failing health check |
| `green` | `#4ADE80` | Running |
| `amber` | `#FBBF24` | Starting or stopping, or partly running (a configured process is down) |
| `grey` | `#6B7484` | Stopped |

Lines and fills on top of the ground are white at low opacity: 7% row dividers, 10% solid-panel border and
pill fill, 14% track of a bar, 16% glass border and selected navigation row, 20% pill border.

## Backdrop

Two radial glows over `ground`, drawn by `Backdrop`:

- Top left, 34% opacity. Teal `rgb(45, 212, 191)` when idle, drifting to orange `rgb(251, 146, 60)` as the
  total CPU of all projects goes from 0 to 90% of one core. The window itself shows how hard the Mac is working.
- Bottom right, blue `rgb(84, 120, 255)` at 30%. Constant.

The window has a hidden title bar so the backdrop runs to the top edge. The close, minimise and zoom buttons
sit inside the navigation panel, centred on the title row and in line with the panel's rows, and the first row
starts level with the content under the title row.

## Type

System font, 13 pt body. Monospaced is the system monospaced face at 12 pt.

| Role | Size and weight |
| --- | --- |
| Section title (Projects, Ports, Docker) | 22 semibold |
| Console title (the selected project) | 18 semibold |
| Tile name | 14 bold |
| Body | 13 regular |
| Tile detail, navigation counts | 12 regular |
| Group and column label (`sectionLabel()`) | 11 semibold, uppercase, tracked, `secondary` |

## Surfaces

| Surface | Modifier | Look |
| --- | --- | --- |
| Glass | `.glass()` | White 7% fill, white 16% border, radius 18, soft drop shadow |
| Selected glass tile | `.glass(fill: 0.15, border: 0.5)` | Brighter fill and border |
| Solid panel | `.solidPanel()` | `ground` at 90%, white 10% border, radius 18 |
| Navigation row, selected | | White 16% fill, radius 10, 34 pt tall |

Gaps between panels are 12 pt, and the window padding is 12 pt. Padding inside a tile is 12 pt, inside the
console 16 pt.

## Controls

- **Pill button** (`CapButtonStyle`): 30 pt tall, 12 pt side padding, fully rounded. `compact` is 26 pt tall
  with 8 pt padding, for buttons inside rows.
  - `.normal`: white 10% fill, white 20% border. Stop all, Restart, Stop Colima, Copy URL.
  - `.primary`: `primary` fill, white semibold text. Start, Start Colima, Open Outpost, and Save in the project
    editor.
  - `.danger`: normal fill, `danger` text, red border. Kill, and Stop in the Ports table.
  - Disabled, the whole pill is at 40% opacity.
- **Status dot** (`StatusDot`): 8 pt circle. It glows in its own colour on glass (tiles, Colima) and is flat
  inside tables.
- **CPU bar**: 4 pt tall, white 14% track, filled in the status colour, full at 40% of one core.
- **Search field**: the same pill shape as a button, 240 pt wide, in the title row.

## Layout

One window, two columns: a 190 pt glass navigation panel and the main column.

- **Navigation**: Projects, Ports, Docker, Services, Storage and Health, each with its symbol in `secondary` in an
  18 pt column before the name, and each but Storage with a live count on the right. Health's count is the checks that need attention. At the bottom, the Colima pill (dot, state, click to
  start or stop), then a Settings row like the others with a gear before its name.
- **Settings**: a solid panel. On the left, a 190 pt list of its pages (General, Code folders, Tools, Docker,
  Stopping, Logs, Updates, Keyboard shortcuts), rows like the navigation's; a white 7% line; then the chosen
  page as the system grouped form with its background hidden, at most 680 pt wide.
- **Title row**: section title, then totals in `secondary` ("4 running, 2.3 GB, 7% CPU"). On Projects, an Add
  project pill on the right.
- **Projects**: one row of glass tiles, 220 pt wide, heaviest first, that scrolls sideways and brings the selected
  tile into view; then the solid console for the selected tile. With nothing picked, the first tile is selected.
  - Tile: dot and name, branch, ports as `:3000 :3001` (each opens localhost), RAM and CPU, CPU bar, one button.
  - Console: name, path, branch and totals, with an Edit pill (Add to Outpost for a project not in `projects.yml`)
    before Open in editor; then groups under uppercase labels. A process row is the name,
    ports, RAM, CPU, PID, uptime and Kill, with the command in monospace on a second line. A container row is
    dot, name, ports, RAM, CPU, state and its buttons.
  - A project from `projects.yml` gets a `.primary` Start pill (`StartButton`) while it is stopped or partly
    running, reading "Starting" with an amber dot while it starts. Stopped, its console shows a dashed, centred
    message. A process Outpost runs in tmux has `[supervised]` after its command and Stop in place of Kill.
  - An observed process has a normal Adopt pill before Kill, until its command is in `projects.yml`.
  - In the console, a supervised process's name and a container's name are `LinkButtonStyle`: `link`,
    underlined under a pointing hand. An observed process's name is a link too: its log is the file
    or tmux pane its output goes to, or, in the log pane's place, a line in `secondary` saying why there is none.
  - Clicking a supervised process's name opens its log on the right half of the console and tints its row
    white 10%. The log pane is `logGround`, radius 12, monospace 12 pt at 1.6 line height, under a "Log: name"
    label with the `tmux attach` command and a Copy pill opposite, then search, Pause and Clear. While it is
    open, process rows drop PID and uptime, and container rows drop the state. A container's name opens its
    log the same way, with `docker logs -f name` as the command. A supervised process that is in
    `projects.yml` has a normal Restart pill before Stop.
  - Tunnels are a group of their own: `https://host` in `code`, "forwards to localhost:port" below, and a
    Copy URL pill that reads "Copied" after a click. The hostname also follows the ports on the tile.
  - The project editor is a 680 by 600 pt sheet on `ground`: the system grouped form with its background hidden,
    sections Name and Folder (with a compact Choose… pill), Processes (name, command, folder in monospace, a
    compact `.danger` Remove per row, a compact Add process pill), Docker, and Environment; then a bar under a white
    7% line with a `.danger` Remove from Outpost when the project is in `projects.yml`, why Save is off in
    `secondary` (or a failed write in `danger`), Cancel and a `.primary` Save.
  - A problem (`projects.yml` does not parse, a start failed) is a glass banner under the title row, monospaced,
    in `danger`.
- **Ports** and the **Docker** container list: a solid panel with an uppercase header row, rows 38 pt tall,
  a white 7% line above each row, 16 pt side padding.
- **Docker**: a glass Colima card (dot, state, profile and resources, one button), then a tab switch (Containers,
  Images, Volumes, Networks, Build cache) above a solid panel with the chosen list. The switch is a white 10%
  capsule track with 2 pt padding holding 26 pt pills; the selected pill is filled white 16%. Images, volumes,
  networks and build cache share one column layout, networks by name and the rest largest first: the name in bold
  (an untagged image or anonymous volume: its short ID in monospace and a `secondary` word), project, the
  containers using it in `secondary` ("(stopped)" after a stopped one), size or driver, a relative date, then a
  `.danger` Remove pill on images and volumes, disabled while any container uses it.
- **Services**: Homebrew's services in a solid panel, like the container list: dot and name, ports, RAM, CPU
  (the service's process and those under it), status, then Stop and Restart or Start. A service that runs as
  root has no buttons. Under the panel, a 12 pt `secondary` line says that Start and Stop also change the start
  at login.
- **Storage**: a glass card with the free disk in bold, the build folders' total below in `secondary`, and a
  Measure again pill. Under it a solid panel of Docker's four `docker system df` lines (type, count, size,
  reclaimable, a `.danger` Prune), then a solid panel of build folders, largest first: project in bold, the
  folder's path in monospace `code`, size, when it changed, and a `.danger` Move to Trash, disabled while the
  project runs.
- **Health**: a glass card with how many checks need attention and a Check again pill, above a solid panel with a
  row per check: status dot (green passes, amber needs attention, `danger` fails, grey is not set up and not
  needed), the check's name in bold, what it found, and under that the command that fixes it in monospace `code`.

## Menu bar

The menu bar item is the icon and the count of running projects. Its popover (`MenuBarView`) is 320 pt wide,
tinted `rgba(22, 28, 40, 0.78)`, with 14 pt padding and 12 pt gaps: a Colima row with a compact button,
two-column glass project tiles (radius 14: dot and name, RAM, Start or Stop all), a "Top consumers" list of the
five heaviest processes with RAM and CPU, a Launch at login switch, and a full-width `.primary` Open Outpost
button.
