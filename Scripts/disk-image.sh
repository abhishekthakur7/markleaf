#!/bin/zsh
# Usage: disk-image.sh <built app> <disk image>
# Makes the disk image that people download: the app beside a shortcut to Applications, on a picture.
set -euo pipefail

if (( $# != 2 )); then
    print -u2 "Usage: disk-image.sh <built app> <disk image>"
    exit 1
fi
built="${1:A}"
image="${2:A}"
cd "${0:A:h:h}"

layout="$PWD/Scripts/disk-image"
tools=.build/disk-image
python3 -m venv "$tools"
"$tools/bin/pip" install --quiet --disable-pip-version-check --requirement "$layout/requirements.txt"
rm -f "$image"
"$tools/bin/dmgbuild" -s "$layout/layout.py" -D app="$built" -D folder="$layout" "MarkLeaf" "$image" >/dev/null
hdiutil verify -quiet "$image"
