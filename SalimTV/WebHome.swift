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

/// Prayer times (Umm al-Qura, Riyadh) from Aladhan: one request per day, cached.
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
    static func posix(_ p: String) -> DateFormatter {
        let f = DateFormatter(); f.timeZone = WebFmt.riyadh; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = p; return f
    }
    static func dayStr(_ off: Int) -> String { posix("dd-MM-yyyy").string(from: Date().addingTimeInterval(Double(off) * 86400)) }

    static func times(_ day: String) async -> [String: String]? {
        let d = UserDefaults.standard
        if let s = d.string(forKey: "pt_" + day), let o = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: String] { return o }
        guard let url = URL(string: "https://api.aladhan.com/v1/timings/\(day)?latitude=24.7136&longitude=46.6753&method=4"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dd = j["data"] as? [String: Any], let t = dd["timings"] as? [String: Any] else { return nil }
        var o: [String: String] = [:]
        for k in order { if let v = t[k] as? String { o[k] = String(v.prefix(5)) } }
        guard o.count == 5, let js = try? JSONSerialization.data(withJSONObject: o), let s = String(data: js, encoding: .utf8) else { return nil }
        for k in d.dictionaryRepresentation().keys where k.hasPrefix("pt_") { d.removeObject(forKey: k) }
        d.set(s, forKey: "pt_" + day)
        return o
    }

    static func next() async -> (String, Date)? {
        let now = Date()
        let d0 = dayStr(0)
        if let today = await times(d0) {
            for k in order { if let hm = today[k], let t = posix("dd-MM-yyyy HH:mm").date(from: d0 + " " + hm), t > now { return (k, t) } }
        }
        let d1 = dayStr(1)
        if let tom = await times(d1), let hm = tom["Fajr"], let t = posix("dd-MM-yyyy HH:mm").date(from: d1 + " " + hm) { return ("Fajr", t) }
        return nil
    }
}

struct WebLogo: View {
    var body: some View {
        HStack(spacing: 10) {
            Text("▶").font(.system(size: 16, weight: .black)).foregroundColor(.accent)
                .frame(width: 40, height: 40).background(Color(red: 16/255, green: 19/255, blue: 43/255)).cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(LinearGradient(colors: [Color(red: 139/255, green: 92/255, blue: 246/255), .accent], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 0) {
                    Text("SALIM").foregroundColor(.accent)
                    Text(" TV").foregroundColor(.white)
                }.font(.system(size: 18, weight: .heavy))
                Text("SMART TV EDITION").font(.system(size: 9)).tracking(1).foregroundColor(Color(red: 139/255, green: 146/255, blue: 165/255))
            }
        }
    }
}

struct WebHeader: View {
    @EnvironmentObject var st: AppState
    @State var wx: (Int, Int)? = nil
    var body: some View {
        HStack(spacing: 10) {
            WebLogo()
            Spacer(minLength: 4)
            if let w = wx {
                HStack(spacing: 6) {
                    Text(Weather.icon(w.1)).font(.system(size: 14))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(w.0)°").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                        Text(tr("الرياض", "Riyadh")).font(.system(size: 9)).foregroundColor(.gray)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 6).background(Color(red: 11/255, green: 18/255, blue: 38/255)).clipShape(Capsule())
                .overlay(Capsule().stroke(Color.accent.opacity(0.25), lineWidth: 1))
            }
            TimelineView(.periodic(from: Date(), by: 15)) { ctx in
                VStack(alignment: .trailing, spacing: 1) {
                    Text(WebFmt.f("h:mm a", ctx.date, ar: st.lang == "ar")).font(.system(size: 17, weight: .bold, design: .monospaced)).foregroundColor(.white)
                    Text(WebFmt.f("EEEE، d MMMM", ctx.date, ar: st.lang == "ar")).font(.system(size: 10)).foregroundColor(.gray).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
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
    @State var next: (String, Date)? = nil
    var body: some View {
        HStack(spacing: 12) {
            Text("🕌").font(.system(size: 22)).frame(width: 44, height: 44).background(Color.accent.opacity(0.2)).cornerRadius(14)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("الصلاة القادمة", "Next prayer")).font(.system(size: 11)).foregroundColor(.gray)
                Text(next.map { Prayer.name($0.0) } ?? "…").font(.system(size: 20, weight: .heavy)).foregroundColor(.white)
                Text(next.map { WebFmt.f("h:mm a", $0.1, ar: st.lang == "ar") } ?? "").font(.system(size: 11)).foregroundColor(.gray)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(tr("المتبقي", "Remaining")).font(.system(size: 11)).foregroundColor(.gray)
                TimelineView(.periodic(from: Date(), by: 1)) { ctx in
                    let left = next.map { max(0, Int($0.1.timeIntervalSince(ctx.date))) }
                    Text(left.map { String(format: "%02d:%02d:%02d", $0 / 3600, ($0 % 3600) / 60, $0 % 60) } ?? "--:--:--")
                        .font(.system(size: 22, weight: .bold, design: .monospaced)).foregroundColor(.white)
                }
                Text(tr("الرياض", "Riyadh")).font(.system(size: 10)).foregroundColor(.accent)
            }
        }
        .padding(14).background(Color(red: 20/255, green: 23/255, blue: 42/255)).cornerRadius(20)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.2), lineWidth: 1))
        .task {
            while !Task.isCancelled {
                let n = await Prayer.next()
                next = n
                let wait = n.map { min(max($0.1.timeIntervalSinceNow, 1), 3600) + 1 } ?? 60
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
        .padding(12).background(Color(red: 20/255, green: 23/255, blue: 42/255)).cornerRadius(20)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.2), lineWidth: 1))
        .onAppear {
            if list.isEmpty { let all = loadStations(); let q = all.filter { $0.cat == "quran" }; list = q.isEmpty ? all : q }
        }
    }
}
