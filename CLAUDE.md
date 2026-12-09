# Outpost

A native macOS SwiftUI app that shows what each local project is running and starts or stops its stack.
`README.md` has the behaviour and both config files; `DESIGN.md` has the visual rules; `CONTRIBUTING.md` has
the code rules. Read `DESIGN.md` before changing a view.

## Build and test

```sh
xcodegen generate   # after adding or removing a file, or changing project.yml
xcodebuild test -project Outpost.xcodeproj -scheme Outpost -destination 'platform=macOS' -derivedDataPath <scratch>/dd
rm -rf ~/Library/Logs/Outpost/outpost-test   # the supervisor test leaves it
```

Use a derived data path outside the repo. Swift Testing prints the result; the XCTest line "Executed 0
tests" is normal.

## Running the app while working

The user works on this Mac and Outpost controls their real dev stack.

- Launch test builds in the background: `open -g <app>`. Wait about 2 seconds after a quit before `open`.
- Never trigger Stop, Kill, Stop all, Start, or the Colima button in the running app.
- The user's real config is `~/.config/outpost/projects.yml`. Changing a control in Settings rewrites it.
  Delete any `keybindings.json` you create for a test.
- Capture a window with `screencapture -x -o -l <window id>`; get the id from `CGWindowListCopyWindowInfo`.
  The menu bar item cannot be captured.
- Keys can be sent to the background app with `CGEvent.postToPid` and go to its key window. Clicks and
  scroll events sent that way are ignored.
- To reach a state that needs a click, edit the source temporarily (an `OUTPOST_TEST` environment check),
  build, capture, restore the file, and grep for `OUTPOST_TEST` before committing.

## Things that look wrong but are deliberate

- `projects.yml` and `keybindings.json` are polled by modification time: editors replace the file, which
  breaks a file-descriptor watch.
- tmux targets are ids (`$N`, `@N`), never names, because tmux matches names by prefix. tmux runs with
  `LC_CTYPE=en_US.UTF-8`; without it the tabs in `-F` output come back as `_`.
- `DockerClient` builds its URL and Host header by hand. The socket-path URL initialiser makes Docker
  answer 400.
- The store's loops start in `OutpostApp.init`, not in the window, so the menu bar stays live with the
  window closed.
- `colima_profile` is read once at launch.
- Copy the log is ⇧⌘C: a ⌘C shortcut would fire before the system's Copy.
