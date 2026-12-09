# Contributing

Outpost is a personal tool. These are the rules its own code follows.

## Setup

Install the tools in the README's Requirements, then:

```sh
xcodegen generate
open Outpost.xcodeproj
```

Run `xcodegen generate` again after adding or removing a source file or changing `project.yml`, and commit
the regenerated `Outpost.xcodeproj` with the change.

## Before a commit

```sh
xcodebuild test -project Outpost.xcodeproj -scheme Outpost -destination 'platform=macOS' -derivedDataPath build
rm -rf ~/Library/Logs/Outpost/outpost-test
```

The build has no warnings; keep it that way.

## Code

- **Write the least that does the job.** No abstraction for code used once, no option nobody asked for, no
  handling of states that cannot happen.
- **Keep diffs small.** Do not refactor or reformat code next to the change.
- **One store.** Views read `AppStore` and call its methods. Services (`Outpost/Services`) do not know about
  views or the store.
- **Follow `DESIGN.md` in views.** Use the names in `Theme.swift`, never raw colours or sizes.
- **Comments say why**, or what a reader cannot see from the code. One line where possible.
- **A new setting** is an optional field on `Config.Settings` with its default applied where it is read, a
  row in `SettingsView`, and a row in the README's table.
- **A new shortcut** is a case of `KeyAction` with its title and default. Settings and the template file pick
  it up from there; add it to the README's table.
- **Tests** cover parsing, mapping and the supervisor. Add one for new logic of that kind. Views are checked
  by running the app.

## Releases

A release is a GitHub release tagged `v<version>`, with a DMG that has `Outpost.app` at its root.
`MARKETING_VERSION` in `project.yml` must be the same `<version>`: the updater compares the two, and it refuses
a download whose version differs from its tag. Betas are versions such as `1.0.0-beta.2`.

## Commits

One commit per piece of work, with a subject in the imperative ("Add the settings window") and a body when
the reason is not obvious. Add the change to `CHANGELOG.md` under Unreleased.
