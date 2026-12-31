#!/bin/sh
# Run OpenSky's own linter over the changed Swift files (docs/opensky/tools/opensky-lint.md).
# It changes no file, and a warning fails nothing. The linter is built and tested once per
# source hash, in the shared cache of the main checkout.
#
# Usage: tools/opensky-lint.sh
# Env:   OPENSKY_CHECK_ALL  1 checks every file, not only those the branch changed
#
# In CI or without cargo it does nothing.
set -eu

# shellcheck source=tools/checks-lib.sh
. "$(dirname "$0")/checks-lib.sh"
# The library expects a caller one folder deeper.
OPENSKY_TOOLS="$(cd "$(dirname "$0")" && pwd)"
[ -z "${CI:-}" ] || exit 0
if ! command -v cargo >/dev/null 2>&1; then
    echo "[WARNING] opensky-lint did not run: cargo is missing; run make bootstrap"
    exit 0
fi

source_dir="$OPENSKY_TOOLS/opensky-lint"
shared="$(dirname "$(git -C "$OPENSKY_TOOLS" rev-parse --path-format=absolute --git-common-dir)")"
hash="$( {
    cargo --version
    cat "$source_dir"/Cargo.* "$source_dir"/src/*.rs "$source_dir"/src/*/*.rs
} | shasum | cut -c1-16)"
linter="$shared/.cache/opensky-lint/$hash/opensky-lint"
if [ ! -x "$linter" ]; then
    echo "[INFO] building opensky-lint"
    # Two sessions may build at once; each uses its own folder, then renames the result.
    build="$shared/.cache/opensky-lint/$hash/build.$$"
    mkdir -p "$build"
    # `-q` hides progress, not errors. The two steps share nothing, so they run together.
    cargo test -q --locked --manifest-path "$source_dir/Cargo.toml" \
        --target-dir "$build/test" >"$build/test.log" 2>&1 &
    tests=$!
    cargo build -q --release --locked --manifest-path "$source_dir/Cargo.toml" \
        --target-dir "$build" >&2
    if ! wait "$tests"; then
        cat "$build/test.log" >&2
        echo "[ERROR] opensky-lint fails its own tests" >&2
        exit 1
    fi
    mv "$build/release/opensky-lint" "$linter"
    rm -rf "$build"
fi

cd "$(git rev-parse --show-toplevel)"
files="$(checks_swift_files | grep -E '^src/(Sources|Tests)/' || true)"
[ -n "$files" ] || { echo "[ OK ] no changed Swift file to check"; exit 0; }
printf '%s\n' "$files" | "$linter"
