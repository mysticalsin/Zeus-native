//! Zero-dependency instant calculator and unit converter for Zeus Command Bar.
//!
//! Supports arithmetic (`+`, `-`, `*`, `/`, `%`, `^`), unary sign, parentheses,
//! percentage forms (`20% of 150`, `150 + 10%`), hex/binary literals (`0xff`, `0b1010`),
//! constants (`pi`, `e`), math functions (`sqrt`, `abs`, `sin`, `cos`, `tan`, `ln`,
//! `log`, `round`, `floor`, `ceil`, `min`, `max`), and offline unit conversions
//! across length, mass, temperature, volume, data size, time, and CSS units.

const MAX_DEPTH: usize = 64;

#[derive(Debug, Clone, PartialEq)]
pub struct CalcResult {
    pub value: f64,
    pub formatted: String,
    pub detail: String,
}

#[derive(Debug, Clone, PartialEq)]
enum Token {
    Number(f64),
    Ident(String),
    Plus,
    Minus,
    Star,
    Slash,
    Percent,
    Caret,
    LParen,
    RParen,
    Comma,
}

/// Evaluates either a unit conversion (`12 km to mi`) or a math expression (`(15 + 5) * 2`).
/// Returns `None` for plain text queries that are not expressions or conversions so regular
/// Command Bar search stays quiet.
pub fn evaluate_query(raw: &str) -> Option<CalcResult> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.len() > 256 {
        return None;
    }
    if let Some(unit_res) = convert_unit(trimmed) {
        return Some(unit_res);
    }
    evaluate_math(trimmed)
}

/// Evaluates a pure arithmetic expression. Requires at least one operator, function call,
/// percentage, hex/binary prefix, or known constant so bare numbers like `"3000"` do not hijack search.
pub fn evaluate_math(raw: &str) -> Option<CalcResult> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.len() > 256 {
        return None;
    }
    let normalized = preprocess_percent_of(trimmed);
    let tokens = tokenize(&normalized)?;
    if tokens.is_empty() {
        return None;
    }
    let has_math_signal = tokens.iter().any(|t| {
        matches!(
            t,
            Token::Plus
                | Token::Minus
                | Token::Star
                | Token::Slash
                | Token::Percent
                | Token::Caret
                | Token::LParen
                | Token::Ident(_)
        )
    }) || trimmed.starts_with("0x")
        || trimmed.starts_with("0X")
        || trimmed.starts_with("0b")
        || trimmed.starts_with("0B");
    if !has_math_signal {
        return None;
    }

    let mut parser = Parser { tokens: &tokens, pos: 0 };
    let val = parser.parse_expr(0)?;
    if parser.pos != tokens.len() || !val.is_finite() {
        return None;
    }
    Some(CalcResult {
        value: val,
        formatted: format_number(val),
        detail: trimmed.to_string(),
    })
}

/// Rewrites natural `"X% of Y"` into `((X) / 100.0) * (Y)`.
fn preprocess_percent_of(s: &str) -> String {
    let lower = s.to_ascii_lowercase();
    if let Some(idx) = lower.find("% of ") {
        if s.is_char_boundary(idx) && s.is_char_boundary(idx + 5) {
            let left = s[..idx].trim();
            let right = s[idx + 5..].trim();
            if !left.is_empty() && !right.is_empty() {
                return format!("(({left})/100)*({right})");
            }
        }
    }
    s.to_string()
}

