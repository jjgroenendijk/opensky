#!/bin/sh
# Delete the defaults domains unit tests left in ~/Library/Preferences. Removing a
# domain leaves its plist, which `defaults domains` still lists. Only the names
# tests used match: a test prefix and a UUID, or a fixed test domain name. The
# app's own domain, nl.jjgroenendijk.opensky, never matches.
#
# Usage: tools/prune-test-defaults.sh [--dry-run] [--folder DIR]
set -eu

dry_run=0
folder="$HOME/Library/Preferences"
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run | -n) dry_run=1; shift ;;
        --folder)
            [ "$#" -ge 2 ] || { echo "[ERROR] --folder needs a path" >&2; exit 2; }
            folder="$2"
            shift 2
            ;;
        *)
            echo "[ERROR] usage: tools/prune-test-defaults.sh [--dry-run] [--folder DIR]" >&2
            exit 2
            ;;
    esac
done
[ -d "$folder" ] || { echo "[ OK ] no preferences folder at $folder"; exit 0; }

uuid='[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}'
prefixes='OpenSkyTestDefaults|OpenSkyLaunchTests|opensky-tests|LaunchNewGameTests|LaunchStartTests'
prefixes="$prefixes|LocalizationLanguageSettingsTests|LocalizationLanguageINI|ess-setting"
prefixes="$prefixes|ReferencePrefixTests|ShadowQualitySettingsTests|StartPlaceListTests"
prefixes="$prefixes|TerrainLODSettingsTests|TimeOfDaySettingsTests"
fixed='LauncherDetailsTests|opensky\.tests\.(missing|stored|old|new)'
pattern=".*/(($prefixes)-$uuid|$fixed)\\.plist"

list="$(mktemp -t opensky-test-defaults)"
trap 'rm -f "$list"' EXIT INT TERM
find -E "$folder" -maxdepth 1 -type f -regex "$pattern" >"$list"
count="$(wc -l <"$list" | tr -d ' ')"
if [ "$count" -eq 0 ]; then
    echo "[ OK ] no test defaults domains left"
    exit 0
fi
if [ "$dry_run" -eq 1 ]; then
    echo "[INFO] --dry-run: $count test defaults domains would be deleted"
    exit 0
fi
while IFS= read -r file; do rm -f "$file"; done <"$list"
echo "[ OK ] deleted $count test defaults domains"
