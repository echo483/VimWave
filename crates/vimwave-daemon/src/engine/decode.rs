//! Decode settled signal changes once, independently of zoom and watched rows.
pub mod compare;

use super::{MAX_WINDOW_WIDTH, WaveformEngine, tick_secs};
use serde::{Deserialize, Serialize};
use wellen::{Signal, TimeTableIdx};

#[derive(Deserialize)]
pub struct Request {
    args: Vec<String>,
    t_start: u64,
    t_end: u64,
    width: usize,
    time: u64,
}

#[derive(Clone, Serialize, Debug)]
struct Event {
    start: u64,
    end: u64,
    label: String,
    error: bool,
    // CS boundaries are not extra bytes in the navigation index.
    #[serde(skip)]
    cs_start: bool,
    #[serde(skip)]
    cs_end: bool,
}

#[derive(Serialize)]
pub struct Window {
    total: usize,
    visible: usize,
    errors: usize,
    next_error: Option<Event>,
    prev_error: Option<Event>,
    events: Vec<Event>,
    current: Option<Event>,
    prev: Option<Event>,
    next: Option<Event>,
}

pub(super) struct Index {
    args: Vec<String>,
    events: Vec<Event>,
    faults: Vec<usize>,
}

impl Index {
    fn emit(&mut self, start: u64, end: u64, label: String, error: bool) -> Result<(), String> {
        if self.events.len() >= 500_000 {
            return Err("decode exceeds 500k events; shorten capture".into());
        }
        if error {
            self.faults.push(self.events.len());
        }
        self.events.push(Event {
            start,
            end,
            label,
            error,
            cs_start: false,
            cs_end: false,
        });
        Ok(())
    }

    fn window(&self, r: &Request) -> Window {
        let all = &self.events;
        let lo = all.partition_point(|e| e.end < r.t_start);
        let hi = all.partition_point(|e| e.start <= r.t_end);
        let slice = &all[lo..hi];
        let before = all.partition_point(|e| e.start < r.time);
        let after = all.partition_point(|e| e.start <= r.time);
        // Collapse same-column starts using binary search, not a walk over every byte.
        let mut events = Vec::new();
        let mut rest = slice;
        let span = u128::from(r.t_end - r.t_start).max(1);
        while let Some(first) = rest.first() {
            let column = |e: &Event| {
                (u128::from(e.start.saturating_sub(r.t_start)) * r.width as u128)
                    .div_ceil(span)
                    .saturating_sub(1)
            };
            let col = column(first);
            let n = if rest.get(1).is_some_and(|e| column(e) == col) {
                rest.partition_point(|e| column(e) == col)
            } else {
                1
            };
            if n == 1 {
                events.push(first.clone())
            } else {
                events.push(Event {
                    start: first.start,
                    end: rest[n - 1].end,
                    label: format!("x{n}"),
                    cs_start: false,
                    cs_end: false,
                    error: self
                        .faults
                        .get(self.faults.partition_point(|&i| i < hi - rest.len()))
                        .is_some_and(|&i| i < hi - rest.len() + n),
                });
            }
            rest = &rest[n..];
        }
        Window {
            total: all.len(),
            visible: slice.len(),
            errors: self.faults.len(),
            next_error: self
                .faults
                .get(self.faults.partition_point(|&i| i < after))
                .map(|&i| all[i].clone()),
            prev_error: self
                .faults
                .partition_point(|&i| i < before)
                .checked_sub(1)
                .map(|j| all[self.faults[j]].clone()),
            events,
            prev: before.checked_sub(1).map(|i| all[i].clone()),
            next: all.get(after).cloned(),
            current: after
                .checked_sub(1)
                .map(|i| &all[i])
                .filter(|e| e.end >= r.time)
                .cloned(),
        }
    }
}

fn pin_count(args: &[String]) -> Result<usize, String> {
    let names = match args.first().map(String::as_str) {
        Some("spi") if (4..=6).contains(&args.len()) => {
            if args.len() == 6 || (args.len() == 5 && args[4].parse::<i64>().is_err()) {
                4
            } else {
                3
            }
        }
        Some("i2c") if args.len() == 3 => 2,
        Some("uart") if args.len() == 3 => 1,
        _ => {
            return Err("decode spi CLK MOSI CS [MISO] [MODE] | i2c SCL SDA | uart RX BAUD".into());
        }
    };
    Ok(names)
}

impl WaveformEngine {
    pub fn decode(&mut self, r: Request) -> Result<Window, String> {
        if !(1..=MAX_WINDOW_WIDTH).contains(&r.width) || r.t_start > r.t_end {
            return Err("invalid decode window".into());
        }
        Ok(self.index(&r.args)?.window(&r))
    }

