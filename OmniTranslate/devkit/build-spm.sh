#!/bin/sh

set -e
set -o pipefail

cd "$(dirname "$0")/.."

if [ "$SKIP_SPM" = "1" ]; then
    exit 0
fi

if [ "$THEOS_DEVICE_SIMULATOR" = "1" ]; then
    PLATFORM=iossimulator
    ARCHS="x86_64 arm64"
    TARGET_DIR="Frameworks/_Simulator"
else
    PLATFORM=ios
    ARCHS="arm64 arm64e"
    TARGET_DIR="Frameworks"
fi

mkdir -p "$TARGET_DIR"

cd Library/OmniTranslateCore

if [ "$DEBUG" = "1" ]; then
    echo "Building OmniTranslateCore (debug)"
    swift-create-xcframework@5.9 \
        --configuration debug \
        --static-library \
        --platform "$PLATFORM" \
        --stack-evolution \
        --xc-setting ARCHS="$ARCHS" \
        --xc-setting OTHER_SWIFT_FLAGS="-Xfrontend -module-interface-preserve-types-as-written" \
        --clean OmniTranslateCore |
        xcbeautify
else
    echo "Building OmniTranslateCore (release)"
    swift-create-xcframework@5.9 \
        --no-debug-symbols \
        --static-library \
        --platform "$PLATFORM" \
        --stack-evolution \
        --xc-setting ARCHS="$ARCHS" \
        --xc-setting BUILD_LIBRARY_FOR_DISTRIBUTION=YES \
        --xc-setting OTHER_SWIFT_FLAGS="-Xfrontend -module-interface-preserve-types-as-written" \
        --clean OmniTranslateCore |
        xcbeautify
fi

cd -

rm -rf "$TARGET_DIR/OmniTranslateCore.xcframework"
mv -f Library/OmniTranslateCore/OmniTranslateCore.xcframework "$TARGET_DIR/OmniTranslateCore.xcframework"
