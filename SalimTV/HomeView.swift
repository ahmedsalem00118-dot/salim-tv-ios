import SwiftUI

struct SubscriptionCard: View {
    let a: AccountInfo
    var body: some View {
        let now = Date().timeIntervalSince1970
        let expired = (a.exp != nil && a.exp! < now) || a.status.lowercased() == "expired"
        let days: Int? = a.exp.map { Int(floor(($0 - now) / 86400)) }
        let col: Color = expired ? .neonRed : ((days ?? 99) <= 7 ? .orange : .neonGreen)
        let text: String = {
            if expired { return tr("انتهى الاشتراك", "Subscription expired") }
            guard let e = a.exp, let d = days else { return tr("الاشتراك: بدون تاريخ انتهاء", "Subscription: no expiry date") }
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
            return tr("ينتهي: \(f.string(from: Date(timeIntervalSince1970: e)))  ·  المتبقي: \(d) يوم", "Expires: \(f.string(from: Date(timeIntervalSince1970: e)))  ·  \(d) days left")
        }()
        return VStack(alignment: .leading, spacing: 4) {
            HStack { Circle().fill(col).frame(width: 10, height: 10); Text(text).font(.system(size: 15, weight: .semibold)).foregroundColor(.white) }
            HStack(spacing: 12) {
                if !a.status.isEmpty { Text(a.status).font(.footnote).foregroundColor(.gray) }
                if let m = a.maxConn, m > 0 { Text(tr("الاتصالات: ", "Connections: ") + "\(a.active ?? 0)/\(m)").font(.footnote).foregroundColor(.gray) }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.card).cornerRadius(14)
    }
}

struct HomeView: View {
    @EnvironmentObject var st: AppState
    @Binding var play: PlayRoute?
    let goTab: (Int) -> Void
    @State var showAdvisor = false
    @ObservedObject var liveIx = SectionIndexes.shared.get("live")
    @ObservedObject var vodIx = SectionIndexes.shared.get("vod")
    @ObservedObject var serIx = SectionIndexes.shared.get("series")
    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    WebHeader()
                    .onAppear { if let api = st.api { liveIx.start(api: api); vodIx.start(api: api); serIx.start(api: api) } }
                    RadioMiniCard(play: $play) { goTab(4) }
                    PrayerCard()
                    let tiles: [(String, String, String, Color, Int, String)] = [
                        ("📺", tr("مباشر", "Live TV"), "live", Color.card, 1, "sec:live"),
                        ("🎬", tr("أفلام", "Movies"), "vod", Color.card, 2, "sec:vod"),
                        ("🗂", tr("مسلسلات", "Series"), "series", Color.card, 3, "sec:series"),
                        ("📻", tr("راديو", "Radio & Quran"), "radio", Color.card, 4, "sec:radio")]
                    LazyVGrid(columns: UIDevice.current.userInterfaceIdiom == .pad ? [GridItem(.flexible()), GridItem(.flexible())] : [GridItem(.flexible())], spacing: 12) {
                        ForEach(tiles.filter { !st.hidden($0.5) }, id: \.2) { t in
                            Button { goTab(t.4) } label: {
                                let n: Int = t.2 == "live" ? liveIx.items.count : t.2 == "vod" ? vodIx.items.count : t.2 == "series" ? serIx.items.count : 0
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(t.0).font(.system(size: 22)).frame(width: 44, height: 44).background(Color.white.opacity(0.2)).cornerRadius(12)
                                        Spacer()
                                        if t.2 == "radio" { Text("\(loadStations().count) Stations").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundColor(.accent).padding(.horizontal, 9).padding(.vertical, 5).background(Color.black.opacity(0.6)).clipShape(Capsule()) }
                                        else if n > 0 { Text(fmtNum(n)).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundColor(.accent).padding(.horizontal, 9).padding(.vertical, 5).background(Color.black.opacity(0.6)).clipShape(Capsule()) }
                                    }
                                    Text(t.1).font(.system(size: 22, weight: .heavy)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7)
                                }
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                                    .background(LinearGradient(colors: [t.3.opacity(0.35), t.3.opacity(0.9)], startPoint: .topLeading, endPoint: .bottomTrailing)).cornerRadius(20)
                                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(t.3, lineWidth: 1.5))
                            }.buttonStyle(.plain)
                        }
                    }
                    Button { showAdvisor = true } label: {
                        HStack(spacing: 12) {
                            Text("🎙").font(.system(size: 22)).frame(width: 44, height: 44).background(Color.white.opacity(0.2)).cornerRadius(12)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tr("المستشار الذكي", "Smart advisor")).font(.system(size: 20, weight: .heavy)).foregroundColor(.white)
                                Text(tr("اسأل عن فيلم أو مسلسل حتى لو الاسم مش مظبوط", "Ask for a movie or series, typos OK")).font(.caption).foregroundColor(.secText)
                            }
                            Spacer()
                            Text("‹").font(.system(size: 22, weight: .bold)).foregroundColor(.accent)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                        .background(LinearGradient(colors: [Color.accent.opacity(0.30), Color.card], startPoint: .topLeading, endPoint: .bottomTrailing)).cornerRadius(20)
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.accent, lineWidth: 1.5))
                    }.buttonStyle(.plain)
                    .sheet(isPresented: $showAdvisor) { AdvisorView(play: $play).environmentObject(st) }
                    HStack(alignment: .center, spacing: 12) {
                        if let a = st.acct { SubscriptionCard(a: a) }
                        Button { st.showAccounts = true } label: {
                            VStack(spacing: 3) {
                                Text("+").font(.system(size: 24)).foregroundColor(.white).frame(width: 48, height: 48).background(Color.headerBtn).clipShape(Circle())
                                    .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 1))
                                Text(tr("حسابات", "ADD")).font(.system(size: 10, weight: .bold)).foregroundColor(.gray)
                            }
                        }.buttonStyle(.plain)
                    }
                    let cont = st.resume
                    Text(tr("متابعة المشاهدة", "Continue watching")).font(.headline).foregroundColor(.white)
                    if cont.isEmpty {
                        Text(tr("ابدأ المشاهدة واللي بتكمّله هيظهر هنا", "Start watching and what you're continuing will show up here")).font(.caption).foregroundColor(.gray)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) { ForEach(cont, id: \.req.key) { r in
                                Button { var q = r.req; q.startSec = r.pos; play = PlayRoute(queue: [q], index: 0) } label: {
                                    Poster(item: Item(kind: "resume", id: r.req.key, name: r.req.title, icon: r.req.icon))
                                }.buttonStyle(.plain).frame(width: 110)
                            } }
                        }
                    }
                    let favs = st.favs.filter { !st.itemHidden($0) }
                    if !favs.isEmpty {
                        Text(tr("المفضلة", "Favorites")).font(.headline).foregroundColor(.white)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) { ForEach(favs, id: \.uid) { f in ItemLink(item: f, play: $play).frame(width: 110) } }
                        }
                    }
                }.padding(14)
            }
        }
    }
}

/// Tapping an item opens its detail page, or plays directly (live, radio).
struct ItemLink: View {
    @EnvironmentObject var st: AppState
    let item: Item
    @Binding var play: PlayRoute?
    @State var showDetail = false
    var body: some View {
        Button {
            if item.kind == "live", let api = st.api {
                play = PlayRoute(queue: [PlayReq(url: api.liveUrl(item.id), title: item.name, key: "live:" + item.id, live: true, icon: item.icon)], index: 0)
            } else if item.kind == "radio" {
                play = PlayRoute(queue: [PlayReq(url: item.ext, title: item.name, key: "radio:" + item.id, live: true, icon: nil, audio: true)], index: 0)
            } else { showDetail = true }
        } label: { Poster(item: item) }.buttonStyle(.plain)
        .sheet(isPresented: $showDetail) { DetailView(item: item, play: $play) }
    }
}
