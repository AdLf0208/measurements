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
   prune. The client mirror now clears with the server session on a dimension
   change too — measured and fixed in the dimension-reset slice below (0.2.6);
   before that fix only the server half reset, so the drawn box completed the
   stale cross-dimension measurement.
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

## Slice — two finished RANDOM boxes in one frame (evidence-only, 2026-12-10, SDK 11cd443)

Proves `RANDOM` resolves **per box** with both boxes on screen at once (each
colour had only been proven alone: preview pink, finished light_blue).
**No `src/` or package byte changed**: `measurements.hmod` **34,300 B**,
sha256 `f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`, two-box
leg under `CONFIGURED=2`, not packaged).

**Seed derivation (re-derived from the current code, not trusted from the
summary).** `DrawBox::seed` (`src/runtime.rs`): FNV-1a over the centre
components' and lengths' little-endian bytes, finished with Murmur3
`fmix64`; `LineColour::Random` indexes `Dye::ALL` by `seed % 16`
(`Dye::ALL[3] = LightBlue`, `[13] = Green`). Recomputing the algorithm
independently for the two arena boxes:

| Box | Centre | Lengths | Seed | `% 16` | Dye |
|---|---|---|---|---:|---|
| 1: (100,64,100)→(105,64,100) | [103.0, 64.5, 100.5] | [6, 1, 1] | `0x7568ec072295d0d3` | 3 | `LIGHT_BLUE` |
| 2: (100,64,100)→(100,64,105) | [100.5, 64.5, 103.0] | [1, 1, 6] | `0xc6d2c04b71d248ed` | 13 | `GREEN` |

Box 1 matches the pinned assertion in
`random_box_colours_vary_between_boxes`; the same recomputation reproduces
the preview box's pinned `PINK` (seed `0xd0fe5a6217750e56`, `% 16 = 6`), so
the derivation is checked against two known pins before it is trusted for
box 2. Box 2's pin was **not** added to `runtime.rs`: a test-only byte
change would alter the 0.2.5 package on a slice whose brief is
evidence-only with the package sha unchanged (no defect measured).

**Harness.** Under `CONFIGURED=2` (`lineColor`/`textColor` RANDOM, widths
2/10), after the preview screenshot: block C is removed, block D
(100,64,105) is placed, box 1 is finished (action bar
`Distance: 5.0 blocks (X: 5, Y: 0, Z: 0)`), then box 2 from the same point A
(`Distance: 5.0 blocks (X: 0, Y: 0, Z: 5)`), and one near screenshot is
taken from the proven level stand (102.5, 66, 110.5) aimed at
(102.0, 64.5, 102.0). Afterwards D is removed, both boxes are sneak-cleared
(`Measurement undone (1 left)`, then `Measurement cleared` — asserted) and
point A is restarted, restoring the state the preview/finished legs expect.
A diagonal stand first tried pitched the held tape's brown handle into the
counted band (948 brown pixels in the discarded frame); the level stand
counts brown=0.

| Leg | Command | Result | Parsed two-box frame |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0`, `EXIT:0` | light_blue **1910**, green **1188**, every other saturated family 0 |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | light_blue **0**, green **0** |

Vision (opened with `read`, counts agree on both legs): the default frame
(`box-twobox-default.png`, 822,651 B) shows the End arena floor and the two
stone end blocks with **both** AABBs in one frame — the light-blue box
running east from the shared corner block and the green box running toward
the camera from the same corner — labels included; the selftest frame
(`box-twobox-selftest.png`, 821,382 B) is the same scene and camera with
neither box. The same default run re-proves the prior legs in one run:
preview pink 1264, near light_blue 2971, far-width mid 420 at 44.1 blocks
vs far 1304 at 52.1 blocks (> 1.5×), and the carried recipe crafted
(3 gray wool / 1 iron ingot / 2 yellow wool consumed, grid empty).
Logs and frames: `../_shared/evidence/measurements/twobox/`
(`e2e-twobox-default.log`, `e2e-twobox-selftest.log`, `sdk-*.log`).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46 passed**;
clippy `-D warnings` exit 0; `cargo fmt --check` (both sources) exit 0;
`cargo horizon-mod check` exit 0 (198 items, made for 11cd443, native +
wasm32 legs); `check measurements.hmod` exit 0 (0.2.5, sha above);
`fits … --build 11cd443…` exit 0 (`11cd443  made for`).
`BUILD_LOCAL` was unset for test/clippy/fmt (forwarded to the remote
runner); it was set scoped to the `check`/`fits` steps only, because the
forwarded remote `check` lacks the wasm32 target (the config slice's
recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=25, ok=25;
the pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely for this gate — `RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

### Coverage (updates the farwidth slice's RANDOM row)

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink alone and finished light_blue alone (farwidth slice), and now **both finished boxes in one frame**: box 1 light_blue 1910 + box 2 green 1188, every other saturated family 0; `SELFTEST=1` counts both 0 (`FAIL`/`EXIT:1`) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — finished box + live preview in one frame (evidence-only, 2026-12-10, SDK 11cd443)

Proves a finished box persists while a *new* measurement previews, each
seeded independently under `RANDOM` (so far the preview frame held only the
preview, and the finished frames only finished boxes). **No `src/` or
package byte changed**: `measurements.hmod` **34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
finished+preview leg under `CONFIGURED=2`, not packaged).

**Seed derivation (re-derived from the current code, not trusted from the
summary).** `DrawBox::seed` (`src/runtime.rs:626`): FNV-1a over the centre
components' and lengths' little-endian bytes, finished with Murmur3
`fmix64`; `LineColour::Random` indexes `Dye::ALL` by `seed % 16`
(`src/runtime.rs:436`; `ALL[3] = LightBlue`, `ALL[6] = Pink`). Independent
recomputation of the algorithm:

| Box | Centre | Lengths | Seed | `% 16` | Dye |
|---|---|---|---|---:|---|
| finished (100,64,100)→(105,64,100) | [103.0, 64.5, 100.5] | [6, 1, 1] | `0x7568ec072295d0d3` | 3 | `LIGHT_BLUE` |
| preview (100,64,100)→(103,64,100) | [102.0, 64.5, 100.5] | [4, 1, 1] | `0xd0fe5a6217750e56` | 6 | `PINK` |

Both match the pins in `random_box_colours_vary_between_boxes`
(`src/runtime.rs:1316`), and the same recomputation reproduces box 2's
`GREEN` (`0xc6d2c04b71d248ed`, % 16 = 13) from the two-box slice, so the
derivation is checked against three known pins before it is trusted.

**Harness.** After the preview screenshot (only A committed, C placed):
click B to finish box 1 (action bar `Distance: 5.0 blocks (X: 5, Y: 0,
Z: 0)` asserted), click A again to restart (`Point A: 100 64 100`
asserted), stand at the preview stand (101.5, 64, 104.5), aim at C's centre
(`looking-at` stone at [103,64,100], distance 4.03) **without clicking**,
and screenshot. The leg runs before the two-box leg so its `SELFTEST`
exit is this leg's own verdict. Afterwards the unfinished measurement is
sneak-popped (`Measurement undone (1 left)`), then the finished box
(`Measurement cleared`), then point A restarted — all asserted —
restoring the only-A state the legs below expect.

| Leg | Command | Result | Parsed finished+preview frame |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | light_blue **1013**, pink **2041**, every other saturated family 0 |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | light_blue **0**, pink **0** |

Vision (opened with `read`, counts agree on both legs): the default frame
(`box-finished-preview-default.png`, 850,166 B, sha256 `610266f7…bb00a`)
shows the End arena with **both** boxes in one frame — the pink preview
A→C with its pink `4` label and the crosshair on C, and the light-blue
finished box continuing from C to B with its `6` label and end plane at
the B block; the overlapping A→C segment carries the preview's lines. The
selftest frame (`box-finished-preview-selftest.png`, 851,865 B, sha256
`092502bd…86c5`) is the same scene and camera with the crosshair on C and
neither box. The same default run re-proves the prior legs in one run:
preview pink 1411, two-box light_blue 2633 + green 1338, near light_blue
3008, far-width mid 416 at 44.1 blocks vs far 1304 at 52.1 blocks, and the
carried recipe crafted (3 gray wool / 1 iron ingot / 2 yellow wool
consumed, grid empty). Logs and frames:
`../_shared/evidence/measurements/finished-preview/`
(`e2e-finished-preview-default.log`, `e2e-finished-preview-selftest.log`,
`sdk-*.log`).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46 passed**;
clippy `-D warnings` exit 0; `cargo fmt --check` (both sources) exit 0;
`cargo horizon-mod check` exit 0 (198 items, made for 11cd443, native +
wasm32 legs); `check measurements.hmod` exit 0 (0.2.5, sha above);
`fits … --build 11cd443…` exit 0 (`11cd443  made for`).
`BUILD_LOCAL` was unset for test/clippy/fmt (forwarded to the remote
runner); it was set scoped to the `check`/`fits` steps only, because the
forwarded remote `check` lacks the wasm32 target (the config slice's
recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=27, ok=27;
the pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely for this gate — `RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

### Coverage (updates the farwidth slice's RANDOM row)

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink alone, finished light_blue alone, both finished boxes in one frame (two-box slice), and now **a finished box and the live preview in one frame**: light_blue 1013 + pink 2041, every other saturated family 0; `SELFTEST=1` counts both 0 (`FAIL`/`EXIT:1`) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — live preview retargets with the crosshair (evidence-only, 2026-12-10, SDK 11cd443)

Proves the live preview follows the crosshair from one target to another
**without a click committing anything**. **No `src/` or package byte
changed**: `measurements.hmod` **34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
preview-retarget leg under `CONFIGURED=2`, not packaged).

**Seed derivation (re-derived from the current code, not trusted from the
summary).** `player_tick_post` (`src/lib.rs:129-149`) feeds
`host.crosshair_target()` into `Session::preview` on every client tick;
`DrawBox::seed` (`src/runtime.rs:626`) is FNV-1a over the centre
components' and lengths' little-endian bytes finished with Murmur3
`fmix64`; `LineColour::Random` indexes `Dye::ALL` by `seed % 16`
(`src/runtime.rs:436`; `ALL[6] = Pink`, `ALL[13] = Green`). Independent
recomputation of the algorithm:

| Box | Centre | Lengths | Seed | `% 16` | Dye |
|---|---|---|---|---:|---|
| preview A (100,64,100)→C (103,64,100) | [102.0, 64.5, 100.5] | [4, 1, 1] | `0xd0fe5a6217750e56` | 6 | `PINK` |
| preview A (100,64,100)→D (100,64,105) | [100.5, 64.5, 103.0] | [1, 1, 6] | `0xc6d2c04b71d248ed` | 13 | `GREEN` |

Both match the brief (and the C pin in
`random_box_colours_vary_between_boxes`, `src/runtime.rs:1341`); the D
endpoints are finished box 2's, whose `GREEN` the two-box slice already
proved, so the recomputation is checked against two known pins before it
is trusted.

**Harness.** Immediately after the point-A click (only A committed; C
placed, D placed by the leg): aim at C and screenshot (frame 1), move to a
stand due south of D (100.5,64,109.5, within crosshair reach of D), aim at
D **without clicking** and screenshot (frame 2), then read the action bar
before any colour counting. Asserts frame 1 pink ≥ 40 (green < 40), frame 2
green ≥ 40 with pink < 40 and every other saturated family < 40, and the
action bar still reading only `Point A: 100 64 100` (no `Distance:` —
nothing was committed). Afterwards D is removed, restoring the only-A
state the preview/finished legs expect. Two harness traps were measured
and fixed in the first attempt (its log/frames are kept in
`var/migration/retarget-attempt1/`, outside the evidence tree): the pin
shows an action bar for 60 client ticks (`hud_overlays.rs`,
`overlay_time = 60`), so after two screenshot+count cycles the bar had
expired and read empty — the leg now sits right after the A click, keeps
its waits short and counts colours only after the bar read; and the first
attempt's south-east stand put 947 brown handle pixels in the counted
band, so frame 2 uses the proven brown-free due-south view (the first
attempt's counts, pink 1602 / green 2189, were already the expected split).

| Leg | Command | Result | Parsed retarget frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | frame 1 (aim C): pink **1295**, green 0; frame 2 (aim D): green **1322**, pink 0, brown 1 |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | frame 1 pink **0** green 0; frame 2 green **0** pink 0 |

Vision (opened with `read`, counts agree on both legs): frame 1
(`box-retarget-c-default.png`, 847,459 B, sha256 `049a6d61…55bb`) shows the
thin pink preview A→C with its pink `4`/`1` labels and the crosshair on C,
and the fading `Point A: 100 64 100` bar above the hotbar; frame 2
(`box-retarget-d-default.png`, 689,046 B, sha256 `c5dd0fb9…2f656`) shows
the green preview end-on — its near face around D with the crosshair on D
and its long edges converging to the far A block — and no pink at all.
Both selftest frames (`box-retarget-c-selftest.png` 843,424 B;
`box-retarget-d-selftest.png` 678,219 B) are the same scenes and cameras
with the crosshair on C/D and neither box. The action-bar read on both
legs returned exactly `Point A: 100 64 100`. The same default run
re-proves the prior legs in one run: preview pink 1627, finished+preview
light_blue 1957 + pink 4747, two-box light_blue 2637 + green 1609, near
light_blue 3008, far-width mid 334 at 44.0 blocks vs far 1365 at 52.2
blocks (> 1.5×), and the carried recipe crafted (3 gray wool / 1 iron
ingot / 2 yellow wool consumed, grid empty). Logs and frames:
`../_shared/evidence/measurements/retarget/` (`e2e-retarget-default.log`,
`e2e-retarget-selftest.log`, `sdk-*.log`, both retarget PNG pairs).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46 passed**;
clippy `-D warnings` exit 0; `cargo fmt --check` (both sources) exit 0;
`cargo horizon-mod check` exit 0 (198 items, made for 11cd443, native +
wasm32 legs); `check measurements.hmod` exit 0 (0.2.5, sha above);
`fits … --build 11cd443…` exit 0 (`11cd443  made for`).
`BUILD_LOCAL` was unset for test/clippy/fmt (forwarded; the forwarded
test needed the bare command, as the two-box slice recorded — a
`cd ports/measurements` wrapper double-cds on the remote runner); it was
set scoped to the `check`/`fits` steps only, because the forwarded remote
`check` lacks the wasm32 target (the config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=29, ok=29;
the pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely for this gate — `RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

### Coverage (updates the finished-preview slice's RANDOM row)

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink alone, finished light_blue alone, both finished boxes in one frame, a finished box + preview in one frame, and now **the live preview retargeting C→D without a click**: frame 1 pink 1295, frame 2 green 1322 / pink 0, action bar still only `Point A: 100 64 100`; `SELFTEST=1` counts both frames 0 (`FAIL`/`EXIT:1`) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — live preview hides on empty sky and reappears on re-aim (evidence-only, 2026-12-10, SDK 11cd443)

Proves the live preview disappears when the crosshair leaves every block
and reappears on re-aim, without committing. **No `src/` or package byte
changed**: `measurements.hmod` **34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
hide frame inside the preview-retarget leg under `CONFIGURED=2`, not
packaged).

**Hide paths confirmed in code.** `player_tick_post` (`src/lib.rs:143-148`)
feeds `host.crosshair_target()` (`None` for anything but a block) into
`Session::preview` every client tick; `Session::preview`
(`src/runtime.rs:170-176`) stores `target.filter(|_| unfinished)`, so a
`None` target clears the stored preview. The start-block path is
`box_edges` returning `None` for equal points (`src/runtime.rs:739-742`),
unit-tested by `a_preview_on_the_start_block_draws_nothing` (this slice
proves the air path in game; the start-block path is the next slice).

**Seed derivation (re-derived from the current code).** `DrawBox::seed`
(`src/runtime.rs:626-648`): FNV-1a over the centre components' and
lengths' little-endian bytes finished with Murmur3 `fmix64`;
`LineColour::Random` indexes `Dye::ALL` by `seed % 16`
(`src/runtime.rs:436`; `ALL[6] = Pink`, `ALL[13] = Green`). Independent
recomputation (Python `struct` packing, from the constants in the code):

| Box | Centre | Lengths | Seed | `% 16` | Dye |
|---|---|---|---|---:|---|
| preview A (100,64,100)→C (103,64,100) | [102.0, 64.5, 100.5] | [4, 1, 1] | `0xd0fe5a6217750e56` | 6 | `PINK` |
| preview A (100,64,100)→D (100,64,105) | [100.5, 64.5, 103.0] | [1, 1, 6] | `0xc6d2c04b71d248ed` | 13 | `GREEN` |

Both match the brief (and the pins in
`random_box_colours_vary_between_boxes`), so no stop was needed.

**Harness.** The retarget leg gained a middle frame: only A committed,
C+D placed; aim at C without clicking → frame 1; aim up at empty sky
(`looking-at: none` asserted, no click) → hide frame; then stand due south
of D, aim at D without clicking → frame 3. Look waits trimmed to 4 ticks.
The action bar is read after the sky frame, before the D re-aim: a third
screenshot cycle pushes the read past the 60-tick window (measured on the
first attempt, kept in `var/migration/measurements-hide-attempt1/`: C pink
1263, sky pink/green 0/0, D green 1322, but the bar read empty after
frame 3). Asserts frame 1 pink ≥ 40 (green < 40), hide frame pink < 40 and
green < 40, frame 3 green ≥ 40 (pink < 40), and the action bar exactly
`Point A: 100 64 100` (no `Distance:`). D is removed afterwards, restoring
the only-A state the legs below expect, so this leg still re-proves the
retarget slice's C→D assertion in the same run.

| Leg | Command | Result | Parsed hide frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | frame 1 (aim C): pink **1350**, green 0; hide (sky): pink **0**, green **0**; frame 3 (aim D): green **1322**, pink 0, action bar `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | frame 1 pink **0** green 0; hide pink **0** green **0**; frame 3 green **0** pink 0 |

Vision (all six PNGs opened with `read`, counts agree on every leg):
default frame 1 (`box-hide-c-default.png`, 846,590 B) shows the thin pink
preview A→C with pink `4`/`1` labels, the crosshair on C and the fading
`Point A: 100 64 100` bar; the hide frame (`box-hide-sky-default.png`,
1,155,996 B) shows only the dark End sky with the crosshair on empty sky
and no box at all; default frame 3 (`box-hide-d-default.png`, 685,160 B)
shows the green preview end-on — near face around D with the crosshair on
D, long edges converging to the far A block — and no pink. Both selftest
frames are the same scenes/cameras with neither box. The same default run
re-proves the prior legs in one run: preview pink 1633, finished+preview
light_blue 1957 + pink 5594, two-box light_blue 2633 + green 1338, near
light_blue 2971, far-width mid 422 at 44.2 blocks vs far 1375 at 52.1
blocks (> 1.5×), and the carried recipe crafted (3 gray wool / 1 iron
ingot / 2 yellow wool consumed, grid empty). Logs and frames:
`../_shared/evidence/measurements/hide/` (`e2e-hide-default.log`,
`e2e-hide-selftest.log`, `sdk-*.log`, both hide PNG triples).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46 passed**;
clippy `-D warnings` exit 0; `cargo fmt --check` (both sources) exit 0;
`cargo horizon-mod check` exit 0 (198 items, made for 11cd443, native +
wasm32 legs); `check measurements.hmod` exit 0 (0.2.5, sha above);
`fits … --build 11cd443…` exit 0 (`11cd443  made for`).
`BUILD_LOCAL` was unset for test/clippy/fmt (forwarded); it was set scoped
to the `check`/`fits` steps only, because the forwarded remote `check`
lacks the wasm32 target (the config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (see the slice report for
the counts).

### Coverage (updates the retarget slice's RANDOM row)

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink alone, finished light_blue alone, both finished boxes in one frame, a finished box + preview in one frame, the live preview retargeting C→D without a click, and now **the live preview hiding on empty sky and reappearing on re-aim**: aim C pink 1350 → aim sky (`looking-at: none`) pink 0 / green 0 → re-aim D green 1322 returns, action bar still only `Point A: 100 64 100`; `SELFTEST=1` counts every frame 0 (`FAIL`/`EXIT:1`) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — live preview hides on the start block itself (evidence-only, 2026-12-10, SDK 11cd443)

Proves the second hide path in game: aiming back at the start block
itself (zero-length prospective box) hides the preview, and re-aim
restores it, without committing. **No `src/` or package byte changed**:
`measurements.hmod` **34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
start-hide frame inside the preview-retarget leg under `CONFIGURED=2`,
not packaged).

**Hide path confirmed in code.** `player_tick_post` (`src/lib.rs:143-148`)
feeds `host.crosshair_target()` into `Session::preview`
(`src/runtime.rs:170-176`) every client tick; when the target equals the
open start, `box_edges` returns `None` for equal points
(`src/runtime.rs:739-742`), `draw_box` (`src/runtime.rs:653-654`)
propagates the `None`, and `Session::draw_boxes`
(`src/runtime.rs:199-200`) therefore adds no preview box — unit-tested by
`a_preview_on_the_start_block_draws_nothing` (`src/runtime.rs:1077-1085`),
proven drawn here.

**Seed derivation (re-derived from the current code).** `DrawBox::seed`
(`src/runtime.rs:626-648`): FNV-1a over the centre components' and
lengths' little-endian bytes finished with Murmur3 `fmix64`;
`LineColour::Random` indexes `Dye::ALL` by `seed % 16`
(`src/runtime.rs:436`; `ALL[6] = Pink`, `ALL[13] = Green`). Independent
recomputation (Python `struct` packing, from the constants in the code):

| Box | Centre | Lengths | Seed | `% 16` | Dye |
|---|---|---|---|---:|---|
| preview A (100,64,100)→C (103,64,100) | [102.0, 64.5, 100.5] | [4, 1, 1] | `0xd0fe5a6217750e56` | 6 | `PINK` |
| preview A (100,64,100)→D (100,64,105) | [100.5, 64.5, 103.0] | [1, 1, 6] | `0xc6d2c04b71d248ed` | 13 | `GREEN` |

Both match the brief (and the pins in
`random_box_colours_vary_between_boxes`), so no stop was needed.

**Harness.** The retarget leg gained a start-block frame after the C
frame: only A committed, C+D placed; aim at C without clicking → frame 1
(pink ≥ 40); aim back at A itself from the same stand (`looking-at` pos
`[100,64,100]` asserted in the harness, no click) → start-hide frame;
read the action bar here, inside its 60-tick window; then the sky-hide
frame, then stand due south of D and aim at D without clicking → frame
4. Asserts frame 1 pink ≥ 40 (green < 40), start-hide pink < 40 and
green < 40, sky-hide pink/green < 40, frame 4 green ≥ 40 (pink < 40),
and the action bar exactly `Point A: 100 64 100` (no `Distance:`). D is
removed afterwards, so this leg still re-proves the sky-hide and
retarget slices' assertions in the same run. Two harness traps measured
and fixed (attempts kept in `var/migration/starthide-attempt1/`): the
flat `.pos` parse read the wrong level — `looking-at` nests the pick
under `.block`, so the harness now reads `.block.pos` from one capture;
and the bar read stays after the second frame, as the sky-hide slice
recorded.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | aim C: pink **1438**, green 0; aim back at A (pos `[100,64,100]`): pink **0**, green **0**; sky: pink **0**, green **0**; re-aim D: green **1322**, pink 0, action bar `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | every frame pink **0** / green **0** |

Vision (all eight PNGs opened with `read`, counts agree on every leg):
default aim-C (`box-starthide-c-default.png`, 846,212 B) shows the thin
pink preview A→C with pink `4`/`1` labels and the crosshair on C; the
start-hide frame (`box-starthide-a-default.png`, 811,319 B) shows the
crosshair on the start stone block itself with the same arena around it
and **no box at all**; the sky frame (`box-starthide-sky-default.png`,
1,146,127 B) shows only empty End sky; default re-aim D
(`box-starthide-d-default.png`, 682,320 B) shows the green preview
end-on around D with the crosshair on D and no pink. All four selftest
frames are the same scenes/cameras with neither box. The same default
run re-proves the prior legs in one run: preview pink 5610,
finished+preview light_blue 1957 + pink 5578, two-box light_blue 2637 +
green 1888, near light_blue 2977, far-width mid 630 at 44.4 blocks vs
far 1386 at 52.4 blocks (> 1.5×), and the carried recipe crafted
(3 gray wool / 1 iron ingot / 2 yellow wool consumed, grid empty). Logs
and frames: `../_shared/evidence/measurements/starthide/`
(`e2e-starthide-default.log`, `e2e-starthide-selftest.log`, `sdk-*.log`,
both starthide PNG quadruples).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46 passed**;
clippy `-D warnings` exit 0; `cargo fmt --check` (both sources) exit 0;
`cargo horizon-mod check` exit 0 (198 items, made for 11cd443, native +
wasm32 legs); `check measurements.hmod` exit 0 (0.2.5, sha above);
`fits … --build 11cd443…` exit 0 (`11cd443  made for`).
`BUILD_LOCAL` was unset for test/clippy/fmt (forwarded); it was set
scoped to the `check`/`fits` steps only, because the forwarded remote
`check` lacks the wasm32 target (the config slice's recorded reason),
with `HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (see the slice report
for the counts).

### Coverage (updates the sky-hide slice's RANDOM row)

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink alone, finished light_blue alone, both finished boxes in one frame, a finished box + preview in one frame, the live preview retargeting C→D without a click, hiding on empty sky, and now **hiding on the start block itself and reappearing on re-aim**: aim C pink 1438 → aim back at A (pos `[100,64,100]`) pink 0 / green 0 → sky pink 0 / green 0 → re-aim D green 1322 returns, action bar still only `Point A: 100 64 100`; `SELFTEST=1` counts every frame 0 (`FAIL`/`EXIT:1`) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — vertical box (Δy≠0) preview + finished (evidence-only, 2026-12-10, SDK 11cd443)

Proves a vertical measured box in game: every prior box was horizontal
(Δy = 0). **No `src/` or package byte changed**: `measurements.hmod`
**34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
vertical leg first under `CONFIGURED=2`, not packaged).

**Seed derivation (re-derived from the current code at dispatch).**
`DrawBox::seed` (`src/runtime.rs:626-648`): FNV-1a over the centre
components' and lengths' little-endian bytes finished with Murmur3
`fmix64`; `LineColour::Random` indexes `Dye::ALL` by `seed % 16`
(`src/runtime.rs:436`; `ALL[2] = Magenta`). Independent recomputation
(Python `struct` packing, from the constants in the code):

| Box | Centre | Lengths | Seed | `% 16` | Dye |
|---|---|---|---|---:|---|
| A (100,64,100)→E (100,66,100) | [100.5, 65.5, 100.5] | [1, 3, 1] | `0x64328555b2a271a2` | 2 | `MAGENTA` |

The same recomputation reproduces the three known pins (finished box 1
`LIGHT_BLUE` `0x7568ec072295d0d3`, preview C `PINK` `0xd0fe5a6217750e56`,
box 2 `GREEN` `0xc6d2c04b71d248ed`), and it matches the brief's
`MAGENTA`, so no stop was needed. The Y label path is `axis_labels`
(`src/runtime.rs:684-722`): the `Axis::Y` label's text is
`lengths[1]` (= `3` here), placed at the midpoint of the nearest Y edge
to the camera, lifted by `text_size * 5` in the glue
(`src/lib.rs:242-245`).

**Harness.** First leg under `CONFIGURED=2` (RANDOM, widths 2/10),
immediately after the point-A click: stone E placed at (100,66,100)
(read back as stone); stand due south at (100.5,64,104.5) within
crosshair reach of E, aim at E's centre **without clicking**
(`looking-at` pos `[100,66,100]` read as `.block.pos` from a single
capture — the start-hide slice's trap), screenshot the preview; read
the action bar inside its 60-tick window (still only
`Point A: 100 64 100`) before any colour counting; click E from the
proven 1.5-south stand to finish, assert
`Distance: 2.0 blocks (X: 0, Y: 2, Z: 0)`; stand due south at
(100.5,64,105.5) aimed at the box centre point, screenshot the finished
box. Afterwards the finished box is sneak-cleared
(`Measurement cleared` asserted), E removed and point A restarted
(fresh 60-tick bar window), restoring the only-A state the retarget
leg expects — so this leg runs first and its `SELFTEST` exit is its
own verdict.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim E): magenta **1069**, pink 0, green 0; finished (clicked E): magenta **1619**, pink 0, green 0 |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview magenta **0**, pink 0, green 0; finished magenta **0**, pink 0, green 0 |

Vision (all four PNGs opened with `read`, counts agree on every leg):
default preview (`box-vertical-preview-default.png`, 953,391 B) shows
the tall magenta preview column around the A/E stack with the
crosshair on E (upper stone) and a magenta `1` label at the top edge;
its lower half and the `3` sit behind the chat overlay band. Default
finished (`box-vertical-finished-default.png`, 698,073 B) shows the
finished magenta vertical box from due south — E's stone at the top
inside the box, A's stone at the bottom centre, a `1` label at the top
edge and the Y label **`3`** on the left vertical edge at mid-height,
with the fading `Distance: 2.0 blocks (X: 0, Y: 2, Z: 0)` bar behind
the chat band. Both selftest frames (959,258 B / 718,336 B) are the
same scenes/cameras with the crosshair on E/the centre and **no box
at all**. The finished frame's count line also carries brown=1102
(the held tape's handle in the counted band at this closer stand);
the asserted families are magenta/pink/green per the brief. The same
default run re-proves the prior legs in one run: retarget+starthide+
skyhide (pink 3020 → start/sky 0 → green 2070, bar `Point A`),
finished+preview (light_blue 1957 + pink 5540), two-box (light_blue
2637 + green 1609), preview pink 4987, near light_blue 2968,
far-width mid 619 at 44.6 blocks vs far 1438 at 52.5 blocks (> 1.5×),
and the carried recipe crafted (3 gray wool / 1 iron ingot / 2
yellow wool consumed, grid empty). Logs and frames:
`../_shared/evidence/measurements/vertical/`
(`e2e-vertical-default.log`, `e2e-vertical-selftest.log`, `sdk-*.log`,
both vertical PNG pairs).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46 passed**;
clippy `-D warnings` exit 0; `cargo fmt --check` (both sources) exit 0;
`cargo horizon-mod check` exit 0 (198 items, made for 11cd443, native +
wasm32 legs); `check measurements.hmod` exit 0 (0.2.5, sha above);
`fits … --build 11cd443…` exit 0 (`11cd443  made for`).
`BUILD_LOCAL` was unset for test/clippy/fmt (forwarded); it was set
scoped to the `check`/`fits` steps only, because the forwarded remote
`check` lacks the wasm32 target (the config slice's recorded reason),
with `HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=35, ok=35;
the pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely for this gate — `RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink, finished light_blue/green/magenta (now including the **vertical A→E box: preview magenta 1069 before any second click, finished magenta 1619 after clicking E**, `Distance: 2.0 blocks (X: 0, Y: 2, Z: 0)`, Y label `3` seen on the Y edge; `SELFTEST=1` counts both frames 0) on top of the sky/start hide, retarget, two-box and finished+preview legs re-proven in the same default run |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — diagonal box (all axes > 1) preview + finished (evidence-only, 2026-12-11, SDK 11cd443)

Proves a diagonal measured box with all three axis lengths > 1 in game:
every prior box had a unit axis (vertical `[1,3,1]`, horizontals
`[6,1,1]` / `[4,1,1]` / `[1,1,6]`), so no frame had shown all three
labels above 1. **No `src/` or package byte changed**:
`measurements.hmod` **34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
diagonal leg first under `CONFIGURED=2`, not packaged).

**Seed derivation (re-derived from the current code at dispatch).**
`DrawBox::seed` (`src/runtime.rs:626-648`): FNV-1a over the centre
components' and lengths' little-endian bytes finished with Murmur3
`fmix64`; `LineColour::Random` indexes `Dye::ALL` by `seed % 16`
(`src/runtime.rs:436`; `ALL[13] = Green`). Independent recomputation
(Python `struct` packing, from the constants in the code):

| Box | Centre | Lengths | Seed | `% 16` | Dye |
|---|---|---|---|---:|---|
| A (100,64,100)→F (105,66,105) | [103.0, 65.5, 103.0] | [6, 3, 6] | `0x17d1c24e0897e06d` | 13 | `GREEN` |

The same recomputation reproduces the four known pins (finished box 1
`LIGHT_BLUE` `0x7568ec072295d0d3`, preview C `PINK` `0xd0fe5a6217750e56`,
box 2 `GREEN` `0xc6d2c04b71d248ed`, vertical `MAGENTA`
`0x64328555b2a271a2`) before it is trusted, so no stop was needed.
Canvas deltas (5,2,5) give Euclidean √54 ≈ 7.348, and the palette
one-decimal format (`format_distance`, `{:.1}`,
`src/runtime.rs:239-241`) reads `7.3`. Labels are the inclusive lengths
from `axis_labels` (`src/runtime.rs:684-722`): X `6`, Y `3`, Z `6`.

**Harness.** First leg under `CONFIGURED=2` (RANDOM, widths 2/10),
immediately after the point-A click: stone F placed at (105,66,105)
(read back as stone); stand due south at (105.5,64,109.5) within
crosshair reach of F (eye-to-F-centre ~4.1), aim at F's centre
**without clicking** (`looking-at` pos `[105,66,105]` read as
`.block.pos` from a single capture — the start-hide slice's trap),
screenshot the preview; read the action bar inside its 60-tick window
(still only `Point A: 100 64 100`) before any colour counting; click F
from the proven 1.5-south stand shape (the vertical leg's E click)
against its south face to finish, assert
`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; stand at the proven level
south stand (102.5,66,110.5, the two-box stand) aimed at the box
centre point, screenshot the finished box. Afterwards the finished
box is sneak-cleared (`Measurement cleared` asserted), F removed and
point A restarted (fresh 60-tick bar window), restoring the only-A
state the vertical leg expects — so this leg runs first and its
`SELFTEST` exit is its own verdict.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim F): green **1566**, every other saturated family 0 (brown 0); finished (clicked F): green **3984**, every other saturated family 0 (brown 0) |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview green **0**, every other saturated family 0; finished green **0**, every other saturated family 0 |

