#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -ne 3 ]]; then
    echo "Usage: bash Scripts/prepare-release-draft.sh <commit> <version> <release-notes-file>" >&2
    exit 2
fi
commit="$(git rev-parse --verify "$1^{commit}")"
version="$2"
notes="$3"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
[[ "$(git rev-parse HEAD)" == "$commit" ]] || { echo "HEAD must be the selected commit" >&2; exit 1; }
[[ -f "$notes" ]] || { echo "Release notes not found" >&2; exit 1; }
output="$PWD/build/release-$version"
dmg="$output/LyricScreen.dmg"
[[ -f "$dmg" && -f "$output/SHA256.txt" && -f "$output/source-commit.txt" ]] || { echo "Prepare the release first" >&2; exit 1; }
[[ "$(< "$output/source-commit.txt")" == "$commit" ]] || { echo "Artifact was built from a different commit" >&2; exit 1; }
(cd "$output" && shasum -a 256 -c SHA256.txt)
remote_commit="$(git ls-remote origin refs/heads/main | awk '{print $1}')"
[[ "$remote_commit" == "$commit" ]] || { echo "Selected commit must be current origin/main" >&2; exit 1; }
[[ -z "$(git ls-remote origin "refs/tags/v$version")" ]] || { echo "Remote tag already exists" >&2; exit 1; }
gh auth status >/dev/null
bash Scripts/prepare-update-feed.sh "$version" "$notes"
checksum="$(shasum -a 256 "$dmg" | awk '{print $1}')"
VERSION="$version" CHECKSUM="$checksum" perl -pe '
    s/^  version "[^"]+"$/  version "$ENV{VERSION}"/;
    s/^  sha256 "[0-9a-f]+"$/  sha256 "$ENV{CHECKSUM}"/;
    print "  auto_updates true\n" if /^  depends_on / && ! $has_auto_updates;
    $has_auto_updates = 1 if /^  auto_updates /;
' Casks/lyricscreen.rb > "$output/lyricscreen.rb"
gh release create "v$version" "$dmg" --repo SonYoonho/LyricScreen \
    --draft --target "$commit" --title "LyricScreen $version" --notes-file "$notes"
echo "Draft created. Publish and verify the download before submitting the prepared appcast and cask in $output."