    fn index(&mut self, args: &[String]) -> Result<&Index, String> {
        self.ensure_index(args)?;
        self.waveform
            .as_ref()
            .and_then(|wf| wf.decoded.as_ref())
            .ok_or_else(|| "missing decoder index".into())
    }

    fn ensure_index(&mut self, args: &[String]) -> Result<(), String> {
        let wf = self.waveform.as_ref().ok_or("no waveform open")?;
        if let Some(index) = &wf.decoded
            && index.args == args
        {
            return Ok(());
        }
        let protocol = args.first().map(String::as_str);
        let names = pin_count(args)?;
        let mut ids = Vec::new();
        for name in &args[1..=names] {
            let mut matches = self
                .signals
                .iter()
                .filter(|s| &s.full_name == name || &s.name == name);
            let info = matches
                .next()
                .ok_or_else(|| format!("unknown signal {name}"))?;
            if matches.next().is_some() {
                return Err(format!("ambiguous {name}: specify full path"));
            }
            if info.width != 1 || matches!(info.var_type.as_str(), "Real" | "String" | "Event") {
                return Err(format!("{name} must be one digital bit"));
            }
            if ids
                .iter()
                .any(|id| self.id_to_ref[id] == self.id_to_ref[&info.id])
            {
                return Err("decoder pins must be distinct".into());
            }
            ids.push(info.id);
        }
        self.ensure_loaded(&ids)?;
        let wf = self.waveform.as_mut().unwrap();
        let pins: Vec<_> = ids
            .iter()
            .map(|id| wf.get_signal(self.id_to_ref[id]).ok_or("missing signal"))
            .collect::<Result<_, _>>()?;
        let mut index = Index {
            args: args.to_vec(),
            events: vec![],
            faults: vec![],
        };
        match protocol {
            Some("spi") => {
                let mode = match args.get(names + 1).map(String::as_str).unwrap_or("0") {
                    "0" | "3" => true,
                    "1" | "2" => false,
                    _ => return Err("SPI mode must be 0..3".into()),
                };
                index.spi(&wf.times, &pins, mode)?;
            }
            Some("i2c") => index.i2c(&wf.times, pins[0], pins[1])?,
            _ => {
                let baud = args[2].parse::<u64>().map_err(|_| "invalid baud")?;
                let hz = wf
                    .rate
                    .map(|v| v as f64)
                    .or_else(|| self.timescale.and_then(tick_secs).map(|s| 1.0 / s))
                    .ok_or("UART requires a known timescale")?;
                let period = hz / baud as f64;
                if baud == 0 || period < 4.0 {
                    return Err("UART needs positive baud and at least four ticks per bit".into());
                }
                index.uart(&wf.times, pins[0], period)?;
            }
        }
        wf.decoded = Some(index);
        Ok(())
    }
}

type Bit = Option<bool>;
fn bit(s: &Signal, i: TimeTableIdx) -> Bit {
    match super::sample_signal(s, i).as_str() {
        "1" => Some(true),
        "0" => Some(false),
        _ => None,
    }
}

// Merge clock/control changes; skip intermediate delta cycles at a shared timestamp.
fn changes<'a>(
    a: &'a Signal,
    b: &'a Signal,
) -> impl Iterator<Item = (TimeTableIdx, Bit, Bit)> + 'a {
    let (mut x, mut y) = (a.time_indices(), b.time_indices());
    std::iter::from_fn(move || {
        let i = *x.first().into_iter().chain(y.first()).min()?;
        while x.first() == Some(&i) {
            x = &x[1..]
        }
        while y.first() == Some(&i) {
            y = &y[1..]
        }
        Some((i, bit(a, i), bit(b, i)))
    })
}

#[derive(Default)]
struct Byte {
    value: u8,
    unknown: bool,
}
impl Byte {
    fn push(&mut self, b: Bit) {
        self.unknown |= b.is_none();
        self.value = (self.value << 1) | u8::from(b == Some(true));
    }
    fn hex(&self) -> String {
        if self.unknown {
            "??".into()
        } else {
            format!("{:02X}", self.value)
        }
    }
}