Vision (all four PNGs opened with `read`, counts agree on every leg):
default preview (`box-diagonal-preview-default.png`, 956,897 B) shows
the crosshair on the floating F stone with the thin green preview
edges running back-left from it, a green `6` on the top edge, a small
`6` at F and a `3` on the right vertical edge, the `Point A` bar
fading behind the chat band; default finished
(`box-diagonal-finished-default.png`, 864,306 B) shows the whole
green diagonal AABB from the south stand — F's stone at the top-right
corner inside the box, the floor stones behind it — with all three
labels above 1 in one frame: `6` on the top X edge, `6` on the
receding top-left Z edge and `3` on the left vertical Y edge, and the
fading `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)` bar behind the chat
band. Both selftest frames (958,328 B / 859,113 B) are the same
scenes/cameras with the crosshair on F/the centre and **no box at
all**. The held tape's handle sits in the excluded bottom band in
every frame (brown=0 in both asserted frames). The same default run
re-proves the prior legs in one run: vertical (preview magenta 1360,
finished magenta 2123), retarget+starthide+skyhide (pink 2691 →
start/sky 0 → green 1850, bar `Point A`), finished+preview
(light_blue 1957 + pink 5540), two-box (light_blue 2637 + green 1609),
preview pink 3619, far-width mid 407 at 44.1 blocks vs far 1308 at
52.2 blocks (> 1.5×), and the carried recipe crafted (3 gray wool /
1 iron ingot / 2 yellow wool consumed, grid empty). Logs and frames:
`../_shared/evidence/measurements/diagonal/`
(`e2e-diag-default.log`, `e2e-diag-selftest.log`, `sdk-*.log`, both
diagonal PNG pairs plus the same run's other legs' frames).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46 passed**;
clippy `-D warnings` exit 0; `cargo fmt --check` (both sources) exit 0;
`cargo horizon-mod check` exit 0 (198 items, made for 11cd443, native +
wasm32 legs); `check measurements.hmod` exit 0 (0.2.5, sha above);
`fits … --build 11cd443…` exit 0 (`11cd443  made for`).
`BUILD_LOCAL` was unset for test/clippy/fmt (forwarded); it was set
scoped to the `check`/`fits` steps only, because the forwarded remote
`check` lacks the wasm32 target (the config slice's recorded reason),
with `HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=37, ok=37;
the pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely for this gate — `RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink, finished light_blue/green/magenta, and now **the diagonal A→F box with all lengths > 1: preview green 1566 before any second click, finished green 3984 after clicking F**, `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, labels `6`/`3`/`6` seen in one finished frame; `SELFTEST=1` counts both frames 0 on top of the vertical, sky/start hide, retarget, two-box and finished+preview legs re-proven in the same default run |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — reversed diagonal (maximum clicked first) preview + finished (evidence-only, 2026-12-11, SDK 11cd443)

Proves the min–max extent branch with the **maximum corner clicked
first**: every prior box had its second point ≥ first on every axis.
**No `src/` or package byte changed**: `measurements.hmod` **34,300 B**,
sha256 `f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
reversed leg first under `CONFIGURED=2`, not packaged; plus the two
measured harness fixes below).

**Code confirmation (re-derived at dispatch, not trusted).**
`box_extent` (`src/runtime.rs:727-734`) is `min(a,b)` / `max(a,b)+1`
per axis — symmetric in click order — and `draw_box`
(`src/runtime.rs:653-669`) derives centre/lengths from that extent
only. `DrawBox::seed` (`src/runtime.rs:626-648`) hashes centre and
lengths bytes only, so the reversed box (same centre
[103.0, 65.5, 103.0], lengths [6,3,6]) must seed identically.
Independent recomputation (Python `struct` packing from the code's
constants): seed `0x17d1c24e0897e06d`, %16 = 13 → `GREEN`
(`Dye::ALL[13]`), the same recomputation reproducing the four known
pins (box 1 `LIGHT_BLUE`, preview C `PINK`, box 2 `GREEN`, vertical
`MAGENTA`) and matching the brief, so no stop was needed.

**Harness.** First leg under `CONFIGURED=2`, immediately after the
point-A click: the interim A is sneak-cleared, stone F placed at
(105,66,105), F committed first (bar `Point A: 105 66 105` asserted);
stand due south of A at (100.5,64,104.5), aim at A's centre **without
clicking** (`looking-at` pos `[100,64,100]` from the single capture's
`.block.pos`), screenshot the preview; read the bar inside its
60-tick window (still only `Point A: 105 66 105`) before counting;
click A from the proven 1.5-south stand to finish, assert
`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; screenshot the finished
box from the proven level south stand (102.5,66,110.5) aimed at the
centre. Afterwards the finished box is sneak-cleared, F removed and
point A restarted, restoring the only-A state the diagonal leg
expects — so this leg runs first and its `SELFTEST` exit is its own
verdict.

**Two measured harness traps fixed in the prior legs** (attempt logs
kept in `var/migration/measurements-reversed-attempt1/`): with the
reversed leg preceding it, the diagonal preview's pitched-up aim put
~1100 brown held-tape pixels in the counted band in three runs
(1106/1098/1094; a settle wait did not move it) — the diagonal
preview now stands level on a stone at (105,64,109) (eye ~66.6 vs
F centre 66.5; removed after the bar read) and reads its bar before
the screenshot, because the stand's extra ticks pushed the old
post-screenshot read past the 60-tick bar window in one run. The
far-width screenshot gained a bounded pose retry (re-aim + short
wait, ≤6 captures, final frame asserted): at the falling far stand
the held tape's bob pose put brown=1093 in the band while the
identically-timed mid frame counted 1. No assertion was weakened:
every frame still asserts its dye ≥ 40 with every other saturated
family < 40 on the captured frame.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim A, no click): green **2008**, every other saturated family 0 (brown 0); finished (clicked A): green **4347**, every other saturated family 0 (brown 0) |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview green **0**; finished green **0**; every other saturated family 0 in both |

Vision (all four PNGs opened with `read`, counts agree on every
leg): default preview (`box-reversed-preview-default.png`, 681,568 B)
shows the crosshair on the A stone with thin green preview edges
running back to the F corner and the fading `Point A: 105 66 105`
bar behind the chat band; default finished
(`box-reversed-finished-default.png`, 824,799 B) shows the whole
green diagonal AABB from the south stand — F's stone at the top-right
corner inside the box — with all three labels above 1 in one frame:
`6` on the top X edge, `6` on the receding top-left Z edge and `3`
on the left vertical Y edge. Both selftest frames (672,337 B /
816,181 B) are the same scenes/cameras with **no box at all**. The
same default run re-proves the prior legs green in one run:
diagonal (preview green 3551, finished green 4210), vertical
(preview magenta 1144, finished magenta 2123),
retarget+starthide+skyhide (pink 2675 → start/sky 0 → green 2070,
bar `Point A`), finished+preview (light_blue 1957 + pink 5594),
two-box (light_blue 2633 + green 1338), preview pink 3565, near
light_blue 2968, far-width mid 491 at 44.2 blocks vs far 1374 at
52.3 blocks (> 1.5×), and the carried recipe crafted (3 gray wool /
1 iron ingot / 2 yellow wool consumed, grid empty). Logs and
frames: `../_shared/evidence/measurements/reversed/`
(`e2e-reversed-default.log`, `e2e-reversed-selftest.log`, `sdk-*.log`,
both reversed PNG pairs).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit
0 (0.2.5, sha above); `fits … --build 11cd443…` exit 0
(`11cd443  made for`). `BUILD_LOCAL` was unset for
test/clippy/fmt and both e2e legs (forwarded); it was set scoped to
the `check`/`fits` steps only, because the forwarded remote `check`
lacks the wasm32 target (the config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (the pre-existing
empty `repin-11cd443/e2e-recipe-selftest.log` was regenerated
genuinely for this gate — `RECIPE_SELFTEST=1` → `FAIL`/`EXIT:1`,
correct layout crafted `tape_measure x1`).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink, finished light_blue/green/magenta, diagonal A→F all-lengths>1, and now **the reversed diagonal F→A (maximum clicked first): preview green 2008 before any second click, finished green 4347 after clicking A**, `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, labels `6`/`3`/`6` seen in one finished frame, bar only `Point A: 105 66 105` while aiming; `SELFTEST=1` counts both frames 0 on top of the diagonal, vertical, sky/start hide, retarget, two-box and finished+preview legs re-proven in the same default run |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — mixed-sign diagonal (per-axis min/max mixed) preview + finished (evidence-only, 2026-12-11, SDK 11cd443)

Proves a **mixed-sign** measured box in game: every prior box had a
consistent click ordering — second point ≥ first on every axis (forward
diagonal) or ≤ first on every axis (reversed diagonal). Here the second
click goes the other way on X and Z than on Y. **No `src/` or package byte
changed**: `measurements.hmod` **34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
mixed-sign leg first under `CONFIGURED=2`, not packaged).

**Code confirmation (re-derived at dispatch, not trusted).**
`box_extent` (`src/runtime.rs:727-734`) is `min(a,b)` / `max(a,b)+1`
**per axis independently** — the lo corner takes each axis's min from
whichever point is lower on that axis — and `draw_box`
(`src/runtime.rs:653-669`) derives centre/lengths from that extent only.
`DrawBox::seed` (`src/runtime.rs:626-648`) hashes centre and lengths
bytes only; `LineColour::Random` indexes `Dye::ALL` by `seed % 16`
(`src/runtime.rs:436`; `ALL[13] = Green`, `src/runtime.rs:323-340`).
Independent recomputation (Python `struct` packing from the code's
constants) for the mixed box G (105,64,100) → H (100,66,105): extent
[100,64,100]..[106,67,106], centre [103.0, 65.5, 103.0], lengths [6,3,6],
seed `0x17d1c24e0897e06d`, %16 = 13 → **GREEN** — identical to both
diagonals, as the centre/lengths-only inputs require. The same
recomputation reproduces the four known pins (box 1 `LIGHT_BLUE`
`0x7568ec072295d0d3`, preview C `PINK` `0xd0fe5a6217750e56`, box 2
`GREEN` `0xc6d2c04b71d248ed`, vertical `MAGENTA` `0x64328555b2a271a2`)
before it was trusted, and it matches the brief, so no stop was needed.

**Harness.** First leg under `CONFIGURED=2`, immediately after the
point-A click: the interim A is sneak-cleared, stone H placed at
(100,66,105) (read back as stone; G (105,64,100) read back as the
standing arena stone), G committed first (bar `Point A: 105 64 100`
asserted); aim at H's centre **without clicking** from a level stone
stand due south (stone at (100,64,109), eye ~66.6 vs H centre 66.5 —
the diagonal leg's measured brown-free level aim; `looking-at` pos
`[100,66,105]` from the single capture's `.block.pos`), read the bar
inside its 60-tick window (still only `Point A: 105 64 100`) before the
screenshot, screenshot the preview, remove the stand stone; click H
from the proven 1.5-south stand (100.5,64,106.5) against its south face
to finish, assert `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)` (deltas are
absolute: |Δ| = (5,2,5) with mixed signs); screenshot the finished box
from the proven level south stand (102.5,66,110.5) aimed at the centre.
Afterwards the finished box is sneak-cleared (clicking its start G),
H removed and point A restarted, restoring the only-A state the
reversed leg expects — so this leg runs first and its `SELFTEST` exit
is its own verdict. (The reversed/diagonal/vertical leg comments now
read second/third/fourth accordingly.)

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim H, no click): green **3196**, every other saturated family 0 (brown 0); finished (clicked H): green **3984**, every other saturated family 0 (brown 0) |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview green **0**; finished green **0**; every other saturated family 0 in both |

Vision (all four PNGs opened with `read`, counts agree on every leg):
default preview (`box-mixedsign-preview-default.png`, 784,348 B) shows
the crosshair on the floating H stone with thin green preview edges
running back to the far G corner, the green `6` label on the top edge,
a small `6` at the far corner and the `3` on the left edge behind the
chat band. Default finished (`box-mixedsign-finished-default.png`,
847,960 B) shows the whole green mixed diagonal AABB from the south
stand — H's floating stone at the top-left corner inside the box, the
floor stones behind it — with all three labels above 1 in one frame:
`6` on the top X edge, `6` on the receding edge at H and `3` on the
left vertical Y edge, and the fading `Distance: 7.3 blocks (X: 5, Y: 2,
Z: 5)` bar behind the chat band. Both selftest frames (761,173 B /
869,375 B) are the same scenes/cameras with the crosshair on H/the
centre and **no box at all**. The held tape's handle sits in the
excluded bottom band in both asserted frames (brown=0). The same
default run re-proves the prior legs green in one run: reversed
(preview green 2990, finished green 4426), diagonal (preview green
3575, finished green 3890), vertical (preview magenta 2009, finished
magenta 2339), retarget+starthide+skyhide (pink 2694 → start/sky 0 →
green 1850, bar `Point A`), finished+preview (light_blue 1957 + pink
5583), two-box (light_blue 2637 + green 1609), preview pink 4329, near
light_blue 2968, far-width mid 490 at 44.1 blocks vs far 1376 at 52.2
blocks (> 1.5×), and the carried recipe crafted (3 gray wool / 1 iron
ingot / 2 yellow wool consumed, grid empty). Logs and frames:
`../_shared/evidence/measurements/mixedsign/`
(`e2e-mixedsign-default.log`, `e2e-mixedsign-selftest.log`, `sdk-*.log`,
both mixed-sign PNG pairs).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.5, sha above); `fits … --build 11cd443…` exit 0
(`11cd443  made for`). `BUILD_LOCAL` was unset for
test/clippy/fmt and both e2e legs (forwarded); it was set scoped to
the `check`/`fits` steps only, because the forwarded remote `check`
lacks the wasm32 target (the config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (see the slice report
for the counts).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink, finished light_blue/green/magenta, diagonal A→F all-lengths>1, reversed diagonal F→A (maximum clicked first), and now **the mixed-sign diagonal G→H (per-axis min/max mixed: Δ = (−5,+2,+5)): preview green 3196 before any second click, finished green 3984 after clicking H**, `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, labels `6`/`3`/`6` seen in one finished frame, bar only `Point A: 105 64 100` while aiming; `SELFTEST=1` counts both frames 0 on top of the reversed, diagonal, vertical, sky/start hide, retarget, two-box and finished+preview legs re-proven in the same default run |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — negative-quadrant diagonal (negative centre components) preview + finished (evidence-only, 2026-12-11, SDK 11cd443)

Proves a diagonal measured box in the **negative quadrant** in game:
every prior box sat at positive centres (100..106), so `DrawBox::seed`
over a negative centre component's `f64` bits (sign bit set) was
unproven. **No `src/` or package byte changed**: `measurements.hmod`
**34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
negative leg first under `CONFIGURED=2`, not packaged).

**Code confirmation + seed derivation (re-derived at dispatch, not
trusted).** `DrawBox::seed` (`src/runtime.rs:626-648`) is FNV-1a over
each centre component's `to_bits().to_le_bytes()` (sign bit included
for a negative component) and the lengths' bytes, finished with
Murmur3 `fmix64`; `LineColour::Random` indexes `Dye::ALL` by
`seed % 16` (`src/runtime.rs:436`; `ALL[5] = Lime`). Independent
recomputation (Python `struct` packing from the code's constants) for
NA (−100,64,−100) → NB (−105,66,−105): extent
[−105,64,−105]..[−99,67,−99], centre [−102.0, 65.5, −102.0], lengths
[6,3,6], seed `0xe248bc1521b3aa35`, %16 = 5 → **LIME**. The same
recomputation reproduces the four known pins (box 1 `LIGHT_BLUE`
`0x7568ec072295d0d3`, preview C `PINK` `0xd0fe5a6217750e56`, box 2
`GREEN` `0xc6d2c04b71d248ed`, vertical `MAGENTA`
`0x64328555b2a271a2`) and the diagonal `GREEN` (`0x17d1c24e0897e06d`)
before it was trusted, so no stop was needed — and the measured dye
was LIME, as derived. Canvas deltas (5,2,5) give Euclidean √54 ≈
7.348, reading `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; labels
`6`/`3`/`6`.

**Harness.** First leg under `CONFIGURED=2`, immediately after the
offscreen point-A click: teleport to the negative quadrant, poll the
chunk loaded, build the leg's **own arena** (`fill` stone floor
−110..−94 at y=63, air above; NB stone at (−105,66,−105)) with
read-backs proving NA (−100,64,−100), NB and the floor
(−102,63,−102) all read `minecraft:stone`; sneak-clear the interim
positive A, commit NA first from the proven 1.5-south stand
(−99.5,64,−98.5; bar `Point A: -100 64 -100` asserted); aim at NB's
centre **without clicking** from a level stone stand due south
(stone at (−105,64,−101), eye ~66.6 vs NB centre 66.5; `looking-at`
pos `[-105,66,-105]` from the single capture's `.block.pos`), read
the bar inside its 60-tick window (still only
`Point A: -100 64 -100`) before the screenshot, screenshot the
preview, remove the stand stone; click NB from the proven 1.5-south
stand (−104.5,64,−103.5) to finish, assert
`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; screenshot the finished
box from the proven level south stand translated to this box
(−102.5,66,−94.5) aimed at the centre. Afterwards the finished box
is sneak-cleared clicking NA, NB/NA removed and point A restarted,
restoring the only-A state the mixed-sign leg expects — so this leg
runs first and its `SELFTEST` exit is its own verdict. (The
mixed/reversed/diagonal/vertical leg comments now read
second/third/fourth/fifth accordingly.)

**One measured harness trap fixed** (attempt kept in
`var/migration/negative-attempt1/`): the first preview stand was due
west of NB looking east, which put **2044 brown** held-tape pixels
in the counted band (lime was already correct at 2912 preview / 4347
finished on that attempt, so the dye derivation held and only the
stand was wrong). Looking north from the due-south stand counts
brown=0, as the prior level aims measured.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim NB, no click): lime **2547**, every other saturated family 0 (brown 0); finished (clicked NB): lime **3984**, every other saturated family 0 (brown 0) |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview lime **0**; finished lime **0**; every other saturated family 0 in both |

Vision (all four PNGs opened with `read`, counts agree on every
leg): default preview (`box-negative-preview-default.png`) shows
the crosshair on the floating NB stone with thin lime preview edges
running back from it and a lime `6` label, the
`Point A: -100 64 -100` bar behind the chat band; default finished
(`box-negative-finished-default.png`) shows the whole lime
negative-quadrant AABB from the south stand — NB's stone at the
top-left corner inside the box, NA's block at the near-right —
with all three labels above 1 in one frame: `6` on the top edge,
`6` on the receding edge and `3` on the left vertical edge, and the
fading `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)` bar behind the
chat band. Both selftest frames are the same scenes/cameras with
the crosshair on NB/the centre and **no box at all**. The same
default run re-proves the prior legs green in one run: mixed-sign
(preview green 3358, finished green 3627), reversed (preview green
2990, finished green 4108), diagonal (preview green 3737, finished
green 3890), vertical (preview magenta 2006, finished magenta
2339), retarget+starthide+skyhide (pink 3540 → start/sky 0 → green
2070, bar `Point A`), finished+preview (light_blue 1957 + pink
5540), two-box (light_blue 2637 + green 1909), preview pink 4973,
near light_blue 2968, far-width mid 588 at 44.4 blocks vs far 1308
at 52.2 blocks (> 1.5×), and the carried recipe crafted (3 gray
wool / 1 iron ingot / 2 yellow wool consumed, grid empty). Logs
and frames: `../_shared/evidence/measurements/negative/`
(`e2e-negative-default.log`, `e2e-negative-selftest.log`, `sdk-*.log`,
both negative PNG pairs).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit
0 (0.2.5, sha above); `fits … --build 11cd443…` exit 0
(`11cd443  made for`). `BUILD_LOCAL` was unset for test/clippy/fmt
and both e2e legs (forwarded); it was set scoped to the
`check`/`fits` steps only, because the forwarded remote `check`
lacks the wasm32 target (the config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=43, ok=43;
the pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely for this gate — `RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink, finished light_blue/green/magenta, diagonal A→F all-lengths>1, reversed diagonal F→A, mixed-sign diagonal G→H, and now **the negative-quadrant diagonal NA→NB (negative centre [−102.0, 65.5, −102.0]): preview lime 2547 before any second click, finished lime 3984 after clicking NB**, `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, labels `6`/`3`/`6` seen in one finished frame, bar only `Point A: -100 64 -100` while aiming; `SELFTEST=1` counts both frames 0 on top of the prior legs re-proven in the same default run |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — negative-Y centre diagonal (evidence-only, 2026-12-11, SDK 11cd443)

Proves a diagonal measured box with a **negative Y centre** in game:
every proven box so far had a Y centre of 64.5/65.5, so `DrawBox::seed`
over a negative Y `f64` sign bit was the last unproven seed component.
**No `src/` or package byte changed**: `measurements.hmod` **34,300 B**,
sha256 `f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
negative-Y leg first under `CONFIGURED=2`, not packaged; plus the
bounded pose-retry on the mixed-sign preview capture, below).

**Seed derivation (re-derived from the current code at dispatch, before
playing).** `DrawBox::seed` (`src/runtime.rs:626-648`): FNV-1a over each
centre component's `to_bits().to_le_bytes()` (sign bit included for a
negative component) and the lengths' bytes, finished with Murmur3
`fmix64`; `LineColour::Random` indexes `Dye::ALL` by `seed % 16`
(`src/runtime.rs:436`; `ALL[9] = Cyan`). Independent recomputation
(Python `struct` packing, from the constants in the code) for NYA
(100,−60,100) → NYB (105,−58,105): extent [100,-60,100]..[106,-57,106],
centre [103.0, -58.5, 103.0], lengths [6,3,6], seed
`0x0589d641105d9149`, %16 = 9 → **CYAN** — matching the brief's
prediction, and the measured dye was CYAN, so no stop was needed. The
same recomputation reproduces the six known pins (finished box 1
`LIGHT_BLUE` `0x7568ec072295d0d3`, preview C `PINK`
`0xd0fe5a6217750e56`, box 2 `GREEN` `0xc6d2c04b71d248ed`, vertical
`MAGENTA` `0x64328555b2a271a2`, diagonal `GREEN`
`0x17d1c24e0897e06d`, negative-quadrant `LIME` `0xe248bc1521b3aa35`)
before it was trusted. Distance: deltas (5,2,5) absolute, √54 ≈
7.348469, one-decimal `7.3`. Labels `6`/`3`/`6`.

**Dimension (measured deviation from the previous slice's End guess).**
The arena is in the **Overworld**, not the End: the End dimension's
`min_y` is 0 at this pin (`horizon-world/src/dimension_type.rs:227`;
Overworld −64 at :152), so a y=−61 floor in the End never holds —
attempts 1–3 (`var/migration/negativey-attempt{1,2,3}/`) had the
fill/setblock confirmed in chat (`Changed the block at 100, -60, 100`)
while the player fell out of the world onto the "floor" and every
read-back was air. The seed/product being proven are
dimension-independent; the brief's coordinates, dye and assertions are
unchanged.

**Harness.** First leg under `CONFIGURED=2`, immediately after the
offscreen point-A click: enter the Overworld above the arena XZ, poll
the chunk column loaded, build the leg's **own arena** (`fill` stone
floor 94..111 at y=−61, air −60..−54 above; NYA (100,−60,100), NYB
(105,−58,105)) with read-backs proving NYA, NYB and the floor
(102,−61,102) all `minecraft:stone` — the read-back poll runs **after**
teleporting onto the built floor, because `ctl block` reports the
client's synced sections (attempt 2 polled from the End arena 126
blocks above and read air throughout). Sneak-clear the interim End A,
commit NYA from the proven 1.5-south stand (100.5,−60,101.5; bar
`Point A: 100 -60 100` asserted); aim at NYB's centre **without
clicking** from a level stone stand due south (stone at
(105,−60,109), eye ~−57.4 vs NYB centre −57.5 — looking north, the
proven brown-free aim; `looking-at` pos `[105,-58,105]` from the single
capture's `.block.pos`), read the bar inside its 60-tick window (still
only `Point A: 100 -60 100`) before the screenshot, screenshot the
preview, remove the stand stone; click NYB from the proven 1.5-south
stand (105.5,−60,106.5) to finish (bar `Distance: 7.3 blocks (X: 5,
Y: 2, Z: 5)` asserted), screenshot the finished box from the proven
level south stand translated to this box (102.5,−58,110.5) aimed at
the centre. Afterwards the box is sneak-cleared clicking NYA,
NYB/NYA removed and point A restarted in the End, restoring the
only-A state the negative-quadrant leg expects — so this leg runs
first and its `SELFTEST` exit is its own verdict. (The
negative/mixed/reversed/diagonal/vertical leg comments now read
second/third/fourth/fifth/sixth accordingly.)

**Two measured harness traps fixed** (attempts kept in
`var/migration/negativey-attempt{4,5}/`): the finished frame's held
tape put 391 brown pixels in the counted band on attempt 4 (cyan was
already the derived 1333) and the downstream mixed-sign preview put
1103 brown pixels on attempt 5 — the known bob-pose trap. Both captures
gained the bounded pose retry the reversed slice proved for far-width
(re-aim + short wait, ≤6 captures, final frame asserted with unchanged
thresholds; the mixed-sign bar is read before its screenshot, so the
retries do not affect its 60-tick window). No assertion was weakened.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim NYB, no click): cyan **1672**, every other saturated family 0 (brown 0); finished (clicked NYB): cyan **3436** (brown 9 after 4 pose retries), every other saturated family 0; bars: clear `Measurement cleared`, commit `Point A: 100 -60 100`, aim `Point A: 100 -60 100`, click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, restore `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview cyan **0**, finished cyan **0** (after 1 pose retry), every other saturated family 0 in both frames |

Vision (all four PNGs opened with `read`; counts agree on every leg):
default preview (`box-negativey-preview-default.png`, 431,367 B) shows
the dark Overworld cavity at the arena (chat lines name the y=−60
setblocks) with thin cyan preview edges running back from the floating
NYB stone, the crosshair on NYB and a cyan `6` label; default finished
(`box-negativey-finished-default.png`, 569,532 B) shows the whole cyan
negative-Y AABB from the south stand — NYB's stone at the top-right
corner inside the box, the floor between — with all three labels above
1 in one frame: `6` on the top edge, `6` on the receding edge and `3`
on the left vertical edge (orange lava/fire at the frame bottom parses
to orange=0, no dye family). Both selftest frames (430,109 B /
468,990 B) are the same scenes/cameras with the crosshair on NYB/the
centre and **no box at all**. The same default run re-proves the prior
legs green in one run: negative-quadrant (preview lime 2183, finished
lime 3856), mixed-sign (green 3358/4120), reversed (green 2990/4426),
diagonal (green 3737/3890), vertical (magenta 2009/2339),
retarget+starthide+skyhide (pink 3471 → start/sky 0 → green 2290, bar
`Point A`), finished+preview (light_blue 1957 + pink 5540), two-box
(light_blue 2633 + green 1467), preview pink 5873, near light_blue
2971, far-width mid 491 at 44.2 blocks vs far 1438 at 52.4 blocks
(> 1.5×), and the carried recipe crafted (3 gray wool / 1 iron ingot /
2 yellow wool consumed, grid empty). Logs and frames:
`../_shared/evidence/measurements/negativey/`
(`e2e-negativey-default.log`, `e2e-negativey-selftest.log`, `sdk-*.log`,
both negative-Y PNG pairs).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made for
11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.5, sha above); `fits … --build 11cd443…` exit 0 (`11cd443  made
for`). `BUILD_LOCAL` was unset for test/clippy/fmt and both e2e legs
(forwarded); it was set scoped to the `check`/`fits` steps only,
because the forwarded remote `check` lacks the wasm32 target (the
config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (see the slice report
for the counts).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink, finished light_blue/green/magenta, diagonal A→F all-lengths>1, reversed diagonal F→A, mixed-sign diagonal G→H, negative-quadrant NA→NB (negative X/Z centre), and now **the negative-Y diagonal NYA→NYB (negative Y centre [103.0, −58.5, 103.0], in the Overworld — the End's `min_y` is 0): preview cyan 1672 before any second click, finished cyan 3436 after clicking NYB**, `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, labels `6`/`3`/`6` seen in one finished frame, bar only `Point A: 100 -60 100` while aiming; `SELFTEST=1` counts both frames 0 on top of the prior legs re-proven in the same default run |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — world-minimum box (floor block at y=-64) preview + finished (evidence-only, 2026-12-11, SDK 11cd443)

Proves a diagonal measured box whose floor block sits on the Overworld
minimum in game: the deepest centre proven before was -58.5, five blocks
above `min_y` -64 (`dimension_type.rs:152`), so a section-index or clamp
slip at the world bottom was unproven. **No `src/` or package byte
changed**: `measurements.hmod` **34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
world-minimum leg first under `CONFIGURED=2`, not packaged; plus the
bounded pose retry on its preview capture, below).

**Seed derivation (re-derived from the current code at dispatch, before
playing).** `DrawBox::seed` (`src/runtime.rs:626-648`): FNV-1a over each
centre component's `to_bits().to_le_bytes()` and the lengths' bytes,
finished with Murmur3 `fmix64`; `LineColour::Random` indexes `Dye::ALL`
by `seed % 16` (`src/runtime.rs:436`; `ALL[5] = Lime`). Independent
recomputation (Python `struct` packing, from the constants in the code)
for WA (100,-63,100) → WB (105,-62,105): extent
[100,-63,100]..[106,-61,106], centre [103.0, -62.0, 103.0], lengths
[6,2,6], seed `0xb5c2416f37020175`, %16 = 5 → **LIME** — matching the
brief's prediction, and the measured dye was LIME, so no stop was
needed. The same recomputation reproduces the seven known pins
(finished box 1 `LIGHT_BLUE` `0x7568ec072295d0d3`, preview C `PINK`
`0xd0fe5a6217750e56`, box 2 `GREEN` `0xc6d2c04b71d248ed`, vertical
`MAGENTA` `0x64328555b2a271a2`, diagonal `GREEN`
`0x17d1c24e0897e06d`, negative-quadrant `LIME` `0xe248bc1521b3aa35`,
negative-Y `CYAN` `0x0589d641105d9149`) before it was trusted. Distance:
deltas (5,1,5) absolute, √51 ≈ 7.141, one-decimal `7.1`. Labels
`6`/`2`/`6`.

**Dimension.** Overworld, as the negative-Y slice measured: the End's
`min_y` is 0 at this pin (`dimension_type.rs:227`), so the y=-64 floor
belongs in the Overworld (-64 at :152). The seed/product being proven
are dimension-independent.

