import Foundation

/// Search normalization shared by section search and the smart advisor:
/// case/diacritic-insensitive, tatweel and harakat stripped, alef forms (أ إ آ ٱ),
/// alef-maqsura (ى), ta-marbuta (ة) and hamza carriers (ؤ ئ) folded so spelling
/// variants of the same word match.
func normSearch(_ t: String) -> String {
    var out = ""
    let folded = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    for ch in folded.unicodeScalars {
        let v = ch.value
        if v == 0x0640 || (v >= 0x064B && v <= 0x065F) || v == 0x0670 { continue }
        switch ch {
        case "أ", "إ", "آ", "ٱ": out.append("ا")
        case "ى": out.append("ي")
        case "ة": out.append("ه")
        case "ؤ": out.append("و")
        case "ئ": out.append("ي")
        default: out.unicodeScalars.append(ch)
        }
    }
    return out.trimmingCharacters(in: .whitespaces)
}

func isArabicName(_ s: String) -> Bool {
    s.unicodeScalars.contains { $0.value >= 0x0600 && $0.value <= 0x06FF }
}

/// Bounded Levenshtein: true when a and b are within `max` edits, with early exit.
func nearMatch(_ a: String, _ b: String, _ max: Int) -> Bool {
    let ac = Array(a), bc = Array(b)
    if abs(ac.count - bc.count) > max { return false }
    if ac.isEmpty { return bc.count <= max }
    var prev = Array(0...bc.count)
    for i in 1...ac.count {
        var cur = [Int](repeating: 0, count: bc.count + 1)
        cur[0] = i
        var rowMin = i
        for j in 1...bc.count {
            let cost = ac[i - 1] == bc[j - 1] ? 0 : 1
            cur[j] = Swift.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
            if cur[j] < rowMin { rowMin = cur[j] }
        }
        if rowMin > max { return false }
        prev = cur
    }
    return prev[bc.count] <= max
}

/// Fuzzy keyword score of a title against a query: 2 per word found as an exact
/// (normalized) substring, 1 per word within edit distance 1 (2 for words of 5+
/// letters) of any title word. 0 means no match. Empty query matches everything.
func fuzzyScore(_ query: String, _ title: String) -> Int {
    let words = normSearch(query).split(separator: " ").map(String.init).filter { $0.count > 1 }
    if words.isEmpty { return 1 }
    let n = normSearch(title)
    let tokens = n.split(separator: " ").map(String.init)
    var sc = 0
    for w in words {
        if n.contains(w) { sc += 2 }
        else if w.count > 2 && tokens.contains(where: { nearMatch(w, $0, w.count > 4 ? 2 : 1) }) { sc += 1 }
    }
    return sc
}

/// Rank indices by fuzzy score (desc), Arabic titles first inside each score.
func fuzzyRankIndices(_ query: String, _ names: [String], limit: Int = 12) -> [Int] {
    var scored: [(Int, Int)] = []
    for (i, n) in names.enumerated() {
        let s = fuzzyScore(query, n)
        if s > 0 { scored.append((i, s)) }
    }
    scored.sort { a, b in
        if a.1 != b.1 { return a.1 > b.1 }
        let aa = isArabicName(names[a.0]), ba = isArabicName(names[b.0])
        return aa && !ba
    }
    return scored.prefix(limit).map { $0.0 }
}
