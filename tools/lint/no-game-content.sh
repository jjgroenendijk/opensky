#!/bin/sh
# Game-content lint (AGENTS.md "Legal & IP boundary"). Three rules, one source of
# truth for `make lint` and CI:
#
#   1. Extracted Bethesda assets must never be committed, in any form.
#   2. A frame OpenSky renders embeds the user's own game textures and meshes,
#      so a rendered capture is game content too. Only the app icon set and the
#      README's launcher screenshots (OpenSky's own UI, no game frame) are tracked
#      images; verification captures go to gitignored .logs/.
#   3. Pages of the offline Creation Kit wiki mirror are someone else's text.
#
# Checks every tracked file, so it also catches a blob that arrived by merge or
# rebase rather than by `git add`.
set -eu
# shellcheck source=tools/checks-lib.sh
. "$(dirname "$0")/../checks-lib.sh"
if [ "${1:-}" = --self-check ]; then
    tree="$(self_check_tree)"
    : >"$tree/planted.nif"
    expect_failure "$0" "$tree" "planted.nif"
fi

cd "$(git rev-parse --show-toplevel)"

FORBIDDEN_EXT_RE='\.(bsa|ba2|esm|esp|esl|nif|dds|hkx|hkc|pex|psc|bik|fuz|xwm|lip|tri|btr|bto|btt)$'
RENDERED_IMAGE_RE='\.(png|jpg|jpeg|gif|webp|tga|bmp|tif|tiff)$'
ALLOWED_IMAGE_PATH_RE='^(src/Sources/OpenSky/Resources/Assets\.xcassets/|docs/images/launcher-[a-z-]+\.png$)'

indent() { while IFS= read -r line; do printf '  %s\n' "$line"; done; }

if [ "$#" -ne 0 ]; then
  printf '[FAIL] usage: %s\n' "$0" >&2
  exit 2
fi
files="$(git ls-files)"

assets="$(printf '%s\n' "$files" | grep -Ei "$FORBIDDEN_EXT_RE" || true)"
if [ -n "$assets" ]; then
  {
    printf '[FAIL] These look like extracted game assets:\n'
    printf '%s\n' "$assets" | indent
    printf 'Game content must never be committed, not even as a test fixture.\n'
    printf 'Fix: git rm --cached <file>, and use a synthetic in-code fixture.\n'
  } >&2
  exit 1
fi

images="$(printf '%s\n' "$files" | grep -Ei "$RENDERED_IMAGE_RE" \
  | grep -Ev "$ALLOWED_IMAGE_PATH_RE" || true)"
if [ -n "$images" ]; then
  {
    printf '[FAIL] Tracked image outside the app asset catalog:\n'
    printf '%s\n' "$images" | indent
    printf 'A frame OpenSky renders embeds Bethesda assets, so captures are\n'
    printf 'game content even as milestone evidence.\n'
    printf 'Fix: write it to .logs/ (gitignored) and link the local path in the\n'
    printf 'PR body instead of committing it.\n'
  } >&2
  exit 1
fi

# Rule 3: the wiki mirrors (docs/opensky/tools/offline-wikis.md) are CC BY-SA text that is not
# ours. Their pages are the only Markdown files with a `fetched_from:` key in the frontmatter.
mirrored="$(printf '%s\n' "$files" | grep -E '\.md$' | while IFS= read -r f; do
  [ -f "$f" ] && awk 'NR == 1 && $0 != "---" { exit 1 } NR > 1 && $0 == "---" { exit 1 }
    /^fetched_from: / { found = 1; exit } END { exit !found }' "$f" && printf '%s\n' "$f"
done || true)"
if [ -n "$mirrored" ]; then
  {
    printf '[FAIL] Pages from a wiki mirror are tracked:\n'
    printf '%s\n' "$mirrored" | indent
    printf 'The mirrors stay in the gitignored .cache/ck-wiki and .cache/uesp-wiki of the main checkout.\n'
    printf 'Fix: git rm --cached <file>, and cite the url from its frontmatter instead.\n'
  } >&2
  exit 1
fi
echo "[ OK ] no tracked game content"