**Harness.** First leg under `CONFIGURED=2`, immediately after the
offscreen point-A click: enter the Overworld above the arena XZ, poll
the chunk column loaded, build the leg's **own arena** (`fill` stone
floor 94..111 at y=-64, air -63..-57 above; WA (100,-63,100), WB
(105,-62,105)) with read-backs proving WA, WB and the floor
(102,-64,102) all `minecraft:stone` — the read-back poll runs **after**
teleporting onto the built floor, because `ctl block` reports the
client's synced sections (the negative-Y slice's lesson). Sneak-clear
the interim End A, commit WA from the proven 1.5-south stand
(100.5,-63,101.5; bar `Point A: 100 -63 100` asserted); aim at WB's
centre **without clicking** from a due-south stand **on the floor
itself** (feet -63 on the y=-64 floor, eye ~-61.4 vs WB centre -61.5 —
looking north, the proven brown-free level aim; `looking-at` pos
`[105,-62,105]` from the single capture's `.block.pos`), read the bar
inside its 60-tick window (still only `Point A: 100 -63 100`) before
the screenshot, screenshot the preview; click WB from the proven
1.5-south stand (105.5,-63,106.5) to finish (bar `Distance: 7.1 blocks
(X: 5, Y: 1, Z: 5)` asserted), screenshot the finished box from the
proven level south stand translated to this box (102.5,-62,110.5)
aimed at the centre. Afterwards the box is sneak-cleared clicking WA,
WB/WA removed and point A restarted in the End, restoring the only-A
state the negative-Y leg expects — so this leg runs first and its
`SELFTEST` exit is its own verdict. (The negative-Y/negative/mixed/
reversed/diagonal/vertical leg comments now read
second/third/fourth/fifth/sixth/seventh accordingly.)

**One measured harness trap fixed**: the finished frame's held tape
put 1109 brown pixels in the counted band on the first capture (lime
was already the derived colour); both world-minimum captures carry
the bounded pose retry the negative-Y slice proved for its finished
frame (re-aim + short wait, ≤6 captures, final frame asserted with
unchanged thresholds; the preview's bar is read before its screenshot,
so the retries do not affect its 60-tick window). No assertion was
weakened.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim WB, no click): lime **1762**, every other saturated family 0 (brown 0); finished (clicked WB): lime **4486** (after 1 pose retry, brown then 0), every other saturated family 0; bars: clear `Measurement cleared`, commit `Point A: 100 -63 100`, aim `Point A: 100 -63 100`, click `Distance: 7.1 blocks (X: 5, Y: 1, Z: 5)`, restore `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview lime **0**, finished lime **0**, every other saturated family 0 in both frames |

Vision (all four PNGs opened with `read`; counts agree on every leg):
default preview (`box-worldmin-preview-default.png`, 453,457 B) shows
the dark Overworld cavity at the world bottom (chat lines name the
-63/-62 setblocks) with thin lime preview edges running back from the
WB stone, the crosshair on WB, and lime `6`/`6` labels with the `2` on
the right vertical edge; default finished
(`box-worldmin-finished-default.png`, 81,836 B) shows the whole lime
world-minimum AABB against the lava-lit cavity — with all three labels
above 1 in one frame: `6` on the top edge, `6` on the receding edge
and `2` on the left vertical edge (the orange lava parses to orange=0,
no dye family). Both selftest frames (429,565 B / 502,519 B) are the
same scenes/cameras with the crosshair on WB/the centre and **no box
at all**. The same default run re-proves the prior legs green in one
run: negative-Y (preview cyan 1688, finished cyan 2239), negative-
quadrant (preview lime 2282, finished lime 3627), mixed-sign (green
3358/4120), reversed (green 2990/4120), diagonal (green 3713/4210),
vertical (preview magenta 1742, finished magenta 2339),
retarget+starthide+skyhide (pink 2964 → start/sky 0 → green 2070, bar
`Point A`), finished+preview (light_blue 1957 + pink 5540), two-box
(light_blue 2633 + green 1338), preview pink 4972, near light_blue
2971, far-width mid 490 at 44.2 blocks vs far 1376 at 52.2 blocks
(> 1.5×), and the carried recipe crafted (3 gray wool / 1 iron ingot /
2 yellow wool consumed, grid empty). Logs and frames:
`../_shared/evidence/measurements/worldmin/`
(`e2e-worldmin-default.log`, `e2e-worldmin-selftest.log`, `sdk-*.log`,
both world-minimum PNG pairs).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit
0 (0.2.5, sha above); `fits … --build 11cd443…` exit 0 (`11cd443
made for`). `BUILD_LOCAL` was unset for test/clippy/fmt and both e2e
legs (forwarded); it was set scoped to the `check`/`fits` steps only,
because the forwarded remote `check` lacks the wasm32 target (the
config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (see the slice
report for the counts).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink, finished light_blue/green/magenta, diagonal A→F all-lengths>1, reversed diagonal F→A, mixed-sign diagonal G→H, negative-quadrant NA→NB (negative X/Z centre), negative-Y diagonal NYA→NYB (negative Y centre), and now **the world-minimum diagonal WA→WB (floor block on the Overworld `min_y` -64, centre [103.0, -62.0, 103.0]): preview lime 1762 before any second click, finished lime 4486 after clicking WB**, `Distance: 7.1 blocks (X: 5, Y: 1, Z: 5)`, labels `6`/`2`/`6` seen in one finished frame, bar only `Point A: 100 -63 100` while aiming; `SELFTEST=1` counts both frames 0 on top of the prior legs re-proven in the same default run |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — build-ceiling box (top block at y=319) preview + finished (evidence-only, 2026-12-11, SDK 11cd443)

Proves a diagonal measured box whose top block sits on the Overworld
build ceiling in game: the highest centre proven before was y=65.5, so
a section-index slip in the last section was unproven. **No `src/` or
package byte changed**: `measurements.hmod` **34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
build-ceiling leg first under `CONFIGURED=2`, not packaged; plus the
bounded pose retry on both ceiling captures).

**Ceiling source (re-derived from the pin at dispatch).** The Overworld
dimension facts are `min_y: -64, height: 384` (`dimension_type.rs:152-153`
in the pin checkout `ports/_shared/pins/horizon-11cd443`, the
`overworld` closure), so the highest block y is -64 + 384 - 1 = **319**.
The arena is therefore in the Overworld, not the End (End `min_y` 0,
height 256 at `dimension_type.rs:227` — the negative-Y slice's lesson).

**Seed derivation (re-derived from the current code at dispatch, before
playing).** `DrawBox::seed` (`src/runtime.rs:626-648`): FNV-1a over each
centre component's `to_bits().to_le_bytes()` and the lengths' bytes,
finished with Murmur3 `fmix64`; `LineColour::Random` indexes `Dye::ALL`
by `seed % 16` (`src/runtime.rs:436`; `ALL[13] = Green`). Independent
recomputation (Python `struct` packing, from the constants in the code)
for CA (100,317,100) → CB (105,319,105): extent
[100,317,100]..[106,320,106], centre [103.0, 318.5, 103.0], lengths
[6,3,6], seed `0xd74fd463f753d2dd`, %16 = 13 → **GREEN** — matching the
harness prediction, and the measured dye was GREEN, so no stop was
needed. The same recomputation reproduces the eight known pins
(finished box 1 `LIGHT_BLUE` `0x7568ec072295d0d3`, preview C `PINK`
`0xd0fe5a6217750e56`, box 2 `GREEN` `0xc6d2c04b71d248ed`, vertical
`MAGENTA` `0x64328555b2a271a2`, diagonal `GREEN`
`0x17d1c24e0897e06d`, negative-quadrant `LIME` `0xe248bc1521b3aa35`,
negative-Y `CYAN` `0x0589d641105d9149`, world-minimum `LIME`
`0xb5c2416f37020175`) before it was trusted. Distance: deltas (5,2,5)
absolute, √54 ≈ 7.348, one-decimal `7.3`. Labels `6`/`3`/`6`.

**Harness.** First leg under `CONFIGURED=2`, immediately after the
offscreen point-A click: enter the Overworld above the arena XZ, poll
the chunk column loaded, build the leg's **own platform** (`fill` stone
94..111 at y=315, air 316..319 above; CA (100,317,100), CB (105,319,105))
with read-backs proving CA, CB and the platform (102,315,102) all
`minecraft:stone` — the read-back poll runs **after** teleporting onto
the built platform, because `ctl block` reports the client's synced
sections (the world-minimum lesson). Sneak-clear the interim End A,
commit CA from a 1.5-south stand on the platform (100.5,316,101.5; bar
`Point A: 100 317 100` asserted); aim at CB's centre **without clicking**
from a level stone stand due south (stone at (105,317,109), tp
105.5,318,109.5 — looking north, the proven brown-free aim;
`looking-at` pos `[105,319,105]` from the single capture's `.block.pos`),
read the bar inside its 60-tick window (still only
`Point A: 100 317 100`) before the screenshot, screenshot the preview,
remove the stand stone; click CB from a stone stand due south
(105.5,318,106.5) against its south face to finish (bar
`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)` asserted), screenshot the
finished box from a south stand on a stone at (102,317,110) aimed at
the centre. Afterwards the box is sneak-cleared clicking CA, CB/CA
removed and point A restarted in the End, restoring the only-A state
the world-minimum leg expects — so this leg runs first and its
`SELFTEST` exit is its own verdict. (The world-minimum/negative-Y/
negative/mixed/reversed/diagonal/vertical leg comments now read
second/third/fourth/fifth/sixth/seventh/eighth accordingly.) Both
captures carry the bounded pose retry (re-aim + short wait, ≤6 captures,
final frame asserted with unchanged thresholds; the preview's bar is
read before its screenshot, so the retries cannot affect its 60-tick
window); both settled on the first capture (brown=0). No assertion was
weakened.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim CB, no click): green **3251**, every other saturated family 0 (brown 0); finished (clicked CB): green **5379**, every other saturated family 0 (brown 0); bars: clear `Measurement cleared`, commit `Point A: 100 317 100`, aim `Point A: 100 317 100`, click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, restore `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview green **0**, finished green **0**, every other saturated family 0 in both frames |

Vision (all four PNGs opened with `read`, counts agree on every leg —
the default pair re-counted with `count-colours.py` at respawn, the
selftest pair read from `e2e-guard` and copied into the ceiling dir
with the `-selftest` suffix): default preview
(`box-ceiling-preview-default.png`, 266,295 B, sha256 `67a7d586…a8a`)
shows the sky-blue Overworld above the y=315 platform with thin green
preview edges running back from the floating CB stone, the crosshair
on CB, a green `6` label on the top edge and the chat lines naming the
317/319 setblocks; default finished (`box-ceiling-finished-default.png`,
352,186 B, sha256 `cbea63b6…bc`) shows the whole green build-ceiling
AABB above the platform — CB's stone at the top-right corner inside
the box, CA's stone on the platform — with all three labels above 1
in one frame: `6` on the top-left edge, `6` on the top edge and `3`
on the left vertical edge. Both selftest frames (265,049 B, sha256
`bd60b602…a04feaf51dc0396`; 345,979 B, sha256 `1b9ddab3…266e493b`)
are the same scenes/cameras with the crosshair on CB/the centre and
**no box at all**. The same default run re-proves the prior legs green
in one run: world-minimum (preview lime 1788, finished lime 2574),
negative-Y (preview cyan 1686, finished cyan 1676), negative-quadrant
(preview lime 2253, finished lime 3627), mixed-sign (green 3358/4426),
reversed (green 2990/4120), diagonal (green 3590/3890), vertical
(preview magenta 2129, finished magenta 2339),
retarget+starthide+skyhide (pink 2995 → start/sky 0 → green 2070, bar
`Point A`), finished+preview (light_blue 1957 + pink 5540), two-box
(light_blue 2633 + green 1574), preview pink 4987, near light_blue
3008, far-width mid 472 at 44.1 blocks vs far 1309 at 52.2 blocks
(> 1.5×), and the carried recipe crafted (3 gray wool / 1 iron ingot /
2 yellow wool consumed, grid empty). Logs and frames:
`../_shared/evidence/measurements/ceiling/`
(`e2e-ceiling-default.log`, `e2e-ceiling-selftest.log`, `sdk-*.log`,
both build-ceiling PNG pairs).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.5, sha above); `fits … --build 11cd443…` exit 0 (`11cd443
made for`). `BUILD_LOCAL` was unset for test/clippy/fmt and both e2e
legs (forwarded); it was set scoped to the `check`/`fits` steps only,
because the forwarded remote `check` lacks the wasm32 target (the
config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=49 ok=49; the
pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely for this gate at respawn —
`RECIPE_SELFTEST=1` → `FAIL`/`EXIT:1`, correct layout crafted
`tape_measure x1`).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink, finished light_blue/green/magenta, diagonal A→F all-lengths>1, reversed diagonal F→A, mixed-sign diagonal G→H, negative-quadrant NA→NB (negative X/Z centre), negative-Y diagonal NYA→NYB (negative Y centre), world-minimum diagonal WA→WB (floor block on `min_y` -64), and now **the build-ceiling diagonal CA→CB (top block on the Overworld maximum y=319, centre [103.0, 318.5, 103.0], in the Overworld): preview green 3251 before any second click, finished green 5379 after clicking CB**, `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, labels `6`/`3`/`6` seen in one finished frame, bar only `Point A: 100 317 100` while aiming; `SELFTEST=1` counts both frames 0 on top of the prior legs re-proven in the same default run |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — large-magnitude centre diagonal (evidence-only, 2026-12-11, SDK 11cd443)

Proves a diagonal measured box centred near x/z 10000 in game: every
proven centre before sat within ~±110 of the origin, so
`DrawBox::seed` over a large-magnitude centre component (and client
section sync far from spawn) was unproven. **No `src/` or package byte
changed**: `measurements.hmod` **34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
faraway leg first under `CONFIGURED=2`, not packaged; plus the
PNG-variable collision fix below).

**Seed derivation (re-derived from the current code at dispatch, before
playing).** `DrawBox::seed` (`src/runtime.rs:626-648`): FNV-1a over each
centre component's `to_bits().to_le_bytes()` and the lengths' bytes,
finished with Murmur3 `fmix64`; `LineColour::Random` indexes
`Dye::ALL` by `seed % 16` (`src/runtime.rs:436`; `ALL[10] = Purple`).
Independent recomputation (Python `struct` packing, from the constants
in the code) for FA (10000,64,10000) → FB (10005,66,10005): extent
[10000,64,10000]..[10006,67,10006], centre [10003.0, 65.5, 10003.0],
lengths [6,3,6], seed `0xb8626a07ec595d4a`, %16 = 10 → **PURPLE** —
matching the brief's prediction, and the measured dye was PURPLE, so
no stop was needed. The same recomputation reproduces the nine known
pins (finished box 1 `LIGHT_BLUE` `0x7568ec072295d0d3`, preview C
`PINK` `0xd0fe5a6217750e56`, box 2 `GREEN` `0xc6d2c04b71d248ed`,
vertical `MAGENTA` `0x64328555b2a271a2`, diagonal `GREEN`
`0x17d1c24e0897e06d`, negative-quadrant `LIME` `0xe248bc1521b3aa35`,
negative-Y `CYAN` `0x0589d641105d9149`, world-minimum `LIME`
`0xb5c2416f37020175`, ceiling `GREEN` `0xd74fd463f753d2dd`) before it
was trusted. Distance: deltas (5,2,5) absolute, √54 ≈ 7.348469,
one-decimal `7.3`. Labels `6`/`3`/`6`.

**Harness.** First leg under `CONFIGURED=2`, immediately after the
offscreen point-A click: build the leg's **own End arena** at x/z 10000
(`fill` stone floor 9994..10011 at y=63, air 64..70 above; FA
(10000,64,10000), FB (10005,66,10005)) with read-backs proving FA, FB
and the floor (10002,63,10002) all `minecraft:stone` — the read-back
poll runs **after** teleporting onto the built floor, because
`ctl block` reports the client's synced sections.
Sneak-clear the interim End A, commit FA from the proven 1.5-south
stand (10000.5,64,10001.5; bar `Point A: 10000 64 10000` asserted);
aim at FB's centre **without clicking** from a level stone stand due
south (stone at (10005,64,10009), tp 10005.5,65,10009.5 — looking
north, the proven brown-free aim; `looking-at` pos `[10005,66,10005]`
from the single capture's `.block.pos`), read the bar inside its
60-tick window (still only `Point A: 10000 64 10000`) before the
screenshot, screenshot the preview, remove the stand stone; click FB
from the proven 1.5-south stand (10005.5,64,10006.5) to finish (bar
`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)` asserted), screenshot the
finished box from the proven level south stand translated to this box
(10002.5,66,10010.5) aimed at the centre. Afterwards the box is
sneak-cleared clicking FA, FB/FA removed and point A restarted in the
End, restoring the only-A state the build-ceiling leg expects — so
this leg runs first and its `SELFTEST` exit is its own verdict. (The
build-ceiling/world-minimum/negative-Y/negative/mixed/reversed/
diagonal/vertical leg comments now read
second/third/fourth/fifth/sixth/seventh/eighth/ninth accordingly.)
Both captures carry the bounded pose retry (re-aim + short wait, ≤6
captures, final frame asserted with unchanged thresholds; the
preview's bar is read before its screenshot, so the retries cannot
affect its 60-tick window); both settled on the first capture
(brown=0). No assertion was weakened.

**One measured harness trap fixed** (attempts kept in
`var/migration/faraway-attempt{1,2}/`): the leg's finished-PNG variable
was named `FAR_PNG` — the same name the far-width leg below uses for
its far screenshot — so that later screenshot overwrote this leg's
finished frame after its in-run counts were taken (attempt 1: in-run
purple 4347, copied PNG recounting as the far frame's light_blue;
attempt 2 identical). Renamed to `FARAWAY_PNG`/`FARAWAY_PREVIEW_PNG`;
the third attempt's copied frames recount exactly the logged counts.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim FB, no click): purple **2901**, every other saturated family 0 (brown 0); finished (clicked FB): purple **3984**, every other saturated family 0 (brown 0); bars: clear `Measurement cleared`, commit `Point A: 10000 64 10000`, aim `Point A: 10000 64 10000`, click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, restore `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview purple **0**, finished purple **0**, every other saturated family 0 in both frames |

Vision (all four PNGs opened with `read`, counts agree on every leg —
the default pair re-counted with `count-colours.py` reproducing the
log counts exactly, 2901/3984; the selftest pair re-counted 0/0):
default preview (`box-faraway-preview-default.png`, 717,406 B, sha256
`2e468d40…db3`) shows the End arena at x/z 10000 (chat lines name the
10000 teleports) with thin purple preview edges running back from the
FB stone, the crosshair on FB, purple `6` labels and the fading
`Point A: 10000 64 10000` bar; default finished
(`box-faraway-finished-default.png`, 838,047 B, sha256 `b0c0cfa7…9c0`)
shows the whole purple large-magnitude AABB from the south stand —
FB's stone at the top-right corner inside the box, FA's corner at the
left — with all three labels above 1 in one frame: `6` on the top
edge, `6` on the receding edge and `3` on the left vertical edge.
Both selftest frames (666,709 B / 827,159 B) are the same
scenes/cameras with the crosshair on FB/the centre and **no box at
all**. The same default run re-proves the prior legs green in one run:
build-ceiling (preview green 3251, finished green 5376), world-minimum
(lime 1788/2574), negative-Y (cyan 1683/2809), negative-quadrant (lime
2221/3939), mixed-sign (green 3358/3890), reversed (green 2990/4426),
diagonal (green 3737/3890), vertical (magenta 2246/2339),
retarget+starthide+skyhide (pink 2996 → start/sky 0 → green 2070, bar
`Point A`), finished+preview (light_blue 1957 + pink 5540), two-box
(light_blue 2633 + green 1338), preview pink 4987, near light_blue
2968, far-width mid 578 at 44.4 blocks vs far 1309 at 52.2 blocks
(> 1.5×), and the carried recipe crafted (3 gray wool / 1 iron ingot /
2 yellow wool consumed, grid empty). Logs and frames:
`../_shared/evidence/measurements/faraway/`
(`e2e-faraway-default.log`, `e2e-faraway-selftest.log`, `sdk-*.log`,
both faraway PNG pairs).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.5, sha above); `fits … --build 11cd443…` exit 0 (`11cd443 made
for`). `BUILD_LOCAL` was unset for test/clippy/fmt and both e2e legs
(forwarded); it was set scoped to the `check`/`fits` steps only,
because the forwarded remote `check` lacks the wasm32 target (the
config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (see the slice
report for the counts).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink, finished light_blue/green/magenta, diagonal A→F all-lengths>1, reversed diagonal F→A, mixed-sign diagonal G→H, negative-quadrant NA→NB (negative X/Z centre), negative-Y diagonal NYA→NYB (negative Y centre), world-minimum diagonal WA→WB (floor block on `min_y` -64), build-ceiling diagonal CA→CB (top block on the Overworld maximum y=319), and now **the large-magnitude diagonal FA→FB (centre [10003.0, 65.5, 10003.0] at x/z 10000 in the End): preview purple 2901 before any second click, finished purple 3984 after clicking FB**, `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, labels `6`/`3`/`6` seen in one finished frame, bar only `Point A: 10000 64 10000` while aiming; `SELFTEST=1` counts both frames 0 on top of the prior legs re-proven in the same default run |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — negative large-magnitude centre diagonal (evidence-only, 2026-12-11, SDK 11cd443)

Proves a diagonal measured box centred near x/z −10000 in game: the
positive far magnitude was proven (faraway slice), but `DrawBox::seed`
over a five-digit centre component with the sign bit set (the proven
negative centres were only −102) and client section sync at −10000
were not. **No `src/` or package byte changed**: `measurements.hmod`
**34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
negfaraway leg first under `CONFIGURED=2`, not packaged; plus the two
measured harness fixes below).

**Seed derivation (re-derived from the current code at dispatch, before
playing).** `DrawBox::seed` (`src/runtime.rs:626-648`): FNV-1a over each
centre component's `to_bits().to_le_bytes()` and the lengths' bytes,
finished with Murmur3 `fmix64`; `LineColour::Random` indexes
`Dye::ALL` by `seed % 16` (`src/runtime.rs:436`; `ALL[10] = Purple`).
Independent recomputation (Python `struct` packing, from the constants
in the code) reproduces all ten known pins (finished box 1 `LIGHT_BLUE`
`0x7568ec072295d0d3`, preview C `PINK` `0xd0fe5a6217750e56`, box 2
`GREEN` `0xc6d2c04b71d248ed`, vertical `MAGENTA` `0x64328555b2a271a2`,
diagonal `GREEN` `0x17d1c24e0897e06d`, negative-quadrant `LIME`
`0xe248bc1521b3aa35`, negative-Y `CYAN` `0x0589d641105d9149`,
world-minimum `LIME` `0xb5c2416f37020175`, ceiling `GREEN`
`0xd74fd463f753d2dd`, faraway `PURPLE` `0xb8626a07ec595d4a`) before it
was trusted. **One correction to the dispatch brief's arithmetic:**
the specified blocks NA (−10000,64,−10000) → NB (−10005,66,−10005)
give extent [−10005,64,−10005]..[−9999,67,−9999] (`box_extent`,
`src/runtime.rs:727-734`: min / max+1 per axis), i.e. centre
[**−10002.0**, 65.5, −10002.0] — not −10003.0 (that is the x/z mirror
of the proven +10003 centre, whose extent would be
[−10006..−10000]). Over the actual centre the recomputed seed is
`0x91a0489cf9809f5a`, %16 = 10 → **PURPLE**; the brief's stated centre
seed `0x349e412268285d6a` also reads %16 = 10 → PURPLE, so the dye
prediction is unchanged and the measured dye was PURPLE, so no stop
was needed. Distance: deltas (5,2,5) absolute, √54 ≈ 7.348469,
one-decimal `7.3`. Labels `6`/`3`/`6`.

**Harness.** First leg under `CONFIGURED=2`, immediately after the
offscreen point-A click: build the leg's **own End arena** at x/z
−10000 (`fill` stone floor −10011..−9994 at y=63, air 64..70 above;
NA (−10000,64,−10000), NB (−10005,66,−10005)) with read-backs proving
NA, NB and the floor (−10002,63,−10002) all `minecraft:stone` — the
read-back poll runs **after** teleporting onto the built floor,
because `ctl block` reports the client's synced sections.
Sneak-clear the interim End A, commit NA from the proven 1.5-south
stand (−9999.5,64,−9998.5; bar `Point A: -10000 64 -10000` asserted);
aim at NB's centre **without clicking** from a level stone stand due
south (stone at (−10005,64,−10001), tp −10004.5,65,−10000.5 — eye
~66.6 vs NB centre 66.5, looking north, the proven brown-free aim
transposed from the faraway leg; `looking-at` pos `[-10005,66,-10005]`
from the single capture's `.block.pos`), read the bar inside its
60-tick window (still only `Point A: -10000 64 -10000`) before the
screenshot, screenshot the preview, remove the stand stone; click NB
from the proven 1.5-south stand (−10004.5,64,−10003.5) to finish (bar
`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)` asserted), screenshot the
finished box from the proven level south stand relative to this box's
centre (−10002.5,66,−9994.5 aimed at [−10002.0, 65.5, −10002.0]).
Afterwards the box is sneak-cleared clicking NA, NB/NA removed and
point A restarted in the End, restoring the only-A state the
large-magnitude leg expects — so this leg runs first and its
`SELFTEST` exit is its own verdict. (The large-magnitude/build-ceiling/
world-minimum/negative-Y/negative/mixed/reversed/diagonal/vertical leg
comments now read second/third/fourth/fifth/sixth/seventh/eighth/ninth/
tenth accordingly.) Both captures carry the bounded pose retry
(re-aim + short wait, ≤6 captures, final frame asserted with unchanged
thresholds; the preview's bar is read before its screenshot, so the
retries cannot affect its 60-tick window). PNG variables are
`NEGFARAWAY_*` (never another leg's names — the faraway collision
lesson); the copied frames recount exactly the logged counts
(3101/3984 default, 0/0 selftest).

**Two measured harness traps fixed in the prior legs** (attempts kept
in `var/migration/negfaraway-attempt{1,2}/`; the negfaraway leg itself
was green on every attempt — preview purple 3423/3101, finished 3984,
every other saturated family 0): attempt 1 failed downstream at the
world-minimum finished frame (green=183 anti-alias fringe beside
lime=2748, brown=35; the frame shows the correct lime box) — that
capture's bounded pose retry now also fires on green ≥ 40; attempt 2
failed at the diagonal preview (brown=1097, green the derived 3737) —
that capture, previously single-shot since the reversed slice's level
stand, now carries the bounded pose retry too. No assertion was
weakened: every frame still asserts its dye ≥ 40 with every other
saturated family < 40 on the captured (final) frame.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim NB, no click): purple **3101**, every other saturated family 0 (brown 0); finished (clicked NB): purple **3984**, every other saturated family 0 (brown 0); bars: clear `Measurement cleared`, commit `Point A: -10000 64 -10000`, aim `Point A: -10000 64 -10000`, click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, restore `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview purple **0**, finished purple **0**, every other saturated family 0 in both frames |

Vision (all four PNGs opened with `read`, counts agree on every leg —
the copied frames re-counted with `count-colours.py` reproducing the
log counts exactly, 3101/3984 and 0/0): default preview
(`box-negfaraway-preview-default.png`, 738,235 B, sha256
`51712881…cabb`) shows the End arena at x/z −10000 (chat lines name
the −10000 teleports and the −10005 stand setblock) with thin purple
preview edges running back from the NB stone, the crosshair on NB, a
purple `6` label and the fading `Point A: -10000 64 -10000` bar;
default finished (`box-negfaraway-finished-default.png`, 858,809 B,
sha256 `3447489d…c165`) shows the whole purple negative
large-magnitude AABB from the south stand — NB's stone at the
top-left corner inside the box, NA's block at the near-right — with
all three labels above 1 in one frame: `6` on the top edge, `6` on
the receding edge and `3` on the left vertical edge at the chat-band
boundary, and the fading `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)` bar
behind the chat band. Both selftest frames (750,134 B / 870,233 B)
are the same scenes/cameras with the crosshair on NB/the centre and
**no box at all**. The same default run re-proves the prior legs green
in one run: faraway (preview purple 3251, finished purple 3627),
build-ceiling (green 3251/5525), world-minimum (lime 1779/3220,
brown 36 on the finished frame), negative-Y (cyan 1713/2062),
negative-quadrant (lime 2253/3984), mixed-sign (green 3358/4099),
reversed (green 2990/4120), diagonal (green 3641/3890), vertical
(magenta 2015/2339), retarget+starthide+skyhide (pink 2984 →
start/sky 0 → green 2070, bar `Point A`), finished+preview
(light_blue 1957 + pink 5540), two-box (light_blue 2633 + green 1338),
preview pink 5166, near light_blue 2968, far-width mid 491 at 44.1
blocks vs far 1378 at 52.2 blocks (> 1.5×), and the carried recipe
crafted (3 gray wool / 1 iron ingot / 2 yellow wool consumed, grid
empty). Logs and frames:
`../_shared/evidence/measurements/negfaraway/`
(`e2e-negfaraway-default.log`, `e2e-negfaraway-selftest.log`,
`sdk-*.log`, both negfaraway PNG pairs).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.5, sha above); `fits … --build 11cd443…` exit 0 (`11cd443 made
for`). `BUILD_LOCAL` was unset for test/clippy/fmt and both e2e legs
(forwarded); it was set scoped to the `check`/`fits` steps only,
because the forwarded remote `check` lacks the wasm32 target (the
config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (see the slice
report for the counts).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink, finished light_blue/green/magenta, diagonal A→F all-lengths>1, reversed diagonal F→A, mixed-sign diagonal G→H, negative-quadrant NA→NB (negative X/Z centre), negative-Y diagonal NYA→NYB (negative Y centre), world-minimum diagonal WA→WB (floor block on `min_y` -64), build-ceiling diagonal CA→CB (top block on the Overworld maximum y=319), large-magnitude diagonal FA→FB (centre [10003.0, 65.5, 10003.0] at x/z 10000), and now **the negative large-magnitude diagonal NA→NB (centre [−10002.0, 65.5, −10002.0] at x/z −10000 in the End): preview purple 3101 before any second click, finished purple 3984 after clicking NB**, `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, labels `6`/`3`/`6` seen in one finished frame, bar only `Point A: -10000 64 -10000` while aiming; `SELFTEST=1` counts both frames 0 on top of the prior legs re-proven in the same default run |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — all-three-components-negative centre diagonal (evidence-only, 2026-12-11, SDK 11cd443)

Proves a diagonal measured box whose centre has **all three components
negative at once** in game: every prior box had at most two negative
centre components (negative-quadrant [-102.0, 65.5, -102.0], negative-Y
[103.0, -58.5, 103.0], negative large-magnitude [-10002.0, 65.5,
-10002.0] at y=65.5), so `DrawBox::seed` over a centre with all three
`f64` sign bits set was the last unproven sign combination. **No `src/`
or package byte changed**: `measurements.hmod` **34,300 B**, sha256
`f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
allnegative leg first under `CONFIGURED=2`, not packaged).

**Seed derivation (re-derived from the current code at dispatch, before
playing).** `DrawBox::seed` (`src/runtime.rs:626-648`): FNV-1a over each
centre component's `to_bits().to_le_bytes()` (sign bit included) and the
lengths' bytes, finished with Murmur3 `fmix64`; `LineColour::Random`
indexes `Dye::ALL` by `seed % 16` (`src/runtime.rs:436`; `ALL[14] = Red`).
Independent recomputation (Python `struct` packing, from the constants
in the code; script `var/migration/allnegative-seed.py`) reproduces all
eleven known pins (finished box 1 LIGHT_BLUE `0x7568ec072295d0d3`,
preview C PINK `0xd0fe5a6217750e56`, box 2 GREEN
`0xc6d2c04b71d248ed`, vertical MAGENTA `0x64328555b2a271a2`, diagonal
GREEN `0x17d1c24e0897e06d`, negative-quadrant LIME
`0xe248bc1521b3aa35`, negative-Y CYAN `0x0589d641105d9149`, world-minimum
LIME `0xb5c2416f37020175`, ceiling GREEN `0xd74fd463f753d2dd`, faraway
PURPLE `0xb8626a07ec595d4a`, negfaraway PURPLE `0x91a0489cf9809f5a`)
before it was trusted. For YA (−100,−60,−100) → YB (−105,−58,−105):
extent [−105,−60,−105]..[−99,−57,−99] (`box_extent`,
`src/runtime.rs:727-734`: min / max+1 per axis), centre
[**−102.0, −58.5, −102.0**], lengths [6,3,6] — the brief's stated centre
is correct as derived from the extent. Seed `0xa6ba06446c7a1f2e`,
%16 = 14 → **RED**, matching the dispatch recomputation, so no stop was
needed (the stop condition was a measured dye differing from RED).
Distance: deltas (5,2,5) absolute, √54 ≈ 7.348469, one-decimal `7.3`.
Labels `6`/`3`/`6`.

