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

With the changes under Unreleased in `CHANGELOG.md`, committed and pushed, run:

```sh
scripts/release.sh 1.0.0-beta.2
```

It sets `MARKETING_VERSION` and the build number, dates the changelog, runs the tests, and builds a universal
DMG. Then it commits "Release <version>", tags `v<version>`, pushes both, and publishes the GitHub release with
the changelog section and install steps as its notes. A version with a `-` is a prerelease. It refuses to start
off `main`, with uncommitted changes, with `main` not pushed, or with nothing under Unreleased. If it stops
before the commit, `git checkout .` undoes its edits.

Every Outpost with "Update automatically" on installs the new release within 6 hours, prereleases included.
The updater refuses a DMG whose app version differs from its tag, which is why the script sets both from the
one argument.

## Commits

One commit per piece of work, with a subject in the imperative ("Add the settings window") and a body when
the reason is not obvious. Add the change to `CHANGELOG.md` under Unreleased.
