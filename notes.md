# Measurements — port notes

Ported from **Measurements 3.0.3** (`Mrbysco/Measurements`, **MIT**;
`gradle.properties` `version=3.0.3`, `minecraft_version=1.21.1`,
`neo_version=21.1.145`) for Minecraft Java 1.21.1 NeoForge, rewritten against
Horizon **26.3** at pin `c9d474d` / horizon-mixins `d9c83d7`.

**LOCAL-ONLY** until the maintainer approves publishing (ARCHITECTURE.md §8).
The licence is MIT, so derivatives are allowed; publication still needs the
maintainer's approval.

Status: **migrated to the SDK format (0.2.0) on 2026-11-18** — one flat
`measurements.hmod` at Horizon `0b14f8a` / mixins `e59da90`, `runtime.rs` byte-identical,
`cargo horizon-mod check` green for the native and `wasm32` legs, and 17 tests passing. The
in-game evidence below (the `measurements:tape_measure` item, a fail-capable The End e2e, the
default PASS and the stick counterfactual) is from the **retired `.hnmod` bundle** and has not
been re-run against this package: no launcher instance exists on this machine. See
§"Migration to the SDK format" for the mapping and the gaps.

## Behaviour (slice 1)

- **Item** `measurements:tape_measure`: right-click a block to place point A,
  right-click again to place point B and finish the measurement. The action bar
  shows `Distance: <d> blocks (X: <dx>, Y: <dy>, Z: <dz>)`.
- **Distance** is Euclidean over the coordinate differences; the distance is
  printed with one decimal (`5.0`, `7.1`, `0.0`) and the deltas as integers.
- **Next click** after a finished measurement starts a new point A.
- **Shift-right-click** removes the **latest** measurement (upstream's
  `undo`), reporting `Measurement undone (N left)` or `Measurement cleared`
  when none remain; the next click starts a new A.
- **Same block twice** reports `Distance: 0.0 blocks (X: 0, Y: 0, Z: 0)`.
- **Reset**: the session is dropped when the tape is no longer in the main
  hand (`player_tick`), when the player changes dimension, and when a player
  leaves (pruned at `server_tick` End; the pin has no quit hook).

## Upstream semantics (file:line in the 3.0.3 checkout)

The analysis clone was `Mrbysco/Measurements` @
`ebdb995e7ceefdb1f7e09a8e803560f27b009e1f` (2025-09-02, branch `multi/1.21`,
no release tags in the shallow clone). Files read:
`item/TapeItem.java`, `registration/MeasurementRegistry.java`,
`client/BoxHandler.java`, `client/MeasurementBox.java`,
`client/ClientClass.java`, `client/LineRenderType.java`,
`platform/NeoForgePlatformHelper.java`, `platform/FabricPlatformHelper.java`,
`config/TextColor.java`, the item model/lang and the generated recipe.

| Behaviour | Evidence |
|---|---|
| One item `measurements:tape_measure`, plain `Item.Properties()` | `MeasurementRegistry.java:21` |
| `useOn` adds the clicked pos to `BoxHandler` for a valid user | `TapeItem.java:14-23` |
| "Valid user" is client-side only (not FakePlayer) | `NeoForgePlatformHelper.java:13-15`; `FabricPlatformHelper.java:11-13` |
| One global static `List<MeasurementBox>`; not per player, not a component | `BoxHandler.java:12-13` |
| Shift-click = `undo()` (remove the latest box), not clear-all | `BoxHandler.java:15-19`, `43-47` |
| First click starts a box; second sets the end and finishes it; a click after a finished box starts a new one | `BoxHandler.java:21-37` |
| An unfinished box follows the crosshair each client tick | `ClientClass.java:27-47` |
| Clear on login/logout and whenever the tape is not held (both hands) | `ClientClass.java:19-25`, `27-32` |
| Box AABB is `min(a,b) .. max(a,b)+1`, so each side is the inclusive count `|Δ|+1` | `MeasurementBox.java:68-78` |
| Labels are the three integer axis sizes only; no Euclidean distance or chat/action-bar text | `MeasurementBox.java:118-122`, `170-172` |
| A box renders only in its own dimension | `MeasurementBox.java:85-86`, `46-49` |
| Recipe: gray wool / `#c:ingots/iron` / yellow wool, ` G / GIY / GY` | `neoforge/src/generated/resources/data/measurements/recipe/tape_measure.json` |
| Item name "Tape Measure" | `assets/measurements/lang/en_us.json:3` |

The detailed extraction is preserved in
[`../_shared/upstream/measurements/FINDINGS.md`](../_shared/upstream/measurements/FINDINGS.md)
(the Java clone itself was deleted after analysis).

## Hooks (pin `c9d474d`)

| Hook | Helper | What it does |
|---|---|---|
| `use_item_on` (v1, HEAD, API 13) | `use_item_on.rs` | With the tape: click A / finish B / shift-remove the latest, then send the action-bar line. |
| `player_tick` (v1, HEAD, API 31) | `player_tick.rs` | Drop the session while the tape is not in the main hand. |
| `server_tick` (v1, HEAD, API 4) | `server_tick.rs` | At `ServerTickEnd`, prune sessions of players who left. |

The readout uses `native_action_bar(uuid, Text)`; the acting player comes from
`native_acting_player()`. Embedded tests run as `game::measurements::tests`.

## Content (`.hmod`)

No ATM10 jar was carried for this mod (`ports/_shared/carry-work/` has none),
so the content half was assembled from the **MIT upstream repository's own**
assets and data rather than a vanilla placeholder:

- `data/measurements/horizon/item/tape_measure.json`: `template`
  `minecraft:stick` (a plain item; no block item, default stack 64 like
  upstream's plain `Item.Properties()`), `max_stack_size` not overridden.
- `assets/measurements/items/tape_measure.json` + `models/item/tape_measure.json`
  (parent `minecraft:item/generated`, layer0 `measurements:item/tape_measure2`)
  and the real 16×16 upstream texture `tape_measure2.png` (2264 B). Nothing was
  invented.
- `assets/measurements/lang/{en_us,ru_ru,tr_tr}.json` (upstream, with
  `itemGroup.measurements` added to `en_us`).
- `data/measurements/recipe/tape_measure.json` (upstream shape; NeoForge
  `#c:ingots/iron` kept and supplied by
  `data/c/tags/item/ingots/iron.json` → `minecraft:iron_ingot`).
- `data/measurements/horizon/creative_tab/tape_measure.json` lists the item.

`horizon-mod check`: `measurements 3.0.3 (mod, API 0.2, both)`, **4497 bytes**,
SHA-256 `9e48744c5ce8b529bcef6e017da46eb6caef5dd5f58d4ca73b0c41ffa2b5f82a`,
11 files, unsigned, "no code: content only". The item is `/give`-able and the
e2e held it (`held: measurements:tape_measure`); the Measurements creative tab
is declared.

## Deviations and gaps

1. **Delivery is the action bar *and* an in-world box (closed 2026-12-09/10).**
   Upstream is a client-only renderer: `MeasurementBox` draws an AABB and three
   axis labels (`MeasurementBox.java:118-173`). It has no chat/action-bar
   readout and no Euclidean distance. The port draws the box through
   `Hooks::submit_custom_geometry` (0.2.3) and keeps the action-bar readout as
   the textual half (deviation 2); the draw configuration is carried since
   0.2.4 (see the config slice below).
2. **Added distance and integer deltas.** The port prints the Euclidean
   distance (one decimal) and coordinate differences (`|Δ|`). Upstream's labels
   are inclusive block counts (`|Δ|+1`), so the same 0→5 measurement reads 5 in
   the port and 6 in upstream's label. Recorded and intentional per the brief.
3. **Per-player server sessions.** Upstream keeps one process-wide client list
   (`BoxHandler.java:12-13`). The port keys sessions by player UUID, clears on a
   dimension change, and prunes a session one tick after a player leaves (no
   quit hook at the pin). The login/logout clear is therefore replaced by the
   prune.
4. **Shift-click removes the latest measurement, not necessarily all.** This
   is upstream's `undo` (`BoxHandler.java:43-47`). With two stored
   measurements the first shift reports `Measurement undone (1 left)` and a
   second clears; with one it reports `Measurement cleared` directly. The e2e
   exercises both.
5. **The "still holding" reset checks the main hand.** Upstream's
   `isHolding` covers both hands (`ClientClass.java:29`). An off-hand-only tape
   can start a measurement through `use_item_on` but is cleared on the next
   player tick; recorded gap.
6. **Recipe hand-crafted in game (closed 2026-12-10, pin `11cd443`).** The
   carried recipe now crafts in a real crafting table in the offscreen e2e:
   result slot `measurements:tape_measure x1`, all six occupied cells consumed
   (3 gray wool, 1 iron ingot via `#c:ingots/iron`, 2 yellow wool), grid
   emptied. See "Slice — carried recipe crafted in game" below.
7. **Config carried (0.2.4, closed below):** upstream's client draw settings
   (`lineColor`, `textColor`, `textSize`, `lineWidth`, `lineWidthMax`) are
   registered as `config/measurements-client.toml`, parsed on load/reload, and
   drive the drawn box's colour, width and axis labels. Recorded simplifications:
   a `RANDOM` colour is seeded deterministically by the box (upstream picks at
   box creation); a label sits at the midpoint of the nearest edge on its axis
   (upstream computes the nearest point on that edge); `textSize` maps to the
   pin's `WorldText` scale as `textSize / 0.025` (a name-tag font pixel is
   0.025 blocks). No `/measure` command fallback was needed.

