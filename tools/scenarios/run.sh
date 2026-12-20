#!/bin/sh
# Play one scenario script from a new game in the Release app already built, and keep its
# replies (docs/opensky/tools/game-commands.md#scripts).
#
# Usage: tools/scenarios/run.sh <name> [--visible] [--keep]
#   <name>     a script in this folder, without .jsonl, such as opening
#   --visible  show the game window instead of a hidden one
#   --keep     leave the game running after the run, to go on by hand or look at a failure
set -eu
name="${1:?usage: tools/scenarios/run.sh <name> [--visible] [--keep]}"
shift
hidden="--hidden"
keep=0
for option in "$@"; do
    case "$option" in
    --visible) hidden="" ;;
    --keep) keep=1 ;;
    *) echo "[ERROR] unknown option $option" >&2; exit 2 ;;
    esac
done
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
script="$here/$name.jsonl"
[ -f "$script" ] || { echo "[ERROR] no scenario $script" >&2; exit 2; }
set -- --no-build
# shellcheck source=tools/release-products.sh
. "$root/tools/release-products.sh"
cli="$products/openskycli"
app="$products/OpenSky.app"
[ -x "$cli" ] && [ -d "$app" ] || {
    echo "[ERROR] no Release build in $products; run make build-app build-cli CONFIG=Release" >&2
    exit 2
}
# A locked screen stops the display link, so the app draws no frame and the world never loads.
if ioreg -n Root -d1 | grep -q '"CGSSessionScreenIsLocked"=Yes'; then
    echo "[ERROR] the screen is locked, so the app draws no frames; unlock it and run again" >&2
    exit 2
fi
run_dir="$("$root/tools/run-dir.sh" scenarios)"
socket="${OPENSKY_AGENT_SOCKET:-/tmp/opensky-scenario-$$.sock}"
started="$(date +%s)"

# Quit the app however the run ends, a failed launch included.
trap '"$cli" game quit --socket "$socket" >/dev/null 2>&1 || true; rm -f "$socket"' EXIT INT TERM
# shellcheck disable=SC2086 # an empty $hidden adds no argument
"$cli" game launch --title $hidden --app "$app" --socket "$socket" --wait 240 \
    >"$run_dir/launch.json"
status=0
"$cli" game run "$script" --socket "$socket" >"$run_dir/replies.jsonl" 2>&1 || status=$?
git -C "$root" rev-parse HEAD >"$run_dir/commit.txt"
if [ "$keep" -eq 1 ]; then
    trap - EXIT INT TERM
    echo "[INFO] the game still runs on $socket"
fi
if [ "$status" -ne 0 ]; then
    tail -n 5 "$run_dir/replies.jsonl" >&2
    echo "[ERROR] the scenario $name stopped; read $run_dir/replies.jsonl" >&2
    exit 1
fi
echo "[INFO] scenario $name took $(($(date +%s) - started)) s; run directory: $run_dir"
