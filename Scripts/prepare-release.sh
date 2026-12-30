#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -ne 2 ]]; then
    echo "Usage: bash Scripts/prepare-release.sh <commit> <version>" >&2
    exit 2
fi

commit="$(git rev-parse --verify "$1^{commit}")"
version="$2"
team="${LYRICSCREEN_TEAM_ID:?Set LYRICSCREEN_TEAM_ID to the Apple Developer team ID}"
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || { echo "Invalid Apple Developer team ID" >&2; exit 2; }
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid version" >&2; exit 2; }
[[ "$(git rev-parse HEAD)" == "$commit" ]] || { echo "HEAD must be the selected commit" >&2; exit 1; }
[[ -z "$(git status --porcelain --untracked-files=normal)" ]] || { echo "Working tree must be clean" >&2; exit 1; }
if git rev-parse --verify --quiet "refs/tags/v$version" >/dev/null; then
    echo "Tag v$version already exists" >&2; exit 1
fi
packages="$PWD/build/release-packages"
project=(-project LyricScreen.xcodeproj -scheme LyricScreen -configuration Release
    -clonedSourcePackagesDirPath "$packages" -disableAutomaticPackageResolution)
settings="$(xcodebuild "${project[@]}" -showBuildSettings)"
configured_version="$(printf '%s\n' "$settings" | awk '$1 == "MARKETING_VERSION" { print $3; exit }')"
[[ "$configured_version" == "$version" ]] || { echo "Project version does not match $version" >&2; exit 1; }

output="$PWD/build/release-$version"
[[ ! -e "$output" ]] || { echo "Output already exists: $output" >&2; exit 1; }
mkdir -p "$output"
archive="$output/LyricScreen.xcarchive"
exported="$output/exported"
options="$output/ExportOptions.plist"
/usr/libexec/PlistBuddy -c 'Add :method string developer-id' "$options"
/usr/libexec/PlistBuddy -c 'Add :destination string export' "$options"
/usr/libexec/PlistBuddy -c 'Add :signingStyle string automatic' "$options"
/usr/libexec/PlistBuddy -c "Add :teamID string $team" "$options"

xcodebuild "${project[@]}" \
    -destination 'generic/platform=macOS' -archivePath "$archive" \
    DEVELOPMENT_TEAM="$team" ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO archive
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$exported" -exportOptionsPlist "$options"
app="$exported/LyricScreen.app"
[[ -d "$app" ]] || { echo "Exported app not found" >&2; exit 1; }
adapter="$app/Contents/Resources/MediaRemoteAdapter/MediaRemoteAdapter.framework/MediaRemoteAdapter"
sparkle="$app/Contents/Frameworks/Sparkle.framework"
[[ -f "$adapter" ]] || { echo "MediaRemote adapter missing" >&2; exit 1; }
[[ -d "$sparkle" ]] || { echo "Sparkle framework missing" >&2; exit 1; }
[[ -f "$app/Contents/Resources/Sparkle-LICENSE.txt" ]]
has_developer_id_signature() {
    local details
    details="$(codesign -dvvv "$1" 2>&1)" || return 1
    grep -q '^Authority=Developer ID Application:' <<< "$details" &&
        grep -q "^TeamIdentifier=$team$" <<< "$details"
}

# Export signs standard nested code but can leave the Mach-O adapter under
# Resources ad-hoc signed. Inspect the export before changing any signatures.
has_developer_id_signature "$app" || { echo "Exported app does not have the expected Developer ID signature" >&2; exit 1; }
has_developer_id_signature "$sparkle" || { echo "Sparkle does not have the expected Developer ID signature" >&2; exit 1; }
if ! has_developer_id_signature "$adapter" || ! codesign --verify --strict "$adapter"; then
    identity="$(codesign -dvvv "$app" 2>&1 | sed -n 's/^Authority=\(Developer ID Application:.*\)$/\1/p' | head -n 1)"
    [[ -n "$identity" ]] || { echo "Developer ID Application identity not found" >&2; exit 1; }
    codesign --force --sign "$identity" --timestamp --options runtime "$adapter"
    # Resources are sealed by the outer app signature; sign the outer app last.
    # Preserve its identifier, requirements, and entitlements.
    codesign --force --sign "$identity" --timestamp --options runtime \
        --preserve-metadata=identifier,requirements,entitlements,flags "$app"
fi

codesign --verify --strict --verbose=2 "$adapter"
codesign --verify --deep --strict --verbose=2 "$app"
for binary in "$app" "$adapter" "$sparkle"; do
    has_developer_id_signature "$binary" || { echo "Unexpected signature: $binary" >&2; exit 1; }
done
for architecture in arm64 x86_64; do
    xcrun lipo -verify_arch "$architecture" "$app/Contents/MacOS/LyricScreen"
    xcrun lipo -verify_arch "$architecture" "$adapter"
    xcrun lipo -verify_arch "$architecture" "$sparkle/Sparkle"
done
[[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" == "$version" ]]
mkdir "$output/image"
ditto "$app" "$output/image/LyricScreen.app"
ln -s /Applications "$output/image/Applications"
dmg="$output/LyricScreen.dmg"
hdiutil create -volname LyricScreen -srcfolder "$output/image" -format UDZO "$dmg"
xcrun notarytool submit "$dmg" --keychain-profile "${LYRICSCREEN_NOTARY_PROFILE:-LyricScreen-notary}" --wait
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
hdiutil verify "$dmg"
shasum -a 256 "$dmg" | tee "$output/SHA256.txt"
printf '%s\n' "$commit" > "$output/source-commit.txt"
printf '\nPrepared %s from %s\nCheck the installation and upgrade manually before publishing.\n' "$dmg" "$commit"
