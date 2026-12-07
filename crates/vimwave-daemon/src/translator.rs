use std::collections::HashMap;
use std::fs;
use std::path::Path;

use serde::{Deserialize, Serialize};

const MAX_MAPPING_BITS: u32 = 65_536;

/// Semantic value classification modeled on Surfer's `ValueKind`.
/// Decouples decoding (translators/radices) from UI highlight styling.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ValueKind {
    Normal,
    Undef,
    HighImp,
    DontCare,
    Weak,
    Error,
    Event,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TranslatedValue {
    pub text: String,
    pub kind: ValueKind,
}

#[derive(Debug, Clone)]
pub struct MappingEntry {
    pub pattern: String, // normalized lowercase bitstring (4/9-state allowed)
    pub label: String,
    pub kind: ValueKind,
}

/// Surfer-compatible `.map` translator (`.surfer/mappings/` and `.vimwave/mappings/`).
#[derive(Debug, Clone)]
pub struct MappingTranslator {
    pub name: String,
    pub bits: Option<u32>,
    pub entries: Vec<MappingEntry>,
}

impl MappingTranslator {
    pub fn parse(default_name: &str, content: &str) -> Result<Self, String> {
        let mut name = default_name.to_string();
        let mut bits: Option<u32> = None;
        let mut entries = Vec::new();

        for raw_line in content.lines() {
            let line = raw_line.split('#').next().unwrap_or("").trim();
            if line.is_empty() {
                continue;
            }
            if let Some((k, v)) = line.split_once('=') {
                let key = k.trim();
                let val = v.trim();
                if key.eq_ignore_ascii_case("name") {
                    name = val.to_string();
                    continue;
                } else if key.eq_ignore_ascii_case("bits") {
                    let parsed = val
                        .parse::<u32>()
                        .map_err(|e| format!("invalid Bits value '{val}': {e}"))?;
                    if parsed == 0 || parsed > MAX_MAPPING_BITS {
                        return Err(format!(
                            "Bits value {parsed} out of range (1..={MAX_MAPPING_BITS})"
                        ));
                    }
                    bits = Some(parsed);
                    continue;
                }
            }

            let mut parts = line.splitn(2, char::is_whitespace);
            let token = parts.next().unwrap_or("").trim();
            let label = parts.next().unwrap_or("").trim();
            if token.is_empty() || label.is_empty() {
                continue;
            }

            let (val_str, kind) = match (token.find('['), token.rfind(']')) {
                (Some(open), Some(close)) if close > open => {
                    (&token[..open], parse_kind(&token[open + 1..close]))
                }
                (Some(_), _) | (_, Some(_)) => {
                    return Err(format!("malformed bracket syntax in mapping token '{token}'"));
                }
                (None, None) => (token, ValueKind::Normal),
            };

            let pattern = parse_mapping_value_to_bits(val_str)?;
            if pattern.len() > MAX_MAPPING_BITS as usize {
                return Err(format!(
                    "mapping literal exceeds max width ({MAX_MAPPING_BITS} bits)"
                ));
            }
            entries.push(MappingEntry {
                pattern,
                label: label.to_string(),
                kind,
            });
        }

        let target_width = bits.unwrap_or_else(|| {
            entries
                .iter()
                .map(|e| e.pattern.len() as u32)
                .max()
                .unwrap_or(1)
        }) as usize;

        for entry in &mut entries {
            if entry.pattern.len() < target_width {
                let pad = target_width - entry.pattern.len();
                entry.pattern = format!("{}{}", "0".repeat(pad), entry.pattern);
            }
        }

        Ok(Self {
            name,
            bits,
            entries,
        })
    }

    pub fn load_file(path: &Path) -> Result<Self, String> {
        let content = fs::read_to_string(path)
            .map_err(|e| format!("failed to read mapping '{}': {e}", path.display()))?;
        let default_name = path
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("mapping");
        Self::parse(default_name, &content)
    }

    pub fn translate(&self, raw_bin: &str) -> TranslatedValue {
        let norm = raw_bin.to_ascii_lowercase();
        for entry in &self.entries {
            if pattern_matches(&entry.pattern, &norm) {
                return TranslatedValue {
                    text: entry.label.clone(),
                    kind: entry.kind,
                };
            }
        }
        let kind = classify_bitstring(&norm);
        TranslatedValue {
            text: format_hex(&norm),
            kind,
        }
    }
}

pub struct TranslatorRegistry {
    mappings: HashMap<String, MappingTranslator>,
}

