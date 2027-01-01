//! Measurements for Horizon: the tape measure reports the distance between two clicked blocks.
//!
//! Ported from Measurements 3.0.3 (`Mrbysco/Measurements`, MIT); the behaviour and the
//! upstream evidence are in `notes.md`. Upstream keeps one client-side list of measurement
//! boxes and draws them (`BoxHandler.java`, `MeasurementBox.java`); this port keeps a
//! session per player on the server for the action-bar readout and a mirror on the client for
//! the drawn box, so the two halves match what upstream shows.
//!
//! [`runtime`] holds every number and no `mod_api` type; this file is only the glue: one
//! `impl Hooks`, one [`ItemPart`] on `measurements:tape_measure`, and the per-player session
//! maps they share.

pub mod runtime;

use std::collections::{BTreeMap, BTreeSet};
use std::sync::{Arc, Mutex, MutexGuard};

use mod_api::{
    ClientDisconnectingEvent, ClientHost, ConfigKind, ConfigLoadingEvent, ConfigReloadingEvent,
    CrosshairTarget, Hooks, HostSide, InteractionResult, ItemPart, PlayerLoggedOutEvent, PlayerRef,
    PlayerTickPostEvent, RegisterConfigsEvent, Registrar, RegistrationContext, ServerHost,
    ServerTickEvent, ServerTickPhase, SubmitCustomGeometryEvent, Text, UseOnEvent, WorldDepth,
    WorldLine, WorldText,
};

use runtime::{DrawConfig, Outcome, Point, Session, axis_labels, is_tape_measure, readout};

/// This mod's id: the config's `mod_id`, checked against every config the game announces.
const MOD_ID: &str = "measurements";

/// The registered client config's file name, relative to the game's `config/` folder
/// (upstream's NeoForge client spec file).
const CONFIG_FILE: &str = "measurements-client.toml";

/// The off hand's inventory slot in `PlayerRef::inventory_slots` numbering (`Inventory`'s
/// own: 0..36 the main inventory, 36..40 the armour, 40 the off hand).
const OFF_HAND_SLOT: u32 = 40;

/// One player's measurements and the dimension they were taken in.
struct PlayerMeasurements {
    /// The dimension the measurements were made in, as `namespace:path`. Upstream draws a
    /// box only in the dimension it was made in, so a click elsewhere starts clean.
    dimension: String,
    session: Session,
}

/// The client half: the boxes to draw. A LAN guest and a LAN host each keep their own process
/// copy, so the client map draws only the boxes this client made.
struct ClientBoxes {
    /// The dimension the mirrored clicks were made in, as `namespace:path`.
    /// Upstream renders a box only in its own dimension
    /// (`MeasurementBox.java:85-86`), so `submit_custom_geometry` draws
    /// these boxes only while the client is in this dimension: a finished
    /// box must not appear in a new dimension between the teleport and
    /// the first click there (the dimbox slice).
    dimension: String,
    session: Session,
}

/// Whether the client boxes tagged `dimension` may be drawn while the
/// client is in `current`: upstream draws a box only in the dimension it
/// was made in (`MeasurementBox.java:85-86`).
fn draws_in(boxes: &ClientBoxes, current: &str) -> bool {
    boxes.dimension == current
}

/// Every player's measurements, keyed by UUID. Upstream keeps one process-wide client list
/// (`BoxHandler.java:12-13`); the port runs on the server, keys it by player for the readout,
/// and keeps a separate client copy (below) for the drawn box.
#[derive(Default)]
struct State {
    players: BTreeMap<u128, PlayerMeasurements>,
    /// The drawn boxes, recorded on the client from the same clicks. Kept apart from
    /// `players` so a single-player process (client and integrated server together) never
    /// mixes the server readout sessions with the client draw list.
    client: BTreeMap<u128, ClientBoxes>,
    /// The draw configuration in force (`measurements-client.toml`): upstream's
    /// client settings, parsed by `config_loading`/`config_reloading` and read
    /// by `submit_custom_geometry`. Defaults until the game announces the file.
    draw_config: DrawConfig,
}

impl State {
    /// Apply one click in `dimension` to the server half of a player's sessions
    /// and return its outcome (the action-bar line).
    ///
    /// Both halves are dimension-scoped: a click in another dimension
    /// than the session's starts clean, here and in [`State::draw_click`]
    /// alike -- clearing only the server left the client mirror to complete
    /// the stale cross-dimension measurement and draw it in the new
    /// dimension (the dimreset slice).
    fn apply_click(&mut self, uuid: u128, dimension: &str, at: Point, sneaking: bool) -> Outcome {
        let held = self
            .players
            .entry(uuid)
            .or_insert_with(|| PlayerMeasurements {
                dimension: dimension.to_owned(),
                session: Session::new(),
            });
        if held.dimension != dimension {
            held.dimension = dimension.to_owned();
            held.session.clear();
        }
        held.session.click(at, sneaking)
    }

