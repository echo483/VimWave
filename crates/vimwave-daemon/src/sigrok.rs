//! Sigrok session v2: packed little-endian samples -> sparse wellen events.
use std::collections::{HashMap, HashSet};
use std::fs::File;
use std::io::{BufReader, Read};
use wellen::{
    Encoder, Hierarchy, HierarchyBuilder, ScopeType, SignalEncoding, SignalSource, Timescale,
    TimescaleUnit, VarDirection, VarType,
};
use zip::ZipArchive;

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn rate(text: &str) -> Result<u64> {
    let split = text
        .find(char::is_alphabetic)
        .ok_or("missing sample rate unit")?;
    let scale = match text[split..].to_ascii_lowercase().as_str() {
        "hz" => 1.,
        "khz" => 1e3,
        "mhz" => 1e6,
        "ghz" => 1e9,
        _ => return Err("unknown sample rate unit".into()),
    };
    let hz = text[..split].trim().parse::<f64>()? * scale;
    if !(1.0..=1e12).contains(&hz) || (hz - hz.round()).abs() > 0.0001 {
        return Err("expected positive integer Hz".into());
    }
    Ok(hz.round() as u64)
}

fn metadata(text: &str) -> Result<HashMap<&str, &str>> {
    let mut device = false;
    let mut fields = HashMap::new();
    for line in text.lines().map(str::trim) {
        if line.starts_with('[') {
            device = line == "[device 1]";
            if !device && line.starts_with("[device ") {
                return Err("multiple devices not supported".into());
            }
        } else if device && let Some((key, value)) = line.split_once('=') {
            fields.insert(key.trim(), value.trim());
        }
    }
    Ok(fields)
}

pub fn read(path: &str) -> Result<(Hierarchy, SignalSource, Vec<u64>, u64)> {
    let mut zip = ZipArchive::new(BufReader::new(File::open(path)?))?;
    let mut version = String::new();
    zip.by_name("version")?
        .take(16)
        .read_to_string(&mut version)?;
    if version.trim() != "2" {
        return Err("expected session version 2".into());
    }
    let mut text = String::new();
    zip.by_name("metadata")?
        .take(65537)
        .read_to_string(&mut text)?;
    if text.len() > 65536 {
        return Err("metadata too large".into());
    }
    let fields = metadata(&text)?;
    let get = |key: &str| {
        fields
            .get(key)
            .copied()
            .ok_or_else(|| format!("missing {key}"))
    };
    let hz = rate(get("samplerate")?)?;
    let unit: usize = get("unitsize")?.parse()?;
    let count: usize = get("total probes")?.parse()?;
    if !(1..=8).contains(&unit) || !(1..=64).contains(&count) {
        return Err("expected 1–64 digital probes and 1–8 bytes per sample".into());
    }
    let mut builder = HierarchyBuilder::new(
        Timescale {
            factor: 1,
            unit: TimescaleUnit::Unknown,
        },
        None,
        None,
    );
    builder.push_scope("logic", ScopeType::Module, None);
    let mut names = HashSet::new();
    let mut signals = [None; 64];
    let mut mask = 0u64;
    for (bit, slot) in signals.iter_mut().enumerate().take(count) {
        let Some(&name) = fields.get(format!("probe{}", bit + 1).as_str()) else {
            continue;
        };
        if bit >= unit * 8
            || name.is_empty()
            || name.chars().any(char::is_control)
            || !names.insert(name)
        {
            return Err(format!("invalid or duplicate probe {}", bit + 1).into());
        }
        let id = builder.new_signal(SignalEncoding::BitVector(1));
        builder.add_var(
            name,
            VarType::Wire,
            VarDirection::Input,
            None,
            None,
            None,
            id,
        );
        *slot = Some(id);
        mask |= 1 << bit;
    }
    if mask == 0 {
        return Err("no enabled digital probes".into());
    }
    builder.pop_scope();
    let hierarchy = builder.finish();
    let mut encoder = Encoder::new(&hierarchy);
    let prefix = format!("{}-", get("capturefile")?);
    let mut chunks = zip
        .file_names()
        .filter_map(|name| {
            name.strip_prefix(&prefix)
                .map(|n| n.parse::<usize>().map(|i| (i, name.to_owned())))
        })
        .collect::<std::result::Result<Vec<_>, _>>()?;
    chunks.sort_unstable();

    let mut buf = vec![0; 65536 / unit * unit];
    let mut sample = 0u64;
    let mut last_event = 0;
    let mut previous = 0;
    let mut changes = 0u64;
    for (index, (number, name)) in chunks.into_iter().enumerate() {
        if number != index + 1 {
            return Err("missing or duplicate logic chunk".into());
        }
        let mut file = zip.by_name(&name)?;
        let mut left = file.size();
        if left % unit as u64 != 0 || left > (1 << 30) - sample * unit as u64 {
            return Err("misaligned or oversized logic data (1 GiB limit)".into());
        }
        while left > 0 {
            let len = buf.len().min(left as usize);
            file.read_exact(&mut buf[..len])?;
            left -= len as u64;
            for bytes in buf[..len].chunks_exact(unit) {
                let value = if unit == 1 {
                    bytes[0] as u64
                } else {
                    let mut word = [0; 8];
                    word[..unit].copy_from_slice(bytes);
                    u64::from_le_bytes(word)
                };
                let mut diff = if sample == 0 {
                    mask
                } else {
                    (previous ^ value) & mask
                };
                if diff != 0 {
                    changes += diff.count_ones() as u64;
                    if changes > 32_000_000 {
                        return Err("capture exceeds 32M digital changes".into());
                    }
                    encoder.time_change(sample);
                    last_event = sample;
                    while diff != 0 {
                        let bit = diff.trailing_zeros() as usize;
                        let level = b'0' + ((value >> bit) & 1) as u8;
                        encoder.vcd_value_change(signals[bit].unwrap(), &[level]);
                        diff &= diff - 1;
                    }
                }
                previous = value;
                sample += 1;
            }
        }
        // Read to EOF for the ZIP CRC check.
        if file.read(&mut buf[..1])? != 0 {
            return Err("invalid logic chunk size".into());
        }
    }
    if sample == 0 {
        return Err("no logic samples".into());
    }
    if last_event < sample - 1 {
        encoder.time_change(sample - 1);
    }
    let (source, times) = encoder.finish();
    Ok((hierarchy, source, times, hz))
}
