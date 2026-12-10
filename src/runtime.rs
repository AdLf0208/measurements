// Measurements for Horizon — the tape-measure model (pure).
//
// Ported from Measurements 3.0.3 (Mrbysco/Measurements, MIT) for Minecraft
// Java 1.21.1 NeoForge. Upstream source was read for behaviour only; this is a
// clean-room Rust rewrite.
//
// Upstream keeps a client-only list of measurement boxes: the first right
// click starts a box at the clicked block, the second finishes it, a further
// click starts the next box, and shift-right-click removes the latest box
// (`BoxHandler.java:15-37`). The box is drawn with one integer label per axis
// (`MeasurementBox.java:118-173`). The port keeps the same two-click model on
// the server and reports the Euclidean distance plus the per-axis deltas as an
// action-bar line (a recorded deviation: the pin cannot draw the client box
// headlessly, and upstream shows no distance).

/// The one item that starts a measurement.
pub const TAPE_MEASURE: &str = "measurements:tape_measure";

/// How many measurements one player's session keeps. Upstream's list lives on the client and
/// dies with the screen; the port's lives on the server for the whole online session, so it
/// needs a bound: the newest [`MAX_MEASUREMENTS`] are kept for undo and the oldest fall off.
/// 64 is well past what a player reads off the action bar in one sitting and small enough that
/// the per-player cost stays a few kilobytes.
pub const MAX_MEASUREMENTS: usize = 64;

/// A block position in the measurement.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Point {
    pub x: i32,
    pub y: i32,
    pub z: i32,
}

impl Point {
    pub const fn new(x: i32, y: i32, z: i32) -> Self {
        Self { x, y, z }
    }

    pub const fn from_array([x, y, z]: [i32; 3]) -> Self {
        Self::new(x, y, z)
    }
}

/// The absolute difference between two points on each axis.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Delta {
    pub x: u32,
    pub y: u32,
    pub z: u32,
}

impl Delta {
    pub fn between(a: Point, b: Point) -> Self {
        Self {
            x: a.x.abs_diff(b.x),
            y: a.y.abs_diff(b.y),
            z: a.z.abs_diff(b.z),
        }
    }

    /// The Euclidean length of the delta, in blocks.
    pub fn distance(self) -> f64 {
        let x = f64::from(self.x);
        let y = f64::from(self.y);
        let z = f64::from(self.z);
        (x * x + y * y + z * z).sqrt()
    }
}

/// One measurement: a start point and, once the second click arrives, an end.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Measurement {
    pub start: Point,
    pub end: Option<Point>,
}

impl Measurement {
    pub const fn new(start: Point) -> Self {
        Self { start, end: None }
    }

    pub const fn is_finished(self) -> bool {
        self.end.is_some()
    }
}

/// What a click did.
#[derive(Clone, Debug, PartialEq)]
pub enum Outcome {
    /// The click placed point A.
    Started { at: Point },
    /// The click placed point B and finished the measurement.
    Completed {
        start: Point,
        end: Point,
        delta: Delta,
        distance: f64,
    },
    /// A shift-click removed the latest measurement.
    Undone { remaining: usize },
    /// A shift-click found nothing to remove.
    NothingToUndo,
}

/// One player's measurements. Upstream keeps one client-side list; the port
/// keys it by player because it runs on the server (recorded deviation).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Session {
    measurements: Vec<Measurement>,
    /// The block under the crosshair while a measurement is unfinished: the live preview's
    /// second point (upstream's `ClientClass.java:27-47` follows the crosshair each tick).
    /// Not part of the measurement until a click commits it, so undo and the readout ignore it.
    preview: Option<Point>,
}

impl Session {
    pub const fn new() -> Self {
        Self {
            measurements: Vec::new(),
            preview: None,
        }
    }

    /// The measurements taken so far, oldest first. Test-only: the game path
    /// only needs the outcome of a click.
    #[cfg(test)]
    pub fn measurements(&self) -> &[Measurement] {
        &self.measurements
    }

    /// Applies one right click. A plain click completes the latest unfinished
    /// measurement, or starts the next one. A shift-click removes the latest
    /// measurement (upstream's `undo`).
    pub fn click(&mut self, pos: Point, sneaking: bool) -> Outcome {
        if sneaking {
            return match self.measurements.pop() {
                Some(_) => Outcome::Undone {
                    remaining: self.measurements.len(),
                },
                None => Outcome::NothingToUndo,
            };
        }
        if let Some(last) = self.measurements.last_mut()
            && !last.is_finished()
        {
            last.end = Some(pos);
            let start = last.start;
            let delta = Delta::between(start, pos);
            return Outcome::Completed {
                start,
                end: pos,
                delta,
                distance: delta.distance(),
            };
        }
        self.measurements.push(Measurement::new(pos));
        // A server session can outlive any list a client would keep: drop the oldest
        // measurements so the history stays bounded (the review finding).
        if self.measurements.len() > MAX_MEASUREMENTS {
            self.measurements.remove(0);
        }
        Outcome::Started { at: pos }
    }

    /// The live preview: while a measurement is unfinished, the block under the crosshair is
    /// its prospective end, so the box grows and shrinks as the player looks around, exactly as
    /// upstream's `ClientClass.java:27-47` follows the crosshair each client tick. Passing
    /// `None` (the crosshair is on nothing) or the start block itself hides the preview; a
    /// finished measurement has no preview.
    pub fn preview(&mut self, target: Option<Point>) {
        let unfinished = self
            .measurements
            .last()
            .is_some_and(|measurement| !measurement.is_finished());
        self.preview = target.filter(|_| unfinished);
    }

    /// Every edge of every finished measurement, ready to draw: the client renderer hands each
    /// one to the game unchanged. An unfinished measurement has no end and so draws nothing;
    /// the oldest measurements fall off past [`MAX_MEASUREMENTS`], so the list is bounded.
    pub fn segments(&self) -> Vec<Segment> {
        self.measurements
            .iter()
            .filter_map(|measurement| measurement.box_edges())
            .flatten()
            .collect()
    }