    /// The same click on the client that made it: the box it draws. The client keeps its own copy
    /// of the session, so a guest sees their box as the host does; a committed click ends the
    /// preview.
    fn draw_click(&mut self, uuid: u128, dimension: &str, at: Point, sneaking: bool) {
        let drawn = self.client.entry(uuid).or_insert_with(|| ClientBoxes {
            dimension: dimension.to_owned(),
            session: Session::new(),
        });
        if drawn.dimension != dimension {
            drawn.dimension = dimension.to_owned();
            drawn.session.clear();
        }
        drawn.session.click(at, sneaking);
        drawn.session.preview(None);
    }
}

/// The state the hooks and the tape measure's Part share.
#[derive(Default)]
struct Mod {
    state: Arc<Mutex<State>>,
}

fn lock(state: &Mutex<State>) -> MutexGuard<'_, State> {
    state.lock().unwrap_or_else(|poison| poison.into_inner())
}

impl Mod {
    /// Store the draw settings parsed from our config file's text.
    fn load_draw_config(&self, text: &str) {
        lock(&self.state).draw_config = runtime::parse_draw_config(text);
    }
}

#[mod_api::horizon_mod]
impl Hooks for Mod {
    /// Once, at startup: attach the tape measure's Part, so the game asks this mod only for
    /// clicks made with that item.
    fn register(&self, registrar: &mut dyn Registrar, _context: &RegistrationContext) {
        let tape = registrar.item_key(runtime::TAPE_MEASURE);
        registrar.item_part(
            tape,
            TapeMeasure {
                state: Arc::clone(&self.state),
            },
        );
    }

    /// Register `config/measurements-client.toml` as this mod's **Client** config
    /// (NeoForge's `registerConfig` for the client spec): the window writes the
    /// default text there when the file is missing, and announces it through
    /// `config_loading`. The draw settings are client-side, as upstream's are.
    fn register_configs(&self, _host: HostSide, event: &mut RegisterConfigsEvent<'_>) {
        let default = runtime::format_draw_config(&DrawConfig::default());
        event
            .configs
            .push(mod_api::Config::new(MOD_ID, ConfigKind::Client, &default).file(CONFIG_FILE));
    }

    /// The game read a config: ours it is `measurements`, parse its draw settings.
    /// Every mod hears every config, so the id is checked.
    fn config_loading(&self, _host: HostSide, event: &mut ConfigLoadingEvent<'_>) {
        if event.config.mod_id == MOD_ID {
            self.load_draw_config(&event.config.text);
        }
    }

    /// Our config file changed on disk (the game polls it once a second):
    /// re-parse it, so an edited colour/width takes effect without a restart.
    fn config_reloading(&self, _host: HostSide, event: &mut ConfigReloadingEvent<'_>) {
        if event.config.mod_id == MOD_ID {
            self.load_draw_config(&event.config.text);
        }
    }

    /// After a player's tick on both logical sides: their measurements go once the tape is
    /// in neither hand, as upstream's `isHolding` check does (`ClientClass.java:29`). The
    /// server half drops the readout session; the client half drops the drawn boxes.
    fn player_tick_post(&self, host: HostSide<'_>, event: &mut PlayerTickPostEvent) {
        match host {
            HostSide::Server(host) => {
                if !holds_tape(host, event.player) {
                    lock(&self.state).players.remove(&event.player.uuid());
                }
            }
            HostSide::Client(host) => {
                if !holds_tape_client(host, event.player) {
                    lock(&self.state).client.remove(&event.player.uuid());
                } else {
                    // The live preview: while a measurement is unfinished, its box follows
                    // the block under the crosshair, as upstream's client tick does
                    // (`ClientClass.java:27-47`). A finished measurement has no preview.
                    let target = host.crosshair_target().and_then(|hit| match hit {
                        CrosshairTarget::Block { pos, .. } => Some(Point::new(pos.x, pos.y, pos.z)),
                        _ => None,
                    });
                    if let Some(drawn) = lock(&self.state).client.get_mut(&event.player.uuid()) {
                        drawn.session.preview(target);
                    }
                }
            }
        }
    }

