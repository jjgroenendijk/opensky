#!/bin/sh
# Env-gated smoke probe: drive openskycli against the local Skyrim SE
# install (docs/opensky/tools/cli.md). Self-skips with [INFO] when no install is
# present (CI has no game data). Install is read-only external input;
# outputs go to .logs/ only (AGENTS.md "Legal & IP boundary").
set -eu

root="$(cd "$(dirname "$0")/.." && pwd)"
cli="${1:?usage: tools/probe.sh OPENSKYCLI}"
data_root="${OPENSKY_DATA_ROOT:-/Volumes/data/steam/steamapps/common/Skyrim Special Edition}"

if [ ! -f "$data_root/Data/Skyrim.esm" ] && [ ! -f "$data_root/Skyrim.esm" ]; then
  echo "[INFO] no Skyrim SE install at $data_root — skipping probe"
  exit 0
fi

# One run, one directory (issue #347): the transcript and every capture this
# probe renders land here, and `.logs/probe/latest` points at the newest run.
log_dir="$("$root/tools/run-dir.sh" probe)"
log="$log_dir/probe.log"
echo "[INFO] run directory: $log_dir"

[ -x "$cli" ] || { echo "[ERROR] openskycli binary not found at $cli"; exit 1; }

fail() {
  echo "[ERROR] probe failed: $1 (see $log)"
  exit 1
}

# printf, not echo: resource keys carry backslashes echo may interpret.
run() {
  step="$1"
  shift
  {
    printf -- '--- %s\n' "$step"
    "$cli" --data-root "$data_root" "$@"
  } >>"$log" 2>&1 || fail "$step"
  printf '[ OK ] %s\n' "$step"
}

expect_usage() {
  step="$1"
  expected="$2"
  shift 2
  if output="$("$cli" --data-root "$data_root" "$@" 2>&1)"; then
    {
      printf -- '--- %s\n' "$step"
      printf '%s\n' "$output"
    } >>"$log"
    fail "$step accepted an invalid option combination"
  else
    exit_status="$?"
  fi
  {
    printf -- '--- %s\n' "$step"
    printf '%s\n' "$output"
  } >>"$log"
  [ "$exit_status" -eq 2 ] || fail "$step exited $exit_status instead of 2"
  printf '%s\n' "$output" | grep -Fq -- "$expected" \
    || fail "$step did not report the expected usage error"
  printf '[ OK ] %s\n' "$step"
}

# The benchmark tour checks its options before it opens the app.
expect_usage "benchmark rejects an unknown preset" \
  "The value 'longest' is invalid for '--preset" \
  benchmark --preset longest
expect_usage "benchmark rejects an unknown setting" \
  "no.such.setting" \
  benchmark --set no.such.setting=on

# Agent control offline paths (docs/opensky/tools/agent-control.md): an unknown game
# command is a usage error, and no server at the socket is notRunning, exit 1.
expect_usage "game rejects an unknown command" "unknown game command" game dance
expect_usage "game rejects a misspelled option" "unknown option --second" \
  game time step 2 --second 0.01
expect_usage "render rejects a bad size" "1280by720" render --size 1280by720
# The app's command list and one command's options print without an app.
"$cli" game help 2>>"$log" | grep -q 'state av' || fail "game help did not list state av"
"$cli" game state av --help 2>>"$log" | grep -q 'USAGE: openskycli game state av' \
  || fail "game state av --help printed no usage"
echo "[ OK ] game help (offline)"
# A Unix socket path holds at most 103 bytes, and a worktree's run directory can be
# longer, so the socket goes in a short temporary folder.
socket_dir="$(mktemp -d /tmp/opensky-probe.XXXXXX)"
if output="$(OPENSKY_AGENT_SOCKET="$socket_dir/no-server.sock" "$cli" game status 2>&1)"; then
  fail "game status succeeded with no app running"
else
  exit_status="$?"
fi
rmdir "$socket_dir"
printf -- '--- game status without an app\n%s\n' "$output" >>"$log"
[ "$exit_status" -eq 1 ] || fail "game status without an app exited $exit_status instead of 1"
printf '%s\n' "$output" | grep -Fq "notRunning" || fail "game status did not report notRunning"
echo "[ OK ] game status without an app (notRunning)"

# vfs ls resolves archives and finds meshes.
mesh_count="$("$cli" --data-root "$data_root" vfs ls 'meshes\*.nif' 2>>"$log" | wc -l)"
[ "$mesh_count" -gt 0 ] || fail "vfs ls found no meshes"
echo "[ OK ] vfs ls ($mesh_count mesh entries)"