impl TranslatorRegistry {
    pub fn new() -> Self {
        Self {
            mappings: HashMap::new(),
        }
    }

    pub fn load_dir(&mut self, dir: &Path) -> Vec<String> {
        let mut loaded = Vec::new();
        let Ok(rd) = fs::read_dir(dir) else {
            return loaded;
        };
        for entry in rd.flatten() {
            let path = entry.path();
            if path.is_file()
                && let Ok(map) = MappingTranslator::load_file(&path)
            {
                loaded.push(map.name.clone());
                self.mappings.insert(map.name.clone(), map);
            }
        }
        loaded.sort();
        loaded
    }

    pub fn register_mapping(&mut self, map: MappingTranslator) {
        self.mappings.insert(map.name.clone(), map);
    }

    pub fn list_names(&self) -> Vec<String> {
        let mut names = vec![
            "hex".to_string(),
            "bin".to_string(),
            "udec".to_string(),
            "sdec".to_string(),
            "be_hex".to_string(),
            "ascii".to_string(),
        ];
        let mut custom: Vec<String> = self.mappings.keys().cloned().collect();
        custom.sort();
        names.extend(custom);
        names
    }

    /// Returns translators sensible for a signal of `width` bits:
    /// - 1-bit scalars: `bin` + any 1-bit `.map` translators (skip hex/udec/sdec/ascii noise).
    /// - Multi-bit vectors: `hex`, `udec`, `sdec`, `bin`, plus `be_hex` (>=16-bit byte multiples)
    ///   and `ascii` (>=8-bit byte multiples), plus `.map` translators whose declared `Bits`
    ///   matches `width` (or has no `Bits` restriction).
    ///
    /// Parameterized `q<I>.<F>` / `uq<I>.<F>` fixed-point formats are accepted dynamically
    /// by `translate()` on any bit-vector without bloating the default `r` cycle list.
    pub fn list_names_for_width(&self, width: u32) -> Vec<String> {
        let mut names = if width <= 1 {
            vec!["bin".to_string()]
        } else {
            let mut v = vec![
                "hex".to_string(),
                "udec".to_string(),
                "sdec".to_string(),
                "bin".to_string(),
            ];
            if width >= 16 && width.is_multiple_of(8) {
                v.push("be_hex".to_string());
            }
            if width >= 8 && width.is_multiple_of(8) {
                v.push("ascii".to_string());
            }
            v
        };
        let mut custom: Vec<String> = self
            .mappings
            .values()
            .filter(|m| m.bits.is_none_or(|b| b == width))
            .map(|m| m.name.clone())
            .collect();
        custom.sort();
        names.extend(custom);
        names
    }

    pub fn translate(&self, format: &str, raw: &str, width: u32) -> TranslatedValue {
        if raw == "Event" {
            return TranslatedValue {
                text: "Event".to_string(),
                kind: ValueKind::Event,
            };
        }
        if !is_bitstring(raw) {
            return TranslatedValue {
                text: raw.to_string(),
                kind: ValueKind::Normal,
            };
        }

        if let Some(map) = self.mappings.get(format) {
            return map.translate(raw);
        }

        let norm = raw.to_ascii_lowercase();
        let kind = classify_bitstring(&norm);

        let text = match format {
            "bin" => norm,
            "udec" => {
                if kind == ValueKind::Normal {
                    format_udec(&norm)
                } else {
                    format_hex(&norm)
                }
            }
            "sdec" => {
                if kind == ValueKind::Normal {
                    format_sdec(&norm)
                } else {
                    format_hex(&norm)
                }
            }
            "be_hex" | "bswap" | "bswap_hex" => format_be_hex(&norm),
            "ascii" => {
                if kind == ValueKind::Normal {
                    format_ascii(&norm)
                } else {
                    format_hex(&norm)
                }
            }
            other => {
                if let Some((signed, frac_bits)) = parse_fixed_point_spec(other) {
                    if kind == ValueKind::Normal {
                        format_fixed_point(&norm, signed, frac_bits)
                    } else {
                        format_hex(&norm)
                    }
                } else if width == 1 {
                    norm
                } else {
                    format_hex(&norm)
                }
            }
        };

        TranslatedValue { text, kind }
    }
}

pub fn classify_bitstring(s: &str) -> ValueKind {
    if s.contains('x') || s.contains('u') || s.contains('w') {
        ValueKind::Undef
    } else if s.contains('z') {
        ValueKind::HighImp
    } else if s.contains('-') {
        ValueKind::DontCare
    } else if s.contains('h') || s.contains('l') {
        ValueKind::Weak
    } else {
        ValueKind::Normal
    }
}