    /// A player left: their measurements go with them, as upstream's logout clear does
    /// (`ClientClass.java:19-25`).
    fn player_logged_out(&self, _host: &mut dyn ServerHost, event: &mut PlayerLoggedOutEvent<'_>) {
        lock(&self.state).players.remove(&event.player);
    }

    /// The client leaves a world: its boxes stay there. They are keyed by the player and the
    /// dimension, which the next world has too.
    fn client_disconnecting(&self, _host: &dyn ClientHost, _event: &mut ClientDisconnectingEvent) {
        lock(&self.state).client.clear();
    }

    /// The end of a running server tick: forget players who left. `player_logged_out` covers
    /// every leave this game tells of, so this is the second line of defence the port has
    /// always carried.
    fn server_tick(&self, host: &mut dyn ServerHost, event: &mut ServerTickEvent<'_>) {
        let ServerTickPhase::ServerTickEnd { world_running } = event.phase else {
            return;
        };
        if !world_running {
            return;
        }
        let online: BTreeSet<u128> = host
            .players()
            .server_players()
            .into_iter()
            .map(PlayerRef::uuid)
            .collect();
        lock(&self.state)
            .players
            .retain(|uuid, _| online.contains(uuid));
    }

    /// After the world is drawn: submit the measured boxes' edges as world-space lines
    /// (upstream's client renderer, `MeasurementBox.java:118-173`). Client-only.
    ///
    /// The pin calls this once per view with a `WorldDrawContext` that takes `WorldLine`s in
    /// **block coordinates before camera subtraction** — the same space `runtime::box_edges`
    /// already produces, so the pure geometry needs no transform. `view` carries only the
    /// camera and the tick; the boxes come from this mod's client session, so nothing is read
    /// from level state here.
    fn submit_custom_geometry(
        &self,
        host: &dyn ClientHost,
        event: &mut SubmitCustomGeometryEvent<'_>,
    ) {
        if box_drawing_skipped() {
            // `SELFTEST=1`: the e2e's counterfactual. Every code path but this one still runs,
            // so an empty frame is caused by the missing draw and by nothing else.
            return;
        }
        let (lines, labels) = {
            let state = lock(&self.state);
            if std::env::var_os("MEASUREMENTS_TRACE").is_some() {
                let n: Vec<usize> = state
                    .client
                    .values()
                    .map(|c| c.session.draw_segments().len())
                    .collect();
                eprintln!(
                    "[measurements] submit_custom_geometry client_maps={} segs={n:?} config={:?}",
                    state.client.len(),
                    state.draw_config,
                );
            }
            // Only our own player's boxes: upstream draws the boxes this client made
            // (`BoxHandler` is a client-side list), and a LAN guest's are its own process.
            let Some(own) = state.client.values().next() else {
                return;
            };
            // Upstream renders a box only in its own dimension
            // (`MeasurementBox.java:85-86`): between a teleport and the
            // first click in the new dimension the mirrored session
            // still holds the old dimension's finished box, and drawing
            // it here would show that box in the wrong dimension (the
            // dimbox slice measured exactly that). The session is kept;
            // only the draw is gated.
            if !draws_in(own, host.dimension()) {
                return;
            }
            let config = state.draw_config;
            let camera = event.view.camera;
            let mut lines = Vec::new();
            let mut labels = Vec::new();
            for drawn in own.session.draw_boxes() {
                // One colour and width per box, as upstream draws it: the line
                // colour at the box's seed (its RANDOM pick), the far width
                // past 48 blocks from the camera to the box centre.
                let distance = (0..3)
                    .map(|i| (drawn.centre[i] - camera[i]).powi(2))
                    .sum::<f64>()
                    .sqrt();
                let colour = config.line_argb(drawn.seed());
                let width = config.width_at(distance);
                for segment in &drawn.segments {
                    lines.push(WorldLine::new(
                        segment.from,
                        segment.to,
                        colour,
                        width,
                        WorldDepth::ThroughWalls,
                    ));
                }
                // The three axis-size labels on the nearest edges, lifted by
                // textSize * 5 (upstream's `drawText` offset) and scaled by
                // textSize (its font scale).
                for label in axis_labels(&drawn, camera, config.text_size * 5.0) {
                    labels.push(
                        WorldText::new(
                            label.at,
                            label.text,
                            config.text_argb(Some(label.axis), drawn.seed()),
                            WorldDepth::ThroughWalls,
                        )
                        .scale(config.text_scale()),
                    );
                }
            }
            (lines, labels)
        };
        if lines.is_empty() {
            return;
        }
        // A refusal (the view's capacity is spent) draws nothing this frame; it is not fatal,
        // and the next frame asks again. Upstream never reports a failed draw either.
        let _ = event.draw.lines(&lines);
        for label in &labels {
            let _ = event.draw.text(label);
        }
    }
}

