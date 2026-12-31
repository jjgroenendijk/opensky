#!/bin/sh
# Runs clippy and the tests over the Rust code. The rules sit in its Cargo.toml, and every
# finding is an error.
set -eu
# shellcheck source=tools/checks-lib.sh
. "$(dirname "$0")/../checks-lib.sh"
if [ "${1:-}" = --self-check ]; then
    tree="$(self_check_tree)"
    mkdir -p "$tree/tools/opensky-lint/src"
    cp "$OPENSKY_TOOLS"/opensky-lint/Cargo.* "$tree/tools/opensky-lint/"
    printf 'fn main() {\n    std::env::args().next().unwrap();\n}\n' \
        >"$tree/tools/opensky-lint/src/main.rs"
    expect_failure "$0" "$tree" "clippy::unwrap-used"
fi
cd "$(git rev-parse --show-toplevel)"
CARGO_TARGET_DIR="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")/.cache/rust"
export CARGO_TARGET_DIR
manifest=tools/opensky-lint/Cargo.toml
cargo clippy -q --locked --all-targets --manifest-path "$manifest"
cargo test -q --locked --manifest-path "$manifest"
echo "[ OK ] Rust code clean"
