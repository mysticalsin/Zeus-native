//! Symlink-safe, home-confined, read-only filesystem scanner for Zeus App Management:
//! - Recursive directory sizing without following symlinks
//! - User cache, log, and orphaned app-container scanning
//! - App uninstaller leftover discovery across all 11 user `~/Library` buckets
//! - Messaging attachment / download scanning by age and byte threshold
//!
//! Nothing in this module ever creates, modifies, moves, or deletes files.
//! Swift performs user-approved `FileManager.trashItem` only.

use std::collections::HashSet;
use std::fs;
use std::path::{Component, Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

const MAX_DEPTH: usize = 32;
const MAX_ENTRIES: usize = 250_000;
const MAX_MESSAGING_RESULTS: usize = 500;
const MAX_CLEANER_RESULTS: usize = 500;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ScanEntry {
    pub group: String,
    pub name: String,
    pub path: String,
    pub bytes: u64,
    pub age_days: u64,
}

fn canonical_home(home: &str) -> Option<PathBuf> {
    if home.trim().is_empty() {
        return None;
    }
    let canon = fs::canonicalize(Path::new(home)).ok()?;
    if canon.components().count() < 2 {
        return None;
    }
    Some(canon)
}

fn is_safe_component(value: &str) -> bool {
    let trimmed = value.trim();
    if trimmed.is_empty() || trimmed == "." || trimmed == ".." || trimmed.starts_with('.') {
        return false;
    }
    if trimmed.contains('/') || trimmed.contains('\\') || trimmed.contains('\0') {
        return false;
    }
    !trimmed.contains("..")
}

/// Bundle IDs eligible for prefix wildcard scans (`<id>.*.plist` / Group Containers) must
/// contain at least one dot separator (e.g., `com.example.app`) so generic tokens like `com`
/// or `org` can never match unrelated third-party plists.
fn is_safe_wildcard_bundle_id(bundle_id: &str) -> bool {
    is_safe_component(bundle_id)
        && bundle_id.len() >= 5
        && bundle_id.contains('.')
        && !bundle_id.starts_with('.')
        && !bundle_id.ends_with('.')
}

/// Verifies that `target` contains no `..` traversal, has NO symlinks at any intermediate
/// ancestor between `home_canon` and `target` (including `target` itself), and resolves
/// strictly inside `home_canon`.
fn path_within_home(home_canon: &Path, target: &Path) -> bool {
    for comp in target.components() {
        if matches!(comp, Component::ParentDir) {
            return false;
        }
    }
    let Ok(rel) = target.strip_prefix(home_canon) else {
        // Fallback when `target` uses a non-canonical symlinked home prefix (e.g. /var -> /private/var):
        // reject if `target` itself is a symlink, else canonicalize parent & re-check via relative walk.
        let Ok(meta) = fs::symlink_metadata(target) else {
            return false;
        };
        if meta.file_type().is_symlink() {
            return false;
        }
        let Ok(canon) = fs::canonicalize(target) else {
            return false;
        };
        if !canon.starts_with(home_canon) || canon == home_canon {
            return false;
        }
        // Walk every ancestor from `target` upward until reaching `home_canon` so no intermediate
        // symlink inside the home directory can divert scanning.
        let mut cursor = target.parent();
        while let Some(anc) = cursor {
            let Ok(anc_canon) = fs::canonicalize(anc) else {
                return false;
            };
            if anc_canon == home_canon {
                break;
            }
            if !anc_canon.starts_with(home_canon) {
                return false;
            }
            let Ok(ameta) = fs::symlink_metadata(anc) else {
                return false;
            };
            if ameta.file_type().is_symlink() {
                return false;
            }
            cursor = anc.parent();
        }
        return true;
    };
    if rel.as_os_str().is_empty() {
        return false;
    }
    let mut cur = home_canon.to_path_buf();
    for comp in rel.components() {
        cur.push(comp);
        let Ok(meta) = fs::symlink_metadata(&cur) else {
            return false;
        };
        if meta.file_type().is_symlink() {
            return false;
        }
    }
    if let Ok(canon) = fs::canonicalize(target) {
        return canon.starts_with(home_canon) && canon != home_canon;
    }
    false
}

fn mtime_epoch_s(meta: &fs::Metadata) -> u64 {
    meta.modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn age_days_from(mtime_s: u64, now_s: u64) -> u64 {
    if now_s <= mtime_s || mtime_s == 0 {
        0
    } else {
        (now_s - mtime_s) / 86_400
    }
}

/// Computes total logical byte size of `target` without following symlinks, bounded by
/// `MAX_DEPTH` and `MAX_ENTRIES`. Returns 0 if `target` is a symlink or escapes `home`.
pub fn dir_size_bytes(target: &Path, home: &str) -> u64 {
    let Some(home_canon) = canonical_home(home) else {
        return 0;
    };
    if !path_within_home(&home_canon, target) {
        return 0;
    }
    dir_size_checked(target)
}

/// Computes logical size of a path already verified to live inside `home_canon`.
fn dir_size_checked(root: &Path) -> u64 {
    let Ok(root_meta) = fs::symlink_metadata(root) else {
        return 0;
    };
    if root_meta.file_type().is_symlink() {
        return 0;
    }
    if root_meta.is_file() {
        return root_meta.len();
    }
    if !root_meta.is_dir() {
        return 0;
    }

    let mut total: u64 = 0;
    let mut visited: usize = 0;
    let mut stack: Vec<(PathBuf, usize)> = vec![(root.to_path_buf(), 0)];

    while let Some((dir, depth)) = stack.pop() {
        if depth > MAX_DEPTH || visited >= MAX_ENTRIES {
            continue;
        }
        let Ok(rd) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in rd.flatten() {
            visited += 1;
            if visited > MAX_ENTRIES {
                break;
            }
            let path = entry.path();
            let Ok(meta) = fs::symlink_metadata(&path) else {
                continue;
            };
            let ft = meta.file_type();
            if ft.is_symlink() {
                continue;
            }
            if ft.is_file() {
                total = total.saturating_add(meta.len());
            } else if ft.is_dir() && depth < MAX_DEPTH {
                stack.push((path, depth + 1));
            }
        }
    }
    total
}

fn is_protected_system_name(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    lower.starts_with("com.apple.")
        || lower.starts_with("group.com.apple.")
        || lower.contains(".com.apple.")
        || lower == "apple"
        || lower.ends_with(".apple")
        || lower == "cloudkit"
        || lower.ends_with(".cloudkit")
        || lower == "clouddocs"
        || lower == "mobilesync"
        || lower == "mail"
        || lower == "messages"
        || lower == "safari"
        || lower == "calendars"
        || lower == "addressbook"
        || lower == "geoservices"
        || lower == "familycircle"
        || lower == "crashreporter"
        || lower == "diagnosticreports"
        || lower == "keychains"
        || lower == "zeus"
        || lower == "app.zeus"
        || lower.starts_with("app.zeus.")
        || lower.starts_with("com.zeus.")
}

fn is_installed_container(container_name: &str, installed_lower: &HashSet<String>) -> bool {
    let lower = container_name.to_ascii_lowercase();
    if installed_lower.contains(&lower) {
        return true;
    }
    // Protect app extensions, widgets, Safari extensions, and login helpers (`<bundleID>.<extension>`).
    for id in installed_lower {
        if lower.len() > id.len() + 1 && lower.starts_with(id.as_str()) && lower.as_bytes()[id.len()] == b'.' {
            return true;
        }
    }
    false
}

/// Scans `~/Library/Caches`, `~/Library/Logs`, and orphaned `~/Library/Containers`
/// (containers whose bundle ID is not in `installed_bundle_ids`).
/// Fails closed: if `installed_bundle_ids` is empty, `~/Library/Containers` is skipped completely.
pub fn scan_cleaner(
    home: &str,
    installed_bundle_ids: &HashSet<String>,
    min_age_days: u64,
    now_epoch_s: u64,
) -> Vec<ScanEntry> {
    let Some(home_canon) = canonical_home(home) else {
        return Vec::new();
    };
    let installed_lower: HashSet<String> = installed_bundle_ids
        .iter()
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty())
        .collect();
    let library = home_canon.join("Library");
    let mut out: Vec<ScanEntry> = Vec::new();
    let mut seen: HashSet<PathBuf> = HashSet::new();

    let buckets = [
        ("cache", library.join("Caches"), false),
        ("log", library.join("Logs"), false),
        ("orphan_container", library.join("Containers"), true),
    ];

    for (category, dir, orphan_only) in buckets {
        // Fail closed: never flag containers as orphaned without a non-empty installed-app inventory.
        if orphan_only && installed_lower.is_empty() {
            continue;
        }
        if !path_within_home(&home_canon, &dir) {
            continue;
        }
        let Ok(rd) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in rd.flatten() {
            let path = entry.path();
            let Some(name) = path.file_name().and_then(|s| s.to_str()) else {
                continue;
            };
            if name.starts_with('.') || is_protected_system_name(name) {
                continue;
            }
            if !path_within_home(&home_canon, &path) {
                continue;
            }
            if orphan_only && is_installed_container(name, &installed_lower) {
                continue;
            }
            let Ok(meta) = fs::symlink_metadata(&path) else {
                continue;
            };
            let age = age_days_from(mtime_epoch_s(&meta), now_epoch_s);
            if age < min_age_days {
                continue;
            }
            if !seen.insert(path.clone()) {
                continue;
            }
            let bytes = dir_size_checked(&path);
            if bytes == 0 && !orphan_only {
                continue;
            }
            out.push(ScanEntry {
                group: category.to_string(),
                name: name.to_string(),
                path: path.to_string_lossy().into_owned(),
                bytes,
                age_days: age,
            });
        }
    }

    out.sort_by(|a, b| b.bytes.cmp(&a.bytes).then_with(|| a.name.cmp(&b.name)));
    out.truncate(MAX_CLEANER_RESULTS);
    out
}

/// Scans all 11 user-owned `~/Library` leftover buckets for an app bundle ID and display name.
pub fn scan_app_leftovers(
    home: &str,
    bundle_id: &str,
    app_name: &str,
    now_epoch_s: u64,
) -> Vec<ScanEntry> {
    let clean_id = bundle_id.trim();
    let clean_name = app_name.trim();
    if !is_safe_component(clean_id) || is_protected_system_name(clean_id) {
        return Vec::new();
    }
    let has_safe_name =
        !clean_name.is_empty() && is_safe_component(clean_name) && !is_protected_system_name(clean_name);
    let Some(home_canon) = canonical_home(home) else {
        return Vec::new();
    };
    let library = home_canon.join("Library");
    let mut out: Vec<ScanEntry> = Vec::new();
    let mut seen: HashSet<PathBuf> = HashSet::new();

    let mut push_if_exists = |bucket: &str, path: PathBuf| {
        if !path_within_home(&home_canon, &path) {
            return;
        }
        if !seen.insert(path.clone()) {
            return;
        }
        let Ok(meta) = fs::symlink_metadata(&path) else {
            return;
        };
        let name = path
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or(clean_id)
            .to_string();
        if is_protected_system_name(&name) {
            return;
        }
        let bytes = dir_size_checked(&path);
        let age_days = age_days_from(mtime_epoch_s(&meta), now_epoch_s);
        out.push(ScanEntry {
            group: bucket.to_string(),
            name,
            path: path.to_string_lossy().into_owned(),
            bytes,
            age_days,
        });
    };

    // Exact matches across 11 user ~/Library buckets.
    push_if_exists("Application Support", library.join("Application Support").join(clean_id));
    push_if_exists("Caches", library.join("Caches").join(clean_id));
    push_if_exists("Preferences", library.join("Preferences").join(format!("{clean_id}.plist")));
    push_if_exists("Saved Application State", library.join("Saved Application State").join(format!("{clean_id}.savedState")));
    push_if_exists("Logs", library.join("Logs").join(clean_id));
    push_if_exists("Containers", library.join("Containers").join(clean_id));
    push_if_exists("WebKit", library.join("WebKit").join(clean_id));
    push_if_exists("HTTPStorages", library.join("HTTPStorages").join(clean_id));
    push_if_exists("HTTPStorages", library.join("HTTPStorages").join(format!("{clean_id}.binarycookies")));
    push_if_exists("LaunchAgents", library.join("LaunchAgents").join(format!("{clean_id}.plist")));
    push_if_exists("Application Scripts", library.join("Application Scripts").join(clean_id));

    if has_safe_name && clean_name != clean_id {
        push_if_exists("Application Support", library.join("Application Support").join(clean_name));
        push_if_exists("Caches", library.join("Caches").join(clean_name));
        push_if_exists("Logs", library.join("Logs").join(clean_name));
    }

    // Prefix / suffix scans for Preferences, LaunchAgents, and Group Containers require a
    // full reverse-DNS bundle ID (`com.vendor.app`) so generic tokens like `com` cannot match unrelated plists.
    if is_safe_wildcard_bundle_id(clean_id) {
        let id_lower = clean_id.to_ascii_lowercase();
        let dot_prefix = format!("{id_lower}.");
        let dot_suffix = format!(".{id_lower}");

        for (bucket, rel) in [("Preferences", "Preferences"), ("LaunchAgents", "LaunchAgents")] {
            let dir = library.join(rel);
            if !path_within_home(&home_canon, &dir) {
                continue;
            }
            if let Ok(rd) = fs::read_dir(&dir) {
                for entry in rd.flatten() {
                    let p = entry.path();
                    let Some(fname) = p.file_name().and_then(|s| s.to_str()) else {
                        continue;
                    };
                    let lower = fname.to_ascii_lowercase();
                    if lower.ends_with(".plist") && lower.starts_with(&dot_prefix) {
                        push_if_exists(bucket, p);
                    }
                }
            }
        }

        let group_dir = library.join("Group Containers");
        if path_within_home(&home_canon, &group_dir) {
            if let Ok(rd) = fs::read_dir(&group_dir) {
                for entry in rd.flatten() {
                    let p = entry.path();
                    let Some(fname) = p.file_name().and_then(|s| s.to_str()) else {
                        continue;
                    };
                    let lower = fname.to_ascii_lowercase();
                    if lower.contains("com.apple.")
                        || lower.contains("app.zeus.")
                        || lower.contains("com.zeus.")
                        || is_protected_system_name(&lower)
                    {
                        continue;
                    }
                    if lower == id_lower || lower.ends_with(&dot_suffix) || lower == format!("group.{id_lower}") {
                        push_if_exists("Group Containers", p);
                    }
                }
            }
        }
    }

    out.sort_by(|a, b| b.bytes.cmp(&a.bytes).then_with(|| a.path.cmp(&b.path)));
    out
}

/// Scans user messaging attachment / cache folders for files matching age and byte size filters.
/// Never reads file contents or chat databases; inspects only attachment/media/cache file metadata.
pub fn scan_messaging_downloads(
    home: &str,
    min_age_days: u64,
    min_bytes: u64,
    now_epoch_s: u64,
) -> Vec<ScanEntry> {
    let Some(home_canon) = canonical_home(home) else {
        return Vec::new();
    };
    let lib = home_canon.join("Library");
    // Tuple: (app_name, root_dir, require_media_cache_ancestor)
    let roots: Vec<(&str, PathBuf, bool)> = vec![
        ("Messages", lib.join("Messages/Attachments"), false),
        (
            "WhatsApp",
            lib.join("Group Containers/group.net.whatsapp.WhatsApp.shared/Message/Media"),
            false,
        ),
        (
            "WhatsApp",
            lib.join("Containers/net.whatsapp.WhatsApp/Data/Library/Caches"),
            false,
        ),
        (
            "Telegram",
            lib.join("Group Containers/6N38VWS5BX.ru.keepcoder.Telegram"),
            true,
        ),
        ("Telegram", home_canon.join("Downloads/Telegram Desktop"), false),
        ("Slack", lib.join("Application Support/Slack/Cache"), false),
        (
            "Slack",
            lib.join("Containers/com.tinyspeck.slackmacgap/Data/Library/Application Support/Slack/Cache"),
            false,
        ),
        ("Discord", lib.join("Application Support/discord/Cache"), false),
        ("Discord", lib.join("Application Support/discord/Code Cache"), false),
    ];

    let mut out: Vec<ScanEntry> = Vec::new();
    const MAX_ENTRIES_PER_ROOT: usize = 50_000;

    for (app, root, require_media_dir) in roots {
        if !path_within_home(&home_canon, &root) {
            continue;
        }
        let mut root_visited: usize = 0;
        // Stack holds: (dir_path, depth, inside_allowed_media_dir)
        let mut stack: Vec<(PathBuf, usize, bool)> = vec![(root, 0, !require_media_dir)];
        while let Some((dir, depth, inside_media)) = stack.pop() {
            if depth > MAX_DEPTH || root_visited >= MAX_ENTRIES_PER_ROOT {
                continue;
            }
            let Ok(rd) = fs::read_dir(&dir) else {
                continue;
            };
            for entry in rd.flatten() {
                root_visited += 1;
                if root_visited > MAX_ENTRIES_PER_ROOT {
                    break;
                }
                let path = entry.path();
                let Ok(meta) = fs::symlink_metadata(&path) else {
                    continue;
                };
                let ft = meta.file_type();
                if ft.is_symlink() {
                    continue;
                }
                let Some(name) = path.file_name().and_then(|s| s.to_str()) else {
                    continue;
                };
                if name.starts_with('.') {
                    continue;
                }
                let lower = name.to_ascii_lowercase();
                if ft.is_dir() {
                    // For Telegram Group Container, never enter account/auth/keychain/db directories;
                    // only emit files nested inside media/cache/temp/downloads subdirectories.
                    if require_media_dir {
                        if matches!(
                            lower.as_str(),
                            "db" | "state" | "keychain" | "accounts-metadata" | "shared-data"
                        ) {
                            continue;
                        }
                        let next_media = inside_media
                            || matches!(lower.as_str(), "media" | "cache" | "caches" | "temp" | "downloads");
                        if depth < MAX_DEPTH {
                            stack.push((path, depth + 1, next_media));
                        }
                    } else if depth < MAX_DEPTH {
                        stack.push((path, depth + 1, inside_media));
                    }
                } else if ft.is_file() {
                    if !inside_media {
                        continue;
                    }
                    // Never surface SQLite databases or plist configs as messaging downloads.
                    if lower.ends_with(".db")
                        || lower.ends_with(".db-wal")
                        || lower.ends_with(".db-shm")
                        || lower.ends_with(".sqlite")
                        || lower.ends_with(".plist")
                    {
                        continue;
                    }
                    let size = meta.len();
                    if size < min_bytes {
                        continue;
                    }
                    let age = age_days_from(mtime_epoch_s(&meta), now_epoch_s);
                    if age < min_age_days {
                        continue;
                    }
                    out.push(ScanEntry {
                        group: app.to_string(),
                        name: name.to_string(),
                        path: path.to_string_lossy().into_owned(),
                        bytes: size,
                        age_days: age,
                    });
                }
            }
        }
    }

    out.sort_by(|a, b| b.bytes.cmp(&a.bytes).then_with(|| a.path.cmp(&b.path)));
    out.truncate(MAX_MESSAGING_RESULTS);
    out
}

fn push_json_escaped(buf: &mut String, s: &str) {
    buf.push('"');
    for ch in s.chars() {
        match ch {
            '"' => buf.push_str("\\\""),
            '\\' => buf.push_str("\\\\"),
            '\n' => buf.push_str("\\n"),
            '\r' => buf.push_str("\\r"),
            '\t' => buf.push_str("\\t"),
            c if (c as u32) < 0x20 => {
                use std::fmt::Write as _;
                let _ = write!(buf, "\\u{:04x}", c as u32);
            }
            c => buf.push(c),
        }
    }
    buf.push('"');
}

/// Serializes scan entries into a compact zero-dependency JSON array.
pub fn entries_to_json(entries: &[ScanEntry], group_key: &str) -> String {
    use std::fmt::Write as _;
    let mut out = String::from("[");
    for (idx, item) in entries.iter().enumerate() {
        if idx > 0 {
            out.push(',');
        }
        out.push('{');
        push_json_escaped(&mut out, group_key);
        out.push(':');
        push_json_escaped(&mut out, &item.group);
        out.push_str(",\"name\":");
        push_json_escaped(&mut out, &item.name);
        out.push_str(",\"path\":");
        push_json_escaped(&mut out, &item.path);
        let _ = write!(out, ",\"bytes\":{},\"age_days\":{}}}", item.bytes, item.age_days);
    }
    out.push(']');
    out
}

pub fn current_epoch_s() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;

    fn make_temp_root(tag: &str) -> PathBuf {
        let base = std::env::temp_dir().join(format!(
            "zeus-scanner-test-{tag}-{}-{}",
            std::process::id(),
            current_epoch_s()
        ));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();
        base
    }

    #[test]
    fn dir_size_rejects_symlink_escapes_and_cycles() {
        let root = make_temp_root("symlink");
        let home = root.join("home");
        let outside = root.join("outside");
        fs::create_dir_all(home.join("Library/Caches/com.demo.app")).unwrap();
        fs::create_dir_all(&outside).unwrap();

        fs::write(home.join("Library/Caches/com.demo.app/data.bin"), vec![1u8; 4096]).unwrap();
        fs::write(outside.join("secret.bin"), vec![2u8; 65_536]).unwrap();

        // Symlink pointing outside home AND a cyclic symlink inside the scanned directory.
        symlink(&outside, home.join("Library/Caches/com.demo.app/escape")).unwrap();
        symlink(
            home.join("Library/Caches/com.demo.app"),
            home.join("Library/Caches/com.demo.app/loop"),
        )
        .unwrap();
        symlink(&outside, home.join("Library/Caches/com.evil.escape")).unwrap();

        let home_str = home.to_string_lossy().to_string();
        assert_eq!(dir_size_bytes(&home.join("Library/Caches/com.demo.app"), &home_str), 4096);
        assert_eq!(dir_size_bytes(&home.join("Library/Caches/com.evil.escape"), &home_str), 0);
        assert_eq!(dir_size_bytes(&outside, &home_str), 0);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn cleaner_finds_caches_logs_and_orphan_containers_skipping_apple_installed_and_extensions() {
        let root = make_temp_root("cleaner");
        let home = root.join("home");
        fs::create_dir_all(home.join("Library/Caches/com.apple.Safari")).unwrap();
        fs::create_dir_all(home.join("Library/Caches/com.demo.stale")).unwrap();
        fs::create_dir_all(home.join("Library/Logs/com.demo.stale")).unwrap();
        fs::create_dir_all(home.join("Library/Containers/com.installed.app")).unwrap();
        fs::create_dir_all(home.join("Library/Containers/com.installed.app.ShareExtension")).unwrap();
        fs::create_dir_all(home.join("Library/Containers/com.removed.orphan")).unwrap();

        fs::write(home.join("Library/Caches/com.apple.Safari/a"), vec![0u8; 1024]).unwrap();
        fs::write(home.join("Library/Caches/com.demo.stale/b"), vec![0u8; 2048]).unwrap();
        fs::write(home.join("Library/Logs/com.demo.stale/c.log"), vec![0u8; 512]).unwrap();
        fs::write(home.join("Library/Containers/com.installed.app/d"), vec![0u8; 4096]).unwrap();
        fs::write(
            home.join("Library/Containers/com.installed.app.ShareExtension/ext"),
            vec![0u8; 4096],
        )
        .unwrap();
        fs::write(home.join("Library/Containers/com.removed.orphan/e"), vec![0u8; 8192]).unwrap();

        let mut installed = HashSet::new();
        installed.insert("com.installed.app".to_string());
        let future_now = current_epoch_s() + 60 * 86_400;

        let items = scan_cleaner(&home.to_string_lossy(), &installed, 30, future_now);
        assert_eq!(items.len(), 3);
        assert_eq!(items[0].group, "orphan_container");
        assert_eq!(items[0].name, "com.removed.orphan");
        assert_eq!(items[0].bytes, 8192);
        assert_eq!(items[1].group, "cache");
        assert_eq!(items[1].name, "com.demo.stale");
        assert_eq!(items[2].group, "log");

        // Fail closed: empty installed set must never flag Containers as orphaned.
        let empty_installed = HashSet::new();
        let no_orphans = scan_cleaner(&home.to_string_lossy(), &empty_installed, 30, future_now);
        assert!(no_orphans.iter().all(|e| e.group != "orphan_container"));

        // Zero hits when age threshold is higher than file age.
        let recent = scan_cleaner(&home.to_string_lossy(), &installed, 365, future_now);
        assert!(recent.is_empty());

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn app_leftovers_scans_all_eleven_library_buckets_and_rejects_traversal_and_protected_names() {
        let root = make_temp_root("leftovers");
        let home = root.join("home");
        let lib = home.join("Library");
        let dirs = [
            "Application Support/com.example.tool",
            "Application Support/CloudKit",
            "Caches/com.example.tool",
            "Caches/com.apple.Safari",
            "Preferences",
            "Saved Application State/com.example.tool.savedState",
            "Logs/com.example.tool",
            "Containers/com.example.tool",
            "Group Containers/TEAM123.com.example.tool",
            "WebKit/com.example.tool",
            "HTTPStorages/com.example.tool",
            "LaunchAgents",
            "Application Scripts/com.example.tool",
        ];
        for d in dirs {
            fs::create_dir_all(lib.join(d)).unwrap();
        }
        fs::write(lib.join("Application Support/com.example.tool/a"), vec![1u8; 100]).unwrap();
        fs::write(lib.join("Application Support/CloudKit/keep"), vec![1u8; 100]).unwrap();
        fs::write(lib.join("Caches/com.example.tool/b"), vec![1u8; 200]).unwrap();
        fs::write(lib.join("Caches/com.apple.Safari/keep"), vec![1u8; 200]).unwrap();
        fs::write(lib.join("Preferences/com.example.tool.plist"), vec![1u8; 50]).unwrap();
        fs::write(lib.join("Preferences/com.example.tool.helper.plist"), vec![1u8; 40]).unwrap();
        fs::write(lib.join("Saved Application State/com.example.tool.savedState/c"), vec![1u8; 60]).unwrap();
        fs::write(lib.join("Logs/com.example.tool/d.log"), vec![1u8; 70]).unwrap();
        fs::write(lib.join("Containers/com.example.tool/e"), vec![1u8; 80]).unwrap();
        fs::write(lib.join("Group Containers/TEAM123.com.example.tool/f"), vec![1u8; 90]).unwrap();
        fs::write(lib.join("WebKit/com.example.tool/g"), vec![1u8; 110]).unwrap();
        fs::write(lib.join("HTTPStorages/com.example.tool/h"), vec![1u8; 120]).unwrap();
        fs::write(lib.join("LaunchAgents/com.example.tool.plist"), vec![1u8; 30]).unwrap();
        fs::write(lib.join("Application Scripts/com.example.tool/i"), vec![1u8; 20]).unwrap();

        let home_str = home.to_string_lossy().to_string();
        assert!(scan_app_leftovers(&home_str, "../etc", "Bad", current_epoch_s()).is_empty());
        assert!(scan_app_leftovers(&home_str, "com.apple.Safari", "Safari", current_epoch_s()).is_empty());
        assert!(scan_app_leftovers(&home_str, "app.zeus.mac", "Zeus", current_epoch_s()).is_empty());

        // App whose display name collides with a protected folder ("CloudKit") must not surface it.
        let found = scan_app_leftovers(&home_str, "com.example.tool", "CloudKit", current_epoch_s());
        let buckets: HashSet<&str> = found.iter().map(|e| e.group.as_str()).collect();
        assert_eq!(buckets.len(), 11);
        assert_eq!(found.len(), 12); // includes .helper.plist, excludes CloudKit
        assert!(found.iter().all(|e| !e.path.contains("CloudKit")));
        let json = entries_to_json(&found, "bucket");
        assert!(json.starts_with('[') && json.ends_with(']'));
        assert!(json.contains("\"bucket\":\"Group Containers\""));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn messaging_downloads_filters_by_size_age_and_skips_databases_and_telegram_auth() {
        let root = make_temp_root("messaging");
        let home = root.join("home");
        fs::create_dir_all(home.join("Library/Messages/Attachments/ab/12")).unwrap();
        fs::create_dir_all(home.join("Downloads/Telegram Desktop")).unwrap();
        let tg = home.join("Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram/stable");
        fs::create_dir_all(tg.join("accounts-metadata")).unwrap();
        fs::create_dir_all(tg.join("account-1/postbox/keychain")).unwrap();
        fs::create_dir_all(tg.join("account-1/postbox/media")).unwrap();

        fs::write(home.join("Library/Messages/Attachments/ab/12/photo.heic"), vec![9u8; 4096]).unwrap();
        fs::write(home.join("Library/Messages/Attachments/ab/12/tiny.txt"), vec![9u8; 16]).unwrap();
        fs::write(home.join("Library/Messages/Attachments/ab/12/chat.db"), vec![9u8; 9999]).unwrap();
        fs::write(home.join("Downloads/Telegram Desktop/video \"clip\".mp4"), vec![7u8; 8192]).unwrap();
        // Telegram live account/keychain files must NEVER be surfaced even with min_bytes=0, min_age=0.
        fs::write(tg.join("accounts-metadata/auth.dat"), vec![3u8; 4096]).unwrap();
        fs::write(tg.join("account-1/postbox/keychain/secret.bin"), vec![3u8; 4096]).unwrap();
        fs::write(tg.join("account-1/postbox/media/photo_99.jpg"), vec![3u8; 2048]).unwrap();

        let future_now = current_epoch_s() + 20 * 86_400;
        let items = scan_messaging_downloads(&home.to_string_lossy(), 7, 1024, future_now);
        assert_eq!(items.len(), 3);
        assert_eq!(items[0].group, "Telegram");
        assert_eq!(items[0].bytes, 8192);
        assert_eq!(items[1].group, "Messages");
        assert_eq!(items[1].name, "photo.heic");
        assert_eq!(items[2].group, "Telegram");
        assert_eq!(items[2].name, "photo_99.jpg");
        assert!(items.iter().all(|e| !e.path.contains("keychain") && !e.path.contains("accounts-metadata")));

        let json = entries_to_json(&items, "app");
        assert!(json.contains("video \\\"clip\\\".mp4"));

        let _ = fs::remove_dir_all(&root);
    }
}