/// Whether the draw is suppressed for this run. `SELFTEST=1` in the environment is the e2e's
/// counterfactual: the same clicks, the same session, no geometry submitted.
///
/// The package is compiled into the game, so the switch has to be read at run time: an
/// environment variable the harness sets before launch. An absent or non-`1` value draws.
fn box_drawing_skipped() -> bool {
    std::env::var_os("MEASUREMENTS_SELFTEST").is_some_and(|value| value == "1")
}

/// Whether `slot` is one the player can click with: the selected hotbar slot (the main hand)
/// or the off hand. `inventory_slots` does not mark the selected slot, so the port reads it.
fn is_held_slot(slot: u32, selected: Option<u32>) -> bool {
    slot == OFF_HAND_SLOT || Some(slot) == selected
}

/// Whether the player holds the tape in the main or the off hand. Upstream's `isHolding`
/// covers both hands (`ClientClass.java:29`). An unreadable inventory keeps the session: a
/// read that failed is not evidence the tape is gone.
fn holds_tape(host: &mut dyn ServerHost, player: PlayerRef) -> bool {
    let Some(slots) = player.inventory_slots(host) else {
        return true;
    };
    let selected = player
        .selected_slot(host)
        .and_then(|slot| u32::try_from(slot).ok());
    slots.iter().any(|(slot, stack)| {
        is_held_slot(*slot, selected) && is_tape_measure(&stack.item().id(host))
    })
}

/// The client's half of the held check. The pin serves `player_inventory` on both sides, but
/// it is the flat non-empty stack list with **no slot numbers**; the slot-numbered
/// `player_inventory_slots` is server-only ("None … on a client"). So the client cannot repeat
/// `is_held_slot` and asks the weaker question: is a tape in the local player's inventory at
/// all. Recorded as a deviation in `notes.md`: a tape in the backpack keeps the box on screen
/// one step longer than upstream's hand check would.
///
/// A failed read keeps the boxes, the same forgiving choice as the server half: no read is not
/// evidence the tape is gone.
fn holds_tape_client(host: &dyn ClientHost, player: PlayerRef) -> bool {
    let Some(stacks) = player.inventory(host) else {
        return true;
    };
    stacks
        .iter()
        .any(|stack| is_tape_measure(&stack.item().id(host)))
}

/// The tape measure's Part: one `use_on` per right click with it on a block.
struct TapeMeasure {
    state: Arc<Mutex<State>>,
}

