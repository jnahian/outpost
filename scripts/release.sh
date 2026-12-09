#!/bin/bash
# Cuts a release: sets the version, dates the changelog, tests, builds a universal DMG, then commits, tags,
# pushes and publishes it on GitHub, where every Outpost's updater finds it.
# Usage: scripts/release.sh 1.0.0-beta.2
set -euo pipefail
cd "$(dirname "$0")/.."

die() { echo "release: $*" >&2; exit 1; }

version=${1:-}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || die "usage: scripts/release.sh <version>, such as 1.0.0-beta.2"
tag=v$version
[[ $(git branch --show-current) == main ]] || die "release from main"
[[ -z $(git status --porcelain) ]] || die "commit or stash your changes first"
git fetch -q origin main
[[ $(git rev-parse HEAD) == $(git rev-parse origin/main) ]] || die "main and origin/main differ: push or pull first"
! git rev-parse -q --verify "refs/tags/$tag" >/dev/null || die "$tag exists"
gh auth status >/dev/null 2>&1 || die "log in with gh auth login"
notes=$(awk '/^## Unreleased/ { on = 1; next } /^## / { if (on) exit } on' CHANGELOG.md)
[[ -n ${notes//[$'\n ']/} ]] || die "CHANGELOG.md has nothing under Unreleased"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo "If this stops before the commit, git checkout . undoes its edits."

build=$(( $(sed -n 's/.*CURRENT_PROJECT_VERSION: "\([0-9]*\)".*/\1/p' project.yml) + 1 ))
sed -i '' -e "s/MARKETING_VERSION: \"[^\"]*\"/MARKETING_VERSION: \"$version\"/" \
          -e "s/CURRENT_PROJECT_VERSION: \"[0-9]*\"/CURRENT_PROJECT_VERSION: \"$build\"/" project.yml
awk -v heading="## $version - $(date +%F)" '{ print } /^## Unreleased$/ { print ""; print heading }' CHANGELOG.md > "$work/CHANGELOG.md"
cp "$work/CHANGELOG.md" CHANGELOG.md
xcodegen generate --quiet

echo "Testing…"
xcodebuild test -project Outpost.xcodeproj -scheme Outpost -destination 'platform=macOS' -derivedDataPath "$work/dd" -quiet
rm -rf ~/Library/Logs/Outpost/outpost-test
echo "Building…"
xcodebuild build -project Outpost.xcodeproj -scheme Outpost -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$work/dd" -quiet
app=$work/dd/Build/Products/Release/Outpost.app
built=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
[[ $built == "$version" ]] || die "the app says $built, not $version"   # the updater would refuse it

# The DMG the updater reads: Outpost.app at its root, beside a link to Applications.
mkdir "$work/dmg"
ditto "$app" "$work/dmg/Outpost.app"
ln -s /Applications "$work/dmg/Applications"
dmg=$work/Outpost-$version.dmg
hdiutil create -quiet -volname Outpost -srcfolder "$work/dmg" -fs APFS -format UDZO "$dmg"
sum=$(shasum -a 256 "$dmg" | cut -d ' ' -f 1)

git add project.yml CHANGELOG.md Outpost.xcodeproj
git commit -q -m "Release $version" -m "Sets the build number to $build and dates the changelog."
git tag -a "$tag" -m "Outpost $version"
git push -q origin main "$tag"

cat > "$work/notes.md" <<EOF
$notes

## Install

1. Open \`Outpost-$version.dmg\` and drag Outpost to Applications. An Outpost from 1.0.0-beta.1 on updates itself.
2. The app is not notarized. On first launch macOS blocks it: open System Settings, Privacy & Security, and choose "Open Anyway". Or run \`xattr -dr com.apple.quarantine /Applications/Outpost.app\`.

Requires macOS 14.4 or later, on Apple silicon or Intel. tmux is needed to start projects; Colima and the \`docker\` CLI for the Docker features.

SHA-256: \`$sum\`
EOF
prerelease=""
[[ $version == *-* ]] && prerelease=--prerelease
gh release create "$tag" --verify-tag ${prerelease:+"$prerelease"} --title "Outpost $version" --notes-file "$work/notes.md" "$dmg"
