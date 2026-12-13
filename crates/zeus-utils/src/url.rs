//! Zero-dependency URL tracking-parameter cleaner and safe redirect unwrapper.
//!
//! Preserves Zeus's exact 5-scalar trim policy (space, tab, LF, CR, U+00A0;
//! zero-width space U+200B, vertical tab U+000B, and ideographic space U+3000 stay),
//! strips 110+ tracking query parameters, and safely unwraps known click-tracker
//! wrappers (`l.facebook.com`, `google.com/url`, Outlook SafeLinks) only when the
//! embedded destination is a valid `http`/`https` URL.

/// Status returned by `clean_url`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(i32)]
pub enum CleanUrlStatus {
    NotUrl = 0,
    Kept = 1,
    Cleaned = 2,
    Plain = 3,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CleanUrlResult {
    pub status: CleanUrlStatus,
    pub cleaned: String,
    pub stripped_count: usize,
}

const TRACKING_PREFIXES: &[&str] = &[
    "utm_",
    "pf_rd_",
    "pd_rd_",
    "pk_",
    "mtm_",
    "piwik_",
    "wt_",
    "wt.",
    "hsa_",
    "oly_",
    "vero_",
    "fb_action_",
    "mc_",
    "ga_",
];

const TRACKING_EXACT: &[&str] = &[
    // Core social & ads
    "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "ttclid", "twclid",
    "yclid", "li_fat_id", "igshid", "igsh", "mibextid", "fb_source",
    "fb_ref", "ref_src", "ref_url", "ref_", "share_id", "share_source",
    // Email / marketing automation
    "mc_cid", "mc_eid", "_hsenc", "_hsmi", "hsctatracking", "hsa_acc", "hsa_cam",
    "hsa_grp", "hsa_ad", "hsa_src", "hsa_tgt", "hsa_kw", "hsa_mt", "hsa_net",
    "hsa_ver", "mkt_tok", "trk", "trkcampaign", "trkinfo", "icid", "ncid",
    "s_cid", "scid", "eloqua", "elqtrackid", "elq", "elqaid", "elqat",
    "elqcampaignid", "ml_subscriber", "ml_subscriber_hash", "ck_subscriber_id",
    "s_kwcid", "ef_id", "wickedid", "rb_clickid", "irclickid", "irgwc",
    "cjdata", "cjevent", "awc", "zanpid", "epi", "epc", "gclsrc",
    // Analytics & attribution (explicit names instead of broad at_/sc_ prefixes)
    "at_medium", "at_campaign", "sc_campaign", "sc_channel", "sc_content",
    "sc_medium", "sc_outcome", "sc_geo",
    "_ga", "_gl", "_gac", "_bta_tid", "_bta_c", "_ke", "_kx", "guccounter",
    "guce_referrer", "guce_referrer_sig", "spm", "scm", "pvid", "algo_pvid",
    "algo_exp_id", "btsid", "ws_ab_test", "ito", "itc", "sr_share",
    "ad_id", "adset_id", "campaign_id", "adgroup_id",
    // Substack
    "isfreemail", "triedredirect",
];

const AMAZON_TRACKING_EXACT: &[&str] = &[
    "linkcode", "camp", "creative", "creativeasin", "ascsubtag",
    "qid", "dib", "dib_tag", "psc", "sprefix", "crid", "content-id",
];

const YOUTUBE_TRACKING_EXACT: &[&str] = &[
    "feature", "pp", "ab_channel", "si",
];

const SPOTIFY_TRACKING_EXACT: &[&str] = &[
    "si",
];

fn is_blank_scalar(c: char) -> bool {
    matches!(c, ' ' | '\t' | '\n' | '\r' | '\u{00A0}')
}

/// Exact 5-scalar trim matching Zeus `LinkCleanBlankBox.trimmedLine`.
pub fn trim_five_scalars(raw: &str) -> &str {
    raw.trim_matches(is_blank_scalar)
}

const AMAZON_DOMAINS: &[&str] = &[
    "amzn.to",
    "amazon.com",
    "amazon.co.uk",
    "amazon.ca",
    "amazon.de",
    "amazon.fr",
    "amazon.it",
    "amazon.es",
    "amazon.co.jp",
    "amazon.in",
    "amazon.com.au",
    "amazon.com.br",
    "amazon.com.mx",
    "amazon.nl",
    "amazon.se",
    "amazon.pl",
    "amazon.sg",
    "amazon.ae",
    "amazon.sa",
    "amazon.eg",
    "amazon.tr",
    "amazon.com.be",
];

fn is_amazon_host(host_lower: &str) -> bool {
    AMAZON_DOMAINS.iter().any(|&dom| {
        host_lower == dom
            || (host_lower.len() > dom.len()
                && host_lower.ends_with(dom)
                && host_lower.as_bytes()[host_lower.len() - dom.len() - 1] == b'.')
    })
}

fn is_youtube_host(host_lower: &str) -> bool {
    host_lower == "youtu.be"
        || host_lower == "youtube.com"
        || host_lower.ends_with(".youtube.com")
}

fn is_spotify_host(host_lower: &str) -> bool {
    host_lower == "spotify.com" || host_lower.ends_with(".spotify.com")
}

fn is_tracking_param(host_lower: &str, name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    if TRACKING_PREFIXES.iter().any(|p| lower.starts_with(p)) {
        return true;
    }
    if TRACKING_EXACT.iter().any(|&exact| lower == exact) {
        return true;
    }
    if is_amazon_host(host_lower) && AMAZON_TRACKING_EXACT.iter().any(|&exact| lower == exact) {
        return true;
    }
    if is_youtube_host(host_lower) && YOUTUBE_TRACKING_EXACT.iter().any(|&exact| lower == exact) {
        return true;
    }
    if is_spotify_host(host_lower) && SPOTIFY_TRACKING_EXACT.iter().any(|&exact| lower == exact) {
        return true;
    }
    false
}

fn contains_disallowed_chars(s: &str) -> bool {
    s.chars().any(|c| c.is_whitespace() || (c as u32) < 0x20 || c == '\u{007f}')
}

fn percent_decode_strict(s: &str) -> Option<String> {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(hi), Some(lo)) = (hex_val(bytes[i + 1]), hex_val(bytes[i + 2])) {
                let decoded = (hi << 4) | lo;
                if decoded < 0x20 || decoded == 0x7f {
                    return None;
                }
                out.push(decoded);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8(out).ok()
}

fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

/// Extracts hostname from an authority string (`[user[:pass]@]host[:port]` or `[ipv6][:port]`).
fn extract_hostname(authority: &str) -> &str {
    let host_port = authority.rsplit_once('@').map(|(_, h)| h).unwrap_or(authority);
    if let Some(after_open) = host_port.strip_prefix('[') {
        if let Some(close) = after_open.find(']') {
            return &after_open[..close];
        }
        return "";
    }
    host_port.split(':').next().unwrap_or(host_port)
}

fn split_scheme_host(url: &str) -> Option<(&str, &str, &str)> {
    if contains_disallowed_chars(url) {
        return None;
    }
    let rest = if url.len() >= 8
        && url.is_char_boundary(8)
        && url[..8].eq_ignore_ascii_case("https://")
    {
        &url[8..]
    } else if url.len() >= 7
        && url.is_char_boundary(7)
        && url[..7].eq_ignore_ascii_case("http://")
    {
        &url[7..]
    } else {
        return None;
    };
    let scheme_end = url.len() - rest.len();
    let host_end = rest.find(&['/', '?', '#'][..]).unwrap_or(rest.len());
    let authority = &rest[..host_end];
    let hostname = extract_hostname(authority);
    if hostname.is_empty() {
        return None;
    }
    Some((&url[..scheme_end], authority, &rest[host_end..]))
}

/// Safely unwraps known click-redirect wrappers (`l.facebook.com`, `google.com/url`, Outlook SafeLinks).
fn unwrap_redirect(url: &str) -> Option<String> {
    let (_, authority, tail) = split_scheme_host(url)?;
    let host_l = extract_hostname(authority).to_ascii_lowercase();
    let q_pos = tail.find('?')?;
    let path = &tail[..q_pos];
    let query_and_frag = &tail[q_pos + 1..];
    let query = query_and_frag.split('#').next().unwrap_or("");

    let target_key = if host_l == "l.facebook.com" || host_l == "lm.facebook.com" || host_l == "l.instagram.com" {
        Some("u")
    } else if (host_l == "www.google.com" || host_l == "google.com") && path == "/url" {
        Some("q_or_url")
    } else if host_l.ends_with(".safelinks.protection.outlook.com") {
        Some("url")
    } else {
        None
    }?;

    for pair in query.split('&') {
        let (k, v) = pair.split_once('=').unwrap_or((pair, ""));
        let matched = if target_key == "q_or_url" {
            k.eq_ignore_ascii_case("q") || k.eq_ignore_ascii_case("url")
        } else {
            k.eq_ignore_ascii_case(target_key)
        };
        if matched && !v.is_empty() {
            if let Some(decoded) = percent_decode_strict(v) {
                if !contains_disallowed_chars(&decoded) && split_scheme_host(&decoded).is_some() {
                    return Some(decoded);
                }
            }
        }
    }
    None
}

/// Cleans an `http`/`https` URL by unwrapping known click trackers and removing tracking parameters.
pub fn clean_url(raw: &str) -> CleanUrlResult {
    let trimmed = trim_five_scalars(raw);
    if split_scheme_host(trimmed).is_none() || contains_disallowed_chars(trimmed) {
        return CleanUrlResult {
            status: CleanUrlStatus::NotUrl,
            cleaned: String::new(),
            stripped_count: 0,
        };
    }

    let mut working = trimmed.to_string();
    let mut unwrapped_hops = 0usize;
    for _ in 0..3 {
        if let Some(inner) = unwrap_redirect(&working) {
            if inner == working {
                break;
            }
            working = inner;
            unwrapped_hops += 1;
        } else {
            break;
        }
    }
    let unwrapped = unwrapped_hops > 0;

    let host_lower = split_scheme_host(&working)
        .map(|(_, authority, _)| extract_hostname(authority).to_ascii_lowercase())
        .unwrap_or_default();

    let (base_and_query, frag) = match working.split_once('#') {
        Some((before, f)) => (before, Some(f)),
        None => (working.as_str(), None),
    };
    let (base, query_opt) = match base_and_query.split_once('?') {
        Some((b, q)) => (b, Some(q)),
        None => (base_and_query, None),
    };

    let Some(query) = query_opt else {
        if unwrapped {
            return CleanUrlResult {
                status: CleanUrlStatus::Plain,
                cleaned: working,
                stripped_count: 1,
            };
        }
        return CleanUrlResult {
            status: CleanUrlStatus::Kept,
            cleaned: working,
            stripped_count: 0,
        };
    };

    let mut kept = Vec::new();
    let mut stripped = usize::from(unwrapped);
    for pair in query.split('&') {
        if pair.is_empty() {
            continue;
        }
        let name = pair.split_once('=').map(|(k, _)| k).unwrap_or(pair);
        if is_tracking_param(&host_lower, name) {
            stripped += 1;
        } else {
            kept.push(pair);
        }
    }

    if stripped == 0 {
        return CleanUrlResult {
            status: CleanUrlStatus::Kept,
            cleaned: trimmed.to_string(),
            stripped_count: 0,
        };
    }

    let mut out = String::with_capacity(working.len());
    out.push_str(base);
    if !kept.is_empty() {
        out.push('?');
        out.push_str(&kept.join("&"));
    }
    if let Some(f) = frag {
        out.push('#');
        out.push_str(f);
    }
    let status = if kept.is_empty() {
        CleanUrlStatus::Plain
    } else {
        CleanUrlStatus::Cleaned
    };
    CleanUrlResult {
        status,
        cleaned: out,
        stripped_count: stripped,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn strips_expanded_tracking_params_and_preserves_query_order_and_fragment() {
        let res = clean_url(" https://example.com/item?id=42&utm_source=x&fbclid=abc&page=2&gbraid=1#top\n");
        assert_eq!(res.status, CleanUrlStatus::Cleaned);
        assert_eq!(res.cleaned, "https://example.com/item?id=42&page=2#top");
        assert_eq!(res.stripped_count, 3);
    }

    #[test]
    fn unwraps_google_and_facebook_redirects_safely() {
        let fb = clean_url("https://l.facebook.com/l.php?u=https%3A%2F%2Fexample.com%2Fpost%3Futm_medium%3Dsocial%26fbclid%3Dshare&h=xyz");
        assert_eq!(fb.status, CleanUrlStatus::Plain);
        assert_eq!(fb.cleaned, "https://example.com/post");

        let goog = clean_url("https://www.google.com/url?q=https%3A%2F%2Fdocs.rs%2Fcrate%3Fq%3Dvec%26gclid%3D999&sa=U");
        assert_eq!(goog.status, CleanUrlStatus::Cleaned);
        assert_eq!(goog.cleaned, "https://docs.rs/crate?q=vec");

        // Reject decoded redirect targets containing whitespace.
        let bad = clean_url("https://l.facebook.com/l.php?u=https%3A%2F%2Fexample.com%2Fhas%20space");
        assert_eq!(bad.status, CleanUrlStatus::Kept);
    }

    #[test]
    fn host_scopes_platform_params_and_preserves_functional_generic_params() {
        let generic = clean_url("https://app.example.com/search?qid=123&feature=beta&pp=50&si=4&at_home=1&sc_id=7");
        assert_eq!(generic.status, CleanUrlStatus::Kept);
        assert_eq!(generic.cleaned, "https://app.example.com/search?qid=123&feature=beta&pp=50&si=4&at_home=1&sc_id=7");

        let amazon = clean_url("https://www.amazon.com/dp/B09V3KXJPB?qid=1700000&psc=1&crid=ABC&th=1");
        assert_eq!(amazon.status, CleanUrlStatus::Cleaned);
        assert_eq!(amazon.cleaned, "https://www.amazon.com/dp/B09V3KXJPB?th=1");

        let yt = clean_url("https://www.youtube.com/watch?v=dQw4w9WgXcQ&feature=youtu.be&pp=ygU&si=xyz");
        assert_eq!(yt.status, CleanUrlStatus::Cleaned);
        assert_eq!(yt.cleaned, "https://www.youtube.com/watch?v=dQw4w9WgXcQ");

        let spotify = clean_url("https://open.spotify.com/track/123?si=sharetoken");
        assert_eq!(spotify.status, CleanUrlStatus::Plain);
        assert_eq!(spotify.cleaned, "https://open.spotify.com/track/123");
    }

    #[test]
    fn preserves_zero_width_space_boundary_and_rejects_non_http() {
        let zwsp = clean_url("\u{200B}https://example.com/?utm_source=a");
        assert_eq!(zwsp.status, CleanUrlStatus::NotUrl);
        assert_eq!(clean_url("mailto:test@example.com").status, CleanUrlStatus::NotUrl);
        assert_eq!(clean_url("https://example.com/path?ok=1").status, CleanUrlStatus::Kept);
    }
}