# vfs cat reads one archive entry; the copy stays in the run directory.
vfs_copy="$log_dir/vfs-cat.bin"
run "vfs cat (book.swf)" vfs cat 'interface\book.swf' --out "$vfs_copy"
[ -s "$vfs_copy" ] || fail "vfs cat wrote no file"

# Record probe: Tamriel WRLD is FormID 0x3C (UESP "Skyrim Mod:FormIDs").
"$cli" --data-root "$data_root" record show 0x3C --print 2>>"$log" | grep -q Tamriel \
  || fail "record show 0x3C did not decode as Tamriel"
echo "[ OK ] record show 0x3C (Tamriel)"

# Record search: Tamriel is one WRLD by editor ID, and daggers carry their keyword.
tamriel="$("$cli" --data-root "$data_root" record find --type WRLD \
  --where editorID=Tamriel --fields editorID 2>>"$log")" || fail "record find failed"
printf '%s\n' "$tamriel" | grep -q '	editorID=Tamriel$' \
  || fail "record find did not find Tamriel by editor ID"
daggers="$("$cli" --data-root "$data_root" record find --type WEAP \
  --where keywords=WeapTypeDagger --count 2>>"$log")" || fail "record find --count failed"
[ "$daggers" -gt 0 ] || fail "record find counted no daggers"
expect_usage "record find rejects a bad filter" "cannot read --where" \
  record find --type WEAP --where '=1'
echo "[ OK ] record find (Tamriel, $daggers daggers)"

# Plugin load order. Skyrim.esm is first on every install; the plugins.txt line
# is not pinned, since whether one is findable is a property of the machine
# (docs/opensky/tools/environment.md).
plugins="$("$cli" --data-root "$data_root" plugins 2>>"$log")"
printf '%s\n' "$plugins" | grep -q '^00	Skyrim.esm \[Master\]$' \
  || fail "plugins did not report Skyrim.esm first"
printf '%s\n' "$plugins" | grep -q '^plugins.txt: ' \
  || fail "plugins did not report where the load order came from"
echo "[ OK ] plugins ($(printf '%s\n' "$plugins" | tail -n 1))"

# Game folder check: version, DLC, and counts. Problems exit 1, so a damaged
# install fails the probe here first.
install="$("$cli" --data-root "$data_root" install 2>>"$log")" \
  || fail "install reported problems"
printf '%s\n' "$install" | grep -q '^\[INFO\] Version ' \
  || fail "install did not report a version line"
echo "[ OK ] install ($(printf '%s\n' "$install" | sed -n 2p))"

# Gap report (docs/opensky/tools/gaps.md): the quick sections print a summary and rows.
expect_usage "gaps rejects an unknown section" "unknown section: dance" gaps --only dance
gaps="$("$cli" --data-root "$data_root" gaps --only magic,perks --limit 3 2>>"$log")" \
  || fail "gaps failed"
printf '%s\n' "$gaps" | grep -q '^\[INFO\] gaps summary' || fail "gaps printed no summary"
printf '%s\n' "$gaps" | grep -q '^== Perk entry points$' || fail "gaps printed no perk section"
echo "[ OK ] gaps ($(printf '%s\n' "$gaps" | grep -c '^== ') sections)"
rules="$("$cli" --data-root "$data_root" gaps --only settings,packages --limit 3 2>>"$log")" \
  || fail "gaps settings,packages failed"
printf '%s\n' "$rules" | grep -q '^== Game settings$' || fail "gaps printed no settings section"
printf '%s\n' "$rules" | grep -q '^== AI package procedures$' || fail "gaps printed no package section"
echo "[ OK ] gaps settings and packages"

# Skyrim saves: read-only. Runs only when OPENSKY_SKYRIM_SAVES names a folder.
if [ -n "${OPENSKY_SKYRIM_SAVES:-}" ]; then
  saves="$("$cli" ess list "$OPENSKY_SKYRIM_SAVES" 2>>"$log")" \
    || fail "ess list failed"
  printf '%s\n' "$saves" | grep -q '^\[INFO\] ' || fail "ess list printed no folder status"
  echo "[ OK ] ess list ($(printf '%s\n' "$saves" | head -n 1))"
else
  echo "[INFO] OPENSKY_SKYRIM_SAVES not set — skipping the ess probe"
fi