**Harness.** First leg under `CONFIGURED=2`, immediately after the
offscreen point-A click: build the leg's **own Overworld arena** (the
End's `min_y` is 0, the negative-Y slice's lesson; `fill` stone floor
−111..−94 at y=−61, air −60..−54 above; YA (−100,−60,−100), YB
(−105,−58,−105)) with read-backs proving YA, YB and the floor
(−102,−61,−102) all `minecraft:stone` — the read-back poll runs **after**
teleporting onto the built floor, because `ctl block` reports the
client's synced sections. The arena is **sealed in a stone shell**
(walls at x/z −112 and −93, ceiling at y=−53, built with the arena):
attempt 1 (`var/migration/allnegative-attempt1/`) measured a lava lake
east of this XZ flowing into the unsealed cavity — brown=21860 in the
preview frame, 99% on its right side (pixel-region analysis), with red
already the derived 1688 preview / 4091 finished and every bar correct;
the shell dams the flow and its light, and no assertion was weakened.
Sneak-clear the interim End A, commit YA from the proven 1.5-south stand
(−99.5,−60,−98.5; bar `Point A: -100 -60 -100` asserted); aim at YB's
centre **without clicking** from a level stone stand due south (stone at
(−105,−60,−101), tp −104.5,−59,−100.5 — eye ~−57.4 vs YB centre −57.5,
looking north, the proven brown-free aim; `looking-at` pos
`[-105,-58,-105]` from the single capture's `.block.pos`), read the bar
inside its 60-tick window (still only `Point A: -100 -60 -100`) before
the screenshot, screenshot the preview, remove the stand stone; click
YB from the proven 1.5-south stand (−104.5,−60,−103.5) to finish (bar
`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)` asserted), screenshot the
finished box from the proven level south stand relative to this centre
(−102.5,−58,−94.5 aimed at [−102.0, −58.5, −102.0]). Afterwards the box
is sneak-cleared clicking YA, YB/YA removed and point A restarted in
the End, restoring the only-A state the negative large-magnitude leg
expects — so this leg runs first and its `SELFTEST` exit is its own
verdict. (The negative-large-magnitude/large-magnitude/build-ceiling/
world-minimum/negative-Y/negative/mixed/reversed/diagonal/vertical leg
comments now read second/third/fourth/fifth/sixth/seventh/eighth/ninth/
tenth/eleventh accordingly.) Both captures carry the bounded pose retry
(re-aim + short wait, ≤6 captures, final frame asserted with unchanged
thresholds; the preview's bar is read before its screenshot, so the
retries cannot affect its 60-tick window); both settled on the first
capture (brown=0). PNG variables are `ALLNEGATIVE_*` (never another
leg's names — the faraway collision lesson); the copied frames recount
exactly the logged counts (1909/1214 default, 0/0 selftest).

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim YB, no click): red **1909**, every other saturated family 0 (brown 0); finished (clicked YB): red **1214**, every other saturated family 0 (brown 0); bars: clear `Measurement cleared`, commit `Point A: -100 -60 -100`, aim `Point A: -100 -60 -100`, click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, restore `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview red **0**; finished red **0**; every other saturated family 0 in both frames |

Vision (all four PNGs opened with `read`; counts agree on every leg —
the copied frames re-counted with `count-colours.py` reproducing the
log counts exactly, 1909/1214 default and 0/0 selftest): default
preview (`box-allnegative-preview-default.png`, 124,835 B, sha256
`1680bce37bc4a2ea9e136cb3ff9d063b10c63dcc2ce414531db2e09fc51d1511`) shows
the dark sealed Overworld cavity (chat lines name the −100.5 teleports
and the −105 stand setblock) with thin red preview edges running back
from the crosshair on YB's stone and a red `6` label on the top edge;
default finished (`box-allnegative-finished-default.png`, 152,658 B,
sha256 `bc0e045a48121324e5b0e0f67386cf5238557ba67969ca3880f436c49c450ea9`)
shows the whole red all-negative AABB against the cavity — with all
three labels above 1 in one frame: `6` on the top edge, `6` on the
receding edge and `3` on the left vertical edge, and the fading
`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)` bar behind the chat band.
Both selftest frames (118,186 B `898c2c9e…59`; 143,969 B `583ac988…e92`)
are the same scenes/cameras with the crosshair on YB/the centre and
**no box at all**. The same default run re-proves the prior legs green
in one run: negfaraway (preview purple 2101, finished purple 3977),
faraway (purple 3251/3627), build-ceiling (green 3251/5326),
world-minimum (lime 1761/3462), negative-Y (cyan 1690/2546, brown 10 on
the finished frame), negative-quadrant (lime 2282/3627), mixed-sign
(green 3520/5167), reversed (green 2990/4120), diagonal (green
3737/3890), vertical (magenta 2009/2339), retarget+starthide+skyhide
(pink 3467 → start/sky 0 → green 2130, bar `Point A`),
finished+preview (light_blue 1957 + pink 5540), two-box (light_blue
2633 + green 1646), preview pink 4975, near light_blue 2968,
far-width mid 493 at 44.1 blocks vs far 1372 at 52.3 blocks (> 1.5×),
and the carried recipe crafted (3 gray wool / 1 iron ingot / 2 yellow
wool consumed, grid empty). Logs and frames:
`../_shared/evidence/measurements/allnegative/`
(`e2e-allnegative-default.log`, `e2e-allnegative-selftest.log`,
`sdk-*.log`, both allnegative PNG pairs). Attempt 1 log/frames:
`var/migration/allnegative-attempt1/`.

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made for
11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.5, sha above); `fits … --build 11cd443…` exit 0 (`11cd443  made
for`). `BUILD_LOCAL` was unset for test/clippy/fmt and both e2e legs
(forwarded); it was set scoped to the `check`/`fits` steps only,
because the forwarded remote `check` lacks the wasm32 target (the
config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (see the slice report
for the counts; the pre-existing empty
`repin-11cd443/e2e-recipe-selftest.log` was regenerated genuinely for
this gate — `RECIPE_SELFTEST=1` → `FAIL`/`EXIT:1`, correct layout
crafted `tape_measure x1`).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink, finished light_blue/green/magenta, diagonal A→F all-lengths>1, reversed diagonal F→A, mixed-sign diagonal G→H, negative-quadrant NA→NB (negative X/Z centre), negative-Y diagonal NYA→NYB (negative Y centre), world-minimum diagonal WA→WB, build-ceiling diagonal CA→CB, large-magnitude diagonal FA→FB, negative large-magnitude diagonal NA→NB, and now **the all-three-negative centre diagonal YA→YB (centre [−102.0, −58.5, −102.0], all three sign bits set, in the sealed Overworld arena): preview red 1909 before any second click, finished red 1214 after clicking YB**, `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, labels `6`/`3`/`6` seen in one finished frame, bar only `Point A: -100 -60 -100` while aiming; `SELFTEST=1` counts both frames 0 on top of the prior legs re-proven in the same default run |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — first box in the Nether (evidence-only, 2026-12-11, SDK 11cd443)

Proves the first measured box drawn in the **Nether** in game: every
prior box was End or Overworld, so client section sync and dimension
rendering for a measured box in `minecraft:the_nether` were unproven.
**No `src/` or package byte changed**: `measurements.hmod` **34,300 B**,
sha256 `f6265c814435e34206e0befb25f878676bf1c26a47e8f7dca7dcb78e57d359bf`,
version stays 0.2.5. Only the e2e harness changed (`tools/e2e.sh`,
nether leg first under `CONFIGURED=2`, not packaged).

**Seed derivation (re-derived from the current code at dispatch, before
playing).** `DrawBox::seed` (`src/runtime.rs:626-648`): FNV-1a over each
centre component's `to_bits().to_le_bytes()` and the lengths' bytes,
finished with Murmur3 `fmix64`; `LineColour::Random` indexes `Dye::ALL`
by `seed % 16` (`src/runtime.rs:436`; `ALL[9] = Cyan`). Independent
recomputation (Python `struct` packing, from the constants in the code;
script `var/migration/nether-seed.py`) reproduces all twelve known pins
(finished box 1 LIGHT_BLUE `0x7568ec072295d0d3`, preview C PINK
`0xd0fe5a6217750e56`, box 2 GREEN `0xc6d2c04b71d248ed`, vertical
MAGENTA `0x64328555b2a271a2`, diagonal GREEN `0x17d1c24e0897e06d`,
negative-quadrant LIME `0xe248bc1521b3aa35`, negative-Y CYAN
`0x0589d641105d9149`, world-minimum LIME `0xb5c2416f37020175`, ceiling
GREEN `0xd74fd463f753d2dd`, faraway PURPLE `0xb8626a07ec595d4a`,
negfaraway PURPLE `0x91a0489cf9809f5a`, allnegative RED
`0xa6ba06446c7a1f2e`) before it was trusted. For NA (−100,1,−100) → NB
(−105,3,−105): extent [−105,1,−105]..[−99,4,−99] (`box_extent`,
`src/runtime.rs:727-734`: min / max+1 per axis), centre
[**−102.0, 2.5, −102.0**], lengths [6,3,6] — the brief's stated centre
is correct as derived from the extent. Seed `0x80714ebd07703359`,
%16 = 9 → **CYAN**, matching the dispatch recomputation exactly, so no
stop was needed (the stop condition was a measured dye differing from
CYAN), and the measured dye was CYAN. Distance: deltas (5,2,5)
absolute, √54 ≈ 7.348469, one-decimal `7.3`. Labels `6`/`3`/`6`.

**Harness.** First leg under `CONFIGURED=2`, immediately after the
offscreen point-A click: enter the Nether with a bounded dimension
retry and **assert `ctl state` dimension `minecraft:the_nether`**
(logged after entry and again at the read-backs), poll the chunk
column loaded, build the leg's **own sealed arena** (`fill` stone floor
−111..−94 at y=0, air 1..7 above; stone shell: walls at x/z −112 and
−93 from y=0 to y=8, ceiling at y=8 — the allnegative shell transposed
+61 Y, sealing out Nether lava/fire), stones NA (−100,1,−100) and NB
(−105,3,−105), with read-backs proving NA, NB and the floor
(−102,0,−102) all `minecraft:stone` — the read-back poll runs **after**
teleporting onto the floor, because `ctl block` reports the client's
synced sections. Sneak-clear the interim End A, commit NA from the
proven 1.5-south stand (−99.5,1,−98.5; bar `Point A: -100 1 -100`
asserted); aim at NB's centre **without clicking** from a level stone
stand due south (stone at (−105,1,−101), tp −104.5,2,−100.5 — eye
~3.6 vs NB centre 3.5, looking north, the proven brown-free aim;
`looking-at` pos `[-105,3,-105]` from the single capture's
`.block.pos`), read the bar inside its 60-tick window (still only
`Point A: -100 1 -100`) before the screenshot, screenshot the preview,
remove the stand stone; click NB from the proven 1.5-south stand
(−104.5,1,−103.5) to finish (bar `Distance: 7.3 blocks (X: 5, Y: 2,
Z: 5)` asserted), screenshot the finished box from the proven level
south stand relative to this centre (−102.5,3,−94.5 aimed at
[−102.0, 2.5, −102.0]; the player's feet settle at y=1 on the floor,
`ctl state` dimension `minecraft:the_nether`). Afterwards the box is
sneak-cleared clicking NA, NB/NA removed and point A restarted in the
End, restoring the only-A state the allnegative leg expects — so this
leg runs first and its `SELFTEST` exit is its own verdict. (The
allnegative/negative-large-magnitude/large-magnitude/build-ceiling/
world-minimum/negative-Y/negative/mixed/reversed/diagonal/vertical leg
comments now read second/third/fourth/fifth/sixth/seventh/eighth/ninth/
tenth/eleventh/twelfth accordingly.) Both captures carry the bounded
pose retry (re-aim + short wait, ≤6 captures, final frame asserted with
unchanged thresholds; the preview's bar is read before its screenshot);
both settled on the first capture (brown=0). PNG variables are
`NETHER_*` (never another leg's names — the faraway collision lesson);
the copied frames recount exactly the logged counts (1304/1408 default,
0/0 selftest).

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim NB, no click): cyan **1304**, every other saturated family 0 (brown 0); finished (clicked NB): cyan **1408**, every other saturated family 0 (brown 0); bars: clear `Measurement cleared`, commit `Point A: -100 1 -100`, aim `Point A: -100 1 -100`, click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, restore `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview cyan **0**; finished cyan **0**; every other saturated family 0 in both frames |

Vision (all four PNGs opened with `read`, counts agree on every leg —
the copied frames re-counted with `count-colours.py` reproducing the
log counts exactly, 1304/1408 default and 0/0 selftest): default
preview (`box-nether-preview-default.png`, 383,031 B, sha256
`e35dccc7…c22`) shows the dark sealed Nether cavity (chat lines name
the −100.5 teleports and the −105 stand setblock) with thin cyan
preview edges running back from the crosshair on NB's stone and a cyan
`6` label on the top edge; default finished
(`box-nether-finished-default.png`, 456,903 B, sha256 `8509d64e…a608`)
shows the whole cyan Nether AABB against the cavity — with all three
labels above 1 in one frame: `6` on the top edge, `6` on the receding
edge and `3` on the left vertical edge (partly behind the chat overlay,
verified in a 2× crop of the frame), and the fading
`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)` bar behind the chat band.
Both selftest frames (378,785 B, sha256 `1425282f…0c2`; 473,605 B,
sha256 `6ab26416…ae7`) are the same scenes/cameras with the crosshair
on NB/the centre and **no box at all**. The same default run re-proves
the prior legs green in one run: allnegative (red 1761/1276),
negfaraway (purple 2108/3627), faraway (purple 3251/3627), build-ceiling
(green 3251/5334), world-minimum (lime 1784/2572), negative-Y (cyan
1684/2585), negative-quadrant (lime 2253/3627), mixed-sign (green
3358/5167), reversed (green 2990/4120), diagonal (green 3737/3890),
vertical (magenta 2009/2339), retarget+starthide+skyhide (pink 2960 →
start/sky 0 → green 2070, bar `Point A`), finished+preview (light_blue
1957 + pink 5540), two-box (light_blue 2633 + green 1338), preview pink
5147, near light_blue 2968, far-width mid 613 at 45.0 blocks vs far
1306 at 52.1 blocks (> 1.5×), and the carried recipe crafted (3 gray
wool / 1 iron ingot / 2 yellow wool consumed, grid empty). Logs and
frames: `../_shared/evidence/measurements/nether/`
(`e2e-nether-default.log`, `e2e-nether-selftest.log`, `sdk-*.log`,
both nether PNG pairs).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **46
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made for
11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.5, sha above); `fits … --build 11cd443…` exit 0 (`11cd443 made
for`). `BUILD_LOCAL` was unset for test/clippy/fmt and both e2e legs
(forwarded); it was set scoped to the `check`/`fits` steps only,
because the forwarded remote `check` lacks the wasm32 target (the
config slice's recorded reason), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=57, ok=57; the
pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely for this gate — `RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — preview pink, finished light_blue/green/magenta, diagonal A→F all-lengths>1, reversed diagonal F→A, mixed-sign diagonal G→H, negative-quadrant NA→NB, negative-Y diagonal NYA→NYB, world-minimum diagonal WA→WB, build-ceiling diagonal CA→CB, large-magnitude diagonal FA→FB, negative large-magnitude diagonal NA→NB, all-three-negative centre diagonal YA→YB, and now **the first Nether diagonal NA→NB (centre [−102.0, 2.5, −102.0] in `minecraft:the_nether`, dimension asserted from `ctl state`, sealed stone-shell arena at y=0..8): preview cyan 1304 before any second click, finished cyan 1408 after clicking NB**, `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, labels `6`/`3`/`6` seen in one finished frame, bar only `Point A: -100 1 -100` while aiming; `SELFTEST=1` counts both frames 0 on top of the prior legs re-proven in the same default run |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.5.

## Slice — dimension-change session reset (0.2.6, 2026-12-11, SDK 11cd443)

Proves in game that a dimension change resets the pending measurement
session — the nether slice's gap, where every leg sneak-cleared before
teleporting, so a stale cross-dimension session would have passed
unnoticed. The server readout reset held; the **client mirror did not**,
and that measured defect is fixed here, so the package bumps to **0.2.6**
(**35,065 B**, sha256
`8e0a0169117d768bd8bb65cdf522d7b4a448a23306f9709e564762316568a6a1`, was
0.2.5 34,300 B `f6265c81…57d359bf`). Only `tools/e2e.sh` (the dimreset
leg, not packaged), `src/lib.rs` (the fix) and the two version strings
changed.

**Stale-distance derivation (stated before playing).** The offscreen leg
commits only End A **(100,64,100)** in `minecraft:the_end`. Teleporting
to the Nether arena **without clearing** and clicking NA (−100,1,−100)
against a stale session would read deltas (200,63,200):
√(200²+63²+200²) = √83969 ≈ 289.774 → `Distance: 289.8 blocks (X: 200,
Y: 63, Z: 200)`. The expected fresh bar is `Point A: -100 1 -100`; the
harness asserts the stale string absent by name before the fresh one.
The NA→NB box is the nether slice's: centre [−102.0, 2.5, −102.0],
lengths [6,3,6], seed `0x80714ebd07703359` %16 = 9 → **CYAN** (recomputed
from `DrawBox::seed`, `src/runtime.rs:626-648`, reproducing all twelve
known pins; script `var/migration/nether-seed.py`, SEED_EXIT:0).

**Defect measured on attempt 1** (`var/migration/dimreset-attempt1/`:
log + both frames). The server bar was fresh — `Point A: -100 1 -100`,
no 289.8 — but the preview frame held **cyan 0** and the finished frame
**cyan 0 with magenta 617**: one magenta edge crossing the arena. Root
cause (`src/lib.rs` pre-fix, the dimension check at the old lines
349-352): on a dimension mismatch only the **server** session was
cleared; the client mirror session then received the same click and
*completed* the stale End A→NA measurement, so nothing previewed
NA→NB and the huge stale box (centre [0.5, 33.0, 0.5], lengths
[201,64,201]) drew in the Nether. Vision agreed: the attempt preview
shows the crosshair on NB's stone with no box at all; the finished
frame shows a single magenta line crossing the cavity.

**TDD fix.** The click application was extracted from `use_on` into
`State::apply_click` (`src/lib.rs`, both halves, dimension-scoped) with
the new unit test `a_click_in_another_dimension_starts_both_sessions_clean`
first: red against the extracted-but-unfixed code — 46 passed, 1 failed,
`boxes` centre `[0.5, 33.0, 0.5]` lengths `[201, 64, 201]` where
`[-102.0, 2.5, -102.0]` / `[6, 3, 6]` were expected
(`evidence/measurements/dimreset/sdk-test-red.log`, exit 101). The fix
is three lines: the dimension-change branch now also clears the client
mirror session before the click is mirrored. Green after: **47 passed**.

**Harness.** First leg under `CONFIGURED=2`, immediately after the
offscreen point-A click: enter the Nether with the bounded retry and
the dimension asserted from `ctl state` (after entry, at the read-backs
and again immediately before the NA click), build the nether slice's
own sealed arena (stone floor y=0, NA/NB set, stone shell), poll the
read-backs proving NA/NB/floor stone — and **sneak-clear nothing**.
Click NA from the proven stand (bar asserted fresh, stale string
asserted absent by name), aim NB without clicking from the proven
level stand (`looking-at` pos `[-105,3,-105]`), read the bar (still
only `Point A: -100 1 -100`), screenshot the preview, click NB
(`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`), screenshot the finished
box from the proven stand (−102.5,3,−94.5 at centre). Both captures
carry the bounded pose retry; both settled first capture (brown=0).
PNG variables are `DIMRESET_*`. Afterwards the finished box is
sneak-cleared in the Nether, NA/NB removed and point A restarted in
the End, restoring exactly the only-A state the nether leg (now
second) expects. (Downstream leg comments shifted by one ordinal:
nether second, allnegative third, …, vertical thirteenth.)

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements --rebuild` | `PASS` + `EXIT:0` | preview (aim NB, no click): cyan **1094**, every other saturated family 0 (brown 0); finished (clicked NB): cyan **1113**, every other saturated family 0 (brown 0); dimension asserted `minecraft:the_nether` at entry, read-backs, before the NA click and in the finished frame's `ctl state`; bars: NA fresh `Point A: -100 1 -100` (stale `Distance: 289.8 …` absent), aim only-A, click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, restore `Measurement cleared` then `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview cyan **0**, finished cyan **0**, every other saturated family 0 in both frames |

Vision (all four final PNGs opened with `read`; the copied frames
re-count exactly, 1094/1113 default and 0/0 selftest): default preview
(`box-dimreset-preview-default.png`, 385,697 B, sha256 `3cd2f0c6…9aa369d`)
shows thin cyan preview edges running back from the crosshair on NB's
stone with a cyan `6` label; default finished
(`box-dimreset-finished-default.png`, 451,632 B, sha256
`e40d80a8…b9b8`) shows the whole cyan Nether AABB — labels `6` on the
top edge, `6` on the receding edge and `3` on the left vertical edge at
the chat-band boundary — and the fading distance bar. Both selftest
frames are the same scenes/cameras with no box at all. The same default
run re-proves every prior leg green in one run: nether (cyan
1066/1113), allnegative (red 1761/1804), negfaraway (purple
2212/3627), faraway (purple 3251/3627), build-ceiling (green
3251/5348), world-minimum (lime 1770/2568), negative-Y (cyan
1682/3011), negative-quadrant (lime 2282/3627), mixed-sign (green
3358/4120), reversed (green 2990/4120), diagonal (green 3719/3890),
vertical (magenta 2009/2339), retarget+starthide+skyhide (pink 3030 →
start/sky 0 → green 2070, bar `Point A`), finished+preview (light_blue
1957 + pink 5563), two-box (light_blue 2633 + green 1338), preview pink
4987, near light_blue 2968, far-width mid 490 at 44.1 blocks vs far
1372 at 52.2 blocks (> 1.5×), and the carried recipe crafted (3 gray
wool / 1 iron ingot / 2 yellow wool consumed, grid empty). Logs and
frames: `../_shared/evidence/measurements/dimreset/`
(`e2e-dimreset-default.log`, `e2e-dimreset-selftest.log`, `sdk-*.log`,
both dimreset PNG pairs); attempt 1 in
`var/migration/dimreset-attempt1/`.

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **47
passed** (red log above for the TDD step); clippy `-D warnings` exit 0;
`cargo fmt --check` (both sources) exit 0; `cargo horizon-mod check`
exit 0 (198 items, made for 11cd443, native + wasm32 legs);
`check measurements.hmod` exit 0 (0.2.6, sha above); `fits …
--build 11cd443…` exit 0 (`11cd443  made for`); two package builds
byte-identical. `BUILD_LOCAL` was unset for test/clippy/fmt and both
e2e legs (forwarded); it was set scoped to the package
`build`/`check`/`fits` steps only, because the forwarded remote
`check` lacks the wasm32 target (the config slice's recorded reason),
with `HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`. One
launcher transient: the first `--rebuild` was refused with "A native
build or cache cleanup is running" while another agent held the shared
launcher cache; the immediate retry built and ran green (the failed
attempt's 21-line log was overwritten by the retry, this note is its
record).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (see the slice report
for the counts).

### Coverage

| Family | Status |
|---|---|
| Upstream draw config: RANDOM line/text colour per box | `tested` — … and now **the dimension-change reset: with only End A (100,64,100) committed and no clear, clicking NA in the Nether reads a fresh `Point A: -100 1 -100` (stale `Distance: 289.8 blocks (X: 200, Y: 63, Z: 200)` absent by name), preview cyan 1094 before any second click, finished cyan 1113 after clicking NB**, `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, labels `6`/`3`/`6`; `SELFTEST=1` counts both frames 0. The first attempt measured the port defect this fixes (server fresh, client stale: preview cyan 0, finished magenta 617) — TDD red unit test, then the client mirror clears with the server session |
| Dimension-change session reset (server + client mirror) | `tested` — this slice (0.2.6); `State::apply_click` unit test `a_click_in_another_dimension_starts_both_sessions_clean` |

**Changelog for 0.2.6** (for the publishing slice): "Fix the
dimension-change reset on the drawn-box half: the client mirror session
was not cleared when a click arrived in another dimension, so it
completed the stale cross-dimension measurement and drew that huge box
in the new dimension (measured in game: preview empty, a magenta edge
across the Nether arena). Both sessions now start clean on a dimension
change (`State::apply_click`); the action-bar reset already behaved
this way. In-game proof: clicking NA with only the End point committed
reads a fresh `Point A`, the NB preview and finished box draw CYAN."

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — finished boxes do not draw in a different dimension (0.2.7, 2026-12-11, SDK 11cd443)

Proves and fixes the dimreset slice's `## Next slice` gap: a *finished*
box from the old dimension drew between the teleport and the first
click in the new one, while upstream renders a box only in its own
dimension (`MeasurementBox.java:85-86`, `46-49`). The stale box
measured in game, so the package bumps to **0.2.7** (**35,767 B**,
sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`, was
0.2.6 35,065 B `8e0a0169…a6a1`; recomputed on disk this slice). Only
`src/lib.rs`, `tools/e2e.sh` (the dimbox sub-leg, not packaged) and the
version strings changed.

**Gate surface (grepped at the pin).** `ClientBoxes`
(`src/lib.rs:48-55`) now carries the dimension its mirrored clicks were
made in; `draws_in` (`src/lib.rs:62-63`) is the pure filter;
`submit_custom_geometry` (`src/lib.rs:245-281`) draws a player's boxes
only while `host.dimension()` equals the tag;
`State::apply_click` (`src/lib.rs:109-114`) retags the mirror on a
dimension change. No `blocked(<symbol>)`: `ConfigHost::dimension()`
exists at this call site.

**TDD red first.** `tests::a_finished_box_draws_only_in_its_own_dimension`
(`src/lib.rs:484`): a finished Nether box must draw in the Nether and
not in the End before any End click, then draw in the End after the
End click retags it. Red against the extracted-but-ungated
`draws_in`: **47 passed, 1 failed**, exit 101, panic "the finished
Nether box must not draw in the End before any click there"
(`evidence/measurements/dimbox/sdk-test-red.log`). Green after the
gate: **48 passed**.

**Stale derivation (stated before playing).** The same run's finished
Nether frame carries **cyan 1113** for the NA→NB box (centre
[−102.0, 2.5, −102.0]). Teleporting to the End at the same coordinates
(−102.5,3,−94.5, dimension asserted `minecraft:the_end`) and aiming at
the same centre before any click, an unchecked stale box would draw
that same geometry through the walls — cyan ≥ 40 by the campaign
threshold; the fixed port must read cyan **0** (every saturated family
< 40). The harness log line states both numbers before the capture.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 … run measurements` | `PASS` + `EXIT:0` | pre-click End frame (same coords, dimension `minecraft:the_end` asserted, **no click yet**): cyan **0**, every other saturated family 0; after clicking End A (100,64,100) — bar fresh `Point A: 100 64 100` — frame cyan **0** again; same run re-proves dimreset (preview cyan 1105, finished cyan 1113), nether (1233/1127) and every prior leg plus the carried recipe |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | dimreset preview/finished cyan **0**/0 and both dimbox End frames cyan **0**/0 (`FAIL: SELFTEST: the dimreset draw was skipped and no frame carried CYAN …`) |

Vision (all four final PNGs opened with `read`, recounts agree — cyan
0 in every frame): `box-dimbox-stale-default.png` (1,180,127 B, sha256
`0337c167…8d12fa5a`) shows the dark End void at the Nether box's
coordinates, crosshair centre-screen, chat showing the teleports to
−102.5,3,−94.5, and **no box at all**; `box-dimbox-after-default.png`
(1,227,099 B, `2abee2f4…3d8256cc`) is the same void after the End A
click, the fading `Point A: 100 64 100` bar above the chat band, still
no box. Both selftest frames (1,225,492 B / 1,225,905 B) are the same
scenes with neither box. Attempt frames are kept beside them
(`box-dimbox-*-attempt2.png`, cyan 0). Logs and frames:
`../_shared/evidence/measurements/dimbox/`
(`e2e-dimbox-default.log`, `e2e-dimbox-selftest.log`, `sdk-*.log`).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.7, sha above); `fits … --build 11cd443…` exit 0 (`11cd443  made
for`); two package builds, the checked sha matching the file on disk.
`BUILD_LOCAL` was unset for test/clippy/fmt and both e2e legs
(forwarded); it was set scoped to the package `build`/`check`/`fits`
steps only (local slot paths in `sdk-check.log`), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`. The
pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` → `FAIL` +
`EXIT:1`, correct layout crafted `tape_measure x1`, invoked from the
port dir as `bash tools/e2e.sh` with the launcher env exported through
a slot lease).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=61, ok=61).

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — this slice (0.2.7): finished Nether box cyan 1113 in the Nether, cyan **0** in the End at the same coords before any click and after the fresh `Point A: 100 64 100` click; `SELFTEST=1` every frame 0; unit test `a_finished_box_draws_only_in_its_own_dimension` (red first) |

**Changelog for 0.2.7** (for the publishing slice): "A finished
measurement box no longer draws in a different dimension between the
teleport and the first click there. The client boxes are tagged with
the dimension they were mirrored in and `submit_custom_geometry` only
draws them in that dimension (upstream renders a box only in its own
dimension); measured in game — the finished Nether box (cyan 1113 in
the Nether) reads cyan 0 in the End at the same coordinates before any
click, and stays gone after the fresh End point-A click."

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — unfinished preview does not draw in a different dimension (evidence-only, 2026-12-11, SDK 11cd443)

Proves the dimbox slice's `## Next slice` gap in game: an *unfinished*
preview (point A pending) does not draw in a different dimension.
**No `src/` or package byte changed**: `measurements.hmod` **0.2.7**,
**35,767 B**, sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`
(recomputed on disk before and after; two local package builds
reproduce it byte-identically). Only `tools/e2e.sh` (the dimpreview leg,
not packaged) changed. Version stays 0.2.7.

**Gate surface (from the dimbox fix, re-confirmed in code).**
`player_tick_post` on the client feeds `host.crosshair_target()` into
`Session::preview` every tick (`src/lib.rs:198-204`) in whatever
dimension the client is in, so the End aim below really does feed the
End stone at NB's coordinates into the pending preview;
`submit_custom_geometry` then returns before drawing unless
`draws_in(own, host.dimension())` (`src/lib.rs:281-283`, filter at
:62-63). The session is kept; only the draw is gated.

**Stale derivation (stated before playing).** The same-run Nether
preview control (only NA committed, aiming at NB without clicking) is
the identical CYAN box (centre [−102.0, 2.5, −102.0], lengths [6,3,6],
seed `0x80714ebd07703359`) the dimreset leg measured at cyan 1105 and
the nether leg at 1304 — expectation **cyan ≥ 40** for the control. In
the End, aiming at a stone at NB's exact coordinates from the same
stand shape, an unchecked stale preview would draw that identical
geometry (`ThroughWalls`) — **cyan ≥ 40** by the campaign threshold;
the fixed port must read cyan **0** (every saturated family < 40).
Both numbers are stated in the harness log line before the captures.

**Harness.** First leg under `CONFIGURED=2`, immediately after the
offscreen point-A click: enter the Nether (dimension asserted from
`ctl state` at entry, at the read-backs and before the NA click),
build the nether/dimreset sealed arena, click NA **only** (bar fresh
`Point A: -100 1 -100`, stale 289.8 absent by name), aim NB without
clicking from the proven stand (control frame; bar still only
`Point A: -100 1 -100`). Then — **no click, no clear** — teleport to
the End at the dimbox coords (−102.5,3,−94.5, dimension asserted
`minecraft:the_end`), build a small End platform (fill stone at y=0)
carrying a stone at NB's coords (−105,3,−105) and the proven stand
stone, read all three back as stone with the dimension asserted, aim
at the End NB stone **without clicking** from the stand stone
(`looking-at` pos `[-105,3,-105]` asserted from the single capture's
`.block.pos`, dimension asserted `minecraft:the_end` in the frame's
`ctl state`), and screenshot. Then click the End stone: bar must read
fresh `Point A: -105 3 -105`. Afterwards the fresh End A is
sneak-cleared (`Measurement cleared` asserted), point A (100,64,100)
is restarted in the End arena and the End platform removed,
restoring exactly the only-End-A state the dimension-reset leg
(second) expects. Both captures carry the bounded pose retry
(re-aim + short wait, ≤6 captures, final frame asserted with unchanged
thresholds): the End aim needed five retries in both legs (brown
664…1094 in the counted band from the held tape's bob pose; the final
frames settled at brown=0). PNG variables are `DIMPREVIEW_*`
(never another leg's names — the faraway collision lesson); the
copied frames recount exactly the logged counts (1089/0 default,
0/0 selftest).

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview control (Nether, aim NB, no click): cyan **1089**, every other saturated family 0 (brown 0); End aim (dimension `minecraft:the_end` asserted, stone at NB's coords read back, crosshair on it, no click): cyan **0**, every other saturated family 0; bars: NA fresh `Point A: -100 1 -100` (stale `Distance: 289.8 …` absent), aim only-A, End click fresh `Point A: -105 3 -105`, restore `Measurement cleared` then `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 …` | `FAIL` + `EXIT:1` | preview control cyan **0**; End aim cyan **0**, every other saturated family 0 in both frames (`FAIL: SELFTEST: the dimpreview draw was skipped and no frame carried CYAN …`) |

Vision (all four final PNGs opened with `read`, recounts agree — cyan
1089 in the control and 0 everywhere else): `box-dimpreview-preview-default.png`
(385,761 B, sha256 `88a15724…fab54a`) shows the dark sealed Nether
cavity with thin cyan preview edges running back from the crosshair
on NB's stone and a cyan `6` label, the tape in hand; `box-dimpreview-stale-default.png`
(778,883 B, `e883fc43…484e0d8d`) shows the End platform in the void
with the single stone at NB's coords centre-screen, crosshair on it,
chat naming the −105 setblock and the −102.5/−104.5 teleports — and
**no box at all**; both selftest frames (382,958 B / 788,210 B) are
the same scenes/cameras with neither box. The same default run
re-proves every prior leg green in one run: dimreset (preview cyan
1339, finished cyan 1147), dimbox (pre-click/after-click cyan 0/0),
nether (cyan 1212/1201), allnegative (red 1752/1804), negfaraway
(purple 2550/4059), faraway (purple 3251/3627), build-ceiling (green
3251/5372), world-minimum (lime 1784/2574), negative-Y (cyan
1675/3703), negative-quadrant (lime 2239/3984), mixed-sign (green
3358/4426), reversed (green 2990/4120), diagonal (green 3575/3890),
vertical (magenta 2009/2339), retarget+starthide+skyhide (pink 2987 →
start/sky 0 → green 2070, bar `Point A`), finished+preview
(light_blue 1957 + pink 5540), two-box (light_blue 2633 + green 1338),
preview pink 5166, near light_blue 2968, far-width mid 608 at 44.6
blocks vs far 1374 at 52.2 blocks (> 1.5×), and the carried recipe
crafted (3 gray wool / 1 iron ingot / 2 yellow wool consumed, grid
empty). Logs and frames: `../_shared/evidence/measurements/dimpreview/`
(`e2e-dimpreview-default.log`, `e2e-dimpreview-selftest.log`,
`sdk-*.log`, both dimpreview PNG pairs).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.7, sha above); `fits … --build 11cd443…` exit 0 (`11cd443 made
for`); two package builds, the built sha matching the file on disk.
`BUILD_LOCAL` was unset for test/clippy/fmt and both e2e legs
(forwarded); it was set scoped to the package `build`/`check`/`fits`
steps only (local slot paths in `sdk-check.log`), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`. The
pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` → `FAIL` +
`EXIT:1`, correct layout crafted `tape_measure x1`, invoked from the
port dir as `bash tools/e2e.sh` with the launcher env exported through
a slot lease; a first regen attempt with a wrong relative slot path
exited 127 without launching the game and was corrected).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=63, ok=63).

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — dimbox slice (0.2.7) |
| Unfinished preview drawn only in its own dimension — between teleport and first click | `tested` — this slice (evidence-only, 0.2.7 unchanged): Nether preview control cyan 1089 with only NA committed, End aim cyan **0** at the same coords (dimension asserted, End stone at NB's coords read back, crosshair on it, no click), then a fresh `Point A: -105 3 -105` on click; `SELFTEST=1` every frame 0. Unit coverage: `a_finished_box_draws_only_in_its_own_dimension` gates the same `draws_in` filter the preview passes through |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.7.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The preview gate is proven in the outbound direction (Nether preview →
End aim reads cyan 0), but not that the gate is draw-only: whether the
pending preview **returns** when the player teleports back to its own
dimension without any click in between has no in-game proof. Assertion
(evidence-only slice; no `src/` change expected): under `CONFIGURED=2`,
extend the dimpreview leg — click NA only in the Nether, aim NB
(preview control cyan ≥ 40), teleport to the End and aim at the End
stone at NB's coords (cyan 0, as this slice proves), then teleport
**back** to the Nether preview stand (−104.5,2,−100.5) with the
dimension asserted `minecraft:the_nether`, aim NB again **without
clicking** (`looking-at` pos `[-105,3,-105]`, bar still only
`Point A: -100 1 -100`): cyan must be ≥ 40 again (the session was kept,
only the draw was gated); then click NB in the Nether (`Distance: 7.3
blocks (X: 5, Y: 2, Z: 5)`) so the leg still restores the state the
dimreset leg expects. `SELFTEST=1` every frame 0 (`FAIL`/`EXIT:1`).
Logic tier. (Separately, the manifest description still says the
original "reports as text instead", superseded in 0.2.3 — left for
the publishing slice, as every slice since has recorded.)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — preview return trip: the cross-dimension gate is draw-only (evidence-only, 2026-12-12, SDK 11cd443)

Proves the dimpreview slice's `## Next slice` gap in game: an
*unfinished* preview that is gated out in another dimension **returns**
when the player teleports back to its own dimension with no click or
clear in between — the session is kept, only the draw is gated.
**No `src/` or package byte changed**: `measurements.hmod` **0.2.7**,
**35,767 B**, sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`
(recomputed on disk before and after; two local package builds
reproduce it byte-identically). Only `tools/e2e.sh` (the dimpreview
leg now includes the return frame, not packaged) changed. Version
stays 0.2.7.

**Gate surface (re-confirmed in code).** `player_tick_post` on the
client feeds `host.crosshair_target()` into `Session::preview` every
tick (`src/lib.rs:198-203`) in whatever dimension the client is in;
`submit_custom_geometry` returns before drawing unless
`draws_in(own, host.dimension())` (`src/lib.rs:281`, filter at :62-63).
Nothing in the teleport path clears the client or server session —
only a click in another dimension retags both (`State::apply_click`,
the 0.2.6 fix) — so this slice's leg contains no click between the
Nether preview, the End aim and the Nether return aim by design.

**Expected counts (stated before playing).** The CYAN box is centre
[−102.0, 2.5, −102.0], lengths [6,3,6], seed `0x80714ebd07703359`
(the dimreset/nether/dimpreview legs' box). Preview control: cyan
**≥ 40** (measured 1089 in the dimpreview slice; 1105/1304 in the
dimreset/nether legs). End aim at the same coords: cyan **0** if
gated, ≥ 40 of the identical `ThroughWalls` geometry if the stale
preview drew. Return aim from the identical stand: cyan **≥ 40**
again, comparable to the same-run control, if the session was kept;
0 if the round trip dropped it (a defect — stop, TDD fix, bump).
For the return action bar: the brief's literal expectation is the
still-only `Point A: -100 1 -100`, but the 60-tick action-bar overlay
(the hide slice's measured trap) has normally expired after the End
sojourn, so the harness asserts the bar is that string **or empty** —
never a `Distance:` (something committed) and never a fresh point
(the session restarted) — and the NB click below is the exact bar
proof (`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, not a fresh
`Point A`). The return bar did read empty in every run (attempts
1–3); that expiry is recorded here rather than softened silently.