    /// Every finished measurement as a [`DrawBox`], plus the live preview box
    /// when an unfinished measurement follows the crosshair — the grouped
    /// form of [`Session::draw_segments`], so the client can colour and
    /// label each box as one thing.
    pub fn draw_boxes(&self) -> Vec<DrawBox> {
        let mut boxes: Vec<DrawBox> = self
            .measurements
            .iter()
            .filter_map(|measurement| draw_box(measurement.start, measurement.end?))
            .collect();
        if let (Some(start), Some(preview)) = (self.open_start(), self.preview)
            && let Some(drawn) = draw_box(start, preview)
        {
            boxes.push(drawn);
        }
        boxes
    }

    /// The edges the client draws this frame: every finished measurement's box, plus the live
    /// preview box when an unfinished measurement follows the crosshair. This is what
    /// `submit_custom_geometry` submits.
    pub fn draw_segments(&self) -> Vec<Segment> {
        let mut segments = self.segments();
        if let (Some(start), Some(preview)) = (self.open_start(), self.preview)
            && let Some(edges) = box_edges(start, preview)
        {
            segments.extend(edges);
        }
        segments
    }

    /// The start of the unfinished measurement, if the last measurement has no end yet.
    fn open_start(&self) -> Option<Point> {
        self.measurements
            .last()
            .filter(|measurement| !measurement.is_finished())
            .map(|measurement| measurement.start)
    }

    /// Drops every measurement (the tape is no longer held, or the dimension
    /// changed). Returns whether anything was dropped.
    pub fn clear(&mut self) -> bool {
        let had = !self.measurements.is_empty();
        self.measurements.clear();
        self.preview = None;
        had
    }
}

/// Formats the Euclidean distance with one decimal place.
pub fn format_distance(distance: f64) -> String {
    format!("{distance:.1}")
}

/// The action-bar line for an outcome.
pub fn readout(outcome: &Outcome) -> String {
    match outcome {
        Outcome::Started { at } => format!("Point A: {} {} {}", at.x, at.y, at.z),
        Outcome::Completed {
            delta, distance, ..
        } => format!(
            "Distance: {} blocks (X: {}, Y: {}, Z: {})",
            format_distance(*distance),
            delta.x,
            delta.y,
            delta.z
        ),
        Outcome::Undone { remaining: 0 } => "Measurement cleared".to_owned(),
        Outcome::Undone { remaining } => format!("Measurement undone ({remaining} left)"),
        Outcome::NothingToUndo => "No measurement to clear".to_owned(),
    }
}

/// Whether an item id is the tape measure.
pub fn is_tape_measure(item: &str) -> bool {
    item == TAPE_MEASURE
}

/// A world axis. An AABB edge runs along exactly one of them.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Axis {
    X,
    Y,
    Z,
}

impl Axis {
    /// This axis's edge colour, packed ARGB (opaque). The F3 convention: X red, Y green, Z blue,
    /// so a line's run reads at a glance. Upstream's edge colour is not in the analysed source
    /// (only its `TextColor` config was recorded), so this is the port's documented choice.
    pub const fn color(self) -> u32 {
        match self {
            Axis::X => 0xFFFF_0000,
            Axis::Y => 0xFF00_FF00,
            Axis::Z => 0xFF00_00FF,
        }
    }
}

/// One straight drawn edge, in world blocks, tagged with the axis it runs along (and so its
/// colour). `from` is the lower corner on the axis, `to` the higher.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Segment {
    pub from: [f64; 3],
    pub to: [f64; 3],
    pub axis: Axis,
    pub color: u32,
}

/// The sixteen dye colours in vanilla id order (white to black), with the two
/// RGB tables upstream reads: `getTextureDiffuseColor` for the lines
/// (`MeasurementBox.java:88`) and `getTextColor` for the labels (`drawText`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Dye {
    White,
    Orange,
    Magenta,
    LightBlue,
    Yellow,
    Lime,
    Pink,
    Gray,
    LightGray,
    Cyan,
    Purple,
    Blue,
    Brown,
    Green,
    Red,
    Black,
}

impl Dye {
    /// All sixteen dyes in id order; a `RANDOM` colour indexes this by seed.
    pub const ALL: [Dye; 16] = [
        Dye::White,
        Dye::Orange,
        Dye::Magenta,
        Dye::LightBlue,
        Dye::Yellow,
        Dye::Lime,
        Dye::Pink,
        Dye::Gray,
        Dye::LightGray,
        Dye::Cyan,
        Dye::Purple,
        Dye::Blue,
        Dye::Brown,
        Dye::Green,
        Dye::Red,
        Dye::Black,
    ];

    /// `getTextureDiffuseColor` RGB, as the pin's own dye table lists it.
    pub const fn diffuse_rgb(self) -> u32 {
        match self {
            Dye::White => 0xF9FFFE,
            Dye::Orange => 0xF9801D,
            Dye::Magenta => 0xC74EBD,
            Dye::LightBlue => 0x3AB3DA,
            Dye::Yellow => 0xFED83D,
            Dye::Lime => 0x80C71F,
            Dye::Pink => 0xF38BAA,
            Dye::Gray => 0x474F52,
            Dye::LightGray => 0x9D9D97,
            Dye::Cyan => 0x169C9C,
            Dye::Purple => 0x8932B8,
            Dye::Blue => 0x3C44AA,
            Dye::Brown => 0x835432,
            Dye::Green => 0x5E7C16,
            Dye::Red => 0xB02E26,
            Dye::Black => 0x1D1D21,
        }
    }

    /// `getTextColor` RGB.
    pub const fn text_rgb(self) -> u32 {
        match self {
            Dye::White => 0xFFFFFF,
            Dye::Orange => 0xFF681F,
            Dye::Magenta => 0xFF00FF,
            Dye::LightBlue => 0x9AC0CD,
            Dye::Yellow => 0xFFFF00,
            Dye::Lime => 0xBFFF00,
            Dye::Pink => 0xFF69B4,
            Dye::Gray => 0x808080,
            Dye::LightGray => 0xD3D3D3,
            Dye::Cyan => 0x00FFFF,
            Dye::Purple => 0xA020F0,
            Dye::Blue => 0x0000FF,
            Dye::Brown => 0x8B4513,
            Dye::Green => 0x00FF00,
            Dye::Red => 0xFF0000,
            Dye::Black => 0x000000,
        }
    }