# The reference game prefix: read-only status, so it runs with or without a prefix.
reference="$("$cli" reference status 2>>"$log")" || fail "reference status failed"
printf '%s\n' "$reference" | grep -Eq '^\[(INFO|WARNING)\] ' \
  || fail "reference status printed no prefix line"
echo "[ OK ] reference status ($(printf '%s\n' "$reference" | head -n 1))"

# Movement tuning resolves active GMST overrides and reports an explicit source
# for every value. Do not pin numeric values here: an active user plugin may
# intentionally override them.
run "movement GMST resolution" gmst movement
run "combat GMST resolution" gmst combat
run "archery GMST resolution" gmst archery
run "detection GMST resolution" gmst detection
gmst_list="$("$cli" --data-root "$data_root" gmst list fMoveChar 2>>"$log")" \
  || fail "gmst list failed"
printf '%s\n' "$gmst_list" | grep -q '^fMoveCharWalkBase' || fail "gmst list missed fMoveCharWalkBase"
echo "[ OK ] gmst list fMoveChar"
movement="$(awk '/^--- movement GMST resolution/{f=1;next} /^--- /{f=0} f' "$log")"
printf '%s\n' "$movement" | grep -q '^fMoveCharWalkBase = .* units/s \[.*\]$' \
  || fail "movement probe did not report walk value and source"
printf '%s\n' "$movement" | grep -q '^fMoveCharRunBase = .* units/s \[.*\]$' \
  || fail "movement probe did not report run value and source"
printf '%s\n' "$movement" | grep -q '^stepHeight = .* units \[.*\]$' \
  || fail "movement probe did not report step value and source"

# Archery chain (issue #196): the AMMO -> PROJ walk has to reach a flyable
# record and report the flight numbers a shot inherits. Numbers are not pinned —
# an active user plugin may intentionally override them — but the shape is, and
# the census line is what the `gravity` reading rests on.
run "archery chain (iron arrow)" archery --census --ammo IronArrow
archery="$(awk '/^--- archery chain/{f=1;next} /^--- / {f=0} f' "$log")"
printf '%s\n' "$archery" | grep -q '^fVisibleNavmeshMoveDist = .* \[.*\]$' \
  || fail "archery probe did not report the visible-move distance and source"
printf '%s\n' "$archery" | grep -q '^arrow: n [0-9]*, gravity min' \
  || fail "archery probe did not census the arrow-type PROJ band"
printf '%s\n' "$archery" | grep -q '^IronArrow: damage .* speed .* gravity .* range ' \
  || fail "archery probe did not walk IronArrow to its PROJ"

# Footstep chain (issue #352): the default set's walking list must reach a real
# sound file, which is the end-to-end evidence that FSTS/FSTP/IPDS/IPCT decode
# and that the tag the behavior graph raises resolves to something playable.
run "footstep chain (DefaultFootstepSet)" footstep
footstep="$(awk '/^--- footstep chain/{f=1;next} /^--- /{f=0} f' "$log")"
printf '%s\n' "$footstep" | grep -q '^set: DefaultFootstepSet ' \
  || fail "footstep probe did not resolve the default set"
printf '%s\n' "$footstep" | grep -q '^  FootLeft: .* -> .* -> sound' \
  || fail "footstep probe did not resolve FootLeft to a sound file"
printf '%s\n' "$footstep" | grep -q '^materials: [0-9]* MATT, [0-9]* reachable' \
  || fail "footstep probe did not report the MATT index"

# Surface material (issue #358): naming a real MATT must take the same tag down
# a different branch of the IPDS table, which is the end-to-end evidence that
# the material half of the chain is wired rather than always falling back.
run "footstep chain on snow" footstep --material MaterialSnow
snow="$(awk '/^--- footstep chain on snow/{f=1;next} /^--- /{f=0} f' "$log")"
printf '%s\n' "$snow" | grep -q '^material: MaterialSnow$' \
  || fail "footstep probe did not resolve the snow material"
snow_step="$(printf '%s\n' "$snow" | grep -m1 '^  FootLeft: ')"
stone_step="$(printf '%s\n' "$footstep" | grep -m1 '^  FootLeft: ')"
[ -n "$snow_step" ] && [ "$snow_step" != "$stone_step" ] \
  || fail "footstep probe resolved the same sound with and without a material"