## Verification

### Runtime (standalone crate)

| Check | Command | Result |
|---|---|---|
| fmt | `cargo fmt --all --check` | exit 0 |
| clippy | `cargo clippy --all-targets --locked --offline -- -D warnings` | `cargo_exit: 0`, **0 warnings** |
| tests | `cargo test --locked --offline` | **13 passed**, 0 failed |

### Staged pin (`stage → check → test → build`)

`HORIZON_MIXINS=…/horizon-mixins python3 tools/horizon.py <step> --horizon …/horizon`
with `CARGO_BUILD_JOBS=2` (one cargo at a time).

| Step | Result |
|---|---|
| stage | exit 0, `stage_changed: true`, revision `c9d474dd…` (3 injections, 2 modules) |
| check | `cargo_exit: 0`, **0 warnings** |
| test | `cargo_exit: 0`, **13 passed; 0 failed; 531 filtered out**, **0 warnings** |
| build | `cargo_exit: 0`, **0 warnings**, binary `target/horizon-cargo/fast/horizon-client` |

### Content

| Check | Command | Result |
|---|---|---|
| build | `horizon-mod build` (from `content/`) | exit 0, `target/horizon-mod/measurements.hmod` |
| check | `horizon-mod check target/horizon-mod/measurements.hmod` | exit 0, no code, 4497 B, SHA-256 `9e48744c…b5f82a`, 11 files |

### In-game e2e (`tools/e2e.sh`)

Creative, The End, floor at y=63, walls at y=64 along X (`100..105`) and Z
(`100..105`), player moved in front of each target; `--dev-mod content`.
Logs: driver `/tmp/opencode/measurements-e2e-driver.log`, counterfactual
`/tmp/opencode/measurements-e2e-cf-driver.log`. (The game itself writes
`/tmp/opencode/measurements-e2e.log` beside the socket, so the driver log uses
a different path.)

Default run — **exit 0**:

| Action | Action bar |
|---|---|
| click (100,64,100) with the tape | `Point A: 100 64 100` |
| click (105,64,100) | `Distance: 5.0 blocks (X: 5, Y: 0, Z: 0)` |
| click (100,64,100) again | `Point A: 100 64 100` (new measurement) |
| click (100,64,105) | `Distance: 5.0 blocks (X: 0, Y: 0, Z: 5)` |
| shift-click | `Measurement undone (1 left)` |
| shift-click | `Measurement cleared` |
| click (100,64,100) | `Point A: 100 64 100` |
| shift-click | `Measurement cleared` |
| diamond-pickaxe click (control) | unchanged (`Measurement cleared`) |
| tape click (105,64,100) | `Point A: 105 64 100` (not a distance, so the pickaxe did nothing) |

`PASS: A->B read 5.0 on X, 5.0 on Z, shift-click cleared, and the pickaxe
control did nothing`

Counterfactual run — `COUNTERFACTUAL=1 tools/e2e.sh`, **exit 0**: the identical
clicks with `minecraft:stick` produced an empty action bar every time, so the
port item is what acts.

`COUNTERFACTUAL PASS: a plain stick produced no measurement readout in any of
the same clicks`

## Skills used

- superpowers `test-driven-development` (13 failing tests observed first, then
  the implementation), `systematic-debugging` (e2e arena/chunk-load and
  shift-undo diagnosis), `verification-before-completion` (every claim above
  comes from the recorded command output).
- Beautiful Rust `rust-best-practices` (read from
  `ports/_shared/skills/BeautifulRust/skills/rust-best-practices/SKILL.md`):
  fmt/clippy `-D warnings`/tests clean, typed `Point`/`Delta`/`Outcome`,
  `Option` for the unfinished end, no bool parameters, no unused API; the two
  test-only accessors are `#[cfg(test)]` so the game build stays warning-free.

## Re-pin to Horizon `83ad384f` (in progress)

Re-pinned from `c9d474dd…` (108 hooks) to **`83ad384f48d0742746d518737511882680aab5b7`**
(427 hooks / 159 helpers), horizon-mixins `e8cd0aa38cffef49cb2e088ef716baa107148c02`,
`mixin_schema` 6, `crates/horizon-client/src/game.rs` sha256
`996432b9f7f9461fa69c90ff798daf6b89fe3795f379d7c6f401916633296463`.
`compatibility.json` and the bundle's `[compatibility] horizon_revision` match;
`tools/horizon.py` runs the embedded tests as **`--lib`** (the pin's
`src/main.rs` no longer declares `mod game;`).

Feature implemented in this pass:

**Both hands** for the "still holding" reset, and an immediate clear on quit:
`player_tick` now checks the main hand *and* the off hand
(`Game::stack_in(shield::OFFHAND_SLOT)`, the same slots `held()` uses), and a
new `player_logged_out` hook (API 57, `mixins/measurements/player_logged_out.rs`)
drops the session instead of waiting a tick for the `server_tick` prune. The e2e
gained an off-hand phase: point A with the main-hand tape, move the tape to the
off hand and empty the main hand, wait, then point B and read the distance (the
old main-hand check would have cleared the session and printed a fresh
`Point A`).

Verification status (recorded honestly, nothing claimed without output):

- `cargo fmt --all --check`: exit 0.
- `cargo clippy --all-targets --locked --offline -- -D warnings`: exit 0.
- standalone `cargo test --locked --offline`: see the counts in the note below.
- `python3 tools/horizon.py stage --horizon ports/_shared/pins/horizon-83ad384f`:
  exit 0, `stage_changed: true`, revision `83ad384f…` (the staged tree contains
  the new hooks/helpers).
- `check` / `build` / `horizon-ctl` / embedded `test` / `tools/e2e.sh`: **queued
  behind the campaign build lock** (`flock /tmp/opencode/campaign-build.lock`,
  8+ waiters from other ports) when this note was written; their result is to
  be appended before the row in `ports/ledger.csv` is advanced.

See [`REPIN-AUDIT.md`](REPIN-AUDIT.md) for the deferred-feature audit at this pin.

Class/tier per `ports/ledger.csv` and `horizon/docs/modpacks.md`: **content/logic** — approach: content + use/tick/quit hooks; both hands and the quit hook stay in the logic tier.

## Re-pin to Horizon `1d63e0a` and artifact rebuild (2026-11-09)

Mode A migration: the port pinned `83ad384f` and shipped only the `.hmod`; the
`.hnmod` half is new. The stamped hook catalog is byte-identical between the two
pins, so every injection, module and binding is unchanged; only the pin identity
moved.

| | Before | After |
|---|---|---|
| Horizon | `83ad384f48d0742746d518737511882680aab5b7` | **`1d63e0a5a37a7a708eb0b32b49bf0dfeb28ed8a9`** |
| horizon-mixins | `e8cd0aa38cffef49cb2e088ef716baa107148c02` | **`5a64af938ec86b00d53d16a408aabc0038fb3e57`** |
| `game.rs` SHA-256 | `996432b9f7f9461fa69c90ff798daf6b89fe3795f379d7c6f401916633296463` | `64813cf4db0b9c3983d42908609bb633b9fbbc705f0c890396f940a6c7cef80f` |

### Ladder (through `ports/tools/build-slot.sh`, `CARGO_INCREMENTAL=0`)

| Step | Result |
|---|---|
| `cargo fmt` + `--check` | exit 0 |
| `cargo clippy --all-targets -- -D warnings` | exit 0, **0 warnings** |
| `cargo test --locked --offline` | **13 passed**, 0 failed |
| `horizon.py stage` | exit 0 at `1d63e0a` |
| `horizon.py check` | `cargo_exit: 0`, **0 warnings** (73 s) |
| `horizon.py test` | **13 passed**, 1240 filtered |
| `horizon.py build` (fast) | `cargo_exit: 0` (506 s) |

### Delivered artifacts (reproducible)

| File | Size | SHA-256 | Entries |
|---|---:|---|---:|
| `content/measurements.hmod` | 4,497 B | `9e48744c5ce8b529bcef6e017da46eb6caef5dd5f58d4ca73b0c41ffa2b5f82a` | 11 |
| `measurements.hnmod` | 7,357 B | `32b74e16cf079dea8e7fc875e4c4f21686561ac78587ae5f9ec38939d0f23d25` | 8 |

The `.hmod` is built and checked by the pin's own `cargo-horizon-mod`
(`no code: content only`); the `.hnmod` is `tools/package.py`'s deterministic
archive. A second `tools/package.sh` run reproduced both hashes.

### In-game e2e (fast build, shared `horizon-ctl`)

First run at this pin failed the off-hand phase: *"the off hand holds none,
expected measurements:tape_measure"*. Root cause: the phase read the window's
`ctl state` off-hand mirror, which lags the server-side slot after
`item replace entity @s weapon.offhand` at this pin; the port reads the off hand
server-side. The phase now asserts the **behaviour** that names the off hand —
with the main hand emptied, a click must still finish the measurement — and
prints both accessors. `SELFTEST=1` flips the first distance readout so the
negative leg fails by design. Re-run pending a slot.