**Harness.** The dimpreview leg (first `CONFIGURED=2` leg) gained the
return: after the End aim screenshot (pose retries unchanged), teleport
**back** to the Nether preview stand (−104.5,2,−100.5) with the
dimension asserted `minecraft:the_nether`, restore the proven stand
stone, aim NB **without clicking** (`looking-at` pos `[-105,3,-105]`
asserted, dimension asserted in the frame's `ctl state`), read the bar
as above, screenshot (`DIMPREVIEW_RETURN_PNG`, bounded pose retry),
remove the stand stone, then click NB from the proven 1.5-south stand
and assert `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`. Afterwards the
finished box is sneak-cleared clicking NA (`Measurement cleared`
asserted), point A (100,64,100) is restarted in the End
(`Point A: 100 64 100` asserted) and the End platform is removed —
exactly the only-End-A state the dimension-reset leg (second) expects,
where the prior restore sneak-cleared a fresh End A at NB's coords
instead. Both new-leg captures carry the bounded pose retry (End aim
needed four retries in the green run, brown 455…1094 → final 0;
thresholds unchanged).

**Two downstream transient attempts** (logs kept in
`var/migration/returntrip-attempt{1,2}/`; the dimpreview counts were
correct in both — 1118/0/2273 and 1020/0/1938 with `Distance: 7.3`
on the NB click): attempt 1 died at the negfaraway leg (`cannot click
block NA (negfaraway leg, first point)`, the `ctl interact` refused
after its teleport), attempt 2 at the allnegative leg (YA commit read
an empty bar). Neither is in this leg; no assertion was changed for
them. Attempt 3 ran the same harness green end to end.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` (attempt 3) | preview control (Nether, aim NB, no click): cyan **1052**, every other saturated family 0; End aim (dimension `minecraft:the_end` asserted, stone at NB's coords read back, crosshair on it, no click): cyan **0**, every other saturated family 0; return (dimension `minecraft:the_nether` asserted, aim NB, **no click since the control**, bar empty from the 60-tick expiry): cyan **2259** (≥ 40, comparable to the control), every other saturated family 0; NB click then reads `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; restore bars `Measurement cleared` → `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | preview control cyan **0**; End aim cyan **0**; return cyan **0**, every other saturated family 0 in all three frames (`FAIL: SELFTEST: the dimpreview draw was skipped and no frame carried CYAN …`) |

Vision (all six final PNGs opened with `read`, recounts with
`count-colours.py` reproduce the log counts exactly):
`box-dimpreview-preview-default.png` (386,373 B, sha256
`360cfc82…f68`) shows the dark sealed Nether cavity with thin cyan
preview edges running back from the crosshair on NB's stone and a
cyan `6` label; `box-dimpreview-stale-default.png` (796,470 B,
`dc029da6…d5a96bf8`) shows the End platform in the void, the single
stone at NB's coords centre-screen with the crosshair on it, and
**no box at all**; `box-dimpreview-return-default.png` (399,229 B,
`b47c4b13…494`) is the same Nether cavity/stand as the control with
the cyan preview edges and `6` label **back**, crosshair on NB, chat
naming the −104.5,2,−100.5 return teleports. All three selftest
frames (384,338 B / 931,057 B / 379,649 B) are the same scenes and
cameras with neither box. The same default run re-proves every prior
leg green in one run: dimreset (preview cyan 1012, finished cyan
1047), dimbox (pre-click/after-click cyan 0/0), nether (cyan
1266/1219), allnegative (red 1719/1789), negfaraway (purple
2231/3627), faraway (purple 3251/3627), build-ceiling (green
3251/5372), world-minimum (lime 1789/5955), negative-Y (cyan
1730/3578), negative-quadrant (lime 2239/3627), mixed-sign (green
3358/3930), reversed (green 2990/4120), diagonal (green 3611/3890),
vertical (magenta 2009/2339), retarget+starthide+skyhide (pink 2835 →
start/sky 0 → green 2070, bar `Point A`), finished+preview
(light_blue 1957 + pink 5540), two-box (light_blue 2633 + green
1338), preview pink 5180, near light_blue 2968, far-width mid 491 at
44.2 blocks vs far 1374 at 52.2 blocks (> 1.5×), and the carried
recipe crafted (3 gray wool / 1 iron ingot / 2 yellow wool consumed,
grid empty). Logs and frames:
`../_shared/evidence/measurements/returntrip/`
(`e2e-returntrip-default.log`, `e2e-returntrip-selftest.log`,
`sdk-*.log`, all three dimpreview PNG triples).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.7, sha above); `fits … --build 11cd443…` exit 0 (`11cd443 made
for`); two package builds, the built sha matching the file on disk.
`BUILD_LOCAL` was unset for test/clippy/fmt and both e2e legs
(forwarded); it was set scoped to the package `build`/`check`/`fits`
steps only (local slot paths in `sdk-check.log`/`sdk-fits.log`), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`. The
pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` → `FAIL` +
`EXIT:1`, correct layout crafted `tape_measure x1`, invoked from the
port dir as `bash tools/e2e.sh` with the launcher env exported through
a slot lease).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=65, ok=65).

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — dimbox slice (0.2.7) |
| Unfinished preview drawn only in its own dimension — between teleport and first click | `tested` — dimpreview slice (evidence-only, 0.2.7) |
| Unfinished preview **returns** on teleport back to its own dimension (gate is draw-only) | `tested` — this slice (evidence-only, 0.2.7 unchanged): Nether preview control cyan 1052 with only NA committed → End aim cyan **0** at the same coords (no click) → back in the Nether (dimension asserted, aim NB, still no click, bar empty from the 60-tick expiry, never Distance/fresh) cyan **2259** again → NB click reads `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; `SELFTEST=1` every frame 0. Unit coverage: `a_finished_box_draws_only_in_its_own_dimension` gates the same `draws_in` filter the preview passes through |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.7.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — finished box returns on teleport back: the gate is draw-only for finished boxes too (evidence-only, 2026-12-12, SDK 11cd443)

Proves the returntrip slice's `## Next slice` gap in game: a *finished*
box that is gated out in another dimension **returns** when the player
teleports back to its own dimension with no click or clear in between
— the session is kept, only the draw is gated, for finished boxes
exactly as for the unfinished preview. **No `src/` or package byte
changed**: `measurements.hmod` **0.2.7**, **35,767 B**, sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`
(recomputed on disk before and after; two local package builds
reproduce it byte-identically). Only `tools/e2e.sh` (the dimbox
sub-leg inside the dimreset leg, not packaged) changed. Version
stays 0.2.7.

**Gate surface (re-confirmed in code).** `submit_custom_geometry`
returns before drawing unless `draws_in(own, host.dimension())`
(`src/lib.rs:281`, filter at :62-63); nothing in the teleport path
clears the client or server session — only a click in another
dimension retags both (`State::apply_click`, the 0.2.6 fix) — so this
slice's leg contains no click between the finish, the End aim and
the Nether return aim by design.

**Expected counts (stated before playing).** The CYAN box is centre
[−102.0, 2.5, −102.0], lengths [6,3,6], seed `0x80714ebd07703359`
(the dimreset/nether/dimbox legs' box). Finished control: the
same-run dimreset finished frame from the identical stand
(−102.5,3,−94.5 aimed at the centre), asserted cyan **≥ 40** below
(measured 1047–1177 in prior runs). End aim at the same coords before
any click (dimbox's proven frame): cyan **0** if gated, ≥ 40 of the
identical `ThroughWalls` geometry if the stale box drew. Return aim
from the identical stand, still no click since the finish: cyan
**≥ 40** again, comparable to the same-run control, if the session
was kept; 0 if the round trip dropped it (a defect — stop, TDD fix,
bump). For the return action bar: the finish `Distance: 7.3 blocks
(X: 5, Y: 2, Z: 5)` or empty (the 60-tick overlay has normally
expired after the End sojourn) — never a fresh `Point A`, which
would mean the session restarted in between. The return bar did
read empty in the green run; that expiry is recorded here rather
than softened silently.

**Harness.** The dimbox sub-leg (inside the dimreset leg, second
`CONFIGURED=2` leg) gained the return between its End pre-click frame
and its End A click: after the End screenshot (one pose retry,
brown 1076 → final 0), teleport **back** to the Nether finished stand
(−102.5,3,−94.5) with the dimension asserted `minecraft:the_nether`,
aim the camera at the centre [−102.0, 2.5, −102.0] **without
clicking**, read the bar as above, screenshot (`DIMBOX_RETURN_PNG`,
bounded pose retry; none needed in the green run). Only then does
the dimbox End A click proceed (fresh `Point A: 100 64 100` asserted,
after-frame cyan 0) and the restore run exactly as before. The
return frame is parsed and asserted in both the default branch
(cyan ≥ 40, every other saturated family < 40) and the dimreset
leg's SELFTEST branch (cyan < 40).

**SELFTEST reachability (one harness guard).** A full `SELFTEST=1`
run exits at the dimpreview leg (first), so the dimreset leg's
SELFTEST branch — where this slice's return assertion lives — was
unreachable. `MEASUREMENTS_SKIP_DIMPREVIEW=1` (default off) skips
the dimpreview leg; the only-End-A state it restores is exactly the
offscreen leg's, so the dimreset leg runs unaffected, and the
selftest run below reaches the dimbox branch genuinely (every frame
0, `FAIL`/`EXIT:1`). Default runs are unchanged.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | dimreset finished control (clicked NB): cyan **1177**, every other saturated family 0; dimbox End pre-click (dimension `minecraft:the_end` asserted, **no click yet**): cyan **0**; dimbox return (dimension `minecraft:the_nether` asserted, same stand/aim, **no click since the finish**, bar empty from the 60-tick expiry): cyan **3141** (≥ 40 against the 1177 control), every other saturated family 0; then the End A click reads fresh `Point A: 100 64 100` and the after frame is cyan **0** again |
| inverted | `MEASUREMENTS_SKIP_DIMPREVIEW=1 SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | dimreset preview/finished cyan **0**/**0**; dimbox pre-click cyan **0**, return cyan **0**, after-click cyan **0**, every other saturated family < 40 in all five frames (`FAIL: SELFTEST: the dimreset draw was skipped and no frame carried CYAN …`) |

Vision (all eight PNGs opened with `read`, recounts with
`count-colours.py` reproduce the log counts exactly):
`box-dimreset-finished-default.png` (456,583 B, sha256
`2428e5eb…3330`) and `box-dimbox-return-default.png` (483,647 B,
`b63d6835…00c5`) both show the sealed Nether cavity with the thin
cyan AABB and its `6` labels around the crosshair at the centre —
the return frame is the finished box **back**, chat naming the
repeated −102.5,3,−94.5 teleports (round trip included);
`box-dimbox-stale-default.png` (1,196,131 B, `30f91437…cd37`) and
`box-dimbox-after-default.png` (1,184,465 B, `8ca5fc06…580eb8`)
show the dark End void at the same coords with **no box at all**
(the after frame's chat names the 100.5,64,101.5 End A click stand).
All four selftest frames (455,666 B / 1,169,660 B / 483,272 B /
1,197,594 B) are the same scenes/cameras with neither box. The same
default run re-proves every prior leg green in one run: dimpreview/
returntrip (preview cyan 1023 → End 0 → return 1803, NB click
`Distance: 7.3`), dimreset (preview cyan 1006), nether (cyan
1147/1193), allnegative (red 1668/1654), negfaraway (purple
2199/3982), faraway (purple 3251/3627), build-ceiling (green
3251/5372), world-minimum (lime 1765/2792), negative-Y (cyan
1676/3008), negative-quadrant (lime 2239/3627), mixed-sign (green
3358/4120), reversed (green 2990/4120), diagonal (green 3575/3890),
vertical (magenta preview/finished 2009/2339), retarget+start/sky
hide (pink 2684 → 0 → 0 → green 2070), finished+preview (light_blue
1957 + pink 5540), two-box (light_blue 2633 + green 1338), preview
pink 3476, near light_blue 2968, far-width mid 490 at 44.3 blocks
vs far 1375 at 52.2 blocks (> 1.5×), and the carried recipe crafted
(3 gray wool / 1 iron ingot / 2 yellow wool consumed, grid empty).
Logs and frames: `../_shared/evidence/measurements/finishedreturn/`
(`e2e-finishedreturn-{default,selftest}.log`, `sdk-*.log`, both
dimbox PNG quadruples including the dimreset finished control pair).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.7, sha above); `fits … --build 11cd443…` exit 0 (`11cd443 made
for`); two package builds, the built sha matching the file on disk.
`BUILD_LOCAL` was unset for test/clippy/fmt and both e2e legs
(forwarded); it was set scoped to the package `build`/`check`/`fits`
steps only (local slot paths in `sdk-check.log`/`sdk-fits.log`), with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`. The
pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` → `FAIL` +
`EXIT:1`, correct layout crafted `tape_measure x1`, invoked from the
port dir as `bash tools/e2e.sh` with the launcher env exported
through a slot lease).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=67, ok=67).

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — dimbox slice (0.2.7) |
| Unfinished preview drawn only in its own dimension — between teleport and first click | `tested` — dimpreview slice (evidence-only, 0.2.7) |
| Unfinished preview **returns** on teleport back to its own dimension (gate is draw-only) | `tested` — returntrip slice (evidence-only, 0.2.7) |
| Finished box **returns** on teleport back to its own dimension (gate is draw-only for finished boxes) | `tested` — this slice (evidence-only, 0.2.7 unchanged): dimreset finished control cyan 1177 → End pre-click cyan **0** at the same coords (no click) → back in the Nether (dimension asserted, same stand/aim, still no click, bar empty from the 60-tick expiry, never a fresh point) cyan **3141** again → End A click then reads fresh `Point A: 100 64 100`, after frame cyan **0**; `SELFTEST=1` every frame 0 (`FAIL`/`EXIT:1`, reached via `MEASUREMENTS_SKIP_DIMPREVIEW=1`). Unit coverage: `a_finished_box_draws_only_in_its_own_dimension` gates the same `draws_in` filter the return passes through |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.7.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — finished box does not return after the intervening End click: the counterfactual twin (evidence-only, 2026-12-12, SDK 11cd443)

Proves the finishedreturn slice's `## Next slice` gap in game: the
twin of its no-click return. After the dimbox End A click (the
0.2.6 click-time reset retags the mirror and clears the finished
Nether box), teleporting **back** to the identical Nether finished
stand and aiming **without clicking** reads cyan **exactly 0** —
there is nothing left to return. **No `src/` or package byte
changed**: `measurements.hmod` **0.2.7**, **35,767 B**, sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`
(recomputed on disk before and after; two local package builds
reproduce it byte-identically). Only `tools/e2e.sh` (the dimbox
sub-leg inside the dimreset leg, not packaged) changed. Version
stays 0.2.7.

**Expected counts (stated before playing, in the harness echo and
comments).** Finished control: the same-run dimreset finished frame
from the identical stand (−102.5,3,−94.5 aimed at the centre
[−102.0, 2.5, −102.0]), asserted cyan **≥ 40** (measured 1177 in the
final run; 1040–1177 across this slice's attempts). No-click return
(the finishedreturn twin, same run, before the End click): cyan
**≥ 40** comparable to the control — 2730 in the final run, and
finishedreturn's measured **3141** from this identical stand/aim.
Post-click twin return (after the End A click + after-frame, same
stand/aim, **no click on the return aim**): cyan **exactly 0**,
every other saturated family 0 too — a redraw here is a defect
(post-click return drawing again: TDD fix + bump). Post-click
return bar: the End `Point A: 100 64 100` or empty (60-tick expiry),
never the finish `Distance: 7.3 …`; it read empty in the final run.

**Harness.** The dimbox sub-leg gained the twin after its after-click
frame: teleport back to the Nether finished stand (−102.5,3,−94.5)
with the dimension asserted `minecraft:the_nether`, aim at the
centre [−102.0, 2.5, −102.0] without clicking (bar read as above),
screenshot `DIMBOX_TWIN_PNG` (bounded pose retry; none needed in the
final run), then restore exactly as dimbox did before (NA/NB removed
in the Nether with no tape click there). The twin frame is parsed
and asserted in both branches: the default branch requires cyan
exactly 0 (named defect message), the SELFTEST branch requires
every frame < 40. One unrelated harness hardening, measured this
slice: the mixed-sign **finished** frame had no pose retry and took
brown=1081 in a single capture (attempt 2, `var/migration/finishedtwin-attempt2/`);
it gained the preview's own bounded retry (re-aim + recapture, ≤6;
final frame asserted with unchanged thresholds).

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | dimreset finished control (clicked NB): cyan **1177**, every other saturated family 0; dimbox End pre-click (dimension `minecraft:the_end` asserted, no click yet): cyan **0**; dimbox no-click return (dimension `minecraft:the_nether` asserted, same stand/aim, no click since the finish, bar empty): cyan **2730** (≥ 40 against the 1177 control; finishedreturn measured 3141 from the identical stand); End A click then reads fresh `Point A: 100 64 100`, after frame cyan **0**; **post-click twin return** (dimension `minecraft:the_nether` asserted, identical stand/aim, no click on the return, bar empty): cyan **0 exactly**, every other saturated family 0 |
| inverted | `MEASUREMENTS_SKIP_DIMPREVIEW=1 SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | dimreset preview/finished cyan **0**/**0**; dimbox pre-click cyan **0**, no-click return cyan **0**, after-click cyan **0**, post-click twin cyan **0**, every other saturated family < 40 in all six frames (`FAIL: SELFTEST: the dimreset draw was skipped and no frame carried CYAN …`) |

Vision (read with `read`; parsed counts agree on every frame read):
the twin default frame (`box-dimbox-twin-default.png`, 470,418 B,
sha256 `bfa9fa05…e73f`) shows the sealed Nether cavity with the
crosshair at the centre and **no box at all**, its chat naming the
repeated −102.5,3,−94.5 teleports with the 100.5,64,101.5 End click
stand in between; the no-click return default frame (478,588 B,
`002cc79e…277`) is the same stand/cavity with the thin cyan AABB and
its `6`/`3` labels back around the crosshair; the End pre-click
frame (1,167,788 B, `e9b7efb2…bd1`) shows the dark End void at the
same coords, no box; the twin selftest frame (474,739 B,
`2190d0ff…136`) is the same Nether cavity with neither box. The
same default run re-proves every prior leg green in one run:
dimpreview/returntrip (preview cyan 1140 → End 0 → return 1657, NB
click `Distance: 7.3`), dimreset preview (1006), nether (1023/1186),
allnegative (red 1727/1801), negfaraway (purple 2173/3627),
faraway (purple 3251/3627), build-ceiling (green 3251/5372),
world-minimum (lime 1774/2574), negative-Y (cyan 1678/3070),
negative-quadrant (lime 2239/3627), mixed-sign (green 3358/3851),
reversed (green 2990/4120), diagonal (green 3575/3890), vertical
(magenta 2009/2339), retarget+start/sky hide (pink 2691 → 0 → 0 →
green 2070), finished+preview (light_blue 1957 + pink 5540), two-box
(light_blue 2633 + green 1338), preview pink 4332, near light_blue
2968, far-width mid 561 at 44.3 blocks vs far 1305 at 52.1 blocks
(> 1.5×), and the carried recipe crafted (3/1/2 consumed, grid
empty). Logs and frames:
`../_shared/evidence/measurements/finishedtwin/`
(`e2e-finishedtwin-{default,selftest}.log`, `sdk-*.log`, both dimbox
PNG sets including the dimreset finished/twin pairs). Discarded
attempts (each already read twin cyan 0 at the dimbox sub-leg before
a later unrelated flake) are kept in
`var/migration/finishedtwin-attempt{1..5}/`: negative-Y brown pose
(56 after 6 retries), mixed-sign finished brown (1081; retry added,
above), a PASS whose PNGs the selftest run overwrote, a negfaraway
click refusal, and a crafting-grid timing flake.

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.7, sha above); `fits … --build 11cd443…` exit 0 (`11cd443 made
for`); two package builds, byte-identical to the file on disk.
`BUILD_LOCAL` was unset for test/clippy/fmt and both e2e legs
(forwarded); it was set scoped to the package `build`/`check`/`fits`
steps only, with `HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.
The pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` → `FAIL` +
`EXIT:1`, correct layout crafted `tape_measure x1`).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=69, ok=69).

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — dimbox slice (0.2.7) |
| Unfinished preview drawn only in its own dimension — between teleport and first click | `tested` — dimpreview slice (evidence-only, 0.2.7) |
| Unfinished preview **returns** on teleport back to its own dimension (gate is draw-only) | `tested` — returntrip slice (evidence-only, 0.2.7) |
| Finished box **returns** on teleport back to its own dimension (gate is draw-only for finished boxes) | `tested` — finishedreturn slice (evidence-only, 0.2.7): no-click return cyan 3141 from the identical stand |
| Finished box does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — this slice (evidence-only, 0.2.7 unchanged): same-run control cyan 1177 → no-click return cyan 2730 → End A click reads fresh `Point A: 100 64 100`, after frame cyan 0 → post-click return to the identical stand (dimension asserted, no click on the return aim, bar empty) cyan **0 exactly**, every other saturated family 0; contrast finishedreturn's 3141 no-click return from the identical stand; `SELFTEST=1` every frame 0 (`FAIL`/`EXIT:1`, reached via `MEASUREMENTS_SKIP_DIMPREVIEW=1`) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.7.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The finished-box dimension story is now complete in both directions
(draw-gated return with no click, no return after the intervening
click), but the **unfinished preview's counterfactual twin** is
unproven: the dimpreview leg proves the preview returns after a
no-click End sojourn (returntrip), yet nothing proves it stays gone
once an intervening click in the other dimension has retagged the
session. Assertion (evidence-only; no `src/` change expected):
extend the dimpreview leg under `CONFIGURED=2`, after its End aim
frame (cyan 0) — click the End stone at NB's coords for a fresh
`Point A: -105 3 -105` in the End, then teleport **back** to the
Nether preview stand (−104.5,2,−100.5, dimension asserted
`minecraft:the_nether`), aim at NB (−105,3,−105) **without
clicking**: cyan must be **0** (the End click retagged the mirror
and cleared the unfinished Nether preview; contrast returntrip's
no-click preview return, cyan 1657–2038 from the identical stand) —
then restore exactly as dimpreview does today (the NB click in the
Nether is replaced by the restore path that clears/starts fresh;
state the restore explicitly in the harness). `SELFTEST=1` every
frame 0 (`FAIL`/`EXIT:1`). Logic tier.
(Separately, the manifest description still says the original
"reports as text instead", superseded in 0.2.3 — left for the
publishing slice, as every slice since has recorded.)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — unfinished preview does not return after the intervening End click: the preview counterfactual twin (evidence-only, 2026-12-12, SDK 11cd443)

Proves the finishedtwin slice's `## Next slice` gap in game: the twin
of the returntrip slice's no-click preview return. After clicking
the End stone at NB's coordinates (fresh `Point A: -105 3 -105` in
the End — the click-time dimension reset retags/clears both halves),
teleporting back to the identical Nether preview stand
(-104.5,2,-100.5, dimension asserted `minecraft:the_nether`) and
aiming at NB **without clicking** reads cyan **exactly 0** — the
unfinished Nether preview has nothing left to return. **No `src/`
or package byte changed**: `measurements.hmod` **0.2.7**, **35,767 B**,
sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`
(recomputed on disk before and after; two local package builds
reproduce it byte-identically). Only `tools/e2e.sh` (the dimpreview
leg, not packaged) changed. Version stays 0.2.7.

**Expected counts (stated before playing, in the harness echo and
comments).** Preview control (same run, only NA committed in the
Nether, aim NB): cyan **≥ 40** — measured 1118 (1105–1304 in prior
runs). End aim at NB's coords (no click): cyan **0**. No-click
returntrip return (same stand, no click/clear since the control):
cyan **≥ 40**, returntrip-slice range **1657–2038** from this
identical stand — 1645 in this run. **Post-click twin return**
(after a fresh unfinished NA in the Nether and the intervening End
click at NB's coords, same stand/aim, **no click on the return
aim**): cyan **exactly 0**, every other saturated family **0** too
(brown < 40 pose threshold as in every frame; measured brown=0) —
a redraw here is a defect, asserted by name
(`PREVIEW REDREW AFTER THE INTERVENING CLICK`). Bars: NA fresh
`Point A: -100 1 -100`; preview aim still only that; return aim
that or empty (60-tick expiry; read empty); NB click
`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; fresh NA again
`Point A: -100 1 -100`; End click fresh `Point A: -105 3 -105`;
twin aim `Point A: -105 3 -105` (read) or empty — never a
`Distance:`.

