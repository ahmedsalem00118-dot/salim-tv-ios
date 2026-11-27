import Foundation

struct Item: Codable, Identifiable, Hashable {
    var kind: String      // live, vod, series, radio
    var id: String
    var name: String
    var icon: String?
    var ext: String = ""
    var extra: String = ""
    var cat: String = ""
    var uid: String { kind + ":" + id }
}

struct Category: Identifiable, Hashable { var id: String; var name: String }

struct Episode: Identifiable, Hashable {
    var id: String; var title: String; var season: Int; var num: Int; var ext: String; var image: String?
}

struct SeriesDetail { var plot: String; var seasons: [Int: [Episode]] }

struct AccountInfo { var status: String; var exp: Double?; var active: Int?; var maxConn: Int?; var trial: Bool }

struct PlayReq: Codable, Hashable {
    var url: String
    var title: String
    var key: String
    var live: Bool
    var icon: String?
    var audio: Bool = false
    var startSec: Double = 0
}

struct Resume: Codable, Hashable { var req: PlayReq; var pos: Double; var dur: Double }

struct Station: Codable, Identifiable, Hashable {
    var id: String; var ar: String; var en: String; var cat: String; var url: String
}

func tr(_ ar: String, _ en: String) -> String { AppState.shared.lang == "ar" ? ar : en }

// Search normalization: lowercase, no diacritics/tatweel, alef/ya/ta-marbuta variants unified.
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
        default: out.unicodeScalars.append(ch)
        }
    }
    return out.trimmingCharacters(in: .whitespaces)
}

func isArabicName(_ s: String) -> Bool {
    s.unicodeScalars.contains { $0.value >= 0x0600 && $0.value <= 0x06FF }
}

func arabicFirst(_ list: [Item]) -> [Item] {
    list.filter { isArabicName($0.name) } + list.filter { !isArabicName($0.name) }
}

private let adultWords = ["xxx", "adult", "porn", "sex", "18+", "+18", "erotic", "playboy", "hustler", "brazzers", "للكبار", "جنس", "اباحي", "إباحي", "سكس", "عراة"]
func looksAdult(_ name: String) -> Bool {
    let n = name.lowercased()
    return adultWords.contains { n.contains($0) }
}

func fmtTime(_ s: Double) -> String {
    let t = Int(max(0, s)); let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}
