# Sourced by the scripts that build.
# Command Line Tools newer than macOS 26 compile SwiftUI's @State through a macro that only Xcode carries,
# so without Xcode the build uses their macOS 26 SDK, where it is not a macro.
developer=${DEVELOPER_DIR:-$(xcode-select -p)}
if [[ -z "${SDKROOT:-}" && ! -d "$developer/Platforms" && -d "$developer/SDKs/MacOSX26.sdk" ]]; then
    export SDKROOT="$developer/SDKs/MacOSX26.sdk"
fi
