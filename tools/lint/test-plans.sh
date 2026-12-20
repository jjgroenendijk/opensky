#!/bin/sh
# Check the rules every test plan under src/config/TestPlans/ follows.
#
# docs/opensky/tools/test-runs.md explains each rule. In short: every plan is in the
# scheme, sets test timeouts, never repeats or retries tests, and selects by
# target or tag, never by test name. UnitTests lists every unit test target,
# Quick is every package target, the Perf plan selects the `perf` tag, RealData
# the `smoke` tag, and each tag plan is the unit plan narrowed to one tag.
set -eu
# shellcheck source=tools/checks-lib.sh
. "$(dirname "$0")/../checks-lib.sh"
if [ "${1:-}" = --self-check ]; then
    tree="$(self_check_tree)"
    mkdir -p "$tree/src/config/TestPlans" "$tree/src/OpenSky.xcodeproj/xcshareddata/xcschemes" \
        "$tree/src/Tests/OpenSkyTagsTesting"
    echo '{"configurations": [], "defaultOptions": {}, "testTargets": []}' \
        >"$tree/src/config/TestPlans/UnitTests.xctestplan"
    echo 'reference = "container:config/TestPlans/UnitTests.xctestplan"' \
        >"$tree/src/OpenSky.xcodeproj/xcshareddata/xcschemes/OpenSky.xcscheme"
    : >"$tree/src/Tests/OpenSkyTagsTesting/Tags.swift"
    expect_failure "$0" "$tree" "UnitTests: defaultOptions does not set testTimeoutsEnabled to true"
fi

cd "$(git rev-parse --show-toplevel)"

python3 - <<'PY'
import json
import pathlib
import re
import sys

ROOT = pathlib.Path.cwd()
PLANS = ROOT / "src/config/TestPlans"
SCHEME = ROOT / "src/OpenSky.xcodeproj/xcshareddata/xcschemes/OpenSky.xcscheme"
TAGS = ROOT / "src/Tests/OpenSkyTagsTesting/Tags.swift"
TIMEOUT_KEYS = (
    "defaultTestExecutionTimeAllowance",
    "maximumTestExecutionTimeAllowance",
)
# Repetition hides a flaky test, so only `make test N=...` asks for it.
REPEAT_KEYS = ("testRepetitionMode", "maximumTestRepetitions")
TAG_PLANS = {"GPU": "gpu"}
# Quick is every package target, skipping the tests that need seconds or a GPU.
# Xcode ignores a plan's skippedTags, so the plan names them in the environment
# and each tagged test reads it (src/Tests/OpenSkyTagsTesting/Tags.swift).
QUICK_SKIPS = "slow,gpu"
problems = []


def load(path):
    with path.open("rb") as stream:
        return json.load(stream)


plans = {path.stem: load(path) for path in sorted(PLANS.glob("*.xctestplan"))}
declared_tags = set(re.findall(r"@Tag public static var (\w+)", TAGS.read_text()))

in_scheme = set(re.findall(r"container:config/TestPlans/(\w+)\.xctestplan", SCHEME.read_text()))
for name in sorted(set(plans) ^ in_scheme):
    where = "the scheme" if name in plans else "src/config/TestPlans/"
    problems.append(f"{name}.xctestplan is missing from {where}")

for name, plan in plans.items():
    defaults = plan.get("defaultOptions", {})
    if defaults.get("testTimeoutsEnabled") is not True:
        problems.append(f"{name}: defaultOptions does not set testTimeoutsEnabled to true")
    allowances = [defaults.get(key) for key in TIMEOUT_KEYS]
    if not all(isinstance(value, int) and value >= 60 for value in allowances):
        problems.append(f"{name}: set both {' and '.join(TIMEOUT_KEYS)} to 60 s or more")
    elif allowances[0] > allowances[1]:
        problems.append(f"{name}: the default allowance is above the maximum")
    for options in [defaults] + [config.get("options", {}) for config in plan["configurations"]]:
        for key in REPEAT_KEYS:
            if key in options:
                problems.append(f"{name}: sets {key}; repeat with `make test N=...` instead")
    for entry in plan.get("testTargets", []):
        target = entry.get("target", {}).get("name")
        for key in ("selectedTests", "skippedTests"):
            if entry.get(key):
                problems.append(
                    f"{name}: {target} carries {key}, which matches no Swift Testing test"
                )
        for key in ("selectedTags", "skippedTags"):
            unknown = set(entry.get(key, {}).get("tags", [])) - declared_tags
            if unknown:
                problems.append(f"{name}: {target} {key} names unknown tags {sorted(unknown)}")