# Effect records: the image-space modifiers and spaces decode, and so do the
# explosions the runtime detonates.
run "effects census" effects census
grep -q '^IMAD [0-9]*: animatable' "$log" || fail "effects census found no image-space modifiers"
grep -q '^IMGS [0-9]' "$log" || fail "effects census found no image spaces"
grep -q '^EXPL [0-9]*: damage' "$log" || fail "effects census found no explosions"
run "effects imad (first IMAD at 0.5 s)" effects imad "$(
  "$cli" --data-root "$data_root" record find --type IMAD --limit 1 2>>"$log" \
    | sed -n 's/.*editorID=//p'
)" --at 0.5

run "cell summary (first-render cell)" cell
run "collision grid (5x5 around first-render cell)" collision --radius 2
run "collision column (shapes over one point)" collision --column 26624,-6144

# M7.2 distant LOD gate: every terrain/object and tree LOD file in Tamriel
# parses, and tree-list indices resolve. No game data leaves the install.
run "distant LOD sweep" lod
grep 'LOD sweep:' "$log" | tail -1 | grep -q ' 0 failed' \
  || fail "distant terrain/object LOD sweep reported failures"
grep 'tree LOD:' "$log" | tail -1 | grep -q ' 0 failed' \
  || fail "tree LOD sweep reported failures"

# SWF gates: every vanilla movie parses, renders, and runs its menus.
# shellcheck source=tools/probe-swf.sh
. "$root/tools/probe-swf.sh"
probe_swf_gates "$log"

# M9.1.2 xWMA container gate: every vanilla .xwm frames through XWMFile with
# zero failures. Vanilla install: 269 files, 269 framed, 0 unsupported,
# 0 failed, all WAVE_FORMAT_WMAUDIO2. The "decoded" column stays 0 until the
# WMA decoder lands (M9.1.1); the grep below only gates framing.
run "xwm audio sweep (vanilla music)" audio sweep
grep 'audio sweep:' "$log" | tail -1 | grep -q ' 0 failed' \
  || fail "xwm audio sweep reported framing failures"

# Item 17.5 voice gate: the naming rule still explains the vanilla corpus, and
# a bounded slice of .fuz files still frames. The framing walk is capped because
# 75,408 files is minutes of I/O and the probe is a smoke run; the sweep's own
# report states how many entries it skipped, so the cap is visible in the log.
run "fuz voice sweep (naming + bounded framing)" audio voice-sweep --limit 2000
grep 'voice names total:' "$log" | tail -1 | grep -qE '\(9[89]\.[0-9]+%\)' \
  || fail "fuz voice naming derivation fell below 98%"
grep 'voice framing:' "$log" | tail -1 | grep -q ' 0 failed' \
  || fail "fuz voice sweep reported framing failures"

# AAC check for the audio cache: a small sample per category still encodes,
# decodes, and gets a verdict (docs/opensky/core/asset-cache.md, "Audio").
voice_key="$("$cli" --data-root "$data_root" vfs ls 'sound\voice\*.fuz' 2>/dev/null \
  | head -1 | cut -f1)"
run "audio show ($voice_key)" audio show "$voice_key"

run "aac audio check (small sample)" audio aac-check --per-category 5
grep -q '^\[INFO\] effects: ' "$log" \
  || fail "aac check printed no verdict for the effects category"

# M5.1/5.2 actor gate: every discovered ACHR around the first-render cell
# must resolve its template chain AND its visuals (skeleton, skin/outfit
# parts, FaceGen) — the summary line reports "N failed".
run "actor probe (3x3 around first-render cell)" actor appearance
grep 'ACHRs discovered' "$log" | tail -1 | grep -q ' 0 failed' \
  || fail "actor probe reported unresolved ACHRs"

# M5.2 named-NPC gate: a named Whiterun resident resolves skeleton, worn
# parts, and FaceGen paths without a placed ACHR.
run "actor visual (Heimskr)" actor appearance --npc Heimskr
heimskr="$(sed -n '/^--- actor visual (Heimskr)/,$p' "$log")"
printf '%s\n' "$heimskr" | grep -q '^  skeleton ' \
  || fail "named NPC probe reported no skeleton"
printf '%s\n' "$heimskr" | grep -q '^  part ' \
  || fail "named NPC probe reported no body parts"
printf '%s\n' "$heimskr" | grep -q '^  facegen meshes' \
  || fail "named NPC probe reported no FaceGen path"
run "actor values (Heimskr at level 10)" actor values --npc Heimskr --player-level 10

# Inspect the first mesh + texture the archives provide.
mesh_key="$("$cli" --data-root "$data_root" vfs ls 'meshes\*.nif' 2>/dev/null \
  | head -1 | cut -f1)"