**Harness.** The dimpreview leg gained the twin in its second
unfinished cycle, after the returntrip frame and its NB
`Distance:` click (so the returntrip/no-click proof and its exact
continuity bar are unchanged in the same run): click NA again in
the Nether for a fresh unfinished measurement (bar asserted),
teleport to the End (dimension asserted, End stone at NB's coords
read back as stone), click it from the proven 1.5-south NB stand
(fresh `Point A: -105 3 -105` asserted), teleport back to the
Nether preview stand (-104.5,2,-100.5, dimension asserted), restore
the stand stone, aim NB without clicking (looking-at
`[-105,3,-105]` asserted), screenshot `DIMPREVIEW_TWIN_PNG`
(bounded pose retry; none needed in the green run — first capture
settled at brown=0), then remove the stand stone. The twin frame
is parsed and asserted in both branches: default requires cyan
exactly 0 and every other saturated family exactly 0 (brown < 40),
SELFTEST requires every frame < 40. Restore is explicit and
replaces the old finished-box sneak-clear: teleport to the End NB
stand, sneak-click the End NB stone to pop the fresh End A
(`Measurement cleared` asserted), restart point A (100,64,100) in
the End arena (`cli_click`, asserted), remove the End platform —
exactly the only-End-A state the dimension-reset leg expects. No
NB click follows the twin frame; the restore path above replaces
it (stated in the harness echo/comment).

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview control (Nether, aim NB, no click): cyan **1118**, every other saturated family 0; End aim (dimension `minecraft:the_end` asserted, stone at NB's coords read back, crosshair on it, no click): cyan **0**; no-click returntrip return (dimension `minecraft:the_nether` asserted, same stand/aim, no click since the control, bar empty): cyan **1645**, every other saturated family 0; NB click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; fresh NA `Point A: -100 1 -100`; End click fresh `Point A: -105 3 -105` (stone read back before it); **post-click twin return** (dimension `minecraft:the_nether` asserted, identical stand, crosshair on NB, **no click on the return aim**, bar `Point A: -105 3 -105`): cyan **0 exactly**, every other saturated family 0, brown 0; restore bars `Measurement cleared` → `Point A: 100 64 100` |
| inverted | `SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | preview control cyan **0**; End aim cyan **0**; no-click return cyan **0**; post-click twin cyan **0**, every other saturated family < 40 in all four frames (`FAIL: SELFTEST: the dimpreview draw was skipped and no frame carried CYAN …`) |
| inverted (guard) | `MEASUREMENTS_SKIP_DIMPREVIEW=1 SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | dimpreview skipped (precondition identical: only End A (100,64,100) committed, exactly the state the offscreen leg leaves and the dimreset leg expects); dimreset/dimbox frames all cyan 0 (`FAIL: SELFTEST: the dimreset draw was skipped …`) — the finishedtwin guard precedent, reaching the second leg's branch |

Vision (all eight PNGs opened with `read`, recounts with
`count-colours.py` reproduce the log counts exactly):
`box-dimpreview-preview-default.png` (386,279 B, sha256
`d22a73d1…888`) shows the dark sealed Nether cavity with thin cyan
preview edges and a cyan `6` label around the crosshair on NB;
`box-dimpreview-stale-default.png` (931,801 B, `6c0ebf2a…a57a`)
shows the End platform in the void, the single stone at NB's
coords centre-screen with the crosshair on it, no box;
`box-dimpreview-return-default.png` (382,657 B, `454801db…def`)
is the same Nether cavity/stand with the cyan preview and `6`
label back; `box-dimpreview-twin-default.png` (382,403 B,
`a9cb2ed1…732a`) is the same cavity/stand with the crosshair on
NB's stone and **no box at all** — its chat names the -99.5 NA
stand, the -102.5 End entry and the -104.5,1,-103.5 End NB click
stand between the returns. All four selftest frames are the same
scenes/cameras with neither box. The same default run re-proves
every prior leg green in one run: dimreset (preview cyan 1030,
finished cyan 1188), dimbox (pre-click 0, no-click return 3095,
after-click 0, post-click twin 0), nether (cyan 1034/1524),
allnegative (red), negfaraway/faraway (purple), build-ceiling
(green), world-minimum (lime), negative-Y (cyan),
negative-quadrant (lime), mixed-sign/reversed/diagonal (green),
vertical (magenta), retarget+start/sky hide, finished+preview,
two-box, preview pink, near light_blue, far-width, and the carried
recipe crafted (3/1/2 consumed, grid empty). Logs and frames:
`../_shared/evidence/measurements/previewtwin/`
(`e2e-previewtwin-{default,selftest,skip-selftest}.log`, `sdk-*.log`,
both dimpreview PNG quadruples).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit
0 (0.2.7, sha above); `fits … --build 11cd443…` exit 0
(`11cd443 made for`); two package builds, byte-identical to the
file on disk. `BUILD_LOCAL` was unset for test/clippy/fmt and all
three e2e legs (forwarded); it was set scoped to the package
`build`/`check`/`fits` steps only, with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`. The
pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=72, ok=72).

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — dimbox slice (0.2.7) |
| Unfinished preview drawn only in its own dimension — between teleport and first click | `tested` — dimpreview slice (evidence-only, 0.2.7) |
| Unfinished preview **returns** on teleport back to its own dimension (gate is draw-only) | `tested` — returntrip slice (evidence-only, 0.2.7) |
| Finished box **returns** on teleport back to its own dimension (gate is draw-only for finished boxes) | `tested` — finishedreturn slice (evidence-only, 0.2.7) |
| Finished box does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — finishedtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — this slice (evidence-only, 0.2.7 unchanged): same-run preview control cyan 1118 → End aim cyan 0 (no click) → no-click returntrip return cyan 1645 from the identical stand → fresh unfinished NA, End click at NB's coords reads fresh `Point A: -105 3 -105` → post-click return (dimension asserted, identical stand, crosshair on NB, no click on the return aim, bar `Point A: -105 3 -105`) cyan **0 exactly**, every other saturated family 0; contrast returntrip's 1657–2038 no-click return from this stand; `SELFTEST=1` every frame 0 (`FAIL`/`EXIT:1`), plus the `MEASUREMENTS_SKIP_DIMPREVIEW=1` guard selftest reaching the dimreset/dimbox branch (`FAIL`/`EXIT:1`, precondition identical) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.7.

## Next slice

The unfinished-preview twin is proven at NB's own coordinates, but
that geometry is partly overdetermined: the fresh End A sits at
exactly the block the Nether return aim targets, so a zero-length
prospective box would also read cyan 0 there. Assertion
(evidence-only; no `src/` change expected): extend the dimpreview
leg under `CONFIGURED=2` with a distinct-coords twin — after the
End aim frame, place/read back an End stone at **NA's** coords
(-100,1,-100), click it in the End for a fresh
`Point A: -100 1 -100`, aim at the End NB stone (-105,3,-105)
**without clicking** (in-End preview control: the identical cyan
NA→NB box, cyan ≥ 40, now legitimately drawn in the End), then
teleport back to the Nether preview stand (-104.5,2,-100.5,
dimension asserted `minecraft:the_nether`) and aim NB
**without clicking**: cyan must be **0** (the mirror is tagged to
the End, and A≠NB here, so zero-length cannot explain it) —
contrast the same-run preview control cyan ≥ 40 and this slice's
1645 no-click returntrip return from the identical stand; then
restore explicitly (sneak-clear the fresh End A where it stands,
restart `Point A: 100 64 100`, remove the End platform).
`SELFTEST=1` every frame 0 in the End control / Nether twin pair
(`FAIL`/`EXIT:1`). Logic tier. (Separately, the manifest
description still says the original "reports as text instead",
superseded in 0.2.3 — left for the publishing slice, as every
slice since has recorded.)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — unfinished preview does not return after an intervening click at distinct coordinates: the distinct-coords twin (evidence-only, 2026-12-12, SDK 11cd443)

Proves the previewtwin slice's `## Next slice` gap in game: the
post-click twin at **distinct coordinates**, removing the
zero-length overdetermination of the previewtwin frame (where the
fresh End A sat at exactly NB's coords, so a zero-length
prospective box would also read cyan 0). After clicking an End
stone at **NA's** coords (−100,1,−100) — fresh
`Point A: -100 1 -100` in the End — aiming at the End NB stone
(−105,3,−105) without clicking reads **cyan 1652** (the identical
CYAN box, centre [−102.0, 2.5, −102.0], lengths [6,3,6], now
legitimately drawn in the End), and teleporting back to the
identical Nether preview stand (−104.5,2,−100.5, dimension asserted
`minecraft:the_nether`) and aiming NB without clicking reads cyan
**exactly 0** — with A≠NB (deltas 5,2,5), so zero-length cannot
explain it. **No `src/` or package byte changed**:
`measurements.hmod` **0.2.7**, **35,767 B**, sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`
(recomputed on disk before and after; two local package builds
reproduce it byte-identically). Only `tools/e2e.sh` (the dimpreview
leg's new third cycle, plus the negative-Y pose-retry hardening
below; neither is packaged) changed. Version stays 0.2.7.

**Expected counts (stated before playing, in the harness echo and
comments).** In-End preview control (fresh End A at NA's coords,
aim End NB, **no click**): cyan **≥ 40** same run — the identical
CYAN [6,3,6] box now legitimately drawn in the End (the same-run
Nether preview control measured 1089; the identical box measured
1105–1304 in prior runs, 1652 here from the End stand). Post-click
return (Nether stand, dimension asserted `minecraft:the_nether`,
aim NB, **no click on the return aim**): cyan **exactly 0**, every
other saturated family **0** (brown < 40 pose threshold; measured
brown=0) — A (−100,1,−100) ≠ NB (−105,3,−105), so zero-length
cannot explain it; contrast the same-run preview control ≥ 40 and
this run's **2150** no-click returntrip return from the identical
stand (returntrip range 1657–2038). A redraw here is a defect,
asserted by name (`DISTINCT-PREVIEW REDREW AFTER THE INTERVENING
CLICK`), as is a missing in-End control
(`DISTINCT IN-END CONTROL MISSING`: without the ≥ 40 control the
0 below proves nothing). Bars: fresh Nether NA
`Point A: -100 1 -100`; End NA stone read back as stone before its
click; End click fresh `Point A: -100 1 -100` (a stale same-coords
session would read `Distance: 0.0 blocks (X: 0, Y: 0, Z: 0)`);
in-End aim that string or empty (60-tick expiry; read
`Point A: -100 1 -100`); distinct return aim that string or empty
(read empty) — never a `Distance:`.

**Harness.** The dimpreview leg gained the distinct cycle as a
**third unfinished cycle**, after the previewtwin frame and its
assertions' captures (so the returntrip/no-click proof and the
previewtwin proof stand unchanged earlier in the same run): click
NA again in the Nether for a fresh unfinished measurement (bar
asserted `Point A: -100 1 -100`, dimension asserted
`minecraft:the_nether`), teleport to the End (dimension asserted),
place an End stone at NA's coords (−100,1,−100) and read NA/NB/
floor back as stone with the dimension asserted, click the End NA
stone from the proven 1.5-south NA stand (−99.5,1,−98.5; fresh bar
asserted), aim at the End NB stone **without clicking** from the
proven stand stone (`looking-at` pos `[-105,3,-105]` asserted,
dimension `minecraft:the_end` asserted), screenshot
`DIMPREVIEW_DISTINCT_END_PNG` (bounded pose retry; none needed in
the green run), then teleport back to the Nether preview stand,
restore the stand stone, aim NB without clicking (looking-at
asserted, dimension asserted), screenshot
`DIMPREVIEW_DISTINCT_PNG` (bounded pose retry; none needed), remove
the stand stone. No click happens on either return aim. Restore is
explicit and replaces the previewtwin restore: teleport to the End
NA click stand, sneak-click the End NA stone where the fresh End A
stands (`Measurement cleared` asserted), restart point A
(100,64,100) in the End arena via `cli_click` (asserted), remove
the End platform **including the NA stone** — exactly the
only-End-A state the dimension-reset leg expects.

**One downstream harness hardening** (attempt 1,
`var/migration/distincttwin-attempt1/`): the negative-Y finished
frame took red=576 anti-alias fringe beside cyan=2769 (cyan
already correct) and failed its < 40 assertion; its bounded pose
retry now also fires on red ≥ 40 (the negfaraway slice's
world-minimum fringe precedent), final frame still asserted <
40 in every family — no assertion was weakened. Attempts 2
(negative-Y brown=72 after 6 pose retries, cyan 4066 correct) and
3 (retarget bar read empty after the start-block aim) failed
downstream with the distinct frames already green (1795/0 and
1776/0) and are kept in `var/migration/distincttwin-attempt{2,3}/`;
attempt 4 ran the same harness green end to end. The distinct
leg itself was green on every attempt (1632/0, 1795/0, 1776/0,
1652/0).

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` (attempt 4) | preview control (Nether, aim NB, no click): cyan **1089**; End aim (dimension `minecraft:the_end` asserted, stone at NB's coords read back, no click): cyan **0**; no-click returntrip return (dimension `minecraft:the_nether` asserted, same stand/aim, no click since the control, bar empty): cyan **2150**; NB click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; fresh NA `Point A: -100 1 -100`; End click at NB's coords fresh `Point A: -105 3 -105`; previewtwin post-click return cyan **0 exactly** (bar `Point A: -105 3 -105`); distinct fresh NA `Point A: -100 1 -100`; End NA stone (−100,1,−100) placed and read back stone (NA/NB/floor) with dimension asserted; End click at NA's coords fresh `Point A: -100 1 -100`; **in-End preview control** (dimension `minecraft:the_end` asserted, crosshair on End NB `[-105,3,-105]`, **no click on the aim**, bar `Point A: -100 1 -100`): cyan **1652**, every other saturated family 0; **distinct post-click return** (dimension `minecraft:the_nether` asserted, identical stand, crosshair on NB, **no click on the return aim**, bar empty, A≠NB): cyan **0 exactly**, every other saturated family 0, brown 0; restore bars `Measurement cleared` → `Point A: 100 64 100`; same run re-proves dimreset (preview cyan 1029, finished cyan 1186), dimbox (pre-click 0, no-click return 2774, after-click 0, post-click twin 0), nether and every prior leg plus the carried recipe (3/1/2 consumed, grid empty) |
| inverted | `SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | preview control cyan **0**; End aim cyan **0**; no-click return cyan **0**; previewtwin return cyan **0**; distinct End control cyan **0**; distinct return cyan **0**, every other saturated family < 40 in all six frames (`FAIL: SELFTEST: the dimpreview draw was skipped and no frame carried CYAN …`) |
| inverted (guard) | `MEASUREMENTS_SKIP_DIMPREVIEW=1 SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | dimpreview skipped (precondition identical: only End A (100,64,100) committed, exactly the state the offscreen leg leaves and the dimreset leg expects); dimreset preview/finished cyan 0/0, dimbox pre-click/return/after/twin cyan 0/0/0/0 (`FAIL: SELFTEST: the dimreset draw was skipped …`) — the finishedtwin/previewtwin guard precedent |

Vision (all twelve PNGs opened with `read`, recounts with
`count-colours.py` on the copied evidence frames reproduce the log
counts exactly):
`box-dimpreview-distinct-end-default.png` (882,110 B, sha256
`d36b0f4b…eeab`) shows the End platform in the void with the NB
stone centre-screen, crosshair on it, the thin cyan preview edges
and a cyan `6` label — the box present **in the End** — its chat
naming the −100,1,−100 setblock and the −99.5,1,−98.5 End NA click
stand, with `Point A: -100 1 -100` fading behind the chat band;
`box-dimpreview-distinct-default.png` (379,751 B, `58635214…82c7`)
is the sealed Nether cavity/stand, crosshair on NB's stone, **no
box at all**. The same set's preview (385,655 B, cyan preview + `6`
back), stale (End platform, no box), return (cyan preview back)
and twin (Nether cavity, no box) frames agree likewise; all six
selftest frames (distinct pair 878,590 B / 379,740 B) are the same
scenes/cameras with neither box. Logs and frames:
`../_shared/evidence/measurements/distincttwin/`
(`e2e-distincttwin-{default,selftest,skip-selftest}.log`,
`sdk-*.log`, both dimpreview PNG sextuples). Attempts 1–3:
`var/migration/distincttwin-attempt{1,2,3}/`.

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit
0 (0.2.7, sha above); `fits … --build 11cd443…` exit 0
(`11cd443 made for`); two package builds, byte-identical to the
file on disk. `BUILD_LOCAL` was unset for test/clippy/fmt and all
three e2e legs (forwarded); it was set scoped to the package
`build`/`check`/`fits` steps only, with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`. The
pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=75, ok=75).

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — dimbox slice (0.2.7) |
| Unfinished preview drawn only in its own dimension — between teleport and first click | `tested` — dimpreview slice (evidence-only, 0.2.7) |
| Unfinished preview **returns** on teleport back to its own dimension (gate is draw-only) | `tested` — returntrip slice (evidence-only, 0.2.7) |
| Finished box **returns** on teleport back to its own dimension (gate is draw-only for finished boxes) | `tested` — finishedreturn slice (evidence-only, 0.2.7) |
| Finished box does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — finishedtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — previewtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does not return after an intervening click at **distinct coordinates** (A≠target, so zero-length cannot explain the 0) | `tested` — this slice (evidence-only, 0.2.7 unchanged): same-run preview control cyan 1089 → End aim cyan 0 (no click) → no-click returntrip return cyan 2150 from the identical stand → fresh NA, End click at NB's coords reads fresh `Point A: -105 3 -105`, post-click return cyan **0 exactly** → distinct cycle: fresh NA, End stone at NA's coords (−100,1,−100) read back and clicked for fresh `Point A: -100 1 -100`, **in-End preview control cyan 1652** (aim End NB, no click, dimension asserted) → post-click return to the identical Nether stand (dimension asserted, crosshair on NB, no click on the return aim, bar empty) cyan **0 exactly**, every other saturated family 0, A≠NB; contrast the same-run in-End control 1652 and the 2150 no-click return; `SELFTEST=1` every frame 0 (`FAIL`/`EXIT:1`), plus the `MEASUREMENTS_SKIP_DIMPREVIEW=1` guard selftest reaching the dimreset/dimbox branch (`FAIL`/`EXIT:1`, precondition identical) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.7.

## Next slice

The distinct-coords twin proves an End-tagged unfinished preview
does not draw in the Nether (cyan 0 with A≠NB), and the in-End
control frame proves it *does* draw in the End it was tagged in —
but that the End-tagged preview **returns on re-entry to the End**
after a no-click Nether sojourn is unproven (the returntrip slice
proved the symmetric Nether-tagged preview return; no frame has
yet shown an End-tagged session surviving a round trip back into
the End). Assertion (evidence-only; no `src/` change expected):
extend the dimpreview leg under `CONFIGURED=2` after the
distinct-coords twin frame (cyan 0, no click since the End NA
click) — teleport **back to the End** preview stand (−104.5,2,−100.5,
dimension asserted `minecraft:the_end`, End NA stone still at
(−100,1,−100) and End NB stone at (−105,3,−105) read back), aim
the End NB stone **without clicking**: cyan must be **≥ 40** again
(comparable to this slice's 1652 in-End control from the identical
stand/aim — the End-tagged session was kept across the Nether
sojourn, only its draw was gated) — then restore explicitly as
this slice does (sneak-clear the fresh End A at NA's coords,
restart `Point A: 100 64 100`, remove the End platform).
`SELFTEST=1` every frame 0 in the End-return frame (`FAIL`/`EXIT:1`).
Logic tier. (Separately, the manifest description still says the
original "reports as text instead", superseded in 0.2.3 — left for
the publishing slice, as every slice since has recorded.)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — End-tagged unfinished preview returns on re-entry to the End (evidence-only, 2026-12-12, SDK 11cd443)

Proves the distincttwin slice's `## Next slice` gap in game: an
End-tagged unfinished preview survives a no-click Nether sojourn
and redraws on re-entry to the End. After the distinct cycle's
End click at NA's coords (fresh `Point A: -100 1 -100` in the
End) and its in-End control aim (cyan **1662** this run), the
identical stand in the Nether read cyan **exactly 0** (the
distinct frame, no click since the End NA click); teleporting
**back** to the End stand (−104.5,2,−100.5, dimension asserted
`minecraft:the_end`, End NA/NB stones read back as stone before
the aim) and aiming the End NB stone **without clicking** read
cyan **1509** — comparable to the same-run in-End control — so
the End-tagged session was kept across the Nether sojourn, only
its draw was gated. **No `src/` or package byte changed**:
`measurements.hmod` **0.2.7**, **35,767 B**, sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`
(recomputed on disk before and after; two local package builds
reproduce it byte-identically). Only `tools/e2e.sh` (the
dimpreview leg's new fourth cycle, not packaged) changed.
Version stays 0.2.7.

**Expected counts (stated before playing, in the harness echo
and comments).** In-End control (same run, fresh End A at NA's
coords, aim End NB, no click): cyan **≥ 40** — measured 1662
(distincttwin measured 1652 from the identical stand). Nether
return (identical stand, dimension asserted
`minecraft:the_nether`, aim NB, **no click on the return aim**):
cyan **exactly 0**, every other saturated family 0 (brown < 40
pose threshold; measured brown=0) — A≠NB, so zero-length cannot
explain it. End re-entry (identical stand back in the End,
dimension asserted `minecraft:the_end`, End NA
(−100,1,−100)/NB (−105,3,−105) stones read back as stone
**before** the aim, aim End NB, **no click on the re-entry
aim**): cyan **≥ 40** comparable to the same-run in-End control;
1509 measured. Stays 0 is a defect (the End-tagged session was
dropped, not merely draw-gated), asserted by name
(`END-REENTRY PREVIEW DID NOT RETURN`: TDD fix + bump). Bars:
End click fresh `Point A: -100 1 -100`; in-End aim that string
(read it); distinct return aim that string or empty (read
empty, 60-tick expiry); re-entry aim that string or empty
(read empty) — never a `Distance:` on either aim.

**Sequencing vs restore (stated in the harness).** The
re-entry leg runs **before** the restore that removes the End
platform: NA/NB (and the stand stone) are still standing
exactly as built by the distinct cycle, read back in the End
before the aim; only afterwards does the unchanged restore
sneak-clear the fresh End A at NA's coords where it stands,
restart `Point A: 100 64 100` and remove the platform including
the NA stone.

**Harness.** The dimpreview leg gained the re-entry as a
**fourth unfinished cycle**, immediately after the distinct
Nether frame's pose-retry captures and its Nether stand-stone
removal (so the returntrip, previewtwin and distincttwin proofs
stand unchanged earlier in the same run): teleport back to the
End stand (−104.5,2,−100.5, dimension asserted
`minecraft:the_end`), re-place the stand stone, teleport onto
it, poll NA/NB/stand/floor read-backs as stone with the
dimension asserted, aim the End NB stone **without clicking**
(`looking-at` pos `[-105,3,-105]` asserted, dimension asserted),
read the bar as above, screenshot `DIMPREVIEW_ENDREENTRY_PNG`
(bounded pose retry; none needed in the green run — first
capture settled at brown=0). No click happens on the re-entry
aim. The frame is parsed and asserted in both branches:
default requires cyan ≥ 40 (named defect message, other
saturated families < 40), SELFTEST requires every frame < 40.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview control (Nether, aim NB, no click): cyan **1128**; End aim (dimension `minecraft:the_end` asserted, stone at NB's coords read back, no click): cyan **0**; no-click returntrip return (dimension asserted, same stand/aim, no click since the control, bar empty): cyan **2055**; NB click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; fresh NA `Point A: -100 1 -100`; End click at NB's coords fresh `Point A: -105 3 -105`; previewtwin post-click return cyan **0 exactly** (bar `Point A: -105 3 -105`); distinct fresh NA `Point A: -100 1 -100`; End NA stone (−100,1,−100) placed and read back stone (NA/NB/floor, dimension asserted); End click at NA's coords fresh `Point A: -100 1 -100`; **in-End preview control** (dimension `minecraft:the_end` asserted, crosshair on End NB `[-105,3,-105]`, **no click**, bar `Point A: -100 1 -100`): cyan **1662**, every other saturated family 0; **distinct post-click return** (dimension `minecraft:the_nether` asserted, identical stand, crosshair on NB, **no click on the return aim**, bar empty, A≠NB): cyan **0 exactly**, every other saturated family 0, brown 0; **End re-entry** (teleport back to (−104.5,2,−100.5), dimension `minecraft:the_end` asserted, NA/NB/stand/floor read back stone **before the aim**, crosshair on End NB `[-105,3,-105]`, **no click on the re-entry aim**, bar empty): cyan **1509**, every other saturated family 0, brown 0; restore (after the re-entry, platform removed) bars `Measurement cleared` → `Point A: 100 64 100`; same run re-proves dimreset (preview cyan 1258, finished cyan 1384), dimbox (pre-click 0, no-click return 2807, after-click 0, post-click twin 0), nether (cyan 1023/1109) and every prior leg plus the carried recipe (3/1/2 consumed, grid empty) |
| inverted | `SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | preview control cyan **0**; End aim cyan **0**; no-click return cyan **0**; twin cyan **0**; distinct End control cyan **0**; distinct return cyan **0**; End re-entry cyan **0**, every other saturated family < 40 in all seven frames (`FAIL: SELFTEST: the dimpreview draw was skipped and no frame carried CYAN …`) |
| inverted (guard) | `MEASUREMENTS_SKIP_DIMPREVIEW=1 SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | dimpreview skipped (precondition identical: only End A (100,64,100) committed, exactly the state the offscreen leg leaves and the dimreset leg expects); dimreset preview/finished cyan 0/0, dimbox pre-click/return/after/twin cyan 0/0/0/0 (`FAIL: SELFTEST: the dimreset draw was skipped …`) — the distincttwin guard precedent |

Vision (all frames opened with `read`; recounts with
`count-colours.py` on the copied evidence frames reproduce the
log counts exactly — 1662/0/1509 default, 0 selftest):
`box-dimpreview-endreentry-default.png` (888,403 B, sha256
`87c3582e…3c39`) shows the End platform in the void with the
NB stone centre-screen, crosshair on it and the thin cyan
preview edges and a cyan `6` label **back** — its chat naming
the repeated −104.5,2,−100.5 teleports (round trip included);
`box-dimpreview-distinct-default.png` (379,418 B, `5e9b39e1…14ce`)
is the sealed Nether cavity/stand, crosshair on NB's stone,
**no box at all**; `box-dimpreview-distinct-end-default.png`
(881,159 B, `363dabe2…759`) is the same End platform/aim with
the cyan preview and `6` label present (the in-End control).
The selftest re-entry frame (898,204 B, `ed05db1c…c52`) is the
same End scene/camera with the crosshair on NB's stone and
neither box; the preview (386,078 B) and return (398,514 B)
defaults likewise show the cyan preview present. Logs and
frames: `../_shared/evidence/measurements/endreentry/`
(`e2e-endreentry-{default,selftest,skip-selftest}.log`,
`sdk-*.log`, both dimpreview PNG septuples). No discarded
attempts this slice: the first default run was green end to
end, and the distinct leg was green as before (1662/0).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check`
(both sources) exit 0; `cargo horizon-mod check` exit 0 (198
items, made for 11cd443, native + wasm32 legs);
`check measurements.hmod` exit 0 (0.2.7, sha above);
`fits … --build 11cd443…` exit 0 (`11cd443 made for`); two
package builds, byte-identical to the file on disk.
`BUILD_LOCAL` was unset for test/clippy/fmt and all three e2e
legs (forwarded); it was set scoped to the package
`build`/`check`/`fits` steps only, with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`. The
pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=78,
ok=78, after the recipe regen).

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — dimbox slice (0.2.7) |
| Unfinished preview drawn only in its own dimension — between teleport and first click | `tested` — dimpreview slice (evidence-only, 0.2.7) |
| Unfinished preview **returns** on teleport back to its own dimension (gate is draw-only) | `tested` — returntrip slice (evidence-only, 0.2.7) |
| Finished box **returns** on teleport back to its own dimension (gate is draw-only for finished boxes) | `tested` — finishedreturn slice (evidence-only, 0.2.7) |
| Finished box does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — finishedtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — previewtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does not return after an intervening click at **distinct coordinates** (A≠target, so zero-length cannot explain the 0) | `tested` — distincttwin slice (evidence-only, 0.2.7) |
| Unfinished **End-tagged** preview **returns on re-entry to the End** after a no-click Nether sojourn (the symmetric returntrip, End-tagged) | `tested` — this slice (evidence-only, 0.2.7 unchanged): same-run in-End distinct control cyan 1662 (aim End NB, no click) → distinct Nether return cyan **0 exactly** (dimension asserted, identical stand, crosshair on NB, no click on the return aim, bar empty, A≠NB) → End re-entry (dimension `minecraft:the_end` asserted, End NA/NB stones read back as stone **before** the aim — sequenced before the restore removes the platform — crosshair on End NB, **no click on the re-entry aim**, bar empty) cyan **1509** again, comparable to the 1662 control; contrast the 0 distinct Nether frame in the same run; `SELFTEST=1` every frame 0 (`FAIL`/`EXIT:1`), plus the `MEASUREMENTS_SKIP_DIMPREVIEW=1` guard selftest reaching the dimreset/dimbox branch (`FAIL`/`EXIT:1`, precondition identical) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.7.

## Next slice

The End-tagged unfinished preview now has the full story
(draws in the End, cyan 0 in the Nether at distinct coords,
returns on re-entry to the End — this slice), but the
**End-tagged finished box's** return is unproven: the
finishedreturn slice proved a *Nether-tagged* finished box
returns to the Nether with no click, and this leg's finished
frames are all Nether-tagged. Assertion (evidence-only; no
`src/` change expected): in the dimpreview leg under
`CONFIGURED=2`, finish a box **in the End** on the existing
platform (click End NA (−100,1,−100), then End NB
(−105,3,−105) for `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`,
finished frame from the −102.5,3,−94.5 stand aimed at the
centre [−102.0, 2.5, −102.0]: cyan ≥ 40), teleport to the
Nether at the same coordinates (dimension asserted
`minecraft:the_nether`, sealed arena standing, aim the centre
**without clicking**: cyan 0 — the End-tagged finished box is
gated out, contrast the finished control), then teleport
**back** to the End stand (dimension asserted
`minecraft:the_end`, End NA/NB read back, aim the centre
**without clicking**, bar the finish `Distance: 7.3 …` or
empty, never a fresh point): cyan must be **≥ 40** again,
comparable to the End finished control (the session was kept
across the Nether sojourn, only the draw was gated); then
restore explicitly (sneak-clear the finished box clicking End
NA, restart `Point A: 100 64 100`, remove the End platform).
`SELFTEST=1` every frame 0 (`FAIL`/`EXIT:1`). Logic tier.
(Separately, the manifest description still says the original
"reports as text instead", superseded in 0.2.3 — left for the
publishing slice, as every slice since has recorded.)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — End-tagged finished box returns on re-entry to the End (evidence-only, 2026-12-12, SDK 11cd443)

Proves the endreentry slice's `## Next slice` gap in game: an
End-tagged **finished** box survives a no-click Nether sojourn and
redraws on re-entry to the End. After the endreentry frame, the
endreentry unfinished End A was sneak-cleared where it stands
(`Measurement cleared`), End NA (−100,1,−100) was clicked fresh
(`Point A: -100 1 -100`) and End NB (−105,3,−105) finished it
(`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`); the End finished-control
frame (stand −102.5,3,−94.5 aimed at the centre
[−102.0,2.5,−102.0], no click) read cyan **3748**. Teleporting to the
Nether at the same coords (dimension asserted
`minecraft:the_nether`) and aiming the centre **without clicking**
read cyan **exactly 0**, every other saturated family 0, brown 0;
teleporting **back** to the End stand (dimension asserted
`minecraft:the_end`, End NA/NB stones read back as stone **before**
the aim) and aiming the centre **without clicking** read cyan
**5085** — comparable to (indeed above) the same-run End finished
control. The End-tagged finished session was kept across the Nether
sojourn, only its draw was gated. **No `src/` or package byte
changed**: `measurements.hmod` **0.2.7**, **35,767 B**, sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`
(recomputed on disk before and after; two local package builds
reproduce it byte-identically). Only `tools/e2e.sh` (the dimpreview
leg's new fifth finished cycle, not packaged) changed. Version
stays 0.2.7. Nothing was published.

**Expected counts (stated before playing, in the harness echo and
comments).** End finished control (same run, finished in the End,
aim centre, no click): cyan **≥ 40** — measured 3748 (the identical
CYAN [6,3,6] box the dimreset leg measured in the Nether from this
stand). Nether centre aim (same coords, dimension asserted
`minecraft:the_nether`, aim centre, **no click on the aim**): cyan
**exactly 0**, every other saturated family 0 (brown < 40 pose
threshold; measured brown=0). End re-entry (same stand back in the
End, dimension asserted `minecraft:the_end`, End NA/NB stones read
back as stone **before** the aim, aim centre, **no click on the
re-entry aim**): cyan **≥ 40** comparable to the same-run End
finished control; 5085 measured. Stays 0 is a defect (the
End-tagged finished session was dropped, not merely draw-gated),
asserted by name (`END-FINISHED BOX DID NOT RETURN`: TDD fix +
bump). Bars: pre-clear `Measurement cleared`; End NA click
`Point A: -100 1 -100`; End NB click `Distance: 7.3 blocks (X: 5,
Y: 2, Z: 5)`; finished-control aim that string (read it); Nether
centre aim that string or empty (read empty, 60-tick expiry);
re-entry aim that string or empty (read empty) — never a fresh
`Point A:` on either aim.

**Sequencing vs restore (stated in the harness).** The
endfinishedreturn leg runs **before** the restore that removes the
End platform: NA/NB (and a new stand stone at (−103,2,−95) under the
−102.5,3,−94.5 finished stand, over the void south of the platform)
are still standing exactly as built, read back in the End before
both aims; only afterwards does the restore sneak-clear the
finished End box clicking the End NA stone, restart
`Point A: 100 64 100` and remove the platform including the stand
stone.

**Harness.** The dimpreview leg gained the finished cycle as a
**fifth cycle**, immediately after the endreentry frame's pose-retry
captures (so the returntrip, previewtwin, distincttwin and
endreentry proofs stand unchanged earlier in the same run):
sneak-clear the endreentry End A at the NA click stand (dimension
asserted, `Measurement cleared` asserted), click End NA fresh,
click End NB from the proven 1.5-south stand (NB read back, dimension
asserted), place/read back the stand stone, then the finished-control
/ Nether centre-aim / End re-entry frames above, each aimed at the
centre [−102.0,2.5,−102.0] **without clicking** (bounded pose retry;
none needed in the green run — first captures settled at brown=0).
The frames are parsed and asserted in both branches: default
requires control ≥ 40 (named), Nether exactly 0 with every other
saturated family exactly 0, re-entry ≥ 40 (named defect message);
SELFTEST requires every frame < 40. One discarded attempt is
preserved (`var/migration/endfin-attempt1/`): the first default run
flaked on the pre-existing dimpreview preview-control bar read
(60-tick overlay expired under load, `EXIT:1`) before this leg; the
rerun was green end to end.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview control (Nether, aim NB, no click): cyan **1030**; End aim (dimension `minecraft:the_end` asserted, stone at NB's coords read back, no click): cyan **0**; no-click returntrip return cyan **1900**; NB click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; previewtwin post-click return cyan **0 exactly** (bar `Point A: -105 3 -105`); distinct in-End control cyan **1691**; distinct post-click return cyan **0 exactly** (bar empty, A≠NB); endreentry (dimension `minecraft:the_end` asserted, NA/NB read back before the aim, no click) cyan **1576**; **endfin pre-clear** `Measurement cleared`; **End NA** `Point A: -100 1 -100`; **End NB finish** `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; **End finished control** (dimension `minecraft:the_end` asserted, NA/NB/stand/floor read back stone **before the aim**, stand (−102.5,3,−94.5) aimed at centre [−102.0,2.5,−102.0], **no click**, bar `Distance: 7.3 …`): cyan **3748**, every other saturated family 0, brown 0; **endfin Nether centre aim** (dimension `minecraft:the_nether` asserted, same coords, centre aim, **no click on the aim**, bar empty): cyan **0 exactly**, every other saturated family 0, brown 0; **End re-entry** (teleport back to (−102.5,3,−94.5), dimension `minecraft:the_end` asserted, NA/NB/stand/floor read back stone **before the aim**, centre aim, **no click on the re-entry aim**, bar empty): cyan **5085**, every other saturated family 0, brown 0 — comparable to the 3748 control; restore bars `Measurement cleared` → `Point A: 100 64 100`; same run re-proves dimreset (preview cyan 1304, finished cyan 1391), dimbox (pre-click 0, no-click return 2807, after-click 0, post-click twin 0), nether (cyan 1023/1109) and every prior leg plus the carried recipe (3/1/2 consumed, grid empty) |
| inverted | `SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | preview control cyan **0**; End aim cyan **0**; no-click return cyan **0**; twin cyan **0**; distinct End control cyan **0**; distinct return cyan **0**; End re-entry cyan **0**; End finished control cyan **0**; End-finished Nether centre aim cyan **0**; End-finished re-entry cyan **0**, every other saturated family < 40 in all ten frames (`FAIL: SELFTEST: the dimpreview draw was skipped and no frame carried CYAN …`) |
| inverted (guard) | `MEASUREMENTS_SKIP_DIMPREVIEW=1 SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | dimpreview skipped (precondition identical: only End A (100,64,100) committed, exactly the state the offscreen leg leaves and the dimreset leg expects); dimreset preview/finished cyan 0/0, dimbox pre-click/return/after/twin cyan 0/0/0/0 (`FAIL: SELFTEST: the dimreset draw was skipped …`) — the distincttwin guard precedent |

