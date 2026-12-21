#!/usr/bin/env bash
# In-game check for Measurements (the tape measure's two-click readout).
#
# The tape is held (main hand), two blocks five blocks apart are right-clicked, and
# the action bar must report "Point A" then the Euclidean distance with its deltas;
# a sneak click removes the finished measurement, and a second sneak click finds
# nothing to remove. The End's void is used so no ambient mob or item entity turns
# up in the arena.
#
#   GAME=<launcher-built horizon-client> tools/e2e.sh
#   GAME=… COUNTERFACTUAL=1 tools/e2e.sh   # a stick instead of the tape: no readout
#   GAME=… RECIPE_SELFTEST=1 tools/e2e.sh  # recipe leg only: the inverted (empty-result)
#                                          # expectation for the *correct* layout fails by design
#
# The counterfactual is how the check proves it can fail: the identical clicks with
# an item that is not the tape must produce no measurement line at all.
#
# The SDK package is one flat `.hmod` carrying the item, its assets/data and the code,
# so the game has to be one the launcher built with this package installed:
#
#   horizon-launcher native-build <this port> --instance <instance> --trust-native-code
#
# Its `horizon-ctl` (or the exported one, via `hosted workflow env (gh-slice.sh) measurements`)
# drives the run.
set -Eeuo pipefail
export LC_ALL=C

CLONE=${CLONE:-$(cd "$(dirname "$0")/../../.." && pwd)}
# Hosted checkout (gh-slice.sh prepare): the port tree is the repo root, one
# level shallower than the campaign layout, so the campaign path is absent.
if [ ! -f "$CLONE/ports/measurements/horizon-mod.toml" ]; then
    CLONE=$(cd "$(dirname "$0")/.." && pwd)
fi
PORT=${PORT:-$CLONE}
CTL=${CTL:-}
GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
# Hosted runs pass SHOT_DIR (the workflow exports it as the e2e-shots artifact):
# frames go there instead of the campaign evidence tree, which does not exist there.
EVIDENCE=${EVIDENCE:-${SHOT_DIR:-$CLONE/ports/_shared/evidence/measurements/client-box}}
mkdir -p "$EVIDENCE"
SOCK=${SOCK:-/tmp/opencode/measurements-e2e.sock}
COUNTERFACTUAL=${COUNTERFACTUAL:-0}
SELFTEST=${SELFTEST:-0}
CONFIGURED=${CONFIGURED:-0}
FARWIDTH_SELFTEST=${FARWIDTH_SELFTEST:-0}
RECIPE_SELFTEST=${RECIPE_SELFTEST:-0}
WORLD=${WORLD:-MeasurementsE2E}
TOOL=measurements:tape_measure

command -v jq >/dev/null || { echo "missing jq (every assertion parses a ctl reply)" >&2; exit 1; }
[ -n "$GAME" ] || {
    echo "GAME must name a launcher-built horizon-client carrying measurements.hmod" >&2
    echo "EXIT:2"
    exit 2
}
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -n "$CTL" ] || CTL=$(dirname "$GAME")/horizon-ctl
[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL (pass CTL=)" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
[ -f "$PORT/horizon-mod.toml" ] || { echo "missing the SDK package: $PORT" >&2; exit 1; }

# The expected distance: five blocks along X.
#
# `SELFTEST=1` inverts the *draw*, not the measurement: the points are clicked the same
# way and the readout is the same honest answer, while the package skips
# `submit_custom_geometry` so the frame holds no box. An earlier version also flipped
# this string to `6.0`, which made the inverted run die at the headless leg's readout
# assertion — long before the pixel check — so the negative leg never tested the draw
# at all (2026-12-09). The readout is not what the selftest questions.
EXPECT="Distance: 5.0 blocks (X: 5, Y: 0, Z: 0)"

SCRATCH=$(mktemp -d /tmp/opencode/measurements-home.XXXXXX)
GAME_DIR=$SCRATCH/game
export HORIZON_HOME=$GAME_DIR
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")"
rm -f "$SOCK"
# The engine's cwd is where `saves/` goes: run from scratch, never from the port.
cd "$SCRATCH"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
# The e2e guard points CTL at a shim it owns for exactly one invocation; a second
# `launch` must go to the client the shim wraps (E2E_GUARD_REAL_CTL), or the path is
# gone by then (2026-12-09 run: "e2e-guard-measurements/horizon-ctl: No such file").
raw_ctl() { local c=${E2E_GUARD_REAL_CTL:-$CTL}; "$c" --socket "$SOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; ctl logs --lines 40 >&2 || true; exit 1; }
action_bar() { ctl messages 10 | jq -r '.actionbar // empty'; }
held() { ctl inventory | jq -r '.held.item // "none"'; }
sneaking() { ctl state | jq -r '.player.sneaking // false'; }

cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    rm -rf "$SCRATCH" 2>/dev/null || true
    # Last line of every run: `check-e2e-logs.py` reads it as the verdict.
    echo "EXIT:$status"
}
trap cleanup EXIT

launch() {
    rm -f "$SOCK"
    "$CTL" --socket "$SOCK" launch --game "$GAME" --world "$WORLD" --seed 20261105 \
        --creative --headless --wait --game-dir "$GAME_DIR" --resources "$RES"
}

echo "== launch (creative, the End's void) =="
launch "$WORLD"
ctl wait-ready 120

echo "== arena: a stone floor at y=63, air above, two blocks at y=64 =="
ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
loaded=false
for _ in $(seq 1 120); do
    ctl wait 2 >/dev/null
    if [ "$(ctl block 100 63 100 | jq -r '.loaded // false')" = true ]; then
        loaded=true
        break
    fi
done
[ "$loaded" = true ] || fail "the End arena chunk never loaded"
ctl command "execute in minecraft:the_end run fill 94 63 94 111 63 111 minecraft:stone" >/dev/null
ctl command "execute in minecraft:the_end run fill 94 64 94 111 70 111 minecraft:air" >/dev/null
ctl command "execute in minecraft:the_end run setblock 100 64 100 minecraft:stone" >/dev/null
ctl command "execute in minecraft:the_end run setblock 105 64 100 minecraft:stone" >/dev/null
ctl command "execute in minecraft:the_end run kill @e[type=!player]" >/dev/null
ctl wait 6
# `setblock` answers before the change is visible to a block read on a freshly opened world
# (the 2026-12-09 run read "air" once and failed), so poll the read instead of a fixed sleep.
blocks_ok=false
for _ in $(seq 1 40); do
    if [ "$(ctl block 100 64 100 | jq -r '.block')" = "minecraft:stone" ] \
        && [ "$(ctl block 105 64 100 | jq -r '.block')" = "minecraft:stone" ]; then
        blocks_ok=true; break
    fi
    ctl wait 2 >/dev/null
done
[ "$blocks_ok" = true ] || fail "the arena blocks never read back as stone (A=$(ctl block 100 64 100 | jq -r '.block'), B=$(ctl block 105 64 100 | jq -r '.block'))"

if [ "$COUNTERFACTUAL" = 1 ]; then
    ITEM=minecraft:stick
else
    ITEM=$TOOL
fi
ctl give "$ITEM" 1 >/dev/null || fail "the package did not provide $ITEM"
ctl wait 2
ctl select "$ITEM" >/dev/null || fail "cannot select $ITEM"
ctl wait 2
[ "$(held)" = "$ITEM" ] || fail "the held item is $(held), expected $ITEM"

# Point A: right-click block A from the south.
ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
ctl wait 2
ctl interact 100 64 100 south >/dev/null || fail "cannot click block A"
ctl wait 3
first=$(action_bar)
echo "action bar after the first click: $first"

if [ "$COUNTERFACTUAL" = 1 ]; then
    case "$first" in
        *"Point A"*|*"Distance"*|*"Measurement"*)
            fail "a click without the tape printed a measurement: $first" ;;
    esac
    # And a second click must still print nothing.
    ctl command "execute in minecraft:the_end run tp @s 105.5 64 101.5" >/dev/null
    ctl wait 2
    ctl interact 105 64 100 south >/dev/null || fail "cannot click block B"
    ctl wait 3
    second=$(action_bar)
    echo "action bar after the second click: $second"
    case "$second" in
        *"Point A"*|*"Distance"*|*"Measurement"*)
            fail "a click without the tape printed a measurement: $second" ;;
    esac
    echo "PASS (counterfactual): clicks with a stick print no measurement"
    exit 0
fi

[ "$first" = "Point A: 100 64 100" ] || fail "the first click read '$first', expected 'Point A: 100 64 100'"

# Point B: click block B five blocks east.
ctl command "execute in minecraft:the_end run tp @s 105.5 64 101.5" >/dev/null
ctl wait 2
ctl interact 105 64 100 south >/dev/null || fail "cannot click block B"
ctl wait 3
second=$(action_bar)
echo "action bar after the second click: $second"
[ "$second" = "$EXPECT" ] || fail "the second click read '$second', expected '$EXPECT'"

# Sneak click: the finished measurement is removed.
ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
ctl wait 2
ctl key shift down >/dev/null
ctl wait 3
[ "$(sneaking)" = "true" ] || fail "the player is not sneaking after 'key shift down'"
ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A"
ctl wait 3
ctl key shift up >/dev/null
ctl wait 2
[ "$(sneaking)" = "false" ] || fail "the player is still sneaking after 'key shift up'"
undone=$(action_bar)
echo "action bar after the sneak click: $undone"
[ "$undone" = "Measurement cleared" ] \
    || fail "the sneak click read '$undone', expected 'Measurement cleared'"

# A second sneak click finds nothing.
ctl key shift down >/dev/null
ctl wait 3
ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A again"
ctl wait 3
ctl key shift up >/dev/null
ctl wait 2
nothing=$(action_bar)
echo "action bar after the second sneak click: $nothing"
[ "$nothing" = "No measurement to clear" ] \
    || fail "the second sneak click read '$nothing', expected 'No measurement to clear'"

echo "PASS: the tape reported point A, the 5-block distance with its deltas, and both undo answers"

# ---------------------------------------------------------------------------
# The drawn box (0.2.3): the client half must put the AABB edges on screen.
#
# `--headless` draws nothing (no renderer), so the visual leg relaunches with
# `--offscreen`, which renders without a window and still screenshots.
#
# Colour discrimination (the draw-config slice): the default config draws
# every line in yellow (diffuse 0xFED83D) with yellow labels (0xFFFF00);
# `CONFIGURED=1` pre-writes measurements-client.toml with magenta lines
# (0xC74EBD, width 6), XYZRGB labels and textSize 0.05 before the offscreen
# relaunch, so the frame must carry magenta and no longer yellow. The
# assertion counts colour families (tools/count-colours.py), which the stone
# floor, the End sky and the HUD do not contain in those shapes.
#
# `MEASUREMENTS_SELFTEST=1` for the game makes the package skip
# `submit_custom_geometry`; the identical frame must then hold no red family at
# all, and the run ends FAIL / EXIT:1 by design.
# ---------------------------------------------------------------------------
VIS_PNG=${VIS_PNG:-$EVIDENCE/box.png}

echo "== relaunch --offscreen for the drawn box (selftest leg: $SELFTEST, configured leg: $CONFIGURED) =="
ctl quit >/dev/null 2>&1 || true
# The old game frees the socket on its own schedule; launching onto a socket it still
# holds answers "Address already in use" and the launch fails before the port runs
# (2026-12-09 diagnostic). Wait for the listener to go, then remove a stale file.
for _ in $(seq 1 60); do
    # Only a process *executing* the game binary: a plain substring match also hits this
    # leg's own argv (it carries --game $GAME) and the wait never ends (2026-12-09: the
    # guard SIGTERMed the leg at its idle deadline).
    pgrep -f -- "^$GAME( |$)" >/dev/null 2>&1 || break
    sleep 1
done
sleep 1
rm -f "$SOCK"
if [ "$CONFIGURED" = 1 ]; then
    mkdir -p "$GAME_DIR/config"
    cat > "$GAME_DIR/config/measurements-client.toml" <<'TOML'
[client]
lineColor = "MAGENTA"
textColor = "XYZRGB"
textSize = 0.05
lineWidth = 6.0
lineWidthMax = 6.0
TOML
    echo "configured-leg config written to $GAME_DIR/config/measurements-client.toml:"
    cat "$GAME_DIR/config/measurements-client.toml"
elif [ "$CONFIGURED" = 2 ]; then
    # Far-width + RANDOM leg: width 2 near, width 10 past 48 blocks, and a
    # RANDOM dye per box. textColor is RANDOM too, resolved from the same
    # per-box seed, so the labels carry the box's own dye family instead of
    # polluting the family counts with a second colour.
    mkdir -p "$GAME_DIR/config"
    cat > "$GAME_DIR/config/measurements-client.toml" <<'TOML'
[client]
lineColor = "RANDOM"
textColor = "RANDOM"
textSize = 0.02
lineWidth = 2.0
lineWidthMax = 10.0
TOML
    echo "farwidth-leg config written to $GAME_DIR/config/measurements-client.toml:"
    cat "$GAME_DIR/config/measurements-client.toml"
fi
MEASUREMENTS_SELFTEST=$([ "$SELFTEST" = 1 ] && echo 1 || echo 0) \
    raw_ctl launch --game "$GAME" --world "$WORLD-vis" --seed 20261105 \
    --creative --offscreen --wait --game-dir "$GAME_DIR" --resources "$RES" \
    || fail "the --offscreen launch failed"
ctl wait-ready 180 || fail "the offscreen world never became ready"
if [ -f "$GAME_DIR/config/measurements-client.toml" ]; then
    echo "config file in force ($GAME_DIR/config/measurements-client.toml):"
    cat "$GAME_DIR/config/measurements-client.toml"
else
    echo "no config file was written under $GAME_DIR/config (defaults would apply)"
fi

# A new world folder, so the arena is rebuilt from scratch. The offscreen launch opens the
# Overworld; a plain `/execute in <dim> run tp @s` moves the command's context, not the player,
# so the player is moved explicitly with a dimension-qualified teleport and the move is read
# back from `ctl state` before anything is built.
#
# The teleport is only accepted once the new world's spawn chunks are loaded: early in a cold
# offscreen launch the command runs before the End level exists and the player stays in the
# Overworld (the 2026-12-09 run failed here with one teleport and a 20-tick read). So the wait
# after each try is 40 ticks, as the other End-arena legs use, and the read is repeated.
moved=false
for _ in $(seq 1 15); do
    ctl command "execute in minecraft:the_end run tp @s 100.5 65 101.5" >/dev/null
    ctl wait 40 >/dev/null
    if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then moved=true; break; fi
done
[ "$moved" = true ] || fail "the player never entered the End for the offscreen leg (dimension $(ctl state | jq -r '.dimension // "?"'))"
ctl command "execute in minecraft:the_end run tp @s 100.5 65 101.5" >/dev/null
ctl wait 10
found=false
for _ in $(seq 1 120); do
    ctl wait 2 >/dev/null
    if [ "$(ctl block 100 63 100 | jq -r '.loaded // false')" = true ]; then found=true; break; fi
done
[ "$found" = true ] || fail "the offscreen arena chunk never loaded"
ctl command "execute in minecraft:the_end run fill 94 63 94 111 63 111 minecraft:stone" >/dev/null
ctl command "execute in minecraft:the_end run fill 94 64 94 111 70 111 minecraft:air" >/dev/null
ctl command "execute in minecraft:the_end run setblock 100 64 100 minecraft:stone" >/dev/null
ctl command "execute in minecraft:the_end run setblock 105 64 100 minecraft:stone" >/dev/null
# The preview target: a third block three east of A. `ClientHost::crosshair_target`
# is the game's ordinary pick — "using the game's targeting ray, reach and
# occlusion" (pin `client_view.rs`) — so the preview only exists with the
# crosshair on a block *within reach*. Aiming at B (105) from a stand that also
# frames A puts B beyond reach (the finished leg's `looking-at: none`); C at
# 103 is inside reach from a stand south-west of it while A stays in frame.
ctl command "execute in minecraft:the_end run setblock 103 64 100 minecraft:stone" >/dev/null
ctl command "execute in minecraft:the_end run kill @e[type=!player]" >/dev/null
ctl command "execute in minecraft:the_end run time set 6000" >/dev/null
ctl wait 6
# As in the default leg: a `setblock` answer precedes the visible change on a fresh world.
vis_ok=false
for _ in $(seq 1 40); do
    if [ "$(ctl block 100 64 100 | jq -r '.block')" = "minecraft:stone" ] \
        && [ "$(ctl block 105 64 100 | jq -r '.block')" = "minecraft:stone" ]; then
        vis_ok=true; break
    fi
    ctl wait 2 >/dev/null
done
[ "$vis_ok" = true ] || fail "the offscreen arena blocks never read back as stone"

ctl give "$TOOL" 1 >/dev/null || fail "the package did not provide $TOOL (visual leg)"
ctl wait 2
ctl select "$TOOL" >/dev/null || fail "cannot select the tape (visual leg)"
ctl wait 2
[ "$(held)" = "$TOOL" ] || fail "the held item is $(held), expected $TOOL (visual leg)"

# The two clicks need the player *within interaction reach* of each block (the pin's own
# `break` doc says "the block must be within reach"), while the screenshot needs the whole
# 5-long box in frame. Those pull apart, so the leg does them separately: stand 1.5 blocks
# south of each block for its click (exactly the default leg's proven invocation, face
# `south`), then step back to a viewing stand for the frame. The 2026-12-09 run clicked from
# 6.5 blocks and `ctl interact` refused block A.
cli_click() { # X Z — stand 1.5 south of the block and right-click its south face
    ctl command "execute in minecraft:the_end run tp @s $1.5 64 $(($2 + 1)).5" >/dev/null
    ctl wait 2
    ctl interact "$1" 64 "$2" south >/dev/null || fail "cannot click block $1 64 $2 (visual leg)"
    ctl wait 3
}

cli_click 100 100
a_bar=$(action_bar)
echo "action bar after point A (offscreen leg): $a_bar"
[ "$a_bar" = "Point A: 100 64 100" ] || fail "the offscreen A click read '$a_bar', expected 'Point A: 100 64 100'"

# Extract one family's count from a count-colours.py line.
family_count() { echo "$2" | sed -n "s/.*$1=\([0-9][0-9]*\).*/\1/p"; }
# Anchored extraction (start-of-field), so `blue` never matches `light_blue=`.
field() { echo "$2" | tr ' ' '\n' | sed -n "s/^$1=\([0-9][0-9]*\)$/\1/p"; }
# Euclidean distance from the player's feet to the finished box centre
# (103, 64.5, 100.5); the eye adds ~1.6 in Y, far inside the 48 margin here.
centre_dist() {
    ctl state | jq -r '.player.position | @tsv' | awk -F '\t' \
        '{dx=$1-103.0; dy=$2-64.5; dz=$3-100.5; printf "%.1f", sqrt(dx*dx+dy*dy+dz*dz)}'
}

# ---------------------------------------------------------------------------
# Unfinished preview across dimensions (CONFIGURED=2 only): the dimbox
# slice's `## Next slice` gap -- `draws_in` gates the whole client session
# (preview included, `src/lib.rs:281-283`), but every preview frame so far
# was taken in its point A's dimension. This leg clicks NA (-100,1,-100)
# in the Nether ONLY, aims at NB (-105,3,-105) without clicking (the
# preview control: the same CYAN box as the nether/dimreset legs, centre
# [-102.0,2.5,-102.0], lengths [6,3,6], seed `0x80714ebd07703359` %16 = 9),
# then teleports to the End at the dimbox coords (-102.5,3,-94.5,
# dimension asserted `minecraft:the_end`), places and reads back a stone
# at NB's coords (-105,3,-105) in the End, and aims at it WITHOUT clicking
# from the same proven stand shape. Expected counts, stated before
# playing: the Nether preview control must carry CYAN >= 40 (the identical
# box/frame measured 1105 in the dimreset leg and 1304 in the nether leg
# of prior runs); an unchecked stale preview is the identical geometry
# drawn ThroughWalls from the identical stand, so it would carry a
# comparable >= 40 here -- the fixed port must read CYAN 0 (< 40 asserted,
# every saturated family < 40) because `player_tick_post` still feeds the
# End crosshair into the client preview (`src/lib.rs:198-204`) but
# `submit_custom_geometry` gates the draw on the dimension tag. Clicking
# the End stone must then read a fresh `Point A: -105 3 -105` (the 0.2.6
# dimension-change reset at click time). Own sealed Nether arena (the
# nether/dimreset leg's), built and read back with the dimension asserted
# from `ctl state` at entry, at the read-backs, before the NA click and
# in both frames; a small End platform (fill at y=0) carries the NB stone
# and its stand in the void, read back as stone before the aim. No click
# or clear happens between the Nether preview and the End aim -- that
# omission is the leg. Both captures carry the bounded pose retry
# (re-aim + short wait, <=6 captures, final frame asserted with unchanged
# thresholds). Return-trip extension (this slice): after the End aim,
# teleport BACK to the Nether preview stand (-104.5,2,-100.5) with the
# dimension asserted `minecraft:the_nether`, aim at NB again WITHOUT
# clicking (looking-at pos [-105,3,-105]) -- CYAN must be >= 40 again,
# comparable to the same-run preview control from the identical stand
# (both hundreds in prior runs; the 60-tick action-bar overlay from the
# NA click has normally expired by the return, so the return bar read
# is asserted to be the still-only `Point A: -100 1 -100` or empty from
# that expiry -- never a Distance or a fresh point -- and the NB click
# then proves continuity exactly). No click or clear happens between
# the Nether preview, the End aim and the Nether return aim -- that
# omission is the leg. Then click NB in the Nether for
# `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`. Previewtwin extension
# (this slice): after the NB click a fresh unfinished NA is committed
# in the Nether (`Point A: -100 1 -100`), the End stone at NB's coords
# is clicked (`Point A: -105 3 -105` in the End, the dimension-change
# reset retagging/clearing both halves), and the player teleports back
# to the identical Nether preview stand (-104.5,2,-100.5, dimension
# asserted `minecraft:the_nether`) and aims at NB WITHOUT clicking:
# cyan must be **exactly 0** (every other saturated family 0 too;
# brown < 40 pose threshold as everywhere) -- contrast the returntrip
# no-click preview return from the identical stand, cyan 1657-2038
# (returntrip slice; 2259 in its green run). A redraw after the
# intervening click is a defect, asserted by name below. This leg runs first under
# CONFIGURED=2 so its SELFTEST exit is its own verdict; afterwards the
# fresh End A is sneak-cleared in the End, point A (100,64,100) is
# restarted in the End and the End platform is removed, restoring
# exactly the only-End-A state the dimension-reset leg below expects
# (it teleports to the Nether and clicks NA with no clear). Distincttwin
# extension (this slice): a third unfinished cycle after the previewtwin
# frame -- a fresh NA is committed in the Nether, an End stone is placed
# and read back at NA's coords (-100,1,-100) and clicked in the End for a
# fresh `Point A: -100 1 -100` (the dimension-change reset), the End NB
# stone (-105,3,-105) is aimed at WITHOUT clicking (the in-End preview
# control: the identical CYAN [6,3,6] box, now legitimately drawn in the
# End, cyan >= 40 expected in the same run), then the player teleports
# BACK to the Nether preview stand (-104.5,2,-100.5, dimension asserted
# `minecraft:the_nether`) and aims NB WITHOUT clicking: cyan must be
# **exactly 0** (every other saturated family 0 too) -- and because the
# fresh End A (-100,1,-100) != NB (-105,3,-105) (deltas 5,2,5), a
# zero-length prospective box cannot explain the 0, unlike the
# previewtwin frame where A sat at NB's own coords. Contrast the same-run
# preview control cyan >= 40 and the no-click returntrip return (1645 in
# the previewtwin slice, cyan 1657-2038 in the returntrip slice) from the
# identical stand. A redraw here is a defect, asserted by name below.
# Restore is then explicit: sneak-clear the fresh End A at NA's coords,
# restart `Point A: 100 64 100`, remove the End platform (NA stone too).
# Endreentry extension (this slice): a fourth unfinished cycle after
# the distinct Nether frame -- teleport BACK to the End preview stand
# (-104.5,2,-100.5, dimension asserted `minecraft:the_end`), read the
# End NA (-100,1,-100) and NB (-105,3,-105) stones back as stone
# BEFORE aiming, then aim the End NB stone WITHOUT clicking: cyan
# must be >= 40 again, comparable to the same-run in-End distinct
# control (1652 in the distincttwin slice, identical stand/aim) --
# the End-tagged session was kept across the Nether sojourn, only its
# draw was gated; contrast the distinct Nether frame's exactly 0 in
# the same run. No click happens on the re-entry aim (session
# continuity is the assertion). Sequencing: this leg runs BEFORE the
# restore below removes the End platform, so NA/NB read back as built;
# the restore then sneak-clears the fresh End A at NA's coords where
# it still stands and removes the platform exactly as before.
# Endfinishedreturn extension (this slice): a finished-box cycle in
# the End after the endreentry frame (and after the endpreviewtwin
# cycle below). Its pre-clear sneak-clicks the End NA stone: the
# session then pending is the twin's fresh unfinished Nether A, which
# that click's dimension change clears before the pop, so the clear
# reads `No measurement to clear` (adapted clear bar). Then End NA
# (-100,1,-100) and End
# NB (-105,3,-105) are clicked on the existing platform for
# `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`. Expected counts stated
# before playing: the End finished control frame (stand
# -102.5,3,-94.5 aimed at the centre [-102.0,2.5,-102.0], the dimbox
# finished stand) CYAN >= 40 in the same run -- the identical CYAN
# [6,3,6] box the dimreset leg measured in the Nether from this stand;
# teleport to the Nether at the same coords (dimension asserted
# `minecraft:the_nether`, sealed arena standing), aim the centre
# WITHOUT clicking: CYAN exactly 0, every other saturated family 0
# (brown < 40 pose threshold); teleport BACK to the End stand
# (dimension asserted `minecraft:the_end`, End NA/NB stones read back
# as stone BEFORE the aim), aim the centre WITHOUT clicking: CYAN
# >= 40 again, comparable to the same-run End finished control. No
# click happens on the Nether or re-entry aims (continuity is the
# assertion); bars on those aims are the finish `Distance: 7.3 ...`
# or expired-empty, never a fresh `Point A:`. Stays 0 on re-entry is
# a defect (finished session dropped, not merely draw-gated),
# asserted by name below (`END-FINISHED BOX DID NOT RETURN`: TDD fix
# + bump). Sequencing vs restore: this leg runs BEFORE the restore
# below removes the End platform, so NA/NB still stand exactly as
# built and are read back in the End before the aims; the restore
# then sneak-clicks the End NA stone, restarts `Point A: 100 64 100`
# and removes the platform (after the endfinishedtwin cycle below
# that sneak-click reads `No measurement to clear`, because the
# intervening Nether click already cleared/retagged the session and
# the click-time dimension change clears it again before the pop).
# Endfinishedtwin extension (this slice): the counterfactual twin of
# the no-click re-entry above, running AFTER that re-entry frame (so
# its >= 40 contrast stands earlier in the same run) and BEFORE the
# restore removes the End platform. Teleport to the Nether NA click
# stand (-99.5,1,-98.5, dimension asserted `minecraft:the_nether`,
# Nether NA stone read back), click NA (-100,1,-100) for a fresh
# `Point A: -100 1 -100` (the click-time dimension reset retagging
# the End-tagged finished session to an unfinished Nether one), then
# teleport BACK to the identical End finished stand (-102.5,3,-94.5,
# dimension asserted `minecraft:the_end`, End NA/NB stones read back
# as stone BEFORE the aim) and aim the centre [-102.0,2.5,-102.0]
# WITHOUT clicking: CYAN must be **exactly 0** (every other saturated
# family 0; brown < 40 pose threshold), bar the Nether
# `Point A: -100 1 -100` or expired-empty, never the finish
# `Distance: 7.3 ...` -- contrast the same-run End finished control
# (>= 40) and no-click re-entry (>= 40) from this identical
# stand/aim. Expected counts stated before playing (echo below):
# End finished control >= 40 same run; Nether click mints fresh
# Point A; End re-entry aim exactly 0 every family. A redraw here
# is a defect (the intervening click did not retag/clear),
# asserted by name below (`END-FINISHED BOX REDREW AFTER THE
# INTERVENING CLICK`: TDD fix + bump).
# Endpreviewtwin extension (this slice): the counterfactual twin of
# the no-click End re-entry above, running AFTER that re-entry frame
# (so its >= 40 contrast, cyan 1509-2029 in prior slices, stands
# earlier in the same run) and BEFORE the endfinishedreturn cycle.
# Teleport to the Nether NA click stand (-99.5,1,-98.5, dimension
# asserted `minecraft:the_nether`, Nether NA stone read back), click
# NA (-100,1,-100) for a fresh `Point A: -100 1 -100` (the click-time
# dimension reset retagging the End-tagged unfinished session to an
# unfinished Nether one), then teleport BACK to the identical End
# preview stand (-104.5,2,-100.5, dimension asserted
# `minecraft:the_end`, End NA/NB stones read back as stone BEFORE the
# aim) and aim the End NB stone (-105,3,-105) WITHOUT clicking: CYAN
# must be **exactly 0** (every other saturated family 0; brown < 40
# pose threshold), bar the Nether `Point A: -100 1 -100` or
# expired-empty, never a Distance -- contrast the no-click re-entry
# >= 40 from this identical stand/aim measured just before in the
# same run. Expected counts stated before playing (echo below): End
# re-entry >= 40 same run (1509-2029 in prior slices); Nether click
# mints fresh Point A; End twin aim exactly 0 every family. A redraw
# here is a defect (the intervening click did not retag/clear),
# asserted by name below (`END-PREVIEW REDREW AFTER THE INTERVENING
# CLICK`: TDD fix + bump). Restore is explicit: the endfin pre-clear
# below sneak-clicks the End NA stone, whose click-time dimension
# change clears the Nether-tagged unfinished A before the pop, so
# that clear reads `No measurement to clear` (adapted clear bar,
# stated in the harness) before End NA is clicked fresh.
# (Its PNG variables are DIMPREVIEW_*: never reuse another leg's variable
# names -- the faraway collision lesson.)
# `MEASUREMENTS_SKIP_DIMPREVIEW=1` skips this leg (default off): a later
# leg's SELFTEST branch is otherwise unreachable in a full SELFTEST run,
# because this leg's SELFTEST exit pre-empts it -- the finishedreturn
# slice needs the dimbox SELFTEST frame from the second leg. The state
# this leg restores (only End A committed) is exactly the state the
# offscreen leg above leaves, so the next leg is unaffected.
# ---------------------------------------------------------------------------
if [ "${MEASUREMENTS_SKIP_DIMPREVIEW:-0}" = 1 ]; then
    echo "dimpreview leg skipped (MEASUREMENTS_SKIP_DIMPREVIEW=1): reaching the dimreset/dimbox SELFTEST branch, which this leg's own SELFTEST exit would otherwise pre-empt; only End A (100,64,100) is committed, exactly the state the dimreset leg expects"
fi
if [ "$CONFIGURED" = 2 ] && [ "${MEASUREMENTS_SKIP_DIMPREVIEW:-0}" != 1 ]; then
    DIMPREVIEW_PREVIEW_PNG=${DIMPREVIEW_PREVIEW_PNG:-$EVIDENCE/box-dimpreview-preview.png}
    DIMPREVIEW_STALE_PNG=${DIMPREVIEW_STALE_PNG:-$EVIDENCE/box-dimpreview-stale.png}
    DIMPREVIEW_RETURN_PNG=${DIMPREVIEW_RETURN_PNG:-$EVIDENCE/box-dimpreview-return.png}
    DIMPREVIEW_TWIN_PNG=${DIMPREVIEW_TWIN_PNG:-$EVIDENCE/box-dimpreview-twin.png}
    DIMPREVIEW_DISTINCT_END_PNG=${DIMPREVIEW_DISTINCT_END_PNG:-$EVIDENCE/box-dimpreview-distinct-end.png}
    DIMPREVIEW_DISTINCT_PNG=${DIMPREVIEW_DISTINCT_PNG:-$EVIDENCE/box-dimpreview-distinct.png}
    DIMPREVIEW_ENDREENTRY_PNG=${DIMPREVIEW_ENDREENTRY_PNG:-$EVIDENCE/box-dimpreview-endreentry.png}
    DIMPREVIEW_ENDFIN_PNG=${DIMPREVIEW_ENDFIN_PNG:-$EVIDENCE/box-dimpreview-endfin.png}
    DIMPREVIEW_ENDFIN_NETHER_PNG=${DIMPREVIEW_ENDFIN_NETHER_PNG:-$EVIDENCE/box-dimpreview-endfin-nether.png}
    DIMPREVIEW_ENDFIN_RETURN_PNG=${DIMPREVIEW_ENDFIN_RETURN_PNG:-$EVIDENCE/box-dimpreview-endfin-return.png}
    DIMPREVIEW_ENDFINTWIN_PNG=${DIMPREVIEW_ENDFINTWIN_PNG:-$EVIDENCE/box-dimpreview-endfintwin.png}
    DIMPREVIEW_ENDPREVIEWTWIN_PNG=${DIMPREVIEW_ENDPREVIEWTWIN_PNG:-$EVIDENCE/box-dimpreview-endpreviewtwin.png}
    echo "== dimpreview leg (first CONFIGURED=2 leg): click NA (-100,1,-100) in the Nether ONLY (fresh Point A, stale 289.8 absent), aim NB (-105,3,-105) without clicking (preview control CYAN >= 40 expected; the identical box/frame measured 1105-1304 in prior runs); teleport to the End at (-102.5,3,-94.5) (dimension asserted the_end), place/read back a stone at NB's coords (-105,3,-105), aim at it without clicking -- CYAN must be 0 (< 40) while an unchecked stale preview would draw >= 40 of the identical CYAN [6,3,6] geometry; then teleport BACK to the Nether stand (-104.5,2,-100.5) (dimension asserted the_nether), aim NB again without clicking -- CYAN must be >= 40 again (same-run comparable to the preview control; return bar still only 'Point A: -100 1 -100' or expired-empty, never Distance/fresh); then click NB in the Nether for 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)'; then commit a fresh unfinished NA in the Nether, click the End stone at NB's coords for a fresh 'Point A: -105 3 -105', teleport BACK to the identical Nether stand and aim NB without clicking -- post-click CYAN must be exactly 0 (every other saturated family 0; contrast the no-click returntrip return 1657-2038 from this stand); then a distinct-coords cycle: fresh NA in the Nether, place/read back an End stone at NA coords (-100,1,-100) and click it in the End for a fresh 'Point A: -100 1 -100', aim the End NB stone (-105,3,-105) WITHOUT clicking (in-End preview control CYAN >= 40 expected, same run, identical CYAN box now legitimately drawn in the End), teleport BACK to the Nether stand (dimension asserted the_nether) and aim NB without clicking -- post-click CYAN must be exactly 0 (every other saturated family 0; A=-100,1,-100 != NB=-105,3,-105 so zero-length cannot explain it; contrast the same-run preview control >= 40 and the 1645 no-click returntrip return); then an end-reentry leg BEFORE any restore removal: teleport BACK to the End stand (-104.5,2,-100.5) (dimension asserted the_end, End NA/NB stones read back as stone before aiming), aim the End NB stone WITHOUT clicking -- CYAN must be >= 40 again, comparable to the same-run in-End distinct control, while the distinct Nether frame just before read exactly 0 (expected counts stated before playing: in-End control >= 40, Nether return 0, End re-entry >= 40 comparable to control; no click on the re-entry aim); then an endpreviewtwin leg AFTER that endreentry frame and BEFORE the endfinishedreturn cycle: teleport to the Nether NA click stand (-99.5,1,-98.5, dimension asserted the_nether, Nether NA stone read back) and click NA (-100,1,-100) for a fresh 'Point A: -100 1 -100' (the click-time dimension reset retagging the End-tagged unfinished session), teleport BACK to the identical End preview stand (-104.5,2,-100.5, dimension asserted the_end, End NA/NB stones read back as stone before the aim) and aim the End NB stone (-105,3,-105) WITHOUT clicking -- CYAN must be exactly 0, every other saturated family 0, bar the Nether 'Point A: -100 1 -100' or expired-empty, never a Distance (expected counts stated before playing: no-click End re-entry >= 40 same run, 1509-2029 in prior slices, Nether click mints fresh Point A, End twin aim exactly 0 every family); then an endfinishedreturn leg BEFORE any restore removal: sneak-click the End NA stone to clear the twin's Nether A (click-time dimension change clears it before the pop, reading 'No measurement to clear' -- the adapted clear bar), click End NA then End NB for 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' (End finished control from the -102.5,3,-94.5 stand aimed at the centre [-102.0,2.5,-102.0]: CYAN >= 40 expected same run), teleport to the Nether at the same coords (dimension asserted the_nether) and aim the centre WITHOUT clicking -- CYAN exactly 0, every other saturated family 0 -- then teleport BACK to the End stand (dimension asserted the_end, End NA/NB stones read back as stone before the aim) and aim the centre WITHOUT clicking -- CYAN >= 40 again, comparable to the End finished control (expected counts stated before playing: End finished control >= 40, Nether centre aim exactly 0, End re-entry >= 40 comparable; no click on the Nether/re-entry aims; bars the finish Distance or expired-empty, never a fresh Point A); then an endfinishedtwin leg AFTER that no-click re-entry frame and BEFORE any restore removal: teleport to the Nether NA click stand (-99.5,1,-98.5, dimension asserted the_nether, Nether NA stone read back) and click NA (-100,1,-100) for a fresh 'Point A: -100 1 -100' (the click-time dimension reset retagging the End-tagged finished session), teleport BACK to the End finished stand (-102.5,3,-94.5, dimension asserted the_end, End NA/NB stones read back as stone before the aim) and aim the centre [-102.0,2.5,-102.0] WITHOUT clicking -- CYAN must be exactly 0, every other saturated family 0, bar the Nether 'Point A: -100 1 -100' or expired-empty, never the finish Distance (expected counts stated before playing: End finished control >= 40 same run, Nether click mints fresh Point A, End re-entry aim exactly 0 every family; contrast the no-click re-entry >= 40 from this identical stand measured just before) =="
    # Enter the Nether first and assert the dimension from `ctl state`,
    # as the dimreset leg does: the arena must be built (and read back)
    # in the Nether, and the interim End A is deliberately NOT cleared
    # before the NA click (the dimension change must drop it).
    dimpreview_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_nether run tp @s -100.5 10 -100.5" >/dev/null
        ctl wait 10
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ]; then
            dimpreview_moved=true; break
        fi
    done
    [ "$dimpreview_moved" = true ] || fail "the player never entered the Nether for the dimpreview leg (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimpreview leg dimension asserted after entry: $(ctl state | jq -r '.dimension // "?"')"
    dimpreview_found=false
    for _ in $(seq 1 120); do
        ctl wait 2 >/dev/null
        if [ "$(ctl block -100 0 -100 | jq -r '.loaded // false')" = true ]; then
            dimpreview_found=true
            break
        fi
    done
    [ "$dimpreview_found" = true ] || fail "the dimpreview arena chunk never loaded"
    ctl command "execute in minecraft:the_nether run fill -111 0 -111 -94 0 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -111 1 -111 -94 7 -94 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_nether run setblock -100 1 -100 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run setblock -105 3 -105 minecraft:stone" >/dev/null
    # Seal the arena in a stone shell so Nether lava/fire outside
    # cannot flow into the cavity (the nether leg's lesson).
    ctl command "execute in minecraft:the_nether run fill -111 0 -112 -94 8 -112 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -111 0 -93 -94 8 -93 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -112 0 -111 -112 8 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -93 0 -111 -93 8 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -112 8 -112 -93 8 -93 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run kill @e[type=!player]" >/dev/null
    ctl wait 6
    # Teleport onto the built floor now, so the client's y=0 section
    # syncs before the read-back poll (the negative-Y lesson).
    ctl command "execute in minecraft:the_nether run tp @s -100.5 2 -100.5" >/dev/null
    ctl wait 4
    echo "dimpreview leg dimension asserted at read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not in the Nether at the dimpreview-leg read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 3 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 0 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            dimpreview_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$dimpreview_ok" = true ] || fail "the dimpreview arena blocks never read back as stone (NA=$(ctl block -100 1 -100 | jq -r '.block'), NB=$(ctl block -105 3 -105 | jq -r '.block'), floor=$(ctl block -102 0 -102 | jq -r '.block'))"
    echo "dimpreview arena read-backs: NA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block'), NB (-105,3,-105)=$(ctl block -105 3 -105 | jq -r '.block'), floor (-102,0,-102)=$(ctl block -102 0 -102 | jq -r '.block')"
    # Click NA only (dimension asserted from `ctl state` immediately
    # before): the fresh bar proves the End A was dropped; NB is NOT
    # clicked in the Nether -- the measurement stays unfinished.
    ctl command "execute in minecraft:the_nether run tp @s -99.5 1 -98.5" >/dev/null
    ctl wait 2
    echo "dimpreview dimension asserted before the NA click: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not in the Nether before the NA click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot click block NA (dimpreview leg, only point in the Nether)"
    ctl wait 3
    dimpreview_a_bar=$(action_bar)
    echo "action bar after clicking NA only in the Nether (dimpreview leg): $dimpreview_a_bar"
    [ "$dimpreview_a_bar" != "Distance: 289.8 blocks (X: 200, Y: 63, Z: 200)" ] \
        || fail "STALE SESSION: the NA click read '$dimpreview_a_bar', the distance from the stale End A (100,64,100) -- the dimension-change reset is broken and was NOT softened"
    [ "$dimpreview_a_bar" = "Point A: -100 1 -100" ] \
        || fail "the dimpreview leg read '$dimpreview_a_bar' after clicking NA, expected a fresh 'Point A: -100 1 -100' (a stale End session would read 'Distance: 289.8 blocks (X: 200, Y: 63, Z: 200)')"
    # Preview control frame: level stone stand due south of NB, within
    # reach of its centre, no click. Looking north is the proven
    # brown-free aim.
    ctl command "execute in minecraft:the_nether run setblock -105 1 -101 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_nether run tp @s -104.5 2 -100.5" >/dev/null
    ctl wait 2
    ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot aim the crosshair at NB (dimpreview preview-control frame)"
    ctl wait 4
    dimpreview_json=$(ctl looking-at 2>/dev/null)
    dimpreview_pos=$(printf '%s\n' "$dimpreview_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    dimpreview_looking=$(printf '%s\n' "$dimpreview_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "dimpreview preview-control frame camera looking at: $dimpreview_looking (pos $dimpreview_pos)"
    [ "$dimpreview_pos" = "[-105,3,-105]" ] \
        || fail "the dimpreview preview-control frame's crosshair is on pos '$dimpreview_pos' ($dimpreview_looking), expected [-105,3,-105] (block NB)"
    dimpreview_pre_bar=$(action_bar)
    echo "action bar after aiming at NB without clicking (dimpreview leg): $dimpreview_pre_bar"
    [ "$dimpreview_pre_bar" = "Point A: -100 1 -100" ] \
        || fail "the dimpreview leg read '$dimpreview_pre_bar' after aiming at NB, expected only 'Point A: -100 1 -100' (no click may commit anything)"
    rm -f "$DIMPREVIEW_PREVIEW_PNG"
    ctl screenshot "$DIMPREVIEW_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (dimpreview preview-control frame)"
    [ -s "$DIMPREVIEW_PREVIEW_PNG" ] || fail "no dimpreview preview-control screenshot was written to $DIMPREVIEW_PREVIEW_PNG"
    echo "dimpreview preview-control screenshot: $DIMPREVIEW_PREVIEW_PNG ($(stat -c %s "$DIMPREVIEW_PREVIEW_PNG") bytes)"
    # Bounded pose retry (the ceiling slice's lesson): the held tape's bob
    # pose can put its brown handle in the counted band on one capture.
    # Re-aim and recapture, at most 6 times; the final frame is asserted
    # below with unchanged thresholds. The bar was already read above, so
    # the retries do not affect its window.
    dimpreview_tries=0
    while [ "$dimpreview_tries" -lt 6 ]; do
        dimpreview_now=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_PREVIEW_PNG") || fail "the dimpreview preview-control PNG could not be parsed (pose retry)"
        dimpreview_brown_now=$(field brown "$dimpreview_now")
        [ "$dimpreview_brown_now" -lt 40 ] && break
        dimpreview_tries=$((dimpreview_tries + 1))
        echo "dimpreview preview-control frame pose retry $dimpreview_tries: brown=$dimpreview_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at NB (dimpreview preview pose retry)"
        ctl wait 4
        rm -f "$DIMPREVIEW_PREVIEW_PNG"
        ctl screenshot "$DIMPREVIEW_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (dimpreview preview-control frame, pose retry)"
        [ -s "$DIMPREVIEW_PREVIEW_PNG" ] || fail "no dimpreview preview-control screenshot was written to $DIMPREVIEW_PREVIEW_PNG (pose retry)"
        echo "dimpreview preview-control screenshot after pose retry $dimpreview_tries: $DIMPREVIEW_PREVIEW_PNG ($(stat -c %s "$DIMPREVIEW_PREVIEW_PNG") bytes)"
    done
    ctl command "execute in minecraft:the_nether run setblock -105 1 -101 minecraft:air" >/dev/null
    ctl wait 2
    # Teleport to the End at the dimbox coords -- NO click, NO clear --
    # assert the dimension, then build the small End platform carrying
    # a stone at NB's coords (-105,3,-105) and the proven stand stone.
    # The crosshair then really targets that End stone, so an unchecked
    # stale preview would be fed the same target and draw here.
    dimpreview_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_end run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then
            dimpreview_moved=true; break
        fi
    done
    [ "$dimpreview_moved" = true ] || fail "the player never entered the End for the dimpreview leg (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimpreview dimension asserted after entry: $(ctl state | jq -r '.dimension // "?"')"
    ctl command "execute in minecraft:the_end run fill -108 0 -108 -99 0 -99 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -105 3 -105 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -105 1 -101 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run kill @e[type=!player]" >/dev/null
    ctl wait 6
    # Teleport onto the built platform now, so the client's sections
    # sync before the read-back poll (the negative-Y lesson).
    ctl command "execute in minecraft:the_end run tp @s -104.5 1 -100.5" >/dev/null
    ctl wait 4
    echo "dimpreview dimension asserted at End read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the dimpreview-leg read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -105 3 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 1 -101 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 0 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            dimpreview_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$dimpreview_ok" = true ] || fail "the dimpreview End blocks never read back as stone (NB=$(ctl block -105 3 -105 | jq -r '.block'), stand=$(ctl block -105 1 -101 | jq -r '.block'), floor=$(ctl block -102 0 -102 | jq -r '.block'))"
    echo "dimpreview End read-backs: NB (-105,3,-105)=$(ctl block -105 3 -105 | jq -r '.block'), stand (-105,1,-101)=$(ctl block -105 1 -101 | jq -r '.block'), floor (-102,0,-102)=$(ctl block -102 0 -102 | jq -r '.block')"
    # Aim at the End NB stone WITHOUT clicking, from the stand stone
    # (feet y=2 on its top, eye ~3.6 vs NB centre 3.5 -- the same proven
    # shape as the Nether control just above).
    ctl command "execute in minecraft:the_end run tp @s -104.5 2 -100.5" >/dev/null
    ctl wait 2
    ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot aim the crosshair at the End NB stone (dimpreview stale-preview frame)"
    ctl wait 4
    dimpreview_json=$(ctl looking-at 2>/dev/null)
    dimpreview_pos=$(printf '%s\n' "$dimpreview_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    dimpreview_looking=$(printf '%s\n' "$dimpreview_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "dimpreview End aim frame camera looking at: $dimpreview_looking (pos $dimpreview_pos)"
    [ "$dimpreview_pos" = "[-105,3,-105]" ] \
        || fail "the dimpreview End aim frame's crosshair is on pos '$dimpreview_pos' ($dimpreview_looking), expected [-105,3,-105] (the End stone at NB's coords)"
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the dimpreview aim frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    rm -f "$DIMPREVIEW_STALE_PNG"
    ctl screenshot "$DIMPREVIEW_STALE_PNG" >/dev/null || fail "ctl screenshot failed (dimpreview End aim frame)"
    [ -s "$DIMPREVIEW_STALE_PNG" ] || fail "no dimpreview End aim screenshot was written to $DIMPREVIEW_STALE_PNG"
    echo "dimpreview End aim screenshot: $DIMPREVIEW_STALE_PNG ($(stat -c %s "$DIMPREVIEW_STALE_PNG") bytes)"
    dimpreview_tries=0
    while [ "$dimpreview_tries" -lt 6 ]; do
        dimpreview_now=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_STALE_PNG") || fail "the dimpreview End aim PNG could not be parsed (pose retry)"
        dimpreview_brown_now=$(field brown "$dimpreview_now")
        [ "$dimpreview_brown_now" -lt 40 ] && break
        dimpreview_tries=$((dimpreview_tries + 1))
        echo "dimpreview End aim frame pose retry $dimpreview_tries: brown=$dimpreview_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at the End NB stone (dimpreview pose retry)"
        ctl wait 4
        rm -f "$DIMPREVIEW_STALE_PNG"
        ctl screenshot "$DIMPREVIEW_STALE_PNG" >/dev/null || fail "ctl screenshot failed (dimpreview End aim frame, pose retry)"
        [ -s "$DIMPREVIEW_STALE_PNG" ] || fail "no dimpreview End aim screenshot was written to $DIMPREVIEW_STALE_PNG (pose retry)"
        echo "dimpreview End aim screenshot after pose retry $dimpreview_tries: $DIMPREVIEW_STALE_PNG ($(stat -c %s "$DIMPREVIEW_STALE_PNG") bytes)"
    done
    # Return trip: teleport BACK to the Nether preview stand -- still
    # NO click, NO clear -- assert the dimension, restore the proven
    # stand stone (removed after the preview control), and aim at NB
    # again. If the cross-dimension gate had dropped the session (not
    # merely gated its draw), this frame would carry no CYAN; the
    # pending preview must return because `draws_in` only filters
    # `submit_custom_geometry` (`src/lib.rs:281-283`).
    dimpreview_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_nether run tp @s -104.5 2 -100.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ]; then
            dimpreview_moved=true; break
        fi
    done
    [ "$dimpreview_moved" = true ] || fail "the player never returned to the Nether for the dimpreview leg (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimpreview dimension asserted after return to the Nether: $(ctl state | jq -r '.dimension // "?"')"
    ctl command "execute in minecraft:the_nether run setblock -105 1 -101 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_nether run tp @s -104.5 2 -100.5" >/dev/null
    ctl wait 2
    ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot aim the crosshair at NB (dimpreview return frame)"
    ctl wait 4
    dimpreview_json=$(ctl looking-at 2>/dev/null)
    dimpreview_pos=$(printf '%s\n' "$dimpreview_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    dimpreview_looking=$(printf '%s\n' "$dimpreview_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "dimpreview return frame camera looking at: $dimpreview_looking (pos $dimpreview_pos)"
    [ "$dimpreview_pos" = "[-105,3,-105]" ] \
        || fail "the dimpreview return frame's crosshair is on pos '$dimpreview_pos' ($dimpreview_looking), expected [-105,3,-105] (block NB)"
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not back in the Nether at the dimpreview return frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_return_bar=$(action_bar)
    echo "action bar after returning to the Nether and aiming at NB without clicking (dimpreview leg): $dimpreview_return_bar"
    # The 60-tick overlay from the NA click has normally expired by the
    # return (the hide slice's measured trap), so accept the still-only
    # Point A bar or empty -- but never a Distance (a click committed
    # something) or a fresh point (the session was restarted). The NB
    # click below is the exact continuity proof.
    [ "$dimpreview_return_bar" = "Point A: -100 1 -100" ] || [ -z "$dimpreview_return_bar" ] \
        || fail "the dimpreview return aim read '$dimpreview_return_bar', expected the still-only 'Point A: -100 1 -100' or empty (60-tick overlay expired) -- a Distance or fresh point would mean something committed in between"
    rm -f "$DIMPREVIEW_RETURN_PNG"
    ctl screenshot "$DIMPREVIEW_RETURN_PNG" >/dev/null || fail "ctl screenshot failed (dimpreview return frame)"
    [ -s "$DIMPREVIEW_RETURN_PNG" ] || fail "no dimpreview return screenshot was written to $DIMPREVIEW_RETURN_PNG"
    echo "dimpreview return screenshot: $DIMPREVIEW_RETURN_PNG ($(stat -c %s "$DIMPREVIEW_RETURN_PNG") bytes)"
    dimpreview_tries=0
    while [ "$dimpreview_tries" -lt 6 ]; do
        dimpreview_now=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_RETURN_PNG") || fail "the dimpreview return PNG could not be parsed (pose retry)"
        dimpreview_brown_now=$(field brown "$dimpreview_now")
        [ "$dimpreview_brown_now" -lt 40 ] && break
        dimpreview_tries=$((dimpreview_tries + 1))
        echo "dimpreview return frame pose retry $dimpreview_tries: brown=$dimpreview_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at NB (dimpreview return pose retry)"
        ctl wait 4
        rm -f "$DIMPREVIEW_RETURN_PNG"
        ctl screenshot "$DIMPREVIEW_RETURN_PNG" >/dev/null || fail "ctl screenshot failed (dimpreview return frame, pose retry)"
        [ -s "$DIMPREVIEW_RETURN_PNG" ] || fail "no dimpreview return screenshot was written to $DIMPREVIEW_RETURN_PNG (pose retry)"
        echo "dimpreview return screenshot after pose retry $dimpreview_tries: $DIMPREVIEW_RETURN_PNG ($(stat -c %s "$DIMPREVIEW_RETURN_PNG") bytes)"
    done
    ctl command "execute in minecraft:the_nether run setblock -105 1 -101 minecraft:air" >/dev/null
    ctl wait 2
    # NOW click NB in the Nether: `Distance: 7.3 ...` (not a fresh
    # Point A) is the exact proof the pending NA session survived the
    # whole End sojourn with no click or clear in between.
    ctl command "execute in minecraft:the_nether run tp @s -104.5 1 -103.5" >/dev/null
    ctl wait 2
    ctl interact -105 3 -105 south >/dev/null || fail "cannot click block NB (dimpreview leg, finish after return)"
    ctl wait 3
    dimpreview_end_bar=$(action_bar)
    echo "action bar after clicking NB in the Nether following the return (dimpreview leg): $dimpreview_end_bar"
    [ "$dimpreview_end_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the dimpreview NB click after the return read '$dimpreview_end_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' (a fresh 'Point A: -105 3 -105' would mean the session was lost on the round trip, not merely draw-gated)"
    # Previewtwin (this slice): start a fresh UNFINISHED measurement in
    # the Nether, click the End stone at NB's coords, then teleport
    # back and aim NB without clicking. Expected counts, stated before
    # playing: preview control cyan >= 40 (above); End aim cyan 0;
    # no-click returntrip return cyan >= 40 from this stand (1657-2038
    # in the returntrip slice); post-click twin return cyan exactly
    # 0 -- the intervening End click retagged/cleared both halves, so
    # the unfinished Nether preview (and the finished box recorded
    # beside it) has nothing left to return. A redraw here is a
    # defect (`PREVIEW REDREW AFTER THE INTERVENING CLICK` below).
    ctl command "execute in minecraft:the_nether run tp @s -99.5 1 -98.5" >/dev/null
    ctl wait 2
    echo "dimpreview dimension asserted before the fresh NA click (previewtwin): $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not in the Nether before the fresh NA click (previewtwin) (dimension $(ctl state | jq -r '.dimension // "?"'))"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot click block NA (previewtwin, fresh unfinished point in the Nether)"
    ctl wait 3
    dimpreview_twin_a_bar=$(action_bar)
    echo "action bar after clicking NA for a fresh unfinished measurement in the Nether (previewtwin): $dimpreview_twin_a_bar"
    [ "$dimpreview_twin_a_bar" = "Point A: -100 1 -100" ] \
        || fail "the previewtwin fresh NA click read '$dimpreview_twin_a_bar', expected 'Point A: -100 1 -100' (a new unfinished measurement must be pending before the End click)"
    # Teleport to the End (platform from the aim frame above is still
    # built), assert dimension + NB stone read-back, and click the End
    # stone at NB's coords from the proven 1.5-south NB click stand.
    dimpreview_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_end run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then
            dimpreview_moved=true; break
        fi
    done
    [ "$dimpreview_moved" = true ] || fail "the player never entered the End for the previewtwin click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimpreview dimension asserted after entry for the previewtwin click: $(ctl state | jq -r '.dimension // "?"')"
    ctl command "execute in minecraft:the_end run tp @s -104.5 1 -103.5" >/dev/null
    ctl wait 2
    echo "dimpreview End NB stone read-back before the previewtwin click: NB (-105,3,-105)=$(ctl block -105 3 -105 | jq -r '.block')"
    [ "$(ctl block -105 3 -105 | jq -r '.block')" = "minecraft:stone" ] \
        || fail "the End stone at NB's coords does not read back as stone before the previewtwin click (block=$(ctl block -105 3 -105 | jq -r '.block'))"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End before the previewtwin click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    ctl interact -105 3 -105 south >/dev/null || fail "cannot click the End stone at NB's coords (previewtwin intervening click)"
    ctl wait 3
    dimpreview_twin_click_bar=$(action_bar)
    echo "action bar after clicking the End stone at NB's coords (previewtwin intervening click): $dimpreview_twin_click_bar"
    [ "$dimpreview_twin_click_bar" = "Point A: -105 3 -105" ] \
        || fail "the previewtwin End click read '$dimpreview_twin_click_bar', expected a fresh 'Point A: -105 3 -105' in the End (the dimension-change reset retagging the unfinished Nether session)"
    # Teleport BACK to the identical Nether preview stand -- NO click
    # on the return aim -- assert dimension, aim at NB, and capture
    # the post-click twin frame.
    dimpreview_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_nether run tp @s -104.5 2 -100.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ]; then
            dimpreview_moved=true; break
        fi
    done
    [ "$dimpreview_moved" = true ] || fail "the player never returned to the Nether for the previewtwin frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimpreview dimension asserted after return for the previewtwin frame: $(ctl state | jq -r '.dimension // "?"')"
    ctl command "execute in minecraft:the_nether run setblock -105 1 -101 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_nether run tp @s -104.5 2 -100.5" >/dev/null
    ctl wait 2
    ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot aim the crosshair at NB (previewtwin post-click return frame)"
    ctl wait 4
    dimpreview_json=$(ctl looking-at 2>/dev/null)
    dimpreview_pos=$(printf '%s\n' "$dimpreview_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    dimpreview_looking=$(printf '%s\n' "$dimpreview_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "dimpreview twin frame camera looking at: $dimpreview_looking (pos $dimpreview_pos)"
    [ "$dimpreview_pos" = "[-105,3,-105]" ] \
        || fail "the previewtwin frame's crosshair is on pos '$dimpreview_pos' ($dimpreview_looking), expected [-105,3,-105] (block NB)"
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not back in the Nether at the previewtwin frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_twin_bar=$(action_bar)
    echo "action bar after the post-click return to the Nether and aiming at NB without clicking (previewtwin): $dimpreview_twin_bar"
    [ "$dimpreview_twin_bar" = "Point A: -105 3 -105" ] || [ -z "$dimpreview_twin_bar" ] \
        || fail "the previewtwin return aim read '$dimpreview_twin_bar', expected the End 'Point A: -105 3 -105' or empty (60-tick overlay expired) -- never a Distance (something committed on the return aim)"
    rm -f "$DIMPREVIEW_TWIN_PNG"
    ctl screenshot "$DIMPREVIEW_TWIN_PNG" >/dev/null || fail "ctl screenshot failed (previewtwin post-click return frame)"
    [ -s "$DIMPREVIEW_TWIN_PNG" ] || fail "no previewtwin screenshot was written to $DIMPREVIEW_TWIN_PNG"
    echo "dimpreview twin screenshot: $DIMPREVIEW_TWIN_PNG ($(stat -c %s "$DIMPREVIEW_TWIN_PNG") bytes)"
    dimpreview_tries=0
    while [ "$dimpreview_tries" -lt 6 ]; do
        dimpreview_now=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_TWIN_PNG") || fail "the previewtwin PNG could not be parsed (pose retry)"
        dimpreview_brown_now=$(field brown "$dimpreview_now")
        [ "$dimpreview_brown_now" -lt 40 ] && break
        dimpreview_tries=$((dimpreview_tries + 1))
        echo "dimpreview twin frame pose retry $dimpreview_tries: brown=$dimpreview_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at NB (previewtwin pose retry)"
        ctl wait 4
        rm -f "$DIMPREVIEW_TWIN_PNG"
        ctl screenshot "$DIMPREVIEW_TWIN_PNG" >/dev/null || fail "ctl screenshot failed (previewtwin frame, pose retry)"
        [ -s "$DIMPREVIEW_TWIN_PNG" ] || fail "no previewtwin screenshot was written to $DIMPREVIEW_TWIN_PNG (pose retry)"
        echo "dimpreview twin screenshot after pose retry $dimpreview_tries: $DIMPREVIEW_TWIN_PNG ($(stat -c %s "$DIMPREVIEW_TWIN_PNG") bytes)"
    done
    ctl command "execute in minecraft:the_nether run setblock -105 1 -101 minecraft:air" >/dev/null
    ctl wait 2
    # Distincttwin (this slice): a third unfinished cycle with distinct
    # coordinates. Expected counts, stated before playing: in-End preview
    # control (fresh End A at NA's coords -100,1,-100, aim End NB
    # -105,3,-105, no click) CYAN >= 40 -- the identical CYAN [6,3,6] box
    # (centre [-102.0,2.5,-102.0]) now legitimately drawn in the End;
    # post-click return to the Nether stand (dimension asserted, aim NB,
    # no click) CYAN exactly 0, every other saturated family 0 (brown < 40
    # pose threshold), with A (-100,1,-100) != NB (-105,3,-105) (deltas
    # 5,2,5) so zero-length cannot explain it -- contrast the same-run
    # preview control >= 40 and the 1645 no-click returntrip return from
    # the identical stand. A redraw here is a defect, asserted by name.
    ctl command "execute in minecraft:the_nether run tp @s -99.5 1 -98.5" >/dev/null
    ctl wait 2
    echo "dimpreview dimension asserted before the distinct fresh NA click: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not in the Nether before the distinct fresh NA click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot click block NA (distincttwin, fresh unfinished point in the Nether)"
    ctl wait 3
    dimpreview_distinct_a_bar=$(action_bar)
    echo "action bar after clicking NA for a fresh unfinished measurement in the Nether (distincttwin): $dimpreview_distinct_a_bar"
    [ "$dimpreview_distinct_a_bar" = "Point A: -100 1 -100" ] \
        || fail "the distincttwin fresh NA click read '$dimpreview_distinct_a_bar', expected 'Point A: -100 1 -100' (a new unfinished measurement must be pending before the End click)"
    # Teleport to the End (platform from the aim frame above is still
    # built), place and read back an End stone at NA's coords, and click
    # it from the proven 1.5-south NA click stand.
    dimpreview_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_end run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then
            dimpreview_moved=true; break
        fi
    done
    [ "$dimpreview_moved" = true ] || fail "the player never entered the End for the distincttwin click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimpreview dimension asserted after entry for the distincttwin click: $(ctl state | jq -r '.dimension // "?"')"
    ctl command "execute in minecraft:the_end run setblock -100 1 -100 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_end run tp @s -104.5 1 -100.5" >/dev/null
    ctl wait 4
    echo "dimpreview dimension asserted at distinct End read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the distincttwin read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 3 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 0 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            dimpreview_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$dimpreview_ok" = true ] || fail "the distincttwin End blocks never read back as stone (NA=$(ctl block -100 1 -100 | jq -r '.block'), NB=$(ctl block -105 3 -105 | jq -r '.block'), floor=$(ctl block -102 0 -102 | jq -r '.block'))"
    echo "dimpreview distinct End read-backs: NA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block'), NB (-105,3,-105)=$(ctl block -105 3 -105 | jq -r '.block'), floor (-102,0,-102)=$(ctl block -102 0 -102 | jq -r '.block')"
    ctl command "execute in minecraft:the_end run tp @s -99.5 1 -98.5" >/dev/null
    ctl wait 2
    echo "dimpreview End NA stone read-back before the distincttwin click: NA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block')"
    [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ] \
        || fail "the End stone at NA's coords does not read back as stone before the distincttwin click (block=$(ctl block -100 1 -100 | jq -r '.block'))"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End before the distincttwin click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot click the End stone at NA's coords (distincttwin intervening click)"
    ctl wait 3
    dimpreview_distinct_click_bar=$(action_bar)
    echo "action bar after clicking the End stone at NA's coords (distincttwin intervening click): $dimpreview_distinct_click_bar"
    [ "$dimpreview_distinct_click_bar" = "Point A: -100 1 -100" ] \
        || fail "the distincttwin End click read '$dimpreview_distinct_click_bar', expected a fresh 'Point A: -100 1 -100' in the End (a stale same-coords session would read 'Distance: 0.0 blocks (X: 0, Y: 0, Z: 0)') -- the dimension-change reset retagging the unfinished Nether session"
    # In-End preview control: aim the End NB stone WITHOUT clicking, from
    # the proven stand stone. The mirror is now tagged to the End with A
    # at NA's coords, so the identical CYAN NA->NB preview must draw here.
    ctl command "execute in minecraft:the_end run tp @s -104.5 2 -100.5" >/dev/null
    ctl wait 2
    ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot aim the crosshair at the End NB stone (distincttwin in-End preview control frame)"
    ctl wait 4
    dimpreview_json=$(ctl looking-at 2>/dev/null)
    dimpreview_pos=$(printf '%s\n' "$dimpreview_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    dimpreview_looking=$(printf '%s\n' "$dimpreview_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "dimpreview distinct End control frame camera looking at: $dimpreview_looking (pos $dimpreview_pos)"
    [ "$dimpreview_pos" = "[-105,3,-105]" ] \
        || fail "the distincttwin in-End control frame's crosshair is on pos '$dimpreview_pos' ($dimpreview_looking), expected [-105,3,-105] (the End NB stone)"
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the distincttwin in-End control frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_distinct_end_bar=$(action_bar)
    echo "action bar after aiming at the End NB stone without clicking (distincttwin in-End control): $dimpreview_distinct_end_bar"
    [ "$dimpreview_distinct_end_bar" = "Point A: -100 1 -100" ] || [ -z "$dimpreview_distinct_end_bar" ] \
        || fail "the distincttwin in-End control aim read '$dimpreview_distinct_end_bar', expected the in-End 'Point A: -100 1 -100' or empty (60-tick overlay expired) -- never a Distance (a click committed something)"
    rm -f "$DIMPREVIEW_DISTINCT_END_PNG"
    ctl screenshot "$DIMPREVIEW_DISTINCT_END_PNG" >/dev/null || fail "ctl screenshot failed (distincttwin in-End control frame)"
    [ -s "$DIMPREVIEW_DISTINCT_END_PNG" ] || fail "no distincttwin in-End control screenshot was written to $DIMPREVIEW_DISTINCT_END_PNG"
    echo "dimpreview distinct End control screenshot: $DIMPREVIEW_DISTINCT_END_PNG ($(stat -c %s "$DIMPREVIEW_DISTINCT_END_PNG") bytes)"
    dimpreview_tries=0
    while [ "$dimpreview_tries" -lt 6 ]; do
        dimpreview_now=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_DISTINCT_END_PNG") || fail "the distincttwin in-End control PNG could not be parsed (pose retry)"
        dimpreview_brown_now=$(field brown "$dimpreview_now")
        [ "$dimpreview_brown_now" -lt 40 ] && break
        dimpreview_tries=$((dimpreview_tries + 1))
        echo "dimpreview distinct End control frame pose retry $dimpreview_tries: brown=$dimpreview_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at the End NB stone (distincttwin in-End control pose retry)"
        ctl wait 4
        rm -f "$DIMPREVIEW_DISTINCT_END_PNG"
        ctl screenshot "$DIMPREVIEW_DISTINCT_END_PNG" >/dev/null || fail "ctl screenshot failed (distincttwin in-End control frame, pose retry)"
        [ -s "$DIMPREVIEW_DISTINCT_END_PNG" ] || fail "no distincttwin in-End control screenshot was written to $DIMPREVIEW_DISTINCT_END_PNG (pose retry)"
        echo "dimpreview distinct End control screenshot after pose retry $dimpreview_tries: $DIMPREVIEW_DISTINCT_END_PNG ($(stat -c %s "$DIMPREVIEW_DISTINCT_END_PNG") bytes)"
    done
    # Teleport BACK to the identical Nether preview stand -- NO click on
    # the return aim -- assert dimension, aim at NB, and capture the
    # post-click distinct frame. A (-100,1,-100) != NB (-105,3,-105), so
    # a zero-length prospective box cannot explain a 0 here.
    dimpreview_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_nether run tp @s -104.5 2 -100.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ]; then
            dimpreview_moved=true; break
        fi
    done
    [ "$dimpreview_moved" = true ] || fail "the player never returned to the Nether for the distincttwin frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimpreview dimension asserted after return for the distincttwin frame: $(ctl state | jq -r '.dimension // "?"')"
    ctl command "execute in minecraft:the_nether run setblock -105 1 -101 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_nether run tp @s -104.5 2 -100.5" >/dev/null
    ctl wait 2
    ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot aim the crosshair at NB (distincttwin post-click return frame)"
    ctl wait 4
    dimpreview_json=$(ctl looking-at 2>/dev/null)
    dimpreview_pos=$(printf '%s\n' "$dimpreview_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    dimpreview_looking=$(printf '%s\n' "$dimpreview_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "dimpreview distinct frame camera looking at: $dimpreview_looking (pos $dimpreview_pos)"
    [ "$dimpreview_pos" = "[-105,3,-105]" ] \
        || fail "the distincttwin frame's crosshair is on pos '$dimpreview_pos' ($dimpreview_looking), expected [-105,3,-105] (block NB)"
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not back in the Nether at the distincttwin frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_distinct_bar=$(action_bar)
    echo "action bar after the post-click return to the Nether and aiming at NB without clicking (distincttwin): $dimpreview_distinct_bar"
    [ "$dimpreview_distinct_bar" = "Point A: -100 1 -100" ] || [ -z "$dimpreview_distinct_bar" ] \
        || fail "the distincttwin return aim read '$dimpreview_distinct_bar', expected the End 'Point A: -100 1 -100' or empty (60-tick overlay expired) -- never a Distance (something committed on the return aim)"
    rm -f "$DIMPREVIEW_DISTINCT_PNG"
    ctl screenshot "$DIMPREVIEW_DISTINCT_PNG" >/dev/null || fail "ctl screenshot failed (distincttwin post-click return frame)"
    [ -s "$DIMPREVIEW_DISTINCT_PNG" ] || fail "no distincttwin screenshot was written to $DIMPREVIEW_DISTINCT_PNG"
    echo "dimpreview distinct screenshot: $DIMPREVIEW_DISTINCT_PNG ($(stat -c %s "$DIMPREVIEW_DISTINCT_PNG") bytes)"
    dimpreview_tries=0
    while [ "$dimpreview_tries" -lt 6 ]; do
        dimpreview_now=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_DISTINCT_PNG") || fail "the distincttwin PNG could not be parsed (pose retry)"
        dimpreview_brown_now=$(field brown "$dimpreview_now")
        [ "$dimpreview_brown_now" -lt 40 ] && break
        dimpreview_tries=$((dimpreview_tries + 1))
        echo "dimpreview distinct frame pose retry $dimpreview_tries: brown=$dimpreview_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at NB (distincttwin pose retry)"
        ctl wait 4
        rm -f "$DIMPREVIEW_DISTINCT_PNG"
        ctl screenshot "$DIMPREVIEW_DISTINCT_PNG" >/dev/null || fail "ctl screenshot failed (distincttwin frame, pose retry)"
        [ -s "$DIMPREVIEW_DISTINCT_PNG" ] || fail "no distincttwin screenshot was written to $DIMPREVIEW_DISTINCT_PNG (pose retry)"
        echo "dimpreview distinct screenshot after pose retry $dimpreview_tries: $DIMPREVIEW_DISTINCT_PNG ($(stat -c %s "$DIMPREVIEW_DISTINCT_PNG") bytes)"
    done
    ctl command "execute in minecraft:the_nether run setblock -105 1 -101 minecraft:air" >/dev/null
    ctl wait 2
    # Endreentry (this slice): teleport BACK to the End preview stand
    # -- NO click on the re-entry aim -- assert the dimension, read
    # the End NA/NB stones back as stone BEFORE aiming, and capture
    # the re-entry frame. Sequencing: this leg runs BEFORE the
    # restore below removes the End platform, so NA (-100,1,-100) and
    # NB (-105,3,-105) are still present exactly as built for the
    # distinct cycle (the restore sneak-clears the fresh End A where
    # the NA stone still stands). Sharp edge: re-entry staying 0 is
    # a defect (the End-tagged session was dropped, not merely
    # draw-gated, in the Nether), asserted by name below
    # (`END-REENTRY PREVIEW DID NOT RETURN`): TDD fix + bump.
    dimpreview_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_end run tp @s -104.5 2 -100.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then
            dimpreview_moved=true; break
        fi
    done
    [ "$dimpreview_moved" = true ] || fail "the player never re-entered the End for the endreentry frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimpreview dimension asserted after End re-entry: $(ctl state | jq -r '.dimension // "?"')"
    ctl command "execute in minecraft:the_end run setblock -105 1 -101 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_end run tp @s -104.5 2 -100.5" >/dev/null
    ctl wait 4
    echo "dimpreview dimension asserted at endreentry End read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the endreentry read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 3 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 1 -101 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 0 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            dimpreview_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$dimpreview_ok" = true ] || fail "the endreentry End blocks never read back as stone (NA=$(ctl block -100 1 -100 | jq -r '.block'), NB=$(ctl block -105 3 -105 | jq -r '.block'), stand=$(ctl block -105 1 -101 | jq -r '.block'), floor=$(ctl block -102 0 -102 | jq -r '.block')) -- stones must be read back in the End before the re-entry aim"
    echo "dimpreview endreentry End read-backs (before aim): NA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block'), NB (-105,3,-105)=$(ctl block -105 3 -105 | jq -r '.block'), stand (-105,1,-101)=$(ctl block -105 1 -101 | jq -r '.block'), floor (-102,0,-102)=$(ctl block -102 0 -102 | jq -r '.block')"
    ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot aim the crosshair at the End NB stone (endreentry re-entry frame)"
    ctl wait 4
    dimpreview_json=$(ctl looking-at 2>/dev/null)
    dimpreview_pos=$(printf '%s\n' "$dimpreview_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    dimpreview_looking=$(printf '%s\n' "$dimpreview_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "dimpreview endreentry frame camera looking at: $dimpreview_looking (pos $dimpreview_pos)"
    [ "$dimpreview_pos" = "[-105,3,-105]" ] \
        || fail "the endreentry frame's crosshair is on pos '$dimpreview_pos' ($dimpreview_looking), expected [-105,3,-105] (the End NB stone)"
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the endreentry frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_endreentry_bar=$(action_bar)
    echo "action bar after End re-entry and aiming at NB without clicking (endreentry): $dimpreview_endreentry_bar"
    [ "$dimpreview_endreentry_bar" = "Point A: -100 1 -100" ] || [ -z "$dimpreview_endreentry_bar" ] \
        || fail "the endreentry aim read '$dimpreview_endreentry_bar', expected the End 'Point A: -100 1 -100' or empty (60-tick overlay expired) -- never a Distance (a click committed something on the re-entry aim)"
    rm -f "$DIMPREVIEW_ENDREENTRY_PNG"
    ctl screenshot "$DIMPREVIEW_ENDREENTRY_PNG" >/dev/null || fail "ctl screenshot failed (endreentry re-entry frame)"
    [ -s "$DIMPREVIEW_ENDREENTRY_PNG" ] || fail "no endreentry screenshot was written to $DIMPREVIEW_ENDREENTRY_PNG"
    echo "dimpreview endreentry screenshot: $DIMPREVIEW_ENDREENTRY_PNG ($(stat -c %s "$DIMPREVIEW_ENDREENTRY_PNG") bytes)"
    dimpreview_tries=0
    while [ "$dimpreview_tries" -lt 6 ]; do
        dimpreview_now=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_ENDREENTRY_PNG") || fail "the endreentry PNG could not be parsed (pose retry)"
        dimpreview_brown_now=$(field brown "$dimpreview_now")
        [ "$dimpreview_brown_now" -lt 40 ] && break
        dimpreview_tries=$((dimpreview_tries + 1))
        echo "dimpreview endreentry frame pose retry $dimpreview_tries: brown=$dimpreview_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at the End NB stone (endreentry pose retry)"
        ctl wait 4
        rm -f "$DIMPREVIEW_ENDREENTRY_PNG"
        ctl screenshot "$DIMPREVIEW_ENDREENTRY_PNG" >/dev/null || fail "ctl screenshot failed (endreentry re-entry frame, pose retry)"
        [ -s "$DIMPREVIEW_ENDREENTRY_PNG" ] || fail "no endreentry screenshot was written to $DIMPREVIEW_ENDREENTRY_PNG (pose retry)"
        echo "dimpreview endreentry screenshot after pose retry $dimpreview_tries: $DIMPREVIEW_ENDREENTRY_PNG ($(stat -c %s "$DIMPREVIEW_ENDREENTRY_PNG") bytes)"
    done
    # Endpreviewtwin (this slice): the counterfactual twin of the
    # no-click End re-entry just captured. Teleport to the Nether,
    # click NA at distinct coords for a fresh Point A (the
    # dimension-change reset retagging/clearing the End-tagged
    # unfinished session), teleport back to the identical End preview
    # stand, read End NA/NB back, and aim NB WITHOUT clicking: CYAN
    # exactly 0 is asserted below (expected counts stated in the
    # echo/comment above before playing). Sequencing: AFTER the
    # endreentry no-click re-entry frame above (its >= 40 contrast in
    # the same run) and BEFORE the endfinishedreturn cycle below; the
    # adapted restore for that cycle is its pre-clear sneak-click,
    # whose click-time dimension change clears this twin's
    # Nether-tagged fresh A before the pop (`No measurement to
    # clear`, stated in the harness where it is asserted).
    ctl command "execute in minecraft:the_nether run tp @s -99.5 1 -98.5" >/dev/null
    ctl wait 2
    echo "dimpreview dimension asserted before the endpreviewtwin Nether NA click: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not in the Nether before the endpreviewtwin NA click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ]; then
            dimpreview_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$dimpreview_ok" = true ] || fail "the Nether NA stone never read back as stone before the endpreviewtwin click (NA=$(ctl block -100 1 -100 | jq -r '.block')) -- the twin click must land on the Nether stone at distinct coords (-100,1,-100)"
    echo "dimpreview Nether NA stone read-back before the endpreviewtwin click: NA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block')"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot click block NA in the Nether (endpreviewtwin leg, intervening click)"
    ctl wait 3
    dimpreview_endpreviewtwin_click_bar=$(action_bar)
    echo "action bar after clicking NA in the Nether (endpreviewtwin intervening click): $dimpreview_endpreviewtwin_click_bar"
    [ "$dimpreview_endpreviewtwin_click_bar" = "Point A: -100 1 -100" ] \
        || fail "the endpreviewtwin Nether click read '$dimpreview_endpreviewtwin_click_bar', expected a fresh 'Point A: -100 1 -100' in the Nether (the click-time dimension reset retagging the End-tagged unfinished session; no fresh point means the intervening click did not retag)"
    # Teleport BACK to the identical End preview stand -- NO click
    # on the re-entry aim -- dimension asserted, End stones read
    # back as stone BEFORE the aim, then aim NB.
    dimpreview_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_end run tp @s -104.5 2 -100.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then
            dimpreview_moved=true; break
        fi
    done
    [ "$dimpreview_moved" = true ] || fail "the player never re-entered the End for the endpreviewtwin frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimpreview dimension asserted after End re-entry for the endpreviewtwin frame: $(ctl state | jq -r '.dimension // "?"')"
    ctl command "execute in minecraft:the_end run setblock -105 1 -101 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_end run tp @s -104.5 2 -100.5" >/dev/null
    ctl wait 4
    echo "dimpreview dimension asserted at endpreviewtwin End read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the endpreviewtwin read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 3 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 1 -101 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 0 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            dimpreview_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$dimpreview_ok" = true ] || fail "the endpreviewtwin End blocks never read back as stone (NA=$(ctl block -100 1 -100 | jq -r '.block'), NB=$(ctl block -105 3 -105 | jq -r '.block'), stand=$(ctl block -105 1 -101 | jq -r '.block'), floor=$(ctl block -102 0 -102 | jq -r '.block')) -- stones must be read back in the End before the twin aim"
    echo "dimpreview endpreviewtwin End read-backs (before aim): NA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block'), NB (-105,3,-105)=$(ctl block -105 3 -105 | jq -r '.block'), stand (-105,1,-101)=$(ctl block -105 1 -101 | jq -r '.block'), floor (-102,0,-102)=$(ctl block -102 0 -102 | jq -r '.block')"
    ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot aim the crosshair at the End NB stone (endpreviewtwin frame)"
    ctl wait 4
    dimpreview_json=$(ctl looking-at 2>/dev/null)
    dimpreview_pos=$(printf '%s\n' "$dimpreview_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    dimpreview_looking=$(printf '%s\n' "$dimpreview_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "dimpreview endpreviewtwin frame camera looking at: $dimpreview_looking (pos $dimpreview_pos)"
    [ "$dimpreview_pos" = "[-105,3,-105]" ] \
        || fail "the endpreviewtwin frame's crosshair is on pos '$dimpreview_pos' ($dimpreview_looking), expected [-105,3,-105] (the End NB stone)"
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the endpreviewtwin frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_endpreviewtwin_bar=$(action_bar)
    echo "action bar after End re-entry and aiming at NB without clicking (endpreviewtwin): $dimpreview_endpreviewtwin_bar"
    [ "$dimpreview_endpreviewtwin_bar" = "Point A: -100 1 -100" ] || [ -z "$dimpreview_endpreviewtwin_bar" ] \
        || fail "the endpreviewtwin aim read '$dimpreview_endpreviewtwin_bar', expected the Nether 'Point A: -100 1 -100' or empty (60-tick overlay expired) -- never a Distance (a click committed something on the twin aim)"
    rm -f "$DIMPREVIEW_ENDPREVIEWTWIN_PNG"
    ctl screenshot "$DIMPREVIEW_ENDPREVIEWTWIN_PNG" >/dev/null || fail "ctl screenshot failed (endpreviewtwin frame)"
    [ -s "$DIMPREVIEW_ENDPREVIEWTWIN_PNG" ] || fail "no endpreviewtwin screenshot was written to $DIMPREVIEW_ENDPREVIEWTWIN_PNG"
    echo "dimpreview endpreviewtwin screenshot: $DIMPREVIEW_ENDPREVIEWTWIN_PNG ($(stat -c %s "$DIMPREVIEW_ENDPREVIEWTWIN_PNG") bytes)"
    dimpreview_tries=0
    while [ "$dimpreview_tries" -lt 6 ]; do
        dimpreview_now=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_ENDPREVIEWTWIN_PNG") || fail "the endpreviewtwin PNG could not be parsed (pose retry)"
        dimpreview_brown_now=$(field brown "$dimpreview_now")
        [ "$dimpreview_brown_now" -lt 40 ] && break
        dimpreview_tries=$((dimpreview_tries + 1))
        echo "dimpreview endpreviewtwin frame pose retry $dimpreview_tries: brown=$dimpreview_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at the End NB stone (endpreviewtwin pose retry)"
        ctl wait 4
        rm -f "$DIMPREVIEW_ENDPREVIEWTWIN_PNG"
        ctl screenshot "$DIMPREVIEW_ENDPREVIEWTWIN_PNG" >/dev/null || fail "ctl screenshot failed (endpreviewtwin frame, pose retry)"
        [ -s "$DIMPREVIEW_ENDPREVIEWTWIN_PNG" ] || fail "no endpreviewtwin screenshot was written to $DIMPREVIEW_ENDPREVIEWTWIN_PNG (pose retry)"
        echo "dimpreview endpreviewtwin screenshot after pose retry $dimpreview_tries: $DIMPREVIEW_ENDPREVIEWTWIN_PNG ($(stat -c %s "$DIMPREVIEW_ENDPREVIEWTWIN_PNG") bytes)"
    done
    # Endfinishedreturn (this slice): finish a box IN THE END on the
    # existing platform, sojourn in the Nether aiming the centre
    # without clicking (CYAN exactly 0), then re-enter the End aiming
    # the centre without clicking (CYAN >= 40 again). Expected counts
    # stated above before playing. Sequencing: this leg runs BEFORE
    # the restore below removes the End platform, so NA/NB still stand
    # exactly as built by the distinct cycle and are read back in the
    # End before the aims. First sneak-click the End NA stone (the
    # restore's proven shape), adapted to the post-twin state: the
    # endpreviewtwin Nether click left a fresh unfinished Nether A
    # pending, and this sneak-click's click-time dimension change
    # clears that Nether-tagged session before the pop, so the clear
    # reads `No measurement to clear` (asserted below) -- the
    # explicit restore for the twin, stated here. The NA click below
    # is then an explicit fresh point on an empty session.
    ctl command "execute in minecraft:the_end run tp @s -99.5 1 -98.5" >/dev/null
    ctl wait 2
    echo "dimpreview dimension asserted before the endfin pre-clear: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End before the endfin pre-clear (dimension $(ctl state | jq -r '.dimension // "?"'))"
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (endfin pre-clear)"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot sneak-click the End NA stone (endfin pre-clear)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    dimpreview_endfin_preclear_bar=$(action_bar)
    echo "action bar after sneak-clicking the End NA stone in the End (endfin pre-clear, adapted to the post-twin state: the endpreviewtwin Nether click left a fresh unfinished Nether A, and this click-time dimension change clears it before the pop): $dimpreview_endfin_preclear_bar"
    [ "$dimpreview_endfin_preclear_bar" = "No measurement to clear" ] || fail "the endfin pre-clear read '$dimpreview_endfin_preclear_bar', expected 'No measurement to clear' (the endpreviewtwin Nether click already retagged the session to an unfinished Nether A, and this End sneak-click's dimension change clears it before the pop finds nothing -- the adapted restore clear for the twin)"
    echo "dimpreview dimension asserted before the endfin NA click: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End before the endfin NA click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot click block NA (endfin leg, fresh point in the End)"
    ctl wait 3
    dimpreview_endfin_a_bar=$(action_bar)
    echo "action bar after clicking NA for a fresh point in the End (endfin): $dimpreview_endfin_a_bar"
    [ "$dimpreview_endfin_a_bar" = "Point A: -100 1 -100" ] \
        || fail "the endfin NA click read '$dimpreview_endfin_a_bar', expected 'Point A: -100 1 -100' (a fresh unfinished measurement must be pending before the NB click)"
    ctl command "execute in minecraft:the_end run tp @s -104.5 1 -103.5" >/dev/null
    ctl wait 2
    echo "dimpreview End NB stone read-back before the endfin finish click: NB (-105,3,-105)=$(ctl block -105 3 -105 | jq -r '.block')"
    [ "$(ctl block -105 3 -105 | jq -r '.block')" = "minecraft:stone" ] \
        || fail "the End NB stone does not read back as stone before the endfin finish click (block=$(ctl block -105 3 -105 | jq -r '.block'))"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End before the endfin finish click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    ctl interact -105 3 -105 south >/dev/null || fail "cannot click block NB (endfin leg, finish in the End)"
    ctl wait 3
    dimpreview_endfin_finish_bar=$(action_bar)
    echo "action bar after clicking NB to finish in the End (endfin): $dimpreview_endfin_finish_bar"
    [ "$dimpreview_endfin_finish_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the endfin NB click read '$dimpreview_endfin_finish_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' (the finished End NA->NB box)"
    # Support stone under the dimbox finished stand (-102.5,3,-94.5 is
    # over the void south of the End platform), then the End finished
    # control frame: same stand/centre aim as the dimreset finished
    # frame, in the End where the box was just finished.
    ctl command "execute in minecraft:the_end run setblock -103 2 -95 minecraft:stone" >/dev/null
    ctl wait 2
    echo "dimpreview dimension asserted at endfin End read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the endfin read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 3 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -103 2 -95 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 0 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            dimpreview_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$dimpreview_ok" = true ] || fail "the endfin End blocks never read back as stone (NA=$(ctl block -100 1 -100 | jq -r '.block'), NB=$(ctl block -105 3 -105 | jq -r '.block'), stand=$(ctl block -103 2 -95 | jq -r '.block'), floor=$(ctl block -102 0 -102 | jq -r '.block')) -- stones must be read back in the End before the finished-control aim"
    echo "dimpreview endfin End read-backs (before finished-control aim): NA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block'), NB (-105,3,-105)=$(ctl block -105 3 -105 | jq -r '.block'), stand (-103,2,-95)=$(ctl block -103 2 -95 | jq -r '.block'), floor (-102,0,-102)=$(ctl block -102 0 -102 | jq -r '.block')"
    ctl command "execute in minecraft:the_end run tp @s -102.5 3 -94.5" >/dev/null
    ctl wait 6
    ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot aim the camera at the box centre (endfin finished-control frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the endfin finished-control frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_endfin_control_bar=$(action_bar)
    echo "action bar after aiming at the centre in the End finished control without clicking (endfin): $dimpreview_endfin_control_bar"
    [ "$dimpreview_endfin_control_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] || [ -z "$dimpreview_endfin_control_bar" ] \
        || fail "the endfin finished-control aim read '$dimpreview_endfin_control_bar', expected the finish 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' or empty (60-tick overlay expired) -- never a fresh point (a click committed something)"
    rm -f "$DIMPREVIEW_ENDFIN_PNG"
    ctl screenshot "$DIMPREVIEW_ENDFIN_PNG" >/dev/null || fail "ctl screenshot failed (endfin finished-control frame)"
    [ -s "$DIMPREVIEW_ENDFIN_PNG" ] || fail "no endfin finished-control screenshot was written to $DIMPREVIEW_ENDFIN_PNG"
    echo "dimpreview endfin finished-control screenshot: $DIMPREVIEW_ENDFIN_PNG ($(stat -c %s "$DIMPREVIEW_ENDFIN_PNG") bytes)"
    dimpreview_tries=0
    while [ "$dimpreview_tries" -lt 6 ]; do
        dimpreview_now=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_ENDFIN_PNG") || fail "the endfin finished-control PNG could not be parsed (pose retry)"
        dimpreview_brown_now=$(field brown "$dimpreview_now")
        [ "$dimpreview_brown_now" -lt 40 ] && break
        dimpreview_tries=$((dimpreview_tries + 1))
        echo "dimpreview endfin finished-control frame pose retry $dimpreview_tries: brown=$dimpreview_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the box centre (endfin finished-control pose retry)"
        ctl wait 4
        rm -f "$DIMPREVIEW_ENDFIN_PNG"
        ctl screenshot "$DIMPREVIEW_ENDFIN_PNG" >/dev/null || fail "ctl screenshot failed (endfin finished-control frame, pose retry)"
        [ -s "$DIMPREVIEW_ENDFIN_PNG" ] || fail "no endfin finished-control screenshot was written to $DIMPREVIEW_ENDFIN_PNG (pose retry)"
        echo "dimpreview endfin finished-control screenshot after pose retry $dimpreview_tries: $DIMPREVIEW_ENDFIN_PNG ($(stat -c %s "$DIMPREVIEW_ENDFIN_PNG") bytes)"
    done
    # Nether centre aim: teleport to the Nether at the SAME coords --
    # NO click on the aim -- dimension asserted, sealed arena standing.
    dimpreview_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_nether run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ]; then
            dimpreview_moved=true; break
        fi
    done
    [ "$dimpreview_moved" = true ] || fail "the player never entered the Nether for the endfin centre aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimpreview dimension asserted after entry for the endfin centre aim: $(ctl state | jq -r '.dimension // "?"')"
    ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot aim the camera at the centre in the Nether (endfin centre aim)"
    ctl wait 4
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not in the Nether at the endfin centre aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_endfin_nether_bar=$(action_bar)
    echo "action bar after aiming at the centre in the Nether without clicking (endfin): $dimpreview_endfin_nether_bar"
    [ "$dimpreview_endfin_nether_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] || [ -z "$dimpreview_endfin_nether_bar" ] \
        || fail "the endfin Nether centre aim read '$dimpreview_endfin_nether_bar', expected the finish 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' or empty (60-tick overlay expired) -- never a fresh point (a click committed something)"
    rm -f "$DIMPREVIEW_ENDFIN_NETHER_PNG"
    ctl screenshot "$DIMPREVIEW_ENDFIN_NETHER_PNG" >/dev/null || fail "ctl screenshot failed (endfin Nether centre-aim frame)"
    [ -s "$DIMPREVIEW_ENDFIN_NETHER_PNG" ] || fail "no endfin Nether centre-aim screenshot was written to $DIMPREVIEW_ENDFIN_NETHER_PNG"
    echo "dimpreview endfin Nether centre-aim screenshot: $DIMPREVIEW_ENDFIN_NETHER_PNG ($(stat -c %s "$DIMPREVIEW_ENDFIN_NETHER_PNG") bytes)"
    dimpreview_tries=0
    while [ "$dimpreview_tries" -lt 6 ]; do
        dimpreview_now=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_ENDFIN_NETHER_PNG") || fail "the endfin Nether centre-aim PNG could not be parsed (pose retry)"
        dimpreview_brown_now=$(field brown "$dimpreview_now")
        [ "$dimpreview_brown_now" -lt 40 ] && break
        dimpreview_tries=$((dimpreview_tries + 1))
        echo "dimpreview endfin Nether centre-aim frame pose retry $dimpreview_tries: brown=$dimpreview_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the centre in the Nether (endfin centre-aim pose retry)"
        ctl wait 4
        rm -f "$DIMPREVIEW_ENDFIN_NETHER_PNG"
        ctl screenshot "$DIMPREVIEW_ENDFIN_NETHER_PNG" >/dev/null || fail "ctl screenshot failed (endfin Nether centre-aim frame, pose retry)"
        [ -s "$DIMPREVIEW_ENDFIN_NETHER_PNG" ] || fail "no endfin Nether centre-aim screenshot was written to $DIMPREVIEW_ENDFIN_NETHER_PNG (pose retry)"
        echo "dimpreview endfin Nether centre-aim screenshot after pose retry $dimpreview_tries: $DIMPREVIEW_ENDFIN_NETHER_PNG ($(stat -c %s "$DIMPREVIEW_ENDFIN_NETHER_PNG") bytes)"
    done
    # End re-entry: teleport BACK to the End finished stand -- NO click
    # on the re-entry aim -- dimension asserted, End NA/NB stones read
    # back as stone BEFORE the aim, then aim the centre.
    dimpreview_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_end run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then
            dimpreview_moved=true; break
        fi
    done
    [ "$dimpreview_moved" = true ] || fail "the player never re-entered the End for the endfin re-entry aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimpreview dimension asserted after End re-entry for the endfin aim: $(ctl state | jq -r '.dimension // "?"')"
    ctl wait 4
    echo "dimpreview dimension asserted at endfin re-entry End read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the endfin re-entry read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 3 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -103 2 -95 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 0 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            dimpreview_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$dimpreview_ok" = true ] || fail "the endfin re-entry End blocks never read back as stone (NA=$(ctl block -100 1 -100 | jq -r '.block'), NB=$(ctl block -105 3 -105 | jq -r '.block'), stand=$(ctl block -103 2 -95 | jq -r '.block'), floor=$(ctl block -102 0 -102 | jq -r '.block')) -- stones must be read back in the End before the re-entry aim"
    echo "dimpreview endfin re-entry End read-backs (before aim): NA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block'), NB (-105,3,-105)=$(ctl block -105 3 -105 | jq -r '.block'), stand (-103,2,-95)=$(ctl block -103 2 -95 | jq -r '.block'), floor (-102,0,-102)=$(ctl block -102 0 -102 | jq -r '.block')"
    ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot aim the camera at the centre in the End (endfin re-entry aim)"
    ctl wait 4
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the endfin re-entry aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_endfin_return_bar=$(action_bar)
    echo "action bar after End re-entry and aiming at the centre without clicking (endfin): $dimpreview_endfin_return_bar"
    [ "$dimpreview_endfin_return_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] || [ -z "$dimpreview_endfin_return_bar" ] \
        || fail "the endfin re-entry aim read '$dimpreview_endfin_return_bar', expected the finish 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' or empty (60-tick overlay expired) -- never a fresh point (a click committed something on the re-entry aim)"
    rm -f "$DIMPREVIEW_ENDFIN_RETURN_PNG"
    ctl screenshot "$DIMPREVIEW_ENDFIN_RETURN_PNG" >/dev/null || fail "ctl screenshot failed (endfin re-entry frame)"
    [ -s "$DIMPREVIEW_ENDFIN_RETURN_PNG" ] || fail "no endfin re-entry screenshot was written to $DIMPREVIEW_ENDFIN_RETURN_PNG"
    echo "dimpreview endfin re-entry screenshot: $DIMPREVIEW_ENDFIN_RETURN_PNG ($(stat -c %s "$DIMPREVIEW_ENDFIN_RETURN_PNG") bytes)"
    dimpreview_tries=0
    while [ "$dimpreview_tries" -lt 6 ]; do
        dimpreview_now=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_ENDFIN_RETURN_PNG") || fail "the endfin re-entry PNG could not be parsed (pose retry)"
        dimpreview_brown_now=$(field brown "$dimpreview_now")
        [ "$dimpreview_brown_now" -lt 40 ] && break
        dimpreview_tries=$((dimpreview_tries + 1))
        echo "dimpreview endfin re-entry frame pose retry $dimpreview_tries: brown=$dimpreview_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the centre in the End (endfin re-entry pose retry)"
        ctl wait 4
        rm -f "$DIMPREVIEW_ENDFIN_RETURN_PNG"
        ctl screenshot "$DIMPREVIEW_ENDFIN_RETURN_PNG" >/dev/null || fail "ctl screenshot failed (endfin re-entry frame, pose retry)"
        [ -s "$DIMPREVIEW_ENDFIN_RETURN_PNG" ] || fail "no endfin re-entry screenshot was written to $DIMPREVIEW_ENDFIN_RETURN_PNG (pose retry)"
        echo "dimpreview endfin re-entry screenshot after pose retry $dimpreview_tries: $DIMPREVIEW_ENDFIN_RETURN_PNG ($(stat -c %s "$DIMPREVIEW_ENDFIN_RETURN_PNG") bytes)"
    done
    # Endfinishedtwin (this slice): the counterfactual twin of the
    # no-click End re-entry just captured. Teleport to the Nether,
    # click NA at distinct coords for a fresh Point A (the
    # dimension-change reset retagging/clearing the End-tagged
    # finished session), teleport back to the identical End finished
    # stand, read End NA/NB back, and aim the centre WITHOUT
    # clicking: CYAN exactly 0 is asserted below (expected counts
    # stated in the echo/comment above before playing). Sequencing:
    # AFTER the endfin no-click re-entry frame above (its >= 40
    # contrast in the same run) and BEFORE the restore below removes
    # the End platform.
    ctl command "execute in minecraft:the_nether run tp @s -99.5 1 -98.5" >/dev/null
    ctl wait 2
    echo "dimpreview dimension asserted before the endfintwin Nether NA click: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not in the Nether before the endfintwin NA click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ]; then
            dimpreview_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$dimpreview_ok" = true ] || fail "the Nether NA stone never read back as stone before the endfintwin click (NA=$(ctl block -100 1 -100 | jq -r '.block')) -- the twin click must land on the Nether stone at distinct coords (-100,1,-100)"
    echo "dimpreview Nether NA stone read-back before the endfintwin click: NA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block')"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot click block NA in the Nether (endfintwin leg, intervening click)"
    ctl wait 3
    dimpreview_endfintwin_click_bar=$(action_bar)
    echo "action bar after clicking NA in the Nether (endfintwin intervening click): $dimpreview_endfintwin_click_bar"
    [ "$dimpreview_endfintwin_click_bar" = "Point A: -100 1 -100" ] \
        || fail "the endfintwin Nether click read '$dimpreview_endfintwin_click_bar', expected a fresh 'Point A: -100 1 -100' in the Nether (the click-time dimension reset retagging the End-tagged finished session; a stale finished session would not read a fresh point)"
    # Teleport BACK to the identical End finished stand -- NO click
    # on the re-entry aim -- dimension asserted, End stones read
    # back as stone BEFORE the aim, then aim the centre.
    dimpreview_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_end run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then
            dimpreview_moved=true; break
        fi
    done
    [ "$dimpreview_moved" = true ] || fail "the player never re-entered the End for the endfintwin aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimpreview dimension asserted after End re-entry for the endfintwin aim: $(ctl state | jq -r '.dimension // "?"')"
    ctl wait 4
    echo "dimpreview dimension asserted at endfintwin re-entry End read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the endfintwin re-entry read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 3 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -103 2 -95 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 0 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            dimpreview_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$dimpreview_ok" = true ] || fail "the endfintwin re-entry End blocks never read back as stone (NA=$(ctl block -100 1 -100 | jq -r '.block'), NB=$(ctl block -105 3 -105 | jq -r '.block'), stand=$(ctl block -103 2 -95 | jq -r '.block'), floor=$(ctl block -102 0 -102 | jq -r '.block')) -- stones must be read back in the End before the twin aim"
    echo "dimpreview endfintwin re-entry End read-backs (before aim): NA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block'), NB (-105,3,-105)=$(ctl block -105 3 -105 | jq -r '.block'), stand (-103,2,-95)=$(ctl block -103 2 -95 | jq -r '.block'), floor (-102,0,-102)=$(ctl block -102 0 -102 | jq -r '.block')"
    ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot aim the camera at the centre in the End (endfintwin re-entry aim)"
    ctl wait 4
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the endfintwin re-entry aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimpreview_endfintwin_bar=$(action_bar)
    echo "action bar after End re-entry and aiming at the centre without clicking (endfintwin): $dimpreview_endfintwin_bar"
    [ "$dimpreview_endfintwin_bar" = "Point A: -100 1 -100" ] || [ -z "$dimpreview_endfintwin_bar" ] \
        || fail "the endfintwin re-entry aim read '$dimpreview_endfintwin_bar', expected the Nether 'Point A: -100 1 -100' or empty (60-tick overlay expired) -- never the finish 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' (a click committed something on the twin aim)"
    rm -f "$DIMPREVIEW_ENDFINTWIN_PNG"
    ctl screenshot "$DIMPREVIEW_ENDFINTWIN_PNG" >/dev/null || fail "ctl screenshot failed (endfintwin re-entry frame)"
    [ -s "$DIMPREVIEW_ENDFINTWIN_PNG" ] || fail "no endfintwin re-entry screenshot was written to $DIMPREVIEW_ENDFINTWIN_PNG"
    echo "dimpreview endfintwin re-entry screenshot: $DIMPREVIEW_ENDFINTWIN_PNG ($(stat -c %s "$DIMPREVIEW_ENDFINTWIN_PNG") bytes)"
    dimpreview_tries=0
    while [ "$dimpreview_tries" -lt 6 ]; do
        dimpreview_now=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_ENDFINTWIN_PNG") || fail "the endfintwin re-entry PNG could not be parsed (pose retry)"
        dimpreview_brown_now=$(field brown "$dimpreview_now")
        [ "$dimpreview_brown_now" -lt 40 ] && break
        dimpreview_tries=$((dimpreview_tries + 1))
        echo "dimpreview endfintwin re-entry frame pose retry $dimpreview_tries: brown=$dimpreview_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the centre in the End (endfintwin re-entry pose retry)"
        ctl wait 4
        rm -f "$DIMPREVIEW_ENDFINTWIN_PNG"
        ctl screenshot "$DIMPREVIEW_ENDFINTWIN_PNG" >/dev/null || fail "ctl screenshot failed (endfintwin re-entry frame, pose retry)"
        [ -s "$DIMPREVIEW_ENDFINTWIN_PNG" ] || fail "no endfintwin re-entry screenshot was written to $DIMPREVIEW_ENDFINTWIN_PNG (pose retry)"
        echo "dimpreview endfintwin re-entry screenshot after pose retry $dimpreview_tries: $DIMPREVIEW_ENDFINTWIN_PNG ($(stat -c %s "$DIMPREVIEW_ENDFINTWIN_PNG") bytes)"
    done
    dimpreview_pre_count=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_PREVIEW_PNG") || fail "the dimpreview preview-control PNG could not be parsed"
    echo "parsed dimpreview preview-control frame (Nether, aim NB, no click): $dimpreview_pre_count"
    dimpreview_pre_cyan=$(field cyan "$dimpreview_pre_count")
    dimpreview_stale_count=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_STALE_PNG") || fail "the dimpreview End aim PNG could not be parsed"
    echo "parsed dimpreview End aim frame (End, aim at NB coords, no click): $dimpreview_stale_count"
    dimpreview_stale_cyan=$(field cyan "$dimpreview_stale_count")
    dimpreview_return_count=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_RETURN_PNG") || fail "the dimpreview return PNG could not be parsed"
    echo "parsed dimpreview return frame (Nether again, aim NB, no click): $dimpreview_return_count"
    dimpreview_return_cyan=$(field cyan "$dimpreview_return_count")
    dimpreview_twin_count=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_TWIN_PNG") || fail "the previewtwin PNG could not be parsed"
    echo "parsed dimpreview twin frame (Nether again after the End click, aim NB, no click): $dimpreview_twin_count"
    dimpreview_twin_cyan=$(field cyan "$dimpreview_twin_count")
    dimpreview_distinct_end_count=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_DISTINCT_END_PNG") || fail "the distincttwin in-End control PNG could not be parsed"
    echo "parsed dimpreview distinct End control frame (End, fresh A at NA coords, aim NB, no click): $dimpreview_distinct_end_count"
    dimpreview_distinct_end_cyan=$(field cyan "$dimpreview_distinct_end_count")
    dimpreview_distinct_count=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_DISTINCT_PNG") || fail "the distincttwin PNG could not be parsed"
    echo "parsed dimpreview distinct frame (Nether again after the End NA-coords click, aim NB, no click, A!=NB): $dimpreview_distinct_count"
    dimpreview_distinct_cyan=$(field cyan "$dimpreview_distinct_count")
    dimpreview_endreentry_count=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_ENDREENTRY_PNG") || fail "the endreentry PNG could not be parsed"
    echo "parsed dimpreview endreentry frame (End re-entry, End-tagged A at NA coords kept across the Nether sojourn, aim End NB, no click on the re-entry aim): $dimpreview_endreentry_count"
    dimpreview_endreentry_cyan=$(field cyan "$dimpreview_endreentry_count")
    dimpreview_endpreviewtwin_count=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_ENDPREVIEWTWIN_PNG") || fail "the endpreviewtwin PNG could not be parsed"
    echo "parsed dimpreview endpreviewtwin frame (End re-entry after the intervening Nether click at NA, aim End NB, no click on the re-entry aim): $dimpreview_endpreviewtwin_count"
    dimpreview_endpreviewtwin_cyan=$(field cyan "$dimpreview_endpreviewtwin_count")
    dimpreview_endfin_count=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_ENDFIN_PNG") || fail "the endfin finished-control PNG could not be parsed"
    echo "parsed dimpreview endfin finished-control frame (End, finished NA->NB box, aim centre, no click): $dimpreview_endfin_count"
    dimpreview_endfin_cyan=$(field cyan "$dimpreview_endfin_count")
    dimpreview_endfin_nether_count=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_ENDFIN_NETHER_PNG") || fail "the endfin Nether centre-aim PNG could not be parsed"
    echo "parsed dimpreview endfin Nether frame (Nether at the same coords, aim centre, no click on the aim): $dimpreview_endfin_nether_count"
    dimpreview_endfin_nether_cyan=$(field cyan "$dimpreview_endfin_nether_count")
    dimpreview_endfin_return_count=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_ENDFIN_RETURN_PNG") || fail "the endfin re-entry PNG could not be parsed"
    echo "parsed dimpreview endfin re-entry frame (End re-entry, End-finished NA->NB box kept across the Nether sojourn, aim centre, no click on the re-entry aim): $dimpreview_endfin_return_count"
    dimpreview_endfin_return_cyan=$(field cyan "$dimpreview_endfin_return_count")
    dimpreview_endfintwin_count=$(python3 "$PORT/tools/count-colours.py" "$DIMPREVIEW_ENDFINTWIN_PNG") || fail "the endfintwin re-entry PNG could not be parsed"
    echo "parsed dimpreview endfintwin re-entry frame (End re-entry after the intervening Nether click at NA, aim centre, no click on the re-entry aim): $dimpreview_endfintwin_count"
    dimpreview_endfintwin_cyan=$(field cyan "$dimpreview_endfintwin_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$dimpreview_pre_cyan" -lt 40 ] && [ "$dimpreview_stale_cyan" -lt 40 ] && [ "$dimpreview_return_cyan" -lt 40 ] && [ "$dimpreview_twin_cyan" -lt 40 ] && [ "$dimpreview_distinct_end_cyan" -lt 40 ] && [ "$dimpreview_distinct_cyan" -lt 40 ] && [ "$dimpreview_endreentry_cyan" -lt 40 ] && [ "$dimpreview_endpreviewtwin_cyan" -lt 40 ] && [ "$dimpreview_endfin_cyan" -lt 40 ] && [ "$dimpreview_endfin_nether_cyan" -lt 40 ] && [ "$dimpreview_endfin_return_cyan" -lt 40 ] && [ "$dimpreview_endfintwin_cyan" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the dimpreview frames still carry CYAN (preview-control cyan=$dimpreview_pre_cyan; End aim cyan=$dimpreview_stale_cyan; return cyan=$dimpreview_return_cyan; twin cyan=$dimpreview_twin_cyan; distinct End control cyan=$dimpreview_distinct_end_cyan; distinct return cyan=$dimpreview_distinct_cyan; End re-entry cyan=$dimpreview_endreentry_cyan; End-preview twin re-entry cyan=$dimpreview_endpreviewtwin_cyan; End finished control cyan=$dimpreview_endfin_cyan; End-finished Nether centre aim cyan=$dimpreview_endfin_nether_cyan; End-finished re-entry cyan=$dimpreview_endfin_return_cyan; End-finished twin re-entry cyan=$dimpreview_endfintwin_cyan): the counter is not measuring the draw"
        for fam in yellow magenta orange lime pink light_blue purple brown blue green red; do
            v=$(field "$fam" "$dimpreview_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the dimpreview preview-control frame carries $v $fam pixels (expected < 40; frame: $dimpreview_pre_count)"
            v=$(field "$fam" "$dimpreview_stale_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the dimpreview End aim frame carries $v $fam pixels (expected < 40; frame: $dimpreview_stale_count)"
            v=$(field "$fam" "$dimpreview_return_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the dimpreview return frame carries $v $fam pixels (expected < 40; frame: $dimpreview_return_count)"
            v=$(field "$fam" "$dimpreview_twin_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the previewtwin frame carries $v $fam pixels (expected < 40; frame: $dimpreview_twin_count)"
            v=$(field "$fam" "$dimpreview_distinct_end_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the distincttwin in-End control frame carries $v $fam pixels (expected < 40; frame: $dimpreview_distinct_end_count)"
            v=$(field "$fam" "$dimpreview_distinct_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the distincttwin frame carries $v $fam pixels (expected < 40; frame: $dimpreview_distinct_count)"
            v=$(field "$fam" "$dimpreview_endreentry_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the endreentry frame carries $v $fam pixels (expected < 40; frame: $dimpreview_endreentry_count)"
            v=$(field "$fam" "$dimpreview_endpreviewtwin_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the endpreviewtwin frame carries $v $fam pixels (expected < 40; frame: $dimpreview_endpreviewtwin_count)"
            v=$(field "$fam" "$dimpreview_endfin_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the endfin finished-control frame carries $v $fam pixels (expected < 40; frame: $dimpreview_endfin_count)"
            v=$(field "$fam" "$dimpreview_endfin_nether_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the endfin Nether centre-aim frame carries $v $fam pixels (expected < 40; frame: $dimpreview_endfin_nether_count)"
            v=$(field "$fam" "$dimpreview_endfin_return_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the endfin re-entry frame carries $v $fam pixels (expected < 40; frame: $dimpreview_endfin_return_count)"
            v=$(field "$fam" "$dimpreview_endfintwin_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the endfintwin re-entry frame carries $v $fam pixels (expected < 40; frame: $dimpreview_endfintwin_count)"
        done
        echo "selftest observation (dimpreview): with submit_custom_geometry skipped no frame holds CYAN (preview-control cyan=$dimpreview_pre_cyan; End aim cyan=$dimpreview_stale_cyan; return cyan=$dimpreview_return_cyan; twin cyan=$dimpreview_twin_cyan; distinct End control cyan=$dimpreview_distinct_end_cyan; distinct return cyan=$dimpreview_distinct_cyan; End re-entry cyan=$dimpreview_endreentry_cyan; End-preview twin re-entry cyan=$dimpreview_endpreviewtwin_cyan; End finished control cyan=$dimpreview_endfin_cyan; End-finished Nether centre aim cyan=$dimpreview_endfin_nether_cyan; End-finished re-entry cyan=$dimpreview_endfin_return_cyan; End-finished twin re-entry cyan=$dimpreview_endfintwin_cyan), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the dimpreview draw was skipped and no frame carried CYAN, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$dimpreview_pre_cyan" -ge 40 ] \
        || fail "the dimpreview preview-control frame (Nether, aim NB, no click) put only $dimpreview_pre_cyan CYAN pixels on screen (expected >= 40; frame: $dimpreview_pre_count) -- with only NA committed, the live preview must draw"
    [ "$dimpreview_return_cyan" -ge 40 ] \
        || fail "PREVIEW DID NOT RETURN: the dimpreview return frame (Nether again, dimension asserted minecraft:the_nether, crosshair on NB (-105,3,-105), no click since the preview control) put only $dimpreview_return_cyan CYAN pixels on screen (expected >= 40, comparable to the same-run preview control cyan=$dimpreview_pre_cyan; frame: $dimpreview_return_count) -- the pending session was lost on the round trip, not merely draw-gated"
    for fam in yellow magenta orange lime pink light_blue purple brown blue green red; do
        v=$(field "$fam" "$dimpreview_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the dimpreview preview-control frame carries $v $fam pixels besides cyan=$dimpreview_pre_cyan (expected < 40; frame: $dimpreview_pre_count)"
        v=$(field "$fam" "$dimpreview_stale_count")
        [ "$v" -lt 40 ] \
            || fail "the dimpreview End aim frame carries $v $fam pixels besides cyan=$dimpreview_stale_cyan (expected < 40; frame: $dimpreview_stale_count)"
        v=$(field "$fam" "$dimpreview_return_count")
        [ "$v" -lt 40 ] \
            || fail "the dimpreview return frame carries $v $fam pixels besides cyan=$dimpreview_return_cyan (expected < 40; frame: $dimpreview_return_count)"
        v=$(field "$fam" "$dimpreview_distinct_end_count")
        [ "$v" -lt 40 ] \
            || fail "the distincttwin in-End control frame carries $v $fam pixels besides cyan=$dimpreview_distinct_end_cyan (expected < 40; frame: $dimpreview_distinct_end_count)"
        v=$(field "$fam" "$dimpreview_endreentry_count")
        [ "$v" -lt 40 ] \
            || fail "the endreentry frame carries $v $fam pixels besides cyan=$dimpreview_endreentry_cyan (expected < 40; frame: $dimpreview_endreentry_count)"
        v=$(field "$fam" "$dimpreview_endpreviewtwin_count")
        [ "$v" -lt 40 ] \
            || fail "the endpreviewtwin frame carries $v $fam pixels besides cyan=$dimpreview_endpreviewtwin_cyan (expected < 40; frame: $dimpreview_endpreviewtwin_count)"
        v=$(field "$fam" "$dimpreview_endfin_count")
        [ "$v" -lt 40 ] \
            || fail "the endfin finished-control frame carries $v $fam pixels besides cyan=$dimpreview_endfin_cyan (expected < 40; frame: $dimpreview_endfin_count)"
        v=$(field "$fam" "$dimpreview_endfin_return_count")
        [ "$v" -lt 40 ] \
            || fail "the endfin re-entry frame carries $v $fam pixels besides cyan=$dimpreview_endfin_return_cyan (expected < 40; frame: $dimpreview_endfin_return_count)"
    done
    [ "$dimpreview_stale_cyan" -lt 40 ] \
        || fail "STALE PREVIEW IN THE WRONG DIMENSION: the dimpreview End aim frame (dimension asserted minecraft:the_end, crosshair on the End stone at NB's coords (-105,3,-105), no click) carries CYAN=$dimpreview_stale_cyan pixels (expected 0, < 40 asserted; the same-run Nether preview control measured cyan=$dimpreview_pre_cyan for the identical unchecked geometry) -- the unfinished Nether preview still draws in the End, whereas upstream renders a box only in its own dimension (MeasurementBox.java:85-86); frame: $dimpreview_stale_count"
    [ "$dimpreview_twin_cyan" -eq 0 ] \
        || fail "PREVIEW REDREW AFTER THE INTERVENING CLICK: the previewtwin post-click return frame (Nether again, dimension asserted minecraft:the_nether, identical stand (-104.5,2,-100.5), crosshair on NB (-105,3,-105), NO click on the return aim, bar '$dimpreview_twin_bar') carries CYAN=$dimpreview_twin_cyan pixels (expected exactly 0; the no-click returntrip return from this identical stand measured cyan=$dimpreview_return_cyan in this run, 1657-2038 in the returntrip slice) -- the End click ('$dimpreview_twin_click_bar') should have retagged/cleared the unfinished Nether preview, so nothing may redraw; frame: $dimpreview_twin_count"
    for fam in yellow magenta orange lime pink light_blue purple blue green red; do
        v=$(field "$fam" "$dimpreview_twin_count")
        [ "$v" -eq 0 ] \
            || fail "the previewtwin frame carries $v $fam pixels besides cyan=0 (expected exactly 0 for every other saturated family; frame: $dimpreview_twin_count)"
    done
    dimpreview_twin_brown=$(field brown "$dimpreview_twin_count")
    [ "$dimpreview_twin_brown" -lt 40 ] \
        || fail "the previewtwin frame carries $dimpreview_twin_brown brown pixels (held-tape pose artifact, expected < 40 as in every frame; frame: $dimpreview_twin_count)"
    [ "$dimpreview_distinct_end_cyan" -ge 40 ] \
        || fail "DISTINCT IN-END CONTROL MISSING: the distincttwin in-End control frame (dimension asserted minecraft:the_end, fresh A at NA coords (-100,1,-100) read back as stone and clicked for '$dimpreview_distinct_click_bar', crosshair on the End NB stone (-105,3,-105), NO click on the aim, bar '$dimpreview_distinct_end_bar') carries only CYAN=$dimpreview_distinct_end_cyan pixels (expected >= 40 -- the identical CYAN [6,3,6] NA->NB box now legitimately drawn in the End, as the same-run Nether preview control measured cyan=$dimpreview_pre_cyan; frame: $dimpreview_distinct_end_count) -- without this control the post-click 0 below proves nothing"
    [ "$dimpreview_distinct_cyan" -eq 0 ] \
        || fail "DISTINCT-PREVIEW REDREW AFTER THE INTERVENING CLICK: the distincttwin post-click return frame (Nether again, dimension asserted minecraft:the_nether, identical stand (-104.5,2,-100.5), crosshair on NB (-105,3,-105), NO click on the return aim, bar '$dimpreview_distinct_bar') carries CYAN=$dimpreview_distinct_cyan pixels (expected exactly 0; A (-100,1,-100) != NB (-105,3,-105) so zero-length cannot explain it; the in-End control measured cyan=$dimpreview_distinct_end_cyan and the same-run preview control cyan=$dimpreview_pre_cyan, and the no-click returntrip return from this identical stand measured cyan=$dimpreview_return_cyan in this run) -- the End click at NA's coords ('$dimpreview_distinct_click_bar') should have retagged/cleared the unfinished Nether preview, so nothing may redraw; frame: $dimpreview_distinct_count"
    for fam in yellow magenta orange lime pink light_blue purple blue green red; do
        v=$(field "$fam" "$dimpreview_distinct_count")
        [ "$v" -eq 0 ] \
            || fail "the distincttwin frame carries $v $fam pixels besides cyan=0 (expected exactly 0 for every other saturated family; frame: $dimpreview_distinct_count)"
    done
    dimpreview_distinct_brown=$(field brown "$dimpreview_distinct_count")
    [ "$dimpreview_distinct_brown" -lt 40 ] \
        || fail "the distincttwin frame carries $dimpreview_distinct_brown brown pixels (held-tape pose artifact, expected < 40 as in every frame; frame: $dimpreview_distinct_count)"
    [ "$dimpreview_endreentry_cyan" -ge 40 ] \
        || fail "END-REENTRY PREVIEW DID NOT RETURN: the endreentry frame (End re-entry to the identical stand (-104.5,2,-100.5), dimension asserted minecraft:the_end, End NA (-100,1,-100)/NB (-105,3,-105) stones read back as stone before the aim, crosshair on the End NB stone (-105,3,-105), NO click on the re-entry aim, bar '$dimpreview_endreentry_bar') carries CYAN=$dimpreview_endreentry_cyan pixels (expected >= 40, comparable to the same-run in-End distinct control cyan=$dimpreview_distinct_end_cyan from the identical stand/aim, distincttwin slice measured 1652 there; contrast the distinct Nether frame cyan=$dimpreview_distinct_cyan=0 with no click since the End NA click ('$dimpreview_distinct_click_bar')) -- the End-tagged session was dropped across the Nether sojourn, not merely draw-gated (a defect: TDD fix + bump); frame: $dimpreview_endreentry_count"
    [ "$dimpreview_endpreviewtwin_cyan" -eq 0 ] \
        || fail "END-PREVIEW REDREW AFTER THE INTERVENING CLICK: the endpreviewtwin frame (End re-entry to the identical preview stand (-104.5,2,-100.5), dimension asserted minecraft:the_end, End NA (-100,1,-100)/NB (-105,3,-105) stones read back as stone before the aim, crosshair on the End NB stone (-105,3,-105), NO click on the re-entry aim, bar '$dimpreview_endpreviewtwin_bar') carries CYAN=$dimpreview_endpreviewtwin_cyan pixels (expected exactly 0; contrast the no-click re-entry cyan=$dimpreview_endreentry_cyan from this identical stand/aim measured just before in this run, 1509-2029 in prior slices, with the intervening Nether click at NA (-100,1,-100) reading '$dimpreview_endpreviewtwin_click_bar') -- the Nether click should have retagged/cleared the End-tagged unfinished preview, so nothing may redraw (a defect: TDD fix + bump); frame: $dimpreview_endpreviewtwin_count"
    for fam in yellow magenta orange lime pink light_blue purple blue green red; do
        v=$(field "$fam" "$dimpreview_endpreviewtwin_count")
        [ "$v" -eq 0 ] \
            || fail "the endpreviewtwin frame carries $v $fam pixels besides cyan=0 (expected exactly 0 for every other saturated family; frame: $dimpreview_endpreviewtwin_count)"
    done
    dimpreview_endpreviewtwin_brown=$(field brown "$dimpreview_endpreviewtwin_count")
    [ "$dimpreview_endpreviewtwin_brown" -lt 40 ] \
        || fail "the endpreviewtwin frame carries $dimpreview_endpreviewtwin_brown brown pixels (held-tape pose artifact, expected < 40 as in every frame; frame: $dimpreview_endpreviewtwin_count)"
    [ "$dimpreview_endfin_cyan" -ge 40 ] \
        || fail "END-FINISHED CONTROL MISSING: the endfin finished-control frame (dimension asserted minecraft:the_end, End NA (-100,1,-100)/NB (-105,3,-105) finished in the End for '$dimpreview_endfin_finish_bar' after a fresh NA click ('$dimpreview_endfin_a_bar') and the pre-clear ('$dimpreview_endfin_preclear_bar'), stones read back as stone before the aim, stand (-102.5,3,-94.5) aimed at the centre [-102.0,2.5,-102.0], NO click on the aim, bar '$dimpreview_endfin_control_bar') carries only CYAN=$dimpreview_endfin_cyan pixels (expected >= 40 -- the identical CYAN [6,3,6] NA->NB box legitimately drawn in the End where it was finished, as the dimreset finished frame measured in the Nether from this identical stand; frame: $dimpreview_endfin_count) -- without this control the Nether 0 and re-entry counts below prove nothing"
    [ "$dimpreview_endfin_nether_cyan" -eq 0 ] \
        || fail "END-FINISHED BOX DREW IN THE NETHER: the endfin Nether centre-aim frame (dimension asserted minecraft:the_nether, same coords (-102.5,3,-94.5), aimed at the centre [-102.0,2.5,-102.0], NO click on the aim, bar '$dimpreview_endfin_nether_bar') carries CYAN=$dimpreview_endfin_nether_cyan pixels (expected exactly 0; the same-run End finished control measured cyan=$dimpreview_endfin_cyan from this identical stand/aim) -- the End-tagged finished box should be gated out in the Nether (upstream renders a box only in its own dimension, MeasurementBox.java:85-86); frame: $dimpreview_endfin_nether_count"
    for fam in yellow magenta orange lime pink light_blue purple blue green red; do
        v=$(field "$fam" "$dimpreview_endfin_nether_count")
        [ "$v" -eq 0 ] \
            || fail "the endfin Nether centre-aim frame carries $v $fam pixels besides cyan=0 (expected exactly 0 for every other saturated family; frame: $dimpreview_endfin_nether_count)"
    done
    dimpreview_endfin_nether_brown=$(field brown "$dimpreview_endfin_nether_count")
    [ "$dimpreview_endfin_nether_brown" -lt 40 ] \
        || fail "the endfin Nether centre-aim frame carries $dimpreview_endfin_nether_brown brown pixels (held-tape pose artifact, expected < 40 as in every frame; frame: $dimpreview_endfin_nether_count)"
    [ "$dimpreview_endfin_return_cyan" -ge 40 ] \
        || fail "END-FINISHED BOX DID NOT RETURN: the endfin re-entry frame (End re-entry to the identical stand (-102.5,3,-94.5), dimension asserted minecraft:the_end, End NA (-100,1,-100)/NB (-105,3,-105) stones read back as stone before the aim, aimed at the centre [-102.0,2.5,-102.0], NO click on the re-entry aim, bar '$dimpreview_endfin_return_bar') carries CYAN=$dimpreview_endfin_return_cyan pixels (expected >= 40, comparable to the same-run End finished control cyan=$dimpreview_endfin_cyan from the identical stand/aim; contrast the Nether centre-aim frame cyan=$dimpreview_endfin_nether_cyan=0 with no click since the End finish ('$dimpreview_endfin_finish_bar')) -- the End-tagged finished session was dropped across the Nether sojourn, not merely draw-gated (a defect: TDD fix + bump); frame: $dimpreview_endfin_return_count"
    [ "$dimpreview_endfintwin_cyan" -eq 0 ] \
        || fail "END-FINISHED BOX REDREW AFTER THE INTERVENING CLICK: the endfintwin re-entry frame (End re-entry to the identical stand (-102.5,3,-94.5), dimension asserted minecraft:the_end, End NA (-100,1,-100)/NB (-105,3,-105) stones read back as stone before the aim, aimed at the centre [-102.0,2.5,-102.0], NO click on the re-entry aim, bar '$dimpreview_endfintwin_bar') carries CYAN=$dimpreview_endfintwin_cyan pixels (expected exactly 0; contrast the same-run End finished control cyan=$dimpreview_endfin_cyan and the no-click re-entry cyan=$dimpreview_endfin_return_cyan from this identical stand/aim, with the intervening Nether click at NA (-100,1,-100) reading '$dimpreview_endfintwin_click_bar') -- the Nether click should have retagged/cleared the End-tagged finished box, so nothing may redraw (a defect: TDD fix + bump); frame: $dimpreview_endfintwin_count"
    for fam in yellow magenta orange lime pink light_blue purple blue green red; do
        v=$(field "$fam" "$dimpreview_endfintwin_count")
        [ "$v" -eq 0 ] \
            || fail "the endfintwin re-entry frame carries $v $fam pixels besides cyan=0 (expected exactly 0 for every other saturated family; frame: $dimpreview_endfintwin_count)"
    done
    dimpreview_endfintwin_brown=$(field brown "$dimpreview_endfintwin_count")
    [ "$dimpreview_endfintwin_brown" -lt 40 ] \
        || fail "the endfintwin re-entry frame carries $dimpreview_endfintwin_brown brown pixels (held-tape pose artifact, expected < 40 as in every frame; frame: $dimpreview_endfintwin_count)"
    echo "DIMPREVIEW: with only NA committed in the Nether, aiming at NB previewed CYAN ($dimpreview_pre_cyan pixels, bar still only '$dimpreview_pre_bar'); in the End at the same coords (dimension asserted the_end, stone at NB's coords read back, crosshair on it, no click) CYAN is $dimpreview_stale_cyan (expected 0) -- the unfinished preview does not draw across dimensions; on return to the Nether (dimension asserted the_nether, aim NB, no click, bar '$dimpreview_return_bar') CYAN is $dimpreview_return_cyan (>= 40, comparable to the control) -- the session was kept and only the draw was gated; clicking NB in the Nether then read '$dimpreview_end_bar'; after a fresh unfinished NA ('$dimpreview_twin_a_bar') and the intervening End click ('$dimpreview_twin_click_bar'), the post-click return to the identical Nether stand (dimension asserted the_nether, aim NB, no click, bar '$dimpreview_twin_bar') reads CYAN exactly 0, every other saturated family 0 (brown=$dimpreview_twin_brown) -- the twin stays gone (contrast the no-click returntrip return, cyan 1657-2038 from this stand); the distinct-coords cycle then read: fresh NA ('$dimpreview_distinct_a_bar'), End click at NA coords ('$dimpreview_distinct_click_bar'), in-End aim at NB without clicking CYAN $dimpreview_distinct_end_cyan (>= 40, bar '$dimpreview_distinct_end_bar' -- the identical box legitimately drawn in the End), post-click return to the identical Nether stand (dimension asserted the_nether, aim NB, no click, bar '$dimpreview_distinct_bar') CYAN exactly 0, every other saturated family 0 (brown=$dimpreview_distinct_brown) -- A != NB here, so zero-length cannot explain it (contrast the same-run preview control $dimpreview_pre_cyan and the no-click return $dimpreview_return_cyan); the endreentry leg then teleported BACK to the End stand (dimension asserted the_end, End NA/NB stones read back as stone before the aim, crosshair on the End NB stone, NO click on the re-entry aim, bar '$dimpreview_endreentry_bar') and read CYAN $dimpreview_endreentry_cyan (>= 40, comparable to the same-run in-End distinct control $dimpreview_distinct_end_cyan) -- the End-tagged session was kept across the Nether sojourn, only its draw was gated (contrast the distinct Nether frame's exactly 0 with no click since the End NA click); this re-entry ran BEFORE the restore below removed the End platform, so the stones read back were the distinct cycle's own; the endfinishedreturn leg then ran its adapted pre-clear ('$dimpreview_endfin_preclear_bar'), clicked End NA ('$dimpreview_endfin_a_bar') and End NB ('$dimpreview_endfin_finish_bar'), read the End finished control (dimension asserted the_end, NA/NB read back before the aim, centre aim without clicking, bar '$dimpreview_endfin_control_bar') CYAN $dimpreview_endfin_cyan (>= 40), the Nether centre aim at the same coords (dimension asserted the_nether, NO click on the aim, bar '$dimpreview_endfin_nether_bar') CYAN exactly 0 with every other saturated family 0 (brown=$dimpreview_endfin_nether_brown), and the End re-entry (dimension asserted the_end, NA/NB read back before the aim, centre aim without clicking, bar '$dimpreview_endfin_return_bar') CYAN $dimpreview_endfin_return_cyan (>= 40, comparable to the same-run End finished control) -- the End-tagged finished box was kept across the Nether sojourn, only its draw was gated (contrast the Nether frame's exactly 0 with no click since the End finish); this leg also ran BEFORE the restore below removed the End platform; the endfinishedtwin cycle then clicked Nether NA at distinct coords ('$dimpreview_endfintwin_click_bar'), teleported BACK to the identical End finished stand (dimension asserted the_end, End NA/NB read back before the aim, centre aim without clicking, bar '$dimpreview_endfintwin_bar') and read CYAN exactly 0 with every other saturated family 0 (brown=$dimpreview_endfintwin_brown) -- the intervening Nether click retagged/cleared the End-tagged finished box (contrast the no-click re-entry cyan=$dimpreview_endfin_return_cyan from this identical stand); the twin also ran BEFORE the restore below removed the End platform; earlier in this run the endpreviewtwin cycle had clicked Nether NA at distinct coords ('$dimpreview_endpreviewtwin_click_bar'), teleported BACK to the identical End preview stand (dimension asserted the_end, End NA/NB read back before the aim, crosshair on the End NB stone without clicking, bar '$dimpreview_endpreviewtwin_bar') and read CYAN exactly 0 with every other saturated family 0 (brown=$dimpreview_endpreviewtwin_brown) -- the intervening Nether click retagged/cleared the End-tagged unfinished preview (contrast the no-click re-entry cyan=$dimpreview_endreentry_cyan from this identical stand measured just before); the endfin pre-clear that follows is the twin's explicit restore, reading '$dimpreview_endfin_preclear_bar' (its click-time dimension change cleared the twin's Nether-tagged fresh A before the pop)"
    # Restore the only-End-A state the dimension-reset leg below
    # expects, explicitly (endfinishedtwin restore): the session now
    # holds the endfintwin's fresh unfinished Nether A at NA's coords
    # -- the intervening Nether click already cleared/retagged the
    # finished End box (that retagging is this slice's assertion).
    # So, as before: teleport to the End NA click stand and
    # sneak-click the End NA stone; the click-time dimension change
    # clears the Nether-tagged session first (`apply_click`), so the
    # sneak pop finds nothing and reads `No measurement to clear`
    # (asserted) -- the explicit restore clear, adapted to the
    # post-twin state. Then restart point A (100,64,100) in the End
    # arena via cli_click, and remove the End platform (NA stone and
    # the endfin stand stone too) so the dimbox sub-leg's void
    # frames stay void. No NB Distance click follows the distinct
    # frame -- this restore path replaces it.
    # (The endreentry, endfin and endfintwin legs above ran before
    # this removal, while the NA/NB stones still stood to be read
    # back.)
    ctl command "execute in minecraft:the_end run tp @s -99.5 1 -98.5" >/dev/null
    ctl wait 2
    echo "dimpreview restore dimension asserted before the sneak-clear: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End for the dimpreview restore clear (dimension $(ctl state | jq -r '.dimension // "?"'))"
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (dimpreview-leg restore clear)"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot sneak-click the End NA stone (dimpreview-leg restore clear)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    dimpreview_cleared=$(action_bar)
    echo "action bar after sneak-clicking the End NA stone in the End (dimpreview restore; the twin's Nether click retagged/cleared the finished box, and this click-time dimension change clears the Nether-tagged unfinished A before the pop): $dimpreview_cleared"
    [ "$dimpreview_cleared" = "No measurement to clear" ] || fail "the dimpreview restore clear read '$dimpreview_cleared', expected 'No measurement to clear' (the endfintwin Nether click already retagged/cleared the finished End box, and this End sneak-click's dimension change clears the Nether unfinished A before the pop finds nothing)"
    cli_click 100 100
    dimpreview_restore_bar=$(action_bar)
    echo "action bar after restarting point A in the End arena (dimpreview restore): $dimpreview_restore_bar"
    [ "$dimpreview_restore_bar" = "Point A: 100 64 100" ] \
        || fail "the dimpreview restore read '$dimpreview_restore_bar', expected 'Point A: 100 64 100'"
    ctl command "execute in minecraft:the_end run tp @s -104.5 1 -100.5" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_end run setblock -100 1 -100 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -105 3 -105 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -105 1 -101 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -103 2 -95 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run fill -108 0 -108 -99 0 -99 minecraft:air" >/dev/null
    ctl wait 4
    echo "dimpreview restore: post-twin session restore-clicked in the End ('$dimpreview_cleared' -- the endfintwin Nether click had already retagged/cleared the finished box, and this click-time dimension change cleared the Nether unfinished A before the pop), point A restarted in the End ('$dimpreview_restore_bar') and the End platform (NA stone and endfin stand stone included) removed, restoring exactly the only-A state the dimension-reset leg expects"
fi

# ---------------------------------------------------------------------------
# Dimension-change session reset (CONFIGURED=2 only): the offscreen leg
# above committed only End A (100,64,100) in `minecraft:the_end`, and the
# dimpreview leg above restored exactly that only-A state after its
# cross-dimension preview check
# (`src/lib.rs:332-352`: a click in another dimension than the session's
# starts clean). Teleport to the Nether arena WITHOUT clearing and click
# NA (-100,1,-100): the bar must read a fresh `Point A: -100 1 -100`.
# Stale-distance derivation, stated before playing: End A (100,64,100)
# to NA (-100,1,-100) is deltas (200,63,200), sqrt(200^2+63^2+200^2) =
# sqrt(83969) = 289.774... -> `Distance: 289.8 blocks (X: 200, Y: 63,
# Z: 200)` if the reset is broken; that string is asserted absent by
# name below, never softened. Then aim at NB (-105,3,-105) without
# clicking (preview, CYAN seed `0x80714ebd07703359` as derived in the
# nether slice: centre [-102.0,2.5,-102.0], lengths [6,3,6], % 16 = 9)
# and click NB to finish (`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`,
# labels `6`/`3`/`6`). Own sealed Nether arena, the nether leg's
# transposed allnegative shell; the dimension is asserted from
# `ctl state` at entry, at the read-backs and before the NA click (and
# in the finished frame's `ctl state`). No sneak-clear happens before
# the NA click -- that omission is the leg. Both captures carry the
# bounded pose retry (re-aim + short wait, <=6 captures, final frame
# asserted with unchanged thresholds; the preview's bar is read before
# its screenshot). This leg runs second under CONFIGURED=2 so its
# SELFTEST exit is its own verdict; afterwards the dimbox sub-leg
# teleports back to the End at the finished box's coords before any
# click (the finished box must not draw there) and clicks End A, NB/NA
# are removed in the Nether and that click leaves exactly the only-A
# state the nether leg below expects (it sneak-clears that interim A).
# (Its PNG variables are DIMRESET_*: never reuse another leg's variable
# names -- the faraway collision lesson.)
# Finished-return extension (this slice): inside the dimbox sub-leg,
# after the End pre-click frame and BEFORE the End A click, the player
# teleports back to the Nether finished stand (-102.5,3,-94.5,
# dimension asserted `minecraft:the_nether`) and aims at the centre
# [-102.0,2.5,-102.0] without clicking -- CYAN must be >= 40 again,
# comparable to the same-run dimreset finished control; only then does
# the End A click proceed. No click or clear happens between the
# finish, the End aim and the Nether return aim -- that omission is
# the assertion, and its PNG variable is DIMBOX_RETURN_PNG.
# Counterfactual-twin extension (finishedtwin slice): after the End A
# click and its after-frame, teleport BACK to the same Nether finished
# stand (-102.5,3,-94.5, dimension asserted `minecraft:the_nether`)
# and aim at the centre [-102.0, 2.5, -102.0] WITHOUT clicking: cyan
# must be exactly **0** (the intervening End click retagged the
# mirror and cleared the finished Nether box) -- contrast the
# no-click return above, which this same stand measured at 3141 in
# the finishedreturn slice. Post-click return bar: the End
# `Point A: 100 64 100` or empty (60-tick expiry), never the finish
# `Distance: 7.3 ...`. Its PNG variable is DIMBOX_TWIN_PNG.
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    DIMRESET_PREVIEW_PNG=${DIMRESET_PREVIEW_PNG:-$EVIDENCE/box-dimreset-preview.png}
    DIMRESET_PNG=${DIMRESET_PNG:-$EVIDENCE/box-dimreset-finished.png}
    DIMBOX_STALE_PNG=${DIMBOX_STALE_PNG:-$EVIDENCE/box-dimbox-stale.png}
    DIMBOX_RETURN_PNG=${DIMBOX_RETURN_PNG:-$EVIDENCE/box-dimbox-return.png}
    DIMBOX_AFTER_PNG=${DIMBOX_AFTER_PNG:-$EVIDENCE/box-dimbox-after.png}
    DIMBOX_TWIN_PNG=${DIMBOX_TWIN_PNG:-$EVIDENCE/box-dimbox-twin.png}
    echo "== dimension-reset leg (second CONFIGURED=2 leg): only End A (100,64,100) is committed (restored by the dimpreview leg above), NO clear; teleport to the sealed Nether arena and click NA (-100,1,-100) -- a fresh 'Point A: -100 1 -100' proves the dimension change dropped the End session, whereas a stale session would read 'Distance: 289.8 blocks (X: 200, Y: 63, Z: 200)' (sqrt(200^2+63^2+200^2)=289.774...); then aim at NB without clicking (preview CYAN), read the bar, then click NB to finish (Distance 7.3, X: 5, Y: 2, Z: 5) =="
    # Enter the Nether first and assert the dimension from `ctl state`:
    # `ctl block` reads the player's current dimension, and the arena
    # must be built (and read back) in the Nether, not the End. The End
    # session is deliberately NOT cleared here or anywhere below before
    # the NA click.
    dimreset_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_nether run tp @s -100.5 10 -100.5" >/dev/null
        ctl wait 10
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ]; then
            dimreset_moved=true; break
        fi
    done
    [ "$dimreset_moved" = true ] || fail "the player never entered the Nether for the dimreset leg (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimreset leg dimension asserted after entry: $(ctl state | jq -r '.dimension // "?"')"
    dimreset_found=false
    for _ in $(seq 1 120); do
        ctl wait 2 >/dev/null
        if [ "$(ctl block -100 0 -100 | jq -r '.loaded // false')" = true ]; then
            dimreset_found=true
            break
        fi
    done
    [ "$dimreset_found" = true ] || fail "the dimreset arena chunk never loaded"
    ctl command "execute in minecraft:the_nether run fill -111 0 -111 -94 0 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -111 1 -111 -94 7 -94 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_nether run setblock -100 1 -100 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run setblock -105 3 -105 minecraft:stone" >/dev/null
    # Seal the arena in a stone shell so Nether lava/fire outside
    # cannot flow into the cavity (the nether leg's lesson).
    ctl command "execute in minecraft:the_nether run fill -111 0 -112 -94 8 -112 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -111 0 -93 -94 8 -93 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -112 0 -111 -112 8 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -93 0 -111 -93 8 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -112 8 -112 -93 8 -93 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run kill @e[type=!player]" >/dev/null
    ctl wait 6
    # Teleport onto the built floor now, so the client's y=0 section
    # syncs before the read-back poll (the negative-Y lesson).
    ctl command "execute in minecraft:the_nether run tp @s -100.5 2 -100.5" >/dev/null
    ctl wait 4
    echo "dimreset leg dimension asserted at read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not in the Nether at the dimreset-leg read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimreset_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 3 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 0 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            dimreset_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$dimreset_ok" = true ] || fail "the dimreset arena blocks never read back as stone (NA=$(ctl block -100 1 -100 | jq -r '.block'), NB=$(ctl block -105 3 -105 | jq -r '.block'), floor=$(ctl block -102 0 -102 | jq -r '.block'))"
    echo "dimreset arena read-backs: NA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block'), NB (-105,3,-105)=$(ctl block -105 3 -105 | jq -r '.block'), floor (-102,0,-102)=$(ctl block -102 0 -102 | jq -r '.block')"
    # The reset itself: NO sneak-clear of the End A (100,64,100) has
    # happened. Stand 1.5 south of NA (dimension asserted from
    # `ctl state` immediately before the click) and click NA.
    ctl command "execute in minecraft:the_nether run tp @s -99.5 1 -98.5" >/dev/null
    ctl wait 2
    echo "dimreset dimension asserted before the NA click: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not in the Nether before the NA click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot click block NA (dimreset leg, first point in the Nether)"
    ctl wait 3
    dimreset_a_bar=$(action_bar)
    echo "action bar after clicking NA with only the End A committed and no clear (dimreset leg): $dimreset_a_bar"
    [ "$dimreset_a_bar" != "Distance: 289.8 blocks (X: 200, Y: 63, Z: 200)" ] \
        || fail "STALE SESSION: the NA click read '$dimreset_a_bar', the distance from the stale End A (100,64,100) -- the dimension-change reset (src/lib.rs:332-352) is broken and was NOT softened"
    [ "$dimreset_a_bar" = "Point A: -100 1 -100" ] \
        || fail "the dimreset leg read '$dimreset_a_bar' after clicking NA, expected a fresh 'Point A: -100 1 -100' (a stale End session would read 'Distance: 289.8 blocks (X: 200, Y: 63, Z: 200)')"
    # Preview frame: level stone stand due south of NB, within reach of
    # its centre, no click. Looking north is the proven brown-free aim.
    ctl command "execute in minecraft:the_nether run setblock -105 1 -101 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_nether run tp @s -104.5 2 -100.5" >/dev/null
    ctl wait 2
    ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot aim the crosshair at NB (dimreset preview frame)"
    ctl wait 4
    dimreset_json=$(ctl looking-at 2>/dev/null)
    dimreset_pos=$(printf '%s\n' "$dimreset_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    dimreset_looking=$(printf '%s\n' "$dimreset_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "dimreset preview frame camera looking at: $dimreset_looking (pos $dimreset_pos)"
    [ "$dimreset_pos" = "[-105,3,-105]" ] \
        || fail "the dimreset preview frame's crosshair is on pos '$dimreset_pos' ($dimreset_looking), expected [-105,3,-105] (block NB)"
    dimreset_pre_bar=$(action_bar)
    echo "action bar after aiming at NB without clicking (dimreset leg): $dimreset_pre_bar"
    [ "$dimreset_pre_bar" = "Point A: -100 1 -100" ] \
        || fail "the dimreset leg read '$dimreset_pre_bar' after aiming at NB, expected only 'Point A: -100 1 -100' (no click may commit anything)"
    rm -f "$DIMRESET_PREVIEW_PNG"
    ctl screenshot "$DIMRESET_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (dimreset preview frame)"
    [ -s "$DIMRESET_PREVIEW_PNG" ] || fail "no dimreset preview screenshot was written to $DIMRESET_PREVIEW_PNG"
    echo "dimreset preview screenshot: $DIMRESET_PREVIEW_PNG ($(stat -c %s "$DIMRESET_PREVIEW_PNG") bytes)"
    # Bounded pose retry (the ceiling slice's lesson): the held tape's bob
    # pose can put its brown handle in the counted band on one capture.
    # Re-aim and recapture, at most 6 times; the final frame is asserted
    # below with unchanged thresholds. The bar was already read above, so
    # the retries do not affect its window.
    dimreset_tries=0
    while [ "$dimreset_tries" -lt 6 ]; do
        dimreset_now=$(python3 "$PORT/tools/count-colours.py" "$DIMRESET_PREVIEW_PNG") || fail "the dimreset preview PNG could not be parsed (pose retry)"
        dimreset_brown_now=$(field brown "$dimreset_now")
        [ "$dimreset_brown_now" -lt 40 ] && break
        dimreset_tries=$((dimreset_tries + 1))
        echo "dimreset preview frame pose retry $dimreset_tries: brown=$dimreset_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at NB (dimreset preview pose retry)"
        ctl wait 4
        rm -f "$DIMRESET_PREVIEW_PNG"
        ctl screenshot "$DIMRESET_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (dimreset preview frame, pose retry)"
        [ -s "$DIMRESET_PREVIEW_PNG" ] || fail "no dimreset preview screenshot was written to $DIMRESET_PREVIEW_PNG (pose retry)"
        echo "dimreset preview screenshot after pose retry $dimreset_tries: $DIMRESET_PREVIEW_PNG ($(stat -c %s "$DIMRESET_PREVIEW_PNG") bytes)"
    done
    ctl command "execute in minecraft:the_nether run setblock -105 1 -101 minecraft:air" >/dev/null
    ctl wait 2
    # Click NB to finish: proven 1.5-south stand against NB's south face.
    ctl command "execute in minecraft:the_nether run tp @s -104.5 1 -103.5" >/dev/null
    ctl wait 2
    ctl interact -105 3 -105 south >/dev/null || fail "cannot click block NB (dimreset leg, finish)"
    ctl wait 3
    dimreset_bar=$(action_bar)
    echo "action bar after clicking NB to finish (dimreset leg): $dimreset_bar"
    [ "$dimreset_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the dimreset click read '$dimreset_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)'"
    # Finished frame: proven level south stand, aimed at the centre.
    ctl command "execute in minecraft:the_nether run tp @s -102.5 3 -94.5" >/dev/null
    ctl wait 6
    ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot aim the camera at the dimreset diagonal box (finished frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not in the Nether at the dimreset finished frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    rm -f "$DIMRESET_PNG"
    ctl screenshot "$DIMRESET_PNG" >/dev/null || fail "ctl screenshot failed (dimreset finished frame)"
    [ -s "$DIMRESET_PNG" ] || fail "no dimreset finished screenshot was written to $DIMRESET_PNG"
    echo "dimreset finished screenshot: $DIMRESET_PNG ($(stat -c %s "$DIMRESET_PNG") bytes)"
    # Bounded pose retry on the finished capture, as above.
    dimreset_tries=0
    while [ "$dimreset_tries" -lt 6 ]; do
        dimreset_now=$(python3 "$PORT/tools/count-colours.py" "$DIMRESET_PNG") || fail "the dimreset finished PNG could not be parsed (pose retry)"
        dimreset_brown_now=$(field brown "$dimreset_now")
        [ "$dimreset_brown_now" -lt 40 ] && break
        dimreset_tries=$((dimreset_tries + 1))
        echo "dimreset finished frame pose retry $dimreset_tries: brown=$dimreset_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the dimreset diagonal box (pose retry)"
        ctl wait 4
        rm -f "$DIMRESET_PNG"
        ctl screenshot "$DIMRESET_PNG" >/dev/null || fail "ctl screenshot failed (dimreset finished frame, pose retry)"
        [ -s "$DIMRESET_PNG" ] || fail "no dimreset finished screenshot was written to $DIMRESET_PNG (pose retry)"
        echo "dimreset finished screenshot after pose retry $dimreset_tries: $DIMRESET_PNG ($(stat -c %s "$DIMRESET_PNG") bytes)"
    done
    dimreset_pre_count=$(python3 "$PORT/tools/count-colours.py" "$DIMRESET_PREVIEW_PNG") || fail "the dimreset preview PNG could not be parsed"
    echo "parsed dimreset preview frame (aim NB, no click): $dimreset_pre_count"
    dimreset_pre_cyan=$(field cyan "$dimreset_pre_count")
    dimreset_count=$(python3 "$PORT/tools/count-colours.py" "$DIMRESET_PNG") || fail "the dimreset finished PNG could not be parsed"
    echo "parsed dimreset finished frame (clicked NB): $dimreset_count"
    dimreset_cyan=$(field cyan "$dimreset_count")
    # Dimbox sub-leg (the dimreset slice's `## Next slice`): the finished
    # Nether box above must NOT draw in another dimension before the first
    # click there (upstream renders a box only in its own dimension,
    # `MeasurementBox.java:85-86`). Threshold stated before playing: the
    # pre-click End frame's CYAN must be 0 (< 40 asserted, the harness's
    # absence bound) -- the stale box is the very CYAN [6,3,6] box just
    # measured at $dimreset_cyan pixels from the same coords/aim, so an
    # unchecked draw would land at a comparable >= 40 here. Teleport to
    # the End at those same coords (-102.5,3,-94.5; no floor there, so
    # the entry loop re-teleports and the captures are prompt), assert
    # `minecraft:the_end`, and screenshot before any click. Then, still
    # with NO click and NO clear since the finish, teleport BACK to the
    # Nether finished stand (-102.5,3,-94.5, dimension asserted
    # `minecraft:the_nether`) and aim at the centre [-102.0,2.5,-102.0]
    # without clicking: CYAN must be >= 40 again, comparable to the
    # same-run dimreset finished control ($dimreset_cyan px, itself
    # asserted >= 40 below) from the identical stand -- the claim is
    # that the gate is draw-only for finished boxes too, so the box
    # returns; 0 here would mean the round trip lost it (a defect).
    # The return bar must be the finish `Distance:` or empty (the
    # 60-tick overlay has normally expired), never a fresh `Point A`.
    # Only then click the End arena block A (100,64,100) -- a fresh
    # `Point A` -- and capture the same End view again: the stale box
    # must stay gone. All captures carry the bounded brown pose retry.
    echo "== dimbox sub-leg: finished Nether box CYAN [$dimreset_cyan px in the Nether frame]; teleport to the End at the same coords (-102.5,3,-94.5, dimension asserted the_end) and screenshot BEFORE any click -- CYAN must be 0 (< 40) while an unchecked stale box would draw >= 40 (same box, same aim); then teleport BACK to the Nether finished stand (-102.5,3,-94.5, dimension asserted the_nether), aim at the centre [-102.0,2.5,-102.0] WITHOUT clicking -- CYAN must be >= 40 again (comparable to the $dimreset_cyan finished control; return bar the finish Distance or expired-empty, never a fresh Point A); then click End A (100,64,100) for a fresh Point A and re-capture; then the COUNTERFACTUAL TWIN (stated before playing): teleport BACK to the identical Nether finished stand (-102.5,3,-94.5, dimension asserted the_nether), aim at the centre [-102.0,2.5,-102.0] WITHOUT clicking -- CYAN must be exactly 0 (the intervening End click retagged/cleared the finished box; contrast the finishedreturn no-click return of 3141 from this identical stand) and the bar the End Point A or expired-empty, never the finish Distance 7.3 =="
    dimbox_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_end run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then
            dimbox_moved=true; break
        fi
    done
    [ "$dimbox_moved" = true ] || fail "the player never entered the End for the dimbox sub-leg (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimbox dimension asserted after entry: $(ctl state | jq -r '.dimension // "?"')"
    ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot aim the camera at the centre in the End void (dimbox pre-click frame)"
    ctl wait 2
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the dimbox pre-click frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    rm -f "$DIMBOX_STALE_PNG"
    ctl screenshot "$DIMBOX_STALE_PNG" >/dev/null || fail "ctl screenshot failed (dimbox pre-click frame)"
    [ -s "$DIMBOX_STALE_PNG" ] || fail "no dimbox pre-click screenshot was written to $DIMBOX_STALE_PNG"
    echo "dimbox pre-click screenshot: $DIMBOX_STALE_PNG ($(stat -c %s "$DIMBOX_STALE_PNG") bytes)"
    dimbox_tries=0
    while [ "$dimbox_tries" -lt 6 ]; do
        dimbox_now=$(python3 "$PORT/tools/count-colours.py" "$DIMBOX_STALE_PNG") || fail "the dimbox pre-click PNG could not be parsed (pose retry)"
        dimbox_brown_now=$(field brown "$dimbox_now")
        [ "$dimbox_brown_now" -lt 40 ] && break
        dimbox_tries=$((dimbox_tries + 1))
        echo "dimbox pre-click frame pose retry $dimbox_tries: brown=$dimbox_brown_now in the counted band; re-teleporting, re-aiming and recapturing"
        ctl command "execute in minecraft:the_end run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the centre in the End void (dimbox pose retry)"
        ctl wait 2
        rm -f "$DIMBOX_STALE_PNG"
        ctl screenshot "$DIMBOX_STALE_PNG" >/dev/null || fail "ctl screenshot failed (dimbox pre-click frame, pose retry)"
        [ -s "$DIMBOX_STALE_PNG" ] || fail "no dimbox pre-click screenshot was written to $DIMBOX_STALE_PNG (pose retry)"
        echo "dimbox pre-click screenshot after pose retry $dimbox_tries: $DIMBOX_STALE_PNG ($(stat -c %s "$DIMBOX_STALE_PNG") bytes)"
    done
    # Return trip: teleport BACK to the Nether finished stand -- still
    # NO click, NO clear since the finish -- assert the dimension, and
    # aim the camera at the box centre [-102.0, 2.5, -102.0] exactly as
    # the dimreset finished frame did. If the cross-dimension gate had
    # dropped the finished box (not merely gated its draw), this frame
    # would carry no CYAN; `draws_in` only filters
    # `submit_custom_geometry` (`src/lib.rs:281-283`), and nothing in
    # the teleport path clears either session, so the finished box
    # must return. The bar is read before the screenshot (the
    # pose retries do not affect it).
    dimbox_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_nether run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ]; then
            dimbox_moved=true; break
        fi
    done
    [ "$dimbox_moved" = true ] || fail "the player never returned to the Nether for the dimbox return frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimbox dimension asserted after return to the Nether: $(ctl state | jq -r '.dimension // "?"')"
    ctl wait 6
    ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot aim the camera at the centre in the Nether (dimbox return frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not back in the Nether at the dimbox return frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimbox_return_bar=$(action_bar)
    echo "action bar after returning to the Nether and aiming at the centre without clicking (dimbox leg): $dimbox_return_bar"
    # The 60-tick overlay from the finish click has normally expired
    # by the return, so accept the finish `Distance:` bar or empty --
    # but never a fresh `Point A` (that would mean the session was
    # restarted in between) and never a new measurement.
    [ "$dimbox_return_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] || [ -z "$dimbox_return_bar" ] \
        || fail "the dimbox return aim read '$dimbox_return_bar', expected the finish 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' or empty (60-tick overlay expired) -- a fresh 'Point A' would mean the finished session was restarted on the round trip, not merely draw-gated"
    rm -f "$DIMBOX_RETURN_PNG"
    ctl screenshot "$DIMBOX_RETURN_PNG" >/dev/null || fail "ctl screenshot failed (dimbox return frame)"
    [ -s "$DIMBOX_RETURN_PNG" ] || fail "no dimbox return screenshot was written to $DIMBOX_RETURN_PNG"
    echo "dimbox return screenshot: $DIMBOX_RETURN_PNG ($(stat -c %s "$DIMBOX_RETURN_PNG") bytes)"
    # Bounded pose retry on the return capture, as the finished frame
    # above (re-aim + short wait, at most 6 captures; final frame
    # asserted with unchanged thresholds).
    dimbox_tries=0
    while [ "$dimbox_tries" -lt 6 ]; do
        dimbox_now=$(python3 "$PORT/tools/count-colours.py" "$DIMBOX_RETURN_PNG") || fail "the dimbox return PNG could not be parsed (pose retry)"
        dimbox_brown_now=$(field brown "$dimbox_now")
        [ "$dimbox_brown_now" -lt 40 ] && break
        dimbox_tries=$((dimbox_tries + 1))
        echo "dimbox return frame pose retry $dimbox_tries: brown=$dimbox_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the centre in the Nether (dimbox return pose retry)"
        ctl wait 4
        rm -f "$DIMBOX_RETURN_PNG"
        ctl screenshot "$DIMBOX_RETURN_PNG" >/dev/null || fail "ctl screenshot failed (dimbox return frame, pose retry)"
        [ -s "$DIMBOX_RETURN_PNG" ] || fail "no dimbox return screenshot was written to $DIMBOX_RETURN_PNG (pose retry)"
        echo "dimbox return screenshot after pose retry $dimbox_tries: $DIMBOX_RETURN_PNG ($(stat -c %s "$DIMBOX_RETURN_PNG") bytes)"
    done
    # The first click in the End: End A must read a fresh `Point A`
    # (the 0.2.6 reset at click time) and the stale box stays gone.
    cli_click 100 100
    dimbox_a_bar=$(action_bar)
    echo "action bar after clicking End A (100,64,100) with no clear since the finished Nether box (dimbox leg): $dimbox_a_bar"
    [ "$dimbox_a_bar" = "Point A: 100 64 100" ] \
        || fail "the dimbox End A click read '$dimbox_a_bar', expected a fresh 'Point A: 100 64 100'"
    dimbox_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_end run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then
            dimbox_moved=true; break
        fi
    done
    [ "$dimbox_moved" = true ] || fail "the player never re-entered the End for the dimbox after-click frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot aim the camera at the centre in the End void (dimbox after-click frame)"
    ctl wait 2
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the dimbox after-click frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    rm -f "$DIMBOX_AFTER_PNG"
    ctl screenshot "$DIMBOX_AFTER_PNG" >/dev/null || fail "ctl screenshot failed (dimbox after-click frame)"
    [ -s "$DIMBOX_AFTER_PNG" ] || fail "no dimbox after-click screenshot was written to $DIMBOX_AFTER_PNG"
    echo "dimbox after-click screenshot: $DIMBOX_AFTER_PNG ($(stat -c %s "$DIMBOX_AFTER_PNG") bytes)"
    dimbox_tries=0
    while [ "$dimbox_tries" -lt 6 ]; do
        dimbox_now=$(python3 "$PORT/tools/count-colours.py" "$DIMBOX_AFTER_PNG") || fail "the dimbox after-click PNG could not be parsed (pose retry)"
        dimbox_brown_now=$(field brown "$dimbox_now")
        [ "$dimbox_brown_now" -lt 40 ] && break
        dimbox_tries=$((dimbox_tries + 1))
        echo "dimbox after-click frame pose retry $dimbox_tries: brown=$dimbox_brown_now in the counted band; re-teleporting, re-aiming and recapturing"
        ctl command "execute in minecraft:the_end run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the centre in the End void (dimbox after-click pose retry)"
        ctl wait 2
        rm -f "$DIMBOX_AFTER_PNG"
        ctl screenshot "$DIMBOX_AFTER_PNG" >/dev/null || fail "ctl screenshot failed (dimbox after-click frame, pose retry)"
        [ -s "$DIMBOX_AFTER_PNG" ] || fail "no dimbox after-click screenshot was written to $DIMBOX_AFTER_PNG (pose retry)"
        echo "dimbox after-click screenshot after pose retry $dimbox_tries: $DIMBOX_AFTER_PNG ($(stat -c %s "$DIMBOX_AFTER_PNG") bytes)"
    done
    # Counterfactual twin: teleport BACK to the identical Nether
    # finished stand -- this time AFTER the intervening End A click
    # (which retagged the mirror to the End and cleared the finished
    # Nether box, the 0.2.6 click-time reset). Aim at the centre
    # WITHOUT clicking: there is nothing left to return, so CYAN must
    # be exactly 0 -- the twin of the no-click return frame above
    # (finishedreturn measured 3141 from this identical stand/aim
    # with no click in between). A redraw here is a defect (the
    # post-click return drawing again), asserted by name below. The
    # bar is read before the screenshot (pose retries do not affect
    # it): the End `Point A: 100 64 100` or empty (60-tick expiry),
    # never the finish `Distance: 7.3 ...`.
    dimbox_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_nether run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ]; then
            dimbox_moved=true; break
        fi
    done
    [ "$dimbox_moved" = true ] || fail "the player never returned to the Nether for the dimbox post-click twin frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "dimbox dimension asserted after post-click return to the Nether: $(ctl state | jq -r '.dimension // "?"')"
    ctl wait 6
    ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot aim the camera at the centre in the Nether (dimbox post-click twin frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not back in the Nether at the dimbox post-click twin frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    dimbox_twin_bar=$(action_bar)
    echo "action bar after the post-click return to the Nether and aiming at the centre without clicking (dimbox leg): $dimbox_twin_bar"
    [ "$dimbox_twin_bar" = "Point A: 100 64 100" ] || [ -z "$dimbox_twin_bar" ] \
        || fail "the dimbox post-click twin aim read '$dimbox_twin_bar', expected the End 'Point A: 100 64 100' or empty (60-tick overlay expired) -- the finish 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' would mean the cleared finished box came back"
    rm -f "$DIMBOX_TWIN_PNG"
    ctl screenshot "$DIMBOX_TWIN_PNG" >/dev/null || fail "ctl screenshot failed (dimbox post-click twin frame)"
    [ -s "$DIMBOX_TWIN_PNG" ] || fail "no dimbox post-click twin screenshot was written to $DIMBOX_TWIN_PNG"
    echo "dimbox post-click twin screenshot: $DIMBOX_TWIN_PNG ($(stat -c %s "$DIMBOX_TWIN_PNG") bytes)"
    # Bounded pose retry on the twin capture, as the return capture
    # above (re-aim + short wait, at most 6 captures; final frame
    # asserted with unchanged thresholds).
    dimbox_tries=0
    while [ "$dimbox_tries" -lt 6 ]; do
        dimbox_now=$(python3 "$PORT/tools/count-colours.py" "$DIMBOX_TWIN_PNG") || fail "the dimbox post-click twin PNG could not be parsed (pose retry)"
        dimbox_brown_now=$(field brown "$dimbox_now")
        [ "$dimbox_brown_now" -lt 40 ] && break
        dimbox_tries=$((dimbox_tries + 1))
        echo "dimbox post-click twin frame pose retry $dimbox_tries: brown=$dimbox_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the centre in the Nether (dimbox post-click twin pose retry)"
        ctl wait 4
        rm -f "$DIMBOX_TWIN_PNG"
        ctl screenshot "$DIMBOX_TWIN_PNG" >/dev/null || fail "ctl screenshot failed (dimbox post-click twin frame, pose retry)"
        [ -s "$DIMBOX_TWIN_PNG" ] || fail "no dimbox post-click twin screenshot was written to $DIMBOX_TWIN_PNG (pose retry)"
        echo "dimbox post-click twin screenshot after pose retry $dimbox_tries: $DIMBOX_TWIN_PNG ($(stat -c %s "$DIMBOX_TWIN_PNG") bytes)"
    done
    dimbox_stale_count=$(python3 "$PORT/tools/count-colours.py" "$DIMBOX_STALE_PNG") || fail "the dimbox pre-click PNG could not be parsed"
    echo "parsed dimbox pre-click frame (End, same coords, no click yet): $dimbox_stale_count"
    dimbox_stale_cyan=$(field cyan "$dimbox_stale_count")
    dimbox_after_count=$(python3 "$PORT/tools/count-colours.py" "$DIMBOX_AFTER_PNG") || fail "the dimbox after-click PNG could not be parsed"
    echo "parsed dimbox after-click frame (End, after the fresh Point A click): $dimbox_after_count"
    dimbox_after_cyan=$(field cyan "$dimbox_after_count")
    dimbox_return_count=$(python3 "$PORT/tools/count-colours.py" "$DIMBOX_RETURN_PNG") || fail "the dimbox return PNG could not be parsed"
    echo "parsed dimbox return frame (Nether again, same stand/aim, no click since the finish): $dimbox_return_count"
    dimbox_return_cyan=$(field cyan "$dimbox_return_count")
    dimbox_twin_count=$(python3 "$PORT/tools/count-colours.py" "$DIMBOX_TWIN_PNG") || fail "the dimbox post-click twin PNG could not be parsed"
    echo "parsed dimbox post-click twin frame (Nether again, same stand/aim, AFTER the intervening End A click): $dimbox_twin_count"
    dimbox_twin_cyan=$(field cyan "$dimbox_twin_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$dimreset_pre_cyan" -lt 40 ] && [ "$dimreset_cyan" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the dimreset frames still carry CYAN (preview cyan=$dimreset_pre_cyan; finished cyan=$dimreset_cyan): the counter is not measuring the draw"
        [ "$dimbox_stale_cyan" -lt 40 ] && [ "$dimbox_return_cyan" -lt 40 ] && [ "$dimbox_after_cyan" -lt 40 ] && [ "$dimbox_twin_cyan" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the dimbox frames still carry CYAN (pre-click cyan=$dimbox_stale_cyan; return cyan=$dimbox_return_cyan; after-click cyan=$dimbox_after_cyan; post-click twin cyan=$dimbox_twin_cyan): the counter is not measuring the draw"
        for fam in yellow magenta orange lime pink light_blue purple brown blue green red; do
            v=$(field "$fam" "$dimreset_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the dimreset preview frame carries $v $fam pixels (expected < 40; frame: $dimreset_pre_count)"
            v=$(field "$fam" "$dimreset_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the dimreset finished frame carries $v $fam pixels (expected < 40; frame: $dimreset_count)"
            v=$(field "$fam" "$dimbox_stale_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the dimbox pre-click frame carries $v $fam pixels (expected < 40; frame: $dimbox_stale_count)"
            v=$(field "$fam" "$dimbox_after_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the dimbox after-click frame carries $v $fam pixels (expected < 40; frame: $dimbox_after_count)"
            v=$(field "$fam" "$dimbox_return_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the dimbox return frame carries $v $fam pixels (expected < 40; frame: $dimbox_return_count)"
            v=$(field "$fam" "$dimbox_twin_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the dimbox post-click twin frame carries $v $fam pixels (expected < 40; frame: $dimbox_twin_count)"
        done
        echo "selftest observation (dimreset+dimbox): with submit_custom_geometry skipped neither dimreset frame holds CYAN (preview cyan=$dimreset_pre_cyan; finished cyan=$dimreset_cyan), the dimbox End frames hold none either (pre-click cyan=$dimbox_stale_cyan; after-click cyan=$dimbox_after_cyan), the Nether return frame holds none (return cyan=$dimbox_return_cyan), and the post-click twin frame holds none (twin cyan=$dimbox_twin_cyan), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the dimreset draw was skipped and no frame carried CYAN, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$dimreset_pre_cyan" -ge 40 ] \
        || fail "the dimreset preview frame (aim NB, no click) put only $dimreset_pre_cyan CYAN pixels on screen (expected >= 40; frame: $dimreset_pre_count) -- with only NA committed after a dimension change, the preview must be the fresh NA->NB box, not a stale-session artefact"
    [ "$dimreset_cyan" -ge 40 ] \
        || fail "the dimreset finished frame put only $dimreset_cyan CYAN pixels on screen (expected >= 40; frame: $dimreset_count)"
    for fam in yellow magenta orange lime pink light_blue purple brown blue green red; do
        v=$(field "$fam" "$dimreset_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the dimreset preview frame carries $v $fam pixels besides cyan=$dimreset_pre_cyan (expected < 40; frame: $dimreset_pre_count)"
        v=$(field "$fam" "$dimreset_count")
        [ "$v" -lt 40 ] \
            || fail "the dimreset finished frame carries $v $fam pixels besides cyan=$dimreset_cyan (expected < 40; frame: $dimreset_count)"
    done
    [ "$dimbox_stale_cyan" -lt 40 ] \
        || fail "STALE FINISHED BOX IN THE WRONG DIMENSION: the dimbox pre-click End frame (same coords -102.5,3,-94.5, dimension asserted minecraft:the_end, no click yet) carries CYAN=$dimbox_stale_cyan pixels (expected 0, < 40 asserted; the same CYAN [6,3,6] box measured $dimreset_cyan in the Nether) -- the finished Nether box still draws in the End between teleport and first click, whereas upstream renders a box only in its own dimension (MeasurementBox.java:85-86); frame: $dimbox_stale_count"
    [ "$dimbox_after_cyan" -lt 40 ] \
        || fail "the dimbox after-click End frame carries CYAN=$dimbox_after_cyan pixels (expected 0, < 40 asserted) after the fresh Point A click -- the stale finished box came back; frame: $dimbox_after_count"
    [ "$dimbox_return_cyan" -ge 40 ] \
        || fail "FINISHED BOX DID NOT RETURN: the dimbox return frame (Nether again, dimension asserted minecraft:the_nether, same stand -102.5,3,-94.5 aimed at the centre [-102.0,2.5,-102.0], no click since the finish, bar '$dimbox_return_bar') put only $dimbox_return_cyan CYAN pixels on screen (expected >= 40, comparable to the same-run dimreset finished control cyan=$dimreset_cyan from the identical stand/aim; frame: $dimbox_return_count) -- the finished box was lost on the round trip, not merely draw-gated"
    [ "$dimbox_twin_cyan" -eq 0 ] \
        || fail "FINISHED BOX REDREW AFTER THE INTERVENING CLICK: the dimbox post-click twin frame (Nether again, dimension asserted minecraft:the_nether, same stand -102.5,3,-94.5 aimed at the centre [-102.0,2.5,-102.0], AFTER the End A click retagged/cleared it, no click on this return aim, bar '$dimbox_twin_bar') carries CYAN=$dimbox_twin_cyan pixels (expected exactly 0; the no-click return from this identical stand measured $dimbox_return_cyan this run and 3141 in the finishedreturn slice; frame: $dimbox_twin_count) -- the cleared finished box came back after the click"
    for fam in yellow magenta orange lime pink light_blue purple brown blue green red; do
        v=$(field "$fam" "$dimbox_stale_count")
        [ "$v" -lt 40 ] \
            || fail "the dimbox pre-click frame carries $v $fam pixels besides cyan=$dimbox_stale_cyan (expected < 40; frame: $dimbox_stale_count)"
        v=$(field "$fam" "$dimbox_after_count")
        [ "$v" -lt 40 ] \
            || fail "the dimbox after-click frame carries $v $fam pixels besides cyan=$dimbox_after_cyan (expected < 40; frame: $dimbox_after_count)"
        v=$(field "$fam" "$dimbox_return_count")
        [ "$v" -lt 40 ] \
            || fail "the dimbox return frame carries $v $fam pixels besides cyan=$dimbox_return_cyan (expected < 40; frame: $dimbox_return_count)"
        v=$(field "$fam" "$dimbox_twin_count")
        [ "$v" -lt 40 ] \
            || fail "the dimbox post-click twin frame carries $v $fam pixels besides cyan=$dimbox_twin_cyan (expected < 40; frame: $dimbox_twin_count)"
    done
    echo "DIMBOX: the finished Nether box does not draw in the End at the same coords before any click (pre-click CYAN=$dimbox_stale_cyan, expected 0) nor after the fresh End A click ('$dimbox_a_bar'; after-click CYAN=$dimbox_after_cyan), every other saturated family < 40 in both End frames; on return to the Nether before that click (dimension asserted the_nether, same stand/aim, no click since the finish, bar '$dimbox_return_bar') CYAN is $dimbox_return_cyan (>= 40, comparable to the dimreset finished control $dimreset_cyan) -- the gate is draw-only for finished boxes too; and on the post-click return to the identical stand (dimension asserted the_nether, same aim, NO click on the return, bar '$dimbox_twin_bar') CYAN is $dimbox_twin_cyan (exactly 0; contrast the no-click return $dimbox_return_cyan this run / 3141 in finishedreturn from the identical stand) -- the intervening End click cleared it, so it does not come back"
    echo "DIMRESET: clicking NA with only the End A committed read a fresh '$dimreset_a_bar' (no clear, not the stale 289.8 Distance); aiming at NB without clicking previewed CYAN ($dimreset_pre_cyan pixels) with the bar still only '$dimreset_pre_bar'; clicking NB finished it ('$dimreset_bar') and the box [6,3,6] carries CYAN again ($dimreset_cyan pixels), every other saturated family < 40"
    # Restore the only-A state the nether leg expects. The dimbox End A
    # click above already did the session half: a click in another
    # dimension clears both sessions (0.2.6) and starts the fresh End A,
    # so the finished Nether box is gone from both halves and only the
    # End A (100,64,100) is committed -- exactly the interim state the
    # nether leg sneak-clears. All that remains is removing NA/NB in the
    # Nether (no tape click there: one would clear the End A again).
    ctl command "execute in minecraft:the_nether run tp @s -100.5 2 -100.5" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_nether run setblock -105 3 -105 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_nether run setblock -100 1 -100 minecraft:air" >/dev/null
    ctl wait 4
    echo "dimreset/dimbox restore: NA/NB removed in the Nether; the dimbox End A click ('$dimbox_a_bar') already restarted point A in the End, restoring exactly the only-A state the nether leg expects"
fi

# ---------------------------------------------------------------------------
# First box drawn in the Nether (CONFIGURED=2 only): every proven box so
# far is End or Overworld, so client section sync and dimension rendering
# for a measured box in `minecraft:the_nether` are unproven. NA
# (-100,1,-100) is committed first (`Point A: -100 1 -100`), then NB
# (-105,3,-105) is aimed at without clicking (preview), then clicked to
# finish: extent [-105,1,-105]..[-99,4,-99] (`box_extent`,
# `src/runtime.rs:727-734`: min / max+1 per axis), centre
# [-102.0,2.5,-102.0], lengths [6,3,6]. Seed re-derived independently at
# dispatch (Python `struct` packing, `var/migration/nether-seed.py`,
# reproducing all twelve known pins before it was trusted):
# `0x80714ebd07703359`, % 16 = 9 -> CYAN (`Dye::ALL[9]`,
# `src/runtime.rs:323-340`); the harness stops (fails) if the measured
# dye differs. Distance sqrt(25+4+25) = 7.348... -> `7.3`. Labels
# `6`/`3`/`6`. Own sealed Nether arena (`fill` stone floor -111..-94 at
# y=0, air 1..7 above, stone shell: walls at x/z -112 and -93, ceiling
# at y=8 -- the allnegative shell transposed +61 Y, sealing out the
# Nether's lava/fire hazards), `setblock` NA/NB + read-backs polled
# after teleporting onto the floor -- `ctl block` reports the client's
# synced sections, and the dimension is asserted from `ctl state`
# before anything is built. Preview aims at NB from a level stone
# stand due south (stone at (-105,1,-101), tp -104.5,2,-100.5, eye
# ~3.6 vs NB centre 3.5 -- looking north, the proven brown-free level
# aim transposed from the allnegative leg); the NA/NB clicks use the
# proven 1.5-south stands; the finished frame uses the proven level
# south stand relative to this centre (-102.5,3,-94.5 aimed at
# [-102.0,2.5,-102.0]). Both captures carry the bounded pose retry
# (re-aim + short wait, <=6 captures, final frame asserted with
# unchanged thresholds; the preview's bar is read before its
# screenshot). This leg runs third under CONFIGURED=2 so its SELFTEST
# exit is its own verdict; afterwards the finished box is
# sneak-cleared, NB/NA removed and point A (100,64,100) restarted in
# the End, restoring exactly the only-A state the allnegative leg
# below expects. (Its PNG variables are NETHER_*: never reuse another
# leg's variable names -- the faraway collision lesson.)
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    NETHER_PREVIEW_PNG=${NETHER_PREVIEW_PNG:-$EVIDENCE/box-nether-preview.png}
    NETHER_PNG=${NETHER_PNG:-$EVIDENCE/box-nether-finished.png}
    echo "== first Nether RANDOM leg: own sealed Nether arena (fill floor -111..-94 at y=0, air 1..7, stone shell); stone NA (-100,1,-100) and NB (-105,3,-105); sneak-clear the interim A, commit NA first (Point A: -100 1 -100), aim at NB without clicking (preview CYAN), read the bar, then click NB to finish (Distance 7.3, X: 5, Y: 2, Z: 5) =="
    # Enter the Nether first and assert the dimension from `ctl state`:
    # `ctl block` reads the player's current dimension, and the arena
    # must be built (and read back) in the Nether, not the End.
    nether_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_nether run tp @s -100.5 10 -100.5" >/dev/null
        ctl wait 10
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ]; then
            nether_moved=true; break
        fi
    done
    [ "$nether_moved" = true ] || fail "the player never entered the Nether for the nether leg (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "nether leg dimension asserted after entry: $(ctl state | jq -r '.dimension // "?"')"
    nether_found=false
    for _ in $(seq 1 120); do
        ctl wait 2 >/dev/null
        if [ "$(ctl block -100 0 -100 | jq -r '.loaded // false')" = true ]; then
            nether_found=true
            break
        fi
    done
    [ "$nether_found" = true ] || fail "the nether arena chunk never loaded"
    ctl command "execute in minecraft:the_nether run fill -111 0 -111 -94 0 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -111 1 -111 -94 7 -94 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_nether run setblock -100 1 -100 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run setblock -105 3 -105 minecraft:stone" >/dev/null
    # Seal the arena in a stone shell so Nether lava/fire outside
    # cannot flow into the cavity (the allnegative lesson: an unsealed
    # cavity here measured brown=21860 from a lava lake).
    ctl command "execute in minecraft:the_nether run fill -111 0 -112 -94 8 -112 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -111 0 -93 -94 8 -93 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -112 0 -111 -112 8 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -93 0 -111 -93 8 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run fill -112 8 -112 -93 8 -93 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_nether run kill @e[type=!player]" >/dev/null
    ctl wait 6
    # Teleport onto the built floor now, so the client's y=0 section
    # syncs before the read-back poll (the negative-Y lesson).
    ctl command "execute in minecraft:the_nether run tp @s -100.5 2 -100.5" >/dev/null
    ctl wait 4
    echo "nether leg dimension asserted at read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_nether" ] \
        || fail "the player is not in the Nether at the nether-leg read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    nether_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 3 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 0 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            nether_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$nether_ok" = true ] || fail "the nether arena blocks never read back as stone (NA=$(ctl block -100 1 -100 | jq -r '.block'), NB=$(ctl block -105 3 -105 | jq -r '.block'), floor=$(ctl block -102 0 -102 | jq -r '.block'))"
    echo "nether arena read-backs: NA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block'), NB (-105,3,-105)=$(ctl block -105 3 -105 | jq -r '.block'), floor (-102,0,-102)=$(ctl block -102 0 -102 | jq -r '.block')"
    # Sneak-clear the interim unfinished A committed above.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (nether-leg clear)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (nether-leg clear)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    nether_cleared=$(action_bar)
    echo "action bar after sneak-clearing the interim A (nether leg): $nether_cleared"
    [ "$nether_cleared" = "Measurement cleared" ] || fail "the nether-leg clear read '$nether_cleared', expected 'Measurement cleared'"
    # Commit NA first: proven 1.5-south stand against NA's south face.
    ctl command "execute in minecraft:the_nether run tp @s -99.5 1 -98.5" >/dev/null
    ctl wait 2
    ctl interact -100 1 -100 south >/dev/null || fail "cannot click block NA (nether leg, first point)"
    ctl wait 3
    nether_a_bar=$(action_bar)
    echo "action bar after committing NA first (nether leg): $nether_a_bar"
    [ "$nether_a_bar" = "Point A: -100 1 -100" ] \
        || fail "the nether leg read '$nether_a_bar' after committing NA, expected 'Point A: -100 1 -100'"
    # Preview frame: level stone stand due south of NB, within reach of
    # its centre, no click. Looking north is the proven brown-free aim.
    ctl command "execute in minecraft:the_nether run setblock -105 1 -101 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_nether run tp @s -104.5 2 -100.5" >/dev/null
    ctl wait 2
    ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot aim the crosshair at NB (nether preview frame)"
    ctl wait 4
    nether_json=$(ctl looking-at 2>/dev/null)
    nether_pos=$(printf '%s\n' "$nether_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    nether_looking=$(printf '%s\n' "$nether_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "nether preview frame camera looking at: $nether_looking (pos $nether_pos)"
    [ "$nether_pos" = "[-105,3,-105]" ] \
        || fail "the nether preview frame's crosshair is on pos '$nether_pos' ($nether_looking), expected [-105,3,-105] (block NB)"
    nether_pre_bar=$(action_bar)
    echo "action bar after aiming at NB without clicking (nether leg): $nether_pre_bar"
    [ "$nether_pre_bar" = "Point A: -100 1 -100" ] \
        || fail "the nether leg read '$nether_pre_bar' after aiming at NB, expected only 'Point A: -100 1 -100' (no click may commit anything)"
    rm -f "$NETHER_PREVIEW_PNG"
    ctl screenshot "$NETHER_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (nether preview frame)"
    [ -s "$NETHER_PREVIEW_PNG" ] || fail "no nether preview screenshot was written to $NETHER_PREVIEW_PNG"
    echo "nether preview screenshot: $NETHER_PREVIEW_PNG ($(stat -c %s "$NETHER_PREVIEW_PNG") bytes)"
    # Bounded pose retry (the ceiling slice's lesson): the held tape's bob
    # pose can put its brown handle in the counted band on one capture.
    # Re-aim and recapture, at most 6 times; the final frame is asserted
    # below with unchanged thresholds. The bar was already read above, so
    # the retries do not affect its window.
    nether_tries=0
    while [ "$nether_tries" -lt 6 ]; do
        nether_now=$(python3 "$PORT/tools/count-colours.py" "$NETHER_PREVIEW_PNG") || fail "the nether preview PNG could not be parsed (pose retry)"
        nether_brown_now=$(field brown "$nether_now")
        [ "$nether_brown_now" -lt 40 ] && break
        nether_tries=$((nether_tries + 1))
        echo "nether preview frame pose retry $nether_tries: brown=$nether_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 3.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at NB (nether preview pose retry)"
        ctl wait 4
        rm -f "$NETHER_PREVIEW_PNG"
        ctl screenshot "$NETHER_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (nether preview frame, pose retry)"
        [ -s "$NETHER_PREVIEW_PNG" ] || fail "no nether preview screenshot was written to $NETHER_PREVIEW_PNG (pose retry)"
        echo "nether preview screenshot after pose retry $nether_tries: $NETHER_PREVIEW_PNG ($(stat -c %s "$NETHER_PREVIEW_PNG") bytes)"
    done
    ctl command "execute in minecraft:the_nether run setblock -105 1 -101 minecraft:air" >/dev/null
    ctl wait 2
    # Click NB to finish: proven 1.5-south stand against NB's south face.
    ctl command "execute in minecraft:the_nether run tp @s -104.5 1 -103.5" >/dev/null
    ctl wait 2
    ctl interact -105 3 -105 south >/dev/null || fail "cannot click block NB (nether leg, finish)"
    ctl wait 3
    nether_bar=$(action_bar)
    echo "action bar after clicking NB to finish (nether leg): $nether_bar"
    [ "$nether_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the nether click read '$nether_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)'"
    # Finished frame: proven level south stand, aimed at the centre.
    ctl command "execute in minecraft:the_nether run tp @s -102.5 3 -94.5" >/dev/null
    ctl wait 6
    ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot aim the camera at the nether diagonal box (finished frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$NETHER_PNG"
    ctl screenshot "$NETHER_PNG" >/dev/null || fail "ctl screenshot failed (nether finished frame)"
    [ -s "$NETHER_PNG" ] || fail "no nether finished screenshot was written to $NETHER_PNG"
    echo "nether finished screenshot: $NETHER_PNG ($(stat -c %s "$NETHER_PNG") bytes)"
    # Bounded pose retry on the finished capture, as above.
    nether_tries=0
    while [ "$nether_tries" -lt 6 ]; do
        nether_now=$(python3 "$PORT/tools/count-colours.py" "$NETHER_PNG") || fail "the nether finished PNG could not be parsed (pose retry)"
        nether_brown_now=$(field brown "$nether_now")
        [ "$nether_brown_now" -lt 40 ] && break
        nether_tries=$((nether_tries + 1))
        echo "nether finished frame pose retry $nether_tries: brown=$nether_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 2.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the nether diagonal box (pose retry)"
        ctl wait 4
        rm -f "$NETHER_PNG"
        ctl screenshot "$NETHER_PNG" >/dev/null || fail "ctl screenshot failed (nether finished frame, pose retry)"
        [ -s "$NETHER_PNG" ] || fail "no nether finished screenshot was written to $NETHER_PNG (pose retry)"
        echo "nether finished screenshot after pose retry $nether_tries: $NETHER_PNG ($(stat -c %s "$NETHER_PNG") bytes)"
    done
    nether_pre_count=$(python3 "$PORT/tools/count-colours.py" "$NETHER_PREVIEW_PNG") || fail "the nether preview PNG could not be parsed"
    echo "parsed nether preview frame (aim NB, no click): $nether_pre_count"
    nether_pre_cyan=$(field cyan "$nether_pre_count")
    nether_count=$(python3 "$PORT/tools/count-colours.py" "$NETHER_PNG") || fail "the nether finished PNG could not be parsed"
    echo "parsed nether finished frame (clicked NB): $nether_count"
    nether_cyan=$(field cyan "$nether_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$nether_pre_cyan" -lt 40 ] && [ "$nether_cyan" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the nether frames still carry CYAN (preview cyan=$nether_pre_cyan; finished cyan=$nether_cyan): the counter is not measuring the draw"
        for fam in yellow magenta orange lime pink light_blue purple brown blue green red; do
            v=$(field "$fam" "$nether_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the nether preview frame carries $v $fam pixels (expected < 40; frame: $nether_pre_count)"
            v=$(field "$fam" "$nether_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the nether finished frame carries $v $fam pixels (expected < 40; frame: $nether_count)"
        done
        echo "selftest observation (nether): with submit_custom_geometry skipped neither frame holds CYAN (preview cyan=$nether_pre_cyan; finished cyan=$nether_cyan), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the nether draw was skipped and no frame carried CYAN, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$nether_pre_cyan" -ge 40 ] \
        || fail "the nether preview frame (aim NB, no click) put only $nether_pre_cyan CYAN pixels on screen (expected >= 40; frame: $nether_pre_count)"
    [ "$nether_cyan" -ge 40 ] \
        || fail "the nether finished frame put only $nether_cyan CYAN pixels on screen (expected >= 40; frame: $nether_count)"
    for fam in yellow magenta orange lime pink light_blue purple brown blue green red; do
        v=$(field "$fam" "$nether_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the nether preview frame carries $v $fam pixels besides cyan=$nether_pre_cyan (expected < 40; frame: $nether_pre_count)"
        v=$(field "$fam" "$nether_count")
        [ "$v" -lt 40 ] \
            || fail "the nether finished frame carries $v $fam pixels besides cyan=$nether_cyan (expected < 40; frame: $nether_count)"
    done
    echo "NETHER RANDOM: preview aimed at NB carries CYAN ($nether_pre_cyan pixels) with the bar still only '$nether_pre_bar'; clicking NB finished it ('$nether_bar') and the first Nether box [6,3,6] carries CYAN again ($nether_cyan pixels), every other saturated family < 40"
    # Restore the only-A state the allnegative leg expects:
    # sneak-clear the finished nether box (clicking its start NA),
    # remove NB/NA, restart point A (fresh bar window).
    ctl command "execute in minecraft:the_nether run tp @s -99.5 1 -98.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (nether restore)"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot sneak-click block NA (nether restore)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    nether2_cleared=$(action_bar)
    echo "action bar after the sneak click (nether restore): $nether2_cleared"
    [ "$nether2_cleared" = "Measurement cleared" ] || fail "the nether restore read '$nether2_cleared', expected 'Measurement cleared'"
    ctl command "execute in minecraft:the_nether run setblock -105 3 -105 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_nether run setblock -100 1 -100 minecraft:air" >/dev/null
    ctl wait 4
    cli_click 100 100
    nether_restored=$(action_bar)
    echo "action bar after restarting point A (nether restore): $nether_restored"
    [ "$nether_restored" = "Point A: 100 64 100" ] || fail "the nether restore point A read '$nether_restored', expected 'Point A: 100 64 100'"
fi

# ---------------------------------------------------------------------------
# All-three-components-negative centre diagonal box (CONFIGURED=2 only):
# every proven box has had at most two centre components negative at once
# (negative-quadrant [-102.0, 65.5, -102.0], negative-Y [103.0, -58.5,
# 103.0], negative large-magnitude [-10002.0, 65.5, -10002.0] below), so
# `DrawBox::seed` (`src/runtime.rs:626-648`: FNV-1a over the centre
# components' and lengths' bytes finished with Murmur3 `fmix64`;
# `LineColour::Random` indexes `Dye::ALL` by `seed % 16`,
# `src/runtime.rs:436`; `ALL[14] = Red`) over a centre with all three sign
# bits set is unproven in game. YA (-100,-60,-100) is committed first
# (`Point A: -100 -60 -100`), then YB (-105,-58,-105) is aimed at without
# clicking (preview), then clicked to finish: extent
# [-105,-60,-105]..[-99,-57,-99] (`box_extent`, `src/runtime.rs:727-734`:
# min / max+1 per axis), centre [-102.0,-58.5,-102.0], lengths [6,3,6] --
# in the **Overworld** (the End's `min_y` is 0 at this pin, the negative-Y
# slice's lesson). Seed re-derived independently at dispatch (Python
# `struct` packing, `var/migration/allnegative-seed.py`, reproducing all
# eleven known pins before it was trusted): `0xa6ba06446c7a1f2e`,
# % 16 = 14 -> RED. Distance sqrt(25+4+25) = 7.348... -> `7.3`. Labels
# `6`/`3`/`6`. Own Overworld arena (`fill` stone floor -111..-94 at y=-61,
# air -60..-54 above; `setblock` YA/YB + read-backs polled after
# teleporting onto the floor -- `ctl block` reports the client's synced
# sections, the negative-Y lesson), sealed in a stone shell (walls at
# x/z -112 and -93, ceiling at y=-53, built with the arena) -- attempt 1
# measured a lava lake east of this XZ flowing into the unsealed cavity
# (brown=21860, 99% on the frame's right side, with red already the derived
# 1688; attempt kept in `var/migration/allnegative-attempt1/`). Preview aims at YB from a level stone
# stand due south (stone at (-105,-60,-101), tp -104.5,-59,-100.5, eye
# ~-57.4 vs YB centre -57.5 -- looking north, the proven brown-free level
# aim transposed from the negative-quadrant leg); the YA/YB clicks use the
# proven 1.5-south stands; the finished frame uses the proven level south
# stand relative to this centre (-102.5,-58,-94.5 aimed at
# [-102.0,-58.5,-102.0]). Both captures carry the bounded pose retry
# (re-aim + short wait, <=6 captures, final frame asserted with unchanged
# thresholds; the preview's bar is read before its screenshot). This leg
# runs fourth under CONFIGURED=2 so its SELFTEST exit is its own verdict.
# The overworldpreview matrix (this slice) is inserted after the
# preview frame above and BEFORE the YB finish click below: the
# preview frame just captured is the control (only YA committed, aim
# at YB with no click, bar only `Point A: -100 -60 -100`); then, with
# NO click, teleport to the End at the same XZ on a built End floor
# (the overworldfinished deviation: the End's min_y is 0, so the
# literal y=-60 stand cannot exist there) and aim at the actual YB
# centre [-105,-57.5,-105] (RED/cyan exactly 0 expected); teleport
# BACK to the Overworld preview stand with no click and aim at YB
# (RED >= 40 comparable expected); then the matrix's only intervening
# click, in the End at EMA (-100,1,-100) for a fresh `Point A:`,
# back to the Overworld preview stand and aim at YB with no click
# (RED exactly 0 expected). Sequencing vs the finish, stated: the
# twin End click retags/clears the Overworld unfinished YA session
# on both halves (`apply_click`), so the finished leg's unfinished
# state is restored explicitly by re-committing YA in the Overworld
# (fresh `Point A: -100 -60 -100` asserted) before clicking YB to
# finish as below; expected counts are stated in the echo below
# before playing.
# The overworldfinished matrix (previous slice) is then inserted after the
# finished frame and BEFORE the restore below removes YA/YB: the
# endfinishedreturn/endfinishedtwin pattern mirrored into this
# Overworld arena with the RED family (control RED >= 40, End away
# exactly 0, Overworld return RED >= 40, twin re-entry RED exactly 0;
# expected counts stated in the echo below before playing, no click
# except the twin intervention). Afterwards the post-twin session is
# restore-clicked in the Overworld (its sneak pop reads
# `No measurement to clear`, asserted -- the twin's End click already
# retagged/cleared the finished box, and this click-time dimension
# change clears the End-tagged unfinished A before the pop), YB/YA and
# the End away platform are removed and point A (100,64,100) is
# restarted in the End, restoring exactly the only-A state the
# negative large-magnitude leg below expects. (Its PNG variables are
# ALLNEGATIVE_*, OVERWORLDFIN_* and OVERWORLDPREVIEW_*: never reuse
# another leg's variable names -- the faraway collision lesson.)
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    ALLNEGATIVE_PREVIEW_PNG=${ALLNEGATIVE_PREVIEW_PNG:-$EVIDENCE/box-allnegative-preview.png}
    ALLNEGATIVE_PNG=${ALLNEGATIVE_PNG:-$EVIDENCE/box-allnegative-finished.png}
    OVERWORLDFIN_CONTROL_PNG=${OVERWORLDFIN_CONTROL_PNG:-$EVIDENCE/box-overworldfinished-control.png}
    OVERWORLDFIN_END_PNG=${OVERWORLDFIN_END_PNG:-$EVIDENCE/box-overworldfinished-end.png}
    OVERWORLDFIN_RETURN_PNG=${OVERWORLDFIN_RETURN_PNG:-$EVIDENCE/box-overworldfinished-return.png}
    OVERWORLDFIN_TWIN_PNG=${OVERWORLDFIN_TWIN_PNG:-$EVIDENCE/box-overworldfinished-twin.png}
    OVERWORLDPREVIEW_END_PNG=${OVERWORLDPREVIEW_END_PNG:-$EVIDENCE/box-overworldpreview-end.png}
    OVERWORLDPREVIEW_RETURN_PNG=${OVERWORLDPREVIEW_RETURN_PNG:-$EVIDENCE/box-overworldpreview-return.png}
    OVERWORLDPREVIEW_TWIN_PNG=${OVERWORLDPREVIEW_TWIN_PNG:-$EVIDENCE/box-overworldpreview-twin.png}
    echo "== all-three-negative centre RANDOM leg: own Overworld arena (fill floor -111..-94 at y=-61, air -60..-54); stone YA (-100,-60,-100) and YB (-105,-58,-105); sneak-clear the interim A, commit YA first (Point A: -100 -60 -100), aim at YB without clicking (preview RED), read the bar, then click YB to finish (Distance 7.3, X: 5, Y: 2, Z: 5); then the overworldfinished matrix BEFORE any restore removal (expected counts stated before playing: Overworld finished control from the (-102.5,-60,-94.5) stand aimed at the centre [-102.0,-58.5,-102.0], NO click: RED >= 40 same run; End away at the same XZ on a built End floor (dimension asserted minecraft:the_end -- the End min_y is 0, so the literal y=-60 stand cannot exist there; stand/EMA stones read back in the End before the aim), aim at the actual centre WITHOUT clicking: RED and cyan exactly 0, every other saturated family 0; Overworld return (dimension asserted minecraft:overworld, YA/YB read back before the aim), aim centre WITHOUT clicking: RED >= 40 comparable to the control; then ONLY the twin intervention clicks, in the End at EMA (-100,1,-100) for a fresh 'Point A: -100 1 -100', back to the Overworld stand (YA/YB read back before the aim), aim centre WITHOUT clicking: RED exactly 0, every other saturated family 0); then the overworldpreview matrix BEFORE the YB finish click (expected counts stated before playing: the preview frame above is the control -- only YA committed, aim YB without clicking, bar only 'Point A: -100 -60 -100': RED >= 40; End away at the same XZ on a built End floor (dimension asserted minecraft:the_end, EMA/stand/floor read back before the aim), aim at the actual YB centre [-105,-57.5,-105] WITHOUT clicking: RED and cyan exactly 0, every other saturated family 0; Overworld return to the preview stand (dimension asserted minecraft:overworld, YA/YB read back before the aim), aim YB WITHOUT clicking: RED >= 40 comparable to the control; then ONLY the twin intervention clicks, in the End at EMA for a fresh 'Point A: -100 1 -100', back to the Overworld preview stand (YA/YB read back before the aim), aim YB WITHOUT clicking: RED exactly 0, every other saturated family 0; the twin click retags/clears the unfinished YA session, so YA is explicitly re-committed in the Overworld (fresh 'Point A: -100 -60 -100') to restore the finished leg's state before clicking YB to finish as below) =="
    # Enter the Overworld above the arena XZ first: `ctl block` reads the
    # player's current dimension (the negative-Y slice's lesson).
    ctl command "execute in minecraft:overworld run tp @s -100.5 80 -100.5" >/dev/null
    ctl wait 10
    allneg_found=false
    for _ in $(seq 1 120); do
        ctl wait 2 >/dev/null
        if [ "$(ctl block -100 -61 -100 | jq -r '.loaded // false')" = true ]; then
            allneg_found=true
            break
        fi
    done
    [ "$allneg_found" = true ] || fail "the allnegative arena chunk never loaded"
    ctl command "execute in minecraft:overworld run fill -111 -61 -111 -94 -61 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run fill -111 -60 -111 -94 -54 -94 minecraft:air" >/dev/null
    ctl command "execute in minecraft:overworld run setblock -100 -60 -100 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run setblock -105 -58 -105 minecraft:stone" >/dev/null
    # Seal the arena in a stone shell so the lava lake east of this XZ
    # cannot flow into the cavity or its warm light tint the frame
    # (attempt 1: brown=21860 on the frame's right side).
    ctl command "execute in minecraft:overworld run fill -111 -61 -112 -94 -53 -112 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run fill -111 -61 -93 -94 -53 -93 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run fill -112 -61 -111 -112 -53 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run fill -93 -61 -111 -93 -53 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run fill -112 -53 -112 -93 -53 -93 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run kill @e[type=!player]" >/dev/null
    ctl command "execute in minecraft:overworld run time set 6000" >/dev/null
    ctl wait 6
    # Teleport onto the built floor now, so the client's y=-61 section
    # syncs before the read-back poll (the negative-Y lesson).
    ctl command "execute in minecraft:overworld run tp @s -100.5 -59 -100.5" >/dev/null
    ctl wait 4
    allneg_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 -60 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 -58 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 -61 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            allneg_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$allneg_ok" = true ] || fail "the allnegative arena blocks never read back as stone (YA=$(ctl block -100 -60 -100 | jq -r '.block'), YB=$(ctl block -105 -58 -105 | jq -r '.block'), floor=$(ctl block -102 -61 -102 | jq -r '.block'))"
    echo "allnegative arena read-backs: YA (-100,-60,-100)=$(ctl block -100 -60 -100 | jq -r '.block'), YB (-105,-58,-105)=$(ctl block -105 -58 -105 | jq -r '.block'), floor (-102,-61,-102)=$(ctl block -102 -61 -102 | jq -r '.block')"
    # Sneak-clear the interim unfinished A committed above.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (allnegative-leg clear)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (allnegative-leg clear)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    allneg_cleared=$(action_bar)
    echo "action bar after sneak-clearing the interim A (allnegative leg): $allneg_cleared"
    [ "$allneg_cleared" = "Measurement cleared" ] || fail "the allnegative-leg clear read '$allneg_cleared', expected 'Measurement cleared'"
    # Commit YA first: proven 1.5-south stand against YA's south face.
    ctl command "execute in minecraft:overworld run tp @s -99.5 -60 -98.5" >/dev/null
    ctl wait 2
    ctl interact -100 -60 -100 south >/dev/null || fail "cannot click block YA (allnegative leg, first point)"
    ctl wait 3
    allneg_a_bar=$(action_bar)
    echo "action bar after committing YA first (allnegative leg): $allneg_a_bar"
    [ "$allneg_a_bar" = "Point A: -100 -60 -100" ] \
        || fail "the allnegative leg read '$allneg_a_bar' after committing YA, expected 'Point A: -100 -60 -100'"
    # Preview frame: level stone stand due south of YB, within reach of
    # its centre, no click. Looking north is the proven brown-free aim.
    ctl command "execute in minecraft:overworld run setblock -105 -60 -101 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:overworld run tp @s -104.5 -59 -100.5" >/dev/null
    ctl wait 2
    ctl look-at -104.5 -57.5 -104.5 >/dev/null || fail "cannot aim the crosshair at YB (allnegative preview frame)"
    ctl wait 4
    allneg_json=$(ctl looking-at 2>/dev/null)
    allneg_pos=$(printf '%s\n' "$allneg_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    allneg_looking=$(printf '%s\n' "$allneg_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "allnegative preview frame camera looking at: $allneg_looking (pos $allneg_pos)"
    [ "$allneg_pos" = "[-105,-58,-105]" ] \
        || fail "the allnegative preview frame's crosshair is on pos '$allneg_pos' ($allneg_looking), expected [-105,-58,-105] (block YB)"
    allneg_pre_bar=$(action_bar)
    echo "action bar after aiming at YB without clicking (allnegative leg): $allneg_pre_bar"
    [ "$allneg_pre_bar" = "Point A: -100 -60 -100" ] \
        || fail "the allnegative leg read '$allneg_pre_bar' after aiming at YB, expected only 'Point A: -100 -60 -100' (no click may commit anything)"
    rm -f "$ALLNEGATIVE_PREVIEW_PNG"
    ctl screenshot "$ALLNEGATIVE_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (allnegative preview frame)"
    [ -s "$ALLNEGATIVE_PREVIEW_PNG" ] || fail "no allnegative preview screenshot was written to $ALLNEGATIVE_PREVIEW_PNG"
    echo "allnegative preview screenshot: $ALLNEGATIVE_PREVIEW_PNG ($(stat -c %s "$ALLNEGATIVE_PREVIEW_PNG") bytes)"
    # Bounded pose retry (the ceiling slice's lesson): the held tape's bob
    # pose can put its brown handle in the counted band on one capture.
    # Re-aim and recapture, at most 6 times; the final frame is asserted
    # below with unchanged thresholds. The bar was already read above, so
    # the retries do not affect its window.
    allneg_tries=0
    while [ "$allneg_tries" -lt 6 ]; do
        allneg_now=$(python3 "$PORT/tools/count-colours.py" "$ALLNEGATIVE_PREVIEW_PNG") || fail "the allnegative preview PNG could not be parsed (pose retry)"
        allneg_brown_now=$(field brown "$allneg_now")
        [ "$allneg_brown_now" -lt 40 ] && break
        allneg_tries=$((allneg_tries + 1))
        echo "allnegative preview frame pose retry $allneg_tries: brown=$allneg_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 -57.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at YB (allnegative preview pose retry)"
        ctl wait 4
        rm -f "$ALLNEGATIVE_PREVIEW_PNG"
        ctl screenshot "$ALLNEGATIVE_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (allnegative preview frame, pose retry)"
        [ -s "$ALLNEGATIVE_PREVIEW_PNG" ] || fail "no allnegative preview screenshot was written to $ALLNEGATIVE_PREVIEW_PNG (pose retry)"
        echo "allnegative preview screenshot after pose retry $allneg_tries: $ALLNEGATIVE_PREVIEW_PNG ($(stat -c %s "$ALLNEGATIVE_PREVIEW_PNG") bytes)"
    done
    # Overworldpreview matrix (this slice): the preview frame just
    # captured above is the control (only YA committed, aim YB, no
    # click, bar only `Point A: -100 -60 -100`, asserted there). What
    # follows has NO click on any aim: End away at the same XZ on a
    # built End floor aimed at the actual YB centre (RED/cyan exactly
    # 0 expected; the overworldfinished deviation -- the literal
    # y=-60 stand cannot exist in the End, min_y 0, and ThroughWalls
    # plus the past-48-blocks far width keep an ungated box drawing
    # from ~61 blocks above, so the 0 stays fail-capable); Overworld
    # return to this preview stand (RED >= 40 comparable expected);
    # the twin intervention, the ONLY click in this matrix, in the
    # End at EMA; then the twin Overworld frame (RED exactly 0).
    # Sequencing vs the finish, stated: the twin End click retags/
    # clears the Overworld unfinished YA session on both halves
    # (`apply_click`), so after the twin frame YA is explicitly
    # re-committed in the Overworld (fresh `Point A:` asserted) to
    # restore exactly the unfinished state the YB finish click below
    # expects; the preview stand stone is still standing throughout
    # (the removal below runs after this block, as before).
    # --- End away frame: same XZ on a built End floor, NO click ---
    owprev_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_end run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then
            owprev_moved=true; break
        fi
    done
    [ "$owprev_moved" = true ] || fail "the player never entered the End for the overworldpreview away aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "overworldpreview dimension asserted after End entry: $(ctl state | jq -r '.dimension // "?"')"
    ctl command "execute in minecraft:the_end run fill -111 0 -111 -94 0 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run fill -111 1 -111 -94 7 -94 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -100 1 -100 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run kill @e[type=!player]" >/dev/null
    ctl wait 6
    ctl command "execute in minecraft:the_end run tp @s -102.5 2 -94.5" >/dev/null
    ctl wait 4
    echo "overworldpreview dimension asserted at End read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the overworldpreview End read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owprev_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -103 0 -95 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 0 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            owprev_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$owprev_ok" = true ] || fail "the overworldpreview End blocks never read back as stone (EMA=$(ctl block -100 1 -100 | jq -r '.block'), stand=$(ctl block -103 0 -95 | jq -r '.block'), floor=$(ctl block -102 0 -102 | jq -r '.block')) -- stones must be read back in the End before the away aim"
    echo "overworldpreview End read-backs (before aim): EMA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block'), stand (-103,0,-95)=$(ctl block -103 0 -95 | jq -r '.block'), floor (-102,0,-102)=$(ctl block -102 0 -102 | jq -r '.block')"
    ctl look-at -105 -57.5 -105 >/dev/null || fail "cannot aim the camera at the actual YB centre in the End (overworldpreview away aim)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the overworldpreview away aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owprev_end_bar=$(action_bar)
    echo "action bar after aiming at the actual YB centre in the End without clicking (overworldpreview away): $owprev_end_bar"
    [ "$owprev_end_bar" = "Point A: -100 -60 -100" ] || [ -z "$owprev_end_bar" ] \
        || fail "the overworldpreview End away aim read '$owprev_end_bar', expected the preview 'Point A: -100 -60 -100' or empty (60-tick overlay expired) -- never a Distance (a click committed something)"
    rm -f "$OVERWORLDPREVIEW_END_PNG"
    ctl screenshot "$OVERWORLDPREVIEW_END_PNG" >/dev/null || fail "ctl screenshot failed (overworldpreview End away frame)"
    [ -s "$OVERWORLDPREVIEW_END_PNG" ] || fail "no overworldpreview End away screenshot was written to $OVERWORLDPREVIEW_END_PNG"
    echo "overworldpreview End away screenshot: $OVERWORLDPREVIEW_END_PNG ($(stat -c %s "$OVERWORLDPREVIEW_END_PNG") bytes)"
    owprev_tries=0
    while [ "$owprev_tries" -lt 6 ]; do
        owprev_now=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDPREVIEW_END_PNG") || fail "the overworldpreview End away PNG could not be parsed (pose retry)"
        owprev_brown_now=$(field brown "$owprev_now")
        [ "$owprev_brown_now" -lt 40 ] && break
        owprev_tries=$((owprev_tries + 1))
        echo "overworldpreview End away frame pose retry $owprev_tries: brown=$owprev_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -105 -57.5 -105 >/dev/null || fail "cannot re-aim the camera at the actual YB centre in the End (overworldpreview away pose retry)"
        ctl wait 4
        rm -f "$OVERWORLDPREVIEW_END_PNG"
        ctl screenshot "$OVERWORLDPREVIEW_END_PNG" >/dev/null || fail "ctl screenshot failed (overworldpreview End away frame, pose retry)"
        [ -s "$OVERWORLDPREVIEW_END_PNG" ] || fail "no overworldpreview End away screenshot was written to $OVERWORLDPREVIEW_END_PNG (pose retry)"
        echo "overworldpreview End away screenshot after pose retry $owprev_tries: $OVERWORLDPREVIEW_END_PNG ($(stat -c %s "$OVERWORLDPREVIEW_END_PNG") bytes)"
    done
    # --- Overworld return frame: BACK to the preview stand, NO click ---
    owprev_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:overworld run tp @s -104.5 -59 -100.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ]; then
            owprev_moved=true; break
        fi
    done
    [ "$owprev_moved" = true ] || fail "the player never returned to the Overworld for the overworldpreview return aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "overworldpreview dimension asserted after Overworld re-entry for the return aim: $(ctl state | jq -r '.dimension // "?"')"
    ctl wait 4
    echo "overworldpreview dimension asserted at return read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ] \
        || fail "the player is not in the Overworld at the overworldpreview return read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owprev_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 -60 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 -58 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 -61 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            owprev_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$owprev_ok" = true ] || fail "the overworldpreview return blocks never read back as stone (YA=$(ctl block -100 -60 -100 | jq -r '.block'), YB=$(ctl block -105 -58 -105 | jq -r '.block'), floor=$(ctl block -102 -61 -102 | jq -r '.block')) -- stones must be read back in the Overworld before the return aim"
    echo "overworldpreview return read-backs (before aim): YA (-100,-60,-100)=$(ctl block -100 -60 -100 | jq -r '.block'), YB (-105,-58,-105)=$(ctl block -105 -58 -105 | jq -r '.block'), floor (-102,-61,-102)=$(ctl block -102 -61 -102 | jq -r '.block')"
    ctl look-at -104.5 -57.5 -104.5 >/dev/null || fail "cannot aim the crosshair at YB in the Overworld (overworldpreview return aim)"
    ctl wait 4
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ] \
        || fail "the player is not in the Overworld at the overworldpreview return aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owprev_json=$(ctl looking-at 2>/dev/null)
    owprev_pos=$(printf '%s\n' "$owprev_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    owprev_looking=$(printf '%s\n' "$owprev_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "overworldpreview return frame camera looking at: $owprev_looking (pos $owprev_pos)"
    [ "$owprev_pos" = "[-105,-58,-105]" ] \
        || fail "the overworldpreview return frame's crosshair is on pos '$owprev_pos' ($owprev_looking), expected [-105,-58,-105] (block YB)"
    owprev_return_bar=$(action_bar)
    echo "action bar after Overworld re-entry and aiming at YB without clicking (overworldpreview return): $owprev_return_bar"
    [ "$owprev_return_bar" = "Point A: -100 -60 -100" ] || [ -z "$owprev_return_bar" ] \
        || fail "the overworldpreview return aim read '$owprev_return_bar', expected the preview 'Point A: -100 -60 -100' or empty (60-tick overlay expired) -- never a Distance (a click committed something on the return aim)"
    rm -f "$OVERWORLDPREVIEW_RETURN_PNG"
    ctl screenshot "$OVERWORLDPREVIEW_RETURN_PNG" >/dev/null || fail "ctl screenshot failed (overworldpreview return frame)"
    [ -s "$OVERWORLDPREVIEW_RETURN_PNG" ] || fail "no overworldpreview return screenshot was written to $OVERWORLDPREVIEW_RETURN_PNG"
    echo "overworldpreview return screenshot: $OVERWORLDPREVIEW_RETURN_PNG ($(stat -c %s "$OVERWORLDPREVIEW_RETURN_PNG") bytes)"
    owprev_tries=0
    while [ "$owprev_tries" -lt 6 ]; do
        owprev_now=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDPREVIEW_RETURN_PNG") || fail "the overworldpreview return PNG could not be parsed (pose retry)"
        owprev_brown_now=$(field brown "$owprev_now")
        [ "$owprev_brown_now" -lt 40 ] && break
        owprev_tries=$((owprev_tries + 1))
        echo "overworldpreview return frame pose retry $owprev_tries: brown=$owprev_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 -57.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at YB in the Overworld (overworldpreview return pose retry)"
        ctl wait 4
        rm -f "$OVERWORLDPREVIEW_RETURN_PNG"
        ctl screenshot "$OVERWORLDPREVIEW_RETURN_PNG" >/dev/null || fail "ctl screenshot failed (overworldpreview return frame, pose retry)"
        [ -s "$OVERWORLDPREVIEW_RETURN_PNG" ] || fail "no overworldpreview return screenshot was written to $OVERWORLDPREVIEW_RETURN_PNG (pose retry)"
        echo "overworldpreview return screenshot after pose retry $owprev_tries: $OVERWORLDPREVIEW_RETURN_PNG ($(stat -c %s "$OVERWORLDPREVIEW_RETURN_PNG") bytes)"
    done
    # --- twin intervention: the ONLY click in this matrix, in the End ---
    owprev_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_end run tp @s -99.5 1 -98.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then
            owprev_moved=true; break
        fi
    done
    [ "$owprev_moved" = true ] || fail "the player never entered the End for the overworldpreview twin click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "overworldpreview dimension asserted before the twin End click: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End before the overworldpreview twin click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owprev_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ]; then
            owprev_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$owprev_ok" = true ] || fail "the End EMA stone never read back as stone before the overworldpreview twin click (EMA=$(ctl block -100 1 -100 | jq -r '.block')) -- the twin click must land on the End stone at (-100,1,-100), the End-mirror of YA's XZ (the literal YA coords y=-60 cannot exist in the End, min_y 0)"
    echo "overworldpreview End EMA stone read-back before the twin click: EMA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block')"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot click block EMA in the End (overworldpreview leg, twin intervening click)"
    ctl wait 3
    owprev_twin_click_bar=$(action_bar)
    echo "action bar after clicking EMA in the End (overworldpreview twin intervening click): $owprev_twin_click_bar"
    [ "$owprev_twin_click_bar" = "Point A: -100 1 -100" ] \
        || fail "the overworldpreview twin End click read '$owprev_twin_click_bar', expected a fresh 'Point A: -100 1 -100' in the End (the click-time dimension reset retagging the Overworld-tagged unfinished preview session; a stale unfinished session would not read a fresh point)"
    # --- twin frame: BACK to the Overworld preview stand, NO click ---
    owprev_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:overworld run tp @s -104.5 -59 -100.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ]; then
            owprev_moved=true; break
        fi
    done
    [ "$owprev_moved" = true ] || fail "the player never re-entered the Overworld for the overworldpreview twin aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "overworldpreview dimension asserted after Overworld re-entry for the twin aim: $(ctl state | jq -r '.dimension // "?"')"
    ctl wait 4
    echo "overworldpreview dimension asserted at twin read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ] \
        || fail "the player is not in the Overworld at the overworldpreview twin read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owprev_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 -60 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 -58 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 -61 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            owprev_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$owprev_ok" = true ] || fail "the overworldpreview twin blocks never read back as stone (YA=$(ctl block -100 -60 -100 | jq -r '.block'), YB=$(ctl block -105 -58 -105 | jq -r '.block'), floor=$(ctl block -102 -61 -102 | jq -r '.block')) -- stones must be read back in the Overworld before the twin aim"
    echo "overworldpreview twin read-backs (before aim): YA (-100,-60,-100)=$(ctl block -100 -60 -100 | jq -r '.block'), YB (-105,-58,-105)=$(ctl block -105 -58 -105 | jq -r '.block'), floor (-102,-61,-102)=$(ctl block -102 -61 -102 | jq -r '.block')"
    ctl look-at -104.5 -57.5 -104.5 >/dev/null || fail "cannot aim the crosshair at YB in the Overworld (overworldpreview twin aim)"
    ctl wait 4
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ] \
        || fail "the player is not in the Overworld at the overworldpreview twin aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owprev_json=$(ctl looking-at 2>/dev/null)
    owprev_pos=$(printf '%s\n' "$owprev_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    owprev_looking=$(printf '%s\n' "$owprev_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "overworldpreview twin frame camera looking at: $owprev_looking (pos $owprev_pos)"
    [ "$owprev_pos" = "[-105,-58,-105]" ] \
        || fail "the overworldpreview twin frame's crosshair is on pos '$owprev_pos' ($owprev_looking), expected [-105,-58,-105] (block YB)"
    owprev_twin_bar=$(action_bar)
    echo "action bar after Overworld re-entry and aiming at YB without clicking (overworldpreview twin): $owprev_twin_bar"
    [ "$owprev_twin_bar" = "Point A: -100 1 -100" ] || [ -z "$owprev_twin_bar" ] \
        || fail "the overworldpreview twin aim read '$owprev_twin_bar', expected the End 'Point A: -100 1 -100' or empty (60-tick overlay expired) -- never the preview 'Point A: -100 -60 -100' or a Distance (a click committed something on the twin aim)"
    rm -f "$OVERWORLDPREVIEW_TWIN_PNG"
    ctl screenshot "$OVERWORLDPREVIEW_TWIN_PNG" >/dev/null || fail "ctl screenshot failed (overworldpreview twin frame)"
    [ -s "$OVERWORLDPREVIEW_TWIN_PNG" ] || fail "no overworldpreview twin screenshot was written to $OVERWORLDPREVIEW_TWIN_PNG"
    echo "overworldpreview twin screenshot: $OVERWORLDPREVIEW_TWIN_PNG ($(stat -c %s "$OVERWORLDPREVIEW_TWIN_PNG") bytes)"
    owprev_tries=0
    while [ "$owprev_tries" -lt 6 ]; do
        owprev_now=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDPREVIEW_TWIN_PNG") || fail "the overworldpreview twin PNG could not be parsed (pose retry)"
        owprev_brown_now=$(field brown "$owprev_now")
        [ "$owprev_brown_now" -lt 40 ] && break
        owprev_tries=$((owprev_tries + 1))
        echo "overworldpreview twin frame pose retry $owprev_tries: brown=$owprev_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -104.5 -57.5 -104.5 >/dev/null || fail "cannot re-aim the crosshair at YB in the Overworld (overworldpreview twin pose retry)"
        ctl wait 4
        rm -f "$OVERWORLDPREVIEW_TWIN_PNG"
        ctl screenshot "$OVERWORLDPREVIEW_TWIN_PNG" >/dev/null || fail "ctl screenshot failed (overworldpreview twin frame, pose retry)"
        [ -s "$OVERWORLDPREVIEW_TWIN_PNG" ] || fail "no overworldpreview twin screenshot was written to $OVERWORLDPREVIEW_TWIN_PNG (pose retry)"
        echo "overworldpreview twin screenshot after pose retry $owprev_tries: $OVERWORLDPREVIEW_TWIN_PNG ($(stat -c %s "$OVERWORLDPREVIEW_TWIN_PNG") bytes)"
    done
    # Restore the finished leg's unfinished state, explicitly: the
    # twin End click retagged/cleared the Overworld unfinished YA
    # session on both halves, so re-commit YA in the Overworld (this
    # click-time dimension change clears the End-tagged unfinished
    # EMA before starting clean, fresh bar asserted) -- then the
    # YB finish click below runs exactly as before this matrix.
    ctl command "execute in minecraft:overworld run tp @s -99.5 -60 -98.5" >/dev/null
    ctl wait 2
    ctl interact -100 -60 -100 south >/dev/null || fail "cannot re-click block YA in the Overworld (overworldpreview restore-for-finish)"
    ctl wait 3
    owprev_restore_bar=$(action_bar)
    echo "action bar after re-committing YA in the Overworld to restore the finished leg's state (overworldpreview restore-for-finish): $owprev_restore_bar"
    [ "$owprev_restore_bar" = "Point A: -100 -60 -100" ] \
        || fail "the overworldpreview restore-for-finish re-commit read '$owprev_restore_bar', expected a fresh 'Point A: -100 -60 -100' in the Overworld (the click-time dimension change clearing the twin's End-tagged unfinished EMA session; without this restored unfinished YA the YB click below cannot finish as before)"
    ctl command "execute in minecraft:overworld run setblock -105 -60 -101 minecraft:air" >/dev/null
    ctl wait 2
    # Click YB to finish: proven 1.5-south stand against YB's south face.
    ctl command "execute in minecraft:overworld run tp @s -104.5 -60 -103.5" >/dev/null
    ctl wait 2
    ctl interact -105 -58 -105 south >/dev/null || fail "cannot click block YB (allnegative leg, finish)"
    ctl wait 3
    allneg_bar=$(action_bar)
    echo "action bar after clicking YB to finish (allnegative leg): $allneg_bar"
    [ "$allneg_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the allnegative click read '$allneg_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)'"
    # Finished frame: proven level south stand, aimed at the centre.
    ctl command "execute in minecraft:overworld run tp @s -102.5 -58 -94.5" >/dev/null
    ctl wait 6
    ctl look-at -102.0 -58.5 -102.0 >/dev/null || fail "cannot aim the camera at the allnegative diagonal box (finished frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$ALLNEGATIVE_PNG"
    ctl screenshot "$ALLNEGATIVE_PNG" >/dev/null || fail "ctl screenshot failed (allnegative finished frame)"
    [ -s "$ALLNEGATIVE_PNG" ] || fail "no allnegative finished screenshot was written to $ALLNEGATIVE_PNG"
    echo "allnegative finished screenshot: $ALLNEGATIVE_PNG ($(stat -c %s "$ALLNEGATIVE_PNG") bytes)"
    # Bounded pose retry on the finished capture, as above.
    allneg_tries=0
    while [ "$allneg_tries" -lt 6 ]; do
        allneg_now=$(python3 "$PORT/tools/count-colours.py" "$ALLNEGATIVE_PNG") || fail "the allnegative finished PNG could not be parsed (pose retry)"
        allneg_brown_now=$(field brown "$allneg_now")
        [ "$allneg_brown_now" -lt 40 ] && break
        allneg_tries=$((allneg_tries + 1))
        echo "allnegative finished frame pose retry $allneg_tries: brown=$allneg_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 -58.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the allnegative diagonal box (pose retry)"
        ctl wait 4
        rm -f "$ALLNEGATIVE_PNG"
        ctl screenshot "$ALLNEGATIVE_PNG" >/dev/null || fail "ctl screenshot failed (allnegative finished frame, pose retry)"
        [ -s "$ALLNEGATIVE_PNG" ] || fail "no allnegative finished screenshot was written to $ALLNEGATIVE_PNG (pose retry)"
        echo "allnegative finished screenshot after pose retry $allneg_tries: $ALLNEGATIVE_PNG ($(stat -c %s "$ALLNEGATIVE_PNG") bytes)"
    done
    allneg_pre_count=$(python3 "$PORT/tools/count-colours.py" "$ALLNEGATIVE_PREVIEW_PNG") || fail "the allnegative preview PNG could not be parsed"
    echo "parsed allnegative preview frame (aim YB, no click): $allneg_pre_count"
    allneg_pre_red=$(field red "$allneg_pre_count")
    allneg_count=$(python3 "$PORT/tools/count-colours.py" "$ALLNEGATIVE_PNG") || fail "the allnegative finished PNG could not be parsed"
    echo "parsed allnegative finished frame (clicked YB): $allneg_count"
    allneg_red=$(field red "$allneg_count")
    owprev_end_count=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDPREVIEW_END_PNG") || fail "the overworldpreview End away PNG could not be parsed"
    echo "parsed overworldpreview End away frame (End at the same XZ on a built floor, aim at the actual YB centre, no click on the aim): $owprev_end_count"
    owprev_end_red=$(field red "$owprev_end_count")
    owprev_end_cyan=$(field cyan "$owprev_end_count")
    owprev_return_count=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDPREVIEW_RETURN_PNG") || fail "the overworldpreview return PNG could not be parsed"
    echo "parsed overworldpreview return frame (Overworld re-entry to the preview stand, Overworld-tagged unfinished YA->YB preview kept across the End sojourn, aim YB, no click on the re-entry aim): $owprev_return_count"
    owprev_return_red=$(field red "$owprev_return_count")
    owprev_twin_count=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDPREVIEW_TWIN_PNG") || fail "the overworldpreview twin PNG could not be parsed"
    echo "parsed overworldpreview twin frame (Overworld re-entry after the intervening End click at EMA, aim YB, no click on the re-entry aim): $owprev_twin_count"
    owprev_twin_red=$(field red "$owprev_twin_count")
    # Overworldfinished matrix (this slice): the endfinishedreturn /
    # endfinishedtwin pattern mirrored into this Overworld arena with
    # the RED family. Expected counts were stated in the echo above
    # before playing. Sequencing vs restore, stated: the whole matrix
    # runs BEFORE the restore below removes YA/YB, so YA/YB are read
    # back before every Overworld aim; the twin's intervening End
    # click is sequenced AFTER the no-click return frame, so the
    # return contrast stands earlier in the same run. No click on the
    # control/away/return aims -- the twin End click is the only click
    # in this matrix. End deviation, stated: the End's min_y is 0 at
    # this pin (dimension_type.rs:227), so the literal Overworld stand
    # y=-60 cannot exist in the End (the negative-Y slice measured
    # setblocks below 0 not holding); the away frame stands at the
    # SAME XZ on a built End floor (y=0) and aims at the ACTUAL centre
    # [-102.0,-58.5,-102.0], so an ungated box would still draw there
    # (ThroughWalls; past 48 blocks the width-10 far width applies)
    # and RED exactly 0 in the End stays fail-capable.
    # --- control frame (the finished frame just above, re-read) ---
    echo "overworldfinished dimension asserted at control read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ] \
        || fail "the player is not in the Overworld at the overworldfinished control read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owfin_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 -60 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 -58 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 -61 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            owfin_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$owfin_ok" = true ] || fail "the overworldfinished control blocks never read back as stone (YA=$(ctl block -100 -60 -100 | jq -r '.block'), YB=$(ctl block -105 -58 -105 | jq -r '.block'), floor=$(ctl block -102 -61 -102 | jq -r '.block')) -- stones must be read back in the Overworld before the control aim"
    echo "overworldfinished control read-backs (before aim): YA (-100,-60,-100)=$(ctl block -100 -60 -100 | jq -r '.block'), YB (-105,-58,-105)=$(ctl block -105 -58 -105 | jq -r '.block'), floor (-102,-61,-102)=$(ctl block -102 -61 -102 | jq -r '.block')"
    ctl look-at -102.0 -58.5 -102.0 >/dev/null || fail "cannot aim the camera at the box centre (overworldfinished control frame)"
    ctl wait 4
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ] \
        || fail "the player is not in the Overworld at the overworldfinished control frame (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owfin_control_bar=$(action_bar)
    echo "action bar after aiming at the centre in the Overworld control without clicking (overworldfinished): $owfin_control_bar"
    [ "$owfin_control_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] || [ -z "$owfin_control_bar" ] \
        || fail "the overworldfinished control aim read '$owfin_control_bar', expected the finish 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' or empty (60-tick overlay expired) -- never a fresh point (a click committed something)"
    rm -f "$OVERWORLDFIN_CONTROL_PNG"
    ctl screenshot "$OVERWORLDFIN_CONTROL_PNG" >/dev/null || fail "ctl screenshot failed (overworldfinished control frame)"
    [ -s "$OVERWORLDFIN_CONTROL_PNG" ] || fail "no overworldfinished control screenshot was written to $OVERWORLDFIN_CONTROL_PNG"
    echo "overworldfinished control screenshot: $OVERWORLDFIN_CONTROL_PNG ($(stat -c %s "$OVERWORLDFIN_CONTROL_PNG") bytes)"
    owfin_tries=0
    while [ "$owfin_tries" -lt 6 ]; do
        owfin_now=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDFIN_CONTROL_PNG") || fail "the overworldfinished control PNG could not be parsed (pose retry)"
        owfin_brown_now=$(field brown "$owfin_now")
        [ "$owfin_brown_now" -lt 40 ] && break
        owfin_tries=$((owfin_tries + 1))
        echo "overworldfinished control frame pose retry $owfin_tries: brown=$owfin_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 -58.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the box centre (overworldfinished control pose retry)"
        ctl wait 4
        rm -f "$OVERWORLDFIN_CONTROL_PNG"
        ctl screenshot "$OVERWORLDFIN_CONTROL_PNG" >/dev/null || fail "ctl screenshot failed (overworldfinished control frame, pose retry)"
        [ -s "$OVERWORLDFIN_CONTROL_PNG" ] || fail "no overworldfinished control screenshot was written to $OVERWORLDFIN_CONTROL_PNG (pose retry)"
        echo "overworldfinished control screenshot after pose retry $owfin_tries: $OVERWORLDFIN_CONTROL_PNG ($(stat -c %s "$OVERWORLDFIN_CONTROL_PNG") bytes)"
    done
    # --- End away frame: same XZ on a built End floor, NO click ---
    owfin_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:the_end run tp @s -102.5 3 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ]; then
            owfin_moved=true; break
        fi
    done
    [ "$owfin_moved" = true ] || fail "the player never entered the End for the overworldfinished away aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "overworldfinished dimension asserted after End entry: $(ctl state | jq -r '.dimension // "?"')"
    ctl command "execute in minecraft:the_end run fill -111 0 -111 -94 0 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run fill -111 1 -111 -94 7 -94 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -100 1 -100 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run kill @e[type=!player]" >/dev/null
    ctl wait 6
    ctl command "execute in minecraft:the_end run tp @s -102.5 2 -94.5" >/dev/null
    ctl wait 4
    echo "overworldfinished dimension asserted at End read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the overworldfinished End read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owfin_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -103 0 -95 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 0 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            owfin_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$owfin_ok" = true ] || fail "the overworldfinished End blocks never read back as stone (EMA=$(ctl block -100 1 -100 | jq -r '.block'), stand=$(ctl block -103 0 -95 | jq -r '.block'), floor=$(ctl block -102 0 -102 | jq -r '.block')) -- stones must be read back in the End before the away aim"
    echo "overworldfinished End read-backs (before aim): EMA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block'), stand (-103,0,-95)=$(ctl block -103 0 -95 | jq -r '.block'), floor (-102,0,-102)=$(ctl block -102 0 -102 | jq -r '.block')"
    ctl look-at -102.0 -58.5 -102.0 >/dev/null || fail "cannot aim the camera at the centre in the End (overworldfinished away aim)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End at the overworldfinished away aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owfin_end_bar=$(action_bar)
    echo "action bar after aiming at the centre in the End without clicking (overworldfinished away): $owfin_end_bar"
    [ "$owfin_end_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] || [ -z "$owfin_end_bar" ] \
        || fail "the overworldfinished End away aim read '$owfin_end_bar', expected the finish 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' or empty (60-tick overlay expired) -- never a fresh point (a click committed something)"
    rm -f "$OVERWORLDFIN_END_PNG"
    ctl screenshot "$OVERWORLDFIN_END_PNG" >/dev/null || fail "ctl screenshot failed (overworldfinished End away frame)"
    [ -s "$OVERWORLDFIN_END_PNG" ] || fail "no overworldfinished End away screenshot was written to $OVERWORLDFIN_END_PNG"
    echo "overworldfinished End away screenshot: $OVERWORLDFIN_END_PNG ($(stat -c %s "$OVERWORLDFIN_END_PNG") bytes)"
    owfin_tries=0
    while [ "$owfin_tries" -lt 6 ]; do
        owfin_now=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDFIN_END_PNG") || fail "the overworldfinished End away PNG could not be parsed (pose retry)"
        owfin_brown_now=$(field brown "$owfin_now")
        [ "$owfin_brown_now" -lt 40 ] && break
        owfin_tries=$((owfin_tries + 1))
        echo "overworldfinished End away frame pose retry $owfin_tries: brown=$owfin_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 -58.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the centre in the End (overworldfinished away pose retry)"
        ctl wait 4
        rm -f "$OVERWORLDFIN_END_PNG"
        ctl screenshot "$OVERWORLDFIN_END_PNG" >/dev/null || fail "ctl screenshot failed (overworldfinished End away frame, pose retry)"
        [ -s "$OVERWORLDFIN_END_PNG" ] || fail "no overworldfinished End away screenshot was written to $OVERWORLDFIN_END_PNG (pose retry)"
        echo "overworldfinished End away screenshot after pose retry $owfin_tries: $OVERWORLDFIN_END_PNG ($(stat -c %s "$OVERWORLDFIN_END_PNG") bytes)"
    done
    # --- Overworld return frame: BACK to the identical stand, NO click ---
    owfin_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:overworld run tp @s -102.5 -58 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ]; then
            owfin_moved=true; break
        fi
    done
    [ "$owfin_moved" = true ] || fail "the player never returned to the Overworld for the overworldfinished return aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "overworldfinished dimension asserted after Overworld re-entry for the return aim: $(ctl state | jq -r '.dimension // "?"')"
    ctl wait 4
    echo "overworldfinished dimension asserted at return read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ] \
        || fail "the player is not in the Overworld at the overworldfinished return read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owfin_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 -60 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 -58 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 -61 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            owfin_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$owfin_ok" = true ] || fail "the overworldfinished return blocks never read back as stone (YA=$(ctl block -100 -60 -100 | jq -r '.block'), YB=$(ctl block -105 -58 -105 | jq -r '.block'), floor=$(ctl block -102 -61 -102 | jq -r '.block')) -- stones must be read back in the Overworld before the return aim"
    echo "overworldfinished return read-backs (before aim): YA (-100,-60,-100)=$(ctl block -100 -60 -100 | jq -r '.block'), YB (-105,-58,-105)=$(ctl block -105 -58 -105 | jq -r '.block'), floor (-102,-61,-102)=$(ctl block -102 -61 -102 | jq -r '.block')"
    ctl look-at -102.0 -58.5 -102.0 >/dev/null || fail "cannot aim the camera at the centre in the Overworld (overworldfinished return aim)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ] \
        || fail "the player is not in the Overworld at the overworldfinished return aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owfin_return_bar=$(action_bar)
    echo "action bar after Overworld re-entry and aiming at the centre without clicking (overworldfinished return): $owfin_return_bar"
    [ "$owfin_return_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] || [ -z "$owfin_return_bar" ] \
        || fail "the overworldfinished return aim read '$owfin_return_bar', expected the finish 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' or empty (60-tick overlay expired) -- never a fresh point (a click committed something on the return aim)"
    rm -f "$OVERWORLDFIN_RETURN_PNG"
    ctl screenshot "$OVERWORLDFIN_RETURN_PNG" >/dev/null || fail "ctl screenshot failed (overworldfinished return frame)"
    [ -s "$OVERWORLDFIN_RETURN_PNG" ] || fail "no overworldfinished return screenshot was written to $OVERWORLDFIN_RETURN_PNG"
    echo "overworldfinished return screenshot: $OVERWORLDFIN_RETURN_PNG ($(stat -c %s "$OVERWORLDFIN_RETURN_PNG") bytes)"
    owfin_tries=0
    while [ "$owfin_tries" -lt 6 ]; do
        owfin_now=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDFIN_RETURN_PNG") || fail "the overworldfinished return PNG could not be parsed (pose retry)"
        owfin_brown_now=$(field brown "$owfin_now")
        [ "$owfin_brown_now" -lt 40 ] && break
        owfin_tries=$((owfin_tries + 1))
        echo "overworldfinished return frame pose retry $owfin_tries: brown=$owfin_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 -58.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the centre in the Overworld (overworldfinished return pose retry)"
        ctl wait 4
        rm -f "$OVERWORLDFIN_RETURN_PNG"
        ctl screenshot "$OVERWORLDFIN_RETURN_PNG" >/dev/null || fail "ctl screenshot failed (overworldfinished return frame, pose retry)"
        [ -s "$OVERWORLDFIN_RETURN_PNG" ] || fail "no overworldfinished return screenshot was written to $OVERWORLDFIN_RETURN_PNG (pose retry)"
        echo "overworldfinished return screenshot after pose retry $owfin_tries: $OVERWORLDFIN_RETURN_PNG ($(stat -c %s "$OVERWORLDFIN_RETURN_PNG") bytes)"
    done
    # --- twin intervention: the ONLY click in this matrix, in the End ---
    ctl command "execute in minecraft:the_end run tp @s -99.5 1 -98.5" >/dev/null
    ctl wait 2
    echo "overworldfinished dimension asserted before the twin End click: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:the_end" ] \
        || fail "the player is not in the End before the overworldfinished twin click (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owfin_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 1 -100 | jq -r '.block')" = "minecraft:stone" ]; then
            owfin_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$owfin_ok" = true ] || fail "the End EMA stone never read back as stone before the overworldfinished twin click (EMA=$(ctl block -100 1 -100 | jq -r '.block')) -- the twin click must land on the End stone at (-100,1,-100), the End-mirror of YA's XZ (the literal YA coords y=-60 cannot exist in the End, min_y 0)"
    echo "overworldfinished End EMA stone read-back before the twin click: EMA (-100,1,-100)=$(ctl block -100 1 -100 | jq -r '.block')"
    ctl interact -100 1 -100 south >/dev/null || fail "cannot click block EMA in the End (overworldfinished leg, twin intervening click)"
    ctl wait 3
    owfin_twin_click_bar=$(action_bar)
    echo "action bar after clicking EMA in the End (overworldfinished twin intervening click): $owfin_twin_click_bar"
    [ "$owfin_twin_click_bar" = "Point A: -100 1 -100" ] \
        || fail "the overworldfinished twin End click read '$owfin_twin_click_bar', expected a fresh 'Point A: -100 1 -100' in the End (the click-time dimension reset retagging the Overworld-tagged finished session; a stale finished session would not read a fresh point)"
    # --- twin re-entry frame: BACK to the identical Overworld stand, NO click ---
    owfin_moved=false
    for _ in $(seq 1 15); do
        ctl command "execute in minecraft:overworld run tp @s -102.5 -58 -94.5" >/dev/null
        ctl wait 2
        if [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ]; then
            owfin_moved=true; break
        fi
    done
    [ "$owfin_moved" = true ] || fail "the player never re-entered the Overworld for the overworldfinished twin aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    echo "overworldfinished dimension asserted after Overworld re-entry for the twin aim: $(ctl state | jq -r '.dimension // "?"')"
    ctl wait 4
    echo "overworldfinished dimension asserted at twin re-entry read-backs: $(ctl state | jq -r '.dimension // "?"')"
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ] \
        || fail "the player is not in the Overworld at the overworldfinished twin re-entry read-backs (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owfin_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 -60 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 -58 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 -61 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            owfin_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$owfin_ok" = true ] || fail "the overworldfinished twin re-entry blocks never read back as stone (YA=$(ctl block -100 -60 -100 | jq -r '.block'), YB=$(ctl block -105 -58 -105 | jq -r '.block'), floor=$(ctl block -102 -61 -102 | jq -r '.block')) -- stones must be read back in the Overworld before the twin aim"
    echo "overworldfinished twin re-entry read-backs (before aim): YA (-100,-60,-100)=$(ctl block -100 -60 -100 | jq -r '.block'), YB (-105,-58,-105)=$(ctl block -105 -58 -105 | jq -r '.block'), floor (-102,-61,-102)=$(ctl block -102 -61 -102 | jq -r '.block')"
    ctl look-at -102.0 -58.5 -102.0 >/dev/null || fail "cannot aim the camera at the centre in the Overworld (overworldfinished twin aim)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    [ "$(ctl state | jq -r '.dimension // "?"')" = "minecraft:overworld" ] \
        || fail "the player is not in the Overworld at the overworldfinished twin aim (dimension $(ctl state | jq -r '.dimension // "?"'))"
    owfin_twin_bar=$(action_bar)
    echo "action bar after Overworld re-entry and aiming at the centre without clicking (overworldfinished twin): $owfin_twin_bar"
    [ "$owfin_twin_bar" = "Point A: -100 1 -100" ] || [ -z "$owfin_twin_bar" ] \
        || fail "the overworldfinished twin aim read '$owfin_twin_bar', expected the End 'Point A: -100 1 -100' or empty (60-tick overlay expired) -- never the finish 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)' (a click committed something on the twin aim)"
    rm -f "$OVERWORLDFIN_TWIN_PNG"
    ctl screenshot "$OVERWORLDFIN_TWIN_PNG" >/dev/null || fail "ctl screenshot failed (overworldfinished twin frame)"
    [ -s "$OVERWORLDFIN_TWIN_PNG" ] || fail "no overworldfinished twin screenshot was written to $OVERWORLDFIN_TWIN_PNG"
    echo "overworldfinished twin screenshot: $OVERWORLDFIN_TWIN_PNG ($(stat -c %s "$OVERWORLDFIN_TWIN_PNG") bytes)"
    owfin_tries=0
    while [ "$owfin_tries" -lt 6 ]; do
        owfin_now=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDFIN_TWIN_PNG") || fail "the overworldfinished twin PNG could not be parsed (pose retry)"
        owfin_brown_now=$(field brown "$owfin_now")
        [ "$owfin_brown_now" -lt 40 ] && break
        owfin_tries=$((owfin_tries + 1))
        echo "overworldfinished twin frame pose retry $owfin_tries: brown=$owfin_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -102.0 -58.5 -102.0 >/dev/null || fail "cannot re-aim the camera at the centre in the Overworld (overworldfinished twin pose retry)"
        ctl wait 4
        rm -f "$OVERWORLDFIN_TWIN_PNG"
        ctl screenshot "$OVERWORLDFIN_TWIN_PNG" >/dev/null || fail "ctl screenshot failed (overworldfinished twin frame, pose retry)"
        [ -s "$OVERWORLDFIN_TWIN_PNG" ] || fail "no overworldfinished twin screenshot was written to $OVERWORLDFIN_TWIN_PNG (pose retry)"
        echo "overworldfinished twin screenshot after pose retry $owfin_tries: $OVERWORLDFIN_TWIN_PNG ($(stat -c %s "$OVERWORLDFIN_TWIN_PNG") bytes)"
    done
    owfin_control_count=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDFIN_CONTROL_PNG") || fail "the overworldfinished control PNG could not be parsed"
    echo "parsed overworldfinished control frame (Overworld, finished YA->YB box, aim centre, no click): $owfin_control_count"
    owfin_control_red=$(field red "$owfin_control_count")
    owfin_end_count=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDFIN_END_PNG") || fail "the overworldfinished End away PNG could not be parsed"
    echo "parsed overworldfinished End away frame (End at the same XZ on a built floor, aim at the actual centre, no click on the aim): $owfin_end_count"
    owfin_end_red=$(field red "$owfin_end_count")
    owfin_end_cyan=$(field cyan "$owfin_end_count")
    owfin_return_count=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDFIN_RETURN_PNG") || fail "the overworldfinished return PNG could not be parsed"
    echo "parsed overworldfinished return frame (Overworld re-entry, Overworld-finished YA->YB box kept across the End sojourn, aim centre, no click on the re-entry aim): $owfin_return_count"
    owfin_return_red=$(field red "$owfin_return_count")
    owfin_twin_count=$(python3 "$PORT/tools/count-colours.py" "$OVERWORLDFIN_TWIN_PNG") || fail "the overworldfinished twin PNG could not be parsed"
    echo "parsed overworldfinished twin frame (Overworld re-entry after the intervening End click at EMA, aim centre, no click on the re-entry aim): $owfin_twin_count"
    owfin_twin_red=$(field red "$owfin_twin_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$allneg_pre_red" -lt 40 ] && [ "$allneg_red" -lt 40 ] && [ "$owfin_control_red" -lt 40 ] && [ "$owfin_end_red" -lt 40 ] && [ "$owfin_return_red" -lt 40 ] && [ "$owfin_twin_red" -lt 40 ] && [ "$owprev_end_red" -lt 40 ] && [ "$owprev_return_red" -lt 40 ] && [ "$owprev_twin_red" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the allnegative / overworldfinished / overworldpreview frames still carry RED (preview red=$allneg_pre_red; finished red=$allneg_red; overworldfinished control red=$owfin_control_red; End away red=$owfin_end_red; Overworld return red=$owfin_return_red; twin re-entry red=$owfin_twin_red; overworldpreview End away red=$owprev_end_red; overworldpreview return red=$owprev_return_red; overworldpreview twin red=$owprev_twin_red): the counter is not measuring the draw"
        for fam in yellow magenta orange lime pink light_blue purple brown blue cyan green; do
            v=$(field "$fam" "$allneg_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the allnegative preview frame carries $v $fam pixels (expected < 40; frame: $allneg_pre_count)"
            v=$(field "$fam" "$allneg_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the allnegative finished frame carries $v $fam pixels (expected < 40; frame: $allneg_count)"
            v=$(field "$fam" "$owfin_control_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the overworldfinished control frame carries $v $fam pixels (expected < 40; frame: $owfin_control_count)"
            v=$(field "$fam" "$owfin_end_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the overworldfinished End away frame carries $v $fam pixels (expected < 40; frame: $owfin_end_count)"
            v=$(field "$fam" "$owfin_return_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the overworldfinished return frame carries $v $fam pixels (expected < 40; frame: $owfin_return_count)"
            v=$(field "$fam" "$owfin_twin_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the overworldfinished twin frame carries $v $fam pixels (expected < 40; frame: $owfin_twin_count)"
            v=$(field "$fam" "$owprev_end_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the overworldpreview End away frame carries $v $fam pixels (expected < 40; frame: $owprev_end_count)"
            v=$(field "$fam" "$owprev_return_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the overworldpreview return frame carries $v $fam pixels (expected < 40; frame: $owprev_return_count)"
            v=$(field "$fam" "$owprev_twin_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the overworldpreview twin frame carries $v $fam pixels (expected < 40; frame: $owprev_twin_count)"
        done
        echo "selftest observation (allnegative + overworldfinished + overworldpreview): with submit_custom_geometry skipped no frame holds RED (preview red=$allneg_pre_red; finished red=$allneg_red; overworldfinished control red=$owfin_control_red; End away red=$owfin_end_red cyan=$owfin_end_cyan; Overworld return red=$owfin_return_red; twin re-entry red=$owfin_twin_red; overworldpreview End away red=$owprev_end_red cyan=$owprev_end_cyan; overworldpreview return red=$owprev_return_red; overworldpreview twin red=$owprev_twin_red), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the allnegative draw was skipped and no frame carried RED, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$allneg_pre_red" -ge 40 ] \
        || fail "the allnegative preview frame (aim YB, no click) put only $allneg_pre_red RED pixels on screen (expected >= 40; frame: $allneg_pre_count)"
    [ "$allneg_red" -ge 40 ] \
        || fail "the allnegative finished frame put only $allneg_red RED pixels on screen (expected >= 40; frame: $allneg_count)"
    for fam in yellow magenta orange lime pink light_blue purple brown blue cyan green; do
        v=$(field "$fam" "$allneg_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the allnegative preview frame carries $v $fam pixels besides red=$allneg_pre_red (expected < 40; frame: $allneg_pre_count)"
        v=$(field "$fam" "$allneg_count")
        [ "$v" -lt 40 ] \
            || fail "the allnegative finished frame carries $v $fam pixels besides red=$allneg_red (expected < 40; frame: $allneg_count)"
        v=$(field "$fam" "$owfin_control_count")
        [ "$v" -lt 40 ] \
            || fail "the overworldfinished control frame carries $v $fam pixels besides red=$owfin_control_red (expected < 40; frame: $owfin_control_count)"
        v=$(field "$fam" "$owfin_return_count")
        [ "$v" -lt 40 ] \
            || fail "the overworldfinished return frame carries $v $fam pixels besides red=$owfin_return_red (expected < 40; frame: $owfin_return_count)"
    done
    [ "$allneg_pre_red" -ge 40 ] \
        || fail "OVERWORLD-PREVIEW CONTROL MISSING: the overworldpreview control frame (the allnegative preview frame: dimension asserted minecraft:overworld, YA (-100,-60,-100) read back as stone and committed for '$allneg_a_bar', preview stand (-104.5,-59,-100.5) aimed at YB (-105,-58,-105), NO click on the aim, bar still only '$allneg_pre_bar') carries only RED=$allneg_pre_red pixels (expected >= 40 -- the RED [6,3,6] YA->YB preview legitimately drawn in the Overworld where YA was committed; frame: $allneg_pre_count) -- without this control the End 0 and twin 0 below prove nothing"
    [ "$owprev_end_red" -eq 0 ] && [ "$owprev_end_cyan" -eq 0 ] \
        || fail "OVERWORLD-PREVIEW DREW IN THE END: the overworldpreview End away frame (dimension asserted minecraft:the_end, End EMA/stand/floor read back as stone before the aim, same XZ stand aimed at the actual YB centre [-105,-57.5,-105], NO click on the aim, bar '$owprev_end_bar') carries RED=$owprev_end_red cyan=$owprev_end_cyan pixels (expected exactly 0 for both; the same-run Overworld preview control measured red=$allneg_pre_red from the preview stand aimed at YB) -- the Overworld-tagged unfinished preview should be gated out in the End (upstream renders a box only in its own dimension, MeasurementBox.java:85-86); frame: $owprev_end_count"
    for fam in yellow magenta orange lime pink light_blue purple blue green; do
        v=$(field "$fam" "$owprev_end_count")
        [ "$v" -eq 0 ] \
            || fail "the overworldpreview End away frame carries $v $fam pixels besides red=0 cyan=0 (expected exactly 0 for every other saturated family; frame: $owprev_end_count)"
    done
    owprev_end_brown=$(field brown "$owprev_end_count")
    [ "$owprev_end_brown" -lt 40 ] \
        || fail "the overworldpreview End away frame carries $owprev_end_brown brown pixels (held-tape pose artifact, expected < 40 as in every frame; frame: $owprev_end_count)"
    for fam in yellow magenta orange lime pink light_blue purple brown blue cyan green; do
        v=$(field "$fam" "$owprev_return_count")
        [ "$v" -lt 40 ] \
            || fail "the overworldpreview return frame carries $v $fam pixels besides red=$owprev_return_red (expected < 40; frame: $owprev_return_count)"
    done
    [ "$owprev_return_red" -ge 40 ] \
        || fail "OVERWORLD-PREVIEW DID NOT RETURN: the overworldpreview return frame (Overworld re-entry to the identical preview stand (-104.5,-59,-100.5), dimension asserted minecraft:overworld, YA/YB read back as stone before the aim, aimed at YB (-105,-58,-105), NO click on the re-entry aim, bar '$owprev_return_bar') carries RED=$owprev_return_red pixels (expected >= 40, comparable to the same-run Overworld preview control red=$allneg_pre_red from this identical stand/aim; contrast the End away frame red=$owprev_end_red=0 with no click since the YA commit ('$allneg_a_bar')) -- the Overworld-tagged unfinished session was dropped across the End sojourn, not merely draw-gated (a defect: TDD fix + bump); frame: $owprev_return_count"
    [ "$owprev_twin_red" -eq 0 ] \
        || fail "OVERWORLD-PREVIEW REDREW AFTER THE INTERVENING CLICK: the overworldpreview twin frame (Overworld re-entry to the identical preview stand (-104.5,-59,-100.5), dimension asserted minecraft:overworld, YA/YB read back as stone before the aim, aimed at YB (-105,-58,-105), NO click on the re-entry aim, bar '$owprev_twin_bar') carries RED=$owprev_twin_red pixels (expected exactly 0; contrast the same-run Overworld preview control red=$allneg_pre_red and the no-click return red=$owprev_return_red from this identical stand/aim, with the intervening End click at EMA (-100,1,-100) reading '$owprev_twin_click_bar') -- the End click should have retagged/cleared the Overworld-tagged unfinished preview, so nothing may redraw (a defect: TDD fix + bump); frame: $owprev_twin_count"
    for fam in yellow magenta orange lime pink light_blue purple blue cyan green; do
        v=$(field "$fam" "$owprev_twin_count")
        [ "$v" -eq 0 ] \
            || fail "the overworldpreview twin frame carries $v $fam pixels besides red=0 (expected exactly 0 for every other saturated family; frame: $owprev_twin_count)"
    done
    owprev_twin_brown=$(field brown "$owprev_twin_count")
    [ "$owprev_twin_brown" -lt 40 ] \
        || fail "the overworldpreview twin frame carries $owprev_twin_brown brown pixels (held-tape pose artifact, expected < 40 as in every frame; frame: $owprev_twin_count)"
    [ "$owfin_control_red" -ge 40 ] \
        || fail "OVERWORLD-FINISHED CONTROL MISSING: the overworldfinished control frame (dimension asserted minecraft:overworld, YA (-100,-60,-100)/YB (-105,-58,-105) read back as stone before the aim, stand (-102.5,-60,-94.5) aimed at the centre [-102.0,-58.5,-102.0], NO click on the aim, bar '$owfin_control_bar') carries only RED=$owfin_control_red pixels (expected >= 40 -- the identical RED [6,3,6] YA->YB box legitimately drawn in the Overworld where it was finished, as the allnegative finished frame measured red=$allneg_red from this identical stand; frame: $owfin_control_count) -- without this control the End 0 and twin 0 below prove nothing"
    [ "$owfin_end_red" -eq 0 ] && [ "$owfin_end_cyan" -eq 0 ] \
        || fail "OVERWORLD-FINISHED BOX DREW IN THE END: the overworldfinished End away frame (dimension asserted minecraft:the_end, End EMA/stand/floor read back as stone before the aim, same XZ stand aimed at the actual centre [-102.0,-58.5,-102.0], NO click on the aim, bar '$owfin_end_bar') carries RED=$owfin_end_red cyan=$owfin_end_cyan pixels (expected exactly 0 for both; the same-run Overworld finished control measured red=$owfin_control_red from the identical centre aim) -- the Overworld-tagged finished box should be gated out in the End (upstream renders a box only in its own dimension, MeasurementBox.java:85-86); frame: $owfin_end_count"
    for fam in yellow magenta orange lime pink light_blue purple blue green; do
        v=$(field "$fam" "$owfin_end_count")
        [ "$v" -eq 0 ] \
            || fail "the overworldfinished End away frame carries $v $fam pixels besides red=0 cyan=0 (expected exactly 0 for every other saturated family; frame: $owfin_end_count)"
    done
    owfin_end_brown=$(field brown "$owfin_end_count")
    [ "$owfin_end_brown" -lt 40 ] \
        || fail "the overworldfinished End away frame carries $owfin_end_brown brown pixels (held-tape pose artifact, expected < 40 as in every frame; frame: $owfin_end_count)"
    [ "$owfin_return_red" -ge 40 ] \
        || fail "OVERWORLD-FINISHED BOX DID NOT RETURN: the overworldfinished return frame (Overworld re-entry to the identical stand (-102.5,-60,-94.5), dimension asserted minecraft:overworld, YA/YB read back as stone before the aim, aimed at the centre [-102.0,-58.5,-102.0], NO click on the re-entry aim, bar '$owfin_return_bar') carries RED=$owfin_return_red pixels (expected >= 40, comparable to the same-run Overworld finished control red=$owfin_control_red from the identical stand/aim; contrast the End away frame red=$owfin_end_red=0 with no click since the Overworld finish ('$allneg_bar')) -- the Overworld-tagged finished session was dropped across the End sojourn, not merely draw-gated (a defect: TDD fix + bump); frame: $owfin_return_count"
    [ "$owfin_twin_red" -eq 0 ] \
        || fail "OVERWORLD-FINISHED BOX REDREW AFTER THE INTERVENING CLICK: the overworldfinished twin re-entry frame (Overworld re-entry to the identical stand (-102.5,-60,-94.5), dimension asserted minecraft:overworld, YA/YB read back as stone before the aim, aimed at the centre [-102.0,-58.5,-102.0], NO click on the re-entry aim, bar '$owfin_twin_bar') carries RED=$owfin_twin_red pixels (expected exactly 0; contrast the same-run Overworld finished control red=$owfin_control_red and the no-click return red=$owfin_return_red from this identical stand/aim, with the intervening End click at EMA (-100,1,-100) reading '$owfin_twin_click_bar') -- the End click should have retagged/cleared the Overworld-tagged finished box, so nothing may redraw (a defect: TDD fix + bump); frame: $owfin_twin_count"
    for fam in yellow magenta orange lime pink light_blue purple blue cyan green; do
        v=$(field "$fam" "$owfin_twin_count")
        [ "$v" -eq 0 ] \
            || fail "the overworldfinished twin frame carries $v $fam pixels besides red=0 (expected exactly 0 for every other saturated family; frame: $owfin_twin_count)"
    done
    owfin_twin_brown=$(field brown "$owfin_twin_count")
    [ "$owfin_twin_brown" -lt 40 ] \
        || fail "the overworldfinished twin frame carries $owfin_twin_brown brown pixels (held-tape pose artifact, expected < 40 as in every frame; frame: $owfin_twin_count)"
    echo "ALLNEGATIVE RANDOM: preview aimed at YB carries RED ($allneg_pre_red pixels) with the bar still only '$allneg_pre_bar'; clicking YB finished it ('$allneg_bar') and the all-three-negative centre box [6,3,6] carries RED again ($allneg_red pixels), every other saturated family < 40"
    echo "OVERWORLDFINISHED: the Overworld finished control (dimension asserted minecraft:overworld, YA/YB read back before the aim, stand (-102.5,-60,-94.5) centre aim without clicking, bar '$owfin_control_bar') carries RED $owfin_control_red (>= 40); the End away aim at the same XZ on a built End floor (dimension asserted minecraft:the_end, EMA/stand/floor read back before the aim, centre aim without clicking, bar '$owfin_end_bar') carries RED exactly 0 and cyan exactly 0 with every other saturated family 0 (brown=$owfin_end_brown); the no-click Overworld return (dimension asserted, YA/YB read back, centre aim without clicking, bar '$owfin_return_bar') carries RED $owfin_return_red (>= 40, comparable to the control) -- the Overworld-tagged finished box was kept across the End sojourn, only its draw was gated; the intervening End click at EMA then read '$owfin_twin_click_bar' and the twin Overworld re-entry (dimension asserted, YA/YB read back, centre aim without clicking, bar '$owfin_twin_bar') carries RED exactly 0 with every other saturated family 0 (brown=$owfin_twin_brown) -- the End click retagged/cleared the Overworld-tagged finished box (contrast the no-click return red=$owfin_return_red from this identical stand); the whole matrix ran BEFORE the restore below removes YA/YB"
    echo "OVERWORLDPREVIEW: the Overworld preview control (the allnegative preview frame: only YA committed, preview stand (-104.5,-59,-100.5) aimed at YB (-105,-58,-105) without clicking, bar still only '$allneg_pre_bar') carries RED $allneg_pre_red (>= 40); the End away aim at the same XZ on a built End floor (dimension asserted minecraft:the_end, EMA/stand/floor read back before the aim, aimed at the actual YB centre [-105,-57.5,-105] without clicking, bar '$owprev_end_bar') carries RED exactly 0 and cyan exactly 0 with every other saturated family 0 (brown=$owprev_end_brown); the no-click Overworld return to the preview stand (dimension asserted, YA/YB read back, aimed at YB without clicking, bar '$owprev_return_bar') carries RED $owprev_return_red (>= 40, comparable to the control) -- the Overworld-tagged unfinished preview was kept across the End sojourn, only its draw was gated; the intervening End click at EMA then read '$owprev_twin_click_bar' and the twin Overworld frame (dimension asserted, YA/YB read back, aimed at YB without clicking, bar '$owprev_twin_bar') carries RED exactly 0 with every other saturated family 0 (brown=$owprev_twin_brown) -- the End click retagged/cleared the Overworld-tagged unfinished preview (contrast the no-click return red=$owprev_return_red from this identical stand); YA was then explicitly re-committed in the Overworld ('$owprev_restore_bar') to restore the finished leg's state before clicking YB ('$allneg_bar')"
    # Restore the only-A state the negative large-magnitude leg expects,
    # explicitly (overworldfinished restore, adapted to the post-twin
    # state): the session now holds the twin's fresh unfinished End A
    # at EMA (-100,1,-100) -- the intervening End click already
    # retagged/cleared the finished Overworld box (that retagging is
    # this slice's assertion). So: sneak-click YA in the Overworld;
    # the click-time dimension change clears the End-tagged unfinished
    # A first (`apply_click`), so the sneak pop finds nothing and
    # reads `No measurement to clear` (asserted), not
    # `Measurement cleared` as before this matrix. Then remove YB/YA
    # and the End away platform (EMA stone and built floor), and
    # restart point A (fresh bar window).
    ctl command "execute in minecraft:overworld run tp @s -99.5 -60 -98.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (allnegative restore)"
    ctl interact -100 -60 -100 south >/dev/null || fail "cannot sneak-click block YA (allnegative restore)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    allneg2_cleared=$(action_bar)
    echo "action bar after the sneak click (allnegative restore; the twin's End click had already retagged/cleared the finished box, and this click-time dimension change cleared the End unfinished A before the pop): $allneg2_cleared"
    [ "$allneg2_cleared" = "No measurement to clear" ] || fail "the allnegative restore read '$allneg2_cleared', expected 'No measurement to clear' (the overworldfinished twin End click already retagged/cleared the finished Overworld box, and this Overworld sneak-click's dimension change clears the End-tagged unfinished A before the pop finds nothing)"
    ctl command "execute in minecraft:overworld run setblock -105 -58 -105 minecraft:air" >/dev/null
    ctl command "execute in minecraft:overworld run setblock -100 -60 -100 minecraft:air" >/dev/null
    ctl wait 4
    cli_click 100 100
    allneg_restored=$(action_bar)
    echo "action bar after restarting point A (allnegative restore): $allneg_restored"
    [ "$allneg_restored" = "Point A: 100 64 100" ] || fail "the allnegative restore point A read '$allneg_restored', expected 'Point A: 100 64 100'"
    ctl command "execute in minecraft:the_end run setblock -100 1 -100 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run fill -111 0 -111 -94 0 -94 minecraft:air" >/dev/null
    ctl wait 2
    echo "allnegative restore: post-twin session restore-clicked in the Overworld ('$allneg2_cleared' -- the twin End click had already retagged/cleared the finished box, and this click-time dimension change cleared the End unfinished A before the pop), YB/YA and the End away platform (EMA stone and built floor) removed, point A restarted in the End ('$allneg_restored')"
fi

# ---------------------------------------------------------------------------
# Negative large-magnitude centre diagonal box (CONFIGURED=2 only): the
# positive far magnitude is proven in game (the large-magnitude leg below),
# but the symmetric negative five-digit centre is not: `DrawBox::seed` over
# a centre component with the sign bit set at five digits (the proven
# negative-quadrant centres are only -102) and client section sync for a
# box measured at -10000 are unproven. NA (-10000,64,-10000) is committed
# first (`Point A: -10000 64 -10000`), then NB (-10005,66,-10005) is aimed
# at without clicking (preview), then clicked to finish: extent
# [-10005,64,-10005]..[-9999,67,-9999] (`box_extent`, `src/runtime.rs:727-734`:
# min / max+1 per axis), centre [-10002.0, 65.5, -10002.0], lengths [6,3,6]
# -- in the **End** at y~64. Seed re-derived from the code at dispatch
# (`DrawBox::seed`, `src/runtime.rs:626-648`: FNV-1a over the centre
# components' and lengths' bytes finished with Murmur3 `fmix64`;
# `LineColour::Random` indexes `Dye::ALL` by `seed % 16`,
# `src/runtime.rs:436`; `ALL[10] = Purple`): seed over the actual centre
# [-10002.0,65.5,-10002.0] is `0x91a0489cf9809f5a`, % 16 = 10 -> PURPLE.
# (The brief's stated centre [-10003.0,...] / seed `0x349e412268285d6a` is
# the mirror in x/z of the proven +10003 centre; the specified blocks give
# centre -10002.0 because `max+1` is -9999. Both centres seed %16 = 10 ->
# PURPLE, so the dye prediction is unchanged; the recomputation reproduces
# all ten known pins incl. faraway PURPLE `0xb8626a07ec595d4a` before it was
# trusted.) Distance sqrt(25+4+25) = 7.348... -> `7.3`. Own End arena at
# x/z -10000 (`fill` stone floor y=63 -10011..-9994, air above; `setblock`
# NA/NB + read-backs polled after teleporting onto the floor -- `ctl block`
# reports the client's synced sections, the faraway/world-minimum lesson).
# Preview aims at NB from a level stone stand due south (stone at
# (-10005,64,-10001), eye ~66.6 vs NB centre 66.5 -- looking north, the
# proven brown-free level aim transposed from the faraway leg); the NA/NB
# clicks use the proven 1.5-south stands; the finished frame uses the
# proven level south stand relative to this box's centre
# (-10002.5,66,-9994.5 aimed at [-10002.0,65.5,-10002.0]). Both captures
# carry the bounded pose retry (re-aim + short wait, <=6 captures, final
# frame asserted with unchanged thresholds; the preview's bar is read
# before its screenshot). This leg runs fifth under CONFIGURED=2 (after
# the dimpreview, dimension-reset, nether and allnegative legs above) so its
# SELFTEST exit is its own verdict; afterwards the finished box is
# sneak-cleared, NB/NA removed and point A (100,64,100) restarted,
# restoring exactly the only-A state the large-magnitude leg below expects.
# (Its PNG variables are NEGFARAWAY_*: never reuse another leg's variable
# names -- the slice-24/25 FAR_PNG collision lesson.)
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    NEGFARAWAY_PREVIEW_PNG=${NEGFARAWAY_PREVIEW_PNG:-$EVIDENCE/box-negfaraway-preview.png}
    NEGFARAWAY_PNG=${NEGFARAWAY_PNG:-$EVIDENCE/box-negfaraway-finished.png}
    echo "== negative large-magnitude centre RANDOM leg: own End arena at x/z -10000 (fill floor y=63, -10011..-9994); stone NA (-10000,64,-10000) and NB (-10005,66,-10005); sneak-clear the interim A, commit NA first (Point A: -10000 64 -10000), aim at NB without clicking (preview PURPLE), read the bar, then click NB to finish (Distance 7.3, X: 5, Y: 2, Z: 5) =="
    ctl command "execute in minecraft:the_end run tp @s -10000.5 65 -10000.5" >/dev/null
    negfar_found=false
    for _ in $(seq 1 120); do
        ctl wait 2 >/dev/null
        if [ "$(ctl block -10000 63 -10000 | jq -r '.loaded // false')" = true ]; then
            negfar_found=true
            break
        fi
    done
    [ "$negfar_found" = true ] || fail "the negfaraway arena chunk never loaded"
    ctl command "execute in minecraft:the_end run fill -10011 63 -10011 -9994 63 -9994 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run fill -10011 64 -10011 -9994 70 -9994 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -10000 64 -10000 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -10005 66 -10005 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run kill @e[type=!player]" >/dev/null
    ctl command "execute in minecraft:the_end run time set 6000" >/dev/null
    ctl wait 6
    # Teleport onto the built floor now, so the client's sections near
    # x/z -10000 sync before the read-back poll (the faraway lesson).
    ctl command "execute in minecraft:the_end run tp @s -10000.5 64 -10000.5" >/dev/null
    ctl wait 4
    negfar_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -10000 64 -10000 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -10005 66 -10005 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -10002 63 -10002 | jq -r '.block')" = "minecraft:stone" ]; then
            negfar_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$negfar_ok" = true ] || fail "the negfaraway arena blocks never read back as stone (NA=$(ctl block -10000 64 -10000 | jq -r '.block'), NB=$(ctl block -10005 66 -10005 | jq -r '.block'), floor=$(ctl block -10002 63 -10002 | jq -r '.block'))"
    echo "negfaraway arena read-backs: NA (-10000,64,-10000)=$(ctl block -10000 64 -10000 | jq -r '.block'), NB (-10005,66,-10005)=$(ctl block -10005 66 -10005 | jq -r '.block'), floor (-10002,63,-10002)=$(ctl block -10002 63 -10002 | jq -r '.block')"
    # Sneak-clear the interim unfinished A committed above.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (negfaraway-leg clear)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (negfaraway-leg clear)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    negfar_cleared=$(action_bar)
    echo "action bar after sneak-clearing the interim A (negfaraway leg): $negfar_cleared"
    [ "$negfar_cleared" = "Measurement cleared" ] || fail "the negfaraway-leg clear read '$negfar_cleared', expected 'Measurement cleared'"
    # Commit NA first: proven 1.5-south stand shape against NA's south face.
    ctl command "execute in minecraft:the_end run tp @s -9999.5 64 -9998.5" >/dev/null
    ctl wait 2
    ctl interact -10000 64 -10000 south >/dev/null || fail "cannot click block NA (negfaraway leg, first point)"
    ctl wait 3
    negfar_a_bar=$(action_bar)
    echo "action bar after committing NA first (negfaraway leg): $negfar_a_bar"
    [ "$negfar_a_bar" = "Point A: -10000 64 -10000" ] \
        || fail "the negfaraway leg read '$negfar_a_bar' after committing NA, expected 'Point A: -10000 64 -10000'"
    # Preview frame: level stone stand due south of NB, within reach of
    # its centre, no click. Looking north is the proven brown-free aim.
    ctl command "execute in minecraft:the_end run setblock -10005 64 -10001 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_end run tp @s -10004.5 65 -10000.5" >/dev/null
    ctl wait 2
    ctl look-at -10004.5 66.5 -10004.5 >/dev/null || fail "cannot aim the crosshair at NB (negfaraway preview frame)"
    ctl wait 4
    negfar_json=$(ctl looking-at 2>/dev/null)
    negfar_pos=$(printf '%s\n' "$negfar_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    negfar_looking=$(printf '%s\n' "$negfar_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "negfaraway preview frame camera looking at: $negfar_looking (pos $negfar_pos)"
    [ "$negfar_pos" = "[-10005,66,-10005]" ] \
        || fail "the negfaraway preview frame's crosshair is on pos '$negfar_pos' ($negfar_looking), expected [-10005,66,-10005] (block NB)"
    negfar_pre_bar=$(action_bar)
    echo "action bar after aiming at NB without clicking (negfaraway leg): $negfar_pre_bar"
    [ "$negfar_pre_bar" = "Point A: -10000 64 -10000" ] \
        || fail "the negfaraway leg read '$negfar_pre_bar' after aiming at NB, expected only 'Point A: -10000 64 -10000' (no click may commit anything)"
    rm -f "$NEGFARAWAY_PREVIEW_PNG"
    ctl screenshot "$NEGFARAWAY_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (negfaraway preview frame)"
    [ -s "$NEGFARAWAY_PREVIEW_PNG" ] || fail "no negfaraway preview screenshot was written to $NEGFARAWAY_PREVIEW_PNG"
    echo "negfaraway preview screenshot: $NEGFARAWAY_PREVIEW_PNG ($(stat -c %s "$NEGFARAWAY_PREVIEW_PNG") bytes)"
    # Bounded pose retry (the ceiling slice's lesson): the held tape's bob
    # pose can put its brown handle in the counted band on one capture.
    # Re-aim and recapture, at most 6 times; the final frame is asserted
    # below with unchanged thresholds. The bar was already read above, so
    # the retries do not affect its window.
    negfar_tries=0
    while [ "$negfar_tries" -lt 6 ]; do
        negfar_now=$(python3 "$PORT/tools/count-colours.py" "$NEGFARAWAY_PREVIEW_PNG") || fail "the negfaraway preview PNG could not be parsed (pose retry)"
        negfar_brown_now=$(field brown "$negfar_now")
        [ "$negfar_brown_now" -lt 40 ] && break
        negfar_tries=$((negfar_tries + 1))
        echo "negfaraway preview frame pose retry $negfar_tries: brown=$negfar_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -10004.5 66.5 -10004.5 >/dev/null || fail "cannot re-aim the crosshair at NB (negfaraway preview pose retry)"
        ctl wait 4
        rm -f "$NEGFARAWAY_PREVIEW_PNG"
        ctl screenshot "$NEGFARAWAY_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (negfaraway preview frame, pose retry)"
        [ -s "$NEGFARAWAY_PREVIEW_PNG" ] || fail "no negfaraway preview screenshot was written to $NEGFARAWAY_PREVIEW_PNG (pose retry)"
        echo "negfaraway preview screenshot after pose retry $negfar_tries: $NEGFARAWAY_PREVIEW_PNG ($(stat -c %s "$NEGFARAWAY_PREVIEW_PNG") bytes)"
    done
    ctl command "execute in minecraft:the_end run setblock -10005 64 -10001 minecraft:air" >/dev/null
    ctl wait 2
    # Click NB to finish: proven 1.5-south stand against NB's south face.
    ctl command "execute in minecraft:the_end run tp @s -10004.5 64 -10003.5" >/dev/null
    ctl wait 2
    ctl interact -10005 66 -10005 south >/dev/null || fail "cannot click block NB (negfaraway leg, finish)"
    ctl wait 3
    negfar_bar=$(action_bar)
    echo "action bar after clicking NB to finish (negfaraway leg): $negfar_bar"
    [ "$negfar_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the negfaraway click read '$negfar_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)'"
    # Finished frame: proven level south stand, aimed at the centre.
    ctl command "execute in minecraft:the_end run tp @s -10002.5 66 -9994.5" >/dev/null
    ctl wait 6
    ctl look-at -10002.0 65.5 -10002.0 >/dev/null || fail "cannot aim the camera at the negfaraway diagonal box (finished frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$NEGFARAWAY_PNG"
    ctl screenshot "$NEGFARAWAY_PNG" >/dev/null || fail "ctl screenshot failed (negfaraway finished frame)"
    [ -s "$NEGFARAWAY_PNG" ] || fail "no negfaraway finished screenshot was written to $NEGFARAWAY_PNG"
    echo "negfaraway finished screenshot: $NEGFARAWAY_PNG ($(stat -c %s "$NEGFARAWAY_PNG") bytes)"
    # Bounded pose retry on the finished capture, as above.
    negfar_tries=0
    while [ "$negfar_tries" -lt 6 ]; do
        negfar_now=$(python3 "$PORT/tools/count-colours.py" "$NEGFARAWAY_PNG") || fail "the negfaraway finished PNG could not be parsed (pose retry)"
        negfar_brown_now=$(field brown "$negfar_now")
        [ "$negfar_brown_now" -lt 40 ] && break
        negfar_tries=$((negfar_tries + 1))
        echo "negfaraway finished frame pose retry $negfar_tries: brown=$negfar_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at -10002.0 65.5 -10002.0 >/dev/null || fail "cannot re-aim the camera at the negfaraway diagonal box (pose retry)"
        ctl wait 4
        rm -f "$NEGFARAWAY_PNG"
        ctl screenshot "$NEGFARAWAY_PNG" >/dev/null || fail "ctl screenshot failed (negfaraway finished frame, pose retry)"
        [ -s "$NEGFARAWAY_PNG" ] || fail "no negfaraway finished screenshot was written to $NEGFARAWAY_PNG (pose retry)"
        echo "negfaraway finished screenshot after pose retry $negfar_tries: $NEGFARAWAY_PNG ($(stat -c %s "$NEGFARAWAY_PNG") bytes)"
    done
    negfar_pre_count=$(python3 "$PORT/tools/count-colours.py" "$NEGFARAWAY_PREVIEW_PNG") || fail "the negfaraway preview PNG could not be parsed"
    echo "parsed negfaraway preview frame (aim NB, no click): $negfar_pre_count"
    negfar_pre_purple=$(field purple "$negfar_pre_count")
    negfar_count=$(python3 "$PORT/tools/count-colours.py" "$NEGFARAWAY_PNG") || fail "the negfaraway finished PNG could not be parsed"
    echo "parsed negfaraway finished frame (clicked NB): $negfar_count"
    negfar_purple=$(field purple "$negfar_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$negfar_pre_purple" -lt 40 ] && [ "$negfar_purple" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the negfaraway frames still carry PURPLE (preview purple=$negfar_pre_purple; finished purple=$negfar_purple): the counter is not measuring the draw"
        for fam in red yellow magenta orange lime pink light_blue brown blue cyan green; do
            v=$(field "$fam" "$negfar_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the negfaraway preview frame carries $v $fam pixels (expected < 40; frame: $negfar_pre_count)"
            v=$(field "$fam" "$negfar_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the negfaraway finished frame carries $v $fam pixels (expected < 40; frame: $negfar_count)"
        done
        echo "selftest observation (negfaraway): with submit_custom_geometry skipped neither frame holds PURPLE (preview purple=$negfar_pre_purple; finished purple=$negfar_purple), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the negfaraway draw was skipped and no frame carried PURPLE, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$negfar_pre_purple" -ge 40 ] \
        || fail "the negfaraway preview frame (aim NB, no click) put only $negfar_pre_purple PURPLE pixels on screen (expected >= 40; frame: $negfar_pre_count)"
    [ "$negfar_purple" -ge 40 ] \
        || fail "the negfaraway finished frame put only $negfar_purple PURPLE pixels on screen (expected >= 40; frame: $negfar_count)"
    for fam in red yellow magenta orange lime pink light_blue brown blue cyan green; do
        v=$(field "$fam" "$negfar_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the negfaraway preview frame carries $v $fam pixels besides purple=$negfar_pre_purple (expected < 40; frame: $negfar_pre_count)"
        v=$(field "$fam" "$negfar_count")
        [ "$v" -lt 40 ] \
            || fail "the negfaraway finished frame carries $v $fam pixels besides purple=$negfar_purple (expected < 40; frame: $negfar_count)"
    done
    echo "NEGFARAWAY RANDOM: preview aimed at NB carries PURPLE ($negfar_pre_purple pixels) with the bar still only '$negfar_pre_bar'; clicking NB finished it ('$negfar_bar') and the negative large-magnitude diagonal box [6,3,6] carries PURPLE again ($negfar_purple pixels), every other saturated family < 40"
    # Restore the only-A state the large-magnitude leg expects: sneak-clear
    # the finished negfaraway box (clicking its start NA), remove NB/NA,
    # restart point A (fresh bar window).
    ctl command "execute in minecraft:the_end run tp @s -9999.5 64 -9998.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (negfaraway restore)"
    ctl interact -10000 64 -10000 south >/dev/null || fail "cannot sneak-click block NA (negfaraway restore)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    negfar2_cleared=$(action_bar)
    echo "action bar after the sneak click (negfaraway restore): $negfar2_cleared"
    [ "$negfar2_cleared" = "Measurement cleared" ] || fail "the negfaraway restore read '$negfar2_cleared', expected 'Measurement cleared'"
    ctl command "execute in minecraft:the_end run setblock -10005 66 -10005 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -10000 64 -10000 minecraft:air" >/dev/null
    ctl wait 4
    cli_click 100 100
    negfar_restored=$(action_bar)
    echo "action bar after restarting point A (negfaraway restore): $negfar_restored"
    [ "$negfar_restored" = "Point A: 100 64 100" ] || fail "the negfaraway restore point A read '$negfar_restored', expected 'Point A: 100 64 100'"
fi

# ---------------------------------------------------------------------------
# Large-magnitude centre diagonal box (CONFIGURED=2 only): every box proven
# so far has its centre within ~+-110 of the origin, so `DrawBox::seed` over
# a large-magnitude centre component (a five-digit `f64` whose exponent and
# mantissa bits differ from every proven box) -- and client section sync for
# a box measured far from spawn -- is unproven in game. FA (10000,64,10000)
# is committed first (`Point A: 10000 64 10000`), then FB (10005,66,10005)
# is aimed at without clicking (preview), then clicked to finish: extent
# [10000,64,10000]..[10006,67,10006], centre [10003.0, 65.5, 10003.0],
# lengths [6,3,6] -- in the **End** at y~64 (the End arena is fine there;
# its `min_y` 0 only bit the negative-Y arena). Seed re-derived from the
# code (`DrawBox::seed`, `src/runtime.rs:626-648`: FNV-1a over the centre
# components' and lengths' bytes finished with Murmur3 `fmix64`;
# `LineColour::Random` indexes `Dye::ALL` by `seed % 16`,
# `src/runtime.rs:436`; `ALL[10] = Purple`):
# `0xb8626a07ec595d4a`, % 16 = 10 -> PURPLE. The same recomputation
# reproduces the nine known pins (LIGHT_BLUE `0x7568ec072295d0d3`, PINK
# `0xd0fe5a6217750e56`, GREEN `0xc6d2c04b71d248ed`, MAGENTA
# `0x64328555b2a271a2`, diagonal GREEN `0x17d1c24e0897e06d`, LIME
# `0xe248bc1521b3aa35`, CYAN `0x0589d641105d9149`, world-minimum LIME
# `0xb5c2416f37020175`, ceiling GREEN `0xd74fd463f753d2dd`). Distance
# sqrt(25+4+25) = 7.348... -> `7.3`. Own End arena at x/z 10000 (`fill`
# stone floor y=63, air above; `setblock` FA/FB + read-backs polled after
# teleporting onto the floor -- `ctl block` reports the client's synced
# sections, the world-minimum slice's lesson). Preview aims at FB from a
# level stone stand due south (stone at (10005,64,10009), eye ~66.6 vs FB
# centre 66.5 -- looking north, the proven brown-free level aim; the
# diagonal leg's measured stand transposed +9900); the FB click uses the
# proven 1.5-south stand (10005.5,64,10006.5); the finished frame uses the
# proven level south stand translated to this box (10002.5,66,10010.5)
# aimed at the centre. Both captures carry the bounded pose retry
# (re-aim + short wait, <=6 captures, final frame asserted with unchanged
# thresholds; the preview's bar is read before its screenshot, so its
# retries cannot affect its 60-tick window). This leg runs sixth under
# CONFIGURED=2 (after the dimpreview, dimension-reset, nether, allnegative and negative large-magnitude legs above) so its SELFTEST exit is its own verdict; afterwards the
# finished box is sneak-cleared, FB/FA removed and point A (100,64,100)
# restarted, restoring exactly the only-A state the build-ceiling leg
# below expects. (Its PNG variables are FARAWAY_*: a plain FAR_PNG here
# collides with the far-width leg's variable below, whose far screenshot
# then overwrote this leg's finished frame -- attempts 1-2, in-run counts
# correct, copied PNG wrong; `var/migration/faraway-attempt{1,2}/`.)
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    FARAWAY_PREVIEW_PNG=${FARAWAY_PREVIEW_PNG:-$EVIDENCE/box-faraway-preview.png}
    FARAWAY_PNG=${FARAWAY_PNG:-$EVIDENCE/box-faraway-finished.png}
    echo "== large-magnitude centre RANDOM leg: own End arena at x/z 10000 (fill floor y=63, 9994..10011); stone FA (10000,64,10000) and FB (10005,66,10005); sneak-clear the interim A, commit FA first (Point A: 10000 64 10000), aim at FB without clicking (preview PURPLE), read the bar, then click FB to finish (Distance 7.3, X: 5, Y: 2, Z: 5) =="
    ctl command "execute in minecraft:the_end run tp @s 10000.5 65 10000.5" >/dev/null
    far_found=false
    for _ in $(seq 1 120); do
        ctl wait 2 >/dev/null
        if [ "$(ctl block 10000 63 10000 | jq -r '.loaded // false')" = true ]; then
            far_found=true
            break
        fi
    done
    [ "$far_found" = true ] || fail "the faraway arena chunk never loaded"
    ctl command "execute in minecraft:the_end run fill 9994 63 9994 10011 63 10011 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run fill 9994 64 9994 10011 70 10011 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run setblock 10000 64 10000 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run setblock 10005 66 10005 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run kill @e[type=!player]" >/dev/null
    ctl command "execute in minecraft:the_end run time set 6000" >/dev/null
    ctl wait 6
    # Teleport onto the built floor now, so the client's sections near
    # x/z 10000 sync before the read-back poll (the world-minimum lesson).
    ctl command "execute in minecraft:the_end run tp @s 10000.5 64 10000.5" >/dev/null
    ctl wait 4
    far_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block 10000 64 10000 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block 10005 66 10005 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block 10002 63 10002 | jq -r '.block')" = "minecraft:stone" ]; then
            far_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$far_ok" = true ] || fail "the faraway arena blocks never read back as stone (FA=$(ctl block 10000 64 10000 | jq -r '.block'), FB=$(ctl block 10005 66 10005 | jq -r '.block'), floor=$(ctl block 10002 63 10002 | jq -r '.block'))"
    echo "faraway arena read-backs: FA (10000,64,10000)=$(ctl block 10000 64 10000 | jq -r '.block'), FB (10005,66,10005)=$(ctl block 10005 66 10005 | jq -r '.block'), floor (10002,63,10002)=$(ctl block 10002 63 10002 | jq -r '.block')"
    # Sneak-clear the interim unfinished A committed above.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (faraway-leg clear)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (faraway-leg clear)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    far_cleared=$(action_bar)
    echo "action bar after sneak-clearing the interim A (faraway leg): $far_cleared"
    [ "$far_cleared" = "Measurement cleared" ] || fail "the faraway-leg clear read '$far_cleared', expected 'Measurement cleared'"
    # Commit FA first: proven 1.5-south stand shape against FA's south face.
    ctl command "execute in minecraft:the_end run tp @s 10000.5 64 10001.5" >/dev/null
    ctl wait 2
    ctl interact 10000 64 10000 south >/dev/null || fail "cannot click block FA (faraway leg, first point)"
    ctl wait 3
    far_a_bar=$(action_bar)
    echo "action bar after committing FA first (faraway leg): $far_a_bar"
    [ "$far_a_bar" = "Point A: 10000 64 10000" ] \
        || fail "the faraway leg read '$far_a_bar' after committing FA, expected 'Point A: 10000 64 10000'"
    # Preview frame: level stone stand due south of FB, within reach of
    # its centre, no click. Looking north is the proven brown-free aim.
    ctl command "execute in minecraft:the_end run setblock 10005 64 10009 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_end run tp @s 10005.5 65 10009.5" >/dev/null
    ctl wait 2
    ctl look-at 10005.5 66.5 10005.5 >/dev/null || fail "cannot aim the crosshair at FB (faraway preview frame)"
    ctl wait 4
    far_json=$(ctl looking-at 2>/dev/null)
    far_pos=$(printf '%s\n' "$far_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    far_looking=$(printf '%s\n' "$far_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "faraway preview frame camera looking at: $far_looking (pos $far_pos)"
    [ "$far_pos" = "[10005,66,10005]" ] \
        || fail "the faraway preview frame's crosshair is on pos '$far_pos' ($far_looking), expected [10005,66,10005] (block FB)"
    far_pre_bar=$(action_bar)
    echo "action bar after aiming at FB without clicking (faraway leg): $far_pre_bar"
    [ "$far_pre_bar" = "Point A: 10000 64 10000" ] \
        || fail "the faraway leg read '$far_pre_bar' after aiming at FB, expected only 'Point A: 10000 64 10000' (no click may commit anything)"
    rm -f "$FARAWAY_PREVIEW_PNG"
    ctl screenshot "$FARAWAY_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (faraway preview frame)"
    [ -s "$FARAWAY_PREVIEW_PNG" ] || fail "no faraway preview screenshot was written to $FARAWAY_PREVIEW_PNG"
    echo "faraway preview screenshot: $FARAWAY_PREVIEW_PNG ($(stat -c %s "$FARAWAY_PREVIEW_PNG") bytes)"
    # Bounded pose retry (the ceiling slice's lesson): the held tape's bob
    # pose can put its brown handle in the counted band on one capture.
    # Re-aim and recapture, at most 6 times; the final frame is asserted
    # below with unchanged thresholds. The bar was already read above, so
    # the retries do not affect its window.
    far_tries=0
    while [ "$far_tries" -lt 6 ]; do
        far_now=$(python3 "$PORT/tools/count-colours.py" "$FARAWAY_PREVIEW_PNG") || fail "the faraway preview PNG could not be parsed (pose retry)"
        far_brown_now=$(field brown "$far_now")
        [ "$far_brown_now" -lt 40 ] && break
        far_tries=$((far_tries + 1))
        echo "faraway preview frame pose retry $far_tries: brown=$far_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at 10005.5 66.5 10005.5 >/dev/null || fail "cannot re-aim the crosshair at FB (faraway preview pose retry)"
        ctl wait 4
        rm -f "$FARAWAY_PREVIEW_PNG"
        ctl screenshot "$FARAWAY_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (faraway preview frame, pose retry)"
        [ -s "$FARAWAY_PREVIEW_PNG" ] || fail "no faraway preview screenshot was written to $FARAWAY_PREVIEW_PNG (pose retry)"
        echo "faraway preview screenshot after pose retry $far_tries: $FARAWAY_PREVIEW_PNG ($(stat -c %s "$FARAWAY_PREVIEW_PNG") bytes)"
    done
    ctl command "execute in minecraft:the_end run setblock 10005 64 10009 minecraft:air" >/dev/null
    ctl wait 2
    # Click FB to finish: proven 1.5-south stand against FB's south face.
    ctl command "execute in minecraft:the_end run tp @s 10005.5 64 10006.5" >/dev/null
    ctl wait 2
    ctl interact 10005 66 10005 south >/dev/null || fail "cannot click block FB (faraway leg, finish)"
    ctl wait 3
    far_bar=$(action_bar)
    echo "action bar after clicking FB to finish (faraway leg): $far_bar"
    [ "$far_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the faraway click read '$far_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)'"
    # Finished frame: proven level south stand, aimed at the centre.
    ctl command "execute in minecraft:the_end run tp @s 10002.5 66 10010.5" >/dev/null
    ctl wait 6
    ctl look-at 10003.0 65.5 10003.0 >/dev/null || fail "cannot aim the camera at the faraway diagonal box (finished frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$FARAWAY_PNG"
    ctl screenshot "$FARAWAY_PNG" >/dev/null || fail "ctl screenshot failed (faraway finished frame)"
    [ -s "$FARAWAY_PNG" ] || fail "no faraway finished screenshot was written to $FARAWAY_PNG"
    echo "faraway finished screenshot: $FARAWAY_PNG ($(stat -c %s "$FARAWAY_PNG") bytes)"
    # Bounded pose retry on the finished capture, as above.
    far_tries=0
    while [ "$far_tries" -lt 6 ]; do
        far_now=$(python3 "$PORT/tools/count-colours.py" "$FARAWAY_PNG") || fail "the faraway finished PNG could not be parsed (pose retry)"
        far_brown_now=$(field brown "$far_now")
        [ "$far_brown_now" -lt 40 ] && break
        far_tries=$((far_tries + 1))
        echo "faraway finished frame pose retry $far_tries: brown=$far_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at 10003.0 65.5 10003.0 >/dev/null || fail "cannot re-aim the camera at the faraway diagonal box (pose retry)"
        ctl wait 4
        rm -f "$FARAWAY_PNG"
        ctl screenshot "$FARAWAY_PNG" >/dev/null || fail "ctl screenshot failed (faraway finished frame, pose retry)"
        [ -s "$FARAWAY_PNG" ] || fail "no faraway finished screenshot was written to $FARAWAY_PNG (pose retry)"
        echo "faraway finished screenshot after pose retry $far_tries: $FARAWAY_PNG ($(stat -c %s "$FARAWAY_PNG") bytes)"
    done
    far_pre_count=$(python3 "$PORT/tools/count-colours.py" "$FARAWAY_PREVIEW_PNG") || fail "the faraway preview PNG could not be parsed"
    echo "parsed faraway preview frame (aim FB, no click): $far_pre_count"
    far_pre_purple=$(field purple "$far_pre_count")
    far_count=$(python3 "$PORT/tools/count-colours.py" "$FARAWAY_PNG") || fail "the faraway finished PNG could not be parsed"
    echo "parsed faraway finished frame (clicked FB): $far_count"
    far_purple=$(field purple "$far_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$far_pre_purple" -lt 40 ] && [ "$far_purple" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the faraway frames still carry PURPLE (preview purple=$far_pre_purple; finished purple=$far_purple): the counter is not measuring the draw"
        for fam in red yellow magenta orange lime pink light_blue brown blue cyan green; do
            v=$(field "$fam" "$far_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the faraway preview frame carries $v $fam pixels (expected < 40; frame: $far_pre_count)"
            v=$(field "$fam" "$far_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the faraway finished frame carries $v $fam pixels (expected < 40; frame: $far_count)"
        done
        echo "selftest observation (faraway): with submit_custom_geometry skipped neither frame holds PURPLE (preview purple=$far_pre_purple; finished purple=$far_purple), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the faraway draw was skipped and no frame carried PURPLE, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$far_pre_purple" -ge 40 ] \
        || fail "the faraway preview frame (aim FB, no click) put only $far_pre_purple PURPLE pixels on screen (expected >= 40; frame: $far_pre_count)"
    [ "$far_purple" -ge 40 ] \
        || fail "the faraway finished frame put only $far_purple PURPLE pixels on screen (expected >= 40; frame: $far_count)"
    for fam in red yellow magenta orange lime pink light_blue brown blue cyan green; do
        v=$(field "$fam" "$far_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the faraway preview frame carries $v $fam pixels besides purple=$far_pre_purple (expected < 40; frame: $far_pre_count)"
        v=$(field "$fam" "$far_count")
        [ "$v" -lt 40 ] \
            || fail "the faraway finished frame carries $v $fam pixels besides purple=$far_purple (expected < 40; frame: $far_count)"
    done
    echo "FARAWAY RANDOM: preview aimed at FB carries PURPLE ($far_pre_purple pixels) with the bar still only '$far_pre_bar'; clicking FB finished it ('$far_bar') and the large-magnitude diagonal box [6,3,6] carries PURPLE again ($far_purple pixels), every other saturated family < 40"
    # Restore the only-A state the build-ceiling leg expects: sneak-clear
    # the finished faraway box (clicking its start FA), remove FB/FA,
    # restart point A (fresh bar window).
    ctl command "execute in minecraft:the_end run tp @s 10000.5 64 10001.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (faraway restore)"
    ctl interact 10000 64 10000 south >/dev/null || fail "cannot sneak-click block FA (faraway restore)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    far2_cleared=$(action_bar)
    echo "action bar after the sneak click (faraway restore): $far2_cleared"
    [ "$far2_cleared" = "Measurement cleared" ] || fail "the faraway restore read '$far2_cleared', expected 'Measurement cleared'"
    ctl command "execute in minecraft:the_end run setblock 10005 66 10005 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run setblock 10000 64 10000 minecraft:air" >/dev/null
    ctl wait 4
    cli_click 100 100
    far_restored=$(action_bar)
    echo "action bar after restarting point A (faraway restore): $far_restored"
    [ "$far_restored" = "Point A: 100 64 100" ] || fail "the faraway restore point A read '$far_restored', expected 'Point A: 100 64 100'"
fi

# ---------------------------------------------------------------------------
# Build-ceiling diagonal box (CONFIGURED=2 only): every box proven so far has
# its top block far below the Overworld build ceiling, so a box whose top
# block sits on the ceiling -- where a last-section slip would show as a
# wrong dye or a missing box -- is unproven in game. CA (100,317,100) is
# committed first (`Point A: 100 317 100`), then CB (105,319,105) is aimed
# at without clicking (preview), then clicked to finish: extent
# [100,317,100]..[106,320,106], centre [103.0, 318.5, 103.0], lengths
# [6,3,6] -- in the **Overworld**: its height facts are `min_y` -64 and
# height 384 at this pin (`horizon-world/src/dimension_type.rs:151-154`),
# so the highest block is y = -64 + 384 - 1 = 319 (the End is 0/256, :227).
# Seed re-derived from the code (`DrawBox::seed`, `src/runtime.rs:626-648`:
# FNV-1a over the centre components' and lengths' bytes finished with
# Murmur3 `fmix64`; `LineColour::Random` indexes `Dye::ALL` by `seed % 16`,
# `src/runtime.rs:436`; `ALL[13] = Green`):
# `0xd74fd463f753d2dd`, % 16 = 13 -> GREEN. The same recomputation
# reproduces the eight known pins (LIGHT_BLUE `0x7568ec072295d0d3`, PINK
# `0xd0fe5a6217750e56`, GREEN `0xc6d2c04b71d248ed`, MAGENTA
# `0x64328555b2a271a2`, diagonal GREEN `0x17d1c24e0897e06d`, LIME
# `0xe248bc1521b3aa35`, CYAN `0x0589d641105d9149`, world-minimum LIME
# `0xb5c2416f37020175`). Distance sqrt(25+4+25) = 7.348... -> `7.3`.
# Own platform at the ceiling (`fill` stone platform at y=315, air
# 316..319 above; `setblock` CA/CB + read-backs polled after teleporting
# onto the platform -- `ctl block` reports the client's synced sections,
# the world-minimum slice's lesson). Preview aims at CB from a level
# stone stand due south (stone at (105,317,109), feet 318, eye ~319.6 vs
# CB centre 319.5 -- looking north, the proven brown-free level aim); the
# CB click uses a stone stand at (105,317,106) (feet 318); the finished
# frame uses a stone stand at (102,317,110) (feet 318, eye ~319.6) aimed
# slightly below the centre [103.0, 316.5, 103.0] so the box (and its Y
# label `3`) sits clear of the chat band -- attempts 1-2 aimed at/near the
# centre and the `3` fell behind the chat overlay
# (`var/migration/ceiling-attempt{1,2}/`).
# Both captures carry the bounded
# pose retry (re-aim + short wait, <=6 captures, final frame asserted
# with unchanged thresholds). This leg runs seventh under CONFIGURED=2 (after
# the dimpreview, dimension-reset, nether, allnegative, negative large-magnitude and large-magnitude centre legs above) so
# its SELFTEST exit is its own verdict; afterwards the finished box is
# sneak-cleared, CB/CA removed and point A (100,64,100) restarted,
# restoring exactly the only-A state the world-minimum leg below expects.
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    CEIL_PREVIEW_PNG=${CEIL_PREVIEW_PNG:-$EVIDENCE/box-ceiling-preview.png}
    CEIL_PNG=${CEIL_PNG:-$EVIDENCE/box-ceiling-finished.png}
    echo "== build-ceiling RANDOM leg: own platform fill at y=315 (94..111); stone CA (100,317,100) and CB (105,319,105); sneak-clear the interim A, commit CA first (Point A: 100 317 100), aim at CB without clicking (preview GREEN), read the bar, then click CB to finish (Distance 7.3, X: 5, Y: 2, Z: 5) =="
    # Enter the Overworld above the arena XZ first (see the dimension
    # note above): `ctl block` reads the player's current dimension.
    ctl command "execute in minecraft:overworld run tp @s 100.5 80 100.5" >/dev/null
    ctl wait 10
    ceil_found=false
    for _ in $(seq 1 120); do
        ctl wait 2 >/dev/null
        if [ "$(ctl block 100 315 100 | jq -r '.loaded // false')" = true ]; then
            ceil_found=true
            break
        fi
    done
    [ "$ceil_found" = true ] || fail "the build-ceiling arena chunk never loaded"
    ctl command "execute in minecraft:overworld run fill 94 315 94 111 315 111 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run fill 94 316 94 111 319 111 minecraft:air" >/dev/null
    ctl command "execute in minecraft:overworld run setblock 100 317 100 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run setblock 105 319 105 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run kill @e[type=!player]" >/dev/null
    ctl command "execute in minecraft:overworld run time set 6000" >/dev/null
    ctl wait 6
    # Teleport onto the built platform now, so the client's y=315..319
    # sections sync before the read-back poll (the world-minimum lesson).
    ctl command "execute in minecraft:overworld run tp @s 100.5 316 100.5" >/dev/null
    ctl wait 4
    ceil_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block 100 317 100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block 105 319 105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block 102 315 102 | jq -r '.block')" = "minecraft:stone" ]; then
            ceil_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$ceil_ok" = true ] || fail "the build-ceiling arena blocks never read back as stone (CA=$(ctl block 100 317 100 | jq -r '.block'), CB=$(ctl block 105 319 105 | jq -r '.block'), platform=$(ctl block 102 315 102 | jq -r '.block'))"
    echo "build-ceiling arena read-backs: CA (100,317,100)=$(ctl block 100 317 100 | jq -r '.block'), CB (105,319,105)=$(ctl block 105 319 105 | jq -r '.block'), platform (102,315,102)=$(ctl block 102 315 102 | jq -r '.block')"
    # Sneak-clear the interim unfinished A committed above.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (build-ceiling-leg clear)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (build-ceiling-leg clear)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    ceil_cleared=$(action_bar)
    echo "action bar after sneak-clearing the interim A (build-ceiling leg): $ceil_cleared"
    [ "$ceil_cleared" = "Measurement cleared" ] || fail "the build-ceiling-leg clear read '$ceil_cleared', expected 'Measurement cleared'"
    # Commit CA first: proven 1.5-south stand shape on the platform
    # (feet 316 on the y=315 platform, eye ~317.6 vs CA centre 317.5).
    ctl command "execute in minecraft:overworld run tp @s 100.5 316 101.5" >/dev/null
    ctl wait 2
    ctl interact 100 317 100 south >/dev/null || fail "cannot click block CA (build-ceiling leg, first point)"
    ctl wait 3
    ceil_a_bar=$(action_bar)
    echo "action bar after committing CA first (build-ceiling leg): $ceil_a_bar"
    [ "$ceil_a_bar" = "Point A: 100 317 100" ] \
        || fail "the build-ceiling leg read '$ceil_a_bar' after committing CA, expected 'Point A: 100 317 100'"
    # Preview frame: level stone stand due south of CB, within reach of
    # its centre, no click. Looking north is the proven brown-free aim.
    ctl command "execute in minecraft:overworld run setblock 105 317 109 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:overworld run tp @s 105.5 318 109.5" >/dev/null
    ctl wait 2
    ctl look-at 105.5 319.5 105.5 >/dev/null || fail "cannot aim the crosshair at CB (build-ceiling preview frame)"
    ctl wait 4
    ceil_json=$(ctl looking-at 2>/dev/null)
    ceil_pos=$(printf '%s\n' "$ceil_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    ceil_looking=$(printf '%s\n' "$ceil_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "build-ceiling preview frame camera looking at: $ceil_looking (pos $ceil_pos)"
    [ "$ceil_pos" = "[105,319,105]" ] \
        || fail "the build-ceiling preview frame's crosshair is on pos '$ceil_pos' ($ceil_looking), expected [105,319,105] (block CB)"
    ceil_pre_bar=$(action_bar)
    echo "action bar after aiming at CB without clicking (build-ceiling leg): $ceil_pre_bar"
    [ "$ceil_pre_bar" = "Point A: 100 317 100" ] \
        || fail "the build-ceiling leg read '$ceil_pre_bar' after aiming at CB, expected only 'Point A: 100 317 100' (no click may commit anything)"
    rm -f "$CEIL_PREVIEW_PNG"
    ctl screenshot "$CEIL_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (build-ceiling preview frame)"
    [ -s "$CEIL_PREVIEW_PNG" ] || fail "no build-ceiling preview screenshot was written to $CEIL_PREVIEW_PNG"
    echo "build-ceiling preview screenshot: $CEIL_PREVIEW_PNG ($(stat -c %s "$CEIL_PREVIEW_PNG") bytes)"
    # Bounded pose retry (the world-minimum slice's lesson): the held
    # tape's bob pose can put its brown handle in the counted band on one
    # capture. Re-aim and recapture, at most 6 times; the final frame is
    # asserted below with unchanged thresholds. The bar was already read
    # above, so the retries do not affect its window.
    ceil_tries=0
    while [ "$ceil_tries" -lt 6 ]; do
        ceil_now=$(python3 "$PORT/tools/count-colours.py" "$CEIL_PREVIEW_PNG") || fail "the build-ceiling preview PNG could not be parsed (pose retry)"
        ceil_brown_now=$(field brown "$ceil_now")
        [ "$ceil_brown_now" -lt 40 ] && break
        ceil_tries=$((ceil_tries + 1))
        echo "build-ceiling preview frame pose retry $ceil_tries: brown=$ceil_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at 105.5 319.5 105.5 >/dev/null || fail "cannot re-aim the crosshair at CB (build-ceiling preview pose retry)"
        ctl wait 4
        rm -f "$CEIL_PREVIEW_PNG"
        ctl screenshot "$CEIL_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (build-ceiling preview frame, pose retry)"
        [ -s "$CEIL_PREVIEW_PNG" ] || fail "no build-ceiling preview screenshot was written to $CEIL_PREVIEW_PNG (pose retry)"
        echo "build-ceiling preview screenshot after pose retry $ceil_tries: $CEIL_PREVIEW_PNG ($(stat -c %s "$CEIL_PREVIEW_PNG") bytes)"
    done
    ctl command "execute in minecraft:overworld run setblock 105 317 109 minecraft:air" >/dev/null
    ctl wait 2
    # Click CB to finish: stone stand due south (feet 318, eye ~319.6 vs
    # CB centre 319.5) against CB's south face.
    ctl command "execute in minecraft:overworld run setblock 105 317 106 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:overworld run tp @s 105.5 318 106.5" >/dev/null
    ctl wait 2
    ctl interact 105 319 105 south >/dev/null || fail "cannot click block CB (build-ceiling leg, finish)"
    ctl wait 3
    ceil_bar=$(action_bar)
    echo "action bar after clicking CB to finish (build-ceiling leg): $ceil_bar"
    [ "$ceil_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the build-ceiling click read '$ceil_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)'"
    ctl command "execute in minecraft:overworld run setblock 105 317 106 minecraft:air" >/dev/null
    ctl wait 2
    # Finished frame: stone stand due south, aimed at the centre.
    ctl command "execute in minecraft:overworld run setblock 102 317 110 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:overworld run tp @s 102.5 318 110.5" >/dev/null
    ctl wait 6
    ctl look-at 103.0 316.5 103.0 >/dev/null || fail "cannot aim the camera at the build-ceiling diagonal box (finished frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$CEIL_PNG"
    ctl screenshot "$CEIL_PNG" >/dev/null || fail "ctl screenshot failed (build-ceiling finished frame)"
    [ -s "$CEIL_PNG" ] || fail "no build-ceiling finished screenshot was written to $CEIL_PNG"
    echo "build-ceiling finished screenshot: $CEIL_PNG ($(stat -c %s "$CEIL_PNG") bytes)"
    # Bounded pose retry on the finished capture, as above.
    ceil_tries=0
    while [ "$ceil_tries" -lt 6 ]; do
        ceil_now=$(python3 "$PORT/tools/count-colours.py" "$CEIL_PNG") || fail "the build-ceiling finished PNG could not be parsed (pose retry)"
        ceil_brown_now=$(field brown "$ceil_now")
        [ "$ceil_brown_now" -lt 40 ] && break
        ceil_tries=$((ceil_tries + 1))
        echo "build-ceiling finished frame pose retry $ceil_tries: brown=$ceil_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at 103.0 316.5 103.0 >/dev/null || fail "cannot re-aim the camera at the build-ceiling diagonal box (pose retry)"
        ctl wait 4
        rm -f "$CEIL_PNG"
        ctl screenshot "$CEIL_PNG" >/dev/null || fail "ctl screenshot failed (build-ceiling finished frame, pose retry)"
        [ -s "$CEIL_PNG" ] || fail "no build-ceiling finished screenshot was written to $CEIL_PNG (pose retry)"
        echo "build-ceiling finished screenshot after pose retry $ceil_tries: $CEIL_PNG ($(stat -c %s "$CEIL_PNG") bytes)"
    done
    ceil_pre_count=$(python3 "$PORT/tools/count-colours.py" "$CEIL_PREVIEW_PNG") || fail "the build-ceiling preview PNG could not be parsed"
    echo "parsed build-ceiling preview frame (aim CB, no click): $ceil_pre_count"
    ceil_pre_green=$(field green "$ceil_pre_count")
    ceil_count=$(python3 "$PORT/tools/count-colours.py" "$CEIL_PNG") || fail "the build-ceiling finished PNG could not be parsed"
    echo "parsed build-ceiling finished frame (clicked CB): $ceil_count"
    ceil_green=$(field green "$ceil_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$ceil_pre_green" -lt 40 ] && [ "$ceil_green" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the build-ceiling frames still carry GREEN (preview green=$ceil_pre_green; finished green=$ceil_green): the counter is not measuring the draw"
        for fam in red yellow magenta orange lime pink light_blue purple brown blue cyan; do
            v=$(field "$fam" "$ceil_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the build-ceiling preview frame carries $v $fam pixels (expected < 40; frame: $ceil_pre_count)"
            v=$(field "$fam" "$ceil_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the build-ceiling finished frame carries $v $fam pixels (expected < 40; frame: $ceil_count)"
        done
        echo "selftest observation (build-ceiling): with submit_custom_geometry skipped neither frame holds GREEN (preview green=$ceil_pre_green; finished green=$ceil_green), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the build-ceiling draw was skipped and no frame carried GREEN, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$ceil_pre_green" -ge 40 ] \
        || fail "the build-ceiling preview frame (aim CB, no click) put only $ceil_pre_green GREEN pixels on screen (expected >= 40; frame: $ceil_pre_count)"
    [ "$ceil_green" -ge 40 ] \
        || fail "the build-ceiling finished frame put only $ceil_green GREEN pixels on screen (expected >= 40; frame: $ceil_count)"
    for fam in red yellow magenta orange lime pink light_blue purple brown blue cyan; do
        v=$(field "$fam" "$ceil_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the build-ceiling preview frame carries $v $fam pixels besides green=$ceil_pre_green (expected < 40; frame: $ceil_pre_count)"
        v=$(field "$fam" "$ceil_count")
        [ "$v" -lt 40 ] \
            || fail "the build-ceiling finished frame carries $v $fam pixels besides green=$ceil_green (expected < 40; frame: $ceil_count)"
    done
    echo "BUILD-CEILING RANDOM: preview aimed at CB carries GREEN ($ceil_pre_green pixels) with the bar still only '$ceil_pre_bar'; clicking CB finished it ('$ceil_bar') and the build-ceiling diagonal box [6,3,6] carries GREEN again ($ceil_green pixels), every other saturated family < 40"
    # Restore the only-A state the world-minimum leg expects: remove the
    # finished stand stone, sneak-clear the finished build-ceiling box
    # (clicking its start CA), remove CB/CA, restart point A (fresh bar
    # window).
    ctl command "execute in minecraft:overworld run setblock 102 317 110 minecraft:air" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:overworld run tp @s 100.5 316 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (build-ceiling restore)"
    ctl interact 100 317 100 south >/dev/null || fail "cannot sneak-click block CA (build-ceiling restore)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    ceil2_cleared=$(action_bar)
    echo "action bar after the sneak click (build-ceiling restore): $ceil2_cleared"
    [ "$ceil2_cleared" = "Measurement cleared" ] || fail "the build-ceiling restore read '$ceil2_cleared', expected 'Measurement cleared'"
    ctl command "execute in minecraft:overworld run setblock 105 319 105 minecraft:air" >/dev/null
    ctl command "execute in minecraft:overworld run setblock 100 317 100 minecraft:air" >/dev/null
    ctl wait 4
    cli_click 100 100
    ceil_restored=$(action_bar)
    echo "action bar after restarting point A (build-ceiling restore): $ceil_restored"
    [ "$ceil_restored" = "Point A: 100 64 100" ] || fail "the build-ceiling restore point A read '$ceil_restored', expected 'Point A: 100 64 100'"
fi

# ---------------------------------------------------------------------------
# World-minimum diagonal box (CONFIGURED=2 only): every box proven so far has
# a centre at y >= -58.5, five blocks above the Overworld `min_y` of -64
# (`horizon-world/src/dimension_type.rs:152`), so a box whose floor block
# sits on the world minimum -- where a section-index or clamp slip would
# show as a wrong dye or a missing box -- is unproven in game. WA
# (100,-63,100) is committed first (`Point A: 100 -63 100`), then WB
# (105,-62,105) is aimed at without clicking (preview), then clicked to
# finish: extent [100,-63,100]..[106,-61,106], centre [103.0, -62.0, 103.0],
# lengths [6,2,6] -- in the **Overworld** (the End's `min_y` is 0 at this
# pin, `:227`). Seed re-derived from the code (`DrawBox::seed`,
# `src/runtime.rs:626-648`: FNV-1a over the centre components' and lengths'
# bytes finished with Murmur3 `fmix64`; `LineColour::Random` indexes
# `Dye::ALL` by `seed % 16`, `src/runtime.rs:436`; `ALL[5] = Lime`):
# `0xb5c2416f37020175`, % 16 = 5 -> LIME. The same recomputation reproduces
# the seven known pins (LIGHT_BLUE `0x7568ec072295d0d3`, PINK
# `0xd0fe5a6217750e56`, GREEN `0xc6d2c04b71d248ed`, MAGENTA
# `0x64328555b2a271a2`, diagonal GREEN `0x17d1c24e0897e06d`, LIME
# `0xe248bc1521b3aa35`, CYAN `0x0589d641105d9149`). Distance
# sqrt(25+1+25) = 7.141... -> `7.1`. Own arena at the world bottom (`fill`
# stone floor at y=-64, `setblock` WA/WB + read-backs polled after
# teleporting onto the floor -- the negative-Y slice's client-sync lesson:
# `ctl block` reports the client's synced sections). Preview aims at WB
# from a due-south stand **on the floor itself** (feet -63, eye ~-61.4 vs
# WB centre -61.5 -- looking north, the proven brown-free level aim); the
# WB click uses the proven 1.5-south stand (105.5,-63,106.5); the finished
# frame uses the proven level south stand translated to this box
# (102.5,-62,110.5, aimed at the centre [103.0,-62.0,103.0]). Both captures
# carry the bounded pose retry (re-aim + short wait, <=6 captures, final
# frame asserted with unchanged thresholds) the negative-Y slice proved
# for its finished frame. This leg runs eighth under CONFIGURED=2 (after
# the dimpreview, dimension-reset, nether, allnegative, negative large-magnitude, large-magnitude and build-ceiling legs above) so its
# SELFTEST exit is its own verdict; afterwards the finished box is
# sneak-cleared, WB/WA removed and point A (100,64,100) restarted,
# restoring exactly the only-A state the negative-Y leg below expects.
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    WMIN_PREVIEW_PNG=${WMIN_PREVIEW_PNG:-$EVIDENCE/box-worldmin-preview.png}
    WMIN_PNG=${WMIN_PNG:-$EVIDENCE/box-worldmin-finished.png}
    echo "== world-minimum RANDOM leg: own arena floor at y=-64 (94..111); stone WA (100,-63,100) and WB (105,-62,105); sneak-clear the interim A, commit WA first (Point A: 100 -63 100), aim at WB without clicking (preview LIME), read the bar, then click WB to finish (Distance 7.1, X: 5, Y: 1, Z: 5) =="
    # Enter the Overworld above the arena XZ first (the End's min_y is 0):
    # `ctl block` reads the player's current dimension.
    ctl command "execute in minecraft:overworld run tp @s 100.5 80 100.5" >/dev/null
    ctl wait 10
    wmin_found=false
    for _ in $(seq 1 120); do
        ctl wait 2 >/dev/null
        if [ "$(ctl block 100 -64 100 | jq -r '.loaded // false')" = true ]; then
            wmin_found=true
            break
        fi
    done
    [ "$wmin_found" = true ] || fail "the world-minimum arena chunk never loaded"
    ctl command "execute in minecraft:overworld run fill 94 -64 94 111 -64 111 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run fill 94 -63 94 111 -57 111 minecraft:air" >/dev/null
    ctl command "execute in minecraft:overworld run setblock 100 -63 100 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run setblock 105 -62 105 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run kill @e[type=!player]" >/dev/null
    ctl wait 6
    # Teleport onto the built floor now, so the client's y=-64 section
    # syncs before the read-back poll (the negative-Y slice's lesson).
    ctl command "execute in minecraft:overworld run tp @s 100.5 -62 100.5" >/dev/null
    ctl wait 4
    wmin_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block 100 -63 100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block 105 -62 105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block 102 -64 102 | jq -r '.block')" = "minecraft:stone" ]; then
            wmin_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$wmin_ok" = true ] || fail "the world-minimum arena blocks never read back as stone (WA=$(ctl block 100 -63 100 | jq -r '.block'), WB=$(ctl block 105 -62 105 | jq -r '.block'), floor=$(ctl block 102 -64 102 | jq -r '.block'))"
    echo "world-minimum arena read-backs: WA (100,-63,100)=$(ctl block 100 -63 100 | jq -r '.block'), WB (105,-62,105)=$(ctl block 105 -62 105 | jq -r '.block'), floor (102,-64,102)=$(ctl block 102 -64 102 | jq -r '.block')"
    # Sneak-clear the interim unfinished A committed above.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (world-minimum-leg clear)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (world-minimum-leg clear)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    wmin_cleared=$(action_bar)
    echo "action bar after sneak-clearing the interim A (world-minimum leg): $wmin_cleared"
    [ "$wmin_cleared" = "Measurement cleared" ] || fail "the world-minimum-leg clear read '$wmin_cleared', expected 'Measurement cleared'"
    # Commit WA first: proven 1.5-south stand against WA's south face.
    ctl command "execute in minecraft:overworld run tp @s 100.5 -63 101.5" >/dev/null
    ctl wait 2
    ctl interact 100 -63 100 south >/dev/null || fail "cannot click block WA (world-minimum leg, first point)"
    ctl wait 3
    wmin_a_bar=$(action_bar)
    echo "action bar after committing WA first (world-minimum leg): $wmin_a_bar"
    [ "$wmin_a_bar" = "Point A: 100 -63 100" ] \
        || fail "the world-minimum leg read '$wmin_a_bar' after committing WA, expected 'Point A: 100 -63 100'"
    # Preview frame: due-south stand on the floor itself, within reach of
    # WB's centre, no click. Looking north is the proven brown-free aim.
    ctl command "execute in minecraft:overworld run tp @s 105.5 -63 108.5" >/dev/null
    ctl wait 2
    ctl look-at 105.5 -61.5 105.5 >/dev/null || fail "cannot aim the crosshair at WB (world-minimum preview frame)"
    ctl wait 4
    wmin_json=$(ctl looking-at 2>/dev/null)
    wmin_pos=$(printf '%s\n' "$wmin_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    wmin_looking=$(printf '%s\n' "$wmin_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "world-minimum preview frame camera looking at: $wmin_looking (pos $wmin_pos)"
    [ "$wmin_pos" = "[105,-62,105]" ] \
        || fail "the world-minimum preview frame's crosshair is on pos '$wmin_pos' ($wmin_looking), expected [105,-62,105] (block WB)"
    wmin_pre_bar=$(action_bar)
    echo "action bar after aiming at WB without clicking (world-minimum leg): $wmin_pre_bar"
    [ "$wmin_pre_bar" = "Point A: 100 -63 100" ] \
        || fail "the world-minimum leg read '$wmin_pre_bar' after aiming at WB, expected only 'Point A: 100 -63 100' (no click may commit anything)"
    rm -f "$WMIN_PREVIEW_PNG"
    ctl screenshot "$WMIN_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (world-minimum preview frame)"
    [ -s "$WMIN_PREVIEW_PNG" ] || fail "no world-minimum preview screenshot was written to $WMIN_PREVIEW_PNG"
    echo "world-minimum preview screenshot: $WMIN_PREVIEW_PNG ($(stat -c %s "$WMIN_PREVIEW_PNG") bytes)"
    # Bounded pose retry (the negative-Y slice's finished-frame lesson):
    # the held tape's bob pose can put its brown handle in the counted
    # band on one capture. Re-aim and recapture, at most 6 times; the
    # final frame is asserted below with unchanged thresholds. The bar
    # was already read above, so the retries do not affect its window.
    wmin_tries=0
    while [ "$wmin_tries" -lt 6 ]; do
        wmin_now=$(python3 "$PORT/tools/count-colours.py" "$WMIN_PREVIEW_PNG") || fail "the world-minimum preview PNG could not be parsed (pose retry)"
        wmin_brown_now=$(field brown "$wmin_now")
        [ "$wmin_brown_now" -lt 40 ] && break
        wmin_tries=$((wmin_tries + 1))
        echo "world-minimum preview frame pose retry $wmin_tries: brown=$wmin_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at 105.5 -61.5 105.5 >/dev/null || fail "cannot re-aim the crosshair at WB (world-minimum preview pose retry)"
        ctl wait 4
        rm -f "$WMIN_PREVIEW_PNG"
        ctl screenshot "$WMIN_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (world-minimum preview frame, pose retry)"
        [ -s "$WMIN_PREVIEW_PNG" ] || fail "no world-minimum preview screenshot was written to $WMIN_PREVIEW_PNG (pose retry)"
        echo "world-minimum preview screenshot after pose retry $wmin_tries: $WMIN_PREVIEW_PNG ($(stat -c %s "$WMIN_PREVIEW_PNG") bytes)"
    done
    # Click WB to finish: proven 1.5-south stand against WB's south face.
    ctl command "execute in minecraft:overworld run tp @s 105.5 -63 106.5" >/dev/null
    ctl wait 2
    ctl interact 105 -62 105 south >/dev/null || fail "cannot click block WB (world-minimum leg, finish)"
    ctl wait 3
    wmin_bar=$(action_bar)
    echo "action bar after clicking WB to finish (world-minimum leg): $wmin_bar"
    [ "$wmin_bar" = "Distance: 7.1 blocks (X: 5, Y: 1, Z: 5)" ] \
        || fail "the world-minimum click read '$wmin_bar', expected 'Distance: 7.1 blocks (X: 5, Y: 1, Z: 5)'"
    # Finished frame: proven level south stand, aimed at the centre.
    ctl command "execute in minecraft:overworld run tp @s 102.5 -62 110.5" >/dev/null
    ctl wait 6
    ctl look-at 103.0 -62.0 103.0 >/dev/null || fail "cannot aim the camera at the world-minimum diagonal box (finished frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$WMIN_PNG"
    ctl screenshot "$WMIN_PNG" >/dev/null || fail "ctl screenshot failed (world-minimum finished frame)"
    [ -s "$WMIN_PNG" ] || fail "no world-minimum finished screenshot was written to $WMIN_PNG"
    echo "world-minimum finished screenshot: $WMIN_PNG ($(stat -c %s "$WMIN_PNG") bytes)"
    # Bounded pose retry on the finished capture, as above. The trigger
    # also fires on green >= 40 (the negfaraway slice's measured trap,
    # attempt 1: green=183 anti-alias fringe beside lime=2748, brown=35);
    # the final frame is still asserted with unchanged thresholds below.
    wmin_tries=0
    while [ "$wmin_tries" -lt 6 ]; do
        wmin_now=$(python3 "$PORT/tools/count-colours.py" "$WMIN_PNG") || fail "the world-minimum finished PNG could not be parsed (pose retry)"
        wmin_brown_now=$(field brown "$wmin_now")
        wmin_green_now=$(field green "$wmin_now")
        [ "$wmin_brown_now" -lt 40 ] && [ "$wmin_green_now" -lt 40 ] && break
        wmin_tries=$((wmin_tries + 1))
        echo "world-minimum finished frame pose retry $wmin_tries: brown=$wmin_brown_now green=$wmin_green_now in the counted band; re-aiming and recapturing"
        ctl look-at 103.0 -62.0 103.0 >/dev/null || fail "cannot re-aim the camera at the world-minimum diagonal box (pose retry)"
        ctl wait 4
        rm -f "$WMIN_PNG"
        ctl screenshot "$WMIN_PNG" >/dev/null || fail "ctl screenshot failed (world-minimum finished frame, pose retry)"
        [ -s "$WMIN_PNG" ] || fail "no world-minimum finished screenshot was written to $WMIN_PNG (pose retry)"
        echo "world-minimum finished screenshot after pose retry $wmin_tries: $WMIN_PNG ($(stat -c %s "$WMIN_PNG") bytes)"
    done
    wmin_pre_count=$(python3 "$PORT/tools/count-colours.py" "$WMIN_PREVIEW_PNG") || fail "the world-minimum preview PNG could not be parsed"
    echo "parsed world-minimum preview frame (aim WB, no click): $wmin_pre_count"
    wmin_pre_lime=$(field lime "$wmin_pre_count")
    wmin_count=$(python3 "$PORT/tools/count-colours.py" "$WMIN_PNG") || fail "the world-minimum finished PNG could not be parsed"
    echo "parsed world-minimum finished frame (clicked WB): $wmin_count"
    wmin_lime=$(field lime "$wmin_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$wmin_pre_lime" -lt 40 ] && [ "$wmin_lime" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the world-minimum frames still carry LIME (preview lime=$wmin_pre_lime; finished lime=$wmin_lime): the counter is not measuring the draw"
        for fam in red yellow magenta orange pink light_blue purple brown blue green cyan; do
            v=$(field "$fam" "$wmin_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the world-minimum preview frame carries $v $fam pixels (expected < 40; frame: $wmin_pre_count)"
            v=$(field "$fam" "$wmin_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the world-minimum finished frame carries $v $fam pixels (expected < 40; frame: $wmin_count)"
        done
        echo "selftest observation (world-minimum): with submit_custom_geometry skipped neither frame holds LIME (preview lime=$wmin_pre_lime; finished lime=$wmin_lime), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the world-minimum draw was skipped and no frame carried LIME, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$wmin_pre_lime" -ge 40 ] \
        || fail "the world-minimum preview frame (aim WB, no click) put only $wmin_pre_lime LIME pixels on screen (expected >= 40; frame: $wmin_pre_count)"
    [ "$wmin_lime" -ge 40 ] \
        || fail "the world-minimum finished frame put only $wmin_lime LIME pixels on screen (expected >= 40; frame: $wmin_count)"
    for fam in red yellow magenta orange pink light_blue purple brown blue green cyan; do
        v=$(field "$fam" "$wmin_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the world-minimum preview frame carries $v $fam pixels besides lime=$wmin_pre_lime (expected < 40; frame: $wmin_pre_count)"
        v=$(field "$fam" "$wmin_count")
        [ "$v" -lt 40 ] \
            || fail "the world-minimum finished frame carries $v $fam pixels besides lime=$wmin_lime (expected < 40; frame: $wmin_count)"
    done
    echo "WORLD-MINIMUM RANDOM: preview aimed at WB carries LIME ($wmin_pre_lime pixels) with the bar still only '$wmin_pre_bar'; clicking WB finished it ('$wmin_bar') and the world-minimum diagonal box [6,2,6] carries LIME again ($wmin_lime pixels), every other saturated family < 40"
    # Restore the only-A state the negative-Y leg expects: sneak-clear the
    # finished world-minimum box (clicking its start WA), remove WB/WA,
    # restart point A (fresh bar window).
    ctl command "execute in minecraft:overworld run tp @s 100.5 -63 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (world-minimum restore)"
    ctl interact 100 -63 100 south >/dev/null || fail "cannot sneak-click block WA (world-minimum restore)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    wmin2_cleared=$(action_bar)
    echo "action bar after the sneak click (world-minimum restore): $wmin2_cleared"
    [ "$wmin2_cleared" = "Measurement cleared" ] || fail "the world-minimum restore read '$wmin2_cleared', expected 'Measurement cleared'"
    ctl command "execute in minecraft:overworld run setblock 105 -62 105 minecraft:air" >/dev/null
    ctl command "execute in minecraft:overworld run setblock 100 -63 100 minecraft:air" >/dev/null
    ctl wait 4
    cli_click 100 100
    wmin_restored=$(action_bar)
    echo "action bar after restarting point A (world-minimum restore): $wmin_restored"
    [ "$wmin_restored" = "Point A: 100 64 100" ] || fail "the world-minimum restore point A read '$wmin_restored', expected 'Point A: 100 64 100'"
fi

# ---------------------------------------------------------------------------
# Negative-Y diagonal box (CONFIGURED=2 only): every box proven so far has a
# positive Y centre (64.5/65.5), so `DrawBox::seed` over a negative Y `f64`
# component's sign bit (`src/runtime.rs:626-648`, FNV-1a over the centre
# components' `to_bits().to_le_bytes()`) is the last unproven seed component.
# NYA (100,-60,100) is committed first (`Point A: 100 -60 100`), then NYB
# (105,-58,105) is aimed at without clicking (preview), then clicked to
# finish: extent [100,-60,100]..[106,-57,106], centre [103.0, -58.5, 103.0],
# lengths [6,3,6] -- in the **Overworld**, not the End: the End dimension's
# `min_y` is 0 at this pin (`horizon-world/src/dimension_type.rs:227`;
# Overworld -64 at :152), so a y=-61 floor in the End never holds a block
# or the player (attempts 1-3, `var/migration/negativey-attempt{1,2,3}/`:
# fill/setblock confirmed in chat, player fell out of the world onto the
# "floor"). The seed/product being proven are dimension-independent.
# Seed re-derived from the code (Python `struct` packing
# of the constants, reproducing the six known pins LIGHT_BLUE
# `0x7568ec072295d0d3`, PINK `0xd0fe5a6217750e56`, GREEN `0xc6d2c04b71d248ed`,
# MAGENTA `0x64328555b2a271a2`, diagonal GREEN `0x17d1c24e0897e06d`, LIME
# `0xe248bc1521b3aa35`): `0x0589d641105d9149`, % 16 = 9 -> CYAN
# (`Dye::ALL[9]`). Distance sqrt(25+4+25) = 7.348... -> `7.3`. Own arena at
# negative Y (`fill` stone floor at y=-61, `setblock` NYA/NYB + read-backs)
# because the y=63 arenas do not cover it. Preview aims at NYB from a level
# stone stand due south (stone at (105,-60,109), eye ~-57.4 vs NYB centre
# -57.5 -- looking north, the proven brown-free level aim; the negative
# slice measured brown=2044 from a due-west stand looking east); the NYB
# click uses the proven 1.5-south stand (105.5,-60,106.5); the finished
# frame uses the proven level south stand translated to this box
# (102.5,-58,110.5, aimed at the centre [103.0,-58.5,103.0]).
# This leg runs ninth under CONFIGURED=2 (after the dimpreview, dimension-reset, nether, allnegative, negative large-magnitude, large-magnitude, build-ceiling and world-minimum legs above) so its SELFTEST exit is its own
# verdict; afterwards the finished box is sneak-cleared, NYB/NYA removed and
# point A (100,64,100) restarted, restoring exactly the only-A state the
# negative leg below expects.
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    NEGY_PREVIEW_PNG=${NEGY_PREVIEW_PNG:-$EVIDENCE/box-negativey-preview.png}
    NEGY_PNG=${NEGY_PNG:-$EVIDENCE/box-negativey-finished.png}
    echo "== negative-Y RANDOM leg: own arena floor at y=-61 (94..111); stone NYA (100,-60,100) and NYB (105,-58,105); sneak-clear the interim A, commit NYA first (Point A: 100 -60 100), aim at NYB without clicking (preview CYAN), read the bar, then click NYB to finish (Distance 7.3, X: 5, Y: 2, Z: 5) =="
    # Build the floor BEFORE teleporting down to it, but read back only
    # AFTER teleporting (attempts 1-2, kept in
    # `var/migration/negativey-attempt1/` and `negativey-attempt2/`):
    # teleporting to y=-59 before the fill put the player in the void and
    # he fell out of the world; and polling the read-backs from the
    # positive arena (attempt 2: fill/setblock confirmed in chat) read
    # `air` throughout, because `ctl block` reports the client's synced
    # sections and the y=-61 section is not synced to a player 126 blocks
    # above it. The XZ chunk column (100,100) is already loaded from the
    # positive arena, so the `loaded` poll works from there; the stone
    # poll runs after the teleport onto the built floor.
    # Enter the Overworld above the arena XZ first (see the dimension note
    # above): `ctl block` reads the player's current dimension.
    ctl command "execute in minecraft:overworld run tp @s 100.5 80 100.5" >/dev/null
    ctl wait 10
    negy_found=false
    for _ in $(seq 1 120); do
        ctl wait 2 >/dev/null
        if [ "$(ctl block 100 -61 100 | jq -r '.loaded // false')" = true ]; then
            negy_found=true
            break
        fi
    done
    [ "$negy_found" = true ] || fail "the negative-Y arena chunk never loaded"
    ctl command "execute in minecraft:overworld run fill 94 -61 94 111 -61 111 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run fill 94 -60 94 111 -54 111 minecraft:air" >/dev/null
    ctl command "execute in minecraft:overworld run setblock 100 -60 100 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run setblock 105 -58 105 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:overworld run kill @e[type=!player]" >/dev/null
    ctl wait 6
    # Teleport onto the built floor now (see the ordering note above), so
    # the client's y=-61 section syncs before the read-back poll.
    ctl command "execute in minecraft:overworld run tp @s 100.5 -59 100.5" >/dev/null
    ctl wait 4
    negy_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block 100 -60 100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block 105 -58 105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block 102 -61 102 | jq -r '.block')" = "minecraft:stone" ]; then
            negy_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$negy_ok" = true ] || fail "the negative-Y arena blocks never read back as stone (NYA=$(ctl block 100 -60 100 | jq -r '.block'), NYB=$(ctl block 105 -58 105 | jq -r '.block'), floor=$(ctl block 102 -61 102 | jq -r '.block'))"
    echo "negative-Y arena read-backs: NYA (100,-60,100)=$(ctl block 100 -60 100 | jq -r '.block'), NYB (105,-58,105)=$(ctl block 105 -58 105 | jq -r '.block'), floor (102,-61,102)=$(ctl block 102 -61 102 | jq -r '.block')"
    # Sneak-clear the interim unfinished A committed above.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (negative-Y-leg clear)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (negative-Y-leg clear)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    negy_cleared=$(action_bar)
    echo "action bar after sneak-clearing the interim A (negative-Y leg): $negy_cleared"
    [ "$negy_cleared" = "Measurement cleared" ] || fail "the negative-Y-leg clear read '$negy_cleared', expected 'Measurement cleared'"
    # Commit NYA first: proven 1.5-south stand against NYA's south face.
    ctl command "execute in minecraft:overworld run tp @s 100.5 -60 101.5" >/dev/null
    ctl wait 2
    ctl interact 100 -60 100 south >/dev/null || fail "cannot click block NYA (negative-Y leg, first point)"
    ctl wait 3
    negy_a_bar=$(action_bar)
    echo "action bar after committing NYA first (negative-Y leg): $negy_a_bar"
    [ "$negy_a_bar" = "Point A: 100 -60 100" ] \
        || fail "the negative-Y leg read '$negy_a_bar' after committing NYA, expected 'Point A: 100 -60 100'"
    # Preview frame: level stand on a stone due south of NYB, within reach of
    # its centre, no click. Looking north is the proven brown-free aim.
    ctl command "execute in minecraft:overworld run setblock 105 -60 109 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:overworld run tp @s 105.5 -59 109.5" >/dev/null
    ctl wait 2
    ctl look-at 105.5 -57.5 105.5 >/dev/null || fail "cannot aim the crosshair at NYB (negative-Y preview frame)"
    ctl wait 4
    negy_json=$(ctl looking-at 2>/dev/null)
    negy_pos=$(printf '%s\n' "$negy_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    negy_looking=$(printf '%s\n' "$negy_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "negative-Y preview frame camera looking at: $negy_looking (pos $negy_pos)"
    [ "$negy_pos" = "[105,-58,105]" ] \
        || fail "the negative-Y preview frame's crosshair is on pos '$negy_pos' ($negy_looking), expected [105,-58,105] (block NYB)"
    negy_pre_bar=$(action_bar)
    echo "action bar after aiming at NYB without clicking (negative-Y leg): $negy_pre_bar"
    [ "$negy_pre_bar" = "Point A: 100 -60 100" ] \
        || fail "the negative-Y leg read '$negy_pre_bar' after aiming at NYB, expected only 'Point A: 100 -60 100' (no click may commit anything)"
    rm -f "$NEGY_PREVIEW_PNG"
    ctl screenshot "$NEGY_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (negative-Y preview frame)"
    [ -s "$NEGY_PREVIEW_PNG" ] || fail "no negative-Y preview screenshot was written to $NEGY_PREVIEW_PNG"
    echo "negative-Y preview screenshot: $NEGY_PREVIEW_PNG ($(stat -c %s "$NEGY_PREVIEW_PNG") bytes)"
    ctl command "execute in minecraft:overworld run setblock 105 -60 109 minecraft:air" >/dev/null
    ctl wait 2
    # Click NYB to finish: proven 1.5-south stand against NYB's south face.
    ctl command "execute in minecraft:overworld run tp @s 105.5 -60 106.5" >/dev/null
    ctl wait 2
    ctl interact 105 -58 105 south >/dev/null || fail "cannot click block NYB (negative-Y leg, finish)"
    ctl wait 3
    negy_bar=$(action_bar)
    echo "action bar after clicking NYB to finish (negative-Y leg): $negy_bar"
    [ "$negy_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the negative-Y click read '$negy_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)'"
    # Finished frame: proven level south stand, aimed at the centre.
    ctl command "execute in minecraft:overworld run tp @s 102.5 -58 110.5" >/dev/null
    ctl wait 6
    ctl look-at 103.0 -58.5 103.0 >/dev/null || fail "cannot aim the camera at the negative-Y diagonal box (finished frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$NEGY_PNG"
    ctl screenshot "$NEGY_PNG" >/dev/null || fail "ctl screenshot failed (negative-Y finished frame)"
    [ -s "$NEGY_PNG" ] || fail "no negative-Y finished screenshot was written to $NEGY_PNG"
    echo "negative-Y finished screenshot: $NEGY_PNG ($(stat -c %s "$NEGY_PNG") bytes)"
    # Bounded pose retry (the reversed slice's far-width lesson): the held
    # tape's bob pose can put its brown handle in the counted band on one
    # capture (attempt 4: brown=391 with cyan already correct at 1333).
    # Re-aim and recapture, at most 6 times; the final frame is asserted
    # below with unchanged thresholds. It also fires on a red anti-alias
    # fringe >= 40 beside the cyan box (the negfaraway slice's world-minimum
    # lesson; measured in the distincttwin slice's attempt 1: red=576 beside
    # cyan=2769, cyan already correct).
    negy_tries=0
    while [ "$negy_tries" -lt 6 ]; do
        negy_now=$(python3 "$PORT/tools/count-colours.py" "$NEGY_PNG") || fail "the negative-Y finished PNG could not be parsed (pose retry)"
        negy_brown_now=$(field brown "$negy_now")
        negy_red_now=$(field red "$negy_now")
        [ "$negy_brown_now" -lt 40 ] && [ "$negy_red_now" -lt 40 ] && break
        negy_tries=$((negy_tries + 1))
        echo "negative-Y finished frame pose retry $negy_tries: brown=$negy_brown_now red=$negy_red_now in the counted band; re-aiming and recapturing"
        ctl look-at 103.0 -58.5 103.0 >/dev/null || fail "cannot re-aim the camera at the negative-Y diagonal box (pose retry)"
        ctl wait 4
        rm -f "$NEGY_PNG"
        ctl screenshot "$NEGY_PNG" >/dev/null || fail "ctl screenshot failed (negative-Y finished frame, pose retry)"
        [ -s "$NEGY_PNG" ] || fail "no negative-Y finished screenshot was written to $NEGY_PNG (pose retry)"
        echo "negative-Y finished screenshot after pose retry $negy_tries: $NEGY_PNG ($(stat -c %s "$NEGY_PNG") bytes)"
    done
    negy_pre_count=$(python3 "$PORT/tools/count-colours.py" "$NEGY_PREVIEW_PNG") || fail "the negative-Y preview PNG could not be parsed"
    echo "parsed negative-Y preview frame (aim NYB, no click): $negy_pre_count"
    negy_pre_cyan=$(field cyan "$negy_pre_count")
    negy_count=$(python3 "$PORT/tools/count-colours.py" "$NEGY_PNG") || fail "the negative-Y finished PNG could not be parsed"
    echo "parsed negative-Y finished frame (clicked NYB): $negy_count"
    negy_cyan=$(field cyan "$negy_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$negy_pre_cyan" -lt 40 ] && [ "$negy_cyan" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the negative-Y frames still carry CYAN (preview cyan=$negy_pre_cyan; finished cyan=$negy_cyan): the counter is not measuring the draw"
        for fam in red yellow magenta orange lime pink light_blue purple brown blue green; do
            v=$(field "$fam" "$negy_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the negative-Y preview frame carries $v $fam pixels (expected < 40; frame: $negy_pre_count)"
            v=$(field "$fam" "$negy_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the negative-Y finished frame carries $v $fam pixels (expected < 40; frame: $negy_count)"
        done
        echo "selftest observation (negative-Y): with submit_custom_geometry skipped neither frame holds CYAN (preview cyan=$negy_pre_cyan; finished cyan=$negy_cyan), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the negative-Y draw was skipped and no frame carried CYAN, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$negy_pre_cyan" -ge 40 ] \
        || fail "the negative-Y preview frame (aim NYB, no click) put only $negy_pre_cyan CYAN pixels on screen (expected >= 40; frame: $negy_pre_count)"
    [ "$negy_cyan" -ge 40 ] \
        || fail "the negative-Y finished frame put only $negy_cyan CYAN pixels on screen (expected >= 40; frame: $negy_count)"
    for fam in red yellow magenta orange lime pink light_blue purple brown blue green; do
        v=$(field "$fam" "$negy_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the negative-Y preview frame carries $v $fam pixels besides cyan=$negy_pre_cyan (expected < 40; frame: $negy_pre_count)"
        v=$(field "$fam" "$negy_count")
        [ "$v" -lt 40 ] \
            || fail "the negative-Y finished frame carries $v $fam pixels besides cyan=$negy_cyan (expected < 40; frame: $negy_count)"
    done
    echo "NEGATIVE-Y RANDOM: preview aimed at NYB carries CYAN ($negy_pre_cyan pixels) with the bar still only '$negy_pre_bar'; clicking NYB finished it ('$negy_bar') and the negative-Y diagonal box [6,3,6] carries CYAN again ($negy_cyan pixels), every other saturated family < 40"
    # Restore the only-A state the negative leg expects: sneak-clear the
    # finished negative-Y box (clicking its start NYA), remove NYB/NYA,
    # restart point A (fresh bar window).
    ctl command "execute in minecraft:overworld run tp @s 100.5 -60 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (negative-Y restore)"
    ctl interact 100 -60 100 south >/dev/null || fail "cannot sneak-click block NYA (negative-Y restore)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    negy2_cleared=$(action_bar)
    echo "action bar after the sneak click (negative-Y restore): $negy2_cleared"
    [ "$negy2_cleared" = "Measurement cleared" ] || fail "the negative-Y restore read '$negy2_cleared', expected 'Measurement cleared'"
    ctl command "execute in minecraft:overworld run setblock 105 -58 105 minecraft:air" >/dev/null
    ctl command "execute in minecraft:overworld run setblock 100 -60 100 minecraft:air" >/dev/null
    ctl wait 4
    cli_click 100 100
    negy_restored=$(action_bar)
    echo "action bar after restarting point A (negative-Y restore): $negy_restored"
    [ "$negy_restored" = "Point A: 100 64 100" ] || fail "the negative-Y restore point A read '$negy_restored', expected 'Point A: 100 64 100'"
fi

# ---------------------------------------------------------------------------
# Negative-quadrant diagonal box (CONFIGURED=2 only): every box proven so
# far sits at positive centres 100..106, so `DrawBox::seed` over a negative
# centre component's `f64` bits (sign bit set, `src/runtime.rs:626-648`) is
# unproven in game. NA (-100,64,-100) is committed first (`Point A: -100 64
# -100`), then NB (-105,66,-105) is aimed at without clicking (preview),
# then clicked to finish: extent [-105,64,-105]..[-99,67,-99], centre
# [-102.0, 65.5, -102.0], lengths [6,3,6] -- seed re-derived from the code
# `0xe248bc1521b3aa35`, % 16 = 5 -> LIME (`Dye::ALL[5]`); the same
# recomputation reproduces the known pins (LIGHT_BLUE `0x7568ec072295d0d3`,
# PINK `0xd0fe5a6217750e56`, GREEN `0xc6d2c04b71d248ed`, MAGENTA
# `0x64328555b2a271a2`, diagonal GREEN `0x17d1c24e0897e06d`). Distance
# sqrt(25+4+25) = 7.348... -> `7.3`. Own negative arena (fill/setblock +
# read-backs) because the positive arena at 94..111 does not cover it.
# Preview aims at NB from a level stone stand due south (stone at
# (-105,64,-101), eye ~66.6 vs NB centre 66.5 -- looking north, the proven
# brown-free level aim; a due-west stand looking east measured brown=2044
# held-tape pixels in the counted band on attempt 1, kept in
# `var/migration/negative-attempt1/`); the NB
# click uses the proven 1.5-south stand (-104.5,64,-103.5); the finished
# frame uses the proven level south stand translated to the negative box
# (-102.5,66,-94.5, aimed at the centre [-102.0,65.5,-102.0]).
# This leg runs tenth under CONFIGURED=2 (after the dimpreview, dimension-reset, nether, allnegative, negative large-magnitude, large-magnitude, build-ceiling, world-minimum and negative-Y legs above) so
# its SELFTEST exit is its own
# verdict; afterwards the finished box is sneak-cleared, NB/NA removed and
# point A (100,64,100) restarted, restoring exactly the only-A state the
# mixed-sign leg below expects.
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    NEG_PREVIEW_PNG=${NEG_PREVIEW_PNG:-$EVIDENCE/box-negative-preview.png}
    NEG_PNG=${NEG_PNG:-$EVIDENCE/box-negative-finished.png}
    echo "== negative-quadrant RANDOM leg: own arena at (-110..-94); stone NA (-100,64,-100) and NB (-105,66,-105); sneak-clear the interim A, commit NA first (Point A: -100 64 -100), aim at NB without clicking (preview LIME), read the bar, then click NB to finish (Distance 7.3, X: 5, Y: 2, Z: 5) =="
    ctl command "execute in minecraft:the_end run tp @s -100.5 65 -100.5" >/dev/null
    neg_found=false
    for _ in $(seq 1 120); do
        ctl wait 2 >/dev/null
        if [ "$(ctl block -100 63 -100 | jq -r '.loaded // false')" = true ]; then
            neg_found=true
            break
        fi
    done
    [ "$neg_found" = true ] || fail "the negative-quadrant arena chunk never loaded"
    ctl command "execute in minecraft:the_end run fill -110 63 -110 -94 63 -94 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run fill -110 64 -110 -94 70 -94 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -100 64 -100 minecraft:stone" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -105 66 -105 minecraft:stone" >/dev/null
    ctl wait 6
    neg_ok=false
    for _ in $(seq 1 40); do
        if [ "$(ctl block -100 64 -100 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -105 66 -105 | jq -r '.block')" = "minecraft:stone" ] \
            && [ "$(ctl block -102 63 -102 | jq -r '.block')" = "minecraft:stone" ]; then
            neg_ok=true; break
        fi
        ctl wait 2 >/dev/null
    done
    [ "$neg_ok" = true ] || fail "the negative arena blocks never read back as stone (NA=$(ctl block -100 64 -100 | jq -r '.block'), NB=$(ctl block -105 66 -105 | jq -r '.block'), floor=$(ctl block -102 63 -102 | jq -r '.block'))"
    echo "negative arena read-backs: NA (-100,64,-100)=$(ctl block -100 64 -100 | jq -r '.block'), NB (-105,66,-105)=$(ctl block -105 66 -105 | jq -r '.block'), floor (-102,63,-102)=$(ctl block -102 63 -102 | jq -r '.block')"
    # Sneak-clear the interim unfinished A committed above.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (negative-leg clear)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (negative-leg clear)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    neg_cleared=$(action_bar)
    echo "action bar after sneak-clearing the interim A (negative leg): $neg_cleared"
    [ "$neg_cleared" = "Measurement cleared" ] || fail "the negative-leg clear read '$neg_cleared', expected 'Measurement cleared'"
    # Commit NA first: proven 1.5-south stand against NA's south face.
    ctl command "execute in minecraft:the_end run tp @s -99.5 64 -98.5" >/dev/null
    ctl wait 2
    ctl interact -100 64 -100 south >/dev/null || fail "cannot click block NA (negative leg, first point)"
    ctl wait 3
    neg_a_bar=$(action_bar)
    echo "action bar after committing NA first (negative leg): $neg_a_bar"
    [ "$neg_a_bar" = "Point A: -100 64 -100" ] \
        || fail "the negative leg read '$neg_a_bar' after committing NA, expected 'Point A: -100 64 -100'"
    # Preview frame: level stand on a stone due south of NB, within reach of
    # its centre, no click. Looking north is the prior legs' measured
    # brown-free aim; due west looking east put the held tape's brown handle
    # in the counted band (attempt 1, brown=2044).
    ctl command "execute in minecraft:the_end run setblock -105 64 -101 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_end run tp @s -104.5 65 -100.5" >/dev/null
    ctl wait 2
    ctl look-at -104.5 66.5 -104.5 >/dev/null || fail "cannot aim the crosshair at NB (negative preview frame)"
    ctl wait 4
    neg_json=$(ctl looking-at 2>/dev/null)
    neg_pos=$(printf '%s\n' "$neg_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    neg_looking=$(printf '%s\n' "$neg_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "negative preview frame camera looking at: $neg_looking (pos $neg_pos)"
    [ "$neg_pos" = "[-105,66,-105]" ] \
        || fail "the negative preview frame's crosshair is on pos '$neg_pos' ($neg_looking), expected [-105,66,-105] (block NB)"
    neg_pre_bar=$(action_bar)
    echo "action bar after aiming at NB without clicking (negative leg): $neg_pre_bar"
    [ "$neg_pre_bar" = "Point A: -100 64 -100" ] \
        || fail "the negative leg read '$neg_pre_bar' after aiming at NB, expected only 'Point A: -100 64 -100' (no click may commit anything)"
    rm -f "$NEG_PREVIEW_PNG"
    ctl screenshot "$NEG_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (negative preview frame)"
    [ -s "$NEG_PREVIEW_PNG" ] || fail "no negative preview screenshot was written to $NEG_PREVIEW_PNG"
    echo "negative preview screenshot: $NEG_PREVIEW_PNG ($(stat -c %s "$NEG_PREVIEW_PNG") bytes)"
    ctl command "execute in minecraft:the_end run setblock -105 64 -101 minecraft:air" >/dev/null
    ctl wait 2
    # Click NB to finish: proven 1.5-south stand against NB's south face.
    ctl command "execute in minecraft:the_end run tp @s -104.5 64 -103.5" >/dev/null
    ctl wait 2
    ctl interact -105 66 -105 south >/dev/null || fail "cannot click block NB (negative leg, finish)"
    ctl wait 3
    neg_bar=$(action_bar)
    echo "action bar after clicking NB to finish (negative leg): $neg_bar"
    [ "$neg_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the negative click read '$neg_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)'"
    # Finished frame: proven level south stand, aimed at the centre.
    ctl command "execute in minecraft:the_end run tp @s -102.5 66 -94.5" >/dev/null
    ctl wait 6
    ctl look-at -102.0 65.5 -102.0 >/dev/null || fail "cannot aim the camera at the negative diagonal box (finished frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$NEG_PNG"
    ctl screenshot "$NEG_PNG" >/dev/null || fail "ctl screenshot failed (negative finished frame)"
    [ -s "$NEG_PNG" ] || fail "no negative finished screenshot was written to $NEG_PNG"
    echo "negative finished screenshot: $NEG_PNG ($(stat -c %s "$NEG_PNG") bytes)"
    neg_pre_count=$(python3 "$PORT/tools/count-colours.py" "$NEG_PREVIEW_PNG") || fail "the negative preview PNG could not be parsed"
    echo "parsed negative preview frame (aim NB, no click): $neg_pre_count"
    neg_pre_lime=$(field lime "$neg_pre_count")
    neg_count=$(python3 "$PORT/tools/count-colours.py" "$NEG_PNG") || fail "the negative finished PNG could not be parsed"
    echo "parsed negative finished frame (clicked NB): $neg_count"
    neg_lime=$(field lime "$neg_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$neg_pre_lime" -lt 40 ] && [ "$neg_lime" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the negative frames still carry LIME (preview lime=$neg_pre_lime; finished lime=$neg_lime): the counter is not measuring the draw"
        for fam in red yellow magenta orange pink light_blue cyan purple brown blue green; do
            v=$(field "$fam" "$neg_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the negative preview frame carries $v $fam pixels (expected < 40; frame: $neg_pre_count)"
            v=$(field "$fam" "$neg_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the negative finished frame carries $v $fam pixels (expected < 40; frame: $neg_count)"
        done
        echo "selftest observation (negative): with submit_custom_geometry skipped neither frame holds LIME (preview lime=$neg_pre_lime; finished lime=$neg_lime), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the negative draw was skipped and no frame carried LIME, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$neg_pre_lime" -ge 40 ] \
        || fail "the negative preview frame (aim NB, no click) put only $neg_pre_lime LIME pixels on screen (expected >= 40; frame: $neg_pre_count)"
    [ "$neg_lime" -ge 40 ] \
        || fail "the negative finished frame put only $neg_lime LIME pixels on screen (expected >= 40; frame: $neg_count)"
    for fam in red yellow magenta orange pink light_blue cyan purple brown blue green; do
        v=$(field "$fam" "$neg_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the negative preview frame carries $v $fam pixels besides lime=$neg_pre_lime (expected < 40; frame: $neg_pre_count)"
        v=$(field "$fam" "$neg_count")
        [ "$v" -lt 40 ] \
            || fail "the negative finished frame carries $v $fam pixels besides lime=$neg_lime (expected < 40; frame: $neg_count)"
    done
    echo "NEGATIVE-QUADRANT RANDOM: preview aimed at NB carries LIME ($neg_pre_lime pixels) with the bar still only '$neg_pre_bar'; clicking NB finished it ('$neg_bar') and the negative diagonal box [6,3,6] carries LIME again ($neg_lime pixels), every other saturated family < 40"
    # Restore the only-A state the mixed-sign leg expects: sneak-clear the
    # finished negative box (clicking its start NA), remove NB/NA, restart
    # point A (fresh bar window).
    ctl command "execute in minecraft:the_end run tp @s -99.5 64 -98.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (negative restore)"
    ctl interact -100 64 -100 south >/dev/null || fail "cannot sneak-click block NA (negative restore)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    neg2_cleared=$(action_bar)
    echo "action bar after the sneak click (negative restore): $neg2_cleared"
    [ "$neg2_cleared" = "Measurement cleared" ] || fail "the negative restore read '$neg2_cleared', expected 'Measurement cleared'"
    ctl command "execute in minecraft:the_end run setblock -105 66 -105 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run setblock -100 64 -100 minecraft:air" >/dev/null
    ctl wait 4
    cli_click 100 100
    neg_restored=$(action_bar)
    echo "action bar after restarting point A (negative restore): $neg_restored"
    [ "$neg_restored" = "Point A: 100 64 100" ] || fail "the negative restore point A read '$neg_restored', expected 'Point A: 100 64 100'"
fi

# ---------------------------------------------------------------------------
# Mixed-sign diagonal box (CONFIGURED=2 only): every box proven so far had a
# consistent click ordering -- second point >= first on every axis (forward
# diagonal) or <= first on every axis (reversed diagonal below) -- so a box
# whose second point is below the first on some axes and above it on others
# is unproven in game. G (105,64,100) is committed first (`Point A: 105 64
# 100`), then H (100,66,105) is aimed at without clicking (preview), then
# clicked to finish: X and Y move one way (105->100, 64->66: mixed), Z the
# other (100->105). Same extent as both diagonals: [100,64,100]..[106,67,106],
# centre [103.0, 65.5, 103.0], lengths [6,3,6] -- `box_extent`
# (`src/runtime.rs:727-734`) takes min/max per axis independently and
# `DrawBox::seed` (`src/runtime.rs:626-648`) reads centre/lengths only, so
# the recomputed seed is the same `0x17d1c24e0897e06d`, % 16 = 13 -> GREEN.
# This leg runs eleventh under CONFIGURED=2 (after the dimpreview, dimension-reset, nether, allnegative, negative large-magnitude, large-magnitude, build-ceiling, world-minimum, negative-Y and negative legs above) so
# its SELFTEST exit is its own
# verdict; afterwards the finished box is sneak-cleared, H removed and point
# A (100,64,100) restarted, restoring exactly the only-A state the reversed
# leg below expects. Stands: the sneak-clear uses the proven 1.5-south stand
# (100.5,64,101.5); the G commit uses the proven 1.5-south stand (105.5,64,
# 101.5); the preview aims at H from a level stone stand due south
# (100.5,65,109.5, eye ~66.6 vs H centre 66.5 -- the diagonal leg's measured
# brown-free level aim); the H click uses the proven 1.5-south stand
# (100.5,64,106.5); the finished frame uses the proven level south stand
# (102.5,66,110.5) aimed at the box centre.
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    MIX_PREVIEW_PNG=${MIX_PREVIEW_PNG:-$EVIDENCE/box-mixedsign-preview.png}
    MIX_PNG=${MIX_PNG:-$EVIDENCE/box-mixedsign-finished.png}
    echo "== mixed-sign diagonal RANDOM leg: stone H at (100,66,105), G (105,64,100) standing; sneak-clear the interim A, commit G first (Point A: 105 64 100), aim at H (100,66,105) without clicking (preview GREEN), read the bar, then click H to finish (Distance 7.3, X: 5, Y: 2, Z: 5) =="
    [ "$(ctl block 105 64 100 | jq -r '.block')" = "minecraft:stone" ] \
        || fail "the mixed-sign block G never read back as stone ($(ctl block 105 64 100 | jq -c '.'))"
    ctl command "execute in minecraft:the_end run setblock 100 66 105 minecraft:stone" >/dev/null
    ctl wait 4
    [ "$(ctl block 100 66 105 | jq -r '.block')" = "minecraft:stone" ] \
        || fail "the mixed-sign block H never read back as stone ($(ctl block 100 66 105 | jq -c '.'))"
    # Sneak-clear the interim unfinished A committed above.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (mixed-sign-leg clear)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (mixed-sign-leg clear)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    mix_cleared=$(action_bar)
    echo "action bar after sneak-clearing the interim A (mixed-sign leg): $mix_cleared"
    [ "$mix_cleared" = "Measurement cleared" ] || fail "the mixed-sign-leg clear read '$mix_cleared', expected 'Measurement cleared'"
    # Commit G first: proven 1.5-south stand against G's south face.
    ctl command "execute in minecraft:the_end run tp @s 105.5 64 101.5" >/dev/null
    ctl wait 2
    ctl interact 105 64 100 south >/dev/null || fail "cannot click block G (mixed-sign leg, first point)"
    ctl wait 3
    mix_a_bar=$(action_bar)
    echo "action bar after committing G first (mixed-sign leg): $mix_a_bar"
    [ "$mix_a_bar" = "Point A: 105 64 100" ] \
        || fail "the mixed-sign leg read '$mix_a_bar' after committing G, expected 'Point A: 105 64 100'"
    # Preview frame: level stand on a stone due south of H, within reach of
    # its centre, no click (the diagonal leg's measured brown-free aim).
    ctl command "execute in minecraft:the_end run setblock 100 64 109 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_end run tp @s 100.5 65 109.5" >/dev/null
    ctl wait 2
    ctl look-at 100.5 66.5 105.5 >/dev/null || fail "cannot aim the crosshair at H (mixed-sign preview frame)"
    ctl wait 4
    # One capture, both fields (the start-hide slice's trap): `.block.pos`.
    mix_json=$(ctl looking-at 2>/dev/null)
    mix_pos=$(printf '%s\n' "$mix_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    mix_looking=$(printf '%s\n' "$mix_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "mixed-sign preview frame camera looking at: $mix_looking (pos $mix_pos)"
    [ "$mix_pos" = "[100,66,105]" ] \
        || fail "the mixed-sign preview frame's crosshair is on pos '$mix_pos' ($mix_looking), expected [100,66,105] (block H)"
    # Read the action bar BEFORE the screenshot (diagonal slice, measured):
    # inside its 60-tick window, before colour counting. Nothing has been
    # clicked since G, so it must still read only `Point A: 105 64 100`.
    mix_pre_bar=$(action_bar)
    echo "action bar after aiming at H without clicking (mixed-sign leg): $mix_pre_bar"
    [ "$mix_pre_bar" = "Point A: 105 64 100" ] \
        || fail "the mixed-sign leg read '$mix_pre_bar' after aiming at H, expected only 'Point A: 105 64 100' (no click may commit anything)"
    rm -f "$MIX_PREVIEW_PNG"
    ctl screenshot "$MIX_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (mixed-sign preview frame)"
    [ -s "$MIX_PREVIEW_PNG" ] || fail "no mixed-sign preview screenshot was written to $MIX_PREVIEW_PNG"
    echo "mixed-sign preview screenshot: $MIX_PREVIEW_PNG ($(stat -c %s "$MIX_PREVIEW_PNG") bytes)"
    # Bounded pose retry (the reversed slice's far-width lesson; the
    # negative-Y leg measured 1103 brown held-tape pixels here on its first
    # full run, `var/migration/negativey-attempt5/`): the tape's bob pose at
    # capture time can put its brown handle in the counted band. Re-aim at
    # H and recapture, at most 6 times; the final frame is asserted with
    # unchanged thresholds. The bar was already read above, inside its
    # 60-tick window, so the retries do not affect it.
    mix_tries=0
    while [ "$mix_tries" -lt 6 ]; do
        mix_now=$(python3 "$PORT/tools/count-colours.py" "$MIX_PREVIEW_PNG") || fail "the mixed-sign preview PNG could not be parsed (pose retry)"
        mix_brown_now=$(field brown "$mix_now")
        [ "$mix_brown_now" -lt 40 ] && break
        mix_tries=$((mix_tries + 1))
        echo "mixed-sign preview frame pose retry $mix_tries: brown=$mix_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at 100.5 66.5 105.5 >/dev/null || fail "cannot re-aim the crosshair at H (mixed-sign pose retry)"
        ctl wait 4
        rm -f "$MIX_PREVIEW_PNG"
        ctl screenshot "$MIX_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (mixed-sign preview frame, pose retry)"
        [ -s "$MIX_PREVIEW_PNG" ] || fail "no mixed-sign preview screenshot was written to $MIX_PREVIEW_PNG (pose retry)"
        echo "mixed-sign preview screenshot after pose retry $mix_tries: $MIX_PREVIEW_PNG ($(stat -c %s "$MIX_PREVIEW_PNG") bytes)"
    done
    # Remove the level preview stand block again (arena restored).
    ctl command "execute in minecraft:the_end run setblock 100 64 109 minecraft:air" >/dev/null
    ctl wait 2
    # Click H to finish: proven 1.5-south stand against H's south face.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 106.5" >/dev/null
    ctl wait 2
    ctl interact 100 66 105 south >/dev/null || fail "cannot click block H (mixed-sign leg, finish)"
    ctl wait 3
    mix_bar=$(action_bar)
    echo "action bar after clicking H to finish (mixed-sign leg): $mix_bar"
    [ "$mix_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the mixed-sign click read '$mix_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)'"
    # Finished frame: the proven level south stand, aimed at the centre.
    ctl command "execute in minecraft:the_end run tp @s 102.5 66 110.5" >/dev/null
    ctl wait 6
    ctl look-at 103.0 65.5 103.0 >/dev/null || fail "cannot aim the camera at the mixed-sign diagonal box (finished frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$MIX_PNG"
    ctl screenshot "$MIX_PNG" >/dev/null || fail "ctl screenshot failed (mixed-sign finished frame)"
    [ -s "$MIX_PNG" ] || fail "no mixed-sign finished screenshot was written to $MIX_PNG"
    echo "mixed-sign finished screenshot: $MIX_PNG ($(stat -c %s "$MIX_PNG") bytes)"
    # Bounded pose retry on the finished capture (the preview's own
    # pattern above): the finishedtwin slice measured brown=1081 in a
    # single capture here (`var/migration/finishedtwin-attempt2/`),
    # the held tape's bob pose in the counted band -- re-aim and
    # recapture, at most 6 times; the final frame is asserted below
    # with unchanged thresholds. Both bars were already read, so the
    # retries do not affect them.
    mix_tries=0
    while [ "$mix_tries" -lt 6 ]; do
        mix_now=$(python3 "$PORT/tools/count-colours.py" "$MIX_PNG") || fail "the mixed-sign finished PNG could not be parsed (pose retry)"
        mix_brown_now=$(field brown "$mix_now")
        [ "$mix_brown_now" -lt 40 ] && break
        mix_tries=$((mix_tries + 1))
        echo "mixed-sign finished frame pose retry $mix_tries: brown=$mix_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at 103.0 65.5 103.0 >/dev/null || fail "cannot re-aim the camera at the mixed-sign diagonal box (finished pose retry)"
        ctl wait 4
        rm -f "$MIX_PNG"
        ctl screenshot "$MIX_PNG" >/dev/null || fail "ctl screenshot failed (mixed-sign finished frame, pose retry)"
        [ -s "$MIX_PNG" ] || fail "no mixed-sign finished screenshot was written to $MIX_PNG (pose retry)"
        echo "mixed-sign finished screenshot after pose retry $mix_tries: $MIX_PNG ($(stat -c %s "$MIX_PNG") bytes)"
    done
    # Colour counting only now (after both action-bar reads).
    mix_pre_count=$(python3 "$PORT/tools/count-colours.py" "$MIX_PREVIEW_PNG") || fail "the mixed-sign preview PNG could not be parsed"
    echo "parsed mixed-sign preview frame (aim H, no click): $mix_pre_count"
    mix_pre_green=$(field green "$mix_pre_count")
    mix_count=$(python3 "$PORT/tools/count-colours.py" "$MIX_PNG") || fail "the mixed-sign finished PNG could not be parsed"
    echo "parsed mixed-sign finished frame (clicked H): $mix_count"
    mix_green=$(field green "$mix_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$mix_pre_green" -lt 40 ] && [ "$mix_green" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the mixed-sign frames still carry GREEN (preview green=$mix_pre_green; finished green=$mix_green): the counter is not measuring the draw"
        for fam in red yellow magenta orange lime pink light_blue cyan purple brown blue; do
            v=$(field "$fam" "$mix_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the mixed-sign preview frame carries $v $fam pixels (expected < 40; frame: $mix_pre_count)"
            v=$(field "$fam" "$mix_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the mixed-sign finished frame carries $v $fam pixels (expected < 40; frame: $mix_count)"
        done
        echo "selftest observation (mixed-sign): with submit_custom_geometry skipped neither frame holds GREEN (preview green=$mix_pre_green; finished green=$mix_green), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the mixed-sign draw was skipped and no frame carried GREEN, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$mix_pre_green" -ge 40 ] \
        || fail "the mixed-sign preview frame (aim H, no click) put only $mix_pre_green GREEN pixels on screen (expected >= 40; frame: $mix_pre_count)"
    [ "$mix_green" -ge 40 ] \
        || fail "the mixed-sign finished frame put only $mix_green GREEN pixels on screen (expected >= 40; frame: $mix_count)"
    for fam in red yellow magenta orange lime pink light_blue cyan purple brown blue; do
        v=$(field "$fam" "$mix_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the mixed-sign preview frame carries $v $fam pixels besides green=$mix_pre_green (expected < 40; frame: $mix_pre_count)"
        v=$(field "$fam" "$mix_count")
        [ "$v" -lt 40 ] \
            || fail "the mixed-sign finished frame carries $v $fam pixels besides green=$mix_green (expected < 40; frame: $mix_count)"
    done
    echo "MIXED-SIGN DIAGONAL RANDOM: preview aimed at H carries GREEN ($mix_pre_green pixels) with the bar still only '$mix_pre_bar'; clicking H finished it ('$mix_bar') and the mixed-sign diagonal box [6,3,6] carries GREEN again ($mix_green pixels), every other saturated family < 40"
    # Restore the only-A state the reversed leg expects: sneak-clear the
    # finished mixed-sign box (clicking its start G), remove H, restart
    # point A (fresh bar window).
    ctl command "execute in minecraft:the_end run tp @s 105.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (mixed-sign restore)"
    ctl interact 105 64 100 south >/dev/null || fail "cannot sneak-click block G (mixed-sign restore)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    mix2_cleared=$(action_bar)
    echo "action bar after the sneak click (mixed-sign restore): $mix2_cleared"
    [ "$mix2_cleared" = "Measurement cleared" ] || fail "the mixed-sign restore read '$mix2_cleared', expected 'Measurement cleared'"
    ctl command "execute in minecraft:the_end run setblock 100 66 105 minecraft:air" >/dev/null
    ctl wait 4
    cli_click 100 100
    mix_restored=$(action_bar)
    echo "action bar after restarting point A (mixed-sign restore): $mix_restored"
    [ "$mix_restored" = "Point A: 100 64 100" ] || fail "the mixed-sign restore point A read '$mix_restored', expected 'Point A: 100 64 100'"
fi

# ---------------------------------------------------------------------------
# Reversed diagonal box (CONFIGURED=2 only): every box proven so far had its
# second point >= first on every axis, so `box_extent`'s min-max branch with
# the maximum clicked first is unproven in game. F (105,66,105) is committed
# first (`Point A: 105 66 105`), then A (100,64,100) is aimed at without
# clicking (preview), then clicked to finish. Same extent as the forward
# diagonal below: [100,64,100]..[106,67,106], centre [103.0, 65.5, 103.0],
# lengths [6,3,6] -- the seed reads centre/lengths only (`DrawBox::seed`,
# `src/runtime.rs:626-648`), so the recomputed seed is the same
# `0x17d1c24e0897e06d`, % 16 = 13 -> GREEN. This leg runs twelfth under
# CONFIGURED=2 (after the dimpreview, dimension-reset, nether, allnegative, negative large-magnitude, large-magnitude, build-ceiling, world-minimum, negative-Y, negative and mixed-sign legs above) so its SELFTEST exit is its
# own verdict; afterwards the
# finished box is sneak-cleared, F removed and point A (100,64,100)
# restarted, restoring exactly the only-A state the diagonal leg expects.
# Stands: the sneak-clear and the A click use the proven 1.5-south stand
# (100.5,64,101.5); the F commit uses the diagonal leg's proven (105.5,64,
# 106.5) south-face click; the preview aims at A from due south within
# crosshair reach (100.5,64,104.5); the finished frame uses the proven
# level south stand (102.5,66,110.5) aimed at the box centre.
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    REV_PREVIEW_PNG=${REV_PREVIEW_PNG:-$EVIDENCE/box-reversed-preview.png}
    REV_PNG=${REV_PNG:-$EVIDENCE/box-reversed-finished.png}
    echo "== reversed diagonal RANDOM leg: stone F at (105,66,105); sneak-clear the interim A, commit F first (Point A: 105 66 105), aim at A (100,64,100) without clicking (preview GREEN), read the bar, then click A to finish (Distance 7.3, X: 5, Y: 2, Z: 5) =="
    ctl command "execute in minecraft:the_end run setblock 105 66 105 minecraft:stone" >/dev/null
    ctl wait 4
    [ "$(ctl block 105 66 105 | jq -r '.block')" = "minecraft:stone" ] \
        || fail "the reversed-diagonal block F never read back as stone ($(ctl block 105 66 105 | jq -c '.'))"
    # Sneak-clear the interim unfinished A committed above.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (reversed-leg clear)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (reversed-leg clear)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    rev_cleared=$(action_bar)
    echo "action bar after sneak-clearing the interim A (reversed leg): $rev_cleared"
    [ "$rev_cleared" = "Measurement cleared" ] || fail "the reversed-leg clear read '$rev_cleared', expected 'Measurement cleared'"
    # Commit F first: the diagonal leg's proven south-face click stand.
    ctl command "execute in minecraft:the_end run tp @s 105.5 64 106.5" >/dev/null
    ctl wait 2
    ctl interact 105 66 105 south >/dev/null || fail "cannot click block F (reversed leg, first point)"
    ctl wait 3
    rev_a_bar=$(action_bar)
    echo "action bar after committing F first (reversed leg): $rev_a_bar"
    [ "$rev_a_bar" = "Point A: 105 66 105" ] \
        || fail "the reversed leg read '$rev_a_bar' after committing F, expected 'Point A: 105 66 105'"
    # Preview frame: due south of A within reach of its centre, no click.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 104.5" >/dev/null
    ctl wait 2
    ctl look-at 100.5 64.5 100.5 >/dev/null || fail "cannot aim the crosshair at A (reversed preview frame)"
    ctl wait 4
    # One capture, both fields (the start-hide slice's trap): `.block.pos`.
    rev_json=$(ctl looking-at 2>/dev/null)
    rev_pos=$(printf '%s\n' "$rev_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    rev_looking=$(printf '%s\n' "$rev_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "reversed preview frame camera looking at: $rev_looking (pos $rev_pos)"
    [ "$rev_pos" = "[100,64,100]" ] \
        || fail "the reversed preview frame's crosshair is on pos '$rev_pos' ($rev_looking), expected [100,64,100] (block A)"
    rm -f "$REV_PREVIEW_PNG"
    ctl screenshot "$REV_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (reversed preview frame)"
    [ -s "$REV_PREVIEW_PNG" ] || fail "no reversed preview screenshot was written to $REV_PREVIEW_PNG"
    echo "reversed preview screenshot: $REV_PREVIEW_PNG ($(stat -c %s "$REV_PREVIEW_PNG") bytes)"
    # Read the action bar here, inside its 60-tick window, before colour counting.
    rev_pre_bar=$(action_bar)
    echo "action bar after aiming at A without clicking (reversed leg): $rev_pre_bar"
    [ "$rev_pre_bar" = "Point A: 105 66 105" ] \
        || fail "the reversed leg read '$rev_pre_bar' after aiming at A, expected only 'Point A: 105 66 105' (no click may commit anything)"
    # Click A to finish: proven 1.5-south stand against A's south face.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl interact 100 64 100 south >/dev/null || fail "cannot click block A (reversed leg, finish)"
    ctl wait 3
    rev_bar=$(action_bar)
    echo "action bar after clicking A to finish (reversed leg): $rev_bar"
    [ "$rev_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the reversed click read '$rev_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)'"
    # Finished frame: the proven level south stand, aimed at the centre.
    ctl command "execute in minecraft:the_end run tp @s 102.5 66 110.5" >/dev/null
    ctl wait 6
    ctl look-at 103.0 65.5 103.0 >/dev/null || fail "cannot aim the camera at the reversed diagonal box (finished frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$REV_PNG"
    ctl screenshot "$REV_PNG" >/dev/null || fail "ctl screenshot failed (reversed finished frame)"
    [ -s "$REV_PNG" ] || fail "no reversed finished screenshot was written to $REV_PNG"
    echo "reversed finished screenshot: $REV_PNG ($(stat -c %s "$REV_PNG") bytes)"
    rev_pre_count=$(python3 "$PORT/tools/count-colours.py" "$REV_PREVIEW_PNG") || fail "the reversed preview PNG could not be parsed"
    echo "parsed reversed preview frame (aim A, no click): $rev_pre_count"
    rev_pre_green=$(field green "$rev_pre_count")
    rev_count=$(python3 "$PORT/tools/count-colours.py" "$REV_PNG") || fail "the reversed finished PNG could not be parsed"
    echo "parsed reversed finished frame (clicked A): $rev_count"
    rev_green=$(field green "$rev_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$rev_pre_green" -lt 40 ] && [ "$rev_green" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the reversed frames still carry GREEN (preview green=$rev_pre_green; finished green=$rev_green): the counter is not measuring the draw"
        for fam in red yellow magenta orange lime pink light_blue cyan purple brown blue; do
            v=$(field "$fam" "$rev_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the reversed preview frame carries $v $fam pixels (expected < 40; frame: $rev_pre_count)"
            v=$(field "$fam" "$rev_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the reversed finished frame carries $v $fam pixels (expected < 40; frame: $rev_count)"
        done
        echo "selftest observation (reversed): with submit_custom_geometry skipped neither frame holds GREEN (preview green=$rev_pre_green; finished green=$rev_green), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the reversed draw was skipped and no frame carried GREEN, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$rev_pre_green" -ge 40 ] \
        || fail "the reversed preview frame (aim A, no click) put only $rev_pre_green GREEN pixels on screen (expected >= 40; frame: $rev_pre_count)"
    [ "$rev_green" -ge 40 ] \
        || fail "the reversed finished frame put only $rev_green GREEN pixels on screen (expected >= 40; frame: $rev_count)"
    for fam in red yellow magenta orange lime pink light_blue cyan purple brown blue; do
        v=$(field "$fam" "$rev_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the reversed preview frame carries $v $fam pixels besides green=$rev_pre_green (expected < 40; frame: $rev_pre_count)"
        v=$(field "$fam" "$rev_count")
        [ "$v" -lt 40 ] \
            || fail "the reversed finished frame carries $v $fam pixels besides green=$rev_green (expected < 40; frame: $rev_count)"
    done
    echo "REVERSED DIAGONAL RANDOM: preview aimed at A carries GREEN ($rev_pre_green pixels) with the bar still only '$rev_pre_bar'; clicking A finished it ('$rev_bar') and the reversed diagonal box [6,3,6] carries GREEN again ($rev_green pixels), every other saturated family < 40"
    # Restore the only-A state the diagonal leg expects: sneak-clear the
    # finished reversed box, remove F, restart point A (fresh bar window).
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (reversed restore)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (reversed restore)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    rev2_cleared=$(action_bar)
    echo "action bar after the sneak click (reversed restore): $rev2_cleared"
    [ "$rev2_cleared" = "Measurement cleared" ] || fail "the reversed restore read '$rev2_cleared', expected 'Measurement cleared'"
    ctl command "execute in minecraft:the_end run setblock 105 66 105 minecraft:air" >/dev/null
    ctl wait 4
    cli_click 100 100
    rev_restored=$(action_bar)
    echo "action bar after restarting point A (reversed restore): $rev_restored"
    [ "$rev_restored" = "Point A: 100 64 100" ] || fail "the reversed restore point A read '$rev_restored', expected 'Point A: 100 64 100'"
fi

# ---------------------------------------------------------------------------
# Diagonal box (CONFIGURED=2 only): every box proven so far has a unit axis
# (vertical [1,3,1], horizontals [6,1,1]/[4,1,1]/[1,1,6]), so no frame showed
# all three labels above 1. Stone F at (105,66,105) diagonal from A
# (100,64,100): extent [100,64,100]..[106,67,106], centre
# [103.0, 65.5, 103.0], lengths [6,3,6] (canvas deltas 5,2,5). Seed
# re-derived from `DrawBox::seed` (FNV-1a + Murmur3 fmix64 over centre/length
# bytes): `0x17d1c24e0897e06d`, % 16 = 13 -> GREEN (`Dye::ALL[13]`); the same
# recomputation reproduces the known pins (LIGHT_BLUE `0x7568ec072295d0d3`,
# PINK `0xd0fe5a6217750e56`, GREEN box 2 `0xc6d2c04b71d248ed`, MAGENTA
# `0x64328555b2a271a2`). Distance sqrt(25+4+25) = 7.348... -> the palette
# one-decimal format (`format_distance`, `{:.1}`) reads `7.3`. Aim at F from
# due south within crosshair reach *without clicking* (preview frame, bar
# still only `Point A: 100 64 100` inside its 60-tick window), then click F
# to finish and screenshot from the proven level south stand (the two-box
# stand, brown=0 there) so the `6`/`3`/`6` labels sit on the top-front X
# edge, the SE vertical Y edge and the top-right Z edge. This leg runs
# thirteenth under CONFIGURED=2 (after the dimpreview, dimension-reset, nether, allnegative, negative large-magnitude, large-magnitude, build-ceiling, world-minimum, negative-Y, negative, mixed-sign and reversed-diagonal legs
# above) so its
# SELFTEST exit is its own verdict;
# afterwards the finished box is sneak-cleared, F removed and point A
# restarted, restoring exactly the only-A state the vertical leg expects.
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    DIAG_PREVIEW_PNG=${DIAG_PREVIEW_PNG:-$EVIDENCE/box-diagonal-preview.png}
    DIAG_PNG=${DIAG_PNG:-$EVIDENCE/box-diagonal-finished.png}
    echo "== diagonal RANDOM leg: only A committed, stone F at (105,66,105); aim at F without clicking (preview GREEN), read the Point A bar, then click F to finish (Distance 7.3, X: 5, Y: 2, Z: 5) =="
    ctl command "execute in minecraft:the_end run setblock 105 66 105 minecraft:stone" >/dev/null
    ctl wait 4
    [ "$(ctl block 105 66 105 | jq -r '.block')" = "minecraft:stone" ] \
        || fail "the diagonal block F never read back as stone ($(ctl block 105 66 105 | jq -c '.'))"
    # Preview frame: due south of F within reach of its centre, no click.
    # Stand (reversed slice, measured): with the reversed leg now running
    # before this one, the old stand (105.5,64,109.5) put ~1100 brown held-
    # tape pixels in the counted band in three consecutive runs (1106,
    # 1098, 1094; a 12-tick settle wait did not move it), where the
    # diagonal-first run counted 0 — the pitched-up aim raises the held
    # tape into the band. Stand instead on a stone at (105,64,109) so the
    # eye (~66.6) is level with F's centre (66.5): the level aims of the
    # reversed/retarget legs count brown=0. The stand block is removed
    # again right after the bar read.
    ctl command "execute in minecraft:the_end run setblock 105 64 109 minecraft:stone" >/dev/null
    ctl wait 2
    ctl command "execute in minecraft:the_end run tp @s 105.5 65 109.5" >/dev/null
    ctl wait 2
    ctl look-at 105.5 66.5 105.5 >/dev/null || fail "cannot aim the crosshair at F (diagonal preview frame)"
    ctl wait 4
    # One capture, both fields (the start-hide slice's trap): pos is read
    # as `.block.pos` from this single reply.
    diag_json=$(ctl looking-at 2>/dev/null)
    diag_pos=$(printf '%s\n' "$diag_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    diag_looking=$(printf '%s\n' "$diag_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "diagonal preview frame camera looking at: $diag_looking (pos $diag_pos)"
    [ "$diag_pos" = "[105,66,105]" ] \
        || fail "the diagonal preview frame's crosshair is on pos '$diag_pos' ($diag_looking), expected [105,66,105] (block F)"
    # Read the action bar BEFORE the screenshot (reversed slice, measured):
    # the level stand's extra ticks pushed the post-screenshot read past
    # the pin's 60-tick action-bar window in one run (read ''), while the
    # pre-screenshot read is inside it with margin — the sky-hide slice's
    # fix. Nothing has been clicked since point A, so it must still read
    # only `Point A: 100 64 100`; no click intervenes before the capture.
    diag_pre_bar=$(action_bar)
    echo "action bar after aiming at F without clicking (diagonal leg): $diag_pre_bar"
    [ "$diag_pre_bar" = "Point A: 100 64 100" ] \
        || fail "the diagonal leg read '$diag_pre_bar' after aiming at F, expected only 'Point A: 100 64 100' (no click may commit anything)"
    rm -f "$DIAG_PREVIEW_PNG"
    ctl screenshot "$DIAG_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (diagonal preview frame)"
    [ -s "$DIAG_PREVIEW_PNG" ] || fail "no diagonal preview screenshot was written to $DIAG_PREVIEW_PNG"
    echo "diagonal preview screenshot: $DIAG_PREVIEW_PNG ($(stat -c %s "$DIAG_PREVIEW_PNG") bytes)"
    # Bounded pose retry (the negfaraway slice's measured trap, attempt 2:
    # brown=1097 on the first capture while green was the derived 3737).
    # Re-aim and recapture, at most 6 times; the final frame is asserted
    # below with unchanged thresholds. The bar was already read above, so
    # the retries do not affect its window.
    diag_tries=0
    while [ "$diag_tries" -lt 6 ]; do
        diag_now=$(python3 "$PORT/tools/count-colours.py" "$DIAG_PREVIEW_PNG") || fail "the diagonal preview PNG could not be parsed (pose retry)"
        diag_brown_now=$(field brown "$diag_now")
        [ "$diag_brown_now" -lt 40 ] && break
        diag_tries=$((diag_tries + 1))
        echo "diagonal preview frame pose retry $diag_tries: brown=$diag_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at 105.5 66.5 105.5 >/dev/null || fail "cannot re-aim the crosshair at F (diagonal preview pose retry)"
        ctl wait 4
        rm -f "$DIAG_PREVIEW_PNG"
        ctl screenshot "$DIAG_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (diagonal preview frame, pose retry)"
        [ -s "$DIAG_PREVIEW_PNG" ] || fail "no diagonal preview screenshot was written to $DIAG_PREVIEW_PNG (pose retry)"
        echo "diagonal preview screenshot after pose retry $diag_tries: $DIAG_PREVIEW_PNG ($(stat -c %s "$DIAG_PREVIEW_PNG") bytes)"
    done
    # Remove the level preview stand block again (arena restored).
    ctl command "execute in minecraft:the_end run setblock 105 64 109 minecraft:air" >/dev/null
    ctl wait 2
    # Click F to finish: the proven 1.5-south stand shape (the vertical
    # leg's E click), against F's south face.
    ctl command "execute in minecraft:the_end run tp @s 105.5 64 106.5" >/dev/null
    ctl wait 2
    ctl interact 105 66 105 south >/dev/null || fail "cannot click block F (diagonal leg)"
    ctl wait 3
    diag_bar=$(action_bar)
    echo "action bar after clicking F (diagonal leg): $diag_bar"
    [ "$diag_bar" = "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)" ] \
        || fail "the diagonal click read '$diag_bar', expected 'Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)'"
    # Finished frame: the proven level south stand of the two-box leg
    # (102.5,66,110.5), aimed at the box centre [103.0, 65.5, 103.0] as a
    # point, so all three labels (6/3/6) sit in frame.
    ctl command "execute in minecraft:the_end run tp @s 102.5 66 110.5" >/dev/null
    ctl wait 6
    ctl look-at 103.0 65.5 103.0 >/dev/null || fail "cannot aim the camera at the diagonal box (diagonal finished frame)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$DIAG_PNG"
    ctl screenshot "$DIAG_PNG" >/dev/null || fail "ctl screenshot failed (diagonal finished frame)"
    [ -s "$DIAG_PNG" ] || fail "no diagonal finished screenshot was written to $DIAG_PNG"
    echo "diagonal finished screenshot: $DIAG_PNG ($(stat -c %s "$DIAG_PNG") bytes)"
    # Bounded pose retry on the finished capture (the ceiling slice's
    # attempt 4 measured brown=1087 held-tape pixels in the counted band
    # on this frame, green already correct at 3890 -- the known bob-pose
    # trap). Re-aim and recapture, at most 6 times; the final frame is
    # asserted below with unchanged thresholds. Both action-bar reads
    # already happened above, so the retries affect no bar window.
    diag_tries=0
    while [ "$diag_tries" -lt 6 ]; do
        diag_now=$(python3 "$PORT/tools/count-colours.py" "$DIAG_PNG") || fail "the diagonal finished PNG could not be parsed (pose retry)"
        diag_brown_now=$(field brown "$diag_now")
        [ "$diag_brown_now" -lt 40 ] && break
        diag_tries=$((diag_tries + 1))
        echo "diagonal finished frame pose retry $diag_tries: brown=$diag_brown_now in the counted band; re-aiming and recapturing"
        ctl look-at 103.0 65.5 103.0 >/dev/null || fail "cannot re-aim the camera at the diagonal box (pose retry)"
        ctl wait 4
        rm -f "$DIAG_PNG"
        ctl screenshot "$DIAG_PNG" >/dev/null || fail "ctl screenshot failed (diagonal finished frame, pose retry)"
        [ -s "$DIAG_PNG" ] || fail "no diagonal finished screenshot was written to $DIAG_PNG (pose retry)"
        echo "diagonal finished screenshot after pose retry $diag_tries: $DIAG_PNG ($(stat -c %s "$DIAG_PNG") bytes)"
    done
    # Colour counting only now (after both action-bar reads).
    diag_pre_count=$(python3 "$PORT/tools/count-colours.py" "$DIAG_PREVIEW_PNG") || fail "the diagonal preview PNG could not be parsed"
    echo "parsed diagonal preview frame (aim F, no click): $diag_pre_count"
    diag_pre_green=$(field green "$diag_pre_count")
    diag_count=$(python3 "$PORT/tools/count-colours.py" "$DIAG_PNG") || fail "the diagonal finished PNG could not be parsed"
    echo "parsed diagonal finished frame (clicked F): $diag_count"
    diag_green=$(field green "$diag_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$diag_pre_green" -lt 40 ] && [ "$diag_green" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the diagonal frames still carry GREEN (preview green=$diag_pre_green; finished green=$diag_green): the counter is not measuring the draw"
        for fam in red yellow magenta orange lime pink light_blue cyan purple brown blue; do
            v=$(field "$fam" "$diag_pre_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the diagonal preview frame carries $v $fam pixels (expected < 40; frame: $diag_pre_count)"
            v=$(field "$fam" "$diag_count")
            [ "$v" -lt 40 ] \
                || fail "SELFTEST skipped the submits but the diagonal finished frame carries $v $fam pixels (expected < 40; frame: $diag_count)"
        done
        echo "selftest observation (diagonal): with submit_custom_geometry skipped neither frame holds GREEN (preview green=$diag_pre_green; finished green=$diag_green), every other saturated family < 40"
        echo "FAIL: SELFTEST (selftest, must fail): the diagonal draw was skipped and no frame carried GREEN, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$diag_pre_green" -ge 40 ] \
        || fail "the diagonal preview frame (aim F, no click) put only $diag_pre_green GREEN pixels on screen (expected >= 40; frame: $diag_pre_count)"
    [ "$diag_green" -ge 40 ] \
        || fail "the diagonal finished frame put only $diag_green GREEN pixels on screen (expected >= 40; frame: $diag_count)"
    for fam in red yellow magenta orange lime pink light_blue cyan purple brown blue; do
        v=$(field "$fam" "$diag_pre_count")
        [ "$v" -lt 40 ] \
            || fail "the diagonal preview frame carries $v $fam pixels besides green=$diag_pre_green (expected < 40; frame: $diag_pre_count)"
        v=$(field "$fam" "$diag_count")
        [ "$v" -lt 40 ] \
            || fail "the diagonal finished frame carries $v $fam pixels besides green=$diag_green (expected < 40; frame: $diag_count)"
    done
    echo "DIAGONAL RANDOM: preview aimed at F carries GREEN ($diag_pre_green pixels) with the bar still only '$diag_pre_bar'; clicking F finished it ('$diag_bar') and the diagonal box [6,3,6] carries GREEN again ($diag_green pixels), every other saturated family < 40"
    # Restore the only-A state the vertical leg expects: sneak-clear the
    # finished diagonal box, remove F, restart point A (fresh bar window).
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (diagonal restore)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (diagonal restore)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    diag_cleared=$(action_bar)
    echo "action bar after the sneak click (diagonal restore): $diag_cleared"
    [ "$diag_cleared" = "Measurement cleared" ] || fail "the diagonal restore read '$diag_cleared', expected 'Measurement cleared'"
    ctl command "execute in minecraft:the_end run setblock 105 66 105 minecraft:air" >/dev/null
    ctl wait 4
    cli_click 100 100
    diag_restored=$(action_bar)
    echo "action bar after restarting point A (diagonal restore): $diag_restored"
    [ "$diag_restored" = "Point A: 100 64 100" ] || fail "the diagonal restore point A read '$diag_restored', expected 'Point A: 100 64 100'"
fi

# ---------------------------------------------------------------------------
# Vertical box (CONFIGURED=2 only): every box proven so far is horizontal
# (Δy = 0). Stone E at (100,66,100) above A (100,64,100): aim at E *without
# clicking* — the preview A->E has centre [100.5, 65.5, 100.5] and lengths
# [1,3,1], seed `0x64328555b2a271a2` (re-derived from `DrawBox::seed`:
# FNV-1a + Murmur3 fmix64 over centre/length bytes), % 16 = 2 -> MAGENTA
# (`Dye::ALL[2]`), so the preview frame must carry magenta >= 40 with
# pink/green < 40 and the action bar still only `Point A: 100 64 100` read
# inside its 60-tick window. Then click E to finish: the bar must read
# `Distance: 2.0 blocks (X: 0, Y: 2, Z: 0)` and the vertical box (Y label
# `3` on the Y edge, `axis_labels` Y component = lengths[1]) must carry
# magenta >= 40 again. This leg runs fourteenth under CONFIGURED=2 (after the
# dimpreview, dimension-reset, nether, allnegative, negative large-magnitude, large-magnitude, build-ceiling, world-minimum, negative-Y, negative, mixed-sign, reversed-diagonal and diagonal legs above); afterwards the
# finished box is
# sneak-cleared, E removed and point A restarted (a fresh 60-tick bar),
# restoring exactly the only-A state the retarget leg expects.
# Stands: due south of the A/E column within crosshair reach of E
# (eye-to-E-centre ~4.1 from (100.5,64,104.5)); the click stand is 1.5
# south of the column (the proven cli_click stand for A).
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    VERT_PREVIEW_PNG=${VERT_PREVIEW_PNG:-$EVIDENCE/box-vertical-preview.png}
    VERT_PNG=${VERT_PNG:-$EVIDENCE/box-vertical-finished.png}
    echo "== vertical RANDOM leg: only A committed, stone E at (100,66,100); aim at E without clicking (preview MAGENTA), read the Point A bar, then click E to finish (Distance 2.0, Y: 2) =="
    ctl command "execute in minecraft:the_end run setblock 100 66 100 minecraft:stone" >/dev/null
    ctl wait 4
    [ "$(ctl block 100 66 100 | jq -r '.block')" = "minecraft:stone" ] \
        || fail "the vertical block E never read back as stone ($(ctl block 100 66 100 | jq -c '.'))"
    # Preview frame: due south within reach of E, aimed at E's centre, no click.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 104.5" >/dev/null
    ctl wait 2
    ctl look-at 100.5 66.5 100.5 >/dev/null || fail "cannot aim the crosshair at E (vertical preview frame)"
    ctl wait 4
    # One capture, both fields (the start-hide slice's trap): the pick nests
    # under `.block`, so pos is read as `.block.pos` from this single reply.
    vert_json=$(ctl looking-at 2>/dev/null)
    vert_pos=$(printf '%s\n' "$vert_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    vert_looking=$(printf '%s\n' "$vert_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    echo "vertical preview frame camera looking at: $vert_looking (pos $vert_pos)"
    [ "$vert_pos" = "[100,66,100]" ] \
        || fail "the vertical preview frame's crosshair is on pos '$vert_pos' ($vert_looking), expected [100,66,100] (block E)"
    rm -f "$VERT_PREVIEW_PNG"
    ctl screenshot "$VERT_PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (vertical preview frame)"
    [ -s "$VERT_PREVIEW_PNG" ] || fail "no vertical preview screenshot was written to $VERT_PREVIEW_PNG"
    echo "vertical preview screenshot: $VERT_PREVIEW_PNG ($(stat -c %s "$VERT_PREVIEW_PNG") bytes)"
    # Read the action bar here, inside its 60-tick window, before any
    # colour counting: nothing has been clicked since point A, so it must
    # still read only `Point A: 100 64 100`.
    vert_pre_bar=$(action_bar)
    echo "action bar after aiming at E without clicking (vertical leg): $vert_pre_bar"
    [ "$vert_pre_bar" = "Point A: 100 64 100" ] \
        || fail "the vertical leg read '$vert_pre_bar' after aiming at E, expected only 'Point A: 100 64 100' (no click may commit anything)"
    # Click E to finish: the proven stand 1.5 south of the column.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl interact 100 66 100 south >/dev/null || fail "cannot click block E (vertical leg)"
    ctl wait 3
    vert_bar=$(action_bar)
    echo "action bar after clicking E (vertical leg): $vert_bar"
    [ "$vert_bar" = "Distance: 2.0 blocks (X: 0, Y: 2, Z: 0)" ] \
        || fail "the vertical click read '$vert_bar', expected 'Distance: 2.0 blocks (X: 0, Y: 2, Z: 0)'"
    # Finished frame: due south, aimed at the box centre [100.5, 65.5, 100.5]
    # as a point (the proven finished-box stand shape), so the whole
    # vertical column and its Y label sit in frame.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 105.5" >/dev/null
    ctl wait 4
    ctl look-at 100.5 65.5 100.5 >/dev/null || fail "cannot aim the camera at the vertical box (vertical finished frame)"
    ctl wait 4
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$VERT_PNG"
    ctl screenshot "$VERT_PNG" >/dev/null || fail "ctl screenshot failed (vertical finished frame)"
    [ -s "$VERT_PNG" ] || fail "no vertical finished screenshot was written to $VERT_PNG"
    echo "vertical finished screenshot: $VERT_PNG ($(stat -c %s "$VERT_PNG") bytes)"
    # Colour counting only now (after both action-bar reads).
    vert_pre_count=$(python3 "$PORT/tools/count-colours.py" "$VERT_PREVIEW_PNG") || fail "the vertical preview PNG could not be parsed"
    echo "parsed vertical preview frame (aim E, no click): $vert_pre_count"
    vert_pre_magenta=$(field magenta "$vert_pre_count")
    vert_pre_pink=$(field pink "$vert_pre_count")
    vert_pre_green=$(field green "$vert_pre_count")
    vert_count=$(python3 "$PORT/tools/count-colours.py" "$VERT_PNG") || fail "the vertical finished PNG could not be parsed"
    echo "parsed vertical finished frame (clicked E): $vert_count"
    vert_magenta=$(field magenta "$vert_count")
    vert_pink=$(field pink "$vert_count")
    vert_green=$(field green "$vert_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$vert_pre_magenta" -lt 40 ] && [ "$vert_pre_pink" -lt 40 ] && [ "$vert_pre_green" -lt 40 ] \
            && [ "$vert_magenta" -lt 40 ] && [ "$vert_pink" -lt 40 ] && [ "$vert_green" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the vertical frames still carry box colours (preview magenta=$vert_pre_magenta pink=$vert_pre_pink green=$vert_pre_green; finished magenta=$vert_magenta pink=$vert_pink green=$vert_green): the counter is not measuring the draw"
        echo "selftest observation (vertical): with submit_custom_geometry skipped neither frame holds MAGENTA (preview magenta=$vert_pre_magenta pink=$vert_pre_pink green=$vert_pre_green; finished magenta=$vert_magenta pink=$vert_pink green=$vert_green)"
        echo "FAIL: SELFTEST (selftest, must fail): the vertical draw was skipped and no frame carried MAGENTA, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$vert_pre_magenta" -ge 40 ] \
        || fail "the vertical preview frame (aim E, no click) put only $vert_pre_magenta MAGENTA pixels on screen (expected >= 40; frame: $vert_pre_count)"
    [ "$vert_pre_pink" -lt 40 ] \
        || fail "the vertical preview frame carries $vert_pre_pink PINK pixels (expected < 40; frame: $vert_pre_count)"
    [ "$vert_pre_green" -lt 40 ] \
        || fail "the vertical preview frame carries $vert_pre_green GREEN pixels (expected < 40; frame: $vert_pre_count)"
    [ "$vert_magenta" -ge 40 ] \
        || fail "the vertical finished frame put only $vert_magenta MAGENTA pixels on screen (expected >= 40; frame: $vert_count)"
    [ "$vert_pink" -lt 40 ] \
        || fail "the vertical finished frame carries $vert_pink PINK pixels (expected < 40; frame: $vert_count)"
    [ "$vert_green" -lt 40 ] \
        || fail "the vertical finished frame carries $vert_green GREEN pixels (expected < 40; frame: $vert_count)"
    echo "VERTICAL RANDOM: preview aimed at E carries MAGENTA ($vert_pre_magenta pixels, pink=$vert_pre_pink green=$vert_pre_green) with the bar still only '$vert_pre_bar'; clicking E finished it ('$vert_bar') and the vertical box carries MAGENTA again ($vert_magenta pixels, pink=$vert_pink green=$vert_green)"
    # Restore the only-A state the retarget leg expects: sneak-clear the
    # finished vertical box, remove E, restart point A (fresh bar window).
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
    ctl wait 2
    ctl key shift down >/dev/null
    ctl wait 3
    [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (vertical restore)"
    ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (vertical restore)"
    ctl wait 3
    ctl key shift up >/dev/null
    ctl wait 2
    vert_cleared=$(action_bar)
    echo "action bar after the sneak click (vertical restore): $vert_cleared"
    [ "$vert_cleared" = "Measurement cleared" ] || fail "the vertical restore read '$vert_cleared', expected 'Measurement cleared'"
    ctl command "execute in minecraft:the_end run setblock 100 66 100 minecraft:air" >/dev/null
    ctl wait 4
    cli_click 100 100
    vert_restored=$(action_bar)
    echo "action bar after restarting point A (vertical restore): $vert_restored"
    [ "$vert_restored" = "Point A: 100 64 100" ] || fail "the vertical restore point A read '$vert_restored', expected 'Point A: 100 64 100'"
fi

# ---------------------------------------------------------------------------
# Preview retarget + hide/reappear (CONFIGURED=2 only): only point A is
# committed (the click above) and both preview targets C (103,64,100) and
# D (100,64,105) stand in the arena. Frame 1 aims the crosshair at C
# *without clicking*: the preview box A->C seeds PINK (`DrawBox::seed`
# `0xd0fe5a6217750e56`, % 16 = 6). Frame 2 aims back at the start block A
# itself (100,64,100) (`looking-at` pos [100,64,100] asserted), still
# without clicking: `box_edges` returns `None` for equal points
# (`src/runtime.rs:739-742`), so `draw_box` (`src/runtime.rs:653-654`) and
# `Session::draw_boxes` (`src/runtime.rs:199-200`) drop the preview and the
# frame must carry pink < 40 and green < 40 (unit test
# `a_preview_on_the_start_block_draws_nothing`, `src/runtime.rs:1077`).
# The action bar is read here, after frame 2 and inside its 60-tick
# window, and must still read only `Point A: 100 64 100` (no `Distance:`).
# Frame 3 aims at empty sky (`looking-at: none`): `player_tick_post`
# (`src/lib.rs:143-148`) feeds a `None` target into `Session::preview`
# (`src/runtime.rs:170-176`), which drops the stored preview, so the sky
# frame must also carry pink < 40 and green < 40
# (`a_preview_with_no_target_is_dropped`). Frame 4 moves to a stand
# within reach of D and aims at D, still without clicking: the preview
# must reappear as A->D, which seeds GREEN (seed `0xc6d2c04b71d248ed`,
# % 16 = 13 — the same endpoints as finished box 2). Frame 4 must carry
# green >= 40 and pink < 40. This leg runs before the finished+preview
# leg so its SELFTEST exit is this leg's own verdict; afterwards D is
# removed, restoring exactly the state that leg expects. It sits
# immediately after the point-A click and keeps its waits short and its
# colour counting after the action-bar read: the pin shows an action bar
# for 60 client ticks (`hud_overlays.rs`, `overlay_time = 60`), so
# `Point A` has expired by the time three screenshot+count cycles have
# run (measured on the sky-hide slice's first attempt). Frame 4 stands
# due south of D looking north — the proven brown-free view of the far
# and two-box legs — because the first attempt's south-east stand put
# 947 brown handle pixels in the counted band.
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    RT1_PNG=${RT1_PNG:-$EVIDENCE/box-retarget-c.png}
    ST_PNG=${ST_PNG:-$EVIDENCE/box-starthide-a.png}
    HID_PNG=${HID_PNG:-$EVIDENCE/box-hide-sky.png}
    RT2_PNG=${RT2_PNG:-$EVIDENCE/box-retarget-d.png}
    echo "== preview-retarget+starthide+skyhide RANDOM leg: aim at C (103,64,100) PINK, aim back at start block A (100,64,100) (preview hides, no click), aim at empty sky (preview hides), then move within reach of D (100,64,105) and aim at D GREEN returns, no clicks =="
    ctl command "execute in minecraft:the_end run setblock 100 64 105 minecraft:stone" >/dev/null
    ctl wait 4
    [ "$(ctl block 100 64 105 | jq -r '.block')" = "minecraft:stone" ] \
        || fail "the retarget block D never read back as stone ($(ctl block 100 64 105 | jq -c '.'))"
    # Frame 1: the proven preview stand south-west of C, aimed at C's centre.
    # Short waits on purpose (see the 60-tick action-bar note above); the
    # colour counts are deferred until after the action-bar read.
    ctl command "execute in minecraft:the_end run tp @s 101.5 64 104.5" >/dev/null
    ctl wait 2
    ctl look-at 103.5 64.5 100.5 >/dev/null || fail "cannot aim the crosshair at C (retarget frame 1)"
    ctl wait 4
    rt1_looking=$(ctl looking-at 2>/dev/null | jq -r '.block // "none"')
    echo "retarget frame 1 camera looking at: $rt1_looking"
    rm -f "$RT1_PNG"
    ctl screenshot "$RT1_PNG" >/dev/null || fail "ctl screenshot failed (retarget frame 1)"
    [ -s "$RT1_PNG" ] || fail "no retarget frame 1 screenshot was written to $RT1_PNG"
    echo "retarget frame 1 screenshot: $RT1_PNG ($(stat -c %s "$RT1_PNG") bytes)"
    # Start-hide frame: from the same stand, aim back at the start block A
    # (100,64,100) itself, still without clicking. The pick must land on A
    # (`looking-at` pos asserted below): the preview target then equals the
    # open start, `box_edges` returns None for equal points, and no box is
    # drawn — the pink A->C preview must vanish without any click.
    ctl look-at 100.5 64.5 100.5 >/dev/null || fail "cannot aim the crosshair back at start block A (start-hide frame)"
    ctl wait 4
    # One capture, both fields: a second `looking-at` re-ask returned empty
    # on the first attempt (its log is kept in var/migration/starthide-attempt1/).
    # The reply nests the pick under `.block` (`{"block": {"block": ...,
    # "pos": [...]}}` — that is why the flat `.block` extractions above print
    # the whole pick object), so pos/blockname read `.block.pos`/`.block.block`.
    st_json=$(ctl looking-at 2>/dev/null)
    st_looking=$(printf '%s\n' "$st_json" | jq -r 'if (.block | type) == "object" then (.block.block // "none") else (.block // "none") end' | head -n 1)
    st_pos=$(printf '%s\n' "$st_json" | jq -c 'if (.block | type) == "object" then (.block.pos // empty) else (.pos // empty) end' | head -n 1)
    echo "start-hide frame camera looking at: $st_looking (pos $st_pos)"
    [ "$st_pos" = "[100,64,100]" ] \
        || fail "the start-hide frame's crosshair is on pos '$st_pos' ($st_looking), expected [100,64,100] (the start block itself)"
    rm -f "$ST_PNG"
    ctl screenshot "$ST_PNG" >/dev/null || fail "ctl screenshot failed (start-hide frame)"
    [ -s "$ST_PNG" ] || fail "no start-hide screenshot was written to $ST_PNG"
    echo "start-hide frame screenshot: $ST_PNG ($(stat -c %s "$ST_PNG") bytes)"
    # Read the action bar here, after the C and start-block aims and before
    # the sky and D aims: a later read pushes it past the 60-tick window
    # (measured on the sky-hide slice's first attempt). Nothing has been
    # clicked since point A, so it must still read only `Point A: ...`.
    rt_bar=$(action_bar)
    echo "action bar after aiming at C then back at start block A without clicking (retarget+starthide leg): $rt_bar"
    [ "$rt_bar" = "Point A: 100 64 100" ] \
        || fail "the retarget+starthide leg read '$rt_bar' after the start-block aim, expected only 'Point A: 100 64 100' (no click may commit or lose anything)"
    # Hide frame: from the same stand, aim up at empty sky (no block within
    # reach in that direction), still without clicking. Short wait: the
    # client tick must re-feed a None target into Session::preview.
    ctl look-at 101.5 78 94.5 >/dev/null || fail "cannot aim the crosshair at empty sky (hide frame)"
    ctl wait 4
    hid_looking=$(ctl looking-at 2>/dev/null | jq -r '.block // "none"')
    echo "hide frame camera looking at: $hid_looking"
    [ "$hid_looking" = "none" ] \
        || fail "the hide frame's crosshair is on '$hid_looking', expected 'none' (empty sky)"
    rm -f "$HID_PNG"
    ctl screenshot "$HID_PNG" >/dev/null || fail "ctl screenshot failed (hide frame)"
    [ -s "$HID_PNG" ] || fail "no hide screenshot was written to $HID_PNG"
    echo "hide frame screenshot: $HID_PNG ($(stat -c %s "$HID_PNG") bytes)"
    # (The action bar was already read after the start-block frame, above,
    # inside its 60-tick window.)
    # Frame 2: move to a stand due south of D within crosshair reach of it
    # (eye to D's centre ~4.2 blocks), aim at D's centre, still no click.
    ctl command "execute in minecraft:the_end run tp @s 100.5 64 109.5" >/dev/null
    ctl wait 2
    ctl look-at 100.5 64.5 105.5 >/dev/null || fail "cannot aim the crosshair at D (retarget frame 2)"
    ctl wait 4
    rt2_looking=$(ctl looking-at 2>/dev/null | jq -r '.block // "none"')
    echo "retarget frame 2 camera looking at: $rt2_looking"
    rm -f "$RT2_PNG"
    ctl screenshot "$RT2_PNG" >/dev/null || fail "ctl screenshot failed (retarget frame 2)"
    [ -s "$RT2_PNG" ] || fail "no retarget frame 2 screenshot was written to $RT2_PNG"
    echo "retarget frame 2 screenshot: $RT2_PNG ($(stat -c %s "$RT2_PNG") bytes)"
    # The action bar was already read after the start-block frame (above),
    # inside its 60-tick window; colour counting only happens now.
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rt1_count=$(python3 "$PORT/tools/count-colours.py" "$RT1_PNG") || fail "the retarget frame 1 PNG could not be parsed"
    echo "parsed retarget frame 1 (aim C): $rt1_count"
    rt1_pink=$(field pink "$rt1_count")
    rt1_green=$(field green "$rt1_count")
    st_count=$(python3 "$PORT/tools/count-colours.py" "$ST_PNG") || fail "the start-hide PNG could not be parsed"
    echo "parsed start-hide frame (aim back at start block A): $st_count"
    st_pink=$(field pink "$st_count")
    st_green=$(field green "$st_count")
    hid_count=$(python3 "$PORT/tools/count-colours.py" "$HID_PNG") || fail "the hide PNG could not be parsed"
    echo "parsed hide frame (aim empty sky): $hid_count"
    hid_pink=$(field pink "$hid_count")
    hid_green=$(field green "$hid_count")
    rt2_count=$(python3 "$PORT/tools/count-colours.py" "$RT2_PNG") || fail "the retarget frame 2 PNG could not be parsed"
    echo "parsed retarget frame 2 (aim D): $rt2_count"
    rt2_green=$(field green "$rt2_count")
    rt2_pink=$(field pink "$rt2_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$rt1_pink" -lt 40 ] && [ "$rt1_green" -lt 40 ] && [ "$st_pink" -lt 40 ] && [ "$st_green" -lt 40 ] && [ "$hid_pink" -lt 40 ] && [ "$hid_green" -lt 40 ] && [ "$rt2_green" -lt 40 ] && [ "$rt2_pink" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the retarget+starthide+skyhide frames still carry preview colours (frame1 pink=$rt1_pink green=$rt1_green; start-hide pink=$st_pink green=$st_green; sky-hide pink=$hid_pink green=$hid_green; frame2 green=$rt2_green pink=$rt2_pink): the counter is not measuring the draw"
        echo "selftest observation (preview-retarget+starthide+skyhide): with submit_custom_geometry skipped no frame holds its dye (frame1 pink=$rt1_pink green=$rt1_green; start-hide pink=$st_pink green=$st_green; sky-hide pink=$hid_pink green=$hid_green; frame2 green=$rt2_green pink=$rt2_pink)"
        echo "FAIL: SELFTEST (selftest, must fail): the preview-retarget+starthide+skyhide draw was skipped and no frame carried its dye, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$rt1_pink" -ge 40 ] \
        || fail "the retarget frame 1 (aim C) put only $rt1_pink PINK pixels on screen (expected >= 40; frame: $rt1_count)"
    [ "$rt1_green" -lt 40 ] \
        || fail "the retarget frame 1 (aim C) already carries $rt1_green GREEN pixels (the D preview; expected < 40; frame: $rt1_count)"
    [ "$st_pink" -lt 40 ] \
        || fail "the start-hide frame (aim back at start block A [100,64,100], looking-at pos asserted) still carries $st_pink PINK pixels (the C preview did not hide on the start block; expected < 40; frame: $st_count)"
    [ "$st_green" -lt 40 ] \
        || fail "the start-hide frame (aim back at start block A [100,64,100]) carries $st_green GREEN pixels (expected < 40; frame: $st_count)"
    [ "$hid_pink" -lt 40 ] \
        || fail "the hide frame (aim empty sky, looking-at: none) still carries $hid_pink PINK pixels (the C preview did not hide; expected < 40; frame: $hid_count)"
    [ "$hid_green" -lt 40 ] \
        || fail "the hide frame (aim empty sky, looking-at: none) carries $hid_green GREEN pixels (expected < 40; frame: $hid_count)"
    [ "$rt2_green" -ge 40 ] \
        || fail "the retarget frame 2 (aim D, no click) put only $rt2_green GREEN pixels on screen (expected >= 40; frame: $rt2_count)"
    [ "$rt2_pink" -lt 40 ] \
        || fail "the retarget frame 2 (aim D) still carries $rt2_pink PINK pixels (the C preview did not retarget; expected < 40; frame: $rt2_count)"
    for fam in red yellow magenta orange lime light_blue cyan purple brown blue; do
        v=$(field "$fam" "$rt2_count")
        [ "$v" -lt 40 ] \
            || fail "the retarget frame 2 carries $v $fam pixels besides green=$rt2_green (expected < 40; frame: $rt2_count)"
    done
    echo "PREVIEW-RETARGET+STARTHIDE+SKYHIDE RANDOM: frame 1 aimed at C carries PINK ($rt1_pink pixels, green=$rt1_green); start-hide frame aimed back at start block A (looking-at pos [100,64,100]) carries pink=$st_pink green=$st_green (< 40, preview hidden on the start block); hide frame aimed at empty sky (looking-at: none) carries pink=$hid_pink green=$hid_green (< 40, preview hidden); frame 2 re-aimed at D without clicking carries GREEN returns ($rt2_green pixels, pink=$rt2_pink); action bar still only '$rt_bar'"
    # Restore the state the legs below expect: remove D, only A committed.
    ctl command "execute in minecraft:the_end run setblock 100 64 105 minecraft:air" >/dev/null
    ctl wait 4
fi


# ---------------------------------------------------------------------------
# The live crosshair preview: only A is committed. Aim the crosshair at the
# preview target C (103,64,100) *without clicking* and screenshot: the client
# tick feeds `crosshair_target` into `Session::preview`, so the box A->C must
# already be drawn before any second click commits it. Stand south-west of C
# within reach (eye to C's south face ~4.6 blocks) so the pick lands on C while
# A, three blocks west, stays in frame. `MEASUREMENTS_SELFTEST=1` skips
# `submit_custom_geometry`, so the inverted leg must count zero red here and
# ends FAIL / EXIT:1 at this assertion.
# ---------------------------------------------------------------------------

PREVIEW_PNG=${PREVIEW_PNG:-$EVIDENCE/preview-box.png}
ctl command "execute in minecraft:the_end run tp @s 101.5 64 104.5" >/dev/null
ctl wait 4
ctl look-at 103.5 64.5 100.5 >/dev/null || fail "cannot aim the crosshair at the preview target (preview leg)"
ctl wait 10
preview_looking=$(ctl looking-at 2>/dev/null | jq -r '.block // "none"')
echo "preview camera looking at: $preview_looking"
ctl wait 4
rm -f "$PREVIEW_PNG"
ctl screenshot "$PREVIEW_PNG" >/dev/null || fail "ctl screenshot failed (preview leg)"
[ -s "$PREVIEW_PNG" ] || fail "no preview screenshot was written to $PREVIEW_PNG"
echo "preview screenshot: $PREVIEW_PNG ($(stat -c %s "$PREVIEW_PNG") bytes)"
preview_count=$(python3 "$PORT/tools/count-colours.py" "$PREVIEW_PNG") || fail "the preview PNG could not be parsed"
echo "parsed preview frame: $preview_count"
preview_yellow=$(family_count yellow "$preview_count")
preview_magenta=$(family_count magenta "$preview_count")
preview_red=$(family_count red "$preview_count")
preview_pink=$(family_count pink "$preview_count")
preview_light_blue=$(family_count light_blue "$preview_count")

# ---------------------------------------------------------------------------
# Finished box + live preview in one frame (CONFIGURED=2 only): finish box 1
# (100,64,100)->(105,64,100), which seeds LIGHT_BLUE under RANDOM, restart
# point A, then aim at preview target C (103,64,100) *without clicking*.
# The finished box must persist while the new unfinished measurement previews
# to C in PINK (seed `0xd0fe5a6217750e56`, % 16 = 6; box 1's seed is
# `0x7568ec072295d0d3`, % 16 = 3 — both re-derived from `DrawBox::seed` and
# pinned by `random_box_colours_vary_between_boxes`). One screenshot from the
# preview stand above must carry both families, each >= 40, every other
# saturated family < 40. This leg runs before the two-box leg so its SELFTEST
# exit is this leg's own verdict; afterwards both measurements are
# sneak-cleared and point A is restarted, restoring the only-A state the
# legs below expect (`Session::click` pops the latest measurement on a
# sneak click, unfinished first: "undone (1 left)", then "cleared").
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    FP_PNG=${FP_PNG:-$EVIDENCE/box-finished-preview-random.png}
    echo "== finished+preview RANDOM leg: finished box1 LIGHT_BLUE persists while a fresh A previews to C (103,64,100) PINK, one frame, no click =="
    cli_click 105 100
    fp_bar=$(action_bar)
    echo "action bar after box 1 finishes (finished+preview leg): $fp_bar"
    [ "$fp_bar" = "$EXPECT" ] || fail "finished+preview box 1 read '$fp_bar', expected '$EXPECT'"
    cli_click 100 100
    fp_a=$(action_bar)
    echo "action bar after restarting point A (finished+preview leg): $fp_a"
    [ "$fp_a" = "Point A: 100 64 100" ] || fail "finished+preview point A read '$fp_a', expected 'Point A: 100 64 100'"
    # The preview stand proven above: south-west of C within reach, aimed at
    # C's centre, no click — the unfinished measurement previews to C while
    # the finished box1 stays drawn.
    ctl command "execute in minecraft:the_end run tp @s 101.5 64 104.5" >/dev/null
    ctl wait 4
    ctl look-at 103.5 64.5 100.5 >/dev/null || fail "cannot aim the crosshair at the preview target (finished+preview leg)"
    ctl wait 10
    fp_looking=$(ctl looking-at 2>/dev/null | jq -r '.block // "none"')
    echo "finished+preview camera looking at: $fp_looking"
    ctl wait 4
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$FP_PNG"
    ctl screenshot "$FP_PNG" >/dev/null || fail "ctl screenshot failed (finished+preview leg)"
    [ -s "$FP_PNG" ] || fail "no finished+preview screenshot was written to $FP_PNG"
    echo "finished+preview screenshot: $FP_PNG ($(stat -c %s "$FP_PNG") bytes)"
    fp_count=$(python3 "$PORT/tools/count-colours.py" "$FP_PNG") || fail "the finished+preview PNG could not be parsed"
    echo "parsed finished+preview frame: $fp_count"
    fp_light_blue=$(field light_blue "$fp_count")
    fp_pink=$(field pink "$fp_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$fp_light_blue" -lt 40 ] && [ "$fp_pink" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the finished+preview frame still carries box colours (light_blue=$fp_light_blue pink=$fp_pink): the counter is not measuring the draw"
        echo "selftest observation (finished+preview): with submit_custom_geometry skipped the frame holds neither family (light_blue=$fp_light_blue pink=$fp_pink)"
        echo "FAIL: SELFTEST (selftest, must fail): the finished+preview draw was skipped and neither LIGHT_BLUE nor PINK appeared, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$fp_light_blue" -ge 40 ] \
        || fail "the finished+preview frame put only $fp_light_blue LIGHT_BLUE pixels on screen (the finished box 1, expected >= 40; frame: $fp_count)"
    [ "$fp_pink" -ge 40 ] \
        || fail "the finished+preview frame put only $fp_pink PINK pixels on screen (the live preview to C, expected >= 40; frame: $fp_count)"
    for fam in red green yellow magenta orange lime cyan purple brown blue; do
        v=$(field "$fam" "$fp_count")
        [ "$v" -lt 40 ] \
            || fail "the finished+preview frame carries $v $fam pixels besides light_blue=$fp_light_blue pink=$fp_pink (expected < 40; frame: $fp_count)"
    done
    echo "FINISHED+PREVIEW RANDOM: one frame carries the finished box in LIGHT_BLUE ($fp_light_blue pixels) and the live preview in PINK ($fp_pink pixels), every other saturated family < 40"
    # Restore the only-A state the legs below expect: sneak-pop the unfinished
    # measurement, then the finished box 1, then restart point A.
    for expect_cleared in "Measurement undone (1 left)" "Measurement cleared"; do
        ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
        ctl wait 2
        ctl key shift down >/dev/null
        ctl wait 3
        [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (finished+preview restore)"
        ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (finished+preview restore)"
        ctl wait 3
        ctl key shift up >/dev/null
        ctl wait 2
        fp_cleared=$(action_bar)
        echo "action bar after the sneak click (finished+preview restore): $fp_cleared"
        [ "$fp_cleared" = "$expect_cleared" ] || fail "the finished+preview restore read '$fp_cleared', expected '$expect_cleared'"
    done
    cli_click 100 100
    fp_restored=$(action_bar)
    echo "action bar after restarting point A (finished+preview restore): $fp_restored"
    [ "$fp_restored" = "Point A: 100 64 100" ] || fail "the finished+preview restore point A read '$fp_restored', expected 'Point A: 100 64 100'"
fi

# ---------------------------------------------------------------------------
# Two finished boxes in one frame (CONFIGURED=2 only): box 1
# (100,64,100)->(105,64,100) seeds LIGHT_BLUE and box 2
# (100,64,100)->(100,64,105) seeds GREEN (runtime `DrawBox::seed`:
# FNV-1a over centre/lengths + Murmur3 fmix64, indexed `seed % 16`;
# box 1 is pinned by `random_box_colours_vary_between_boxes`, box 2
# was re-derived from the same code). Both boxes are finished here,
# before the preview verdict below, so the SELFTEST leg can skip the
# submits and count both families at 0 in this same frame; the preview
# counts above were already captured, so its verdict is unaffected.
# Afterwards the two boxes are sneak-cleared and point A is restarted,
# restoring exactly the state the preview/finished legs expect.
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    TWOBOX_PNG=${TWOBOX_PNG:-$EVIDENCE/box-twobox-random.png}
    echo "== two-box RANDOM leg: box1 (100,64,100)->(105,64,100) LIGHT_BLUE and box2 (100,64,100)->(100,64,105) GREEN in one frame =="
    # C served the preview screenshot above; box 2 needs its own end block D.
    ctl command "execute in minecraft:the_end run setblock 103 64 100 minecraft:air" >/dev/null
    ctl command "execute in minecraft:the_end run setblock 100 64 105 minecraft:stone" >/dev/null
    ctl wait 6
    cli_click 105 100
    tb_bar=$(action_bar)
    echo "action bar after box 1 finishes (two-box leg): $tb_bar"
    [ "$tb_bar" = "$EXPECT" ] || fail "two-box box 1 read '$tb_bar', expected '$EXPECT'"
    cli_click 100 100
    tb_a=$(action_bar)
    echo "action bar after box 2 point A (two-box leg): $tb_a"
    [ "$tb_a" = "Point A: 100 64 100" ] || fail "two-box box 2 point A read '$tb_a', expected 'Point A: 100 64 100'"
    cli_click 100 105
    tb_b=$(action_bar)
    echo "action bar after box 2 finishes (two-box leg): $tb_b"
    [ "$tb_b" = "Distance: 5.0 blocks (X: 0, Y: 0, Z: 5)" ] || fail "two-box box 2 read '$tb_b', expected 'Distance: 5.0 blocks (X: 0, Y: 0, Z: 5)'"
    # The proven level near stand (the finished-box leg below uses it too):
    # a diagonal stand first tried here pitched the held tape's brown handle
    # into the counted band (948 brown pixels at x1086..1124, y505..542 in
    # the discarded frame), while this stand counts brown=0. Both centres
    # are inside the width-2 side of 48 from here.
    ctl command "execute in minecraft:the_end run tp @s 102.5 66 110.5" >/dev/null
    ctl wait 6
    ctl look-at 102.0 64.5 102.0 >/dev/null || fail "cannot aim the camera at the two boxes (two-box leg)"
    ctl wait 6
    ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
    rm -f "$TWOBOX_PNG"
    ctl screenshot "$TWOBOX_PNG" >/dev/null || fail "ctl screenshot failed (two-box leg)"
    [ -s "$TWOBOX_PNG" ] || fail "no two-box screenshot was written to $TWOBOX_PNG"
    echo "two-box screenshot: $TWOBOX_PNG ($(stat -c %s "$TWOBOX_PNG") bytes)"
    twobox_count=$(python3 "$PORT/tools/count-colours.py" "$TWOBOX_PNG") || fail "the two-box PNG could not be parsed"
    echo "parsed two-box frame: $twobox_count"
    twobox_light_blue=$(field light_blue "$twobox_count")
    twobox_green=$(field green "$twobox_count")
    if [ "$SELFTEST" = 1 ]; then
        [ "$twobox_light_blue" -lt 40 ] && [ "$twobox_green" -lt 40 ] \
            || fail "SELFTEST skipped the submits but the two-box frame still carries box colours (light_blue=$twobox_light_blue green=$twobox_green): the counter is not measuring the draw"
        echo "selftest observation (two-box): with submit_custom_geometry skipped the two-box frame holds neither family (light_blue=$twobox_light_blue green=$twobox_green)"
        echo "FAIL: SELFTEST (selftest, must fail): the two-box draw was skipped and neither LIGHT_BLUE nor GREEN appeared, so the inverted assertion fails as required"
        exit 1
    fi
    [ "$twobox_light_blue" -ge 40 ] \
        || fail "the two-box frame put only $twobox_light_blue LIGHT_BLUE pixels on screen (box 1, expected >= 40; frame: $twobox_count)"
    [ "$twobox_green" -ge 40 ] \
        || fail "the two-box frame put only $twobox_green GREEN pixels on screen (box 2, expected >= 40; frame: $twobox_count)"
    for fam in red yellow magenta orange lime pink cyan purple brown blue; do
        v=$(field "$fam" "$twobox_count")
        [ "$v" -lt 40 ] \
            || fail "the two-box frame carries $v $fam pixels besides light_blue=$twobox_light_blue green=$twobox_green (expected < 40; frame: $twobox_count)"
    done
    echo "TWOBOX RANDOM: one frame carries box 1 in LIGHT_BLUE ($twobox_light_blue pixels) and box 2 in GREEN ($twobox_green pixels), every other saturated family < 40"
    # Restore the state the legs below expect (only A committed): remove D,
    # sneak-clear box 2 then box 1, then restart point A.
    ctl command "execute in minecraft:the_end run setblock 100 64 105 minecraft:air" >/dev/null
    ctl wait 4
    for expect_cleared in "Measurement undone (1 left)" "Measurement cleared"; do
        ctl command "execute in minecraft:the_end run tp @s 100.5 64 101.5" >/dev/null
        ctl wait 2
        ctl key shift down >/dev/null
        ctl wait 3
        [ "$(sneaking)" = "true" ] || fail "the player is not sneaking (two-box restore)"
        ctl interact 100 64 100 south >/dev/null || fail "cannot sneak-click block A (two-box restore)"
        ctl wait 3
        ctl key shift up >/dev/null
        ctl wait 2
        cleared_bar=$(action_bar)
        echo "action bar after the sneak click (two-box restore): $cleared_bar"
        [ "$cleared_bar" = "$expect_cleared" ] || fail "the two-box restore read '$cleared_bar', expected '$expect_cleared'"
    done
    cli_click 100 100
    restored_bar=$(action_bar)
    echo "action bar after restarting point A (two-box restore): $restored_bar"
    [ "$restored_bar" = "Point A: 100 64 100" ] || fail "the two-box restore point A read '$restored_bar', expected 'Point A: 100 64 100'"
fi

if [ "$SELFTEST" = 1 ]; then
    [ "$preview_yellow" -lt 40 ] && [ "$preview_magenta" -lt 40 ] && [ "$preview_red" -lt 40 ] \
        && [ "$preview_pink" -lt 40 ] && [ "$preview_light_blue" -lt 40 ] \
        || fail "SELFTEST skipped the draw but the preview frame still carries box colours (yellow=$preview_yellow magenta=$preview_magenta red=$preview_red pink=$preview_pink light_blue=$preview_light_blue): the counter is not measuring the draw"
    echo "selftest observation: with submit_custom_geometry skipped the preview frame holds no box colour (yellow=$preview_yellow magenta=$preview_magenta red=$preview_red pink=$preview_pink light_blue=$preview_light_blue)"
    echo "FAIL: SELFTEST (selftest, must fail): the preview draw was skipped and no box colour appeared, so the inverted assertion fails as required"
    exit 1
fi
if [ "$CONFIGURED" = 1 ]; then
    [ "$preview_magenta" -ge 40 ] \
        || fail "the configured preview put only $preview_magenta magenta pixels on screen before any second click (expected >= 40; frame: red=$preview_red yellow=$preview_yellow)"
    [ "$preview_yellow" -lt 40 ] \
        || fail "the configured preview still carries $preview_yellow yellow pixels (the previous colour; expected < 40)"
    echo "PREVIEW CONFIGURED: aiming at the target without clicking drew the A->crosshair box in the configured magenta — $preview_magenta magenta pixels, $preview_yellow yellow"
elif [ "$CONFIGURED" = 2 ]; then
    # The preview box (100,64,100)->(103,64,100) seeds to PINK under RANDOM
    # (runtime test `random_box_colours_vary_between_boxes`), a different dye
    # from the finished box's LIGHT_BLUE — each box picks its own.
    [ "$preview_pink" -ge 40 ] \
        || fail "the RANDOM preview put only $preview_pink pink pixels on screen before any second click (expected >= 40; frame: $preview_count)"
    [ "$preview_light_blue" -lt 40 ] && [ "$preview_yellow" -lt 40 ] && [ "$preview_magenta" -lt 40 ] \
        || fail "the RANDOM preview carries a second family (light_blue=$preview_light_blue yellow=$preview_yellow magenta=$preview_magenta); expected pink alone"
    echo "PREVIEW RANDOM: aiming at the target without clicking drew the A->crosshair box in the RANDOM pink — $preview_pink pink pixels, light_blue=$preview_light_blue yellow=$preview_yellow magenta=$preview_magenta"
else
    [ "$preview_yellow" -ge 40 ] || fail "the live crosshair preview put only $preview_yellow yellow pixels on screen before any second click (expected >= 40)"
    echo "PREVIEW: aiming at the target without clicking drew the A->crosshair box in the default yellow — $preview_yellow yellow pixels"
fi

# C has served the preview; remove it so the finished-box frame below is the
# same two-block arena the drawn-box slice proved.
ctl command "execute in minecraft:the_end run setblock 103 64 100 minecraft:air" >/dev/null
ctl wait 4

cli_click 105 100
vis_bar=$(action_bar)
echo "action bar in the offscreen leg: $vis_bar"
[ "$vis_bar" = "$EXPECT" ] || fail "the offscreen clicks read '$vis_bar', expected '$EXPECT'"

# Viewing stand: south of the box's midpoint, a level above. The camera is aimed with
# `look-at-block` at the box's centre (mcwdoors' proven call) rather than a guessed yaw: the
# 2026-12-09 run fixed the view with `tp … 0 20`, which left yaw 0 while the stand is south of
# the box, so the frame held only sky and the floor's top face — a camera error, not a draw one.
ctl command "execute in minecraft:the_end run tp @s 102.5 66 110.5" >/dev/null
ctl wait 4
# Aim at the box's centre as a *point*, not a block: `look-at-block` requires a visible
# face of that exact cube and refused three times on 2026-12-09 ("no face of block … is
# visible"), which is a property of the harness aiming, not of the draw. A point aim only
# sets yaw/pitch, and it still centres the 6-block box in the frame from 9.5 blocks south.
ctl look-at 103.0 64.5 100.5 >/dev/null || fail "cannot aim the camera at the box (visual leg)"
ctl wait 4
ctl state | jq -c '{dimension, pos: .player.position, yaw, pitch}'
looking=$(ctl looking-at 2>/dev/null | jq -r '.block // "none"')
echo "camera looking at: $looking"

ctl wait 4
rm -f "$VIS_PNG"
ctl screenshot "$VIS_PNG" >/dev/null || fail "ctl screenshot failed"
[ -s "$VIS_PNG" ] || fail "no screenshot was written to $VIS_PNG"
echo "screenshot: $VIS_PNG ($(stat -c %s "$VIS_PNG") bytes)"

count=$(python3 "$PORT/tools/count-colours.py" "$VIS_PNG") || fail "the PNG could not be parsed"
echo "parsed frame: $count"
yellow=$(family_count yellow "$count")
magenta=$(family_count magenta "$count")
red=$(family_count red "$count")
light_blue=$(field light_blue "$count")
near_light_blue=$light_blue

if [ "$SELFTEST" = 1 ]; then
    [ "$yellow" -lt 40 ] && [ "$magenta" -lt 40 ] && [ "$red" -lt 40 ] \
        || fail "SELFTEST skipped the draw but the frame still carries box colours (yellow=$yellow magenta=$magenta red=$red): the counter is not measuring the draw"
    # The verdict `check-e2e-logs.py` reads is the last line matching `^(PASS|FAIL):` — the
    # colon must follow the keyword directly, so `FAIL (selftest):` does NOT match and the
    # earlier `PASS:` won, reporting "PASS with EXIT:1" (2026-12-09). The inverted leg prints
    # the campaign's `FAIL:` form: it means "the inverted assertion held", and stays EXIT:1.
    echo "selftest observation: with submit_custom_geometry skipped the frame holds no box colour (yellow=$yellow magenta=$magenta red=$red)"
    echo "FAIL: SELFTEST (selftest, must fail): the draw was skipped and no box colour appeared, so the inverted assertion fails as required"
    exit 1
fi

# The box's long edges run ~200 px; 40 is far under any real box and far over
# antialiasing noise. A frame with no draw counts 0 in every family.
if [ "$CONFIGURED" = 1 ]; then
    [ "$magenta" -ge 40 ] \
        || fail "the configured drawn box put only $magenta magenta pixels on screen (expected >= 40; frame: red=$red yellow=$yellow)"
    [ "$yellow" -lt 40 ] \
        || fail "the configured drawn box still carries $yellow yellow pixels (the previous colour; expected < 40)"
    echo "PASS: the tape drew the measured box in the configured magenta (lineColor=MAGENTA, width 6) — $magenta magenta pixels, $yellow yellow, in the offscreen frame"
elif [ "$CONFIGURED" = 2 ]; then
    # RANDOM near leg (width 2 at this ~10-block stand): the finished box
    # seeds to LIGHT_BLUE, and exactly one saturated dye family may carry it.
    # The greyscale families (white/gray/light_gray/black) match the End sky,
    # stone and HUD by construction and are reported in the parsed line, not
    # asserted ~0.
    [ "$light_blue" -ge 40 ] \
        || fail "the RANDOM near drawn box put only $light_blue light_blue pixels on screen (expected >= 40; frame: $count)"
    for fam in red green yellow magenta orange lime pink cyan purple brown blue; do
        v=$(field "$fam" "$count")
        [ "$v" -lt 40 ] \
            || fail "the RANDOM near frame carries $v $fam pixels besides light_blue=$light_blue (expected < 40; frame: $count)"
    done
    echo "PASS: the tape drew the measured box in the RANDOM light_blue at width 2 (near stand) — $light_blue light_blue pixels, every other saturated family < 40, in the offscreen frame"
else
    [ "$yellow" -ge 40 ] || fail "the drawn box put only $yellow yellow pixels on screen (expected >= 40)"
    echo "PASS: the tape drew the measured box in the default yellow — $yellow yellow pixels in the offscreen frame"
fi

# ---------------------------------------------------------------------------
# Far width (CONFIGURED=2 only): the same finished box from two more stands.
# Mid stand ~44 blocks from the centre (< 48, so lineWidth=2) and far stand
# ~52 blocks (> 48, so lineWidthMax=10). Projected line length scales as
# 1/distance, so unfogged a width-10 far total should beat the width-2 mid
# total by ~5 * 44/52 ~= 4x; distance fog dims the far line cores, so the
# assertion demands >= 1.5x (a far leg stuck at width 2 would land at ~0.85x
# unfogged, lower fogged, and fail). `FARWIDTH_SELFTEST=1` inverts the ratio
# expectation, so that run ends FAIL / EXIT:1 by design.
# ---------------------------------------------------------------------------
if [ "$CONFIGURED" = 2 ]; then
    MID_PNG=${MID_PNG:-$EVIDENCE/box-farwidth-mid.png}
    FAR_PNG=${FAR_PNG:-$EVIDENCE/box-farwidth-far.png}
    echo "== far-width leg: mid stand (<48, width 2) then far stand (>48, width 10), RANDOM light_blue =="

    ctl command "execute in minecraft:the_end run tp @s 103.5 66 144.5" >/dev/null
    ctl wait 6
    ctl look-at 103.0 64.5 100.5 >/dev/null || fail "cannot aim the camera at the box (mid stand)"
    ctl wait 4
    mid_dist=$(centre_dist)
    echo "mid stand player position: $(ctl state | jq -c '.player.position'), centre distance (feet): $mid_dist"
    rm -f "$MID_PNG"
    ctl screenshot "$MID_PNG" >/dev/null || fail "ctl screenshot failed (mid stand)"
    [ -s "$MID_PNG" ] || fail "no mid-stand screenshot was written to $MID_PNG"
    echo "mid screenshot: $MID_PNG ($(stat -c %s "$MID_PNG") bytes)"
    mid_count=$(python3 "$PORT/tools/count-colours.py" "$MID_PNG") || fail "the mid PNG could not be parsed"
    echo "parsed mid frame: $mid_count"
    mid_light_blue=$(field light_blue "$mid_count")
    awk -v d="$mid_dist" 'BEGIN { exit !(d > 30 && d < 48) }' \
        || fail "the mid stand is $mid_dist blocks from the centre, expected < 48 (width-2 side)"
    [ "$mid_light_blue" -ge 40 ] \
        || fail "the mid width-2 frame put only $mid_light_blue light_blue pixels on screen (expected >= 40; frame: $mid_count)"

    ctl command "execute in minecraft:the_end run tp @s 103.5 66 152.5" >/dev/null
    ctl wait 6
    ctl look-at 103.0 64.5 100.5 >/dev/null || fail "cannot aim the camera at the box (far stand)"
    ctl wait 4
    far_dist=$(centre_dist)
    echo "far stand player position: $(ctl state | jq -c '.player.position'), centre distance (feet): $far_dist"
    # Held-tape pose retry (reversed slice, measured): the far stand is a
    # falling stand over the void, and the held tape's bobbing pose at
    # capture tick can put ~1100 brown handle pixels in the counted band
    # (far brown=1093 while the identically-timed mid frame counted 1, in
    # the same run). The brown family here is the tape's own handle, not a
    # dye box (the box dye is light_blue, asserted below either way).
    # Re-aim and re-capture a few ticks later until the pose leaves the
    # band; the final frame is the one asserted. Bounded: the last capture
    # is used (and fails honestly) if every pose intrudes.
    far_try=0
    while :; do
        far_try=$((far_try + 1))
        rm -f "$FAR_PNG"
        ctl screenshot "$FAR_PNG" >/dev/null || fail "ctl screenshot failed (far stand)"
        [ -s "$FAR_PNG" ] || fail "no far screenshot was written to $FAR_PNG"
        far_brown=$(field brown "$(python3 "$PORT/tools/count-colours.py" "$FAR_PNG")")
        echo "far screenshot attempt $far_try: $FAR_PNG ($(stat -c %s "$FAR_PNG") bytes), brown=$far_brown"
        [ "$far_brown" -lt 40 ] && break
        [ "$far_try" -ge 6 ] && break
        ctl wait 3
        ctl look-at 103.0 64.5 100.5 >/dev/null || fail "cannot re-aim the camera at the box (far stand retry)"
        ctl wait 2
    done
    # The far stands are over the void (the arena floor ends at z=111): the
    # player is falling from y=66 the whole leg. Return to the arena floor
    # immediately, before the recipe leg below loses the player entirely.
    ctl command "execute in minecraft:the_end run tp @s 102.5 64 110.5" >/dev/null
    ctl wait 6
    arena_pos=$(ctl state | jq -r '.player.position | @tsv')
    echo "returned to the arena floor: player position $arena_pos"
    echo "$arena_pos" | awk -F '\t' '$2 < 63.5 || $2 > 65 { exit 1 }' \
        || fail "the player did not recover onto the arena floor after the far leg (position $arena_pos)"
    far_count=$(python3 "$PORT/tools/count-colours.py" "$FAR_PNG") || fail "the far PNG could not be parsed"
    echo "parsed far frame: $far_count"
    far_light_blue=$(field light_blue "$far_count")
    awk -v d="$far_dist" 'BEGIN { exit !(d > 48) }' \
        || fail "the far stand is $far_dist blocks from the centre, expected > 48 (width-10 side)"
    [ "$far_light_blue" -ge 40 ] \
        || fail "the far width-10 frame put only $far_light_blue light_blue pixels on screen (expected >= 40; frame: $far_count)"
    for fam in red green yellow magenta orange lime pink cyan purple brown blue; do
        v=$(field "$fam" "$far_count")
        [ "$v" -lt 40 ] \
            || fail "the far frame carries $v $fam pixels besides light_blue=$far_light_blue (expected < 40: exactly one dye family carries the far box; frame: $far_count)"
    done
    if [ "$FARWIDTH_SELFTEST" = 1 ]; then
        if [ "$far_light_blue" -ge $((mid_light_blue * 3 / 2)) ]; then
            echo "FAIL: FARWIDTH SELFTEST: the inverted expectation (far total within the width-2 mid total) does not hold — far=$far_light_blue light_blue pixels at $far_dist blocks vs mid=$mid_light_blue at $mid_dist blocks, so the inverted assertion fails as required"
            exit 1
        fi
        fail "FARWIDTH_SELFTEST: the far total ($far_light_blue) did not beat 1.5x the mid total ($mid_light_blue), so the width-10 leg itself is broken — a real failure, not the inverted leg"
    fi
    [ "$far_light_blue" -ge $((mid_light_blue * 3 / 2)) ] \
        || fail "the far width-10 total ($far_light_blue light_blue pixels at $far_dist blocks) is not >= 1.5x the mid width-2 total ($mid_light_blue at $mid_dist blocks); a width-2 far leg would land near parity"
    echo "FARWIDTH: far stand $far_dist blocks carries $far_light_blue light_blue pixels (width 10) vs mid stand $mid_dist blocks $mid_light_blue (width 2) vs near stand $near_light_blue; exactly one saturated dye family (light_blue) carries the far box, every other saturated family < 40"
fi

# ---------------------------------------------------------------------------
# The carried recipe (deviation 6): craft measurements:tape_measure in a real
# crafting table, exactly as data/measurements/recipe/tape_measure.json declares:
#
#     G = minecraft:gray_wool   I = #c:ingots/iron (= minecraft:iron_ingot here)
#     Y = minecraft:yellow_wool
#     pattern: " G " / "GIY" / " GY"   ->   gray x3, iron x1, yellow x2 (six
#     occupied cells, no result remainder), result measurements:tape_measure x1.
#
# The crafting-table interaction (grid slots 100..108 row-major, result 200,
# one stack picked up from the inventory, one item right-clicked into a cell)
# follows ports/rftoolsbase/tools/e2e-craft.sh, proven at this pin. Survival
# mode is used so taking the result actually consumes the grid items (creative
# crafting does not spend them). Before/after counts are parsed from
# `ctl inventory` (.counts), and the result is parsed from the result slot
# before it is taken.
#
# Wrong-layout control: swap the top-middle gray wool (101) with the iron
# ingot (104); the result slot must stay empty and the swapped items must
# still be in the grid. `RECIPE_SELFTEST=1` instead inverts the correct-layout
# expectation (demands an empty result), so that run ends FAIL / EXIT:1 by
# design — with the FAIL printed directly (no log dump after it) so it stays
# inside the gate's tail.
# ---------------------------------------------------------------------------
echo "== recipe leg: craft $TOOL from tape_measure.json (' G ' / 'GIY' / ' GY') =="
count_item() { ctl inventory | jq -r --arg i "$1" '.counts[$i] // 0'; }
craft_result() { ctl screen | jq -r '[.slots[]? | select(.slot == 200 and ((.item // "") != "")) | "\(.item) x\(.count)"] | first // "empty"'; }
grid_items() { ctl screen | jq -c '[.slots[]? | select(.slot >= 100 and .slot <= 108) | select((.item // "") != "") | {slot, item, count}]'; }
inventory_counts() {
    echo "gray_wool=$(count_item minecraft:gray_wool) iron_ingot=$(count_item minecraft:iron_ingot) yellow_wool=$(count_item minecraft:yellow_wool) tape_measure=$(count_item "$TOOL")"
}
place_one() { # place_one ITEM CELL — pick the stack up, right-click one into the cell, put it back
    local item=$1 cell=$2 src
    src=$(ctl screen | jq -r --arg i "$item" '[.slots[]? | select(.slot < 100 and .item == $i) | .slot] | first // ""')
    [ -n "$src" ] || fail "no $item in the inventory for the recipe"
    ctl click-slot "$src" >/dev/null
    ctl wait 1 >/dev/null
    ctl click-slot "$cell" right >/dev/null
    ctl wait 1 >/dev/null
    ctl click-slot "$src" >/dev/null
    ctl wait 1 >/dev/null
}
open_table() { # open_table X Y Z — (re)place the table in the End arena and open its grid
    ctl close >/dev/null 2>&1 || true
    ctl wait 2 >/dev/null
    ctl setblock "$1" "$2" "$3" minecraft:air >/dev/null
    ctl setblock "$1" "$2" "$3" minecraft:crafting_table >/dev/null
    ctl wait 2 >/dev/null
    [ "$(ctl block "$1" "$2" "$3" | jq -r '.block')" = "minecraft:crafting_table" ] \
        || fail "the crafting table did not appear at $1 $2 $3 ($(ctl block "$1" "$2" "$3" | jq -c '.'))"
    ctl command "execute in minecraft:the_end run tp @s $(($1 - 1)).5 $2 $3.5" >/dev/null
    ctl wait 4 >/dev/null
    ctl interact "$1" "$2" "$3" >/dev/null || fail "the crafting table did not take the click"
    ctl wait 6 >/dev/null
    local grid
    grid=$(ctl screen | jq '[.slots[]? | select(.slot >= 100)] | length')
    [ "$grid" = 10 ] || fail "the crafting table did not open its grid ($grid grid slots)"
}
give_recipe_ingredients() {
    ctl command "clear @s" >/dev/null
    ctl wait 3 >/dev/null
    ctl give minecraft:gray_wool 3 >/dev/null || fail "cannot give minecraft:gray_wool"
    ctl give minecraft:iron_ingot 1 >/dev/null || fail "cannot give minecraft:iron_ingot"
    ctl give minecraft:yellow_wool 2 >/dev/null || fail "cannot give minecraft:yellow_wool"
    ctl wait 6 >/dev/null
}
assert_before_counts() { # parsed before-counts, printed by the caller as the same string
    local gray iron yellow tape
    gray=$(count_item minecraft:gray_wool); iron=$(count_item minecraft:iron_ingot)
    yellow=$(count_item minecraft:yellow_wool); tape=$(count_item "$TOOL")
    [ "$gray" -eq 3 ] && [ "$iron" -eq 1 ] && [ "$yellow" -eq 2 ] && [ "$tape" -eq 0 ] \
        || fail "before crafting: gray_wool=$gray iron_ingot=$iron yellow_wool=$yellow tape_measure=$tape, expected 3/1/2/0"
}

ctl command "gamemode survival @s" >/dev/null
ctl wait 3 >/dev/null

# Correct layout first.
give_recipe_ingredients
before_counts=$(inventory_counts)
echo "before crafting inventory (parsed ctl inventory .counts): $before_counts"
assert_before_counts
open_table 108 64 100
place_one minecraft:gray_wool 101
place_one minecraft:gray_wool 103
place_one minecraft:iron_ingot 104
place_one minecraft:yellow_wool 105
place_one minecraft:gray_wool 107
place_one minecraft:yellow_wool 108
correct_result=$(craft_result)
echo "correct layout (' G '/'GIY'/' GY') result slot 200: '$correct_result' (grid $(grid_items))"
if [ "$RECIPE_SELFTEST" = 1 ]; then
    if [ "$correct_result" = "$TOOL x1" ]; then
        echo "FAIL: RECIPE SELFTEST: the inverted expectation (empty result for the correct layout) does not hold — the correct layout crafted '$correct_result', so the inverted assertion fails as required"
        exit 1
    fi
    fail "RECIPE_SELFTEST: the correct layout crafted '$correct_result', expected '$TOOL x1' — the recipe itself is broken, so this is a real failure, not the inverted leg"
fi
[ "$correct_result" = "$TOOL x1" ] \
    || fail "the declared layout crafted '$correct_result', expected '$TOOL x1' (grid $(grid_items))"
ctl click-slot 200 shift >/dev/null || fail "taking the craft result failed"
ctl wait 4 >/dev/null
after_counts=$(inventory_counts)
echo "after crafting inventory (parsed ctl inventory .counts): $after_counts"
a_gray=$(count_item minecraft:gray_wool); a_iron=$(count_item minecraft:iron_ingot)
a_yellow=$(count_item minecraft:yellow_wool); a_tape=$(count_item "$TOOL")
[ "$a_tape" -eq 1 ] && [ "$a_gray" -eq 0 ] && [ "$a_iron" -eq 0 ] && [ "$a_yellow" -eq 0 ] \
    || fail "after crafting: gray_wool=$a_gray iron_ingot=$a_iron yellow_wool=$a_yellow tape_measure=$a_tape, expected 0/0/0/1"
[ "$(grid_items)" = "[]" ] || fail "the grid was not emptied by taking the result: $(grid_items)"
echo "RECIPE: correct layout crafted '$correct_result'; inventory $before_counts -> $after_counts; grid empty"
ctl close >/dev/null 2>&1 || true
ctl wait 3 >/dev/null

# Wrong-layout control: iron and the top-middle gray wool swapped (101 <-> 104).
echo "== recipe control: swapped layout (iron at 101, gray wool at 104) =="
give_recipe_ingredients
wrong_before=$(inventory_counts)
echo "before control inventory (parsed ctl inventory .counts): $wrong_before"
assert_before_counts
open_table 108 64 100
place_one minecraft:iron_ingot 101
place_one minecraft:gray_wool 103
place_one minecraft:gray_wool 104
place_one minecraft:yellow_wool 105
place_one minecraft:gray_wool 107
place_one minecraft:yellow_wool 108
wrong_result=$(craft_result)
wrong_grid=$(grid_items)
echo "swapped layout result slot 200: '$wrong_result' (grid $wrong_grid)"
[ "$wrong_result" = "empty" ] \
    || fail "the swapped layout crafted '$wrong_result', expected an empty result slot"
echo "$wrong_grid" | jq -e 'map(select(.slot == 101 and .item == "minecraft:iron_ingot")) | length == 1' >/dev/null \
    || fail "the control's iron is not in cell 101 (grid $wrong_grid), so the control did not hold"
echo "$wrong_grid" | jq -e 'map(select(.slot == 104 and .item == "minecraft:gray_wool")) | length == 1' >/dev/null \
    || fail "the control's gray wool is not in cell 104 (grid $wrong_grid), so the control did not hold"
ctl close >/dev/null 2>&1 || true
ctl wait 3 >/dev/null
ctl command "gamemode creative @s" >/dev/null
ctl wait 2 >/dev/null
echo "PASS: the carried tape_measure recipe crafts in a real crafting table — result slot '$TOOL x1' taken to inventory x1; before ($before_counts) -> after ($after_counts), i.e. 3 gray wool, 1 iron ingot and 2 yellow wool consumed and the grid emptied; the swapped-cell control (iron at 101, gray wool at 104) left the result slot empty with its ingredients still in the grid"

