#!/bin/zsh
# Usage: release.sh <version>, for example release.sh 0.2.0
# Writes the version into the app, commits it, tags the commit and pushes both. The tag starts the Release workflow.
set -euo pipefail
cd "${0:A:h:h}"

version="${1:-}"
if [[ ! "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]]; then
    print -u2 "Usage: release.sh <version>, for example release.sh 0.2.0"
    exit 1
fi
tag="v$version"

if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
    print -u2 "Commit your changes first, so that the release holds exactly what is committed."
    exit 1
fi
git fetch --quiet origin main
before=$(git rev-parse HEAD)
if [[ "$(git branch --show-current)" != main || "$before" != "$(git rev-parse origin/main)" ]]; then
    print -u2 "Release from main, level with origin/main."
    exit 1
fi
published=$(git ls-remote --tags origin "refs/tags/$tag")
if [[ -n "$published" ]] || git rev-parse --quiet --verify "refs/tags/$tag" >/dev/null; then
    print -u2 "$tag is already released."
    exit 1
fi

# Only this run's work is undone: the commit is recognised by its parent and message, the tag by its commit, and the
# version is the only uncommitted change, because the run began without any.
undo() {
    trap '' INT TERM HUP
    git checkout --quiet HEAD -- Support/Info.plist
    if [[ "$(git rev-parse --quiet --verify "refs/tags/$tag^{commit}")" == "$(git rev-parse HEAD)" ]]; then
        git tag --delete "$tag" >/dev/null
    fi
    if [[ "$(git log -1 --format=%P:%s)" == "$before:chore: release $version" ]]; then git reset --quiet --keep "$before"; fi
    print -u2 "The release did not finish, so its version, commit and tag are undone here. Run this again to retry."
    print -u2 "If the push reached origin all the same, $tag is released: run git pull instead."
}
trap undo EXIT
trap 'exit 1' INT TERM HUP

plutil -replace CFBundleShortVersionString -string "$version" Support/Info.plist
plutil -replace CFBundleVersion -string "$version" Support/Info.plist
# Nothing changes when the app already carries this version.
git diff --quiet Support/Info.plist || git commit --quiet --message "chore: release $version" Support/Info.plist
git tag "$tag"
git push --atomic origin main "$tag"
trap - EXIT INT TERM HUP
print "Released $tag"
