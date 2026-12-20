#!/bin/sh
# docs/ has two sides: docs/skyrim/ says what the game does, docs/opensky/ says how
# OpenSky does it. This gate checks the layout and page types in
# .agents/skills/writing-wiki-docs/layout.md, and that a Skyrim page names no OpenSky code.
# A type name counts as OpenSky code only when it is CamelCase with two capitals and a
# lowercase letter, and does not start with BS (game class names such as BSLookAtModifier or BSiStateTaggingGenerator).
# A game name such as `Actor` passes; a CamelCase game name goes in docs-sides-exceptions.txt.
set -eu
# shellcheck source=tools/checks-lib.sh
. "$(dirname "$0")/../checks-lib.sh"

# The area lists live here only.
both_areas="actors ai animation audio camera combat crime dialogue items magic progression
physics quests scripting world sky ui saves rendering"
skyrim_areas="$both_areas formats"
opensky_areas="$both_areas formats core decisions tools"
here="$(cd "$(dirname "$0")" && pwd)"
exceptions="${DOCS_SIDES_EXCEPTIONS:-$here/docs-sides-exceptions.txt}"

if [ "${1:-}" = --self-check ]; then
    tree="$(self_check_tree)"
    mkdir -p "$tree/docs/skyrim/ui" "$tree/docs/skyrim/formats" "$tree/docs/opensky/core" \
        "$tree/docs/opensky/ai" "$tree/src/Sources/OpenSkyWorld" "$tree/src/Tests/WorldTests"
    printf 'public struct ReferenceGrid {}\npublic struct Actor {}\nenum TickPhase {}\n' \
        >"$tree/src/Sources/OpenSkyWorld/A.swift"
    printf 'x\n' >"$tree/src/Tests/WorldTests/T.swift"
    page() { printf -- '---\ntype: %s\n---\n%s\n' "$2" "$3" >"$tree/$1"; }
    page docs/skyrim/ui/clean.md "Game Behaviour" 'The Actor and GameSetting names are game names.'
    printf 'GameSetting  # a record\n' >"$tree/exceptions.txt"
    export DOCS_SIDES_EXCEPTIONS="$tree/exceptions.txt"
    (cd "$tree" && git add -A && OPENSKY_CHECK_ALL=1 sh "$here/docs-sides.sh") >/dev/null \
        || { echo "[ERROR] docs-sides self-check: a clean tree failed" >&2; exit 1; }
    page docs/skyrim/ui/names.md "Game Behaviour" \
        'See OpenSky, openskyCLI, src/Sources/x, Foo.swift, WorldTests, ReferenceGrid.'
    page docs/skyrim/formats/wrong.md "Game Behaviour" 'No OpenSky code.'
    page docs/opensky/core/wrong.md "Tool" 'Engine page.'
    page docs/opensky/ai/none.md "" 'Empty type.'
    printf 'x\n' >"$tree/docs/stray.md"
    printf 'x\n' >"$tree/docs/skyrim/ui/notes.txt"
    expect_failure "$0" "$tree" \
        "docs/stray.md: outside the docs layout" \
        "docs/skyrim/ui/notes.txt: outside the docs layout" \
        "docs/skyrim/formats/wrong.md:2: type is \"Game Behaviour\"; expected \"File Format\"" \
        "docs/opensky/core/wrong.md:2: type is \"Tool\"; expected \"Engine\"" \
        "docs/stray.md:1: no type" "docs/opensky/ai/none.md:2: type is \"\"; expected \"Subsystem\"" \
        "docs/skyrim/ui/names.md:4: names OpenSky code \"OpenSky\"" \
        "names OpenSky code \"openskyCLI\"" "names OpenSky code \"src/\"" \
        "names OpenSky code \"Foo.swift\"" "names OpenSky code \"WorldTests\"" \
        "names OpenSky code \"ReferenceGrid\"" \
        "docs/skyrim/formats/wrong.md:4: names OpenSky code \"OpenSky\""
fi

cd "$(git rev-parse --show-toplevel)"
work="$(mktemp -d -t opensky-docs-sides)"
trap 'rm -rf "$work"' EXIT

# Words that mean OpenSky code: modules, then type names with two capitals.
{
    git ls-files -- src/Sources src/Tests | cut -d/ -f3 | sort -u | sed 's/^/M	/'
    git grep -hE '(^|[^A-Za-z0-9_])(struct|class|enum|protocol|actor|typealias)[[:space:]]+[A-Z]' \
        -- 'src/Sources/*.swift' | sed -E \
        's/.*(^|[^A-Za-z0-9_])(struct|class|enum|protocol|actor|typealias)[[:space:]]+([A-Za-z0-9_]+).*/T	\3/' \
        | grep -E '^T	[A-Z][A-Za-z0-9_]*[A-Z]' | grep '[a-z]' | grep -vE '^T	BS[A-Za-z]' | sort -u
    [ ! -f "$exceptions" ] || sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$exceptions" \
        | sed 's/^/E	/'
} >"$work/words"