fn is_bitstring(s: &str) -> bool {
    !s.is_empty()
        && s.bytes().all(|b| {
            matches!(
                b.to_ascii_lowercase(),
                b'0' | b'1' | b'x' | b'z' | b'h' | b'u' | b'w' | b'l' | b'-'
            )
        })
}

/// Arbitrary-width safe hex formatting. Preserves 'X'/'Z' per nibble instead of failing or truncating.
pub fn format_hex(bin: &str) -> String {
    if bin.is_empty() {
        return "?".to_string();
    }
    if bin.len() == 1 {
        return bin.to_string();
    }
    let pad = (4 - (bin.len() % 4)) % 4;
    let padded = format!("{}{bin}", "0".repeat(pad));
    let mut out = String::with_capacity(2 + padded.len() / 4);
    out.push_str("0x");
    const HEX: &[u8; 16] = b"0123456789ABCDEF";
    for chunk in padded.as_bytes().chunks(4) {
        if chunk.iter().all(|&b| b == b'0' || b == b'1') {
            let mut nibble = 0usize;
            for &b in chunk {
                nibble = (nibble << 1) | ((b - b'0') as usize);
            }
            out.push(HEX[nibble] as char);
        } else if chunk.iter().any(|&b| b == b'x' || b == b'u' || b == b'w') {
            out.push('X');
        } else if chunk.contains(&b'z') {
            out.push('Z');
        } else {
            out.push('?');
        }
    }
    out
}

/// Arbitrary-width unsigned decimal conversion via base-10 accumulation.
fn format_udec(bin: &str) -> String {
    let mut digits: Vec<u8> = vec![0];
    for b in bin.bytes() {
        let mut carry = if b == b'1' { 1u8 } else { 0u8 };
        for d in &mut digits {
            let v = (*d) * 2 + carry;
            *d = v % 10;
            carry = v / 10;
        }
        if carry > 0 {
            digits.push(carry);
        }
    }
    digits
        .iter()
        .rev()
        .map(|d| (b'0' + *d) as char)
        .collect()
}

/// Arbitrary-width signed two's-complement decimal conversion.
fn format_sdec(bin: &str) -> String {
    if bin.is_empty() {
        return "0".to_string();
    }
    if !bin.starts_with('1') {
        return format_udec(bin);
    }
    let mut inverted: Vec<u8> = bin
        .bytes()
        .map(|b| if b == b'1' { b'0' } else { b'1' })
        .collect();
    let mut carry = 1u8;
    for b in inverted.iter_mut().rev() {
        let v = (*b - b'0') + carry;
        *b = b'0' + (v & 1);
        carry = v >> 1;
    }
    let mag_str = String::from_utf8(inverted).unwrap_or_default();
    format!("-{}", format_udec(&mag_str))
}

/// Reverses byte order for network-byte-order / Ethernet / ITCH wire-order inspection.
/// Preserves 4-state `X`/`Z` nibbles without coercing them to zero.
fn format_be_hex(bin: &str) -> String {
    let pad = (8 - (bin.len() % 8)) % 8;
    let padded = format!("{}{bin}", "0".repeat(pad));
    let mut swapped = String::with_capacity(padded.len());
    for byte_chunk in padded.as_bytes().chunks(8).rev() {
        if let Ok(s) = std::str::from_utf8(byte_chunk) {
            swapped.push_str(s);
        }
    }
    format_hex(&swapped)
}

/// Parses fixed-point specs:
/// - Signed:   `q<int>.<frac>` or `q.<frac>` (e.g. `q16.16`, `q8.8`, `q32.32`, `q.16`)
/// - Unsigned: `uq<int>.<frac>` or `uq.<frac>` (e.g. `uq16.16`, `uq24.8`)
///
/// Returns `Some((signed, frac_bits))` with `frac_bits <= 120` (exact `u128` fractional arithmetic).
fn parse_fixed_point_spec(spec: &str) -> Option<(bool, usize)> {
    let lower = spec.trim().to_ascii_lowercase();
    let (signed, rest) = if let Some(r) = lower.strip_prefix("uq") {
        (false, r)
    } else {
        let r = lower.strip_prefix('q')?;
        (true, r)
    };
    let (int_part, frac_part) = rest.split_once('.')?;
    if !int_part.is_empty() {
        let int_bits: usize = int_part.parse().ok()?;
        if int_bits > MAX_MAPPING_BITS as usize {
            return None;
        }
    }
    let frac_bits: usize = frac_part.parse().ok()?;
    if frac_bits > 120 {
        return None;
    }
    Some((signed, frac_bits))
}

