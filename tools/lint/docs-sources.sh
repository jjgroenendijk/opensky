#!/bin/sh
# A docs page states the game's behaviour without saying how it was found. A note such as
# "Source: a clean-room read of SkyrimSE.exe on 2026-11-07" tells a reader nothing they need,
# and a Skyrim page states facts, not a run in the reference game. Decision pages are exempt.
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
    printf '## Seen in the reference game\n' >"$tree/docs/skyrim/ui/d.md"
    printf 'Through the bridge, on 2026-11-06:\n' >"$tree/docs/skyrim/ui/e.md"
    mkdir -p "$tree/docs/opensky/tools"
    printf 'Compare with the reference game on 2026-11-06.\n' >"$tree/docs/opensky/tools/ok.md"
    expect_failure "$0" "$tree" "docs/skyrim/ui/a.md:1" "docs/skyrim/ui/b.md:1" \
        "docs/skyrim/ui/c.md:1" "docs/skyrim/ui/d.md:1" "docs/skyrim/ui/e.md:1"
fi
cd "$(git rev-parse --show-toplevel)"
pattern='clean[- ]room (behaviour )?read|(read|described) from the game program|Behaviour described from|SkyrimSE\.exe`?[^.]{0,40}(20[0-9]{2}-[0-9]{2}-[0-9]{2}|SHA-256)'
hits="$(git ls-files -z -- 'docs/*.md' ':!docs/opensky/decisions/*' \
    | xargs -0 grep -nEi "$pattern" 2>/dev/null || true)"
observed='reference game|observed (in|on|data)|\.logs/|20[0-9]{2}-[0-9]{2}-[0-9]{2}|the bridge|measured on (the install|this machine|the user)'
hits="$hits$(git ls-files -z -- 'docs/skyrim/*.md' | xargs -0 grep -nEi "$observed" 2>/dev/null \
    | sed 's/^/\n/' || true)"
hits="$(printf '%s\n' "$hits" | sed '/^$/d')"
if [ -n "$hits" ]; then
    printf '%s\n' "$hits" | while IFS= read -r hit; do
        printf '[FAIL] %s: says how the game was read or observed; state the fact only\n' \
            "$(printf '%s' "$hit" | cut -d: -f1,2)"
    done
    exit 1
fi
echo "[ OK ] docs pages state game facts without how they were found"
