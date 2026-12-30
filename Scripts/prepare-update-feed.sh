#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -ne 2 || ! "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Usage: bash Scripts/prepare-update-feed.sh <version> <release-notes-file>" >&2
    exit 2
fi

version="$1"
notes="$2"
output="$PWD/build/release-$version"
dmg="$output/LyricScreen.dmg"
tools="$PWD/build/release-packages/artifacts/sparkle/Sparkle/bin"
account=com.yoonho.LyricScreen
prefix="https://github.com/SonYoonho/LyricScreen/releases/download/v$version/"

[[ -f "$notes" && -f "$dmg" && -f "$output/SHA256.txt" && -f "$output/source-commit.txt" ]] || {
    echo "Prepare and notarize the release DMG first, and provide a release notes file" >&2; exit 1
}
(cd "$output" && shasum -a 256 -c SHA256.txt)
xcrun stapler validate "$dmg"
[[ "$("$tools/generate_keys" --account "$account" -p)" == "$(plutil -extract SUPublicEDKey raw LyricScreen/Info.plist)" ]] || {
    echo "The local Sparkle key does not match the app's public key" >&2; exit 1
}

work="$(mktemp -d "$output/appcast-work.XXXXXX")"
cp "$dmg" "$work/LyricScreen.dmg"
cp "$notes" "$work/LyricScreen.md"
"$tools/generate_appcast" --account "$account" --maximum-deltas 0 --embed-release-notes \
    --download-url-prefix "$prefix" --full-release-notes-url 'https://github.com/SonYoonho/LyricScreen/releases' "$work"
feed="$work/appcast.xml"
"$tools/sign_update" --account "$account" --verify "$feed"
[[ "$(xmllint --xpath 'string(/rss/channel/item/enclosure/@url)' "$feed")" == "${prefix}LyricScreen.dmg" ]]
[[ "$(xmllint --xpath 'string(/rss/channel/*[local-name()="bundleIdentifier"])' "$feed")" == "$account" ]]
[[ "$(xmllint --xpath 'string(/rss/channel/item/*[local-name()="shortVersionString"])' "$feed")" == "$version" ]]
signature="$(xmllint --xpath 'string(/rss/channel/item/enclosure/@*[local-name()="edSignature"])' "$feed")"
[[ -n "$signature" ]]
"$tools/sign_update" --account "$account" --verify "$dmg" "$signature"
cp "$feed" "$output/appcast.xml"
printf 'Prepared %s. Publish the matching release before merging the feed.\n' "$output/appcast.xml"
