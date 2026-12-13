//! Built-in zero-dependency emoji search index for Zeus Command Bar.
//!
//! Ranked instant token + prefix search over curated everyday, developer,
//! status, symbol, and reaction emoji without external files or network I/O.

#[derive(Debug, Clone, Copy)]
pub struct EmojiEntry {
    pub glyph: &'static str,
    pub name: &'static str,
    pub keywords: &'static str,
    pub category: &'static str,
}

static EMOJIS: &[EmojiEntry] = &[
    // Smileys & reactions
    EmojiEntry { glyph: "😀", name: "Grinning Face", keywords: "smile happy grin joy", category: "Smileys" },
    EmojiEntry { glyph: "😄", name: "Beaming Smile", keywords: "happy smile laugh cheerful", category: "Smileys" },
    EmojiEntry { glyph: "😁", name: "Grinning Eyes", keywords: "smile cheese teeth happy", category: "Smileys" },
    EmojiEntry { glyph: "😂", name: "Tears of Joy", keywords: "laugh lol haha funny cry", category: "Smileys" },
    EmojiEntry { glyph: "🤣", name: "Rolling Laughing", keywords: "rofl lmao laugh funny", category: "Smileys" },
    EmojiEntry { glyph: "😊", name: "Smiling Face", keywords: "blush warm happy kind", category: "Smileys" },
    EmojiEntry { glyph: "😉", name: "Winking Face", keywords: "wink playful joke", category: "Smileys" },
    EmojiEntry { glyph: "😍", name: "Heart Eyes", keywords: "love adore crush", category: "Smileys" },
    EmojiEntry { glyph: "🥰", name: "Smiling Hearts", keywords: "love warm affection", category: "Smileys" },
    EmojiEntry { glyph: "😎", name: "Sunglasses", keywords: "cool chill awesome", category: "Smileys" },
    EmojiEntry { glyph: "🤩", name: "Star Struck", keywords: "wow excited star amaze", category: "Smileys" },
    EmojiEntry { glyph: "🤔", name: "Thinking Face", keywords: "think hmm ponder question", category: "Smileys" },
    EmojiEntry { glyph: "🤨", name: "Raised Eyebrow", keywords: "skeptical doubt suspicious", category: "Smileys" },
    EmojiEntry { glyph: "😐", name: "Neutral Face", keywords: "meh blank straight", category: "Smileys" },
    EmojiEntry { glyph: "🙄", name: "Eye Roll", keywords: "annoyed whatever sigh", category: "Smileys" },
    EmojiEntry { glyph: "😏", name: "Smirking Face", keywords: "smirk smug sly", category: "Smileys" },
    EmojiEntry { glyph: "😌", name: "Relieved Face", keywords: "calm relief peace", category: "Smileys" },
    EmojiEntry { glyph: "😴", name: "Sleeping Face", keywords: "sleep tired zzz nap", category: "Smileys" },
    EmojiEntry { glyph: "🤯", name: "Mind Blown", keywords: "explode shock amazed boom", category: "Smileys" },
    EmojiEntry { glyph: "😱", name: "Screaming Fear", keywords: "shock omg horror", category: "Smileys" },
    EmojiEntry { glyph: "😅", name: "Sweat Smile", keywords: "phew nervous relief", category: "Smileys" },
    EmojiEntry { glyph: "😢", name: "Crying Face", keywords: "sad tear sorry", category: "Smileys" },
    EmojiEntry { glyph: "😭", name: "Loudly Crying", keywords: "sob sad tears", category: "Smileys" },
    EmojiEntry { glyph: "😤", name: "Steam From Nose", keywords: "frustrated determined mad", category: "Smileys" },
    EmojiEntry { glyph: "😡", name: "Angry Face", keywords: "mad rage furious", category: "Smileys" },
    EmojiEntry { glyph: "🥳", name: "Partying Face", keywords: "celebrate birthday hooray party", category: "Smileys" },
    EmojiEntry { glyph: "🫡", name: "Saluting Face", keywords: "salute yes sir aye respect", category: "Smileys" },
    EmojiEntry { glyph: "🫠", name: "Melting Face", keywords: "melt embarrassed hot awkward", category: "Smileys" },
    EmojiEntry { glyph: "🤝", name: "Handshake", keywords: "deal agree partner thanks", category: "Hands" },
    // Hands & gestures
    EmojiEntry { glyph: "👍", name: "Thumbs Up", keywords: "yes ok approve good lgtm +1", category: "Hands" },
    EmojiEntry { glyph: "👎", name: "Thumbs Down", keywords: "no disapprove bad -1", category: "Hands" },
    EmojiEntry { glyph: "👏", name: "Clapping Hands", keywords: "applause bravo congrats clap", category: "Hands" },
    EmojiEntry { glyph: "🙌", name: "Raising Hands", keywords: "hooray celebrate yay praise", category: "Hands" },
    EmojiEntry { glyph: "🙏", name: "Folded Hands", keywords: "please thanks thankyou pray gratitude", category: "Hands" },
    EmojiEntry { glyph: "👋", name: "Waving Hand", keywords: "hello hi bye wave greeting", category: "Hands" },
    EmojiEntry { glyph: "✌️", name: "Victory Hand", keywords: "peace two v", category: "Hands" },
    EmojiEntry { glyph: "🤞", name: "Crossed Fingers", keywords: "luck hope wish", category: "Hands" },
    EmojiEntry { glyph: "👌", name: "OK Hand", keywords: "ok perfect nice", category: "Hands" },
    EmojiEntry { glyph: "💪", name: "Flexed Biceps", keywords: "strong power muscle gym", category: "Hands" },
    EmojiEntry { glyph: "👀", name: "Eyes", keywords: "look watch review see", category: "Hands" },
    EmojiEntry { glyph: "🧠", name: "Brain", keywords: "smart idea think ai memory", category: "Hands" },
    // Hearts & symbols
    EmojiEntry { glyph: "❤️", name: "Red Heart", keywords: "love heart like", category: "Symbols" },
    EmojiEntry { glyph: "🧡", name: "Orange Heart", keywords: "love heart orange", category: "Symbols" },
    EmojiEntry { glyph: "💛", name: "Yellow Heart", keywords: "love heart yellow", category: "Symbols" },
    EmojiEntry { glyph: "💚", name: "Green Heart", keywords: "love heart green", category: "Symbols" },
    EmojiEntry { glyph: "💙", name: "Blue Heart", keywords: "love heart blue", category: "Symbols" },
    EmojiEntry { glyph: "💜", name: "Purple Heart", keywords: "love heart purple", category: "Symbols" },
    EmojiEntry { glyph: "✨", name: "Sparkles", keywords: "magic shine new polish clean", category: "Symbols" },
    EmojiEntry { glyph: "⚡", name: "High Voltage", keywords: "zeus bolt lightning fast power energy", category: "Symbols" },
    EmojiEntry { glyph: "🔥", name: "Fire", keywords: "hot lit flame burn awesome", category: "Symbols" },
    EmojiEntry { glyph: "💯", name: "Hundred Points", keywords: "100 perfect agree score", category: "Symbols" },
    EmojiEntry { glyph: "🎉", name: "Party Popper", keywords: "celebrate launch ship tada congrats", category: "Symbols" },
    EmojiEntry { glyph: "🚀", name: "Rocket", keywords: "launch ship deploy fast space", category: "Symbols" },
    EmojiEntry { glyph: "⭐", name: "Star", keywords: "favorite star rating", category: "Symbols" },
    EmojiEntry { glyph: "🌟", name: "Glowing Star", keywords: "shine feature highlight", category: "Symbols" },
    EmojiEntry { glyph: "💡", name: "Light Bulb", keywords: "idea tip insight bright", category: "Symbols" },
    EmojiEntry { glyph: "🎯", name: "Direct Hit", keywords: "target goal focus bullseye", category: "Symbols" },
    EmojiEntry { glyph: "🏆", name: "Trophy", keywords: "win award prize champion", category: "Symbols" },
    // Status & developer
    EmojiEntry { glyph: "✅", name: "Check Mark Button", keywords: "done pass ok yes green verified", category: "Status" },
    EmojiEntry { glyph: "❌", name: "Cross Mark", keywords: "no fail error wrong cancel red", category: "Status" },
    EmojiEntry { glyph: "⚠️", name: "Warning", keywords: "alert caution warn danger", category: "Status" },
    EmojiEntry { glyph: "🚨", name: "Police Light", keywords: "urgent incident siren alert critical", category: "Status" },
    EmojiEntry { glyph: "🛑", name: "Stop Sign", keywords: "halt block stop", category: "Status" },
    EmojiEntry { glyph: "ℹ️", name: "Information", keywords: "info details note help", category: "Status" },
    EmojiEntry { glyph: "❓", name: "Question Mark", keywords: "ask help unsure", category: "Status" },
    EmojiEntry { glyph: "❗", name: "Exclamation Mark", keywords: "important alert notice", category: "Status" },
    EmojiEntry { glyph: "🟢", name: "Green Circle", keywords: "online ok active green", category: "Status" },
    EmojiEntry { glyph: "🟡", name: "Yellow Circle", keywords: "pending warn degraded yellow", category: "Status" },
    EmojiEntry { glyph: "🔴", name: "Red Circle", keywords: "offline error record red", category: "Status" },
    EmojiEntry { glyph: "🔵", name: "Blue Circle", keywords: "info blue dot", category: "Status" },
    EmojiEntry { glyph: "🐛", name: "Bug", keywords: "issue defect fix debug", category: "Dev" },
    EmojiEntry { glyph: "🔧", name: "Wrench", keywords: "tool fix config settings", category: "Dev" },
    EmojiEntry { glyph: "⚙️", name: "Gear", keywords: "settings preferences engine config", category: "Dev" },
    EmojiEntry { glyph: "🛠️", name: "Hammer and Wrench", keywords: "build refactor tools repair", category: "Dev" },
    EmojiEntry { glyph: "🧪", name: "Test Tube", keywords: "test experiment qa science", category: "Dev" },
    EmojiEntry { glyph: "📦", name: "Package", keywords: "release bundle crate ship box", category: "Dev" },
    EmojiEntry { glyph: "🔒", name: "Locked", keywords: "security private secret lock", category: "Dev" },
    EmojiEntry { glyph: "🔓", name: "Unlocked", keywords: "open unlock access", category: "Dev" },
    EmojiEntry { glyph: "🔑", name: "Key", keywords: "auth token password secret", category: "Dev" },
    EmojiEntry { glyph: "🛡️", name: "Shield", keywords: "protect security guard safe", category: "Dev" },
    EmojiEntry { glyph: "💻", name: "Laptop", keywords: "mac computer code dev", category: "Dev" },
    EmojiEntry { glyph: "🖥️", name: "Desktop Monitor", keywords: "display screen monitor", category: "Dev" },
    EmojiEntry { glyph: "⌨️", name: "Keyboard", keywords: "type shortcut keys", category: "Dev" },
    EmojiEntry { glyph: "🖱️", name: "Computer Mouse", keywords: "click pointer scroll", category: "Dev" },
    EmojiEntry { glyph: "📱", name: "Mobile Phone", keywords: "iphone phone device", category: "Dev" },
    EmojiEntry { glyph: "🔋", name: "Battery", keywords: "power energy charge", category: "Dev" },
    EmojiEntry { glyph: "📡", name: "Satellite Antenna", keywords: "network signal wifi radio", category: "Dev" },
    EmojiEntry { glyph: "🌐", name: "Globe", keywords: "web internet url world", category: "Dev" },
    EmojiEntry { glyph: "🔗", name: "Link", keywords: "url chain hyperlink", category: "Dev" },
    EmojiEntry { glyph: "📋", name: "Clipboard", keywords: "copy paste list notes", category: "Objects" },
    EmojiEntry { glyph: "📝", name: "Memo", keywords: "note write doc scratchpad edit", category: "Objects" },
    EmojiEntry { glyph: "📁", name: "Folder", keywords: "directory finder files", category: "Objects" },
    EmojiEntry { glyph: "📄", name: "Document", keywords: "file page text pdf", category: "Objects" },
    EmojiEntry { glyph: "📌", name: "Pushpin", keywords: "pin stick save", category: "Objects" },
    EmojiEntry { glyph: "📎", name: "Paperclip", keywords: "attach file clip", category: "Objects" },
    EmojiEntry { glyph: "🔍", name: "Magnifying Glass", keywords: "search find lookup", category: "Objects" },
    EmojiEntry { glyph: "🗑️", name: "Wastebasket", keywords: "trash delete clean remove", category: "Objects" },
    EmojiEntry { glyph: "🧹", name: "Broom", keywords: "clean sweep tidy sweep", category: "Objects" },
    EmojiEntry { glyph: "📸", name: "Camera Flash", keywords: "screenshot photo capture", category: "Objects" },
    EmojiEntry { glyph: "🎥", name: "Movie Camera", keywords: "video record screen", category: "Objects" },
    EmojiEntry { glyph: "🎙️", name: "Studio Microphone", keywords: "mic audio voice record", category: "Objects" },
    EmojiEntry { glyph: "🔊", name: "Speaker Loud", keywords: "sound volume audio", category: "Objects" },
    EmojiEntry { glyph: "🔇", name: "Muted Speaker", keywords: "mute silent quiet", category: "Objects" },
    EmojiEntry { glyph: "🎧", name: "Headphone", keywords: "music audio pods listen", category: "Objects" },
    EmojiEntry { glyph: "🎵", name: "Musical Note", keywords: "music song audio", category: "Objects" },
    EmojiEntry { glyph: "🎨", name: "Artist Palette", keywords: "color design art paint", category: "Objects" },
    EmojiEntry { glyph: "📅", name: "Calendar", keywords: "date schedule event", category: "Objects" },
    EmojiEntry { glyph: "⏰", name: "Alarm Clock", keywords: "time timer reminder alert", category: "Objects" },
    EmojiEntry { glyph: "⏱️", name: "Stopwatch", keywords: "timer perf speed benchmark", category: "Objects" },
    EmojiEntry { glyph: "📊", name: "Bar Chart", keywords: "stats metrics graph usage", category: "Objects" },
    EmojiEntry { glyph: "📈", name: "Chart Increasing", keywords: "growth trend up metrics", category: "Objects" },
    EmojiEntry { glyph: "📉", name: "Chart Decreasing", keywords: "drop down decline", category: "Objects" },
    // Arrows
    EmojiEntry { glyph: "➡️", name: "Right Arrow", keywords: "arrow next forward right", category: "Arrows" },
    EmojiEntry { glyph: "⬅️", name: "Left Arrow", keywords: "arrow back previous left", category: "Arrows" },
    EmojiEntry { glyph: "⬆️", name: "Up Arrow", keywords: "arrow up top", category: "Arrows" },
    EmojiEntry { glyph: "⬇️", name: "Down Arrow", keywords: "arrow down bottom", category: "Arrows" },
    EmojiEntry { glyph: "🔄", name: "Refresh Arrows", keywords: "reload sync cycle repeat", category: "Arrows" },
    // Food & Nature
    EmojiEntry { glyph: "☕", name: "Hot Beverage", keywords: "coffee cafe awake caffeine", category: "Food" },
    EmojiEntry { glyph: "🍵", name: "Teacup", keywords: "tea matcha drink", category: "Food" },
    EmojiEntry { glyph: "🍕", name: "Pizza", keywords: "food lunch slice", category: "Food" },
    EmojiEntry { glyph: "🍔", name: "Hamburger", keywords: "burger food lunch", category: "Food" },
    EmojiEntry { glyph: "🌮", name: "Taco", keywords: "food mexican", category: "Food" },
    EmojiEntry { glyph: "🍣", name: "Sushi", keywords: "food japanese", category: "Food" },
    EmojiEntry { glyph: "☀️", name: "Sun", keywords: "light bright day weather", category: "Nature" },
    EmojiEntry { glyph: "🌙", name: "Crescent Moon", keywords: "dark night sleep", category: "Nature" },
    EmojiEntry { glyph: "🌈", name: "Rainbow", keywords: "color pride sky", category: "Nature" },
    EmojiEntry { glyph: "🌱", name: "Seedling", keywords: "grow start new plant", category: "Nature" },
    EmojiEntry { glyph: "🌊", name: "Water Wave", keywords: "ocean flow wave", category: "Nature" },
];