# One line per tracked path: "path" with the side and area checked by shell.
git ls-files -- docs | while IFS= read -r path; do
    ok=0
    case "$path" in
        (docs/images/*|docs/opensky/testing.md|docs/opensky/unverified-values.md) ok=1 ;;
        (docs/skyrim/*/*.md) side=skyrim; areas="$skyrim_areas" ;;
        (docs/opensky/*/*.md) side=opensky; areas="$opensky_areas" ;;
        (*) areas="" ;;
    esac
    if [ "$ok" = 0 ] && [ -n "$areas" ]; then
        rest="${path#docs/"$side"/}"
        case "$rest" in (*/*/*) ;; (*)
            for a in $areas; do [ "$a" != "${rest%%/*}" ] || ok=1; done ;;
        esac
    fi
    [ "$ok" = 1 ] || printf '[FAIL] %s: outside the docs layout. Allowed: docs/images/, docs/opensky/{testing,unverified-values}.md, docs/skyrim/<area>/<page>.md, docs/opensky/<area>/<page>.md; areas are in tools/lint/docs-sides.sh\n' "$path"
    case "$path" in (docs/images/*) ;; (*.md) printf '%s\n' "$path" >>"$work/pages" ;; esac
done >"$work/layout"
touch "$work/pages"

# shellcheck disable=SC2046
awk -v wordfile="$work/words" '
function expected(p) {
    if (p ~ /^docs\/opensky\/(testing|unverified-values)\.md$/) return "Reference"
    if (p ~ /^docs\/skyrim\/formats\//) return "File Format"
    if (p ~ /^docs\/skyrim\//) return "Game Behaviour"
    if (p ~ /^docs\/opensky\/formats\//) return "Save Format"
    if (p ~ /^docs\/opensky\/core\//) return "Engine"
    if (p ~ /^docs\/opensky\/decisions\//) return "Decision"
    if (p ~ /^docs\/opensky\/tools\//) return "Tool"
    return "Subsystem"
}
function flag(w) { printf "[FAIL] %s:%d: names OpenSky code \"%s\"; a Skyrim page describes the game only\n", FILENAME, FNR, w; bad = 1 }
function endfile() {
    if (FILENAME != "" && !typed && FILENAME != wordfile) {
        printf "[FAIL] %s:1: no type in the frontmatter\n", FILENAME; bad = 1 }
}
BEGIN {
    while ((getline l < wordfile) > 0) { split(l, f, "\t"); set[f[1], f[2]] = 1 }
}
FNR == 1 { if (prev != "") endfile(); prev = FILENAME; typed = 0; fm = 0
           skyrim = (FILENAME ~ /^docs\/skyrim\//) }
FNR == 1 && $0 == "---" { fm = 1; next }
fm == 1 {
    if ($0 == "---") { fm = 2; next }
    if ($0 ~ /^type:/) {
        v = $0; sub(/^type:[ \t]*/, "", v); sub(/[ \t]+$/, "", v); typed = 1
        e = expected(FILENAME)
        if (v != e) { printf "[FAIL] %s:%d: type is \"%s\"; expected \"%s\"\n", FILENAME, FNR, v, e; bad = 1 }
    }
    next
}
skyrim {
    line = $0
    if (line ~ /(^|[^A-Za-z0-9_])src\//) flag("src/")
    s = line
    while (match(s, /[A-Za-z0-9_]+\.(swift|metal)([^A-Za-z0-9_]|$)/)) {
        w = substr(s, RSTART, RLENGTH); sub(/[^A-Za-z0-9_]$/, "", w)
        flag(w); s = substr(s, RSTART + RLENGTH)
    }
    s = line; delete seen
    while (match(s, /[A-Za-z_][A-Za-z0-9_]*/)) {
        w = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
        if (w in seen) continue
        seen[w] = 1
        if (w == "OpenSky" || tolower(w) == "openskycli" || ("M", w) in set \
            || (("T", w) in set && !(("E", w) in set))) flag(w)
    }
}
END { if (prev != "") endfile(); exit bad }
' $(cat "$work/pages") >"$work/sides" || true
touch "$work/sides"

cat "$work/layout" "$work/sides" >"$work/all"
if [ -s "$work/all" ]; then
    cat "$work/all"
    echo "[FAIL] docs/ breaks the two-sided layout. See .agents/skills/writing-wiki-docs/layout.md."
    exit 1
fi
printf '[ OK ] docs layout, page types, and Skyrim pages name no OpenSky code (%s pages)\n' \
    "$(wc -l <"$work/pages" | tr -d ' ')"