fn tokenize(s: &str) -> Option<Vec<Token>> {
    let bytes = s.as_bytes();
    let mut i = 0;
    let mut out = Vec::new();
    // Track whether each open parenthesis belongs to a function call so `min(5,100)` keeps its argument comma.
    let mut paren_is_func: Vec<bool> = Vec::new();
    while i < bytes.len() {
        let b = bytes[i];
        if b.is_ascii_whitespace() {
            i += 1;
            continue;
        }
        match b {
            b'+' => { out.push(Token::Plus); i += 1; }
            b'-' => { out.push(Token::Minus); i += 1; }
            b'*' => { out.push(Token::Star); i += 1; }
            b'/' => { out.push(Token::Slash); i += 1; }
            b'%' => { out.push(Token::Percent); i += 1; }
            b'^' => { out.push(Token::Caret); i += 1; }
            b'(' => {
                let is_func = matches!(out.last(), Some(Token::Ident(_)));
                paren_is_func.push(is_func);
                out.push(Token::LParen);
                i += 1;
            }
            b')' => {
                let _ = paren_is_func.pop();
                out.push(Token::RParen);
                i += 1;
            }
            b',' => { out.push(Token::Comma); i += 1; }
            b'0' if i + 2 < bytes.len() && (bytes[i + 1] == b'x' || bytes[i + 1] == b'X') => {
                let start = i + 2;
                let mut end = start;
                while end < bytes.len() && bytes[end].is_ascii_hexdigit() {
                    end += 1;
                }
                if end == start {
                    return None;
                }
                let n = u64::from_str_radix(&s[start..end], 16).ok()?;
                out.push(Token::Number(n as f64));
                i = end;
            }
            b'0' if i + 2 < bytes.len() && (bytes[i + 1] == b'b' || bytes[i + 1] == b'B') => {
                let start = i + 2;
                let mut end = start;
                while end < bytes.len() && (bytes[end] == b'0' || bytes[end] == b'1') {
                    end += 1;
                }
                if end == start {
                    return None;
                }
                let n = u64::from_str_radix(&s[start..end], 2).ok()?;
                out.push(Token::Number(n as f64));
                i = end;
            }
            b'0'..=b'9' | b'.' => {
                let start = i;
                let mut saw_dot = false;
                let in_func_args = paren_is_func.last().copied().unwrap_or(false);
                while i < bytes.len() {
                    let c = bytes[i];
                    if c.is_ascii_digit() {
                        i += 1;
                    } else if c == b'.' && !saw_dot {
                        saw_dot = true;
                        i += 1;
                    } else if c == b'_' {
                        i += 1;
                    } else if c == b',' && !saw_dot && !in_func_args && looks_like_thousands(bytes, i) {
                        i += 1;
                    } else {
                        break;
                    }
                }
                // Scientific notation e.g. 1e5, 2.5e-3
                if i < bytes.len() && (bytes[i] == b'e' || bytes[i] == b'E') {
                    let save = i;
                    i += 1;
                    if i < bytes.len() && (bytes[i] == b'+' || bytes[i] == b'-') {
                        i += 1;
                    }
                    let exp_start = i;
                    while i < bytes.len() && bytes[i].is_ascii_digit() {
                        i += 1;
                    }
                    if i == exp_start {
                        i = save;
                    }
                }
                let clean: String = s[start..i].chars().filter(|&c| c != '_' && c != ',').collect();
                let n: f64 = clean.parse().ok()?;
                if !n.is_finite() {
                    return None;
                }
                out.push(Token::Number(n));
            }
            b'a'..=b'z' | b'A'..=b'Z' => {
                let start = i;
                while i < bytes.len() && bytes[i].is_ascii_alphabetic() {
                    i += 1;
                }
                let word = s[start..i].to_ascii_lowercase();
                // Allow "x" between numbers as multiplication (e.g. 1920 x 1080)
                if word == "x" && matches!(out.last(), Some(Token::Number(_) | Token::RParen)) {
                    out.push(Token::Star);
                } else {
                    out.push(Token::Ident(word));
                }
            }
            _ => {
                // Support Unicode × and ÷ operators
                let ch = s[i..].chars().next()?;
                match ch {
                    '×' => { out.push(Token::Star); i += ch.len_utf8(); }
                    '÷' => { out.push(Token::Slash); i += ch.len_utf8(); }
                    '−' => { out.push(Token::Minus); i += ch.len_utf8(); }
                    'π' => { out.push(Token::Ident("pi".into())); i += ch.len_utf8(); }
                    _ => return None,
                }
            }
        }
    }
    Some(out)
}