run "nif inspect ($mesh_key)" nif "$mesh_key"
# Node controllers: the torch's lag bone, found by its block type name.
lag_mesh="$("$cli" --data-root "$data_root" vfs ls 'meshes\weapons\torch\*.nif' \
  --containing BSLagBoneController 2>/dev/null | head -1 | cut -f1)"
[ -n "$lag_mesh" ] || fail "vfs ls --containing found no torch lag bone"
run "nif controllers ($lag_mesh)" nif "$lag_mesh" --controllers
awk '/^--- nif controllers/{f=1;next} /^--- /{f=0} f' "$log" \
  | grep -q '^controller BSLagBoneController on LagBone active' \
  || fail "nif --controllers missed the torch lag bone"
# The prisoner cart's physics: six bodies, five hinges (docs/skyrim/world/cart-tow-rig.md).
run "nif physics (prisoner cart)" nif 'meshes\furniture\prisonercarriage\prisonercarriage01.nif' --physics
awk '/^--- nif physics/{f=1;next} /^--- /{f=0} f' "$log" > "$log_dir/nif-physics.txt"
grep -q '^rigid bodies: 6$' "$log_dir/nif-physics.txt" \
  || fail "nif --physics did not list the cart's six rigid bodies"
grep -q '^constraints: 5$' "$log_dir/nif-physics.txt" \
  || fail "nif --physics did not list the cart's five hinges"
dds_key="$("$cli" --data-root "$data_root" vfs ls 'textures\*.dds' 2>/dev/null \
  | head -1 | cut -f1)"
run "dds inspect ($dds_key)" dds "$dds_key"
# The effect noise volume uploads as a 3D texture with its 8 levels, never a placeholder.
run "dds volume upload" dds 'textures\effects\noisevolume.dds' --out "$log_dir/dds-volume" \
  --level 4
awk '/^--- dds volume upload/{f=1;next} /^--- /{f=0} f' "$log" \
  | grep -q 'uploaded: 3D 128x128x128, 8 levels, .*placeholder: no' \
  || fail "dds --out did not upload the noise volume as a 3D texture"

# M6.1 HKX container gate: dump the packfile inventory for a skeleton and a
# human idle animation. Both are hk_2010.2.0-r1 64-bit packfiles with the
# standard __classnames__/__data__ sections; skeleton carries an hkaSkeleton
# object, the idle an hkaSplineCompressedAnimation. Keys are single-quoted so
# backslashes + spaces reach the CLI verbatim (VFS keys, not shell paths).
run "hkx skeleton" hkx 'meshes\actors\character\character assets\skeleton.hkx'
skeleton_hkx="$(awk '/^--- hkx skeleton/{f=1;next} /^--- /{f=0} f' "$log")"
printf '%s\n' "$skeleton_hkx" | grep -q 'hk_2010.2.0-r1' \
  || fail "hkx skeleton missing version string"
printf '%s\n' "$skeleton_hkx" | grep -q '__classnames__' \
  || fail "hkx skeleton missing __classnames__ section"
printf '%s\n' "$skeleton_hkx" | grep -q '__data__' \
  || fail "hkx skeleton missing __data__ section"
printf '%s\n' "$skeleton_hkx" | grep -q 'hkaSkeleton' \
  || fail "hkx skeleton missing hkaSkeleton class"

run "hkx idle" hkx 'meshes\actors\character\animations\male\mt_idle.hkx'
awk '/^--- hkx idle/{f=1;next} /^--- /{f=0} f' "$log" \
  | grep -q 'hkaSplineCompressedAnimation' \
  || fail "hkx idle missing hkaSplineCompressedAnimation class"

# Paired kill moves: each half takes its own event (docs/skyrim/animation/paired-animations.md).
run "hkx transitions (killmovec)" hkx \
  'meshes\actors\character\behaviors\1hm_behavior.hkx' --transitions killmovec
awk '/^--- hkx transitions/{f=1;next} /^--- /{f=0} f' "$log" \
  | grep -q 'pa_killmovec -> Player_KillMoveC' \
  || fail "hkx transitions did not list pa_KillMoveC entering Player_KillMoveC"

# Havok tagfiles (.hkt): one file and the whole archived set decode.
hkt_key="$("$cli" --data-root "$data_root" vfs ls '*.hkt' 2>/dev/null | head -1 | cut -f1)"
run "hkt show ($hkt_key)" hkt show "$hkt_key"
run "hkt sweep" hkt sweep