/// Searches the built-in emoji table and returns up to `limit` matches ordered by relevance.
/// Accepts optional leading `emoji ` or `:` prefix.
pub fn search_emoji(raw_query: &str, limit: usize) -> Vec<&'static EmojiEntry> {
    if limit == 0 {
        return Vec::new();
    }
    let limit = limit.min(32);
    let mut q = raw_query.trim().to_ascii_lowercase();
    if let Some(rest) = q.strip_prefix("emoji ") {
        q = rest.trim().to_string();
    } else if q == "emoji" {
        return EMOJIS.iter().take(limit).collect();
    } else if let Some(rest) = q.strip_prefix(':') {
        q = rest.trim_end_matches(':').trim().to_string();
    }
    if q.is_empty() {
        return EMOJIS.iter().take(limit).collect();
    }
    let tokens: Vec<&str> = q.split_whitespace().take(64).collect();
    let mut scored: Vec<(i32, usize, &'static EmojiEntry)> = Vec::new();
    for (idx, entry) in EMOJIS.iter().enumerate() {
        let name_l = entry.name.to_ascii_lowercase();
        let kw_l = entry.keywords;
        let cat_l = entry.category.to_ascii_lowercase();
        let mut all_match = true;
        let mut score: i32 = 0;
        for tok in &tokens {
            if name_l == *tok {
                score = score.saturating_add(120);
            } else if name_l.starts_with(tok) {
                score = score.saturating_add(80);
            } else if name_l.contains(tok) {
                score = score.saturating_add(50);
            } else if kw_l.split(' ').any(|w| w == *tok) {
                score = score.saturating_add(70);
            } else if kw_l.split(' ').any(|w| w.starts_with(tok)) {
                score = score.saturating_add(45);
            } else if kw_l.contains(tok) {
                score = score.saturating_add(25);
            } else if cat_l.contains(tok) {
                score = score.saturating_add(15);
            } else {
                all_match = false;
                break;
            }
        }
        if all_match {
            scored.push((score, idx, entry));
        }
    }
    scored.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
    scored.into_iter().take(limit).map(|(_, _, e)| e).collect()
}

/// Serializes matches as compact newline-separated `glyph\tname\tcategory` lines for C-ABI callers.
pub fn search_emoji_tsv(raw_query: &str, limit: usize) -> String {
    let hits = search_emoji(raw_query, limit);
    let mut out = String::new();
    for (i, e) in hits.iter().enumerate() {
        if i > 0 {
            out.push('\n');
        }
        out.push_str(e.glyph);
        out.push('\t');
        out.push_str(e.name);
        out.push('\t');
        out.push_str(e.category);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_bolt_rocket_and_coffee_by_keyword_and_prefix() {
        let zeus = search_emoji("zeus", 5);
        assert_eq!(zeus.first().unwrap().glyph, "⚡");

        let ship = search_emoji("emoji rocket", 5);
        assert_eq!(ship.first().unwrap().glyph, "🚀");

        let tsv = search_emoji_tsv("coffee", 3);
        assert!(tsv.starts_with("☕\tHot Beverage\tFood"));
    }
}
