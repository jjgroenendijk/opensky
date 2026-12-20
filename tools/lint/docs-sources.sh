#!/bin/sh
# A docs page states the game's behaviour without saying how it was read. A note such as
# "Source: a clean-room read of SkyrimSE.exe on 2026-11-07" tells a reader nothing they need.
# The decision pages explain the clean-room rules themselves, so they are exempt.
set -eu
# shellcheck source=tools/checks-lib.sh
. "$(dirname "$0")/../checks-lib.sh"
if [ "${1:-}" = --self-check ]; then
    tree="$(self_check_tree)"
    mkdir -p "$tree/docs/skyrim/ui" "$tree/docs/opensky/decisions"
    printf 'The game fades in 0.5 s.\n' >"$tree/docs/skyrim/ui/ok.md"
    printf 'A clean-room read of the game program is allowed here.\n' \
        >"$tree/docs/opensky/decisions/clean-room-sources.md"
    printf 'Source: a clean-room read of SkyrimSE.exe on 2026-11-07.\n' \
        >"$tree/docs/skyrim/ui/a.md"
    printf 'Read from the game program. The menu opens.\n' >"$tree/docs/skyrim/ui/b.md"
    printf 'Behaviour described from SkyrimSE.exe (SHA-256 846e).\n' >"$tree/docs/skyrim/ui/c.md"
    expect_failure "$0" "$tree" "docs/skyrim/ui/a.md:1" "docs/skyrim/ui/b.md:1" \
        "docs/skyrim/ui/c.md:1"
fi
cd "$(git rev-parse --show-toplevel)"
pattern='clean[- ]room (behaviour )?read|(read|described) from the game program|Behaviour described from|SkyrimSE\.exe`?[^.]{0,40}(20[0-9]{2}-[0-9]{2}-[0-9]{2}|SHA-256)'
hits="$(git ls-files -z -- 'docs/*.md' ':!docs/opensky/decisions/*' \
    | xargs -0 grep -nEi "$pattern" 2>/dev/null || true)"
if [ -n "$hits" ]; then
    printf '%s\n' "$hits" | while IFS= read -r hit; do
        printf '[FAIL] %s: names how the game was read; state the behaviour only\n' \
            "$(printf '%s' "$hit" | cut -d: -f1,2)"
    done
    exit 1
fi
echo "[ OK ] docs pages name no source read of the game program"