Vision (all frames opened with `read`; recounts with
`count-colours.py` on the copied evidence frames reproduce the log
counts exactly — 3748/0/5085 default, 0 selftest):
`box-dimpreview-endfin-default.png` (1,000,898 B, sha256
`1dbc260e…ea6cd`) shows the End platform in the void with the thin
cyan finished AABB and cyan `6` labels — the box present **in the
End where it was finished** — its chat naming the −99.5/−104.5 click
teleports and the −102.5 finished stand;
`box-dimpreview-endfin-nether-default.png` (466,735 B,
`2a1305fe…598ba`) is the sealed Nether cavity/stand aimed at the
centre, **no box at all**;
`box-dimpreview-endfin-return-default.png` (1,014,766 B,
`63ba97fc…03cd6`) is the same End platform/stand with the cyan
finished box and `6`/`3` labels **back** — its chat naming the
repeated −102.5,3,−94.5 teleports (the round trip). The selftest
re-entry frame (1,034,851 B, `c95c75ce…0e8`) is the same End
scene/camera with the crosshair at the centre and neither box. Logs
and frames: `../_shared/evidence/measurements/endfinishedreturn/`
(`e2e-endfin-{default,selftest,skip-selftest}.log`, `sdk-*.log`,
both dimpreview PNG decuples).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit
0 (0.2.7, sha above); `fits … --build 11cd443…` exit 0
(`11cd443  made for`); two package builds, byte-identical to the
file on disk. `BUILD_LOCAL` was unset for test/clippy/fmt and all
three e2e legs (forwarded); it was set scoped to the package
`build`/`check`/`fits` steps only, with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`. The
pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=81, ok=81,
after the recipe regen).

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — dimbox slice (0.2.7) |
| Unfinished preview drawn only in its own dimension — between teleport and first click | `tested` — dimpreview slice (evidence-only, 0.2.7) |
| Unfinished preview **returns** on teleport back to its own dimension (gate is draw-only) | `tested` — returntrip slice (evidence-only, 0.2.7) |
| Finished box **returns** on teleport back to its own dimension (gate is draw-only for finished boxes) | `tested` — finishedreturn slice (evidence-only, 0.2.7) |
| Finished box does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — finishedtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — previewtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does not return after an intervening click at **distinct coordinates** (A≠target, so zero-length cannot explain the 0) | `tested` — distincttwin slice (evidence-only, 0.2.7) |
| Unfinished **End-tagged** preview **returns on re-entry to the End** after a no-click Nether sojourn (the symmetric returntrip, End-tagged) | `tested` — endreentry slice (evidence-only, 0.2.7) |
| **End-tagged finished** box **returns on re-entry to the End** after a no-click Nether sojourn (the symmetric finishedreturn, End-tagged) | `tested` — this slice (evidence-only, 0.2.7 unchanged): End finished control cyan 3748 (finished NA→NB in the End, centre aim, no click) → Nether centre aim cyan **0 exactly** (dimension asserted, same coords, no click on the aim, bar empty) → End re-entry (dimension `minecraft:the_end` asserted, End NA/NB stones read back as stone **before** the aim — sequenced before the restore removes the platform — centre aim, **no click on the re-entry aim**, bar empty) cyan **5085** again, comparable to the 3748 control; contrast the 0 Nether frame in the same run; `SELFTEST=1` every frame 0 (`FAIL`/`EXIT:1`), plus the `MEASUREMENTS_SKIP_DIMPREVIEW=1` guard selftest reaching the dimreset/dimbox branch (`FAIL`/`EXIT:1`, precondition identical) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.7.

## Slice — End-tagged finished box counterfactual twin (evidence-only, 2026-12-12, SDK 11cd443)

Proves the endfinishedreturn slice's `## Next slice` gap in game: an
intervening click in another dimension retags/clears an End-tagged
**finished** box, so it does not redraw on End re-entry. After the
endfinishedreturn cycle's no-click re-entry frame, the player teleported
to the Nether NA click stand (−99.5,1,−98.5, dimension asserted
`minecraft:the_nether`, Nether NA stone read back as stone) and clicked
NA (−100,1,−100) for a fresh `Point A: -100 1 -100` — the click-time
dimension reset (`apply_click`, `src/lib.rs:102-107`) clearing the
End-tagged finished session to an unfinished Nether one on both halves.
Teleporting **back** to the identical End finished stand (−102.5,3,−94.5,
dimension asserted `minecraft:the_end`, End NA/NB/stand/floor stones read
back as stone **before** the aim, centre aim [−102.0,2.5,−102.0], **no
click on the re-entry aim**, bar the Nether `Point A: -100 1 -100`) read
cyan **exactly 0**, every other saturated family 0, brown 0 — contrast
the same-run End finished control cyan **5342** and the just-measured
no-click re-entry cyan **5090** from this identical stand/aim. The twin
stays gone because the intervening click retagged it. **No `src/` or
package byte changed**: `measurements.hmod` **0.2.7**, **35,767 B**, sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`
(recomputed on disk before and after; two local package builds reproduce
it byte-identically). Only `tools/e2e.sh` (the dimpreview leg's new sixth
twin cycle, not packaged) changed. Version stays 0.2.7. Nothing was
published.

**Expected counts (stated before playing, in the harness echo and
comments).** End finished control (same run, finished in the End, aim
centre, no click): cyan **≥ 40** — measured 5342. Nether click at NA
(−100,1,−100): fresh `Point A: -100 1 -100` bar, parsed and asserted.
End re-entry after that click (dimension asserted `minecraft:the_end`,
End NA/NB stones read back as stone **before** the aim, aim centre, **no
click on the re-entry aim**): cyan **exactly 0**, every other saturated
family 0 (brown < 40 pose threshold; measured brown=0) — contrast the
no-click re-entry ≥ 40 (5090) from the identical stand measured just
before in the same run. Stays ≥ 40 is a defect (the intervening click
did not retag/clear), asserted by name (`END-FINISHED BOX REDREW AFTER
THE INTERVENING CLICK`: TDD fix + bump). None measured. Bars: End NA
`Point A: -100 1 -100`; End NB `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`;
finished-control aim that string; Nether centre aim empty; no-click
re-entry aim empty; twin Nether click `Point A: -100 1 -100`; twin
re-entry aim that string (read it) — never the finish `Distance:` on
the twin aim.

**Sequencing vs restore (stated in the harness).** The endfinishedtwin
leg runs **after** the endfinishedreturn cycle — control frame, Nether
centre aim (0), and no-click End re-entry frame (≥ 40) — so the no-click
contrast stands earlier in the same run; inserting the intervening click
any earlier would destroy the finished session the re-entry contrast
measures. It runs **before** the restore that removes the End platform,
so End NA/NB (and the stand stone) are still standing, read back in the
End before the twin aim. The restore then runs explicitly as before —
teleport to the End NA stand, sneak-click the End NA stone, restart
`Point A: 100 64 100`, remove the End platform including the stand stone
— with one bar adapted to the post-twin state and stated in the harness:
the twin's Nether click had already retagged/cleared the finished box,
and this sneak-click's click-time dimension change clears the
Nether-tagged unfinished A before the pop, so it reads
`No measurement to clear` (asserted), not `Measurement cleared`.

**Harness.** The dimpreview leg gained the twin as a **sixth cycle**,
immediately after the endfin re-entry frame's pose-retry captures (so
the returntrip, previewtwin, distincttwin, endreentry and
endfinishedreturn proofs stand unchanged earlier in the same run):
teleport to the Nether NA stand (dimension asserted, Nether NA stone
read back by poll), click NA, teleport back to the End finished stand
(polled dimension entry, NA/NB/stand/floor read back by poll), then aim
the centre **without clicking** (bounded pose retry; none needed in the
green run — first capture brown=0). The frame is parsed and asserted in
both branches: default requires control ≥ 40 (named, predecessor leg),
no-click re-entry ≥ 40 (named, predecessor leg), twin exactly 0 with
every other saturated family exactly 0; SELFTEST requires every frame
< 40. One discarded attempt is preserved
(`var/migration/endfintwin-attempt1/`): the first default run flaked on
the pre-existing negfaraway leg's first NA click (`cannot click block
NA`, `FAIL`/`EXIT:1`) before the dimpreview leg began; the rerun was
green end to end (5342/0/5090/0).

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview control (Nether, aim NB, no click): cyan **1019**; End aim cyan **0**; no-click returntrip return cyan **1938**; NB click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; previewtwin post-click return cyan **0 exactly** (bar `Point A: -105 3 -105`); distinct in-End control cyan **1770**; distinct post-click return cyan **0 exactly** (bar empty, A≠NB); endreentry cyan **2029**; **endfin pre-clear** `Measurement cleared`; **End NA** `Point A: -100 1 -100`; **End NB finish** `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; **End finished control** (dimension `minecraft:the_end` asserted, NA/NB/stand/floor read back stone **before the aim**, stand (−102.5,3,−94.5) aimed at centre [−102.0,2.5,−102.0], **no click**, bar `Distance: 7.3 …`): cyan **5342**, every other saturated family 0, brown 0; **endfin Nether centre aim** (dimension `minecraft:the_nether` asserted, same coords, centre aim, **no click on the aim**, bar empty): cyan **0 exactly**, every other saturated family 0, brown 0; **no-click End re-entry** (dimension asserted, NA/NB/stand/floor read back stone before aim, centre aim, **no click**, bar empty): cyan **5090**, every other saturated family 0, brown 0; **endfintwin Nether click** (dimension `minecraft:the_nether` asserted, Nether NA stone read back, click NA (−100,1,−100)): bar `Point A: -100 1 -100`; **endfintwin End re-entry** (teleport back to (−102.5,3,−94.5), dimension `minecraft:the_end` asserted, NA/NB/stand/floor read back stone **before the aim**, centre aim, **no click on the re-entry aim**, bar `Point A: -100 1 -100` read): cyan **exactly 0**, every other saturated family 0, brown 0; restore bars `No measurement to clear` (post-twin adapted clear, see above) → `Point A: 100 64 100`; same run re-proves dimreset (preview cyan 1287, finished cyan 1389), dimbox (pre-click 0, no-click return 2813, after-click 0, post-click twin 0), nether (cyan 1025/1186) and every prior leg plus the carried recipe (3/1/2 consumed, grid empty) |
| inverted | `SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | preview control cyan **0**; End aim cyan **0**; no-click return cyan **0**; twin cyan **0**; distinct End control cyan **0**; distinct return cyan **0**; End re-entry cyan **0**; End finished control cyan **0**; End-finished Nether centre aim cyan **0**; End-finished re-entry cyan **0**; End-finished twin re-entry cyan **0**, every other saturated family < 40 in all eleven frames (`FAIL: SELFTEST: the dimpreview draw was skipped and no frame carried CYAN …`) |
| inverted (guard) | `MEASUREMENTS_SKIP_DIMPREVIEW=1 SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | dimpreview skipped (precondition identical: only End A (100,64,100) committed, exactly the state the offscreen leg leaves and the dimreset leg expects); dimreset preview/finished cyan 0/0, dimbox pre-click/return/after/twin cyan 0/0/0/0 (`FAIL: SELFTEST: the dimreset draw was skipped …`) — the distincttwin/endfinishedreturn guard precedent |

Vision (all frames opened with `read`; recounts with `count-colours.py`
on the copied evidence frames reproduce the log counts exactly —
5342/5090/0 default, 0 selftest):
`box-dimpreview-endfin-default.png` (954,548 B, sha256 `921d2962…aeca`)
shows the End platform in the void with the thin cyan finished AABB and
cyan `6`/`3` labels — the box present **in the End where it was
finished**; `box-dimpreview-endfintwin-default.png` (1,017,951 B, sha256
`e1a7dc85…59d5`) is the **same End platform/stand/camera** (its chat
naming the −99.5,1,−98.5 Nether teleport and the repeated
−102.5,3,−94.5 End teleports) with **no box at all** — the floating NB
stone and the platform are there, the cyan AABB is gone. The selftest
twin frame (997,876 B, sha256 `214ac787…0778`) is the same scene with
neither box. Logs and frames:
`../_shared/evidence/measurements/endfinishedtwin/`
(`e2e-endfintwin-{default,selftest,skip-selftest}.log`, `sdk-*.log`,
both dimpreview PNG decuples plus the twin frame).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit
0 (0.2.7, sha above); `fits … --build 11cd443…` exit 0
(`11cd443  made for`); two package builds, byte-identical to the
file on disk. `BUILD_LOCAL` was unset for test/clippy/fmt and all
three e2e legs (forwarded); it was set scoped to the package
`build`/`check`/`fits` steps only, with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

The pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (logs=84, ok=84 —
the three new endfintwin logs plus the recipe regen).

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — dimbox slice (0.2.7) |
| Unfinished preview drawn only in its own dimension — between teleport and first click | `tested` — dimpreview slice (evidence-only, 0.2.7) |
| Unfinished preview **returns** on teleport back to its own dimension (gate is draw-only) | `tested` — returntrip slice (evidence-only, 0.2.7) |
| Finished box **returns** on teleport back to its own dimension (gate is draw-only for finished boxes) | `tested` — finishedreturn slice (evidence-only, 0.2.7) |
| Finished box does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — finishedtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — previewtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does not return after an intervening click at **distinct coordinates** (A≠target, so zero-length cannot explain the 0) | `tested` — distincttwin slice (evidence-only, 0.2.7) |
| Unfinished **End-tagged** preview **returns on re-entry to the End** after a no-click Nether sojourn (the symmetric returntrip, End-tagged) | `tested` — endreentry slice (evidence-only, 0.2.7) |
| **End-tagged finished** box **returns on re-entry to the End** after a no-click Nether sojourn (the symmetric finishedreturn, End-tagged) | `tested` — endfinishedreturn slice (evidence-only, 0.2.7) |
| **End-tagged finished** box does **not** return after an intervening **Nether** click (the symmetric finishedtwin, End-tagged) | `tested` — this slice (evidence-only, 0.2.7 unchanged): End finished control cyan 5342 (finished NA→NB in the End, centre aim, no click) → no-click End re-entry cyan **5090** (the contrast, same stand) → intervening Nether click at NA (−100,1,−100) → fresh `Point A: -100 1 -100` → End re-entry (dimension `minecraft:the_end` asserted, End NA/NB stones read back as stone **before** the aim — sequenced after the no-click re-entry and before the restore removes the platform — centre aim, **no click on the re-entry aim**, bar the Nether `Point A: -100 1 -100`) cyan **exactly 0**, every other saturated family 0; restore sneak-click reads `No measurement to clear` (post-twin dimension-clearing pop) then restarts `Point A: 100 64 100`; `SELFTEST=1` every frame 0 (`FAIL`/`EXIT:1`), plus the `MEASUREMENTS_SKIP_DIMPREVIEW=1` guard selftest reaching the dimreset/dimbox branch (`FAIL`/`EXIT:1`, precondition identical) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.7.

## Next slice

The dimension-gate matrix is now complete for the two tags this
campaign has exercised (Nether- and End-tagged, unfinished and
finished, return and twin each), but the third vanilla tag is
unproven: an **Overworld-tagged finished** box has only ever been
drawn in its own dimension (the allnegative leg finishes
YA (−100,−60,−100) → YB (−105,−58,−105) in the Overworld and reads
its RED finished frame there; it never teleports away and back).
Assertion (evidence-only; no `src/` change expected): in a new
Overworld leg under `CONFIGURED=2` on the allnegative arena, finish
YA→YB (`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`), take the control
frame from the proven stand (−102.5,−60,−94.5 aimed at the box
centre, no click): RED **≥ 40** same run (allnegative slice measured
1666 there); teleport to the End at the same coords (dimension
asserted `minecraft:the_end`, a stand stone read back first) and aim
the centre **without clicking**: RED and cyan **exactly 0**; teleport
**back** to the Overworld stand (dimension asserted, YA/YB read back
before the aim) and aim the centre **without clicking**: RED **≥ 40**
again, comparable to the control (return); then click in the **End**
at distinct coords for a fresh `Point A:` and teleport back to the
Overworld stand, aim the centre **without clicking**: RED **exactly
0** (the intervening click retagged/cleared it — the twin); then
restore explicitly (sneak-clear, restart `Point A: 100 64 100`).
`SELFTEST=1` every frame 0 (`FAIL`/`EXIT:1`). Logic tier.
(Separately, the manifest description still says the original
"reports as text instead", superseded in 0.2.3 — left for the
publishing slice, as every slice since has recorded.)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — Overworld-tagged finished box return + twin matrix (evidence-only, 2026-12-12, SDK 11cd443)

Proves the endfinishedtwin slice's `## Next slice` gap in game: an
Overworld-tagged **finished** box draws only in its own dimension,
returns on teleport back, and does not return after an intervening
click in another dimension. In the allnegative Overworld arena, after
finishing YA (−100,−60,−100) → YB (−105,−58,−105)
(`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`), the control frame from the
proven stand (−102.5,−60,−94.5 landed, aimed at the centre
[−102.0,−58.5,−102.0], **no click**) read RED **1885**; teleporting to
the End at the same XZ (dimension asserted `minecraft:the_end`, End
EMA/stand/floor stones read back as stone **before** the aim, aimed at
the actual centre, **no click**) read RED and cyan **exactly 0**, every
other saturated family 0, brown 0; teleporting **back** to the
Overworld stand (dimension asserted `minecraft:overworld`, YA/YB read
back as stone **before** the aim, centre aim, **no click**) read RED
**2378** — comparable to the control; then the matrix's **only click**,
in the End at EMA (−100,1,−100) for a fresh `Point A: -100 1 -100`
(dimension asserted, EMA stone read back), followed by Overworld
re-entry (dimension asserted, YA/YB read back, centre aim, **no click
on the re-entry aim**) read RED **exactly 0**, every other saturated
family 0, brown 0. The click-time dimension reset (`apply_click`,
`src/lib.rs:102-107`) retagged/cleared the Overworld-tagged finished
session to an unfinished End one on both halves, and `draws_in`
(`src/lib.rs:62-64`, `:281-283`) gated the draw in the End while
keeping the session for the no-click return. **No `src/` or package
byte changed**: `measurements.hmod` **0.2.7**, **35,767 B**, sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`
(before and after, recomputed on disk; two fresh package builds
reproduce it byte-identically). Only `tools/e2e.sh` (the allnegative
leg's new overworldfinished matrix, not packaged) changed. Version
stays 0.2.7. Nothing was published.

**Expected counts (stated before playing, in the harness echo and
comments).** Overworld finished control (same run, finished YA→YB in
the Overworld, stand −102.5,−60,−94.5 aimed at the centre, no click):
RED **≥ 40** — measured 1885 (the allnegative finished frame this run
measured 1774 from the identical stand). End away (same XZ on a built
End floor, dimension asserted `minecraft:the_end`, aim at the actual
centre, **no click on the aim**): RED and cyan **exactly 0**, every
other saturated family 0. Overworld return (dimension asserted,
YA/YB read back, centre aim, **no click**): RED **≥ 40** comparable —
measured 2378. Twin re-entry (after the intervening End click, same
stand read back, centre aim, **no click on the re-entry aim**): RED
**exactly 0**, every other saturated family 0 — Stays ≥ 40 anywhere
here is a defect, asserted by name (`OVERWORLD-FINISHED CONTROL
MISSING`, `OVERWORLD-FINISHED BOX DREW IN THE END`,
`OVERWORLD-FINISHED BOX DID NOT RETURN`, `OVERWORLD-FINISHED BOX
REDREW AFTER THE INTERVENING CLICK`: TDD fix + bump). None measured.
Bars: twin End click `Point A: -100 1 -100` (parsed, asserted);
control/away/return aims the finish `Distance: 7.3 …` or empty
(60-tick overlay expired — measured empty on all three); twin aim
the End `Point A: -100 1 -100` or empty — never the finish
`Distance:` on the twin aim.

**Deviation, stated (End `min_y`).** The brief's literal "same coords"
stand (y=−60) cannot exist in the End: its `min_y` is 0 at this pin
(`dimension_type.rs:227`; the negative-Y slice measured setblocks
below 0 not holding and the player falling out of the world). The
away frame therefore stands at the **same XZ** on a built End floor
(`fill` stone −111..−94 at y=0, EMA stone at (−100,1,−100) read back
with the stand-under and floor stones before the aim) and aims at the
**actual** centre [−102.0,−58.5,−102.0] from ≈61 blocks above it. This
stays fail-capable: an ungated box would still draw there
(`WorldDepth::ThroughWalls`, and past 48 blocks the width-10 far
width applies), so RED exactly 0 in the End discriminates the gate.
The twin click likewise lands on EMA (−100,1,−100) — YA's XZ in the
End at a legal y — rather than the literal YA coords.

**Sequencing vs restore (stated in the harness).** The matrix runs
**after** the allnegative finished frame and **before** that leg's
restore removes YA/YB, so YA/YB are read back before every Overworld
aim; the twin's intervening End click is sequenced **after** the
no-click return frame, so the return contrast stands earlier in the
same run (clicking earlier would destroy the finished session the
return measures). The restore then runs explicitly — teleport to the
Overworld YA stand, sneak-click YA, remove YB/YA and the End away
platform (EMA stone and built floor), restart `Point A: 100 64 100` —
with its clear bar adapted to the post-twin state and stated in the
harness: the twin's End click already retagged/cleared the finished
box, and this sneak-click's click-time dimension change clears the
End-tagged unfinished A before the pop, so it reads
`No measurement to clear` (asserted, measured), not
`Measurement cleared`.

**Harness.** The allnegative leg gained the matrix between its
finished-frame counts and its SELFTEST/default verdicts (so the leg's
own SELFTEST branch asserts all six frames < 40 if reached): a
control capture re-reading YA/YB/floor at the proven finished stand,
the End away capture (polled dimension entry, built floor + EMA,
read-backs polled after teleporting onto the floor), the no-click
return (polled dimension entry, YA/YB read back), the twin End click
at EMA (dimension asserted, EMA read back by poll), and the twin
re-entry (polled dimension entry, YA/YB read back) — every capture
with the bounded pose retry (re-aim + short wait, ≤6 captures, final
frame asserted with unchanged thresholds; none needed — first
captures brown=0).

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview (aim YB, no click): RED **1700**; finished (clicked YB): RED **1774**; **Overworld control** (dimension `minecraft:overworld` asserted, YA/YB/floor read back stone before aim, stand −102.5,−60,−94.5 aimed at centre [−102.0,−58.5,−102.0], **no click**, bar empty): RED **1885**, every other saturated family 0, brown 0; **End away** (dimension `minecraft:the_end` asserted, EMA/stand/floor read back stone before aim, same XZ on built End floor aimed at the actual centre, **no click on the aim**, bar empty): RED **0 exactly**, cyan **0 exactly**, every other saturated family 0, brown 0; **no-click Overworld return** (dimension asserted, YA/YB/floor read back before aim, centre aim, **no click**, bar empty): RED **2378**, every other saturated family 0, brown 0; **twin End click** (dimension asserted, EMA (−100,1,−100) read back stone, click EMA): bar **`Point A: -100 1 -100`**; **twin Overworld re-entry** (dimension asserted, YA/YB/floor read back before aim, centre aim, **no click on the re-entry aim**, bar empty): RED **exactly 0**, every other saturated family 0, brown 0; restore bars `No measurement to clear` (post-twin adapted clear) → `Point A: 100 64 100`, YB/YA and the End away platform removed; same run re-proves dimpreview (preview cyan 1094, End aim 0, return 1624, endfin control 3748 / Nether 0 / re-entry 4909, endfintwin 0), dimreset (preview cyan 1246, finished cyan 1354), dimbox (pre-click 0, return 2807, after-click 0, twin 0), nether and every prior leg, far-width (mid 478 at 44.2 blocks vs far 1308 at 52.1 blocks, > 1.5×), plus the carried recipe (3 gray wool / 1 iron ingot / 2 yellow wool consumed, grid empty) |
| inverted | `SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | dimpreview every frame cyan **0** (`FAIL: SELFTEST: the dimpreview draw was skipped and no frame carried CYAN …`) — the leg's own SELFTEST exit pre-empts the allnegative branch, as in every slice since dimpreview was inserted first |
| inverted (guard) | `MEASUREMENTS_SKIP_DIMPREVIEW=1 SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | dimpreview skipped (precondition identical: only End A (100,64,100) committed, exactly the state the offscreen leg leaves and the dimreset leg expects); dimreset preview/finished cyan 0/0, dimbox pre-click/return/after/twin cyan 0/0/0/0 (`FAIL: SELFTEST: the dimreset draw was skipped …`) — the endfinishedtwin guard precedent |

Vision (all frames opened with `read`; the copied evidence frames
recount exactly with `count-colours.py` — 1885/0/2378/0 default):
`box-overworldfinished-control-default.png` (329,774 B, sha256
`6ca93ae7…7582`) shows the dark sealed Overworld cavity with the thin
RED finished AABB and RED `6`/`6`/`3` labels, crosshair at the centre
— the box present **in the Overworld where it was finished**;
`box-overworldfinished-end-default.png` (139,606 B, sha256
`5c187fce…c55c8e`) looks steeply down at the built End stone floor
(chat naming the 324-block fill, the EMA setblock and the
−102.5,2,−94.5 teleport) with **no box at all**;
`box-overworldfinished-return-default.png` (155,436 B, sha256
`97697b26…40c4`) is the same Overworld cavity/stand/camera as the
control (chat naming the End sojourn then the −102.5,−58 return
teleport) with the RED AABB again; the twin frame
(`box-overworldfinished-twin-default.png`, 153,123 B, sha256
`bc50daf5…e466`) is the same cavity/stand/camera (chat naming the
−99.5,1,−98.5 End click stand) with **no box at all**. The selftest
exit-leg frames (`box-dimpreview-preview-selftest.png`,
`box-dimpreview-endfintwin-selftest.png`) are the same scenes/cameras
with neither cyan box. Logs and frames:
`../_shared/evidence/measurements/overworldfinished/`
(`e2e-overworldfinished-{default,selftest,skip-selftest}.log`,
`sdk-*.log`, the four overworldfinished PNGs plus the run's
allnegative pair).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit
0 (0.2.7, sha above); `fits … --build 11cd443…` exit 0
(`11cd443  made for`); two package builds, byte-identical to the
file on disk. `BUILD_LOCAL` was unset for test/clippy/fmt and all
three e2e legs (forwarded); it was set scoped to the package
`build`/`check`/`fits` steps only, with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

The pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0.

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — dimbox slice (0.2.7) |
| Unfinished preview drawn only in its own dimension — between teleport and first click | `tested` — dimpreview slice (evidence-only, 0.2.7) |
| Unfinished preview **returns** on teleport back to its own dimension (gate is draw-only) | `tested` — returntrip slice (evidence-only, 0.2.7) |
| Finished box **returns** on teleport back to its own dimension (gate is draw-only for finished boxes) | `tested` — finishedreturn slice (evidence-only, 0.2.7) |
| Finished box does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — finishedtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — previewtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does not return after an intervening click at **distinct coordinates** (A≠target, so zero-length cannot explain the 0) | `tested` — distincttwin slice (evidence-only, 0.2.7) |
| Unfinished **End-tagged** preview **returns on re-entry to the End** after a no-click Nether sojourn (the symmetric returntrip, End-tagged) | `tested` — endreentry slice (evidence-only, 0.2.7) |
| **End-tagged finished** box **returns on re-entry to the End** after a no-click Nether sojourn (the symmetric finishedreturn, End-tagged) | `tested` — endfinishedreturn slice (evidence-only, 0.2.7) |
| **End-tagged finished** box does **not** return after an intervening **Nether** click (the symmetric finishedtwin, End-tagged) | `tested` — endfinishedtwin slice (evidence-only, 0.2.7) |
| **Overworld-tagged finished** box draws in its own dimension, is gated in the End, **returns** on no-click Overworld re-entry, and does **not** return after an intervening **End** click (the third-tag finished cell — this slice) | `tested` — this slice (evidence-only, 0.2.7 unchanged): Overworld control RED 1885 (finished YA→YB in the Overworld, centre aim, no click) → End away RED/cyan **exactly 0** (same XZ on a built End floor — the literal y=−60 stand cannot exist in the End, `min_y` 0 — aimed at the actual centre, no click) → no-click Overworld return RED **2378** (the contrast, same stand, YA/YB read back) → intervening End click at EMA (−100,1,−100) → fresh `Point A: -100 1 -100` → Overworld re-entry (dimension asserted, YA/YB read back, centre aim, **no click on the re-entry aim**) RED **exactly 0**, every other saturated family 0; the matrix ran before the restore removed YA/YB, whose adapted sneak-clear reads `No measurement to clear`; `SELFTEST=1` every frame 0 at the exit legs (`FAIL`/`EXIT:1`), plus the `MEASUREMENTS_SKIP_DIMPREVIEW=1` guard |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.7.

## Next slice

The finished-box row of the dimension matrix is now complete for all
three vanilla tags (Nether-, End- and Overworld-tagged, return and
twin each), but the **Overworld-tagged unfinished preview** is the
one cell never teleported: the allnegative leg's preview (YA committed,
aim at YB without clicking, RED frame in the Overworld) has only ever
been drawn in its own dimension. Assertion (evidence-only; no `src/`
change expected): in the allnegative leg under `CONFIGURED=2`, before
clicking YB to finish, aim at YB's centre **without clicking** from
the proven preview stand (control: RED **≥ 40**, bar only
`Point A: -100 -60 -100`); teleport to the End at the same XZ on the
built End floor from this slice (dimension asserted
`minecraft:the_end`, EMA/stand/floor read back) and aim at the actual
YB centre [−105,−57.5,−105] **without clicking**: RED and cyan
**exactly 0**; teleport **back** to the Overworld preview stand
(dimension asserted, YA/YB read back) and aim at YB **without
clicking**: RED **≥ 40** again, comparable to the preview control
(return), bar still only `Point A: -100 -60 -100`; then click in the
**End** at EMA (−100,1,−100) for a fresh `Point A:` and teleport back
to the Overworld preview stand, aim at YB **without clicking**: RED
**exactly 0** (the twin); then click YB to finish as today. The
matrix must run **before** the finished-frame clicks and the restore
removal, with YA/YB read back before every aim, and the state
restored for the finished leg stated in the harness. `SELFTEST=1`
every frame 0 (`FAIL`/`EXIT:1`). Logic tier. (Separately, the manifest
description still says the original "reports as text instead",
superseded in 0.2.3 — left for the publishing slice, as every slice
since has recorded.)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — Overworld-tagged unfinished preview return + twin matrix (evidence-only, 2026-12-12, SDK 11cd443)

Proves the overworldfinished slice's `## Next slice` gap in game: an
**Overworld-tagged unfinished preview** (only YA (−100,−60,−100)
committed, aiming at YB (−105,−58,−105) without clicking) draws RED
in its own dimension, is gated to exactly 0 in the End, returns on
no-click Overworld re-entry, and does not return after an intervening
End click. The same-run control (the allnegative preview frame:
preview stand (−104.5,−59,−100.5) aimed at YB, **no click**, bar only
`Point A: -100 -60 -100`) read RED **1739**; the End away frame
(dimension asserted `minecraft:the_end`, End EMA/stand/floor read
back, aim at the actual YB centre [−105,−57.5,−105], **no click**) read
RED and cyan **exactly 0**; the no-click Overworld return (dimension
asserted `minecraft:overworld`, YA/YB read back, aim YB, **no click**)
read RED **1907**; and after the matrix's only intervening click — in
the End at EMA (−100,1,−100), fresh `Point A: -100 1 -100` — the
Overworld twin frame (dimension asserted, YA/YB read back, aim YB,
**no click**) read RED **exactly 0**. The click-time dimension reset
(`apply_click`, `src/lib.rs:102-116`) retagged/cleared the
Overworld-tagged unfinished session, and `draws_in`
(`src/lib.rs:62-64`, `:281-283`) gated the draw in the End while
keeping the session for the return. **No `src/` or package byte
changed**: `measurements.hmod` **0.2.7**, **35,767 B**, sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`
(before and after, recomputed on disk; two fresh package builds
reproduce it byte-identically). Only `tools/e2e.sh` (the allnegative
leg's new overworldpreview matrix, not packaged) changed. Version
stays 0.2.7. Nothing was published.

**Expected counts (stated before playing, in the harness echo and
comments).** Preview control (same run, only YA committed in the
Overworld, aim YB, no click): RED **≥ 40**, bar only
`Point A: -100 -60 -100` (never a Distance) — measured 1739. End away
(same XZ on a built End floor, dimension asserted, EMA/stand/floor
read back before the aim, aim at the actual YB centre, **no click on
the aim**): RED and cyan **exactly 0**, every other saturated family
0 — stays ≥ 40 is a defect (asserted by name,
`OVERWORLD-PREVIEW DREW IN THE END`). None measured. Overworld return
(same preview stand back in the Overworld, dimension asserted, YA/YB
read back before the aim, aim YB, **no click**): RED **≥ 40**
comparable — measured 1907 (asserted by name,
`OVERWORLD-PREVIEW DID NOT RETURN` if < 40). Twin re-entry (after the
intervening End click at EMA, same stand read back, aim YB, **no click
on the re-entry aim**): RED **exactly 0**, every other saturated
family 0 (asserted by name, `OVERWORLD-PREVIEW REDREW AFTER THE
INTERVENING CLICK` if > 0). None measured. Bars measured: control
only `Point A: -100 -60 -100`; End away aim empty (60-tick overlay
expired); return aim empty; twin End click `Point A: -100 1 -100`;
twin aim `Point A: -100 1 -100` — never a `Distance:` on any aim.

**Deviation, stated (End `min_y`).** As in the overworldfinished
slice, the brief's literal same-coords stand (y=−58/−60) cannot exist
in the End: its `min_y` is 0 at this pin (`dimension_type.rs:227`).
The away frame therefore stands at the **same XZ** on a built End
floor (`fill` stone −111..−94 at y=0, EMA stone at (−100,1,−100) read
back with the stand-under and floor stones before the aim) and aims
at the **actual** YB centre [−105,−57.5,−105] from ≈61 blocks above
it. This stays fail-capable: an ungated preview would still draw
there (`WorldDepth::ThroughWalls`, and past 48 blocks the width-10
far width applies), so RED exactly 0 in the End discriminates the
gate. The twin click likewise lands on EMA (−100,1,−100) — YA's XZ in
the End at a legal y — rather than the literal YA coords.

**Sequencing vs finish/restore (stated in the harness).** The matrix
runs **after** the allnegative preview frame (which is its control —
same session, same stand/aim, bar asserted there) and **before** the
YB finish click and the restore removal, so YA/YB stand exactly as
built and are read back before every Overworld aim; the twin's
intervening End click is sequenced **after** the no-click return
frame, so the return contrast stands earlier in the same run. The
twin click retags/clears the unfinished YA session on both halves, so
the finished leg's unfinished state is restored explicitly by
re-committing YA in the Overworld (fresh `Point A: -100 -60 -100`
asserted — this click-time dimension change clears the End-tagged
unfinished EMA before starting clean) before clicking YB to finish
exactly as before (`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)` asserted).
The finished frame and the overworldfinished matrix that follows run
unchanged on that restored state; the restore then runs as before.

**Harness.** The allnegative leg gained the matrix between its
preview-frame pose retry and its YB finish click: the End away
capture (polled dimension entry, built floor + EMA, read-backs polled
after teleporting onto the floor), the no-click return to the preview
stand (polled entry, YA/YB read back, `looking-at` pos
`[-105,-58,-105]` asserted), the twin End click at EMA (polled entry,
dimension asserted, EMA read back by poll), the twin frame (polled
entry, YA/YB read back, looking-at asserted), and the
restore-for-finish YA re-commit above — every capture with the
bounded pose retry (re-aim + short wait, ≤6 captures, final frame
asserted with unchanged thresholds; none needed — first captures
brown=0). PNG variables are `OVERWORLDPREVIEW_*` (never another leg's
names); the control frame is the run's allnegative preview capture.

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | **preview control** (aim YB, no click, bar only `Point A: -100 -60 -100`): RED **1739**, every other saturated family 0, brown 0; **End away** (dimension `minecraft:the_end` asserted, EMA/stand/floor read back stone before aim, same XZ on built End floor aimed at the actual YB centre [−105,−57.5,−105], **no click on the aim**, bar empty): RED **0 exactly**, cyan **0 exactly**, every other saturated family 0, brown 0; **no-click Overworld return** (dimension asserted, YA/YB/floor read back before aim, crosshair on YB `[-105,-58,-105]`, **no click**, bar empty): RED **1907**, every other saturated family 0, brown 0; **twin End click** (dimension asserted, EMA (−100,1,−100) read back stone, click EMA): bar **`Point A: -100 1 -100`**; **twin Overworld frame** (dimension asserted, YA/YB/floor read back before aim, crosshair on YB, **no click on the re-entry aim**, bar `Point A: -100 1 -100`): RED **exactly 0**, every other saturated family 0, brown 0; restore-for-finish re-commit bar `Point A: -100 -60 -100`; then YB finish `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`, finished RED **1793**; same run re-proves dimpreview (preview cyan 1094, End aim 0, return 1990, endfin control 3748 / Nether 0 / re-entry 5000, endfintwin 0), dimreset (preview cyan 1294, finished cyan 1201), dimbox (pre-click 0, return 2928, after-click 0, twin 0), nether (cyan 1022/1186), the overworldfinished matrix (control RED 2900, End away 0, return 2215, twin 0), far-width and every prior leg, plus the carried recipe (3 gray wool / 1 iron ingot / 2 yellow wool consumed, grid empty) |
| inverted | `SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | dimpreview every frame cyan **0** (`FAIL: SELFTEST: the dimpreview draw was skipped and no frame carried CYAN …`) — the exit leg's own verdict pre-empts the allnegative branch, as in every slice since dimpreview was inserted first |
| inverted (guard) | `MEASUREMENTS_SKIP_DIMPREVIEW=1 SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | dimpreview skipped (precondition identical: only End A (100,64,100) committed, exactly the state the offscreen leg leaves and the dimreset leg expects); dimreset preview/finished cyan 0/0, dimbox pre-click/return/after/twin cyan 0/0/0/0 (`FAIL: SELFTEST: the dimreset draw was skipped …`) — the overworldfinished guard precedent |

Vision (all frames opened with `read`; the copied evidence frames
recount exactly with `count-colours.py` — 1739/0/1907/0 default):
`box-allnegative-preview-default.png` (213,550 B, sha256
`f0bcf4e8…ffab`) shows the dark sealed Overworld cavity with thin RED
preview edges running back from the crosshair on YB's stone and a red
`6` label, the fading `Point A: -100 -60 -100` bar behind the chat
band — the preview present **in the Overworld where YA was
committed** (this frame is the matrix control);
`box-overworldpreview-end-default.png` (178,912 B, sha256
`ef294da4…86d0`) looks steeply down at the built End stone floor
(chat naming the 324-block fill, the −100,1,−100 EMA setblock and the
−102.5,2,−94.5 teleport) with **no box at all**;
`box-overworldpreview-return-default.png` (124,807 B, sha256
`8b51a014…498b7`) is the same cavity/stand/camera as the control
(chat naming the End sojourn then the −104.5,−59,−100.5 return
teleport) with the RED preview edges and `6` label again; the twin
frame (`box-overworldpreview-twin-default.png`, 118,803 B, sha256
`c1022610…b5cb8`) is the same cavity/stand/camera (chat naming the
−99.5,1,−98.5 End click stand, fading `Point A: -100 1 -100` bar)
with **no box at all**. The selftest exit-leg frame
(`box-dimpreview-preview-selftest.png`, 381,029 B) is the sealed
Nether cavity with the crosshair on NB's stone and neither cyan box.
Logs and frames:
`../_shared/evidence/measurements/overworldpreview/`
(`e2e-overworldpreview-{default,selftest,skip-selftest}.log`,
`sdk-*.log`, the three overworldpreview PNGs plus the run's
allnegative pair and dimpreview/dimreset selftest frames). No
attempt was discarded — the default run was green first time.

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit 0
(0.2.7, sha above); `fits … --build 11cd443…` exit 0 (`11cd443 made
for`); two package builds, byte-identical to the file on disk.
`BUILD_LOCAL` was unset for test/clippy/fmt and all three e2e legs
(forwarded); it was set scoped to the package `build`/`check`/`fits`
steps only, with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`. The
pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0.

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — dimbox slice (0.2.7) |
| Unfinished preview drawn only in its own dimension — between teleport and first click | `tested` — dimpreview slice (evidence-only, 0.2.7) |
| Unfinished preview **returns** on teleport back to its own dimension (gate is draw-only) | `tested` — returntrip slice (evidence-only, 0.2.7) |
| Finished box **returns** on teleport back to its own dimension (gate is draw-only for finished boxes) | `tested` — finishedreturn slice (evidence-only, 0.2.7) |
| Finished box does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — finishedtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — previewtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does not return after an intervening click at **distinct coordinates** (A≠target, so zero-length cannot explain the 0) | `tested` — distincttwin slice (evidence-only, 0.2.7) |
| Unfinished **End-tagged** preview **returns on re-entry to the End** after a no-click Nether sojourn (the symmetric returntrip, End-tagged) | `tested` — endreentry slice (evidence-only, 0.2.7) |
| **End-tagged finished** box **returns on re-entry to the End** after a no-click Nether sojourn (the symmetric finishedreturn, End-tagged) | `tested` — endfinishedreturn slice (evidence-only, 0.2.7) |
| **End-tagged finished** box does **not** return after an intervening **Nether** click (the symmetric finishedtwin, End-tagged) | `tested` — endfinishedtwin slice (evidence-only, 0.2.7) |
| **Overworld-tagged finished** box draws in its own dimension, is gated in the End, **returns** on no-click Overworld re-entry, and does **not** return after an intervening **End** click (the third-tag finished cell) | `tested` — overworldfinished slice (evidence-only, 0.2.7) |
| **Overworld-tagged unfinished preview** draws in its own dimension, is gated in the End, **returns** on no-click Overworld re-entry, and does **not** return after an intervening **End** click (the third-tag unfinished cell — this slice) | `tested` — this slice (evidence-only, 0.2.7 unchanged): preview control RED 1739 (only YA committed, aim YB, no click, bar only `Point A: -100 -60 -100`) → End away RED/cyan **exactly 0** (same XZ on a built End floor — the literal y=−60 stand cannot exist in the End, `min_y` 0 — aimed at the actual YB centre, no click) → no-click Overworld return RED **1907** (same preview stand, YA/YB read back, aim YB, no click) → intervening End click at EMA (−100,1,−100) → fresh `Point A: -100 1 -100` → Overworld twin frame (dimension asserted, YA/YB read back, aim YB, **no click on the re-entry aim**) RED **exactly 0**, every other saturated family 0; YA then explicitly re-committed in the Overworld to restore the finished leg (`Point A: -100 -60 -100`), YB clicked to finish (`Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`), finished RED 1793; `SELFTEST=1` every frame 0 at the exit legs (`FAIL`/`EXIT:1`), plus the `MEASUREMENTS_SKIP_DIMPREVIEW=1` guard. **Dimension matrix complete as framed: every vanilla tag (Nether, End, Overworld) × kind (unfinished preview, finished box) now has own-dimension draw, away-0, no-click-return and post-intervening-click-0 frames** — one directional variant remains (the End-tagged unfinished twin, next slice) |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.7.