# M14.1 behavior census gate: the same `hkx` command reports role, graph name,
# root generator class, and the variable/event inventories for a behavior file.
# mt_behavior.hkx is the third-person movement graph; like every vanilla player
# graph it is rooted at an hkbStateMachine.
run "hkx behavior" hkx 'meshes\actors\character\behaviors\mt_behavior.hkx'
behavior_hkx="$(awk '/^--- hkx behavior/{f=1;next} /^--- /{f=0} f' "$log")"
printf '%s\n' "$behavior_hkx" | grep -q '^role: behavior' \
  || fail "hkx behavior did not report the behavior role"
printf '%s\n' "$behavior_hkx" | grep -q 'root generator hkbStateMachine' \
  || fail "hkx behavior root generator is not an hkbStateMachine"
printf '%s\n' "$behavior_hkx" | grep -q '^variables: 67' \
  || fail "hkx behavior variable count differs from verified vanilla graph"
printf '%s\n' "$behavior_hkx" | grep -q '^events: 931' \
  || fail "hkx behavior event count differs from verified vanilla graph"
if printf '%s\n' "$behavior_hkx" | grep -q '^unresolved fields:'; then
  fail "hkx behavior reported unresolved members"
fi

# M14.2 node decode gate: the same dump now decodes every registered object via
# the class registry and walks the node tree below the root generator. The
# full-graph rule means a class with no decoder is a failure, not a tally, so
# the "objects with no decoder" line must be absent entirely. The walk reaches
# five fewer nodes than the file has objects: the root container, the behavior
# graph, its data, its string data, and its variable value set sit above the
# node tree rather than inside it.
printf '%s\n' "$behavior_hkx" | grep -q '^decoded objects: 5115' \
  || fail "hkx behavior decoded object count differs from verified vanilla graph"
if printf '%s\n' "$behavior_hkx" | grep -q '^objects with no decoder:'; then
  fail "hkx behavior reported a class with no decoder"
fi
if printf '%s\n' "$behavior_hkx" | grep -q '^objects that failed to decode:'; then
  fail "hkx behavior reported an object that failed to decode"
fi
printf '%s\n' "$behavior_hkx" \
  | grep -q '^graph nodes reached from the root generator: 5110' \
  || fail "hkx behavior node-tree walk differs from verified vanilla graph"
printf '%s\n' "$behavior_hkx" | grep -q 'hkbStateMachine "MT_RootBehavior"' \
  || fail "hkx behavior did not name the root state machine"

run "animation annotations (mount)" animation \
  'meshes\actors\sharedkillmoves\human&horse\paired_mount.hkx' --annotations
awk '/^--- animation annotations/{f=1;next} /^--- /{f=0} f' "$log" \
  | grep -q 'annotation track .* "NPC Root \[Root\]"' \
  || fail "mount clip annotations are not on the rider's root track"

# M6.3 idle decode gate: shared hkaSplineCompressedAnimation decoder samples
# every stored frame over full mt_idle duration. Parser rejects unknown codec
# variants, malformed blocks, non-finite transforms, and values outside its
# defensive bound before this summary can print.
run "animation idle" animation \
  'meshes\actors\character\animations\male\mt_idle.hkx'
idle_animation="$(awk '/^--- animation idle/{f=1;next} /^--- /{f=0} f' "$log")"
printf '%s\n' "$idle_animation" | grep -q '275 frames x 99 tracks, 2 blocks' \
  || fail "idle animation metadata differs from verified vanilla clip"
printf '%s\n' "$idle_animation" | grep -q 'bone mapping identity: 99 samples' \
  || fail "idle animation binding is not verified 99-track identity mapping"
printf '%s\n' "$idle_animation" | grep -q 'full duration finite + bounded' \
  || fail "idle animation did not pass full-duration transform gate"
# The first-person cart seat clip moves the camera bone about 0.75 units up and down
# (docs/skyrim/camera/vehicle-camera.md#why-the-view-bobs).
run "animation bone (cart seat camera)" animation \
  'meshes\actors\character\_1stperson\animations\cartprisonercidle.hkx' \
  --bone 'Camera1st [Cam1]' \
  --skeleton 'meshes\actors\character\_1stperson\characterassets\skeletonfirst.hkx'
awk '/^--- animation bone/{f=1;next} /^--- /{f=0} f' "$log" \
  | grep -q '^  bone Camera1st \[Cam1\] range: ' \
  || fail "animation --bone printed no range for the camera bone"

