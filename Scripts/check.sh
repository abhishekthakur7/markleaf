#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
source Scripts/toolchain.zsh

log=$(mktemp)
trap 'rm -f "$log"' EXIT
# An incremental build repeats no warning of a module it leaves alone, but it always retries a module that failed.
swift build --build-tests -Xswiftc -warnings-as-errors 2>&1 | tee "$log"
# SwiftPM's and the linker's own warnings stay warnings, and only a clean build is sure to show them.
# Except that SwiftPM gives the linker two folders the Command Line Tools do not have.
if grep "warning:" "$log" | grep -qv "ld: warning: search path '$developer/.*' not found"; then
    print -u2 "\nThe build has warnings."
    exit 1
fi
# A test process can end early with status 0 and no summary, so every test bundle must report a passing run.
swift test --skip-build 2>&1 | tee "$log"
# SwiftPM builds a bundle for each test target, or with its older build system one bundle for all of them.
products=$(swift build --show-bin-path)
bundles=($products/*.xctest(N))
passed=$(grep -cE 'Test run with [1-9][0-9]* tests? .*passed after' "$log" || true)
if (( passed == 0 || passed < $#bundles )); then
    print -u2 "\nThe tests did not all finish: $passed of $#bundles test runs reported a pass."
    exit 1
fi
