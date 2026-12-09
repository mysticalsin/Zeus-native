import Foundation

/// Drops tracking parameters from an http or https link.
///
/// Space, tab, newline, carriage return, and U+00A0 come off the ends first.
/// A zero-width space, a vertical tab, and an ideographic space stay, so they are not
/// peeled away to uncover a link. A string that is not an http or https link is left
/// alone (the result is nil). The fragment and every other query item stay, in their
/// original order.
public enum LinkClean {
    /// Names removed wherever they appear. A name that starts with `utm_` is removed too.
    public static let named: Set<String> = ["fbclid", "gclid", "mc_cid", "mc_eid", "igshid"]

    /// Prefixes removed across ad, analytics, and email tracking links.
    public static let trackingPrefixes: [String] = [
        "utm_", "pf_rd_", "pd_rd_", "pk_", "mtm_", "piwik_", "wt_", "wt.",
        "hsa_", "oly_", "vero_", "fb_action_", "mc_", "ga_",
    ]

    /// Extended unambiguous tracking parameters stripped alongside `named`.
    public static let expandedTrackingNames: Set<String> = named.union([
        "dclid", "gbraid", "wbraid", "msclkid", "ttclid", "twclid", "yclid", "li_fat_id",
        "igsh", "mibextid", "fb_source", "fb_ref", "ref_src", "ref_url", "ref_",
        "_hsenc", "_hsmi", "hsctatracking", "mkt_tok", "trk", "trkcampaign", "trkinfo",
        "icid", "ncid", "s_cid", "scid", "eloqua", "elqtrackid", "elq", "elqaid", "elqat",
        "elqcampaignid", "ml_subscriber", "ml_subscriber_hash", "ck_subscriber_id",
        "s_kwcid", "ef_id", "wickedid", "rb_clickid", "irclickid", "irgwc", "cjdata",
        "cjevent", "awc", "zanpid", "epi", "epc", "gclsrc",
        "at_medium", "at_campaign", "sc_campaign", "sc_channel", "sc_content",
        "sc_medium", "sc_outcome", "sc_geo",
        "_ga", "_gl", "_gac", "_bta_tid", "_bta_c", "_ke", "_kx", "guccounter",
        "guce_referrer", "guce_referrer_sig", "spm", "scm", "pvid", "algo_pvid", "algo_exp_id",
        "btsid", "ws_ab_test", "ito", "itc", "sr_share", "ad_id", "adset_id",
        "campaign_id", "adgroup_id", "isfreemail", "triedredirect",
    ])

    private static let amazonTrackingNames: Set<String> = [
        "linkcode", "camp", "creative", "creativeasin", "ascsubtag",
        "qid", "dib", "dib_tag", "psc", "sprefix", "crid", "content-id",
    ]

    private static let youtubeTrackingNames: Set<String> = [
        "feature", "pp", "ab_channel", "si",
    ]

    private static let spotifyTrackingNames: Set<String> = [
        "si",
    ]

    public static func cleaned(_ raw: String) -> String? {
        let trimmed = LinkCleanBlankBox.trimmedLine(raw)
        guard var parts = URLComponents(string: trimmed),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host, !host.isEmpty else { return nil }
        var didUnwrap = false
        for _ in 0..<3 {
            guard let unwrapped = unwrapRedirect(parts: parts),
                  let nextParts = URLComponents(string: unwrapped),
                  let nextScheme = nextParts.scheme?.lowercased(), nextScheme == "http" || nextScheme == "https",
                  let nextHost = nextParts.host, !nextHost.isEmpty else {
                break
            }
            parts = nextParts
            didUnwrap = true
        }
        let hostLower = (parts.host ?? "").lowercased()
        let items = parts.queryItems ?? []
        let kept = items.filter { !isTracking($0.name, hostLower: hostLower) }
        if !didUnwrap, kept.count == items.count, !items.isEmpty { return trimmed }
        if !didUnwrap, items.isEmpty { return trimmed }
        parts.queryItems = kept.isEmpty ? nil : kept
        return parts.string
    }

