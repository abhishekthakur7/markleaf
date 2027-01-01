#!/bin/zsh
# Usage: install.sh [path of a built app]
# Without a path, the app is first built. It then asks whether to put the app in /Applications.
set -euo pipefail
built="${1:+${1:A}}"
cd "${0:A:h:h}"

if [[ -z "$built" ]]; then built=$(Scripts/build.sh); fi
installed="/Applications/MarkLeaf.app"

# Input that ends without an answer, as it does when nothing is typed or piped in, counts as no.
wantsInstalling() {
    local answer
    while true; do
        # zsh shows a prompt of its own only in an interactive shell, which a script is not.
        print -n -u2 "Put MarkLeaf in /Applications, replacing the copy there? [y/n] "
        read -r answer || { print -u2; return 1 }
        case ${answer:l} in
            y|yes) return 0 ;;
            n|no) return 1 ;;
        esac
    done
}

if ! wantsInstalling; then
    print "Not installed. The built app is at $built"
    exit
fi

# Quitting it from here could lose changes that are not saved yet.
if pgrep -qf "^$installed/Contents/MacOS/MarkLeaf"; then
    print -u2 "MarkLeaf is running, so nothing was installed. Quit it, then run this again."
    exit 1
fi

# The new copy is made in full beside the old one, so that the installed app is only ever missing between two renames.
staging=$(mktemp -d "${installed:h}/.MarkLeaf.XXXXXX")
putBack() {
    if [[ ! -e "$installed" && -e "$staging/old.app" ]]; then mv "$staging/old.app" "$installed" || return; fi
    rm -rf "$staging"
}
trap putBack EXIT
trap 'exit 1' INT TERM HUP
ditto "$built" "$staging/new.app"

if [[ -e "$installed" ]]; then mv "$installed" "$staging/old.app"; fi
mv "$staging/new.app" "$installed"
print "Installed $installed"
