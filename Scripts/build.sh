#!/bin/zsh
# Usage: build.sh [debug|release]
# Standard output carries only the path of the built app, so that a caller can capture it.
set -euo pipefail
cd "${0:A:h:h}"
source Scripts/toolchain.zsh

configuration="${1:-release}"
if [[ "$configuration" != (debug|release) ]]; then
    print -u2 "Usage: build.sh [debug|release]"
    exit 1
fi

swiftBuild=(swift build --configuration "$configuration" --product MarkLeaf)
$swiftBuild >&2
products=$($swiftBuild --show-bin-path)

built="$PWD/build/MarkLeaf.app"
contents="$built/Contents"
rm -rf "$built"
mkdir -p "$contents"/{MacOS,Resources}
cp Support/Info.plist "$contents/Info.plist"
cp "$products/MarkLeaf" "$contents/MacOS/MarkLeaf"
# The icon in its light, dark and tinted forms, and one picture of it for whatever cannot read those.
cp Support/Assets.car Support/AppIcon.icns "$contents/Resources/"
# The licences of what the app includes have to travel with it.
cp Support/ThirdPartyNotices.txt "$contents/Resources/"
# The editor finds its web files for diagrams in the bundle SwiftPM makes for it.
for bundle in "$products"/*.bundle; do
    ditto "$bundle" "$contents/Resources/${bundle:t}"
done
codesign --force --sign - "$built" >&2

print "$built"