    /// Extracts destination URL from common tracking redirectors (Google, Facebook, Instagram, Outlook SafeLinks).
    private static func unwrapRedirect(parts: URLComponents) -> String? {
        guard let hostLower = parts.host?.lowercased(), let items = parts.queryItems, !items.isEmpty else {
            return nil
        }
        let pathLower = parts.path.lowercased()
        let paramName: String?
        if (hostLower == "google.com" || hostLower.hasSuffix(".google.com")),
           (pathLower == "/url" || pathLower == "/imgres") {
            paramName = items.first(where: { $0.name.lowercased() == "q" || $0.name.lowercased() == "url" })?.name
        } else if (hostLower == "l.facebook.com" || hostLower == "lm.facebook.com" || hostLower == "l.instagram.com"),
                  (pathLower == "/l.php" || pathLower == "/" || pathLower.isEmpty) {
            paramName = "u"
        } else if hostLower == "safelinks.protection.outlook.com" || hostLower.hasSuffix(".safelinks.protection.outlook.com") {
            paramName = "url"
        } else {
            paramName = nil
        }
        guard let paramName,
              let candidate = items.first(where: { $0.name.lowercased() == paramName.lowercased() })?.value else {
            return nil
        }
        let dest = LinkCleanBlankBox.trimmedLine(candidate)
        let lower = dest.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return nil }
        return dest
    }

    private static func isTracking(_ name: String, hostLower: String) -> Bool {
        let lower = name.lowercased()
        if trackingPrefixes.contains(where: { lower.hasPrefix($0) }) { return true }
        if expandedTrackingNames.contains(lower) { return true }
        if (hostLower == "amzn.to" || hostLower == "amazon.com" || hostLower.hasPrefix("amazon.") || hostLower.contains(".amazon.")),
           amazonTrackingNames.contains(lower) {
            return true
        }
        if (hostLower == "youtu.be" || hostLower == "youtube.com" || hostLower.hasSuffix(".youtube.com")),
           youtubeTrackingNames.contains(lower) {
            return true
        }
        if (hostLower == "spotify.com" || hostLower.hasSuffix(".spotify.com")),
           spotifyTrackingNames.contains(lower) {
            return true
        }
        return false
    }

    /// Words for a link `cleaned` already judged. The site name is not an argument.
    /// A string that is not an http or https link stays quiet, the same gate `cleaned` uses.
    public static func cleanReadout(_ raw: String, note: String = "") -> String {
        LinkCleanReadout.title(raw: raw, note: note)
    }
}

/// The ends of a link. Five scalars only.
///
/// Space, tab, newline, carriage return, and U+00A0. A zero-width space, a vertical tab,
/// and an ideographic space stay. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B
/// as blank, so a link is not asked of that set.
public enum LinkCleanBlankBox {
    /// Space, tab, newline, carriage return, and no-break space.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedLine(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }
}

/// Words for a link `cleaned` already judged.
///
/// A string that is not an http or https link stays quiet. A link returned unchanged
/// speaks Kept. A rewritten link that still has a query speaks Cleaned. A rewritten
/// link with no query speaks Plain. The site name is not an argument. A note is trimmed
/// to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum LinkCleanReadout {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    /// Empty when `cleaned` returns nil. Otherwise the decision, then the trimmed note when it is not empty.
    public static func title(raw: String, note: String) -> String {
        guard let cleaned = LinkClean.cleaned(raw) else { return "" }
        let trimmed = LinkCleanBlankBox.trimmedLine(raw)
        let head: String
        if cleaned == trimmed {
            head = "Kept"
        } else if URLComponents(string: cleaned)?.queryItems?.isEmpty == false {
            head = "Cleaned"
        } else {
            head = "Plain"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
