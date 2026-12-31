#!/bin/sh
# Format the Rust code with rustfmt.
# Usage: tools/format/rust.sh [--check]
set -eu
cd "$(git rev-parse --show-toplevel)"
if [ -n "${1:-}" ]; then
    cargo fmt --manifest-path tools/opensky-lint/Cargo.toml --check
else
    cargo fmt --manifest-path tools/opensky-lint/Cargo.toml
fi