/// Exact arbitrary-width fixed-point formatter (zero IEEE-754 `f64` rounding loss).
/// Integer portion uses arbitrary-width base-10 conversion; fractional portion uses
/// exact `u128` base-10 long division (`10 * 2^120 < 2^128`, overflow-proof).
fn format_fixed_point(bin: &str, signed: bool, frac_bits: usize) -> String {
    if bin.is_empty() {
        return "0".to_string();
    }

    let neg = signed && bin.starts_with('1');
    let mag: String = if neg {
        // Exact 2's complement negation over arbitrary bit width
        let mut inv: Vec<u8> = bin
            .bytes()
            .map(|b| if b == b'0' { b'1' } else { b'0' })
            .collect();
        let mut carry = 1u8;
        for b in inv.iter_mut().rev() {
            let v = (*b - b'0') + carry;
            *b = b'0' + (v & 1);
            carry = v >> 1;
        }
        // If all-1s overflowed (most negative value, e.g. 1000..0), carry=1 represents leading 1.
        if carry == 1 {
            format!("1{}", String::from_utf8(inv).unwrap_or_default())
        } else {
            String::from_utf8(inv).unwrap_or_default()
        }
    } else {
        bin.to_string()
    };

    if frac_bits == 0 {
        let int_str = format_udec(&mag);
        return if neg && int_str != "0" {
            format!("-{int_str}")
        } else {
            int_str
        };
    }

    let (int_bits, frac_slice) = if mag.len() > frac_bits {
        let split = mag.len() - frac_bits;
        (&mag[..split], &mag[split..])
    } else {
        ("0", mag.as_str())
    };
    let int_str = format_udec(int_bits);

    // Pack fractional bits into low `frac_bits` of `u128` (zero-padded on the left if mag.len() < frac_bits).
    let mut rem: u128 = 0;
    for b in frac_slice.bytes() {
        rem = (rem << 1) | u128::from(b == b'1');
    }

    let mask: u128 = if frac_bits == 128 {
        u128::MAX
    } else {
        (1u128 << frac_bits) - 1
    };
    // Emit up to 12 decimal places (exact for binary fractions up to 2^-12, clean high-precision display beyond).
    let max_digits = frac_bits.clamp(1, 12);
    let mut frac_digits = String::with_capacity(max_digits);
    for _ in 0..max_digits {
        rem *= 10;
        let d = (rem >> frac_bits) as u8;
        rem &= mask;
        frac_digits.push((b'0' + d) as char);
        if rem == 0 {
            break;
        }
    }
    while frac_digits.len() > 1 && frac_digits.ends_with('0') {
        frac_digits.pop();
    }

    let is_zero = int_str == "0" && frac_digits == "0";
    if neg && !is_zero {
        format!("-{int_str}.{frac_digits}")
    } else {
        format!("{int_str}.{frac_digits}")
    }
}

fn format_ascii(bin: &str) -> String {
    let pad = (8 - (bin.len() % 8)) % 8;
    let padded = format!("{}{bin}", "0".repeat(pad));
    let mut out = String::with_capacity(padded.len() / 8 + 2);
    out.push('"');
    for chunk in padded.as_bytes().chunks(8) {
        let mut byte = 0u8;
        for &b in chunk {
            byte = (byte << 1) | (b - b'0');
        }
        if (0x20..=0x7E).contains(&byte) {
            out.push(byte as char);
        } else {
            out.push('.');
        }
    }
    out.push('"');
    out
}

fn parse_kind(s: &str) -> ValueKind {
    match s.trim().to_ascii_lowercase().as_str() {
        "undef" => ValueKind::Undef,
        "highimp" => ValueKind::HighImp,
        "dontcare" => ValueKind::DontCare,
        "weak" => ValueKind::Weak,
        "error" => ValueKind::Error,
        "event" => ValueKind::Event,
        _ => ValueKind::Normal,
    }
}