fn looks_like_thousands(bytes: &[u8], i: usize) -> bool {
    i > 0
        && bytes[i - 1].is_ascii_digit()
        && i + 3 < bytes.len()
        && bytes[i + 1].is_ascii_digit()
        && bytes[i + 2].is_ascii_digit()
        && bytes[i + 3].is_ascii_digit()
        && (i + 4 >= bytes.len() || !bytes[i + 4].is_ascii_digit())
}

struct Parser<'a> {
    tokens: &'a [Token],
    pos: usize,
}

impl<'a> Parser<'a> {
    fn peek(&self) -> Option<&Token> {
        self.tokens.get(self.pos)
    }

    fn parse_expr(&mut self, depth: usize) -> Option<f64> {
        if depth > MAX_DEPTH {
            return None;
        }
        let mut lhs = self.parse_term(depth + 1)?;
        while let Some(tok) = self.peek() {
            match tok {
                Token::Plus => {
                    self.pos += 1;
                    let (rhs, is_pct) = self.parse_term_with_pct(depth + 1)?;
                    lhs = if is_pct { lhs + lhs * rhs } else { lhs + rhs };
                    if !lhs.is_finite() {
                        return None;
                    }
                }
                Token::Minus => {
                    self.pos += 1;
                    let (rhs, is_pct) = self.parse_term_with_pct(depth + 1)?;
                    lhs = if is_pct { lhs - lhs * rhs } else { lhs - rhs };
                    if !lhs.is_finite() {
                        return None;
                    }
                }
                _ => break,
            }
        }
        Some(lhs)
    }

    fn parse_term_with_pct(&mut self, depth: usize) -> Option<(f64, bool)> {
        // Detect standalone "N%" for "150 + 10%" additive percent semantics
        let start = self.pos;
        if let Some(Token::Number(n)) = self.peek().cloned() {
            if matches!(self.tokens.get(start + 1), Some(Token::Percent))
                && !matches!(
                    self.tokens.get(start + 2),
                    Some(
                        Token::Number(_)
                            | Token::LParen
                            | Token::Ident(_)
                            | Token::Star
                            | Token::Slash
                            | Token::Caret
                            | Token::Percent
                    )
                )
            {
                self.pos = start + 2;
                return Some((n / 100.0, true));
            }
        }
        Some((self.parse_term(depth)?, false))
    }

    fn parse_term(&mut self, depth: usize) -> Option<f64> {
        if depth > MAX_DEPTH {
            return None;
        }
        let mut lhs = self.parse_unary(depth + 1)?;
        while let Some(tok) = self.peek() {
            match tok {
                Token::Star => {
                    self.pos += 1;
                    lhs *= self.parse_unary(depth + 1)?;
                    if !lhs.is_finite() {
                        return None;
                    }
                }
                Token::Slash => {
                    self.pos += 1;
                    let rhs = self.parse_unary(depth + 1)?;
                    if rhs == 0.0 || !rhs.is_finite() {
                        return None;
                    }
                    lhs /= rhs;
                    if !lhs.is_finite() {
                        return None;
                    }
                }
                Token::Percent => {
                    self.pos += 1;
                    // Binary modulo only when directly followed by a primary value;
                    // `+` or `-` after `%` ends the postfix percentage (e.g. `50% - 1 = -0.5`).
                    if matches!(
                        self.peek(),
                        Some(Token::Number(_) | Token::LParen | Token::Ident(_))
                    ) {
                        let rhs = self.parse_unary(depth + 1)?;
                        if rhs == 0.0 || !rhs.is_finite() {
                            return None;
                        }
                        lhs %= rhs;
                    } else {
                        lhs /= 100.0;
                    }
                    if !lhs.is_finite() {
                        return None;
                    }
                }
                _ => break,
            }
        }
        Some(lhs)
    }