#[mod_api::horizon_part]
impl ItemPart for TapeMeasure {
    fn use_on(&self, host: HostSide<'_>, event: &mut UseOnEvent<'_>) -> Option<InteractionResult> {
        let host = match host {
            HostSide::Server(host) => host,
            HostSide::Client(host) => {
                // The readout is the server's alone; the box is this client's. The answer ends the
                // click: without it the client went on and placed the off hand's block.
                let sneaking = host.player(event.player)?.entity().is_shift_key_down(host);
                let dimension = host.dimension().to_string();
                let at = Point::from_array(event.pos);
                lock(&self.state).draw_click(
                    event.player,
                    &dimension,
                    at,
                    sneaking.unwrap_or_default(),
                );
                return Some(InteractionResult::Consume);
            }
        };
        let player = host.player(event.player)?;
        // The dimension is the session's; a click in another one starts clean.
        let dimension = player.dimension(host)?.to_string();
        let sneaking = player.entity().is_shift_key_down(host).unwrap_or_default();
        let at = Point::from_array(event.pos);
        // Only the pure call runs under the lock; the action bar below is game work.
        let outcome = lock(&self.state).apply_click(player.uuid(), &dimension, at, sneaking);
        let _ = player.action_bar(host, Text::literal(readout(&outcome)));
        Some(InteractionResult::SuccessServer)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// One click as both sides hear it.
    fn click(state: &mut State, dimension: &str, at: Point) -> Outcome {
        state.draw_click(7, dimension, at, false);
        state.apply_click(7, dimension, at, false)
    }

    #[test]
    fn the_selected_hotbar_slot_is_the_main_hand() {
        assert!(is_held_slot(3, Some(3)));
        assert!(is_held_slot(0, Some(0)));
    }

    #[test]
    fn the_off_hand_slot_40_is_a_hand() {
        assert!(is_held_slot(OFF_HAND_SLOT, Some(3)));
        assert!(is_held_slot(OFF_HAND_SLOT, None));
    }

    #[test]
    fn another_hotbar_slot_is_not_held() {
        assert!(!is_held_slot(4, Some(3)));
    }

    #[test]
    fn the_armour_and_the_other_inventory_slots_are_not_held() {
        // 36 is the feet slot; 41 and 42 are a body and a saddle slot.
        for slot in [36, 37, 38, 39, 41, 42] {
            assert!(!is_held_slot(slot, Some(3)), "slot {slot} is not a hand");
        }
    }

    #[test]
    fn a_click_in_another_dimension_starts_both_sessions_clean() {
        // The dimreset e2e scenario at unit level: only the End A is
        // committed, then (no clear) a click in the Nether. A stale
        // session would complete a 289.8-block End A -> NA measurement
        // on whichever half was not reset.
        let mut state = State::default();
        let end_a = Point::new(100, 64, 100);
        assert_eq!(
            click(&mut state, "minecraft:the_end", end_a),
            Outcome::Started { at: end_a }
        );
        let na = Point::new(-100, 1, -100);
        assert_eq!(
            click(&mut state, "minecraft:the_nether", na),
            Outcome::Started { at: na },
            "the server session must start clean in the new dimension"
        );
        // The client half must agree: aiming at NB previews the fresh
        // NA -> NB box (centre [-102.0, 2.5, -102.0], lengths [6, 3, 6],
        // CYAN seed), not the stale End A -> NA box and not nothing.
        let nb = Point::new(-105, 3, -105);
        state
            .client
            .get_mut(&7)
            .expect("the NA click records a client session")
            .session
            .preview(Some(nb));
        let boxes = state.client[&7].session.draw_boxes();
        assert_eq!(boxes.len(), 1, "boxes: {boxes:?}");
        assert_eq!(boxes[0].centre, [-102.0, 2.5, -102.0], "boxes: {boxes:?}");
        assert_eq!(boxes[0].lengths, [6, 3, 6], "boxes: {boxes:?}");
        assert_eq!(boxes[0].seed(), 0x8071_4ebd_0770_3359, "boxes: {boxes:?}");
        let finished = click(&mut state, "minecraft:the_nether", nb);
        assert_eq!(
            readout(&finished),
            "Distance: 7.3 blocks (X: 5, Y: 2, Z: 5)"
        );
        let boxes = state.client[&7].session.draw_boxes();
        assert_eq!(boxes.len(), 1, "boxes: {boxes:?}");
        assert_eq!(boxes[0].centre, [-102.0, 2.5, -102.0], "boxes: {boxes:?}");
        assert_eq!(boxes[0].seed(), 0x8071_4ebd_0770_3359, "boxes: {boxes:?}");
    }

    #[test]
    fn a_finished_box_draws_only_in_its_own_dimension() {
        // The dimbox e2e scenario at unit level: finish the Nether
        // NA -> NB box, then (no click anywhere) ask whether it may draw
        // in the End. It must not -- upstream renders a box only in its
        // own dimension (`MeasurementBox.java:85-86`) -- while the
        // session itself stays intact for a return to the Nether.
        let mut state = State::default();
        click(
            &mut state,
            "minecraft:the_nether",
            Point::new(-100, 1, -100),
        );
        click(
            &mut state,
            "minecraft:the_nether",
            Point::new(-105, 3, -105),
        );
        {
            let drawn = &state.client[&7];
            assert_eq!(drawn.dimension, "minecraft:the_nether");
            assert!(
                draws_in(drawn, "minecraft:the_nether"),
                "the finished box draws in its own dimension"
            );
            assert!(
                !draws_in(drawn, "minecraft:the_end"),
                "the finished Nether box must not draw in the End before any click there"
            );
            assert_eq!(
                drawn.session.draw_boxes().len(),
                1,
                "the filter is at the draw gate; the session keeps the box"
            );
        }
        // The tag follows the clicks: a click in the End retags (and, per
        // the dimreset slice, clears the finished Nether box).
        click(&mut state, "minecraft:the_end", Point::new(100, 64, 100));
        let drawn = &state.client[&7];
        assert_eq!(drawn.dimension, "minecraft:the_end");
        assert!(draws_in(drawn, "minecraft:the_end"));
        assert!(!draws_in(drawn, "minecraft:the_nether"));
        assert!(
            drawn.session.draw_boxes().is_empty(),
            "the End click cleared the finished Nether box"
        );
    }
}