unit = [e["target"]["name"] for e in plans.get("UnitTests", {}).get("testTargets", [])]
# Every unit test folder is a target UnitTests runs; real-data and UI have their own plans.
folders = {p.name for p in pathlib.Path("src/Tests").iterdir()
           if p.is_dir() and p.name.endswith("Tests")} - {"OpenSkyRealDataTests", "OpenSkyUITests"}
for name in sorted(folders - set(unit)):
    problems.append(f"UnitTests: must list the test target {name}")
quick = plans.get("Quick", {}).get("testTargets", [])
if [e["target"]["name"] for e in quick] != [t for t in unit if t != "OpenSkyTests"]:
    problems.append("Quick: must list every UnitTests target but OpenSkyTests, in the same order")
quick_env = plans.get("Quick", {}).get("defaultOptions", {}).get("environmentVariableEntries", [])
if [e.get("value") for e in quick_env if e.get("key") == "OPENSKY_SKIPPED_TAGS"] != [QUICK_SKIPS]:
    problems.append(f"Quick: must set OPENSKY_SKIPPED_TAGS to {QUICK_SKIPS}")
for name, plan in plans.items():
    if any(entry.get("skippedTags") for entry in plan.get("testTargets", [])):
        problems.append(f"{name}: sets skippedTags, which Xcode ignores; use OPENSKY_SKIPPED_TAGS")

perf = plans.get("Perf", {})
perf_targets = perf.get("testTargets", [])
if [entry.get("target", {}).get("name") for entry in perf_targets] != ["OpenSkyRealDataTests"]:
    problems.append("Perf: must select exactly OpenSkyRealDataTests")
elif perf_targets[0].get("selectedTags", {}).get("tags") != ["perf"]:
    problems.append("Perf: must select the `perf` tag and nothing else")


def data_root(plan):
    entries = plan.get("defaultOptions", {}).get("environmentVariableEntries", [])
    return [entry.get("value") for entry in entries if entry.get("key") == "OPENSKY_DATA_ROOT"]


real = plans.get("RealData", {})
real_all = plans.get("RealDataAll", {})
for name, plan in (("Perf", perf), ("RealDataAll", real_all)):
    if data_root(plan) != data_root(real):
        problems.append(f"{name}: OPENSKY_DATA_ROOT must match the RealData plan")
real_targets = real.get("testTargets", [])
if [e.get("selectedTags", {}).get("tags") for e in real_targets] != [["smoke"]]:
    problems.append("RealData: must select the `smoke` tag of OpenSkyRealDataTests and nothing else")
all_targets = real_all.get("testTargets", [])
if [e.get("target", {}).get("name") for e in all_targets] != ["OpenSkyRealDataTests"] \
        or any(e.get("selectedTags") or e.get("skippedTags") for e in all_targets):
    problems.append("RealDataAll: must select the whole OpenSkyRealDataTests target")

sanitized = [entry["target"]["name"] for entry in plans.get("Sanitizers", {}).get("testTargets", [])]
if unit != sanitized:
    problems.append("Sanitizers: must list the same test targets as UnitTests, in the same order")
unit_env = plans.get("UnitTests", {}).get("defaultOptions", {}).get("environmentVariableEntries")
sanitized_env = plans.get("Sanitizers", {}).get("defaultOptions", {}).get("environmentVariableEntries")
if unit_env != sanitized_env:
    problems.append("Sanitizers: must set the same environment as UnitTests")

# A tag plan is the unit plan narrowed to one tag, so it sees every target.
for name, tag in TAG_PLANS.items():
    plan = plans.get(name, {})
    entries = plan.get("testTargets", [])
    if [entry["target"]["name"] for entry in entries] != unit:
        problems.append(f"{name}: must list the same test targets as UnitTests, in the same order")
    if any(entry.get("selectedTags", {}).get("tags") != [tag] for entry in entries):
        problems.append(f"{name}: every target must select only the `{tag}` tag")
    if plan.get("defaultOptions", {}).get("environmentVariableEntries") != unit_env:
        problems.append(f"{name}: must set the same environment as UnitTests")

if problems:
    print("[FAIL] test plans:", file=sys.stderr)
    for problem in problems:
        print(f"  {problem}", file=sys.stderr)
    sys.exit(1)
PY
echo "[ OK ] test plans follow the rules"
