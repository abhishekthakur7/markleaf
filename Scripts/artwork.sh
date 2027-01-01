#!/bin/zsh
# Usage: artwork.sh
# Makes the icon and the picture behind the disk image window again, from the drawing in the app's
# sources and from Support/AppIcon.icon. Their results are kept in the repository, so this runs only
# after one of those changes. Compiling the icon needs Xcode.
set -euo pipefail
cd "${0:A:h:h}"

work=.build/artwork
rm -rf "$work"
mkdir -p "$work/compiled"
swiftc -O -o "$work/artwork" Sources/MarkLeaf/Icon/AppIconArtwork.swift Scripts/artwork/main.swift
"$work/artwork" Support/AppIcon.icon Scripts/disk-image
xcrun actool Support/AppIcon.icon --compile "$work/compiled" --platform macosx --minimum-deployment-target 26.0 \
    --app-icon AppIcon --output-partial-info-plist "$work/compiled/Info.plist" >/dev/null
cp "$work/compiled/Assets.car" "$work/compiled/AppIcon.icns" Support/
# The README shows the icon, and GitHub cannot draw an .icns.
sips -s format png -z 256 256 Support/AppIcon.icns --out Support/AppIcon.png >/dev/null
