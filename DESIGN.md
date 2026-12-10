# Outpost design guideline: Glass

Outpost is a dark console: translucent glass panels over a ground that glows, with dense data kept on
near-opaque panels so it stays readable. Source design: the Glass artboard at
https://claude.ai/artifact/SyCWwdnFmLxPJ1BhZ9Jn3N#artboard-Glass. Every token below lives in
`Outpost/Views/Theme.swift`, with the shared components; use those names, never raw values in a view.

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
  Restart, Stop) are text only. Every pill in the menu bar popover shows icon and title. Navigation and Settings rows,
  and the system buttons in Settings, show icon and title.

## Backdrop

Two radial glows over `ground`, drawn by `Backdrop`:

- Top left, 34% opacity. Teal `rgb(45, 212, 191)` when idle, drifting to orange `rgb(251, 146, 60)` as the
  total CPU of all projects goes from 0 to 90% of one core. The window itself shows how hard the Mac is working.
- Bottom right, blue `rgb(84, 120, 255)` at 30%. Constant.

The window has a hidden title bar so the backdrop runs to the top edge. The close, minimise and zoom buttons
sit inside the navigation panel, centred on the title row and in line with the panel's rows, and the first row
starts level with the content under the title row.

## Tokens

Every value a view needs is a name in `Theme.swift`. A view that needs a value with no name adds one there and a
row here, in the same change.

### Colour (`Theme`)

| Token | Value | Use |
| --- | --- | --- |
| `ground` | `#0B0F16` | Window ground, solid panels at 90%, pinned table headers |
| `logGround` | `#05070B` | Log pane |
| `text` | `#F2F4F8` | Primary text |
| `secondary` | `#AAB2C0` | Labels, branch, CPU, PID, uptime, disabled navigation |
| `code` | `#DFE5EE` | Monospaced values on glass (ports on a tile, tunnel URL), log text |
| `link` | `#9CC4FF` | Names that open a log, port numbers in the Ports table |
| `primary` | `#1B66D9` | Fill of a Start button, with white text |
| `danger` | `#FFB4AB` | Text of Kill, Stop and Remove on a row, errors, the dot of a failing health check |
| `red` | `#F87171` | `dangerBorder` (45%), and red in a log |
| `green` | `#4ADE80` | Running |
| `amber` | `#FBBF24` | Starting or stopping, or partly running (a configured process is down) |
| `grey` | `#6B7484` | Stopped |
| `purple`, `cyan` | `#D8B4FE`, `#67E8F9` | Log text only (ANSI magenta and cyan) |
| `popover` | `rgba(22, 28, 40, 0.78)` | Tint of the menu bar popover |

### Lines and fills (`Theme`)

White at a low opacity over the ground. Nothing else draws a line or a neutral fill.

| Token | White at | Use |
| --- | --- | --- |
| `divider` | 7% | Line above a table row, the line between Settings' page list and its form |
| `fill` | 10% | Pill fill, solid-panel border, a highlighted row (its log is open) |
| `track` | 14% | Track of a CPU bar |
| `selection` | 16% | Selected navigation row, selected tab pill |
| `stroke` | 20% | Pill border, the dashed border of the stopped message |

Glass takes its fill and border as numbers, because only glass varies them: 7% and 16%, 6% for an unselected
tile, 15% and 50% for the selected one.

### Type (`Theme`)

System font, 13 pt body. Monospaced is the system monospaced face at 12 pt.

| Token | Size and weight | Use |
| --- | --- | --- |
| `sectionTitle` | 22 semibold | Section title (Projects, Ports, Docker) |
| `consoleTitle` | 18 semibold | The selected project, over the console |
| `tileName` | 14 bold | Project name on a tile |
| `body` | 13 regular | Set once on the window and the popover |
| `detail` | 12 regular | Tile detail, navigation counts, captions under a panel |
| `label` | 11 semibold | Through `sectionLabel()`: uppercase, tracked 0.55, `secondary` |
| `mono` | 12 monospaced | Ports, paths, commands, images, errors, the log |

Bold in a row is `.fontWeight(.bold)` on body text: a container, service, image or check name. Digits in rows are
`.monospacedDigit()`.

### Spacing (`Space`)

| Token | pt | Use |
| --- | --- | --- |
| `stack` | 2 | A line over its detail, navigation rows, tab pills in their track |
| `group` | 4 | A group label over its rows, a caption's or error's inset beside a panel |
| `control` | 6 | Pills side by side, a panel's inset above and below its rows, lines in a list |
| `item` | 8 | Items in a row, a table header's padding |
| `row` | 10 | Inside a navigation row and the navigation panel, a menu bar tile |
| `gap` | 12 | Between panels, the window's padding, inside a tile |
| `section` | 14 | Between console groups, a card's height padding, the popover's padding |
| `panel` | 16 | Inside the console, the side padding of a card and a table row |
| `empty` | 28 | Around the message in an empty table |