impl Index {
    fn spi(&mut self, tt: &[u64], pins: &[&Signal], rising: bool) -> Result<(), String> {
        let (mut clk, mut cs) = (None, None);
        let (mut tx, mut rx) = (Byte::default(), Byte::default());
        let (mut n, mut start) = (0, 0);
        // Require a real select assertion; starting mid-transfer has no byte phase.
        let mut active = false;
        let mut frame = 0;
        for (i, c, s) in changes(pins[0], pins[2]) {
            let t = tt[i as usize];
            if s != Some(false) || c.is_none() {
                if n > 0 {
                    self.emit(start, t, format!("!{n}/8"), true)?;
                }
                if active && self.events.len() > frame {
                    self.events[frame].cs_start = true;
                    if s == Some(true) {
                        self.events.last_mut().unwrap().cs_end = true;
                    }
                }
                n = 0;
                active = false;
            } else if cs == Some(true) {
                frame = self.events.len();
                active = true;
            } else if active && clk == Some(!rising) && c == Some(rising) {
                if n == 0 {
                    start = t;
                    tx = Byte::default();
                    rx = Byte::default();
                }
                tx.push(bit(pins[1], i));
                if pins.len() == 4 {
                    rx.push(bit(pins[3], i));
                }
                n += 1;
                if n == 8 {
                    let mut label = tx.hex();
                    if pins.len() == 4 {
                        label.push('/');
                        label.push_str(&rx.hex());
                    }
                    self.emit(start, t, label, tx.unknown || rx.unknown)?;
                    n = 0;
                }
            }
            (clk, cs) = (c, s);
        }
        if n > 0 {
            self.emit(start, *tt.last().unwrap(), format!("!{n}/8"), true)?;
        }
        if active && self.events.len() > frame {
            self.events[frame].cs_start = true;
        }
        Ok(())
    }

    fn i2c(&mut self, tt: &[u64], scl: &Signal, sda: &Signal) -> Result<(), String> {
        let (mut clk, mut data) = (None, None);
        let (mut active, mut address) = (false, false);
        let (mut n, mut start, mut byte) = (0, 0, Byte::default());
        for (i, c, d) in changes(scl, sda) {
            let t = tt[i as usize];
            if c.is_none() {
                if active {
                    self.emit(if n > 0 { start } else { t }, t, "!SCL".into(), true)?;
                }
                active = false;
                n = 0;
            }
            if c == Some(true) && clk == Some(true) && data != d && (data.is_some() && d.is_some())
            {
                // STOP and repeated START can have one setup rise after the ACK.
                if active && n > 1 {
                    self.emit(start, t, format!("!{n}/9"), true)?;
                }
                let repeated = active;
                active = d == Some(false);
                address = true;
                n = 0;
                if active {
                    self.emit(t, t, if repeated { "Sr" } else { "S" }.into(), false)?;
                } else if repeated {
                    self.emit(t, t, "P".into(), false)?;
                }
            } else if active && clk == Some(false) && c == Some(true) {
                if n == 0 {
                    start = t;
                    byte = Byte::default();
                }
                if n < 8 {
                    byte.push(d);
                    n += 1;
                } else {
                    let label = if address && !byte.unknown {
                        format!(
                            "{:02X}{}",
                            byte.value >> 1,
                            if byte.value & 1 == 1 { 'R' } else { 'W' }
                        )
                    } else {
                        byte.hex()
                    };
                    let ack = match d {
                        Some(false) => "ACK",
                        Some(true) => "NACK",
                        None => "?",
                    };
                    self.emit(
                        start,
                        t,
                        format!("{label} {ack}"),
                        byte.unknown || d.is_none(),
                    )?;
                    address = false;
                    n = 0;
                }
            }
            (clk, data) = (c, d);
        }
        if active {
            self.emit(
                if n == 0 { *tt.last().unwrap() } else { start },
                *tt.last().unwrap(),
                "!cut".into(),
                true,
            )?;
        }
        Ok(())
    }

    fn uart(&mut self, tt: &[u64], rx: &Signal, period: f64) -> Result<(), String> {
        let mut prev = None;
        let mut busy = None;
        let mut last = None;
        for &i in rx.time_indices() {
            if last == Some(i) {
                continue;
            }
            last = Some(i);
            let t = tt[i as usize];
            let level = bit(rx, i);
            let fall = prev == Some(true) && level == Some(false);
            prev = level;
            if !fall || busy.is_some_and(|end| t <= end) {
                continue;
            }
            // Round each center relative to the start, not a rounded bit width.
            let center = |k: u32| t.saturating_add(((k as f64 + 0.5) * period).round() as u64);
            let sample = |k| bit(rx, super::time_to_idx(tt, center(k)));
            let end = center(9);
            if center(0) <= *tt.last().unwrap() && sample(0) != Some(false) {
                continue;
            }
            if end > *tt.last().unwrap() {
                self.emit(t, *tt.last().unwrap(), "!cut".into(), true)?;
                break;
            }
            let mut byte = Byte::default();
            for k in (1..=8).rev() {
                byte.push(sample(k));
            }
            let stop = sample(9) != Some(true);
            let mut label = byte.hex();
            if stop {
                label.push_str(" !stop");
            }
            self.emit(t, end, label, byte.unknown || stop)?;
            busy = Some(end);
        }
        Ok(())
    }
}