# M6.2 hkaSkeleton gate: decode the human rig skeleton.hkx (bone names, parent
# chain, roots) + name-map it onto skeleton.nif. The rig must report 99 bones;
# the map must match 93 of 99 (6 HKX-only control/attach bones, 6 NIF-only
# nodes); every unmatched line must carry a reason tag (" -> "). Keys
# single-quoted so backslashes + spaces reach the CLI verbatim (VFS keys).
run "skeleton rig name-map" skeleton \
  'meshes\actors\character\character assets\skeleton.hkx' \
  --nif 'meshes\actors\character\character assets\skeleton.nif'
skeleton_map="$(awk '/^--- skeleton rig name-map/{f=1;next} /^--- /{f=0} f' "$log")"
printf '%s\n' "$skeleton_map" | grep -q 'skeleton 0 "NPC Root \[Root\]": 99 bones' \
  || fail "skeleton rig not 99 bones"
printf '%s\n' "$skeleton_map" | grep -q '93 of 99 matched' \
  || fail "skeleton name-map not 93 of 99 matched"
run "skeleton all bones" skeleton 'meshes\actors\character\character assets\skeleton.hkx' --all
awk '/^--- skeleton all bones/{f=1;next} /^--- /{f=0} f' "$log" | grep -q '^  bone 98 ' \
  || fail "skeleton --all did not list bone 98"
unmatched="$(printf '%s\n' "$skeleton_map" | grep 'unmatched ' || true)"
[ -n "$unmatched" ] || fail "skeleton name-map reported no mismatches"
missing_reason="$(printf '%s\n' "$unmatched" | grep -vc ' -> ' || true)"
[ "$missing_reason" -eq 0 ] \
  || fail "skeleton name-map has $missing_reason mismatch lines without a reason tag"
echo "[ OK ] skeleton name-map (99-bone rig, 93/99 matched, all mismatches reason-tagged)"

# Offscreen render of the first-render cell -> probe-screenshot.png.
png="$log_dir/probe-screenshot.png"
run "offscreen render" render --out "$png"
[ -s "$png" ] || fail "render wrote no PNG"
echo "[ OK ] render output: $png"

# M8.1.1 screen-space UI gate: same frame with the sample overlay must draw
# UI quads + glyphs without exhausting the hard quad budget.
ui_png="$log_dir/probe-ui-overlay.png"
run "offscreen render (UI sample overlay)" render --out "$ui_png" --ui-sample
[ -s "$ui_png" ] || fail "UI overlay render wrote no PNG"
ui_line="$(grep 'ui overlay:' "$log" | tail -1)"
printf '%s\n' "$ui_line" | grep -q '[1-9][0-9]* quads, [1-9][0-9]* glyphs' \
  || fail "UI overlay reported no quads/glyphs"
printf '%s\n' "$ui_line" | grep -q ' 0 dropped' \
  || fail "UI overlay exceeded quad budget"
echo "[ OK ] UI sample overlay: $ui_png"

# Effect capture flags: a forced image space and a forced rain weather must
# reach the frame, and the rain volume must hold live drops fed by its SPGD.
fx_png="$log_dir/probe-effects-rain.png"
run "offscreen render (effects)" render --out "$fx_png" \
  --imgs BleakFallsTEST01 --weather SkyrimOvercastRain --frames 30
[ -s "$fx_png" ] || fail "effects render wrote no PNG"
grep -q 'image space: pass on, baseline BleakFallsTEST01' "$log" \
  || fail "forced image space did not reach the frame"
grep -E 'rain live [1-9][0-9]*, .*spgd RainParticles' "$log" >/dev/null \
  || fail "forced rain drew no SPGD-fed drops"

# Graphics page settings reach an offscreen render: the post effects all on.
post_png="$log_dir/probe-post-effects.png"
run "offscreen render (graphics settings)" render --out "$post_png" --weather SkyrimClear \
  --time-of-day 17 --face-sun --set \
  graphics.bSAOEnable=on,graphics.bVolumetricLightingEnable=on,graphics.bDoDepthOfField=on,graphics.bLensFlare=on,graphics.bFXAAEnabled=on
[ -s "$post_png" ] || fail "graphics settings render wrote no PNG"
grep -q 'face sun: camera turned' "$log" || fail "face sun did not turn the camera"
echo "[ OK ] effects capture: $fx_png"