/// Arbitrary-width mapping literal parser.
/// Supports 0b (9-state), 0x (arbitrary width + 4/9-state nibbles like 0xAZ), 0o, and decimal.
fn parse_mapping_value_to_bits(raw: &str) -> Result<String, String> {
    let clean = raw.replace('_', "").to_ascii_lowercase();
    if let Some(rest) = clean.strip_prefix("0b") {
        if rest.is_empty() || !is_bitstring(rest) {
            return Err(format!("invalid binary literal '{raw}'"));
        }
        Ok(rest.to_string())
    } else if let Some(rest) = clean.strip_prefix("0x") {
        if rest.is_empty() {
            return Err(format!("empty hex literal '{raw}'"));
        }
        let mut out = String::with_capacity(rest.len() * 4);
        for ch in rest.chars() {
            match ch {
                '0'..='9' => {
                    let v = (ch as u8) - b'0';
                    out.push_str(&format!("{v:04b}"));
                }
                'a'..='f' => {
                    let v = 10 + ((ch as u8) - b'a');
                    out.push_str(&format!("{v:04b}"));
                }
                'x' | 'z' | 'u' | 'w' | 'h' | 'l' | '-' => {
                    for _ in 0..4 {
                        out.push(ch);
                    }
                }
                _ => return Err(format!("invalid hex digit '{ch}' in '{raw}'")),
            }
        }
        Ok(out)
    } else if let Some(rest) = clean.strip_prefix("0o") {
        if rest.is_empty() {
            return Err(format!("empty octal literal '{raw}'"));
        }
        let mut out = String::with_capacity(rest.len() * 3);
        for ch in rest.chars() {
            match ch {
                '0'..='7' => {
                    let v = (ch as u8) - b'0';
                    out.push_str(&format!("{v:03b}"));
                }
                'x' | 'z' | '-' => {
                    for _ in 0..3 {
                        out.push(ch);
                    }
                }
                _ => return Err(format!("invalid octal digit '{ch}' in '{raw}'")),
            }
        }
        Ok(out)
    } else {
        if clean.is_empty() || !clean.bytes().all(|b| b.is_ascii_digit()) {
            return Err(format!("invalid decimal literal '{raw}'"));
        }
        Ok(decimal_to_bits(&clean))
    }
}

/// Arbitrary-width base-10 string to binary conversion (no u128 overflow).
fn decimal_to_bits(dec: &str) -> String {
    let mut digits: Vec<u8> = dec.bytes().map(|b| b - b'0').collect();
    let mut bits = Vec::new();
    while digits.iter().any(|&d| d != 0) {
        let mut rem = 0u8;
        for d in &mut digits {
            let cur = rem * 10 + *d;
            *d = cur / 2;
            rem = cur % 2;
        }
        bits.push(if rem == 1 { '1' } else { '0' });
    }
    if bits.is_empty() {
        "0".to_string()
    } else {
        bits.into_iter().rev().collect()
    }
}

