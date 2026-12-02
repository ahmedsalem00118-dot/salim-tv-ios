import SwiftUI

enum WebFmt {
    static let riyadh = TimeZone(identifier: "Asia/Riyadh")!
    static func f(_ pattern: String, _ d: Date, ar: Bool) -> String {
        let df = DateFormatter()
        df.timeZone = riyadh
        df.locale = Locale(identifier: ar ? "ar_SA@numbers=latn" : "en_US_POSIX")
        df.dateFormat = pattern
        return df.string(from: d)
    }
    static func fIn(_ tz: TimeZone, _ pattern: String, _ d: Date, ar: Bool) -> String {
        let df = DateFormatter()
        df.timeZone = tz
        df.locale = Locale(identifier: ar ? "ar_SA@numbers=latn" : "en_US_POSIX")
        df.dateFormat = pattern
        return df.string(from: d)
    }
}

/// Approximate location from the internet connection (geojs.io, ipapi.co fallback; one request per day at most, cached).
/// No location permission needed. Falls back to the last known location, then Riyadh.
enum Loc {
    struct L { let lat: Double; let lon: Double; let tz: String; let city: String; let method: Int }

    /// Aladhan calculation method per country.
    static func methodFor(_ cc: String) -> Int {
        switch cc.uppercased() {
        case "SA", "BH": return 4
        case "KW": return 9
        case "QA": return 10
        case "AE": return 16
        case "EG": return 5
        case "US", "CA": return 2
        case "TR": return 13
        case "TN": return 18
        case "DZ": return 19
        case "MA": return 21
        case "SG": return 11
        case "MY": return 17
        case "ID": return 20
        case "RU": return 14
        case "FR": return 12
        default: return 3
        }
    }