    /// The upstream config spelling (`WHITE`, `LIGHT_BLUE`, …).
    pub const fn name(self) -> &'static str {
        match self {
            Dye::White => "WHITE",
            Dye::Orange => "ORANGE",
            Dye::Magenta => "MAGENTA",
            Dye::LightBlue => "LIGHT_BLUE",
            Dye::Yellow => "YELLOW",
            Dye::Lime => "LIME",
            Dye::Pink => "PINK",
            Dye::Gray => "GRAY",
            Dye::LightGray => "LIGHT_GRAY",
            Dye::Cyan => "CYAN",
            Dye::Purple => "PURPLE",
            Dye::Blue => "BLUE",
            Dye::Brown => "BROWN",
            Dye::Green => "GREEN",
            Dye::Red => "RED",
            Dye::Black => "BLACK",
        }
    }

    /// The dye a config value names (case-insensitive), if it names one.
    pub fn from_name(value: &str) -> Option<Dye> {
        let value = value.trim().trim_matches('"');
        Dye::ALL
            .into_iter()
            .find(|dye| dye.name().eq_ignore_ascii_case(value))
    }
}

/// Upstream's `lineColor` (`LineColor.java`): one colour for every line of a
/// box, `RANDOM` picking a dye per box.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LineColour {
    Random,
    Fixed(Dye),
}

impl LineColour {
    pub const fn name(self) -> &'static str {
        match self {
            LineColour::Random => "RANDOM",
            LineColour::Fixed(dye) => dye.name(),
        }
    }

    /// The dye this colour resolves to for a box seeded by `seed`.
    pub fn resolve(self, seed: u64) -> Dye {
        match self {
            LineColour::Random => Dye::ALL[(seed % 16) as usize],
            LineColour::Fixed(dye) => dye,
        }
    }
}

/// Upstream's `textColor` (`TextColor.java`): `RANDOM`, `XYZRGB` (X red,
/// Y green, Z blue; no axis is yellow), or one dye for every label.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TextColour {
    Random,
    XyzRgb,
    Fixed(Dye),
}

impl TextColour {
    pub const fn name(self) -> &'static str {
        match self {
            TextColour::Random => "RANDOM",
            TextColour::XyzRgb => "XYZRGB",
            TextColour::Fixed(dye) => dye.name(),
        }
    }
}

/// Upstream's client draw settings (`MeasurementConfigNeoForge.java`):
/// `lineColor` YELLOW, `textColor` YELLOW, `textSize` 0.02 in 0.01..=0.10,
/// `lineWidth` 2 and `lineWidthMax` 2 in 1..=16 (the far width applies past
/// 48 blocks, `MeasurementBox.java:97-100`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DrawConfig {
    pub line_color: LineColour,
    pub text_color: TextColour,
    pub text_size: f64,
    pub line_width: f32,
    pub line_width_max: f32,
}

impl Default for DrawConfig {
    fn default() -> Self {
        Self {
            line_color: LineColour::Fixed(Dye::Yellow),
            text_color: TextColour::Fixed(Dye::Yellow),
            text_size: 0.02,
            line_width: 2.0,
            line_width_max: 2.0,
        }
    }
}

impl DrawConfig {
    /// The line colour as packed ARGB: the dye's diffuse RGB at upstream's
    /// 0.95 alpha (`MeasurementBox.java:93`, so `0xF2`).
    pub fn line_argb(&self, seed: u64) -> u32 {
        0xF200_0000 | self.line_color.resolve(seed).diffuse_rgb()
    }

    /// A label's colour as packed ARGB (opaque): the dye's *text* RGB.
    /// `XYZRGB` maps the label's axis; no axis (`None`) is yellow, as
    /// `TextColor.getColor` does for a null axis.
    pub fn text_argb(&self, axis: Option<Axis>, seed: u64) -> u32 {
        let dye = match self.text_color {
            TextColour::Random => Dye::ALL[(seed % 16) as usize],
            TextColour::XyzRgb => match axis {
                Some(Axis::Y) => Dye::Green,
                Some(Axis::Z) => Dye::Blue,
                Some(Axis::X) => Dye::Red,
                None => Dye::Yellow,
            },
            TextColour::Fixed(dye) => dye,
        };
        0xFF00_0000 | dye.text_rgb()
    }

    /// The line width at `distance` blocks from the camera: upstream's
    /// `lineWidthMax` past 48 blocks, else `lineWidth`.
    pub fn width_at(&self, distance: f64) -> f32 {
        if distance > 48.0 {
            self.line_width_max
        } else {
            self.line_width
        }
    }

    /// The `WorldText` scale for `text_size`: upstream scales the font by
    /// `textSize` directly, and a name tag's font pixel is 0.025 blocks
    /// (the pin's `text_unit`), so the scale is `textSize / 0.025`.
    pub fn text_scale(&self) -> f32 {
        (self.text_size / 0.025) as f32
    }
}

/// Parses a client config text (`key = value` lines; a `[client]` header and
/// `#` comments are ignored, as is any unknown key). An unknown colour or an
/// unparsable number keeps that key's default; a parsable number outside
/// upstream's range clamps to it (NeoForge's `defineInRange`).
pub fn parse_draw_config(text: &str) -> DrawConfig {
    let mut config = DrawConfig::default();
    for line in text.lines() {
        let line = line.split('#').next().unwrap_or_default().trim();
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        let value = value.trim().trim_matches('"');
        match key.trim() {
            "lineColor" => {
                if value.eq_ignore_ascii_case("RANDOM") {
                    config.line_color = LineColour::Random;
                } else if let Some(dye) = Dye::from_name(value) {
                    config.line_color = LineColour::Fixed(dye);
                }
            }
            "textColor" => {
                if value.eq_ignore_ascii_case("RANDOM") {
                    config.text_color = TextColour::Random;
                } else if value.eq_ignore_ascii_case("XYZRGB") {
                    config.text_color = TextColour::XyzRgb;
                } else if let Some(dye) = Dye::from_name(value) {
                    config.text_color = TextColour::Fixed(dye);
                }
            }
            "textSize" => {
                if let Ok(parsed) = value.parse::<f64>()
                    && parsed.is_finite()
                {
                    config.text_size = parsed.clamp(0.01, 0.10);
                }
            }
            "lineWidth" => {
                if let Ok(parsed) = value.parse::<f32>()
                    && parsed.is_finite()
                {
                    config.line_width = parsed.clamp(1.0, 16.0);
                }
            }
            "lineWidthMax" => {
                if let Ok(parsed) = value.parse::<f32>()
                    && parsed.is_finite()
                {
                    config.line_width_max = parsed.clamp(1.0, 16.0);
                }
            }
            _ => {}
        }
    }
    config
}

