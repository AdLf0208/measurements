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
# Its `horizon-ctl` (or the exported one, via `launcher-game.sh env measurements`)
# drives the run.
set -Eeuo pipefail
export LC_ALL=C

CLONE=${CLONE:-$(cd "$(dirname "$0")/../../.." && pwd)}
PORT=$CLONE/ports/measurements
CTL=${CTL:-}
GAME=${GAME:-}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
EVIDENCE=${EVIDENCE:-$CLONE/ports/_shared/evidence/measurements/client-box}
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
if [ "$SELFTEST" = 1 ]; then
    [ "$preview_yellow" -lt 40 ] && [ "$preview_magenta" -lt 40 ] && [ "$preview_red" -lt 40 ] \
        && [ "$preview_pink" -lt 40 ] && [ "$preview_light_blue" -lt 40 ] \
        || fail "SELFTEST skipped the draw but the preview frame still carries box colours (yellow=$preview_yellow magenta=$preview_magenta red=$preview_red pink=$preview_pink light_blue=$preview_light_blue): the counter is not measuring the draw"
    echo "selftest observation: with submit_custom_geometry skipped the preview frame holds no box colour (yellow=$preview_yellow magenta=$preview_magenta red=$preview_red pink=$preview_pink light_blue=$preview_light_blue)"
    echo "FAIL: SELFTEST: the preview draw was skipped and no box colour appeared, so the inverted assertion fails as required"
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
    echo "FAIL: SELFTEST: the draw was skipped and no box colour appeared, so the inverted assertion fails as required"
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
    rm -f "$FAR_PNG"
    ctl screenshot "$FAR_PNG" >/dev/null || fail "ctl screenshot failed (far stand)"
    [ -s "$FAR_PNG" ] || fail "no far screenshot was written to $FAR_PNG"
    echo "far screenshot: $FAR_PNG ($(stat -c %s "$FAR_PNG") bytes)"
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