### Radius (`Radius`)

| Token | pt | Use |
| --- | --- | --- |
| `panel` | 18 | Glass and solid panels |
| `tile` | 14 | Menu bar tiles |
| `inset` | 12 | The log, the problem banner, the stopped message |
| `row` | 10 | A navigation row, a highlighted table row |

Pills, fields and tab tracks are capsules.

### Metrics (`Metric`)

| Token | pt | Use |
| --- | --- | --- |
| `pill` | 30 | A pill button, the search field, the title row |
| `compactPill` | 26 | A pill in a row, the log's search field, a tab pill |
| `navRow` | 34 | A navigation or Settings page row |
| `tableRow` | 38 | Minimum height of a table row |
| `sidebar` | 190 | The navigation panel and Settings' page list |
| `iconColumn` | 18 | The column a navigation row's symbol sits in, so the names line up |
| `ramColumn`, `cpuColumn` | 76, 56 | RAM and CPU columns in every table that has them |
| `portsColumn`, `portsBesideLog` | 110, 60 | The ports column, and the same beside an open log |

A column width used by one table stays a number in that table.

## Components

Use these rather than rebuilding them from tokens. All are in `Theme.swift` unless noted.

### Surfaces

| Component | Look | Use |
| --- | --- | --- |
| `.glass()` | White 7% fill, white 16% border, radius 18, soft drop shadow | Navigation, tiles, cards, the problem banner (radius `inset`) |
| `.glass(fill: 0.15, border: 0.5)` | Brighter fill and border | The selected project tile |
| `.solidPanel()` | `ground` at 90%, `fill` border, radius 18 | The console, tables, Settings |
| `.card()` | `.glass()` with `panel` side and `section` height padding | The card at the top of Docker (Colima), Storage and Health: bold title, `secondary` detail, one pill on the right |
| `.tablePanel()` | `.solidPanel()` filling the column, rows inset by `control` | A list that is not a `DataTable` (Docker containers, Health) |
| `.logWell()` | `logGround`, radius `inset` | The log, and the message that stands in for one |

### Tables

- `DataTable { rows } header: { columns }`: a solid panel with a header pinned over scrolling rows. The header
  gets `sectionLabel()`, `item` padding and the `ground` behind it. Ports, Services, Storage's build folders and
  Docker's inventory lists.
- `.tableRow()`: at least 38 pt tall with a `divider` above. Every table row.
- `.rowHighlight(on)`: `fill` behind the row whose log is open, radius `row`.
- `EmptyMessage("…")`: `secondary`, padded `empty`. What a table says with no rows.
- A table's columns are an `HStack(spacing: Space.item)` with `panel` side padding, `.monospacedDigit()` and
  `.lineLimit(1)`: the same function builds the header and every row, so they line up.

### Controls

- **Pill button** (`CapButtonStyle`): 30 pt tall, 12 pt side padding, fully rounded. `compact` is 26 pt tall
  with 8 pt padding, for buttons inside rows.
  - `.normal`: `fill`, `stroke` border. Stop all, Restart, Stop Colima, Copy URL.
  - `.primary`: `primary` fill, white semibold text. Start, Start Colima, Open Outpost, and Save in the project
    editor.
  - `.danger`: `fill`, `danger` text, `dangerBorder`. Kill, Remove, Prune, Move to Trash, and Stop in the Ports
    table.
  - Disabled, the whole pill is at 40% opacity; pressed, 70%.
  - It shows only the label's icon. Give it `Button(title, systemImage:)` and `.help(title)`, or
    `.help(store.keys.tip(title, action))` when it has a key. `titled: true` keeps the title: Stop all on a
    project tile. `.environment(\.pillTitles, true)` keeps every title below it: the menu bar popover. The process-row pills in the console (Adopt, Kill, Restart, Stop) are text only: a plain
    `Button(title)`, which has no icon to reduce to.
- **Start and Stop all** (`StartButton`, `StopAllButton`): the project's one button, on tiles, the console and
  the popover. Stop all asks first unless `confirm_stop_all` is false.
- **Link** (`LinkButtonStyle`): `link`, underlined under the pointer. A name that opens a log.
- **Navigation row** (`NavRowStyle(selected:)`): 34 pt tall, `row` padding, `selection` fill while selected.
  The navigation (its symbol in `secondary` in an 18 pt `iconColumn` before the name) and Settings' page list
  (a `Label`).
- **Field** (`.pillField()`): a plain text field in a pill, 30 pt; `compact: true` is 26 pt, beside compact pills.
- **Tab switch**: pills of `compactPill` height in a `.pillTrack()` with `stack` padding; the selected one is
  filled `selection`. Docker's lists.
- **Status dot** (`StatusDot`): 8 pt circle. It glows in its own colour on glass (tiles, Colima) and is flat
  inside tables.