/// The config text written when the file is missing: upstream's client keys
/// and defaults, under the `[client]` section NeoForge writes them in.
pub fn format_draw_config(config: &DrawConfig) -> String {
    format!(
        "# Measurements client draw settings (Horizon port of Measurements 3.0.3).\n\
         [client]\n\
         # Set line color. [Default: YELLOW]\n\
         lineColor = \"{}\"\n\
         # Set text color. [Default: YELLOW]\n\
         textColor = \"{}\"\n\
         # Set text size [Default: 0.02]\n\
         textSize = {}\n\
         # Set line width (thickness). [Default: 2]\n\
         lineWidth = {}\n\
         # Set line width when further away (thickness). [Default: 2]\n\
         lineWidthMax = {}\n",
        config.line_color.name(),
        config.text_color.name(),
        config.text_size,
        config.line_width,
        config.line_width_max,
    )
}

/// One box to draw: its twelve edges, its centre (for the far-width switch
/// and the `RANDOM` seed) and its inclusive per-axis lengths (the labels).
#[derive(Clone, Debug, PartialEq)]
pub struct DrawBox {
    pub segments: Vec<Segment>,
    pub centre: [f64; 3],
    pub lengths: [u32; 3],
}

impl DrawBox {
    /// A stable seed for this box, so a `RANDOM` colour is fixed per box
    /// (upstream picks it when the box is created) and varies between boxes.
    ///
    /// FNV-1a over the centre and lengths, finished with Murmur3's `fmix64`
    /// avalanche. The avalanche is load-bearing: `RANDOM` indexes the dye
    /// table by `seed % 16`, and the raw accumulate's low bits barely moved —
    /// every box at positive coordinates resolved to `GRAY`
    /// (`random_box_colours_vary_between_boxes`).
    pub fn seed(&self) -> u64 {
        let mut seed = 0xCBF2_9CE4_8422_2325u64;
        for component in self.centre {
            for byte in component.to_bits().to_le_bytes() {
                seed ^= u64::from(byte);
                seed = seed.wrapping_mul(0x0000_0100_0000_01B3);
            }
        }
        for length in self.lengths {
            for byte in length.to_le_bytes() {
                seed ^= u64::from(byte);
                seed = seed.wrapping_mul(0x0000_0100_0000_01B3);
            }
        }
        // MurmurHash3 x64 `fmix64`: xor-shift/multiply rounds that avalanche
        // every input bit into the low bits `seed % 16` reads.
        seed ^= seed >> 33;
        seed = seed.wrapping_mul(0xFF51_AFD7_ED55_8CCD);
        seed ^= seed >> 33;
        seed = seed.wrapping_mul(0xC4CE_B9FE_1A85_EC53);
        seed ^= seed >> 33;
        seed
    }
}

/// The box between two block positions as a [`DrawBox`], or `None` for the
/// same block twice (see [`box_edges`]).
pub fn draw_box(a: Point, b: Point) -> Option<DrawBox> {
    let segments = box_edges(a, b)?;
    let (lo, hi) = box_extent(a, b);
    Some(DrawBox {
        centre: [
            (lo[0] + hi[0]) / 2.0,
            (lo[1] + hi[1]) / 2.0,
            (lo[2] + hi[2]) / 2.0,
        ],
        lengths: [
            (hi[0] - lo[0]) as u32,
            (hi[1] - lo[1]) as u32,
            (hi[2] - lo[2]) as u32,
        ],
        segments,
    })
}

/// One axis-size label: the inclusive length on `axis`, to draw at `at`
/// (already lifted by the caller, upstream's `size * 5` in `drawText`).
#[derive(Clone, Debug, PartialEq)]
pub struct AxisLabel {
    pub axis: Axis,
    pub text: String,
    pub at: [f64; 3],
}

/// The three axis labels of a box, each on the nearest edge running along
/// its axis to `camera`, lifted by `lift` in Y. Upstream picks the nearest
/// point on the nearest edge to the camera (`MeasurementBox.drawLength`);
/// the midpoint of that edge is the same place at these box sizes.
pub fn axis_labels(drawn: &DrawBox, camera: [f64; 3], lift: f64) -> Vec<AxisLabel> {
    [Axis::X, Axis::Y, Axis::Z]
        .into_iter()
        .map(|axis| {
            let nearest = drawn
                .segments
                .iter()
                .filter(|segment| segment.axis == axis)
                .min_by(|a, b| {
                    let distance = |segment: &Segment| {
                        let mid = [
                            (segment.from[0] + segment.to[0]) / 2.0,
                            (segment.from[1] + segment.to[1]) / 2.0,
                            (segment.from[2] + segment.to[2]) / 2.0,
                        ];
                        (0..3).map(|i| (mid[i] - camera[i]).powi(2)).sum::<f64>()
                    };
                    distance(a).total_cmp(&distance(b))
                })
                .expect("four edges run along each axis");
            let mut at = [
                (nearest.from[0] + nearest.to[0]) / 2.0,
                (nearest.from[1] + nearest.to[1]) / 2.0,
                (nearest.from[2] + nearest.to[2]) / 2.0,
            ];
            at[1] += lift;
            AxisLabel {
                axis,
                text: drawn.lengths[match axis {
                    Axis::X => 0,
                    Axis::Y => 1,
                    Axis::Z => 2,
                }]
                .to_string(),
                at,
            }
        })
        .collect()
}

/// The AABB corner block positions: `min` and `max + 1` on each axis, as whole blocks. Upstream
/// builds `min(a, b)` to `max(a, b) + 1` (`MeasurementBox.java:68-78`), so a side is the
/// inclusive block count `|Δ| + 1`.
fn box_extent(a: Point, b: Point) -> ([f64; 3], [f64; 3]) {
    let min = |x: i32, y: i32| f64::from(x.min(y));
    let max1 = |x: i32, y: i32| f64::from(x.max(y)) + 1.0;
    (
        [min(a.x, b.x), min(a.y, b.y), min(a.z, b.z)],
        [max1(a.x, b.x), max1(a.y, b.y), max1(a.z, b.z)],
    )
}

