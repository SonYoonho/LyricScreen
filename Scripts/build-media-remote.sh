#!/bin/bash
set -euo pipefail

: "${SRCROOT:?This script is run by Xcode.}"
: "${TARGET_BUILD_DIR:?}"
: "${UNLOCALIZED_RESOURCES_FOLDER_PATH:?}"
: "${MACOSX_DEPLOYMENT_TARGET:?}"
: "${ARCHS:?}"

vendor="$SRCROOT/LyricScreen/Vendor/mediaremote-adapter"
resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
adapter="$resources/MediaRemoteAdapter"
framework="$adapter/MediaRemoteAdapter.framework"

mkdir -p "$framework"
read -r -a archs <<< "$ARCHS"
flags=()
for arch in "${archs[@]}"; do
    flags+=(-arch "$arch")
done

xcrun --sdk macosx clang -dynamiclib -fobjc-arc -fblocks -O2 \
    "${flags[@]}" -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -isysroot "$(xcrun --sdk macosx --show-sdk-path)" \
    -I "$vendor/include" -I "$vendor/src" \
    -install_name '@rpath/MediaRemoteAdapter.framework/MediaRemoteAdapter' \
    -framework AppKit -framework Foundation -framework CoreFoundation \
    -framework JavaScriptCore -framework UniformTypeIdentifiers \
    -framework ImageIO -framework MediaPlayer \
    "$vendor"/src/adapter/*.m "$vendor"/src/private/*.m \
    "$vendor"/src/utility/*.m "$vendor"/src/test/NowPlayingTest.m \
    -o "$framework/MediaRemoteAdapter"

cp "$vendor/bin/mediaremote-adapter.pl" "$adapter/mediaremote-adapter.pl"
cp "$vendor/LICENSE" "$adapter/LICENSE"
cp "$SRCROOT/LICENSE" "$resources/LICENSE"