- **CPU bar**: 4 pt tall capsule, `track`, filled `green`, full at 40% of one core. On a tile.
- **Section label** (`.sectionLabel()`): over a group of rows or a table column.
- **Error** (`ErrorText("…")`): what a command printed, in `mono` and `danger`, selectable. Over a panel with
  `group` side inset, or in a glass banner under the title row.
- **Key without a button** (`KeyCommand`): a shortcut for an action that has no button on screen.

### Symbols

One SF Symbol per action, the same wherever the action appears. A new action reuses a symbol from this table
when it means the same thing, or adds a row.

| Action | Symbol |
| --- | --- |
| Start, Resume | `play.fill` |
| Stop, Stop all | `stop.fill` |
| Pause | `pause.fill` |
| Restart, Check again, Measure again | `arrow.clockwise` |
| Kill | `xmark.octagon` |
| Remove, Move to Trash, Remove from Outpost | `trash` |
| Prune | `scissors` |
| Clear | `eraser` |
| Copy | `doc.on.doc` |
| Copy URL | `link` |
| Copied (after a click) | `checkmark` |
| Add (project, process, variable), Add to Outpost | `plus` |
| Edit | `pencil` |
| Save | `checkmark` |
| Cancel | `xmark` |
| Choose a folder | `folder` |
| Open in editor | `chevron.left.forwardslash.chevron.right` |
| Open in terminal | `terminal` |
| Open Outpost | `macwindow` |
| Settings | `gearshape` |
| Add Folder… (Settings) | `folder.badge.plus` |
| Open projects.yml | `doc.text` |
| Edit keybindings.json | `keyboard` |
| Check for Updates | `arrow.down.circle` |
| Install capture helper | `lock.shield` |
| Relaunch to Update | `arrow.clockwise` |

Sections and Settings pages have their own symbol (`WindowSection.icon`, `SettingsView.Page.icon`).

## Layout

One window, two columns: a 190 pt glass navigation panel and the main column.

- **Navigation**: Projects, Ports, Docker, Services, Storage, Health and Network, each with its symbol in `secondary` in an
  18 pt column before the name, and each but Storage with a live count on the right. Health's count is the checks that need attention, Network's the flags of the last 24 hours. At the bottom, the Colima pill (dot, state, click to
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
  - An update being downloaded or installed is a glass banner under the title row, in every section: the
    `arrow.down.circle` symbol in `secondary`, what is happening with the bytes received and the percentage, and a
    linear progress bar tinted `primary` (indeterminate until the size is known, and while unpacking). An update
    kept for the next launch says so, with a compact `.primary` Relaunch to Update pill on the right.
- **Ports** and the **Docker** container list: a solid panel with an uppercase header row, rows 38 pt tall,
  a white 7% line above each row, 16 pt side padding.
- **Docker**: a glass Colima card (dot, state, profile and resources, one button), then a tab switch (Containers,
  Images, Volumes, Networks, Build cache) above a solid panel with the chosen list. The switch is a white 10%
  capsule track with 2 pt padding holding 26 pt pills; the selected pill is filled white 16%. Images, volumes,
  networks and build cache share one column layout, networks by name and the rest largest first: the name in bold
  (an untagged image or anonymous volume: its short ID in monospace and a `secondary` word), project, the
  containers using it in `secondary` ("(stopped)" after a stopped one), size or driver, a relative date, then a
  `.danger` Remove pill on images and volumes, disabled while any container uses it. Volumes puts a system
  checkbox before each name (off while a container uses the volume) and one in the header that ticks every
  unused volume, under a glass card with the count and size ticked, a `secondary` line, and a `.danger` Prune.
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
- **Network**: a glass card with the capture's dot (green recording, amber installed but no file yet, grey not
  installed), what it records in `secondary`, and a `.primary` Install capture helper or a `.danger` Remove capture
  helper; then two tab switches on one line, Connections, Processes, Hosts and Flags on the left and 24 hours, 7
  days and 90 days on the right, above a `DataTable`. A search field in the title row filters by process, host or
  address. Connections: time, process in bold (with "via" the daemon in `secondary`), direction, host and port in
  monospace `code`, TCP or QUIC, sent and received. Processes and Hosts: name in bold, connections, hosts or
  processes, bytes each way, first seen; Processes adds the signature. Flags: time, the flag in bold `amber`,
  process, and what happened.

## Menu bar

The menu bar item is the icon and the count of running projects. Its popover (`MenuBarView`) is 320 pt wide,
tinted `rgba(22, 28, 40, 0.78)`, with 14 pt padding and 12 pt gaps, and its pills show icon and title: a Colima row with a compact button, the
update banner while an update downloads or waits for the quit,
two-column glass project tiles (radius 14: dot and name, RAM, Start or Stop all), a "Top consumers" list of the
five heaviest processes with RAM and CPU, a Launch at login switch, and a full-width `.primary` Open Outpost
button.