    fn parse_unary(&mut self, depth: usize) -> Option<f64> {
        if depth > MAX_DEPTH {
            return None;
        }
        match self.peek() {
            Some(Token::Plus) => {
                self.pos += 1;
                self.parse_unary(depth + 1)
            }
            Some(Token::Minus) => {
                self.pos += 1;
                let v = -self.parse_unary(depth + 1)?;
                if v.is_finite() { Some(v) } else { None }
            }
            _ => self.parse_power(depth + 1),
        }
    }

    fn parse_power(&mut self, depth: usize) -> Option<f64> {
        if depth > MAX_DEPTH {
            return None;
        }
        let base = self.parse_primary(depth + 1)?;
        if matches!(self.peek(), Some(Token::Caret)) {
            self.pos += 1;
            let exp = self.parse_unary(depth + 1)?;
            let out = base.powf(exp);
            if !out.is_finite() {
                return None;
            }
            return Some(out);
        }
        Some(base)
    }

    fn parse_primary(&mut self, depth: usize) -> Option<f64> {
        if depth > MAX_DEPTH {
            return None;
        }
        match self.peek()?.clone() {
            Token::Number(n) => {
                self.pos += 1;
                Some(n)
            }
            Token::LParen => {
                self.pos += 1;
                let v = self.parse_expr(depth + 1)?;
                if !matches!(self.peek(), Some(Token::RParen)) {
                    return None;
                }
                self.pos += 1;
                Some(v)
            }
            Token::Ident(name) => {
                self.pos += 1;
                if matches!(self.peek(), Some(Token::LParen)) {
                    self.pos += 1;
                    let mut args = Vec::new();
                    if !matches!(self.peek(), Some(Token::RParen)) {
                        loop {
                            args.push(self.parse_expr(depth + 1)?);
                            if matches!(self.peek(), Some(Token::Comma)) {
                                self.pos += 1;
                            } else {
                                break;
                            }
                        }
                    }
                    if !matches!(self.peek(), Some(Token::RParen)) {
                        return None;
                    }
                    self.pos += 1;
                    let out = eval_func(&name, &args)?;
                    if out.is_finite() { Some(out) } else { None }
                } else {
                    match name.as_str() {
                        "pi" => Some(std::f64::consts::PI),
                        "e" => Some(std::f64::consts::E),
                        _ => None,
                    }
                }
            }
            _ => None,
        }
    }
}

fn eval_func(name: &str, args: &[f64]) -> Option<f64> {
    match (name, args) {
        ("sqrt", [a]) if *a >= 0.0 => Some(a.sqrt()),
        ("abs", [a]) => Some(a.abs()),
        ("sin", [a]) => Some(a.sin()),
        ("cos", [a]) => Some(a.cos()),
        ("tan", [a]) => Some(a.tan()),
        ("ln", [a]) if *a > 0.0 => Some(a.ln()),
        ("log" | "log10", [a]) if *a > 0.0 => Some(a.log10()),
        ("log2", [a]) if *a > 0.0 => Some(a.log2()),
        ("round", [a]) => Some(a.round()),
        ("floor", [a]) => Some(a.floor()),
        ("ceil", [a]) => Some(a.ceil()),
        ("min", [a, b]) => Some(a.min(*b)),
        ("max", [a, b]) => Some(a.max(*b)),
        ("pow", [a, b]) => Some(a.powf(*b)),
        _ => None,
    }
}

// MARK: Unit Conversion

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Dimension {
    Length,
    Mass,
    Temp,
    Volume,
    Data,
    Time,
    Css,
}

#[derive(Debug, Clone, Copy)]
struct UnitDef {
    dim: Dimension,
    factor_to_base: f64,
    label: &'static str,
}

fn lookup_unit(raw: &str) -> Option<UnitDef> {
    match raw.to_ascii_lowercase().as_str() {
        // Length (base: meter)
        "mm" | "millimeter" | "millimeters" => Some(UnitDef { dim: Dimension::Length, factor_to_base: 0.001, label: "mm" }),
        "cm" | "centimeter" | "centimeters" => Some(UnitDef { dim: Dimension::Length, factor_to_base: 0.01, label: "cm" }),
        "m" | "meter" | "meters" => Some(UnitDef { dim: Dimension::Length, factor_to_base: 1.0, label: "m" }),
        "km" | "kilometer" | "kilometers" => Some(UnitDef { dim: Dimension::Length, factor_to_base: 1000.0, label: "km" }),
        "in" | "inch" | "inches" => Some(UnitDef { dim: Dimension::Length, factor_to_base: 0.0254, label: "in" }),
        "ft" | "foot" | "feet" => Some(UnitDef { dim: Dimension::Length, factor_to_base: 0.3048, label: "ft" }),
        "yd" | "yard" | "yards" => Some(UnitDef { dim: Dimension::Length, factor_to_base: 0.9144, label: "yd" }),
        "mi" | "mile" | "miles" => Some(UnitDef { dim: Dimension::Length, factor_to_base: 1609.344, label: "mi" }),

        // Mass (base: gram)
        "mg" | "milligram" | "milligrams" => Some(UnitDef { dim: Dimension::Mass, factor_to_base: 0.001, label: "mg" }),
        "g" | "gram" | "grams" => Some(UnitDef { dim: Dimension::Mass, factor_to_base: 1.0, label: "g" }),
        "kg" | "kilogram" | "kilograms" => Some(UnitDef { dim: Dimension::Mass, factor_to_base: 1000.0, label: "kg" }),
        "oz" | "ounce" | "ounces" => Some(UnitDef { dim: Dimension::Mass, factor_to_base: 28.349523125, label: "oz" }),
        "lb" | "lbs" | "pound" | "pounds" => Some(UnitDef { dim: Dimension::Mass, factor_to_base: 453.59237, label: "lb" }),

        // Temperature (special-cased)
        "c" | "°c" | "celsius" => Some(UnitDef { dim: Dimension::Temp, factor_to_base: 0.0, label: "°C" }),
        "f" | "°f" | "fahrenheit" => Some(UnitDef { dim: Dimension::Temp, factor_to_base: 1.0, label: "°F" }),
        "k" | "kelvin" => Some(UnitDef { dim: Dimension::Temp, factor_to_base: 2.0, label: "K" }),

        // Volume (base: milliliter)
        "ml" | "milliliter" | "milliliters" => Some(UnitDef { dim: Dimension::Volume, factor_to_base: 1.0, label: "mL" }),
        "l" | "liter" | "liters" => Some(UnitDef { dim: Dimension::Volume, factor_to_base: 1000.0, label: "L" }),
        "floz" => Some(UnitDef { dim: Dimension::Volume, factor_to_base: 29.5735295625, label: "fl oz" }),
        "cup" | "cups" => Some(UnitDef { dim: Dimension::Volume, factor_to_base: 236.5882365, label: "cups" }),
        "pt" | "pint" | "pints" => Some(UnitDef { dim: Dimension::Volume, factor_to_base: 473.176473, label: "pt" }),
        "qt" | "quart" | "quarts" => Some(UnitDef { dim: Dimension::Volume, factor_to_base: 946.352946, label: "qt" }),
        "gal" | "gallon" | "gallons" => Some(UnitDef { dim: Dimension::Volume, factor_to_base: 3785.411784, label: "gal" }),

        // Data (base: byte)
        "b" | "byte" | "bytes" => Some(UnitDef { dim: Dimension::Data, factor_to_base: 1.0, label: "B" }),
        "kb" => Some(UnitDef { dim: Dimension::Data, factor_to_base: 1_000.0, label: "KB" }),
        "mb" => Some(UnitDef { dim: Dimension::Data, factor_to_base: 1_000_000.0, label: "MB" }),
        "gb" => Some(UnitDef { dim: Dimension::Data, factor_to_base: 1_000_000_000.0, label: "GB" }),
        "tb" => Some(UnitDef { dim: Dimension::Data, factor_to_base: 1_000_000_000_000.0, label: "TB" }),
        "kib" => Some(UnitDef { dim: Dimension::Data, factor_to_base: 1024.0, label: "KiB" }),
        "mib" => Some(UnitDef { dim: Dimension::Data, factor_to_base: 1_048_576.0, label: "MiB" }),
        "gib" => Some(UnitDef { dim: Dimension::Data, factor_to_base: 1_073_741_824.0, label: "GiB" }),
        "tib" => Some(UnitDef { dim: Dimension::Data, factor_to_base: 1_099_511_627_776.0, label: "TiB" }),

        // Time (base: second)
        "ms" | "millisecond" | "milliseconds" => Some(UnitDef { dim: Dimension::Time, factor_to_base: 0.001, label: "ms" }),
        "s" | "sec" | "secs" | "second" | "seconds" => Some(UnitDef { dim: Dimension::Time, factor_to_base: 1.0, label: "s" }),
        "min" | "mins" | "minute" | "minutes" => Some(UnitDef { dim: Dimension::Time, factor_to_base: 60.0, label: "min" }),
        "h" | "hr" | "hrs" | "hour" | "hours" => Some(UnitDef { dim: Dimension::Time, factor_to_base: 3600.0, label: "hr" }),
        "d" | "day" | "days" => Some(UnitDef { dim: Dimension::Time, factor_to_base: 86_400.0, label: "days" }),

        // CSS (base: px, assuming 16px root)
        "px" => Some(UnitDef { dim: Dimension::Css, factor_to_base: 1.0, label: "px" }),
        "rem" | "em" => Some(UnitDef { dim: Dimension::Css, factor_to_base: 16.0, label: "rem" }),
        "pt_css" | "points" => Some(UnitDef { dim: Dimension::Css, factor_to_base: 96.0 / 72.0, label: "pt" }),
        _ => None,
    }
}

/// Parses `"<number>[ ]<from_unit> (to|in|->) <to_unit>"` and returns the converted value.
pub fn convert_unit(raw: &str) -> Option<CalcResult> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.len() > 256 {
        return None;
    }
    let lower = trimmed.to_ascii_lowercase();
    // Check explicit " -> " and " to " before " in " (and use rfind for " in " so "10 in in cm" works).
    let (lhs, rhs) = if let Some(pos) = lower.find(" -> ") {
        if !trimmed.is_char_boundary(pos) || !trimmed.is_char_boundary(pos + 4) {
            return None;
        }
        (&trimmed[..pos], &trimmed[pos + 4..])
    } else if let Some(pos) = lower.find(" to ") {
        if !trimmed.is_char_boundary(pos) || !trimmed.is_char_boundary(pos + 4) {
            return None;
        }
        (&trimmed[..pos], &trimmed[pos + 4..])
    } else if let Some(pos) = lower.rfind(" in ") {
        if !trimmed.is_char_boundary(pos) || !trimmed.is_char_boundary(pos + 4) {
            return None;
        }
        (&trimmed[..pos], &trimmed[pos + 4..])
    } else {
        return None;
    };

    let lhs = lhs.trim();
    let to_unit_raw = rhs.trim();
    if lhs.is_empty() || to_unit_raw.is_empty() || to_unit_raw.contains(char::is_whitespace) {
        return None;
    }

    // Split numeric prefix from unit suffix (allows both "12 km" and "12km", "-40f")
    let mut split = 0;
    let bytes = lhs.as_bytes();
    if split < bytes.len() && (bytes[split] == b'+' || bytes[split] == b'-') {
        split += 1;
    }
    let mut saw_digit = false;
    let mut saw_dot = false;
    while split < bytes.len() {
        let c = bytes[split];
        if c.is_ascii_digit() {
            saw_digit = true;
            split += 1;
        } else if c == b'.' && !saw_dot {
            saw_dot = true;
            split += 1;
        } else {
            break;
        }
    }
    if !saw_digit {
        return None;
    }
    let value: f64 = lhs[..split].parse().ok()?;
    let from_unit_raw = lhs[split..].trim();
    if from_unit_raw.is_empty() || !value.is_finite() {
        return None;
    }

    let from = lookup_unit(from_unit_raw)?;
    let to = lookup_unit(to_unit_raw)?;
    if from.dim != to.dim {
        return None;
    }

    let converted = if from.dim == Dimension::Temp {
        convert_temp(value, from.factor_to_base as u8, to.factor_to_base as u8)
    } else {
        (value * from.factor_to_base) / to.factor_to_base
    };
    if !converted.is_finite() {
        return None;
    }
    let formatted = format!("{} {}", format_number(converted), to.label);
    let detail = format!("{} {} = {}", format_number(value), from.label, formatted);
    Some(CalcResult { value: converted, formatted, detail })
}

fn convert_temp(v: f64, from_id: u8, to_id: u8) -> f64 {
    let celsius = match from_id {
        0 => v,
        1 => (v - 32.0) * 5.0 / 9.0,
        2 => v - 273.15,
        _ => v,
    };
    match to_id {
        0 => celsius,
        1 => celsius * 9.0 / 5.0 + 32.0,
        2 => celsius + 273.15,
        _ => celsius,
    }
}

pub fn format_number(v: f64) -> String {
    if !v.is_finite() || v == 0.0 || v.abs() < 1e-12 {
        return "0".to_string();
    }
    if (v - v.round()).abs() < 1e-9 && v.abs() < 1e15 {
        let rounded = v.round() as i64;
        return format!("{rounded}");
    }
    if v.abs() >= 1e15 || v.abs() < 1e-6 {
        return format!("{v:.6e}");
    }
    let s = format!("{v:.6}");
    let trimmed = s.trim_end_matches('0').trim_end_matches('.');
    if trimmed == "-0" || trimmed.is_empty() {
        "0".to_string()
    } else {
        trimmed.to_string()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn evaluates_arithmetic_functions_percentages_and_radices() {
        assert_eq!(evaluate_query("(15 + 5) * 3 - 4 / 2").unwrap().formatted, "58");
        assert_eq!(evaluate_query("2^10").unwrap().formatted, "1024");
        assert_eq!(evaluate_query("20% of 150").unwrap().formatted, "30");
        assert_eq!(evaluate_query("150 + 10%").unwrap().formatted, "165");
        assert_eq!(evaluate_query("sqrt(144) + abs(-8)").unwrap().formatted, "20");
        assert_eq!(evaluate_query("0xff + 0b101").unwrap().formatted, "260");
        assert!(evaluate_query("3000").is_none());
        assert!(evaluate_query("1 / 0").is_none());
        assert!(evaluate_query("open safari").is_none());
    }

    #[test]
    fn converts_units_across_dimensions_and_rejects_mismatches() {
        let f_to_c = evaluate_query("72 f to c").unwrap();
        assert!((f_to_c.value - 22.222222).abs() < 1e-4);
        assert!(f_to_c.formatted.ends_with("°C"));

        let mi = evaluate_query("10 km to mi").unwrap();
        assert!((mi.value - 6.213712).abs() < 1e-4);

        let rem = evaluate_query("24px to rem").unwrap();
        assert_eq!(rem.formatted, "1.5 rem");

        let data = evaluate_query("2 GiB in MiB").unwrap();
        assert_eq!(data.formatted, "2048 MiB");

        assert!(evaluate_query("10 kg to km").is_none());
    }
}