    static func fetchJson(_ url: String) async -> [String: Any]? {
        guard let u = URL(string: url) else { return nil }
        var req = URLRequest(url: u)
        req.setValue("SalimTV/1.7", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return j
    }

    static func geojs() async -> [String]? {
        guard let j = await fetchJson("https://get.geojs.io/v1/ip/geo.json"),
              let lat = j["latitude"] as? String, let lon = j["longitude"] as? String,
              Double(lat) != nil, Double(lon) != nil else { return nil }
        let city = (j["city"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (j["country"] as? String) ?? ""
        return [lat, lon, (j["timezone"] as? String) ?? "", city, (j["country_code"] as? String) ?? ""]
    }

    static func ipapi() async -> [String]? {
        guard let j = await fetchJson("https://ipapi.co/json/"),
              let lat = j["latitude"] as? Double, let lon = j["longitude"] as? Double else { return nil }
        let city = (j["city"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (j["country_name"] as? String) ?? ""
        return [String(lat), String(lon), (j["timezone"] as? String) ?? "", city, (j["country_code"] as? String) ?? ""]
    }

    static func get() async -> L {
        let d = UserDefaults.standard
        if Date().timeIntervalSince1970 - d.double(forKey: "loc_ts") > 86400 {
            var f = await geojs()
            if f == nil { f = await ipapi() }
            if let f = f {
                d.set(f[0], forKey: "loc_lat"); d.set(f[1], forKey: "loc_lon")
                d.set(f[2], forKey: "loc_tz"); d.set(f[3], forKey: "loc_city")
                d.set(methodFor(f[4]), forKey: "loc_method"); d.set(Date().timeIntervalSince1970, forKey: "loc_ts")
            }
        }
        if let la = d.string(forKey: "loc_lat").flatMap(Double.init), let lo = d.string(forKey: "loc_lon").flatMap(Double.init) {
            let tzs = d.string(forKey: "loc_tz") ?? ""
            return L(lat: la, lon: lo, tz: tzs.isEmpty ? "Asia/Riyadh" : tzs, city: d.string(forKey: "loc_city") ?? "",
                     method: d.object(forKey: "loc_method") == nil ? 4 : d.integer(forKey: "loc_method"))
        }
        return L(lat: 24.7136, lon: 46.6753, tz: "Asia/Riyadh", city: "", method: 4)
    }
}

/// Riyadh weather from Open-Meteo, cached 30 minutes.
enum Weather {
    static func get() async -> (Int, Int)? {
        let d = UserDefaults.standard
        let ts = d.double(forKey: "wx_ts")
        if Date().timeIntervalSince1970 - ts > 1800,
           let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=24.7136&longitude=46.6753&current=temperature_2m,weather_code&timezone=Asia%2FRiyadh"),
           let (data, _) = try? await URLSession.shared.data(from: url),
           let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let cur = j["current"] as? [String: Any],
           let t = cur["temperature_2m"] as? Double, let c = cur["weather_code"] as? Int {
            d.set(Int(t.rounded()), forKey: "wx_t"); d.set(c, forKey: "wx_c"); d.set(Date().timeIntervalSince1970, forKey: "wx_ts")
        }
        if d.object(forKey: "wx_t") != nil { return (d.integer(forKey: "wx_t"), d.integer(forKey: "wx_c")) }
        return nil
    }
    static func icon(_ c: Int) -> String {
        if c == 0 { return "☀️" }
        if c <= 3 { return "⛅" }
        if c >= 45 && c <= 48 { return "🌫️" }
        if c >= 51 && c <= 67 { return "🌧️" }
        if c >= 71 && c <= 77 { return "❄️" }
        if c >= 80 && c <= 82 { return "🌦️" }
        if c >= 95 { return "⛈️" }
        return "☁️"
    }
}

/// Prayer times from Aladhan for the viewer's internet location: one request per day, cached.
enum Prayer {
    static let order = ["Fajr", "Dhuhr", "Asr", "Maghrib", "Isha"]
    static func name(_ k: String) -> String {
        switch k {
        case "Fajr": return tr("الفجر", "Fajr")
        case "Dhuhr": return tr("الظهر", "Dhuhr")
        case "Asr": return tr("العصر", "Asr")
        case "Maghrib": return tr("المغرب", "Maghrib")
        default: return tr("العشاء", "Isha")
        }
    }
    static func posix(_ p: String, _ tz: TimeZone) -> DateFormatter {
        let f = DateFormatter(); f.timeZone = tz; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = p; return f
    }
    static func dayStr(_ tz: TimeZone, _ off: Int) -> String { posix("dd-MM-yyyy", tz).string(from: Date().addingTimeInterval(Double(off) * 86400)) }
    static func key(_ l: Loc.L, _ day: String) -> String { String(format: "pt_%.3f,%.3f_%@", l.lat, l.lon, day) }

    static func times(_ l: Loc.L, _ day: String) async -> [String: String]? {
        let d = UserDefaults.standard
        if let s = d.string(forKey: key(l, day)), let o = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: String] { return o }
        guard let url = URL(string: "https://api.aladhan.com/v1/timings/\(day)?latitude=\(l.lat)&longitude=\(l.lon)&method=\(l.method)"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dd = j["data"] as? [String: Any], let t = dd["timings"] as? [String: Any] else { return nil }
        var o: [String: String] = [:]
        for k in order { if let v = t[k] as? String { o[k] = String(v.prefix(5)) } }
        guard order.allSatisfy({ o[$0] != nil }) else { return nil }
        let tz = ((dd["meta"] as? [String: Any])?["timezone"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? l.tz
        o["_tz"] = tz
        guard let js = try? JSONSerialization.data(withJSONObject: o), let s = String(data: js, encoding: .utf8) else { return nil }
        for k in d.dictionaryRepresentation().keys where k.hasPrefix("pt_") { d.removeObject(forKey: k) }
        d.set(s, forKey: key(l, day))
        return o
    }

    struct Next { let key: String; let at: Date; let tz: TimeZone; let city: String }

    /// Next prayer, or nil when offline with nothing cached.
    static func next() async -> Next? {
        let l = await Loc.get()
        let ltz = TimeZone(identifier: l.tz) ?? WebFmt.riyadh
        let now = Date()
        let d0 = dayStr(ltz, 0)
        if let today = await times(l, d0) {
            let tz = TimeZone(identifier: today["_tz"] ?? l.tz) ?? ltz
            for k in order { if let hm = today[k], let t = posix("dd-MM-yyyy HH:mm", tz).date(from: d0 + " " + hm), t > now { return Next(key: k, at: t, tz: tz, city: l.city) } }
        }
        let d1 = dayStr(ltz, 1)
        if let tom = await times(l, d1), let hm = tom["Fajr"] {
            let tz = TimeZone(identifier: tom["_tz"] ?? l.tz) ?? ltz
            if let t = posix("dd-MM-yyyy HH:mm", tz).date(from: d1 + " " + hm) { return Next(key: "Fajr", at: t, tz: tz, city: l.city) }
        }
        return nil
    }
}

struct WebLogo: View {
    var body: some View {
        HStack(spacing: 10) {
            Text("▶").font(.system(size: 16, weight: .black)).foregroundColor(.accent)
                .frame(width: 40, height: 40).background(Color.headerBtn).cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(LinearGradient(colors: [Color.purpleTop, .accent], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 0) {
                    Text("SALIM").foregroundColor(.accent)
                    Text(" TV").foregroundColor(.white)
                }.font(.system(size: 18, weight: .heavy))
                Text("SMART TV EDITION").font(.system(size: 9)).tracking(1).foregroundColor(Color.secText)
            }
        }
    }
}

struct WebHeader: View {
    @EnvironmentObject var st: AppState
    var onSearch: () -> Void = {}
    @State var refreshing = false
    @State var wx: (Int, Int)? = nil
    var body: some View {
        HStack(spacing: 10) {
            WebLogo()
            Button { if let u = URL(string: "https://github.com/ahmedsalem00118-dot/salim-tv-ios/releases/latest/download/SalimTV.ipa") { UIApplication.shared.open(u) } } label: {
                Text(tr("تحديث", "Update")).font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                    .padding(.horizontal, 10).padding(.vertical, 6).background(Color.chip).clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.accent.opacity(0.25), lineWidth: 1))
            }.buttonStyle(.plain)
            Spacer(minLength: 4)
            if let w = wx {
                HStack(spacing: 6) {
                    Text(Weather.icon(w.1)).font(.system(size: 14))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(w.0)°").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                        Text(tr("الرياض", "Riyadh")).font(.system(size: 9)).foregroundColor(.gray)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 6).background(Color.chip).clipShape(Capsule())
                .overlay(Capsule().stroke(Color.accent.opacity(0.25), lineWidth: 1))
            }
            TimelineView(.periodic(from: Date(), by: 15)) { ctx in
                VStack(alignment: .trailing, spacing: 1) {
                    Text(WebFmt.f("h:mm a", ctx.date, ar: st.lang == "ar")).font(.system(size: 17, weight: .bold, design: .monospaced)).foregroundColor(.white)
                    Text(WebFmt.f("EEEE، d MMMM", ctx.date, ar: st.lang == "ar")).font(.system(size: 10)).foregroundColor(.gray).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            Button { st.refreshContent(); refreshing = true; Task { try? await Task.sleep(nanoseconds: 2_500_000_000); await MainActor.run { refreshing = false } } } label: {
                Text(refreshing ? tr("جاري التحديث...", "Refreshing...") : tr("تحديث المحتوى", "Refresh content")).font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                    .padding(.horizontal, 10).padding(.vertical, 6).background(Color.chip).clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.accent.opacity(0.25), lineWidth: 1))
            }.buttonStyle(.plain)
            Button(action: onSearch) { Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).foregroundColor(.white).padding(8) }.buttonStyle(.plain)
        }
        .task {
            while !Task.isCancelled {
                wx = await Weather.get()
                try? await Task.sleep(nanoseconds: 1_800_000_000_000)
            }
        }
    }
}

struct PrayerCard: View {
    @EnvironmentObject var st: AppState
    @State var next: Prayer.Next? = nil
    var body: some View {
        HStack(spacing: 12) {
            Text("🕌").font(.system(size: 22)).frame(width: 44, height: 44).background(Color.accent.opacity(0.2)).cornerRadius(14)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("الصلاة القادمة", "Next prayer")).font(.system(size: 11)).foregroundColor(.gray)
                Text(next.map { Prayer.name($0.key) } ?? "…").font(.system(size: 20, weight: .heavy)).foregroundColor(.white)
                Text(next.map { WebFmt.fIn($0.tz, "h:mm a", $0.at, ar: st.lang == "ar") } ?? "").font(.system(size: 11)).foregroundColor(.gray)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(tr("المتبقي", "Remaining")).font(.system(size: 11)).foregroundColor(.gray)
                TimelineView(.periodic(from: Date(), by: 1)) { ctx in
                    let left = next.map { max(0, Int($0.at.timeIntervalSince(ctx.date))) }
                    Text(left.map { String(format: "%02d:%02d:%02d", $0 / 3600, ($0 % 3600) / 60, $0 % 60) } ?? "--:--:--")
                        .font(.system(size: 22, weight: .bold, design: .monospaced)).foregroundColor(.white)
                }
                Text(next.map { $0.city.isEmpty ? tr("الرياض", "Riyadh") : $0.city } ?? tr("الرياض", "Riyadh")).font(.system(size: 10)).foregroundColor(.accent)
            }
        }
        .padding(14).background(Color.card).cornerRadius(20)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.2), lineWidth: 1))
        .task {
            while !Task.isCancelled {
                let n = await Prayer.next()
                next = n
                let wait = n.map { min(max($0.at.timeIntervalSinceNow, 1), 3600) + 1 } ?? 60
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
    }
}

struct RadioMiniCard: View {
    @EnvironmentObject var st: AppState
    @Binding var play: PlayRoute?
    let openRadio: () -> Void
    @State var list: [Station] = []
    @State var idx = 0
    var body: some View {
        HStack(spacing: 8) {
            Text("📻").font(.system(size: 20)).frame(width: 44, height: 44).background(Color.neonRed.opacity(0.2)).cornerRadius(14)
            Button(action: openRadio) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("الراديو", "Radio")).font(.system(size: 10)).foregroundColor(.gray)
                    Text(list.isEmpty ? "" : (st.lang == "ar" ? list[idx % list.count].ar : list[idx % list.count].en)).font(.system(size: 14, weight: .bold)).foregroundColor(.white).lineLimit(1)
                    Text(tr("اضغط لعرض كل الإذاعات", "Tap to see all stations")).font(.system(size: 10)).foregroundColor(.gray)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
            Button { if !list.isEmpty { idx = (idx - 1 + list.count) % list.count } } label: { Text("⏮").font(.system(size: 18)).padding(6) }.buttonStyle(.plain)
            Button {
                guard !list.isEmpty else { return }
                let s = list[idx % list.count]
                play = PlayRoute(queue: [PlayReq(url: s.url, title: st.lang == "ar" ? s.ar : s.en, key: "radio:" + s.id, live: true, icon: nil, audio: true)], index: 0)
            } label: {
                Text("▶").font(.system(size: 18)).foregroundColor(.white).frame(width: 44, height: 44)
                    .background(LinearGradient(colors: [Color(red: 1, green: 122/255, blue: 24/255), .neonRed], startPoint: .topLeading, endPoint: .bottomTrailing)).clipShape(Circle())
            }.buttonStyle(.plain)
            Button { if !list.isEmpty { idx = (idx + 1) % list.count } } label: { Text("⏭").font(.system(size: 18)).padding(6) }.buttonStyle(.plain)
        }
        .padding(12).background(Color.card).cornerRadius(20)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.2), lineWidth: 1))
        .onAppear {
            if list.isEmpty { let all = loadStations(); let q = all.filter { $0.cat == "quran" }; list = q.isEmpty ? all : q }
        }
    }
}