fn pattern_matches(pattern: &str, value: &str) -> bool {
    if pattern.len() == value.len() {
        return pattern == value;
    }
    let max_len = pattern.len().max(value.len());
    let p_pad = max_len - pattern.len();
    let v_pad = max_len - value.len();
    let p_bytes = pattern.as_bytes();
    let v_bytes = value.as_bytes();
    for i in 0..max_len {
        let pb = if i < p_pad { b'0' } else { p_bytes[i - p_pad] };
        let vb = if i < v_pad { b'0' } else { v_bytes[i - v_pad] };
        if pb != vb {
            return false;
        }
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn surfer_mapping_translator_parses_and_decodes() {
        let map_text = r#"
            # UART TX FSM
            Name = UART TX State
            Bits = 2
            0b00 ST_IDLE
            0x1[event] ST_START
            2 ST_DATA
            0b11[error] ST_STOP
        "#;
        let map = MappingTranslator::parse("uart", map_text).unwrap();
        assert_eq!(map.name, "UART TX State");
        assert_eq!(map.translate("00").text, "ST_IDLE");
        let st_start = map.translate("01");
        assert_eq!(st_start.text, "ST_START");
        assert_eq!(st_start.kind, ValueKind::Event);
        assert_eq!(map.translate("10").text, "ST_DATA");
        let st_stop = map.translate("11");
        assert_eq!(st_stop.text, "ST_STOP");
        assert_eq!(st_stop.kind, ValueKind::Error);
    }

    #[test]
    fn arbitrary_width_and_4state_radices() {
        let reg = TranslatorRegistry::new();
        assert_eq!(reg.translate("hex", "1010zzzz", 8).text, "0xAZ");
        assert_eq!(reg.translate("hex", "1010zzzz", 8).kind, ValueKind::HighImp);
        assert_eq!(reg.translate("sdec", "11111111", 8).text, "-1");
        assert_eq!(reg.translate("udec", "11111111", 8).text, "255");
        assert_eq!(reg.translate("ascii", "01001010", 8).text, "\"J\"");
    }

    #[test]
    fn rejects_malformed_brackets_and_supports_256bit_and_4state_hex_mappings() {
        // Reversed brackets must return Err, never panic
        assert!(MappingTranslator::parse("bad", "0b01]event[ BAD").is_err());
        // Oversized Bits must return Err, never OOM
        assert!(MappingTranslator::parse("oom", "Bits = 999999999\n0b0 A").is_err());

        // 256-bit hex literal (with Verilog underscores) + 4-state hex literal
        let wide_lit = "0xDEAD_BEEF_0000_0001_CAFE_BABE_0123_4567_DEAD_BEEF_0000_0001_CAFE_BABE_0123_4567";
        let map_text = format!("Name = WIDE\n{wide_lit} MAGIC256\n0xAZ[highimp] FLOAT_LO\n");
        let wide_map = MappingTranslator::parse("wide", &map_text).unwrap();
        let bits256 = parse_mapping_value_to_bits(wide_lit).unwrap();
        assert_eq!(bits256.len(), 256);
        assert_eq!(wide_map.translate(&bits256).text, "MAGIC256");

        let tr_z = wide_map.translate("1010zzzz");
        assert_eq!(tr_z.text, "FLOAT_LO");
        assert_eq!(tr_z.kind, ValueKind::HighImp);
    }

    #[test]
    fn quant_fixed_point_be_hex_and_width_filtered_translators() {
        let mut reg = TranslatorRegistry::new();
        let m2 = MappingTranslator::parse("LANE_STATE", "Name = LANE_STATE\nBits = 2\n0b00 ST_ARMED\n").unwrap();
        let m3 = MappingTranslator::parse("REJECT_CODE", "Name = REJECT_CODE\nBits = 3\n0b001[error] ERR_COLLAR\n").unwrap();
        reg.register_mapping(m2);
        reg.register_mapping(m3);

        // Width filtering prevents 2-bit LANE_STATE from polluting 16-bit cur_pos or 3-bit reject_code
        let w2 = reg.list_names_for_width(2);
        assert!(w2.contains(&"LANE_STATE".to_string()));
        assert!(!w2.contains(&"REJECT_CODE".to_string()));
        assert!(!w2.contains(&"ascii".to_string()));

        let w16 = reg.list_names_for_width(16);
        assert!(!w16.contains(&"LANE_STATE".to_string()));
        assert!(!w16.contains(&"REJECT_CODE".to_string()));
        assert!(w16.contains(&"be_hex".to_string()));
        assert!(w16.contains(&"ascii".to_string()));

        // Exact signed & unsigned fixed-point: Q16.16 (0x0001_8000 = 1.5, 0xFFFF_8000 = -0.5)
        let q_pos = reg.translate("q16.16", "00000000000000011000000000000000", 32);
        assert_eq!(q_pos.text, "1.5");
        assert_eq!(q_pos.kind, ValueKind::Normal);

        let q_neg = reg.translate("q16.16", "11111111111111111000000000000000", 32);
        assert_eq!(q_neg.text, "-0.5");

        // Unsigned UQ16.16 treats MSB=1 as positive (65535.5)
        let uq = reg.translate("uq16.16", "11111111111111111000000000000000", 32);
        assert_eq!(uq.text, "65535.5");

        // Most-negative 4-bit Q2.2 (`1000` = -2.0) must not overflow 2's complement
        let q_min = reg.translate("q2.2", "1000", 4);
        assert_eq!(q_min.text, "-2.0");

        // 4-state safety: X bits in Q16.16 must preserve ValueKind::Undef and fall back to hex
        let q_x = reg.translate("q16.16", "0000000000000001xxxxxxxx00000000", 32);
        assert_eq!(q_x.kind, ValueKind::Undef);
        assert_eq!(q_x.text, "0x0001XX00");

        // Byte-swap hex (be_hex) for Ethernet / ITCH network byte order + 4-state nibble preservation
        let be = reg.translate("be_hex", "00000001000000100000001100000100", 32);
        assert_eq!(be.text, "0x04030201");
        let be_z = reg.translate("be_hex", "00000001zzzzzzzz0000001100000100", 32);
        assert_eq!(be_z.text, "0x0403ZZ01");
        assert_eq!(be_z.kind, ValueKind::HighImp);

        // Adversarial huge frac_bits safely ignored (falls back to hex, no panic)
        let bad_q = reg.translate("q999999.999999", "00001010", 8);
        assert_eq!(bad_q.text, "0x0A");
    }
}