## Next slice

The matrix is complete as framed (every tag × kind cell has
own-dimension draw, away-0, no-click-return and post-click-0), but one
**directional variant** is unproven: the **End-tagged unfinished
preview twin**. The distincttwin slice proved an End-tagged preview
reads cyan 0 in the Nether (away), and endreentry proved it returns
to the End with no click (cyan 1509–2029) — but nothing proves it
stays gone in the End after an *intervening Nether click* retags the
session (the previewtwin/finishedtwin pattern, End-tagged). Assertion
(evidence-only; no `src/` change expected): in the dimpreview leg
under `CONFIGURED=2`, after the endreentry frame — teleport to the
Nether NA click stand (−99.5,1,−98.5, dimension asserted
`minecraft:the_nether`, Nether NA stone read back), click NA for a
fresh `Point A: -100 1 -100`, teleport **back** to the End preview
stand (−104.5,2,−100.5, dimension asserted `minecraft:the_end`, End
NA/NB stones read back before the aim), aim the End NB stone
(−105,3,−105) **without clicking**: cyan must be **exactly 0**
(contrast the endreentry no-click return, cyan 1509–2029 from this
identical stand); then restore explicitly (sneak-clear the
Nether-tagged fresh A where it stands or adapt the endfin pre-clear
bar to the post-twin state — stated in the harness — restart
`Point A: 100 64 100`, remove the End platform). `SELFTEST=1` every
frame 0 (`FAIL`/`EXIT:1`). Logic tier. (Separately, the manifest
description still says the original "reports as text instead",
superseded in 0.2.3 — left for the publishing slice, as every slice
since has recorded.)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — End-tagged unfinished preview does not return after the intervening Nether click: the End preview twin (evidence-only, 2026-12-13, SDK 11cd443)

Proves the overworldpreview slice's `## Next slice` gap in game: the
last directional variant of the unfinished-preview matrix. After the
endreentry frame (End-tagged unfinished A at NA's coords kept across
a no-click Nether sojourn, aim End NB, cyan **1696** this run —
inside the 1509–2029 prior range, from the identical
(−104.5,2,−100.5) stand), teleporting to the Nether NA click stand
(−99.5,1,−98.5, dimension asserted `minecraft:the_nether`, Nether NA
stone read back as stone) and clicking NA (−100,1,−100) read a fresh
`Point A: -100 1 -100` — the click-time dimension reset
(`apply_click`, `src/lib.rs:102-116`) retagging/clearing the
End-tagged unfinished session to an unfinished Nether one on both
halves. Teleporting **back** to the identical End preview stand
(dimension asserted `minecraft:the_end`, End NA/NB/stand/floor stones
read back as stone **before** the aim, crosshair on the End NB stone
(−105,3,−105), **no click on the re-entry aim**, bar the Nether
`Point A: -100 1 -100`) read cyan **exactly 0**, every other saturated
family 0, brown 0 — contrast the no-click endreentry return, cyan
1696, from this identical stand measured just before in the same run.
**No `src/` or package byte changed**: `measurements.hmod` **0.2.7**,
**35,767 B**, sha256
`e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`
(recomputed on disk before and after; two fresh package builds
reproduce it byte-identically). Only `tools/e2e.sh` (the dimpreview
leg's new cycle after the endreentry frame, not packaged) changed.
Version stays 0.2.7. Nothing was published.

**Expected counts (stated before playing, in the harness echo and
comments).** End re-entry (same run, no click since the End NA click,
aim End NB): cyan **≥ 40** — measured 1696 (1509–2029 in prior
slices). Twin Nether click at NA (−100,1,−100): fresh
`Point A: -100 1 -100` bar, parsed and asserted. Twin End re-entry
after that click (dimension asserted `minecraft:the_end`, End
NA/NB/stand/floor read back as stone **before** the aim, aim End NB,
**no click on the re-entry aim**): cyan **exactly 0**, every other
saturated family **0** (brown < 40 pose threshold; measured brown=0)
— contrast the no-click re-entry ≥ 40 (1696) from the identical
stand measured just before in the same run. Stays ≥ 40 is a defect
(the intervening click did not retag/clear), asserted by name
(`END-PREVIEW REDREW AFTER THE INTERVENING CLICK`: TDD fix + bump).
None measured. Bars: End NA click `Point A: -100 1 -100`; in-End aim
that string (read it); distinct return aim empty (60-tick expiry);
endreentry aim empty (read empty); twin Nether click
`Point A: -100 1 -100`; twin aim that string (read it) — never a
`Distance:` on either aim.

**Sequencing vs restore (stated in the harness).** The twin leg runs
**after** the endreentry no-click re-entry frame (so its ≥ 40
contrast stands earlier in the same run; inserting the intervening
click any earlier would destroy the End-tagged session the re-entry
measures) and **before** the endfinishedreturn cycle. The restore is
explicit and adapted to the post-twin state, stated in the harness:
the endfin pre-clear sneak-clicks the End NA stone, whose click-time
dimension change clears the twin's Nether-tagged fresh A before the
pop, so it reads `No measurement to clear` (asserted, measured) —
then End NA is clicked fresh for the finished cycle. The final
restore (after the endfintwin cycle) is unchanged in shape: sneak-pop
reading `No measurement to clear`, restart `Point A: 100 64 100`,
remove the End platform including the NA and stand stones.

**Harness.** The dimpreview leg gained the twin as a new cycle
immediately after the endreentry frame's pose-retry captures (so the
returntrip, previewtwin, distincttwin, endreentry proofs stand
unchanged earlier in the same run): teleport to the Nether NA stand
(polled dimension entry, NA stone read back by poll), click NA,
teleport back to the End preview stand (polled dimension entry,
NA/NB/stand/floor read back by poll), aim the End NB stone **without
clicking** (`looking-at` pos `[-105,3,-105]` asserted, dimension
asserted, bounded pose retry; none needed in the green run — first
capture brown=0). The frame is parsed and asserted in both branches:
default requires endreentry ≥ 40 (named, predecessor leg), twin
exactly 0 with every other saturated family exactly 0; SELFTEST
requires every frame < 40. No discarded attempt: the default run was
green first time. (The prior spawn of this slice had already written
this harness cycle and run the test/clippy ladder before dying; those
logs were replaced by fresh re-runs of the same ladder this run.)

| Leg | Command | Result | Parsed frames |
|---|---|---|---|
| default | `CONFIGURED=2 launcher-game.sh run measurements` | `PASS` + `EXIT:0` | preview control (Nether, aim NB, no click): cyan **1105**; End aim cyan **0**; no-click returntrip return cyan **2329**; NB click `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; previewtwin post-click return cyan **0 exactly** (bar `Point A: -105 3 -105`); distinct in-End control cyan **1621**; distinct post-click return cyan **0 exactly** (bar empty, A≠NB); **endreentry** (dimension `minecraft:the_end` asserted, NA/NB read back before the aim, no click, bar empty) cyan **1696**; **twin Nether click** (dimension `minecraft:the_nether` asserted, Nether NA stone read back, click NA (−100,1,−100)): bar `Point A: -100 1 -100`; **endpreviewtwin End re-entry** (teleport back to (−104.5,2,−100.5), dimension `minecraft:the_end` asserted, NA/NB/stand/floor read back stone **before the aim**, crosshair on End NB `[-105,3,-105]`, **no click on the re-entry aim**, bar `Point A: -100 1 -100` read): cyan **exactly 0**, every other saturated family 0, brown 0; adapted endfin pre-clear `No measurement to clear`; **End NA** `Point A: -100 1 -100`; **End NB finish** `Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)`; **End finished control** cyan **4545**; **endfin Nether centre aim** cyan **0 exactly**; **no-click End re-entry** cyan **5085**; **endfintwin End re-entry** cyan **exactly 0** (bar empty); restore bar `No measurement to clear` → `Point A: 100 64 100`; same run re-proves dimreset (preview cyan 1246, finished cyan 1201), dimbox (pre-click 0, no-click return 2807, after-click 0, post-click twin 0), nether (cyan 1025/1186) and every prior leg plus the carried recipe (3/1/2 consumed, grid empty) |
| inverted | `SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | preview control cyan **0**; End aim cyan **0**; no-click return cyan **0**; twin cyan **0**; distinct End control cyan **0**; distinct return cyan **0**; End re-entry cyan **0**; End-preview twin re-entry cyan **0**; End finished control cyan **0**; End-finished Nether centre aim cyan **0**; End-finished re-entry cyan **0**; End-finished twin re-entry cyan **0**, every other saturated family < 40 in all twelve frames (twin frame brown=3, < 40) (`FAIL: SELFTEST: the dimpreview draw was skipped and no frame carried CYAN …`) |
| inverted (guard) | `MEASUREMENTS_SKIP_DIMPREVIEW=1 SELFTEST=1 CONFIGURED=2 launcher-game.sh run measurements` | `FAIL` + `EXIT:1` | dimpreview skipped (precondition identical: only End A (100,64,100) committed, exactly the state the offscreen leg leaves and the dimreset leg expects); dimreset preview/finished cyan 0/0, dimbox pre-click/return/after/twin cyan 0/0/0/0 (`FAIL: SELFTEST: the dimreset draw was skipped …`) — the endfinishedtwin guard precedent |

Vision (all 24 frames opened with `read`; recounts with
`count-colours.py` on the copied evidence frames reproduce the log
counts exactly — 1696/0 default, 0 selftest):
`box-dimpreview-endreentry-default.png` (893,676 B, sha256
`a7984405…33802`) shows the End platform in the void with the NB
stone centre-screen, crosshair on it and the thin cyan preview edges
and a cyan `6` label **back**;
`box-dimpreview-endpreviewtwin-default.png` (897,010 B, `dba96145…8a8`)
is the **same End platform/stand/camera** (its chat naming the
−99.5,1,−98.5 Nether teleport between the repeated −104.5,2,−100.5
End teleports) with **no box at all** — the larger NB stone and the
platform are there, the cyan AABB is gone.
`box-dimpreview-distinct-end-default.png` (883,396 B, `e76317e3…96d`)
shows the same End platform with the cyan preview and `6` label
present (the in-End control);
`box-dimpreview-distinct-default.png` (378,965 B, `32715fee…cc`) is
the sealed Nether cavity/stand with **no box at all**; the preview
(385,978 B) and return (402,429 B) defaults likewise show the cyan
preview present. All twelve selftest frames (endreentry 900,849 B;
endpreviewtwin 900,377 B, sha256 `b7ee8572…c6`) are the same
scenes/cameras with neither box. Logs and frames:
`../_shared/evidence/measurements/endpreviewtwin/`
(`e2e-endpreviewtwin-{default,selftest,skip-selftest}.log`,
`sdk-*.log`, both dimpreview PNG duodecets — twelve frames a leg).

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**; clippy `-D warnings` exit 0; `cargo fmt --check` (both
sources) exit 0; `cargo horizon-mod check` exit 0 (198 items, made
for 11cd443, native + wasm32 legs); `check measurements.hmod` exit
0 (0.2.7, sha above); `fits … --build 11cd443…` exit 0
(`11cd443 made for`); two package builds, byte-identical to the
file on disk. `BUILD_LOCAL` was unset for test/clippy/fmt and all
three e2e legs (forwarded); it was set scoped to the package
`build`/`check`/`fits` steps only, with
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel`.

The pre-existing empty `repin-11cd443/e2e-recipe-selftest.log` was
regenerated genuinely this slice (`RECIPE_SELFTEST=1` →
`FAIL`/`EXIT:1`, correct layout crafted `tape_measure x1`).

Gates: `check-slice.py measurements --strict` exit 0;
`check-e2e-logs.py measurements --strict` exit 0 (after the recipe
regen).

### Coverage

| Family | Status |
|---|---|
| Dimension-change session reset (server + client mirror) | `tested` — dimreset slice (0.2.6) |
| Finished box drawn only in its own dimension — between teleport and first click | `tested` — dimbox slice (0.2.7) |
| Unfinished preview drawn only in its own dimension — between teleport and first click | `tested` — dimpreview slice (evidence-only, 0.2.7) |
| Unfinished preview **returns** on teleport back to its own dimension (gate is draw-only) | `tested` — returntrip slice (evidence-only, 0.2.7) |
| Finished box **returns** on teleport back to its own dimension (gate is draw-only for finished boxes) | `tested` — finishedreturn slice (evidence-only, 0.2.7) |
| Finished box does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — finishedtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does **not** return after an intervening click in another dimension (the click retagged/cleared it) | `tested` — previewtwin slice (evidence-only, 0.2.7) |
| Unfinished preview does not return after an intervening click at **distinct coordinates** (A≠target, so zero-length cannot explain the 0) | `tested` — distincttwin slice (evidence-only, 0.2.7) |
| Unfinished **End-tagged** preview **returns on re-entry to the End** after a no-click Nether sojourn (the symmetric returntrip, End-tagged) | `tested` — endreentry slice (evidence-only, 0.2.7) |
| **End-tagged finished** box **returns on re-entry to the End** after a no-click Nether sojourn (the symmetric finishedreturn, End-tagged) | `tested` — endfinishedreturn slice (evidence-only, 0.2.7) |
| **End-tagged finished** box does **not** return after an intervening **Nether** click (the symmetric finishedtwin, End-tagged) | `tested` — endfinishedtwin slice (evidence-only, 0.2.7) |
| **Overworld-tagged finished** box draws in its own dimension, is gated in the End, **returns** on no-click Overworld re-entry, and does **not** return after an intervening **End** click (the third-tag finished cell) | `tested` — overworldfinished slice (evidence-only, 0.2.7) |
| **Overworld-tagged unfinished preview** draws in its own dimension, is gated in the End, **returns** on no-click Overworld re-entry, and does **not** return after an intervening **End** click (the third-tag unfinished cell) | `tested` — overworldpreview slice (evidence-only, 0.2.7) |
| **End-tagged unfinished preview** does **not** return after an intervening **Nether** click (the symmetric previewtwin, End-tagged, distinct coords) | `tested` — this slice (evidence-only, 0.2.7 unchanged): same-run no-click End re-entry cyan **1696** (aim End NB, no click) → intervening Nether click at NA (−100,1,−100) → fresh `Point A: -100 1 -100` → End re-entry (dimension `minecraft:the_end` asserted, End NA/NB stones read back as stone **before** the aim — sequenced after the no-click re-entry and before the endfinishedreturn cycle — crosshair on End NB, **no click on the re-entry aim**, bar `Point A: -100 1 -100`) cyan **exactly 0**, every other saturated family 0; adapted restore clear `No measurement to clear`; `SELFTEST=1` every frame 0 (`FAIL`/`EXIT:1`), plus the `MEASUREMENTS_SKIP_DIMPREVIEW=1` guard selftest reaching the dimreset/dimbox branch (`FAIL`/`EXIT:1`, precondition identical). **Matrix complete: every tag (Nether, End, Overworld) × kind (unfinished, finished) × outcome (own-dimension draw, away-0, no-click-return, post-intervening-click-0) now has a frame, including this directional End-tagged unfinished twin** |

No changelog entry: the package is unchanged (evidence-only slice; see the
2026-11-21 ruling in `AGENTS.md`). Version stays 0.2.7.

## Next slice

The dimension matrix is complete (every tag × kind cell, return and
twin each, including the End-tagged unfinished directional twin
proven above), so the remaining recorded item is the **publishing
slice's manifest-description rewrite**: the package description still
says the original "reports as text instead", superseded when the
drawn box landed in 0.2.3 and carried as a known item by every slice
since. Assertion (bytes change, so a new version — 0.2.8 expected; no
behaviour change): rewrite the `description` in `horizon-mod.toml`
to state the drawn AABB + axis labels and the action-bar readout as
they ship, rebuild the package twice byte-identically, `check` +
`fits` at pin `11cd443`, then prove in game under `CONFIGURED=2` that
the shipped binary is unchanged in behaviour — default leg
`PASS`/`EXIT:0` (drawn yellow box present in the default-config
frame, recipe crafted) and `SELFTEST=1` `FAIL`/`EXIT:1` (no box), run
via `ports/tools/launcher-game.sh run measurements` with
`BUILD_LOCAL` unset. Logic tier (package text only). (If the
maintainer prefers no new version for text alone, the rewrite rides
the next behaviour slice instead — state which in that brief.)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice — manifest description rewrite (0.2.8, 2026-12-13, SDK 11cd443)

Text-only publishing slice: the stale `description` in
`horizon-mod.toml` (unchanged since 0.2.3, still claiming the drawn
box is "reported as text instead") is rewritten to state the shipped
behaviour, and the version bumps to **0.2.8**. **No `src/` or content
byte changed** (`src/lib.rs` sha256
`28734fe7b10c24f96263793474c55f8f8bf52d2e3034cc87edf702c8d344b995` and
`src/runtime.rs` sha256
`6e8c00e9d470d0d4e7f334633aeea98d2d432ce636e069fa4502286d19a56b7e`
before and after, recomputed on disk); `id`, `name` and every other
manifest field are untouched. Package **0.2.8**, **35,992 B**, sha256
`f040b5e187433043ff6602dd0f3d0ab9ca96b775f06b9f89f532e521c26954a6`
(was 0.2.7 **35,767 B** `e7041d0ea2541b368a5cc852f1fcd47200398cb600c0537f104152dea11a8581`):
the byte difference is the manifest text alone (verified by the two
byte-identical rebuilds below from the unchanged tree).

**New description** (derived from the proven behaviour above, not
from the old text): tape measure points A then B by right-click; a
live box preview follows the crosshair from A before the second
click; the finished measurement is drawn in the world as a box
between the two points with per-axis size labels; the action bar
reports the Euclidean distance with the per-axis deltas;
shift-right-click removes the latest measurement; a box is drawn
only in the dimension where the measurement was taken (a no-click
teleport back shows it again, a click in another dimension starts a
new measurement there); the upstream draw settings (line colour,
text colour, text size, line width, yellow by default) are carried
in `config/measurements-client.toml`; the recipe is gray wool, an
iron ingot and yellow wool.

**Ladder (pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`, via
`build-slot.sh`):** `cargo +1.99.1 test --locked --offline` **48
passed**, clippy `-D warnings` exit 0 and `cargo fmt --check` (both
sources) exit 0, all with `BUILD_LOCAL` unset (forwarded); package
`build` x2, `check` and `fits` with `BUILD_LOCAL=1` scoped to those
steps only and
`HORIZON_SDK_BASE=ports/_shared/sdk/11cd443/channel` (the forwarded
remote `check` lacks the wasm32 target, the recorded reason):
`cargo horizon-mod check` exit 0 (198 items, made for 11cd443,
native + wasm32 legs), `check measurements.hmod` exit 0 (0.2.8,
sha above), `fits ... --build 11cd443...` exit 0 (`11cd443  made
for`), and the two package builds byte-identical (`cmp` clean,
`BUILD2_BYTE_IDENTICAL` in `../_shared/evidence/measurements/description/sdk-build.log`).
`verify-sdk-package.py measurements` exits 1 on one pre-existing
item only — the builder packs `Cargo.lock` (19 entries, the shape
this port has shipped since 0.2.0, 0.2.7 included); every other
check in it passes. Logs:
`../_shared/evidence/measurements/description/sdk-*.log`.

**In-game proof of unchanged behaviour** (`launcher-game.sh run
measurements`, `BUILD_LOCAL` unset):

| Leg | Command | Result |
|---|---|---|
| configured default | `CONFIGURED=2 ports/tools/launcher-game.sh run measurements` (`--rebuild` on the first attempt so the launcher compiled the 0.2.8 package) | `PASS` + `EXIT:0` on the third attempt — near RANDOM light_blue box 2968 px, and the carried recipe crafted parsed in the same run (result `measurements:tape_measure x1`; 3 gray wool / 1 iron ingot / 2 yellow wool consumed, grid empty, swapped-cell control empty) |
| inverted | `SELFTEST=1 CONFIGURED=2 ports/tools/launcher-game.sh run measurements` | `FAIL` + `EXIT:1` — `FAIL: SELFTEST: the dimpreview draw was skipped and no frame carried CYAN`, every dimpreview frame cyan 0 |
| default config | `ports/tools/launcher-game.sh run measurements` | `PASS` + `EXIT:0` on the second attempt — drawn box in the default yellow, finished frame yellow **2379**, preview frame yellow **1189**; recipe crafted parsed as above |

Two harness attempts were discarded as artefacts, kept outside the
evidence tree: the first two `CONFIGURED=2` runs died on the known
held-tape brown-pose trap in the negative-Y finished frame
(`var/migration/measurements-description-attempt{1,2}/`: cyan was
correct at 2884/2603 but brown counted 100/88 after the 6 bounded
pose retries), and the first default-config run's finished frame
caught only yellow=14 (camera artefact; the preview in the same run
counted 1191,
`var/migration/measurements-description-attempt3/`). No assertion
was weakened and no `src/` byte changed; both traps are the
recorded pose/camera luck of previous slices. The pre-existing
empty `repin-11cd443/e2e-recipe-selftest.log` was regenerated
genuinely (`RECIPE_SELFTEST=1` -> `FAIL`/`EXIT:1`, correct layout
crafted `tape_measure x1`).

Vision (all four copied frames opened with `read`; recounts with
`count-colours.py` on the copies reproduce the log counts exactly):
`box-defaultconfig-finished.png` (740,725 B, sha256
`16a5de72...c5c0`) shows the thin yellow AABB between the two stone
blocks on the End floor with the tape in hand; the preview frame
(846,010 B, `66979c1f...c55c`) shows the yellow preview A->C with
yellow `4`/`1` labels and the crosshair on C, before any second
click; both selftest frames (`box-selftest-preview.png` sealed
Nether cavity, `box-selftest-endreentry.png` End platform) show the
same scenes/cameras with no box at all. Image and parsed counts
(2379/1189 vs 0/0) agree on every leg. Logs and frames:
`../_shared/evidence/measurements/description/`.

### Coverage

Unchanged by this slice (no behaviour changed): every family
carried by the package stands as recorded in the slices above —
drawn box and live preview (including hide, retarget, vertical,
diagonal, reversed, mixed-sign, negative-quadrant, negative-Y,
world-minimum and build-ceiling geometry), the full dimension
matrix (every tag x kind x outcome cell), the upstream draw config
(colours incl. RANDOM, text size, both widths and the far switch),
the action-bar readout with undo, and the carried recipe — each
`tested` in game with a fail-capable inverted leg. This slice adds
no family and removes none; it re-proves the shipped binary's
behaviour is unchanged under the new manifest text.

**Changelog for 0.2.8** (for the publishing append): Rewrite the
package description to state the shipped behaviour: tape measure
points A and B, live drawn-box preview and finished box with axis
labels, action-bar distance readout, cross-dimension draw gating,
carried draw config and the tape measure recipe. Bump version to
0.2.8. No code or content change; behaviour re-proven in game
(CONFIGURED=2 PASS with recipe parsed, SELFTEST=1 FAIL with no box,
default-config yellow box PASS).

## Next slice

No behaviour family in the jar remains unproven and the dimension
matrix is complete, so the remaining work named by this slice's gap
line is the orchestrator's publish append of 0.2.8 to PR #1992
(not an agent slice). The standing re-verification rule then
applies: at the next pin move, re-run the ladder (unit/clippy/fmt,
package build x2 byte-identical, check + fits at the new pin) and
prove in game under `CONFIGURED=2` that behaviour is unchanged —
default leg `PASS`/`EXIT:0` (drawn box present, carried recipe
crafted with 3 gray wool / 1 iron ingot / 2 yellow wool consumed
and `measurements:tape_measure x1` in the result slot) and
`SELFTEST=1` `FAIL`/`EXIT:1` (no box), via
`ports/tools/launcher-game.sh run measurements` with `BUILD_LOCAL`
unset for the game legs and scoped `BUILD_LOCAL=1` only for the
package build/check/fits steps. Logic tier. (Separately, the
pre-existing packed `Cargo.lock` that `verify-sdk-package.py`
flags is unchanged since 0.2.0 and rides with the package shape
already on PR #1992; stripping it is a maintainer-side decision,
not this port's slice.)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices
