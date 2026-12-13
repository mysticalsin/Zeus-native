//! Zero-dependency streaming multi-provider AI agent log parser.
//!
//! Parses local JSONL / log lines for OpenCode, GitHub Copilot (CLI/app logs +
//! shutdown metrics), and Cursor (`~/.cursor/projects/*/agent-transcripts/`),
//! extracting timestamp, model, project, and token counts without panicking on
//! truncated or malformed records.

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentLogRecord {
    pub timestamp: String,
    pub model: String,
    pub project: String,
    pub input_tokens: u64,
    pub output_tokens: u64,
    pub cache_write_tokens: u64,
    pub cache_read_tokens: u64,
}

/// Provider kind for C-ABI callers.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(i32)]
pub enum AgentProviderKind {
    OpenCode = 0,
    Copilot = 1,
    Cursor = 2,
}

/// Parses one chunk of JSONL or structured log text for the requested provider.
/// Returns compact TSV lines:
/// `timestamp\tmodel\tproject\tinput\toutput\tcache_write\tcache_read`
pub fn parse_agent_logs_tsv(provider: AgentProviderKind, text: &str) -> String {
    let records = parse_agent_logs(provider, text);
    let mut out = String::new();
    for (idx, r) in records.iter().enumerate() {
        if idx > 0 {
            out.push('\n');
        }
        out.push_str(&sanitize_field(&r.timestamp));
        out.push('\t');
        out.push_str(&sanitize_field(&r.model));
        out.push('\t');
        out.push_str(&sanitize_field(&r.project));
        out.push('\t');
        out.push_str(&r.input_tokens.to_string());
        out.push('\t');
        out.push_str(&r.output_tokens.to_string());
        out.push('\t');
        out.push_str(&r.cache_write_tokens.to_string());
        out.push('\t');
        out.push_str(&r.cache_read_tokens.to_string());
    }
    out
}

pub fn parse_agent_logs(provider: AgentProviderKind, text: &str) -> Vec<AgentLogRecord> {
    let mut out = Vec::new();
    for line in text.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        if let Some(rec) = parse_line(provider, trimmed) {
            if rec.input_tokens > 0
                || rec.output_tokens > 0
                || rec.cache_write_tokens > 0
                || rec.cache_read_tokens > 0
            {
                out.push(rec);
            }
        }
    }
    out
}

fn parse_line(provider: AgentProviderKind, line: &str) -> Option<AgentLogRecord> {
    // Copilot CLI also prints plain shutdown metrics lines like:
    // "2026-12-04T12:00:00Z [shutdown] model=claude-sonnet-4 prompt_tokens=1200 completion_tokens=450"
    if provider == AgentProviderKind::Copilot && !line.starts_with('{') {
        return parse_copilot_kv_line(line);
    }
    if !line.starts_with('{') {
        return None;
    }

    let timestamp = extract_json_string(line, "timestamp")
        .or_else(|| extract_json_string(line, "created_at"))
        .or_else(|| extract_json_string(line, "createdAt"))
        .or_else(|| extract_json_string(line, "time"))
        .or_else(|| extract_json_u64(line, "timestamp").map(|v| v.to_string()))
        .or_else(|| extract_json_u64(line, "createdAt").map(|v| v.to_string()))
        .unwrap_or_default();

    let default_model = match provider {
        AgentProviderKind::OpenCode => "opencode",
        AgentProviderKind::Copilot => "copilot",
        AgentProviderKind::Cursor => "cursor",
    };
    let model = extract_json_string(line, "model")
        .or_else(|| extract_json_string(line, "modelID"))
        .or_else(|| extract_json_string(line, "model_name"))
        .unwrap_or_else(|| default_model.to_string());

    let project = extract_json_string(line, "project")
        .or_else(|| extract_json_string(line, "cwd"))
        .or_else(|| extract_json_string(line, "workspace"))
        .or_else(|| extract_json_string(line, "repo"))
        .unwrap_or_default();

    let input_tokens = extract_json_u64(line, "input_tokens")
        .or_else(|| extract_json_u64(line, "prompt_tokens"))
        .or_else(|| extract_json_u64(line, "inputTokens"))
        .or_else(|| extract_json_u64(line, "promptTokens"))
        .or_else(|| extract_json_u64(line, "input"))
        .unwrap_or(0);

    let output_tokens = extract_json_u64(line, "output_tokens")
        .or_else(|| extract_json_u64(line, "completion_tokens"))
        .or_else(|| extract_json_u64(line, "outputTokens"))
        .or_else(|| extract_json_u64(line, "completionTokens"))
        .or_else(|| extract_json_u64(line, "output"))
        .unwrap_or(0);

    let cache_write_tokens = extract_json_u64(line, "cache_creation_input_tokens")
        .or_else(|| extract_json_u64(line, "cache_write_tokens"))
        .or_else(|| extract_json_u64(line, "cacheWrite"))
        .or_else(|| extract_json_u64(line, "write"))
        .unwrap_or(0);

    let cache_read_tokens = extract_json_u64(line, "cache_read_input_tokens")
        .or_else(|| extract_json_u64(line, "cached_input_tokens"))
        .or_else(|| extract_json_u64(line, "cache_read_tokens"))
        .or_else(|| extract_json_u64(line, "cacheRead"))
        .unwrap_or(0);

    if timestamp.is_empty()
        && input_tokens == 0
        && output_tokens == 0
        && cache_write_tokens == 0
        && cache_read_tokens == 0
    {
        return None;
    }

    Some(AgentLogRecord {
        timestamp,
        model,
        project,
        input_tokens,
        output_tokens,
        cache_write_tokens,
        cache_read_tokens,
    })
}

fn parse_copilot_kv_line(line: &str) -> Option<AgentLogRecord> {
    if !line.contains("tokens") && !line.contains("shutdown") {
        return None;
    }
    let mut timestamp = String::new();
    let mut model = "copilot".to_string();
    let mut project = String::new();
    let mut input = 0u64;
    let mut output = 0u64;
    let mut cache_read = 0u64;

    for token in line.split_whitespace() {
        if timestamp.is_empty() && token.len() >= 19 && token.contains('T') && token.ends_with('Z') {
            timestamp = token.trim_matches(&['[', ']'][..]).to_string();
            continue;
        }
        if let Some((k, v)) = token.split_once('=') {
            let val = v.trim_matches(&[',', ';', '"'][..]);
            match k {
                "model" => if !val.is_empty() { model = val.to_string(); },
                "project" | "repo" | "cwd" => project = val.to_string(),
                "input_tokens" | "prompt_tokens" | "input" => {
                    if let Ok(n) = val.parse::<u64>() { input = n; }
                }
                "output_tokens" | "completion_tokens" | "output" => {
                    if let Ok(n) = val.parse::<u64>() { output = n; }
                }
                "cached_tokens" | "cache_read_tokens" => {
                    if let Ok(n) = val.parse::<u64>() { cache_read = n; }
                }
                _ => {}
            }
        }
    }
    if input == 0 && output == 0 && cache_read == 0 {
        return None;
    }
    Some(AgentLogRecord {
        timestamp,
        model,
        project,
        input_tokens: input,
        output_tokens: output,
        cache_write_tokens: 0,
        cache_read_tokens: cache_read,
    })
}

/// Lexically scans JSON strings outside string literals so escaped `"key": value`
/// substrings embedded inside user/path values can never spoof real JSON object keys.
fn find_json_key_value_start<'a>(line: &'a str, key: &str) -> Option<&'a str> {
    let bytes = line.as_bytes();
    let key_bytes = key.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] != b'"' {
            i += 1;
            continue;
        }
        // Parse one complete JSON string literal starting at `i`.
        let str_start = i + 1;
        i += 1;
        let mut had_escape = false;
        let mut closed = false;
        while i < bytes.len() {
            let b = bytes[i];
            if b == b'\\' {
                had_escape = true;
                i += 1;
                if i < bytes.len() {
                    if let Some(ch) = line[i..].chars().next() {
                        i += ch.len_utf8();
                    } else {
                        break;
                    }
                }
            } else if b == b'"' {
                closed = true;
                break;
            } else {
                i += 1;
            }
        }
        if !closed {
            return None;
        }
        let str_end = i;
        i += 1; // advance past closing '"'

        // Check if this string literal is immediately followed by `:` (making it an object key).
        let mut colon = i;
        while colon < bytes.len() && bytes[colon].is_ascii_whitespace() {
            colon += 1;
        }
        if colon < bytes.len() && bytes[colon] == b':' {
            if !had_escape && &bytes[str_start..str_end] == key_bytes {
                let mut val_start = colon + 1;
                while val_start < bytes.len() && bytes[val_start].is_ascii_whitespace() {
                    val_start += 1;
                }
                return Some(&line[val_start..]);
            }
            i = colon + 1;
        }
    }
    None
}

fn extract_json_string(line: &str, key: &str) -> Option<String> {
    let rest = find_json_key_value_start(line, key)?;
    if !rest.starts_with('"') {
        return None;
    }
    let bytes = rest.as_bytes();
    let mut i = 1;
    let mut out = String::new();
    while i < bytes.len() {
        let b = bytes[i];
        if b == b'\\' {
            let Some(esc) = rest[i + 1..].chars().next() else {
                break;
            };
            i += 1 + esc.len_utf8();
            match esc {
                '"' => out.push('"'),
                '\\' => out.push('\\'),
                '/' => out.push('/'),
                'b' => out.push('\u{0008}'),
                'f' => out.push('\u{000C}'),
                'n' => out.push('\n'),
                'r' => out.push('\r'),
                't' => out.push('\t'),
                'u' => {
                    if i + 4 <= bytes.len() {
                        if let Ok(hex) = std::str::from_utf8(&bytes[i..i + 4]) {
                            if let Ok(code) = u32::from_str_radix(hex, 16) {
                                if let Some(ch) = char::from_u32(code) {
                                    out.push(ch);
                                }
                                i += 4;
                                continue;
                            }
                        }
                    }
                    out.push('u');
                }
                other => out.push(other),
            }
        } else if b == b'"' {
            return Some(out);
        } else {
            let ch = rest[i..].chars().next()?;
            out.push(ch);
            i += ch.len_utf8();
        }
    }
    None
}

fn extract_json_u64(line: &str, key: &str) -> Option<u64> {
    let rest = find_json_key_value_start(line, key)?;
    let bytes = rest.as_bytes();
    let mut end = 0;
    while end < bytes.len() && bytes[end].is_ascii_digit() {
        end += 1;
    }
    if end == 0 {
        return None;
    }
    rest[..end].parse::<u64>().ok()
}

fn sanitize_field(s: &str) -> String {
    s.chars().filter(|&c| c != '\t' && c != '\n' && c != '\r').collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_opencode_copilot_and_cursor_logs_without_panicking() {
        let opencode = r#"{"timestamp":"2026-12-04T10:00:00Z","modelID":"claude-sonnet-4-5","cwd":"/work/zeus","tokens":{"input":1200,"output":400,"cacheRead":300,"cacheWrite":100}}"#;
        let oc = parse_agent_logs(AgentProviderKind::OpenCode, opencode);
        assert_eq!(oc.len(), 1);
        assert_eq!(oc[0].model, "claude-sonnet-4-5");
        assert_eq!(oc[0].input_tokens, 1200);
        assert_eq!(oc[0].output_tokens, 400);
        assert_eq!(oc[0].cache_read_tokens, 300);

        let copilot = "2026-12-04T11:30:00Z [shutdown] model=gpt-4.1 project=Zeus-native prompt_tokens=900 completion_tokens=250\n{malformed";
        let cp = parse_agent_logs(AgentProviderKind::Copilot, copilot);
        assert_eq!(cp.len(), 1);
        assert_eq!(cp[0].model, "gpt-4.1");
        assert_eq!(cp[0].project, "Zeus-native");
        assert_eq!(cp[0].input_tokens, 900);

        let cursor = r#"{"createdAt":"2026-12-04T12:15:00Z","model":"claude-4-sonnet","workspace":"zeus","usage":{"inputTokens":2000,"outputTokens":600,"cacheRead":500}}"#;
        let cu = parse_agent_logs(AgentProviderKind::Cursor, cursor);
        assert_eq!(cu.len(), 1);
        assert_eq!(cu[0].input_tokens, 2000);
        assert_eq!(cu[0].output_tokens, 600);
    }

    #[test]
    fn handles_escaped_multibyte_utf8_and_u64_max_tokens_without_panicking() {
        let line = format!(
            "{{\"timestamp\":\"2026-12-04T12:00:00Z\",\"model\":\"m\",\"cwd\":\"/tmp/\\émoji/\\⚡\",\"input_tokens\":{},\"output_tokens\":{}}}",
            u64::MAX,
            u64::MAX
        );
        let parsed = parse_agent_logs(AgentProviderKind::OpenCode, &line);
        assert_eq!(parsed.len(), 1);
        assert_eq!(parsed[0].project, "/tmp/émoji/⚡");
        assert_eq!(parsed[0].input_tokens, u64::MAX);
        assert_eq!(parsed[0].output_tokens, u64::MAX);

        let trailing_escape = "{\"timestamp\":\"2026-12-04T12:00:00Z\",\"cwd\":\"abc\\";
        assert!(parse_agent_logs(AgentProviderKind::OpenCode, trailing_escape).is_empty());

        let copilot_max = format!(
            "2026-12-04T12:00:00Z [shutdown] model=gpt-4.1 prompt_tokens={} completion_tokens={}",
            u64::MAX,
            u64::MAX
        );
        let cp = parse_agent_logs(AgentProviderKind::Copilot, &copilot_max);
        assert_eq!(cp.len(), 1);
        assert_eq!(cp[0].input_tokens, u64::MAX);
    }
}