# Preview gate: a studio render of one base record must draw every angle and
# write a report per view. The images stay in the probe run directory.
preview_dir="$log_dir/preview"
run "preview (studio, all angles)" preview --mesh "meshes\\clutter\\bucket01.nif" \
  --angles all --size 320x240 --out "$preview_dir"
[ -s "$preview_dir/report.json" ] || fail "preview wrote no report.json"
if grep -q '"blank" : true' "$preview_dir/report.json"; then
  fail "preview drew a blank view"
fi
echo "[ OK ] preview output: $preview_dir"

# M3.6 interior gate: find one teleport door near Whiterun, follow XTEL in,
# render exact arrival pose, follow paired door back to exterior.
interior_png="$log_dir/probe-interior.png"
run "interior door round trip" interior --out "$interior_png"
[ -s "$interior_png" ] || fail "interior probe wrote no PNG"
echo "[ OK ] interior output: $interior_png"

# M5.6/M6.6 interior actor gate: visited interior must report at least one
# drawn actor and at least one live animation.
awk '/^--- interior door round trip/{f=1;next} /^--- /{f=0} f' "$log" \
  | grep -q ' actors ([1-9][0-9]* drawn' \
  || fail "interior probe reported no drawn actors"
awk '/^--- interior door round trip/{f=1;next} /^--- /{f=0} f' "$log" \
  | grep -q ', [1-9][0-9]* animated' \
  || fail "interior probe reported no animated actors"
echo "[ OK ] interior actors drawn + animated"

# Asset cache: a collision build of 20 meshes into a temporary folder outside the
# repo, then a check that counts every built entry as current.
cache_dir="$(mktemp -d)/AssetCache"
cache_paths="$(dirname "$cache_dir")/paths.txt"
"$cli" --data-root "$data_root" vfs ls 'meshes\clutter\*.nif' 2>>"$log" | cut -f1 | head -n 20 >"$cache_paths"
run "asset optimisation build" asset-optimisation build --folder "$cache_dir" --kinds collision --paths "$cache_paths" --width 4
grep -q '^failures 0$' "$log" || fail "asset-optimisation build reported failures"
run "asset optimisation check" asset-optimisation check --folder "$cache_dir" --kinds collision --paths "$cache_paths"
awk '/^--- asset optimisation check/{f=1;next} /^--- /{f=0} f' "$log" \
  | grep -qE '^collision[[:space:]]current [1-9][0-9]*[[:space:]]stale 0[[:space:]]missing 0$' \
  || fail "asset-optimisation check found missing collision entries"
run "asset optimisation measure" asset-optimisation measure --folder "$cache_dir" --per-kind 5
grep -qE '^textures[[:space:]]5[[:space:]].*[[:space:]]warm[[:space:]]' "$log" \
  || fail "asset-optimisation measure printed no texture row"
grep -qE '^animation[[:space:]]5[[:space:]].*[[:space:]]warm[[:space:]]' "$log" \
  || fail "asset-optimisation measure printed no animation row: retired kinds must still measure"
run "asset optimisation status" asset-optimisation status --folder "$cache_dir"
rm -rf "$(dirname "$cache_dir")"
echo "[ OK ] asset cache build + check + measure + status"

run "graphics status" graphics status


# The benchmark tour lists its scenes without opening the app.
run "benchmark scene list" benchmark --list
awk '/^--- benchmark scene list/{f=1;next} /^--- /{f=0} f' "$log" | grep -q 'quick' \
  || fail "benchmark --list showed no quick scene"
run "pex MQ101QuestScript" pex MQ101QuestScript --function OnUpdate
awk '/^--- pex MQ101QuestScript/{f=1;next} /^--- /{f=0} f' "$log" | grep -q 'StartTitleSequence' \
  || fail "pex did not show MQ101's StartTitleSequence call"

run "load-pass whiterun" load-pass --scene whiterun
grep -Eq '^1[[:space:]]cold[[:space:]]' "$log" || fail "load-pass printed no cold pass"
grep -Eq 'cold pass warmed up [1-9][0-9]* files' "$log" || fail "load-pass warmed up no files"

run "places (search finds a map marker)" places --search riverwood --limit 5
grep -Eq '^marker:[A-Za-z0-9_]+:' "$log" || fail "places printed no map marker"

run "pex-calls SendPlayerToJail" pex-calls SendPlayerToJail
grep -q ' callmethod SendPlayerToJail, ' "$log" || fail "pex-calls found no SendPlayerToJail call"

echo "[INFO] probe passed — full output in $log"
