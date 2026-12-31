#!/bin/sh
# No Swift file disables a SwiftLint rule, and no Rust file a clippy rule; fix the finding instead
# (docs/opensky/decisions/code-health-automation.md).
set -eu
# shellcheck source=tools/checks-lib.sh
. "$(dirname "$0")/../checks-lib.sh"
if [ "${1:-}" = --self-check ]; then
    tree="$(self_check_tree)"
    mkdir -p "$tree/src/Sources/OpenSkyX"
    printf '// swiftlint:%s:next force_unwrapping\n' disable >"$tree/src/Sources/OpenSkyX/A.swift"
    mkdir -p "$tree/tools/x"
    printf '#[%s(clippy::panic)]\nfn main() {}\n' expect >"$tree/tools/x/main.rs"
    expect_failure "$0" "$tree" "A.swift:1" "main.rs:1"
fi
cd "$(git rev-parse --show-toplevel)"
offenders="$(
    git ls-files -- 'src/*.swift' | xargs grep -n 'swiftlint:disable' /dev/null || true
    git ls-files -- '*.rs' | xargs grep -nE '^[[:space:]]*#!?\[(allow|expect|cfg_attr)' /dev/null || true
)"
if [ -n "$offenders" ]; then
    printf '[FAIL] lint suppressions:\n%s\n' "$offenders" >&2
    echo 'Fix: change the code so the rule passes, then drop the suppression.' >&2
    exit 1
fi
echo "[ OK ] no lint suppressions"