/// The twelve edges of the box between two block positions: four on each axis, each coloured
/// with its axis. `None` when the two clicks hit the same block: the measurement reads
/// `Distance: 0.0`, and a zero-distance box is culled rather than drawn as a bare one-block cube.
pub fn box_edges(a: Point, b: Point) -> Option<Vec<Segment>> {
    if a == b {
        return None;
    }
    let (lo, hi) = box_extent(a, b);
    let mut segments = Vec::with_capacity(12);
    for axis in [Axis::X, Axis::Y, Axis::Z] {
        // The two axes the edge does not run along enumerate the four edges of this axis.
        let (j, k) = match axis {
            Axis::X => (1, 2),
            Axis::Y => (0, 2),
            Axis::Z => (0, 1),
        };
        for j_at in [lo[j], hi[j]] {
            for k_at in [lo[k], hi[k]] {
                let mut from = lo;
                let mut to = hi;
                from[j] = j_at;
                to[j] = j_at;
                from[k] = k_at;
                to[k] = k_at;
                segments.push(Segment {
                    from,
                    to,
                    axis,
                    color: axis.color(),
                });
            }
        }
    }
    Some(segments)
}

impl Measurement {
    /// The edges to draw for this measurement, or `None` while it is unfinished or when its two
    /// points coincide (nothing to draw).
    pub fn box_edges(self) -> Option<Vec<Segment>> {
        box_edges(self.start, self.end?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(x: i32, y: i32, z: i32) -> Point {
        Point::new(x, y, z)
    }

    #[test]
    fn the_first_click_starts_a_measurement() {
        let mut session = Session::new();
        let outcome = session.click(at(0, 64, 0), false);
        assert_eq!(outcome, Outcome::Started { at: at(0, 64, 0) });
        assert_eq!(session.measurements().len(), 1);
        assert!(!session.measurements()[0].is_finished());
        assert_eq!(readout(&outcome), "Point A: 0 64 0");
    }

    #[test]
    fn the_second_click_completes_and_reports_the_distance() {
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        let outcome = session.click(at(5, 64, 0), false);
        assert_eq!(
            outcome,
            Outcome::Completed {
                start: at(0, 64, 0),
                end: at(5, 64, 0),
                delta: Delta { x: 5, y: 0, z: 0 },
                distance: 5.0,
            }
        );
        assert!(session.measurements()[0].is_finished());
        assert_eq!(readout(&outcome), "Distance: 5.0 blocks (X: 5, Y: 0, Z: 0)");
    }

    #[test]
    fn another_axis_measures_its_own_delta() {
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        let outcome = session.click(at(0, 64, 5), false);
        assert_eq!(readout(&outcome), "Distance: 5.0 blocks (X: 0, Y: 0, Z: 5)");
    }

    #[test]
    fn a_diagonal_distance_gets_one_decimal() {
        let mut session = Session::new();
        session.click(at(0, 0, 0), false);
        let outcome = session.click(at(5, 5, 0), false);
        assert_eq!(readout(&outcome), "Distance: 7.1 blocks (X: 5, Y: 5, Z: 0)");
        assert_eq!(format_distance(3.0_f64.hypot(4.0)), "5.0");
        assert_eq!(format_distance(0.0), "0.0");
    }

    #[test]
    fn negative_coordinates_use_absolute_deltas() {
        let mut session = Session::new();
        session.click(at(10, -5, -8), false);
        let outcome = session.click(at(-2, 7, 4), false);
        assert_eq!(
            outcome,
            Outcome::Completed {
                start: at(10, -5, -8),
                end: at(-2, 7, 4),
                delta: Delta {
                    x: 12,
                    y: 12,
                    z: 12
                },
                distance: 432.0_f64.sqrt(),
            }
        );
        assert_eq!(
            readout(&outcome),
            "Distance: 20.8 blocks (X: 12, Y: 12, Z: 12)"
        );
    }

    #[test]
    fn measuring_the_same_block_twice_is_zero() {
        let mut session = Session::new();
        session.click(at(3, 70, -4), false);
        let outcome = session.click(at(3, 70, -4), false);
        assert_eq!(readout(&outcome), "Distance: 0.0 blocks (X: 0, Y: 0, Z: 0)");
    }

    #[test]
    fn a_click_after_a_finished_measurement_starts_the_next_one() {
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        session.click(at(5, 64, 0), false);
        let outcome = session.click(at(1, 65, 1), false);
        assert_eq!(outcome, Outcome::Started { at: at(1, 65, 1) });
        assert_eq!(session.measurements().len(), 2);
        assert!(!session.measurements()[1].is_finished());
    }

    #[test]
    fn shift_click_undoes_only_the_latest_measurement() {
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        session.click(at(5, 64, 0), false);
        session.click(at(0, 64, 0), false);
        session.click(at(0, 64, 5), false);
        let outcome = session.click(at(9, 9, 9), true);
        assert_eq!(outcome, Outcome::Undone { remaining: 1 });
        assert_eq!(session.measurements().len(), 1);
        assert_eq!(session.measurements()[0].start, at(0, 64, 0));
        assert_eq!(session.measurements()[0].end, Some(at(5, 64, 0)));
    }

    #[test]
    fn a_second_shift_click_removes_the_rest() {
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        session.click(at(5, 64, 0), false);
        assert_eq!(
            session.click(at(9, 9, 9), true),
            Outcome::Undone { remaining: 0 }
        );
        assert_eq!(session.click(at(9, 9, 9), true), Outcome::NothingToUndo);
        assert!(session.measurements().is_empty());
    }

    #[test]
    fn an_unfinished_measurement_can_be_undone() {
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        assert_eq!(
            session.click(at(0, 64, 0), true),
            Outcome::Undone { remaining: 0 }
        );
        assert!(session.measurements().is_empty());
    }

    #[test]
    fn clearing_drops_every_measurement() {
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        session.click(at(5, 64, 0), false);
        assert!(session.clear());
        assert!(session.measurements().is_empty());
        assert!(!session.clear());
    }

    #[test]
    fn only_the_tape_measure_starts_a_measurement() {
        assert!(is_tape_measure(TAPE_MEASURE));
        assert!(!is_tape_measure("minecraft:stick"));
        assert!(!is_tape_measure("measurements:other"));
    }

    #[test]
    fn the_recorded_history_is_bounded() {
        // A player can keep measuring for a whole session while holding the tape; the
        // server-side list must not grow with it. The newest measurements stay, the oldest
        // fall off, and undo keeps working on what is left.
        let mut session = Session::new();
        for step in 0..(MAX_MEASUREMENTS + 10) {
            session.click(at(step as i32, 64, 0), false);
            session.click(at(step as i32, 65, 0), false);
        }
        assert_eq!(session.measurements().len(), MAX_MEASUREMENTS);
        let oldest = session.measurements()[0];
        let newest = session.measurements()[MAX_MEASUREMENTS - 1];
        assert_eq!(
            newest.start,
            at((MAX_MEASUREMENTS + 9) as i32, 64, 0),
            "the newest measurement is kept"
        );
        assert_eq!(
            oldest.start,
            at(10, 64, 0),
            "the oldest MAX + 10 fall off first"
        );
        assert_eq!(
            session.click(at(0, 0, 0), true),
            Outcome::Undone {
                remaining: MAX_MEASUREMENTS - 1
            }
        );
    }

    #[test]
    fn a_started_readout_keeps_integer_coordinates() {
        let outcome = Outcome::Started {
            at: at(-12, 64, 103),
        };
        assert_eq!(readout(&outcome), "Point A: -12 64 103");
    }

    // The drawn box: the twelve edges of the AABB from `min(a, b)` to `max(a, b) + 1`, as
    // upstream's `MeasurementBox.java:68-78` measures it. Each edge carries the colour of the
    // axis it runs along.

    fn face_count(segments: &[Segment], axis: Axis) -> usize {
        segments.iter().filter(|s| s.axis == axis).count()
    }

    #[test]
    fn the_four_edges_along_each_axis_are_drawn() {
        // A 1×1×1 box (two adjacent blocks) has four edges on each axis: twelve lines.
        let segments = box_edges(at(0, 64, 0), at(1, 64, 0)).expect("distinct points form a box");
        assert_eq!(segments.len(), 12);
        for axis in [Axis::X, Axis::Y, Axis::Z] {
            assert_eq!(face_count(&segments, axis), 4, "{axis:?} has four edges");
        }
    }

    #[test]
    fn the_box_spans_the_inclusive_count_like_upstream() {
        // Points five blocks apart on X: the box is min .. max + 1, so an X edge runs a full
        // six blocks (upstream's inclusive `|Δ|+1`), not five.
        let segments = box_edges(at(0, 64, 0), at(5, 64, 0)).expect("distinct points");
        let x_edges: Vec<&Segment> = segments.iter().filter(|s| s.axis == Axis::X).collect();
        assert_eq!(x_edges.len(), 4);
        for edge in x_edges {
            assert_eq!(edge.from[0], 0.0, "an X edge starts at min x");
            assert_eq!(edge.to[0], 6.0, "an X edge reaches max x + 1");
        }
        // The Y and Z extents are one block: min .. min + 1.
        for edge in segments.iter().filter(|s| s.axis == Axis::Y) {
            assert_eq!(edge.from[1], 64.0);
            assert_eq!(edge.to[1], 65.0);
        }
    }

    #[test]
    fn the_box_order_of_the_two_points_does_not_matter() {
        // A and B swapped describe the same box: every edge is drawn the same way.
        let forward = box_edges(at(0, 64, 0), at(5, 67, 3)).expect("box");
        let backward = box_edges(at(5, 67, 3), at(0, 64, 0)).expect("box");
        assert_eq!(forward, backward);
    }

    #[test]
    fn each_axis_carries_its_own_colour() {
        assert_eq!(Axis::X.color(), 0xFF00_0000u32 | 0xFF0000);
        assert_eq!(Axis::Y.color(), 0xFF00_0000u32 | 0x00FF00);
        assert_eq!(Axis::Z.color(), 0xFF00_0000u32 | 0x0000FF);
        let segments = box_edges(at(0, 64, 0), at(3, 64, 0)).expect("box");
        for edge in &segments {
            assert_eq!(edge.color, edge.axis.color(), "an edge is its axis colour");
        }
    }

    #[test]
    fn equal_points_draw_nothing() {
        // Two clicks on the same block: the AABB has zero extent, so there is nothing to draw.
        assert_eq!(box_edges(at(3, 70, -4), at(3, 70, -4)), None);
    }

    // The live preview: an unfinished measurement follows the crosshair (upstream's
    // `ClientClass.java:27-47`), so the draw list gains a box while the second point is
    // not yet committed. The readout and undo still see only committed measurements.

    #[test]
    fn an_unfinished_measurement_draws_its_preview() {
        let mut session = Session::new();
        assert!(
            session.draw_segments().is_empty(),
            "nothing measured, nothing drawn"
        );
        session.click(at(0, 64, 0), false);
        assert!(
            session.draw_segments().is_empty(),
            "no crosshair target yet"
        );
        session.preview(Some(at(4, 64, 0)));
        let expected = box_edges(at(0, 64, 0), at(4, 64, 0)).expect("distinct points");
        assert_eq!(
            session.draw_segments(),
            expected,
            "the preview is the box to the target"
        );
        assert_eq!(
            session.segments(),
            Vec::new(),
            "the committed list still holds no box"
        );
    }

    #[test]
    fn a_finished_measurement_has_no_preview() {
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        session.click(at(5, 64, 0), false);
        session.preview(Some(at(9, 70, 9)));
        let expected = box_edges(at(0, 64, 0), at(5, 64, 0)).expect("the finished box");
        assert_eq!(
            session.draw_segments(),
            expected,
            "the preview does not join a finished box"
        );
    }

    #[test]
    fn a_preview_on_the_start_block_draws_nothing() {
        let mut session = Session::new();
        session.click(at(3, 70, -4), false);
        session.preview(Some(at(3, 70, -4)));
        assert!(
            session.draw_segments().is_empty(),
            "a zero box is culled, not drawn as a cube"
        );
    }

    #[test]
    fn a_preview_with_no_target_is_dropped() {
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        session.preview(Some(at(4, 64, 0)));
        session.preview(None);
        assert!(
            session.draw_segments().is_empty(),
            "looking at nothing hides the preview"
        );
    }

    #[test]
    fn the_next_click_starts_the_preview_again() {
        // Click 1 = A, click 2 = B (draws the finished box), and from then on the crosshair
        // follows the *next* A, not the finished box.
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        session.click(at(5, 64, 0), false);
        session.click(at(10, 64, 0), false);
        session.preview(Some(at(12, 64, 0)));
        let finished = box_edges(at(0, 64, 0), at(5, 64, 0)).expect("the finished box");
        let preview = box_edges(at(10, 64, 0), at(12, 64, 0)).expect("the next preview");
        let mut expected = finished;
        expected.extend(preview);
        assert_eq!(session.draw_segments(), expected);
    }

    #[test]
    fn clearing_forgets_the_preview() {
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        session.preview(Some(at(4, 64, 0)));
        assert!(session.clear());
        assert!(
            session.draw_segments().is_empty(),
            "a cleared session draws nothing"
        );
    }

    #[test]
    fn undo_drops_the_preview_with_the_measurement() {
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        session.preview(Some(at(4, 64, 0)));
        assert_eq!(
            session.click(at(0, 0, 0), true),
            Outcome::Undone { remaining: 0 }
        );
        assert!(
            session.draw_segments().is_empty(),
            "no measurement left to preview"
        );
    }

    #[test]
    fn an_unfinished_measurement_draws_nothing() {
        // The live preview is separate; a measurement with no end yet has no box to draw.
        let measurement = Measurement::new(at(0, 64, 0));
        assert_eq!(measurement.box_edges(), None);
    }

    #[test]
    fn a_finished_measurement_yields_its_edges() {
        let measurement = Measurement {
            start: at(0, 64, 0),
            end: Some(at(5, 64, 0)),
        };
        let segments = measurement.box_edges().expect("finished, distinct points");
        assert_eq!(segments.len(), 12);
    }

    #[test]
    fn the_session_yields_one_box_per_finished_measurement() {
        // The client renderer draws `Session::segments`: a finished measurement contributes
        // twelve edges, an unfinished one none, and the order is oldest first.
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        assert!(
            session.segments().is_empty(),
            "an unfinished box draws nothing"
        );
        session.click(at(5, 64, 0), false);
        assert_eq!(
            session.segments().len(),
            12,
            "one finished box is twelve edges"
        );
        session.click(at(7, 70, 7), false);
        assert_eq!(session.segments().len(), 12, "the new A has no box yet");
        session.click(at(9, 72, 9), false);
        assert_eq!(
            session.segments().len(),
            24,
            "two finished boxes are 24 edges"
        );
        // An undo drops its edges with the measurement.
        session.click(at(0, 0, 0), true);
        assert_eq!(session.segments().len(), 12);
    }

    #[test]
    fn the_drawn_edges_are_the_box_edges_in_draw_order() {
        let mut session = Session::new();
        session.click(at(0, 64, 0), false);
        session.click(at(5, 64, 0), false);
        let expected = box_edges(at(0, 64, 0), at(5, 64, 0)).expect("distinct points");
        assert_eq!(session.segments(), expected);
    }

    // Upstream draw config (`MeasurementConfigNeoForge.java`, client spec):
    // lineColor YELLOW, textColor YELLOW, textSize 0.02 (0.01..0.10), lineWidth
    // 2 (1..16), lineWidthMax 2 (1..16, used past 48 blocks).

    #[test]
    fn the_default_draw_config_is_upstreams() {
        let config = DrawConfig::default();
        assert_eq!(config.line_color, LineColour::Fixed(Dye::Yellow));
        assert_eq!(config.text_color, TextColour::Fixed(Dye::Yellow));
        assert_eq!(config.text_size, 0.02);
        assert_eq!(config.line_width, 2.0);
        assert_eq!(config.line_width_max, 2.0);
        assert_eq!(parse_draw_config(""), config);
        assert_eq!(
            parse_draw_config(&format_draw_config(&config)),
            config,
            "the written default text parses back to the default"
        );
    }

    #[test]
    fn a_configured_draw_config_parses_from_the_client_file() {
        let config = parse_draw_config(
            "[client]\n\
             lineColor = \"MAGENTA\"\n\
             textColor = \"XYZRGB\"\n\
             textSize = 0.05\n\
             lineWidth = 6.0\n\
             lineWidthMax = 12\n",
        );
        assert_eq!(config.line_color, LineColour::Fixed(Dye::Magenta));
        assert_eq!(config.text_color, TextColour::XyzRgb);
        assert_eq!(config.text_size, 0.05);
        assert_eq!(config.line_width, 6.0);
        assert_eq!(config.line_width_max, 12.0);
    }

    #[test]
    fn out_of_range_and_unknown_draw_config_values_fall_back() {
        let config = parse_draw_config(
            "lineColor = \"NOPE\"\ntextColor = \"ALSO_NOPE\"\n\
             textSize = 5.0\nlineWidth = 99\nlineWidthMax = 0\n",
        );
        assert_eq!(config.line_color, LineColour::Fixed(Dye::Yellow));
        assert_eq!(config.text_color, TextColour::Fixed(Dye::Yellow));
        assert_eq!(
            config.text_size, 0.10,
            "textSize clamps to the upstream range"
        );
        assert_eq!(
            config.line_width, 16.0,
            "lineWidth clamps to the upstream range"
        );
        assert_eq!(
            config.line_width_max, 1.0,
            "lineWidthMax clamps to the upstream range"
        );
        let config = parse_draw_config("textSize = nope\nlineWidth = -2\n");
        assert_eq!(
            config.text_size, 0.02,
            "an unparsable number keeps the default"
        );
        assert_eq!(
            config.line_width, 1.0,
            "a negative width clamps to the range minimum"
        );
    }

    #[test]
    fn the_line_colour_uses_the_dye_diffuse_with_upstream_alpha() {
        // MeasurementBox.java:88-93: colour = lineColor.getTextureDiffuseColor(),
        // alpha 0.95 (0xF2). Yellow diffuse is 0xFED83D, red is 0xB02E26.
        let config = DrawConfig::default();
        assert_eq!(config.line_argb(0), 0xF2FE_D83D);
        let red = parse_draw_config("lineColor = \"RED\"");
        assert_eq!(red.line_argb(0), 0xF2B0_2E26);
    }

    #[test]
    fn the_text_colours_follow_upstream_textcolor() {
        // TextColor.java: XYZRGB maps X red, Y green, Z blue (text colours
        // 0xFF0000 / 0x00FF00 / 0x0000FF); a null axis is yellow.
        let config = parse_draw_config("textColor = \"XYZRGB\"");
        assert_eq!(config.text_argb(Some(Axis::X), 0), 0xFFFF_0000);
        assert_eq!(config.text_argb(Some(Axis::Y), 0), 0xFF00_FF00);
        assert_eq!(config.text_argb(Some(Axis::Z), 0), 0xFF00_00FF);
        assert_eq!(config.text_argb(None, 0), 0xFFFF_FF00);
        // A fixed dye uses its *text* colour (yellow text 0xFFFF00), not the
        // diffuse the lines use (yellow diffuse 0xFED83D).
        assert_eq!(
            DrawConfig::default().text_argb(Some(Axis::X), 0),
            0xFFFF_FF00
        );
    }

    #[test]
    fn random_colours_resolve_deterministically_from_the_seed() {
        let lines = parse_draw_config("lineColor = \"RANDOM\"");
        // Dye ids: white 0, orange 1, magenta 2, light_blue 3, yellow 4.
        assert_eq!(
            lines.line_argb(4),
            0xF2FE_D83D,
            "seed 4 picks the fifth dye"
        );
        assert_eq!(lines.line_argb(0), 0xF2F9_FFFE, "seed 0 picks white");
        assert_eq!(
            lines.line_argb(4),
            lines.line_argb(20),
            "the seed wraps over 16 dyes"
        );
        let texts = parse_draw_config("textColor = \"RANDOM\"");
        assert_eq!(
            texts.text_argb(None, 14),
            0xFFFF_0000,
            "seed 14 picks red text"
        );
    }

    #[test]
    fn random_box_colours_vary_between_boxes() {
        // `RANDOM` picks a dye per box at creation (upstream), so different
        // boxes must not all resolve to the same dye: the seed's low bits have
        // to avalanche, or `seed % 16` is stuck on one family.
        let config = parse_draw_config("lineColor = \"RANDOM\"");
        let mut dyes: Vec<Dye> = Vec::new();
        for x in 100..116 {
            let drawn = draw_box(at(x, 64, 100), at(x + 5, 64, 100)).expect("distinct points");
            let dye = config.line_color.resolve(drawn.seed());
            if !dyes.contains(&dye) {
                dyes.push(dye);
            }
        }
        assert!(
            dyes.len() >= 8,
            "16 boxes along X resolved to only {} dyes: {dyes:?}",
            dyes.len()
        );
        // The e2e arena boxes, pinned so the in-game legs know their family.
        let finished = draw_box(at(100, 64, 100), at(105, 64, 100)).expect("distinct points");
        assert_eq!(
            config.line_color.resolve(finished.seed()),
            Dye::LightBlue,
            "the finished arena box resolves to light blue"
        );
        let preview = draw_box(at(100, 64, 100), at(103, 64, 100)).expect("distinct points");
        assert_eq!(
            config.line_color.resolve(preview.seed()),
            Dye::Pink,
            "the preview arena box resolves to pink"
        );
    }

    #[test]
    fn the_far_line_width_applies_past_48_blocks() {
        // MeasurementBox.java:97-100: distance > 48 uses lineWidthMax.
        let config = parse_draw_config("lineWidth = 2.0\nlineWidthMax = 7");
        assert_eq!(config.width_at(48.0), 2.0);
        assert_eq!(config.width_at(48.1), 7.0);
        assert_eq!(config.width_at(3.0), 2.0);
    }

    #[test]
    fn the_text_scale_matches_upstreams_font_scale() {
        // Upstream scales the font by textSize (0.02) directly; a name tag's
        // font pixel is 0.025 blocks (pin `text_unit`), so WorldText scale is
        // textSize / 0.025: default 0.8.
        assert_eq!(DrawConfig::default().text_scale(), 0.8);
        assert_eq!(parse_draw_config("textSize = 0.05").text_scale(), 2.0);
    }

    #[test]
    fn a_draw_box_carries_its_centre_and_inclusive_lengths() {
        let drawn = draw_box(at(100, 64, 100), at(105, 64, 100)).expect("distinct points");
        assert_eq!(drawn.centre, [103.0, 64.5, 100.5]);
        assert_eq!(drawn.lengths, [6, 1, 1]);
        assert_eq!(drawn.segments.len(), 12);
        assert!(draw_box(at(1, 2, 3), at(1, 2, 3)).is_none());
        let mut session = Session::new();
        session.click(at(100, 64, 100), false);
        assert!(
            session.draw_boxes().is_empty(),
            "an unfinished box has no draw box"
        );
        session.preview(Some(at(103, 64, 100)));
        let boxes = session.draw_boxes();
        assert_eq!(boxes.len(), 1, "the preview is a draw box");
        assert_eq!(boxes[0].lengths, [4, 1, 1]);
    }

    #[test]
    fn the_axis_labels_sit_on_the_nearest_edges() {
        // Camera south of the box (higher z than max z): the nearest X edge is
        // the max-z face, its label at that edge's midpoint, lifted by `lift`.
        let drawn = draw_box(at(100, 64, 100), at(105, 64, 100)).expect("box");
        let labels = axis_labels(&drawn, [103.0, 65.0, 110.0], 0.1);
        assert_eq!(labels.len(), 3);
        let by_axis = |axis: Axis| {
            labels
                .iter()
                .find(|label| label.axis == axis)
                .expect("one label per axis")
        };
        assert_eq!(by_axis(Axis::X).text, "6");
        assert_eq!(by_axis(Axis::Y).text, "1");
        assert_eq!(by_axis(Axis::Z).text, "1");
        assert_eq!(by_axis(Axis::X).at, [103.0, 65.1, 101.0]);
        assert!(by_axis(Axis::Y).at[1] > 64.0, "labels lift off the edge");
    }

    #[test]
    fn every_edge_runs_parallel_to_its_axis() {
        let segments = box_edges(at(-2, 60, 7), at(4, 63, 11)).expect("box");
        for edge in &segments {
            let changed: Vec<usize> = (0..3)
                .filter(|&i| (edge.from[i] - edge.to[i]).abs() > f64::EPSILON)
                .collect();
            let expected = match edge.axis {
                Axis::X => vec![0],
                Axis::Y => vec![1],
                Axis::Z => vec![2],
            };
            assert_eq!(changed, expected, "an edge moves only on its own axis");
        }
    }
}