Skills: superpowers/using-superpowers,verification-before-completion,systematic-debugging; BeautifulRust/rust-best-practices

> **2026-11-10 (after this record).** A parallel campaign session converged this
> port to the registry's one-file rule by embedding the carried content in the
> `.hnmod` (`mixins/<id>/embedded_content.rs` + `mixins/<id>/data/<id>-content.hmod`).
> The `.hnmod` size/SHA-256 above is therefore from this job's split build and is
> **superseded** by that port's own later record; the pin migration, the ladder
> results and the e2e findings in this section describe the code that was tested
> here and remain the basis for the harness fixes listed.

> **2026-11-10 — embedded content; one `.hnmod` is the deliverable.**
> The built content mod (`content/measurements.hmod`) now travels inside the
> bundle at `mixins/measurements/data/measurements-content.hmod`, is compiled in
> with `horizon_client::native_data!("measurements", "measurements-content.hmod")`,
> written once to `.horizon-cache/measurements-embedded-content.hmod` and
> appended to the dev-mod list by the `embedded-content` `content_root`
> injection (HEAD, cancellable; the AE2 pattern, proved first on
> `charginggadgets`). `tools/package.py` packs `data/` and refuses an embedded
> file that differs from `content/measurements.hmod`. One installed `.hnmod`
> installs the tape measure and the code; the split pair is no longer a registry
> blocker.
>
> Artifact: `measurements.hnmod` 11,965 B, SHA-256
> `76814bdc08b21006123cbaae014e16333082e0449e429303c736afec3630af36`,
> 10 entries (including `mixins/measurements/data/measurements-content.hmod`,
> 4,497 B); `cargo horizon-mod check measurements.hnmod --kind native-mod`
> passes. `content/measurements.hmod` stays in the port as the input of that
> copy, not as a second deliverable.
>
> In-game proof with no `--dev-mod`:
> `ports/_shared/evidence/measurements/e2e-embedded.log` first runs the control
> (a plain `.horizon-cache` file: no tape item, a click produces no readout, so
> the content provably comes from the bundle), then the full scenario — a LAN
> guest rejoins with the same embedded bundle and its logout still drops the
> session — plus a byte-compare of the written file against
> `content/measurements.hmod`; it ends `PASS` + `EXIT:0`.
> `e2e-embedded-selftest.log` ends `FAIL` + `EXIT:1`.
> `check-e2e-logs.py measurements --strict` and `upstream_ready.py
> measurements` are both green. Harness fix this leg needed: after
> `disconnect` the guest is on its title screen, where `wait` refuses ("no world
> open") — the rejoin leg now sleeps in wall time and polls (errors swallowed)
> instead of aborting; the guest launch omits `--dev-mod` in embedded mode. No
> assertion was changed.

## Reviewer repairs (2026-11-11) — PR review items and what changed


Each item below is quoted from `ports/_shared/horizon-mods/reviews/pr-*-measurements.md` (the review is the specification), with what this repair did about it.

- **Reviewer:** truncated description, split bullets
  **Repair:** Rewritten: complete sentences, the action-bar deviation, the Euclidean-vs-inclusive-count difference and the main-hand reset are stated.
- **Reviewer:** relative source link
  **Repair:** Already absolute (`https://github.com/Mrbysco/Measurements`).
- **Reviewer:** licence notice
  **Repair:** `LICENSE` + `LICENSE-NOTICE.md` in the `.hnmod`; `data/measurements/license/` in the carried `.hmod`; copyright `2021 Mrbysco`.
- **Reviewer:** registry artifact delivery
  **Repair:** **Staging (orchestrator, not ours)**: the artifact is not in registry release/staging as `<sha256>.<ext>`; the orchestrator answers it with `horizon-mods#686` (no write access to the registry's releases). Every repackaged artifact below has a fresh sha256 for that re-push, and the author release must be re-uploaded from the port repository.

Skills: superpowers/using-superpowers,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Migration to the SDK format (2026-11-18)

Horizon's mod-API merge (#16941, launcher ≥ 0.2.70) retired the `.hnmod` container and the
registry closed every `.hnmod` submission, this port's #708 among them. The port is now **one
flat `.hmod`** built against the SDK nightly **`0b14f8acfd97fa2c750e42795249dcc981178ca4`**
(mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, launcher 0.2.78, API `0.2`). The pure
logic is unchanged: `src/runtime.rs` is the retired `mixins/measurements/runtime.rs`
**byte-identical** (`sha256 7c0a2dc80bc78dfcacbd4a2f0bd28c03d6ff71c5070b73037599e015c23ef700`; *as of 2026-12-09: the 0.2.1 MAX_MEASUREMENTS cap and its test are the only differences, and the copy had drifted by one blank line, restored — see "Re-pin to 11cd443"*),
tests and all, and they were green before any glue was written.

### Files

| Created | What it is |
|---|---|
| `horizon-mod.toml` | the only manifest: `id = "measurements"`, `version = "0.2.0"`, `api = "0.2"`, `side = "both"`, `capabilities = ["registries"]`, `[native] game = "26.3"`, `horizon = "0b14f8a…"`, `mixins = "e59da90…"` |
| `Cargo.toml`, `Cargo.lock` | package `measurements` 0.2.0, edition 2024, the one dependency `horizon-mod-api` from `.horizon/sdk/` |
| `src/lib.rs` | the one `#[mod_api::horizon_mod] impl Hooks`, the tape measure's `ItemPart`, the per-player session map |
| `src/runtime.rs` | the carried pure model, byte-identical to the retired copy |
| `assets/`, `data/` | the carried content, moved out of `content/` unchanged (item definition, model, MIT texture, three lang files, recipe, creative tab, the `c:ingots/iron` tag the recipe names) |
| `measurements.hmod` | the built package (below) |

Deleted, archived under
`../_shared/evidence/measurements/retired-hnmod-0.1.0/`: `Cargo.toml` (whose `[lib] path`
pointed into `mixins/`), `Cargo.lock`, `compatibility.json`, `rust-toolchain.toml`,
`mixins/measurements/` (`horizon-mixin.toml`, `runtime.rs`, `support.rs`, `use_item_on.rs`,
`player_tick.rs`, `server_tick.rs`, `player_logged_out.rs`, `embedded_content.rs`, and the
embedded `data/measurements-content.hmod`), `content/` (its own manifest + assets + data + the
built `.hmod`), `measurements.hnmod`, and `tools/` (`horizon.py`, `package.py`, `package.sh`,
`stamp_license.py`, `audit/`, `e2e.sh`). `AGENTS.md` and `README.md` were rewritten for the
new layout.

### Hook mapping

| Retired hook (`horizon-mixin.toml`) | This SDK | Difference |
|---|---|---|
| `use_item_on` v1 HEAD, item-scoped (`stack: &ItemStack`), helper set `claimed = true` | **`ItemPart::use_on`**, a Part attached to `measurements:tape_measure` (`#[mod_api::horizon_part]`), `UseOnEvent { stack, pos, face, hand, hit, player, player_entity_id }`, returns `Option<InteractionResult>` | the part is asked only for that item, so the id check is the attachment; the port answers `Some(InteractionResult::SuccessServer)` where it used to claim |
| `player_tick` v1 HEAD (the acting player's server tick) | **`Hooks::player_tick_post`**, `PlayerTickPostEvent { player: PlayerRef }`, `side = "both"` | it now names the ticked player instead of the acting one (better), and fires on the client too — the glue returns on `HostSide::Client` |
| `player_logged_out` v1 (`player: u128`) | **`Hooks::player_logged_out`** v2, `PlayerLoggedOutEvent { player: u128, name: &str }` | same value; the name is new and unused |
| `server_tick` v1 HEAD with `phase` | **`Hooks::server_tick`**, `ServerTickEvent { context, phase }` | same `ServerTickEnd { world_running }` shape; kept as the second line of defence beside the logout hook |
| `embedded-content` (a `content_root` HEAD injection, the AE2 pattern) | **not needed** | the flat `.hmod` carries `assets/` and `data/` itself, so the whole write-out-and-append workaround retires with the container — the registry's one-file-per-project obstacle is gone too |
| `native_action_bar(uuid, Text)` | **`PlayerRef::action_bar(host, Text)`** on `ServerHost` | same action bar, now a typed handle call; returns `Result<bool, TextFormError>`, which the port ignores like the old helper did |
| `native_acting_player()` | **`host.player(uuid)`** (a `ServerHost` method) or `host.players().acting_player()` | the click's own `player` field is used, so no acting-player dependency |
| `game.stack_in(selected)` and `crate::game::shield::OFFHAND_SLOT` | **`PlayerRef::inventory_slots(host)`** (numbered `Inventory` slots) + **`selected_slot(host)`**, off hand **40** | see trap 4: the place API numbers the off hand **-106** |
| `game.player.shift_key_down` | **`EntityRef::is_shift_key_down(host)`** ("the server's shift-key flag") | same input |
| `native_server_players()` (`{ uuid, … }` structs) | **`host.players().server_players()`** (`Vec<PlayerRef>`, `PlayerRef::uuid()`) | same list |

**Client/HUD, the risk area of this port.** The port uses **no client hook at all**: the
readout is a server `action_bar` call, and the one both-sides hook returns early on
`HostSide::Client`, so nothing is drawn or predicted twice. Nothing the old bundle did was
lost on the client side, because the old bundle used no client hook either. The drawn box
remains a recorded deviation (`Deviations and gaps` 1), **not** a new gap; the SDK does now
expose a client draw surface (`gui_layer_pre`, `render_gui_pre/post`, `ClientHost`), which
gives a later slice the headroom the pin lacked.

### Manifest mapping

| Retired | Now |
|---|---|
| `horizon-native.json`: `game`, `horizon`, `mixins`, `id`, `version`, `schema` | `horizon-mod.toml`: top-level `id`/`name`/`version`/`api`/`side`/`capabilities`, and `[native] game`/`horizon`/`mixins` |
| `[mod] id/version/priority` and `[compatibility] horizon_revision` in `horizon-mixin.toml` | the same top-level `id`/`version` and `[native] horizon`; the mixin priority has no counterpart (no injections are planned) |
| `[[module]] runtime` + `[[module]] state` | `src/runtime.rs` (`pub mod runtime`) + `src/lib.rs` in one crate |
| `[[injection]] use-item-on` / `player-tick` / `server-tick` / `player-logged-out` | four `impl Hooks`/Part methods (above) |
| `[[injection]] embedded-content` | deleted |
| `content/horizon-mod.toml` (`version = "3.0.3"`, "port-owned content mod") | merged into the one manifest, at the **port's** version `0.2.0` — the registry version is the port's, not the original mod's |

### Commands (all through `ports/tools/build-slot.sh`, `BUILD_LOCAL=1` for the reason in trap 8)

```
cargo fmt --all -- --check                                  exit 0
cargo clippy --all-targets -- -D warnings                   exit 0, 0 warnings
cargo test                                                  17 passed, 0 failed
cargo horizon-mod check                                     exit 0
cargo horizon-mod build                                     exit 0 → target/horizon-mod/measurements.hmod
cargo horizon-mod check measurements.hmod                   exit 0
cargo horizon-mod fits  measurements.hmod                   exit 0
```

`cargo horizon-mod check` (no file) compiles the crate for the native and `wasm32` targets and
reports the surface it touches:

```
Measurements uses 111 items of the API (2 Part kinds, 1 capability, 13 fields or variants, 2
functions, 4 hooks, 6 hook arguments, 2 macros, 33 methods, 14 traits, 34 types). Made for
0b14f8a.
```

`cargo horizon-mod check measurements.hmod`:

```
measurements 0.2.0 (native-mod, format native-1/0b14f8acfd97fa2c750e42795249dcc981178ca4/e59da9094f0c2fdda6c627fe9eff22dec6a906f0, for 26.3)
  19536 bytes, SHA-256 a673c67ab5f2495bcd10be286063cfc4967a4a949d5b4a735f8e6c7116900cbd, unsigned
  native source: unsandboxed; not executed by the registry check. Compile and test against the exact pinned Horizon and Mixins revisions before review.
```

`cargo horizon-mod fits measurements.hmod`:

```
Measurements:
0b14f8a  made for
```

The package is 19 entries (`horizon-mod.toml`, `Cargo.lock`, `Cargo.toml`, `LICENSE`,
`LICENSE-NOTICE.md`, `README.md`, six `assets/measurements/…`, four `data/…`, `src/lib.rs`,
`src/runtime.rs`, `uses.json`) and rebuilding it reproduces the same SHA-256.

### Traps (the wave will hit these)

1. **`use_item_on` is not `use_on` at this SDK.** `use_item_on` is now the **block** Part hook
   (`BlockBehaviour.useItemOn`); the item's `ItemStack.useOn` — what the retired catalog called
   `use_item_on` — is `use_on` on `ItemPart`. A mechanical rename compiles and never fires.
2. **An `ItemPart` needs `#[mod_api::horizon_part]`.** Without the attribute the implementation
   fails `E0046: not all trait items implemented, missing: item_subscribed`.
3. **`host.players().player(uuid)` does not exist.** `Players` has `server_players`,
   `player_by_name` and `acting_player`; the by-UUID lookup is `ServerHost::player(uuid)`
   (`E0599` otherwise).
4. **The off hand is `40` in one API and `-106` in another.** `PlayerRef::inventory_slots` and
   `ENTITY_ITEMS` number it `40` (`Inventory`'s own), while `ItemPlace::PlayerSlot` uses `-106`.
   Mixing them reads the wrong slot with no error.
5. **`player_tick_pre/post` are both-sides hooks with a `HostSide`.** A server-only body must
   return on `HostSide::Client` or the client tick drives the server-side session map.
6. **`cargo horizon-mod build` packages without compiling.** It reported `Built …hmod` from a
   crate that had never been type-checked (no crate artifacts, no `Cargo.lock` in the first
   archive). The compile proof is `cargo check --all-targets` / `cargo test`, and
   `cargo horizon-mod check` with no file.
7. **`cargo horizon-mod check` (no file) needs `wasm32-unknown-unknown`.** Without it the run
   ends `can't find crate for 'core' … the wasm32-unknown-unknown target may not be installed`;
   `rustup target add wasm32-unknown-unknown` fixes it (installed on this box on 2026-11-18).
8. **The slot runner forwards `check`/`test`/`build` to the second machine, which does not have
   the port yet.** A fresh SDK port failed there with
   `bash: line 1: cd: /home/deepseek/atm10/measurements: No such file or directory`; run the
   migration ladders with `BUILD_LOCAL=1` until the remote sync covers `.horizon/` and the new
   layout. The remote failure is a sync problem, not a code problem: the same command is green
   locally.
9. **There is no in-game e2e for an SDK mod without a launcher instance.**
   `cargo horizon-mod run` answers `code mods run through the launcher's native build:
   horizon-launcher native-build . --trust-native-code`, and this machine has neither the
   launcher nor an instance.

### Verification after the migration

| Check | Command | Result |
|---|---|---|
| runtime byte-identity | `cmp src/runtime.rs` (archived copy) | identical, `sha256 7c0a2dc8…c23ef700` |
| format | `cargo fmt --all -- --check` | exit 0 (`evidence/measurements/sdk-fmt.log`) |
| lints | `cargo clippy --all-targets -- -D warnings` | exit 0, 0 warnings (`sdk-clippy.log`) |
| tests | `cargo test` | **17 passed**, 0 failed — 13 carried runtime + 4 glue (`sdk-test.log`) |
| API/side gate | `cargo horizon-mod check` | exit 0, 111 items, native + wasm32 legs |
| package | `cargo horizon-mod build` | exit 0, 19 entries (`sdk-build.log`) |
| package check | `cargo horizon-mod check measurements.hmod` | exit 0, 19,536 B, SHA-256 `a673c67a…00cbd` (`sdk-check-package.log`) |
| fits | `cargo horizon-mod fits measurements.hmod` | exit 0, `0b14f8a  made for` (`sdk-fits.log`) |
| glue test is not vacuous | removed the off-hand clause of `is_held_slot` and re-ran | `the_off_hand_slot_40_is_a_hand` **failed** (16 passed, 1 failed); restored, green |

### Gaps after the migration

1. **No in-game run since the migration.** The pre-SDK e2e (default + `COUNTERFACTUAL=1`, both
   `PASS` with `EXIT:0`) describes the retired bundle; see `## Verification` above and
   `evidence/measurements/e2e*.log`. It cannot be re-run until a launcher instance exists —
   `horizon-launcher native-build` is the only way to get a game binary with this mod in it.
   Every behaviour claim in this note therefore still rests on the retired bundle's run, not on
   this package.
2. **The item Part's attachment is unverified in game.** `r.item_key("measurements:tape_measure")`
   is documented as "requested by registry id, validated after all declarations"; the item is
   declared by this package's own `data/measurements/horizon/item/tape_measure.json`. It
   compiles and passes `cargo horizon-mod check`, but no run has shown a click reaching the part.
3. **The client box is still not drawn** (`Deviations and gaps` 1). Unchanged by the migration;
   the SDK's client draw hooks make it possible for a later slice.

### Changelog for the resubmission

> Supersedes #708, closed because Horizon retired `.hnmod` (#17992). Changes: the port is now
> one flat SDK package with `api = "0.2"` and `[native]` pinned to `0b14f8a` (mixins `e59da90`,
> game 26.3); the `use_item_on`, `player_tick`, `player_logged_out` and `server_tick` injections
> and the embedded-content `content_root` injection are gone, rewritten as typed
> `impl mod_api::Hooks` methods and one `ItemPart::use_on` on `measurements:tape_measure`; the
> tape measure's assets and data now travel in the package itself instead of an embedded
> `.hmod`; `runtime.rs` and its 13 tests are unchanged (byte-identical). Version 0.2.0.

Skills: superpowers/test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Review fixes (2026-11-18 review, rebuilt 2026-11-19 at 0.2.1)

Skills: superpowers/using-superpowers, systematic-debugging, test-driven-development, verification-before-completion; BeautifulRust/rust-best-practices, rust-port

**Finding (`src/runtime.rs:144`).** Every new measurement appended to a server-side vector with no
cap; a player could grow it for a whole session while the tape stayed held.

**Fix.** `runtime::MAX_MEASUREMENTS = 64` and `Session::click` drops the oldest entry past it (undo
still removes the newest). The server session is the port's only list, so it is the list that had to
be bounded.

**Test.** `runtime::tests::the_recorded_history_is_bounded` (red first: `MAX_MEASUREMENTS` did not
exist, so the test failed to compile; after the cap was added it failed against an uncapped push and
passes now).

**Ladder (0.2.1).** `cargo test` 18 passed · clippy `-D warnings` exit 0 · `fmt --check` exit 0 ·
two builds byte-identical · `check` exit 0 (`measurements 0.2.1 …`) · `fits --build 0b14f8a` exit 0.

**In game.** The port had no SDK-era e2e, so `tools/e2e.sh` was rewritten for the launcher build
(The End arena, two blocks five apart, the action bar's three answers, a sneak undo and a second
sneak undo). `launcher-game.sh run measurements` → `PASS` + `E2E EXIT:0`; the control
(`GAME=$CONTROL_GAME`) → `FAIL: the package did not provide measurements:tape_measure` + `EXIT:1`;
the counterfactual (`COUNTERFACTUAL=1`, a stick instead of the tape) → `PASS` + `EXIT:0`, proving the
readout does not appear without the item. `check-e2e-logs.py measurements-e2e --strict` → 3/3.

**Package.** `measurements.hmod` **17,689 B**, sha256
`adc0487e0a4ef466b181c39724c4bb94773ef5d01cf38d3dff07d0968356fd54`.

## Re-pin to 11cd443 (2026-12-09)

Re-cut at the campaign pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins unchanged at
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`; API `0.2`, `package_format` 6, game 26.3, rust 1.99.1).
The move is strictly additive (ARCHITECTURE.md §5); nothing in `src/` or the content changed for it.

| | Before | After |
|---|---|---|
| `[native] horizon` | `0b14f8acfd97fa2c750e42795249dcc981178ca4` | `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` |
| `[native] mixins` | `e59da90…` | `e59da90…` (no change) |
| version (`horizon-mod.toml`, `Cargo.toml`) | `0.2.1` | `0.2.2` |

**What the move forced in the source tree.** Only `Cargo.lock`: the pin's API source retires the
`horizon-mod-point-shape` crate (5 horizon crates; the port's old lock still listed it under
`horizon-mod-api-macros`), so `--locked` refused to build. The lock is now the pin's own
(`ports/_shared/sdk/11cd443/Cargo.lock`) plus the `measurements 0.2.2` entry. `src/lib.rs` and
`src/runtime.rs` needed no change; the runtime had lost one blank line since the 2026-11-18 record
and was restored, so its only diff from the archived copy is the 0.2.1 `MAX_MEASUREMENTS` cap and its
test (`sha256 e0d2914e92019978ec90469772656074dd88b90365eecfc75da97dcfc7b21e1f`).

**Gates** (all through `build-slot.sh`, `BUILD_LOCAL=1`, `cargo +1.99.1`; the remote box runs rustc
1.95 and rsyncs the port, which would overwrite the synced `.horizon/sdk/`):

| Gate | Command | Result |
|---|---|---|
| tests | `cargo test --locked --offline` | `18 passed; 0 failed` |
| lints | `cargo clippy --all-targets --locked --offline -- -D warnings` | exit 0, 0 warnings |
| format | `cargo fmt --check -- src/lib.rs src/runtime.rs` | exit 0 (a `--all` check fails in the *pin's* own `build.rs` files; `.horizon/sdk/api/crates` is byte-identical to the pin) |
| API/side | `cargo horizon-mod check` | exit 0 — `111 items … Made for 11cd443.` |
| package | `cargo horizon-mod check measurements.hmod` | exit 0 — `measurements 0.2.2 (native-mod, format native-1/11cd4438f…/e59da90…, for 26.3)` |
| fits | `fits measurements.hmod --build 11cd4438f…` | exit 0 — `11cd443  made for` (via `HORIZON_SDK_BASE` as a folder whose `SHA256SUMS` signature verified against the pinned release keys; the tool's GitHub release API answers 404 and its GitHub asset base 404s) |

**Package.** `measurements.hmod` **19,998 B**, sha256
`68d4e61f9d823dc753ad119430c67aceda50ab5a51a159bb281255755c2b8cdf`, 19 entries.

**In game: not run — blocked by the wrapper, not by the port.** `launcher-game.sh build measurements`
→ exit 10, `measurements was left out of this build: … made by an older tool …` because the launcher's
`native-build` with no FOLDER builds the packages *installed in instance `e2e`* (which holds none of
ours) instead of `--port ports/measurements`; our package at this pin is `MadeFor` there by
construction (pin equals the Nightly, no `[[native.module]]`, no internals, `uses.json` schema 1 for
this pin). The e2e of record (`Review fixes`, 2026-11-19: `PASS`+`EXIT:0`, `FAIL`+`EXIT:1`, 3/3) remains
the last verified run, at `0b14f8a`. Full transcript: `../_shared/evidence/repin-11cd443-measurements/`.

Skills: superpowers/using-superpowers,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — the drawn box (0.2.3, 2026-12-09, SDK 11cd443)

Closes `Deviations and gaps` 1: the AABB between the two clicked blocks is now drawn on the client, as
upstream's `MeasurementBox` does (`MeasurementBox.java:118-173`). **No `src/` byte changed in this
slice** — the package that ships drawing is the one already recorded at 0.2.3
(`measurements.hmod` **24,577 B**, sha256 `5dfa0e61…c7f7d1`, `src/lib.rs`
`25ab8abc…ca5b7e8`, `src/runtime.rs` `3628f446…be5bc80`). What this slice adds is the **proof** and two
defects fixed in the e2e script; the version therefore stays **0.2.3** and the `.hmod` was not rebuilt.

### The hook, and the ruling that chose it

**`Hooks::submit_custom_geometry` + `WorldLine`/`WorldDepth`** — world geometry, not the HUD.

| Surface | Evidence at pin `11cd443` |
|---|---|
| `Hooks::submit_custom_geometry` | `ports/_shared/sdk/11cd443/crates/horizon-mod-vocab/src/hooks/submit_custom_geometry.rs`: `side = "client"`, `contract = "listen"`, NeoForge `SubmitCustomGeometryEvent`, "after particle submission, before opaque rendering" |
| `WorldLine` | `…/src/client/world_draw.rs`: `from`/`to` are **`[f64;3]` positions in blocks, before camera subtraction**; `color` `0xAARRGGBB`; `width` f32 screen pixels; `depth` `WorldDepth` |
| `WorldDepth` | `Tested` / `ThroughWalls`; the port uses `ThroughWalls` so a box inside terrain stays visible |

The orchestrator's ruling of 2026-12-09 **supersedes the brief's original `gui_layer_pre` line**:
`gui_layer_pre` hands a `GuiLayerPreEvent { layer, draw: &mut dyn DrawContext, cancelled }` — a 2-D GUI
context in screen pixels — so an AABB between two world blocks would have meant re-implementing projection,
near-clip and depth test by hand, and would not track the world. `gui_layer_pre` is named here so the
choice is auditable, not implicit.

**Coordinate space.** `WorldLine::from`/`to` are the same block space `runtime::box_edges()` already
produces (`min(a,b)` .. `max(a,b)+1` per axis, four edges per axis, coloured X red / Y green / Z blue), so
the pure geometry needed no transform: the glue passes `Segment::from`/`to` straight into `WorldLine::new`
with `EDGE_WIDTH = 2.0` and `WorldDepth::ThroughWalls`. A finished measurement has no live preview; an
unfinished one follows the crosshair (`Session::draw_segments`), matching upstream's client tick.

### Two compile fixes against the pin (kept)

`host.crosshair_target()` returns `CrosshairTarget`; at this pin the block case carries a `BlockPos` of
`{x, y, z}` fields, not an `[i32; 3]`:

```rust
CrosshairTarget::Block { pos, .. } => Some(Point::new(pos.x, pos.y, pos.z)),
```

Both are in `src/lib.rs` and stay.

### The e2e defect this slice found and fixed (the reason the visual leg had no valid verdict)

The visual leg had never produced a verdict, and the cause was **in the harness, not the draw**:

1. **`EXPECT` was flipped by `SELFTEST`.** `EXPECT` was set to `Distance: 6.0 blocks …` whenever
   `SELFTEST=1`, and that string is asserted on the **headless** leg too. Every inverted run therefore died
   at the distance readout (`EXIT:1`) long before the pixel check — the negative leg had never tested the
   draw at all. **Fix:** `SELFTEST` inverts the *draw* only; `EXPECT` is `5.0` on both legs, because the
   measurement is real behaviour and is not what the selftest questions.
2. **The verdict line did not match the gate.** `check-e2e-logs.py` reads the last line matching
   `^(PASS|FAIL):` — the colon must follow the keyword directly. The inverted leg printed
   `SELFTEST PASS:` (which anchors as `PASS:`) and then `FAIL (selftest):` (which does **not** match), so a
   fail-capable run reported "PASS with EXIT:1" and `--strict` went red. **Fix:** it now ends
   `FAIL: SELFTEST: the draw was skipped and no red edge appeared, so the inverted assertion fails as
   required`, keeping `EXIT:1` — the campaign convention.

`check-e2e-logs.py` itself was **not** edited.

Also diagnosed: the `red=0` in `/tmp/opencode/measurements-clientbox-default-5.log` (12:09) was a **camera
artefact, not a draw failure** — that run ended `yaw:null, pitch:null` with `camera looking at: none`, so
the frame never contained the box, and the PNG it left behind counts **red=2438** today under the same
counter. The stale frame is **not** used for any claim; the evidence is the fresh PNG named below.

### The image, described (vision check)

Opened with `read` — `box-drawn-default.png` (795,368 B, sha256 `2ce71398…53ec0d3534`). The End's void
with a stone floor at y=63; two stone blocks stand one above the floor at **(100,64,100)** and
**(105,64,100)**. Between them the world-space AABB is clearly visible: **two long red edges** along X
(top and bottom of the near face, with their far counterparts), and at each end **short green** (Y) and
**blue** (Z) edges closing the box. The lines are thin, dark-red and anti-aliased, drawn *through* the
walls of the blocks, exactly as `WorldDepth::ThroughWalls` specifies. The HUD holds the chat log, the
hotbar (tape measure selected), the off hand and the vanilla tutorial toast; none of them is red.

The inverted frame, `box-selftest-nodraw.png` (779,176 B, sha256 `bf36ec8b…112edf32`), is the **same
scene** — same floor, same two blocks, same camera, same chat log ending in the two distance lines and the
viewing teleport — with **no box at all**.

### The counts (parsed, not eyeballed)

`tools/count-red.py` decodes the PNG and counts the "red family" (`r >= 200, g <= 80, b <= 80`).

| Frame | red | green | blue | Extents |
|---|---:|---:|---:|---|
| `box-drawn-default.png` | **2435** | 410 | 129 | red x=478..798 (span 320), y=254..315 (span 61) |
| `box-selftest-nodraw.png` | **0** | 0 | 0 | — |

The **image and the counts agree** on both legs, which is the check the brief demands. The extents support
the geometry independently: red spans 320 px along X (the 5-block long axis) while green and blue span the
same x-range but are confined to a 59–60 px band in y — four X edges running the length of the box, and
one-block Y/Z edges at each end, in axis colour order. A fresh re-run of the same scenario gave
`red=2435` again (the first accepted run measured `red=1204`; both are far above the 40 minimum, the
difference being where the camera settled).

### Verdicts

| Leg | Command | Result | Log |
|---|---|---|---|
| default | `ports/tools/launcher-game.sh run measurements` | `PASS` + **`EXIT:0`**, `red=2435` | `../_shared/evidence/measurements/client-box/e2e-0.2.3-default.log` |
| inverted | `SELFTEST=1 ports/tools/launcher-game.sh run measurements` | `FAIL` + **`EXIT:1`**, `red=0` | `…/e2e-0.2.3-selftest.log` |

`check-e2e-logs.py measurements --strict` → **`logs=9 ok=9 missing-exit=0 bad-exit=0`, exit 0**.

The inverted leg is what makes the default leg evidence: the same clicks, the same camera and the same
counter, with only the geometry submission skipped, put **zero** red pixels on screen instead of 2435.

### Coverage

| Family | Status |
|---|---|
| Drawn measuring box (AABB between the two points) | `tested` — `e2e-0.2.3-default.log` (red=2435, image read and described) |
| Drawn box absent when the draw is skipped | `tested` — `e2e-0.2.3-selftest.log` (red=0, `FAIL`/`EXIT:1`) |
| Live crosshair preview | `tested` at unit level only (`runtime::tests::an_unfinished_measurement_draws_its_preview`) — no in-game frame was captured of it |

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice close — drawn-box proof in `repin-11cd443` (2026-12-10, SDK 11cd443)

Evidence-only re-verification of the 0.2.3 drawn box (no `src/` or package byte changed):
manifest already at pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, version **0.2.3**,
`measurements.hmod` **24,577 B**, sha256
`5dfa0e6174f15235231e325aaa7e731c2ca773d7407e5150ebd2c36d69c7f7d1` — unchanged.
The orchestrator ruling above supersedes the original `gui_layer_pre` line:
the box is world geometry via `Hooks::submit_custom_geometry` + `WorldLine`/`WorldDepth`,
not a 2-D GUI layer. Logs and frames live in
`ports/_shared/evidence/measurements/repin-11cd443/` (`sdk-test.log` 35 passed,
`sdk-clippy.log`/`sdk-fmt.log`/`sdk-check.log`/`sdk-fits-11cd443.log` all exit 0;
`11cd443  made for`).

| Leg | Command | Result | Frame |
|---|---|---|---|
| default | `ports/tools/launcher-game.sh run measurements` | `PASS` + `EXIT:0`, `red=2438` | `box-drawn-default.png` (774,917 B, sha256 `4bccd946…9ae`) |
| inverted | `SELFTEST=1 ports/tools/launcher-game.sh run measurements` | `FAIL` + `EXIT:1`, `red=0` | `box-selftest-nodraw.png` (740,710 B, sha256 `2a7a7658…441`) |

Vision check (opened with `read`): the default frame shows The End's void, a stone
floor and the two blocks at (100,64,100) and (105,64,100) with the AABB between them —
long red X edges top and bottom, short green Y edges and blue Z corners at each end,
drawn through the blocks (`ThroughWalls`); HUD/chat/toast hold no red-family box.
The inverted frame is the same scene with no box at all. Image and parsed counts
agree on both legs (`count-red.py`: 2438 vs 0).

### Coverage

| Family | Status |
|---|---|
| Drawn measuring box | `tested` — `repin-11cd443/e2e-0.2.3-default.log` (red=2438, image read and described) |
| Drawn box absent when draw skipped | `tested` — `repin-11cd443/e2e-0.2.3-selftest.log` (red=0, `FAIL`/`EXIT:1`) |
| Live crosshair preview | `tested` at unit level only — no in-game frame yet (see Next slice) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.3.

## Slice — live crosshair preview proof (evidence-only, 2026-12-10, SDK 11cd443)

The preview path was already implemented (`player_tick_post` on the client feeds
`crosshair_target()` into `Session::preview`; `draw_segments` adds the preview box;
`submit_custom_geometry` draws it like any finished box) and unit-tested
(`an_unfinished_measurement_draws_its_preview`). What was missing was an in-game
frame. **No `src/` or package byte changed**: `measurements.hmod` **24,577 B**, sha256
`5dfa0e6174f15235231e325aaa7e731c2ca773d7407e5150ebd2c36d69c7f7d1`, version stays 0.2.3.
Only the e2e harness changed (`tools/e2e.sh`, not packaged).

**Harness design.** `ClientHost::crosshair_target` is "the ordinary
block-or-entity pick (Minecraft.hitResult), using the game's targeting ray, **reach**
and occlusion" (pin `client_view.rs`), so the preview exists only with the crosshair
on a block within reach — aiming at B (105,64,100) from the far viewing stand gives
`looking-at: none`. The leg therefore places a preview target block C at (103,64,100),
clicks A only (`Point A: 100 64 100` asserted), stands at (101.5,64,104.5), aims at C
(`looking-at` reads stone at [103,64,100], face south, distance 4.03) **without
clicking**, and screenshots. C is removed before the B click so the finished-box frame
stays the proven two-block arena.

| Leg | Command | Result | Frame |
|---|---|---|---|
| default | `ports/tools/launcher-game.sh run measurements` | `PASS` + `EXIT:0`, preview `red=1602` | `preview-drawn-default.png` (846,874 B, sha256 `c301c67b…1414`) |
| inverted | `SELFTEST=1 ports/tools/launcher-game.sh run measurements` | `FAIL` + `EXIT:1`, preview `red=0` | `preview-selftest-nodraw.png` (850,142 B, sha256 `5f02d3f3…9fbafee`) |

Vision check (opened with `read`): the default frame shows the End void, stone floor
and blocks A/C/B; the crosshair `+` sits on C's south face and the preview AABB runs
from A (left, partly behind the chat overlay) to C — long red X edges, green Y and
blue Z edges closing the box at C — drawn **before any second click**, with the tape
in hand. The inverted frame is the same scene and camera with the crosshair on C and
**no box at all**. Image and parsed counts (`count-red.py`: 1602 vs 0) agree on both
legs. The same default run's finished-box leg still passes (`red=1204`, `PASS`/`EXIT:0`).

Ladder (all via `build-slot.sh`, `BUILD_LOCAL=1 CARGO_INCREMENTAL=0`, `cargo +1.99.1`,
logs in `../_shared/evidence/measurements/repin-11cd443/`): `sdk-test.log` 35 passed,
`sdk-clippy.log`/`sdk-fmt.log`/`sdk-check.log`/`sdk-fits-11cd443.log` all exit 0
(`11cd443  made for`).

### Coverage

| Family | Status |
|---|---|
| Drawn measuring box | `tested` — `repin-11cd443/e2e-0.2.3-default.log` (red=2438) and `e2e-preview-default.log` finished leg (red=1204) |
| Drawn box absent when draw skipped | `tested` — `repin-11cd443/e2e-0.2.3-selftest.log` (red=0, `FAIL`/`EXIT:1`) |
| Live crosshair preview | `tested` — `repin-11cd443/e2e-preview-default.log` (red=1602, image read and described; crosshair on (103,64,100) with only A committed) and `e2e-preview-selftest.log` (red=0, `FAIL`/`EXIT:1`) |

No changelog entry: the package is unchanged (evidence-only slice). Version stays 0.2.3.

## Slice — carried recipe crafted in game (evidence-only, 2026-12-10, SDK 11cd443)

Closes deviation 6, the last untested carried-recipe row (parity rule). **No `src/`,
data or package byte changed**: `measurements.hmod` **24,577 B**, sha256
`5dfa0e6174f15235231e325aaa7e731c2ca773d7407e5150ebd2c36d69c7f7d1`, version stays 0.2.3.
Only the e2e harness changed (`tools/e2e.sh`, not packaged).

**The recipe, read from the artefact** (`data/measurements/recipe/tape_measure.json`,
identical inside the delivered `.hmod` — verified with `unzip -p`):

```json
{ "type": "minecraft:crafting_shaped", "category": "equipment",
  "key": { "G": "minecraft:gray_wool", "I": "#c:ingots/iron", "Y": "minecraft:yellow_wool" },
  "pattern": [" G ", "GIY", " GY"],
  "result": { "count": 1, "id": "measurements:tape_measure" } }
```

The brief's "nine ingredients" does not survive the artefact: the pattern has
**six occupied cells** (3 gray wool, 1 iron ingot, 2 yellow wool), and those are the
counts asserted. `#c:ingots/iron` resolves through the package's own
`data/c/tags/item/ingots/iron.json` → `minecraft:iron_ingot`.

**Harness.** A recipe leg appended to the offscreen leg of `tools/e2e.sh` (the
crafting-table interaction — grid slots 100..108, result 200, one item
right-clicked per cell — follows `ports/rftoolsbase/tools/e2e-craft.sh`, proven at
this pin). Survival mode so taking the result spends the grid items; counts parsed
from `ctl inventory` `.counts` before/after and from the result slot before taking:

| Leg | Command | Result |
|---|---|---|
| default | `ports/tools/launcher-game.sh run measurements` | `PASS` + `EXIT:0` — result slot `measurements:tape_measure x1`; before `gray_wool=3 iron_ingot=1 yellow_wool=2 tape_measure=0` → after `0/0/0/1`; grid empty |
| swapped-cell control (same run) | iron at 101, gray wool at 104 | result slot `empty`; parsed grid shows both swapped items in place |
| inverted | `RECIPE_SELFTEST=1 ports/tools/launcher-game.sh run measurements` | `FAIL` + `EXIT:1` — `FAIL: RECIPE SELFTEST: … the correct layout crafted 'measurements:tape_measure x1' …` inside the gate tail |

Logs: `../_shared/evidence/measurements/repin-11cd443/e2e-recipe-default.log` and
`e2e-recipe-selftest.log`. No screenshot was taken for the recipe leg (it is a
parsed-slot assertion, not a rendered claim), so no vision check applies to it; the
same runs' drawn-box and preview frames were counted as before (default
`red=2435` finished / `red=1602` preview in the default log).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, `cargo +1.99.1`, via
`build-slot.sh`; `BUILD_LOCAL` unset except the one noted step):** `cargo test
--locked --offline` 35 passed; clippy `-D warnings` exit 0; `cargo fmt --check --
src/lib.rs src/runtime.rs` exit 0; `cargo horizon-mod check` +
`check measurements.hmod` (`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`)
exit 0 — 146 items, made for 11cd443; `fits … --build 11cd443…` exit 0
(`11cd443  made for`). Logs in `../_shared/evidence/measurements/repin-11cd443/`
(`sdk-test.log`, `sdk-clippy.log`, `sdk-fmt.log`, `sdk-check.log`,
`sdk-fits-11cd443.log`). The forwarded remote `check` failed only at the wasm32 leg
(`E0463`, target not installed on the far box; native leg passed) — no remote
install is permitted, so that one step was re-run locally through a slot lease
(`BUILD_LOCAL=1` scoped to it, reason recorded at the head of `sdk-check.log`).

### Coverage

| Family | Status |
|---|---|
| Drawn measuring box | `tested` — `repin-11cd443/e2e-0.2.3-default.log` (red=2438) |
| Drawn box absent when draw skipped | `tested` — `repin-11cd443/e2e-0.2.3-selftest.log` (red=0, `FAIL`/`EXIT:1`) |
| Live crosshair preview | `tested` — `repin-11cd443/e2e-preview-default.log` (red=1602) and selftest (red=0) |
| Carried recipe `tape_measure.json` | `tested` — `repin-11cd443/e2e-recipe-default.log` (result x1, 3/1/2 consumed, grid empty; swapped-cell control empty) and `e2e-recipe-selftest.log` (`FAIL`/`EXIT:1`) |

No changelog entry: the package is unchanged (evidence-only slice). Version stays 0.2.3.

## Slice — drawn-box config parity (0.2.4, 2026-12-10, SDK 11cd443)

Carries upstream's draw configuration into the measured-box rendering — the
recipe slice's `## Next slice` gap (deviations 1/7). Package **0.2.4**
(**33,650 B**, sha256
`bb6c9738f1e5903396d5740f79023741acd87b15edecbb0bed743a76d2ef23fc`, was 0.2.3
24,577 B `5dfa0e61…c7f7d1`): bytes changed, so the patch bump is published
material, not an evidence-only slice.

### Measured first (upstream, clone `Mrbysco/Measurements` HEAD `bb0f988`)

| Key (NeoForge client spec, `MeasurementConfigNeoForge.java`; Fabric twin identical) | Default | Range / values |
|---|---|---|
| `lineColor` (`LineColor.java`: `RANDOM` + 16 dyes, **no XYZRGB**) | `YELLOW` | picked per box at creation |
| `textColor` (`TextColor.java`: `RANDOM`, `XYZRGB`, 16 dyes) | `YELLOW` | XYZRGB: X red, Y green, Z blue, no axis yellow |
| `textSize` | `0.02` | 0.01..0.10 |
| `lineWidth` | `2` | 1..16 |
| `lineWidthMax` | `2` | 1..16, used when the box centre is > 48 blocks away (`MeasurementBox.java:97-100`) |

Line colour is `getTextureDiffuseColor()` at alpha 0.95; label colour is
`getTextColor()`; both snapshot at box creation (`MeasurementBox.java:41-63,88-93`).

### Pin surfaces grepped (`surface.json` at `11cd443`, api-source)

| Part | Surface | Verdict |
|---|---|---|
| Register/load the config file | `hook:register_configs` (collect, both), `hook:config_loading`, `hook:config_reloading`; types `Config`/`ConfigKind::Client`/`ConfigFile` | **implemented** |
| Line colour + width | `WorldLine::new(from, to, colour_argb, width_px, depth)` via `submit_custom_geometry` (already in use) | **implemented** |
| Axis-size labels + text size/colour | `WorldDrawContext::text(&WorldText)`; `WorldText::new(at, text, argb, depth).scale(f)`; pin `text_unit` = 0.025 × scale, so upstream's font scale `textSize` becomes WorldText scale `textSize / 0.025` | **implemented** |
| Far width switch | box centre vs `event.view.camera` in the glue | **implemented** (unit-proven; no far-distance in-game leg yet — see Next slice) |

No part is `blocked(<symbol>)`: every surface exists at this pin. The port's
pre-0.2.4 axis-coloured lines were a documented choice made when the line
colour had not been read upstream; upstream parity replaces them — the
default box is now yellow lines with yellow labels, as upstream defaults.

### Implementation

- `runtime::DrawConfig` + `parse_draw_config`/`format_draw_config` (pure,
  TDD red first: 33 compile errors before the implementation existed):
  upstream keys/defaults/ranges, unknown values keep defaults, parsable
  out-of-range numbers clamp (NeoForge `defineInRange`).
- `runtime::draw_box`/`axis_labels`: centre, inclusive lengths, and one label
  per axis on the nearest edge, lifted `textSize * 5` as upstream's `drawText`.
- Glue (`src/lib.rs`): `register_configs` writes the default
  `config/measurements-client.toml`; `config_loading`/`config_reloading`
  parse it into the shared state; `submit_custom_geometry` draws each box in
  `line_argb(seed)` at `width_at(distance)` and submits its three labels with
  `text_argb(axis, seed)` at `text_scale()`. `EDGE_WIDTH` is gone.

### In-game proof (offscreen, `tools/e2e.sh`, `tools/count-colours.py`)

`CONFIGURED=1` pre-writes the config (`MAGENTA` lines width 6, `XYZRGB`
labels, `textSize 0.05`) before the offscreen relaunch. Logs in
`../_shared/evidence/measurements/repin-11cd443/e2e-config-*.log`, frames in
`../_shared/evidence/measurements/config/`:

| Leg | Command | Result | Parsed counts (preview / finished) |
|---|---|---|---|
| default (config file written by the game, quoted in the log) | `ports/tools/launcher-game.sh run measurements --rebuild` | `PASS` + `EXIT:0` | yellow 2064 / 3022, red 0 |
| configured | `CONFIGURED=1 ports/tools/launcher-game.sh run measurements` | `PASS` + `EXIT:0` | magenta 5463 / 7523, yellow 0 / 7 |
| inverted | `SELFTEST=1 ports/tools/launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | yellow 0, red 0 (magenta 17 = no-draw baseline noise, < 40) |

Vision (opened with `read`, counts agree on every leg): the default frame
shows a thin yellow AABB between the two stone blocks on the End floor; the
configured frame shows the same box in thick magenta (width 6) with a red
`6` label over the top edge, a blue `1` at the far end and a green `1` at the
near end (`XYZRGB`); the configured preview shows the magenta box and a large
red `4` before any second click; the selftest frame is the same arena with no
box and no labels at all. Two harness traps recorded: the launcher reuses its
cached game unless `--rebuild` is passed (the first default run measured the
old 0.2.3 binary — red axis lines — and was discarded), and the held tape's
own texture counts a constant 234 yellow pixels at the bottom of every frame,
so `count-colours.py` excludes the bottom 15%.

### Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via `build-slot.sh`)

`cargo +1.99.1 test --locked --offline` **45 passed** (35 carried + 10 config/draw-box);
clippy `-D warnings` exit 0; `cargo fmt --check` on both sources exit 0;
`cargo horizon-mod check` exit 0 (198 items, made for 11cd443);
`check measurements.hmod` exit 0 (0.2.4, 33,650 B, sha256 above);
`fits … --build 11cd443…` exit 0 (`11cd443  made for`). Logs in
`../_shared/evidence/measurements/config/sdk-*.log`. The forwarded remote
`check` failed only at the wasm32 leg (`E0463`, target not installed on the
far box), so that one step was re-run locally through a slot lease
(`BUILD_LOCAL=1` scoped to check/fits, reason recorded here); a later remote
`test` re-run also executed a stale 35-test copy of the port, so the captured
ladder logs are the local scoped runs. `BUILD_LOCAL` was unset for all other
steps.

### Coverage

| Family | Status |
|---|---|
| Drawn measuring box | `tested` — `e2e-config-default.log` (yellow 3022) and `e2e-config-configured.log` (magenta 7523) |
| Drawn box absent when draw skipped | `tested` — `e2e-config-selftest.log` (`FAIL`/`EXIT:1`, no box colour) |
| Live crosshair preview | `tested` — preview legs above (2064 yellow / 5463 magenta before any second click) |
| Carried recipe `tape_measure.json` | `tested` — both default and configured logs (result x1, 3/1/2 consumed) |
| Upstream draw config (all five keys) | `tested` — default file quoted in `e2e-config-default.log`; configured leg (magenta/XYZRGB/width 6/size 0.05); ranges + far switch unit-tested (`width_at`) |

No changelog entry in the package beyond the version bump: the manifest
description still says the original "reports as text instead", which the
drawn box superseded in 0.2.3 — left for the publishing slice to rewrite.

## Slice — far-width + RANDOM in-game proof (0.2.5, 2026-12-10, SDK 11cd443)

Closes the config slice's two unproven halves. The width path was already
correct (`DrawConfig::width_at`, `src/runtime.rs`: > 48 blocks from box centre
to camera selects `lineWidthMax`; glue `src/lib.rs` computes centre-to-camera
distance per box). The `RANDOM` path was **not**: measuring `DrawBox::seed`
showed its low four bits — the bits `seed % 16` reads — are almost constant
for positive coordinates, so virtually every box resolved to `GRAY`.

**Defect (TDD red first).** New test `random_box_colours_vary_between_boxes`:
16 boxes along X resolved to only `[Gray]` (45 passed, 1 failed, exit 101;
`evidence/measurements/farwidth/red-seed.log`).

**Fix.** `DrawBox::seed` is now FNV-1a over the centre components' and
lengths' bytes finished with Murmur3's `fmix64` avalanche, so every input bit
reaches the low bits. Green after: the same test passes (16 boxes → ≥ 8 dyes),
and pins the arena boxes — finished (100,64,100)→(105,64,100) resolves
`LIGHT_BLUE`, preview (100,64,100)→(103,64,100) resolves `PINK`. Bytes changed,
so **0.2.5**: `measurements.hmod` **34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`
(was 0.2.4 33,650 B `bb6c9738…23fc`).

**Counter.** `tools/count-colours.py` now counts all 16 dye families by
nearest upstream colour (diffuse or text, within 15 euclidean); the saturated
families count ~0 in the bare arena, the greyscale four match sky/stone/HUD
and are reported but not asserted ~0. Verified against the 0.2.4 frames
(magenta configured 7464 vs 7523 before, yellow 0).

### In-game proof (offscreen, `CONFIGURED=2`: widths 2/10, both colours RANDOM)

Logs and frames in `../_shared/evidence/measurements/farwidth/`. The far
stands are over the void south of the arena floor, so the harness returns the
player to the arena floor right after the far screenshot (the first attempt
lost the player to a fall before the recipe leg; recorded in the log).

| Leg | Command | Result | Parsed counts |
|---|---|---|---|
| near + mid + far + recipe | `CONFIGURED=2 launcher-game.sh run measurements --rebuild` | `PASS` + `EXIT:0` | preview pink 1568; near (10.5 blocks) light_blue 3008; mid (44.1) light_blue 490; far (52.1) light_blue 1305, every other saturated family 0 |
| draw skipped | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview pink 0, light_blue 0 |
| far inverted | `FARWIDTH_SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | far 1297 vs mid 407 — the width-2 expectation fails as required |
| default regression | `launcher-game.sh run measurements` | `PASS` + `EXIT:0` | yellow 2372, recipe crafted 3/1/2 consumed |
| configured regression | `CONFIGURED=1 …` | `PASS` + `EXIT:0` | magenta 7867, yellow 0, recipe crafted |

Width evidence: far/mid = 1305/490 = 2.7× at 52.1 vs 44.1 blocks (assertion
>= 1.5×; unfogged prediction ~4×, distance fog dims far cores; a width-2 far
leg would land ~0.85×). Distance guards are asserted in the harness from
`ctl state` positions, both sides of 48.

Vision (opened with `read`, counts agree on every leg): the preview frame
shows a thin pink A→C box with pink `1`/`4` labels and the crosshair on C;
the near frame a thin light-blue box between the two stone blocks; the mid
frame the arena platform edge-on with a thin light-blue bar; the far frame
the same platform with a thick solid cyan bar where the box is (width-10
lines merging at that size). The selftest preview is the same scene with no
box; the default frame is the thin yellow box, the configured frame the
thick magenta box with red `6`, blue `1`, green `1` labels.

### Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via `build-slot.sh`)

`cargo +1.99.1 test --locked --offline` **46 passed**; clippy `-D warnings`
exit 0; `cargo fmt --check` (both sources) exit 0; `cargo horizon-mod check`
exit 0 (198 items, made for 11cd443, native + wasm32 legs);
`check measurements.hmod` exit 0 (0.2.5, sha above); `fits … --build 11cd443…`
exit 0 (`11cd443  made for`). Logs in `../_shared/evidence/measurements/farwidth/sdk-*.log`.
`BUILD_LOCAL` was unset for test/clippy/fmt (forwarded); it was set scoped to
the package `build`/`check`/`fits` steps only, because the forwarded remote
`check` lacks the wasm32 target (config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0; `check-e2e-logs.py
measurements --strict` exit 0 (23 logs, 23 ok). One pre-existing empty log
(`repin-11cd443/e2e-recipe-selftest.log`, 0 B) was regenerated genuinely
(`RECIPE_SELFTEST=1` → `FAIL`/`EXIT:1`) so the gate is honest.

### Coverage (updates the config slice's rows)

| Family | Status |
|---|---|
| Upstream draw config: far width past 48 blocks | `tested` — `farwidth/e2e-farwidth-default.log` (far 1305 at 52.1 blocks vs mid width-2 490 at 44.1; inverted leg `FAIL`/`EXIT:1`) |
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview resolves pink (1568), finished light_blue (3008 near / 1305 far), every other saturated family 0; seed degeneracy fixed TDD-first |
| Drawn box / preview / recipe | `tested` — default + configured regressions above on the 0.2.5 binary (yellow 2372 / magenta 7867; recipe 3/1/2 consumed, both runs) |

No changelog entry in the package beyond the version bump and the seed fix:
the manifest description still says the original "reports as text instead",
which the drawn box superseded in 0.2.3 — left for the publishing slice.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Two finished boxes on screen at once, proving `RANDOM` picks **per box** in a
single frame (so far each box was proven alone: preview pink, finished
light_blue, never simultaneously). In-game assertion: in the existing arena
make box 1 (100,64,100)→(105,64,100) (seeds `LIGHT_BLUE`) and box 2
(100,64,100)→(100,64,105) (seeds `GREEN` — add both to the runtime pin test),
screenshot from the near stand, and assert with `count-colours.py` that
light_blue >= 40 **and** green >= 40 while every other saturated family
counts < 40; the `SELFTEST=1` draw-skip leg must count both at 0
(`FAIL`/`EXIT:1`). Logic tier, no new content, no code change expected;
would ship as an evidence-only slice on 0.2.5.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices
