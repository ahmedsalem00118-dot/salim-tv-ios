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
    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack { NeonLogo(size: 28); Spacer() }
                    if let a = st.acct { SubscriptionCard(a: a) }
                    let tiles: [(String, String, String, Color, Int, String)] = [
                        ("📺", tr("مباشر", "Live TV"), "live", Color(red: 29/255, green: 111/255, blue: 224/255), 1, "sec:live"),
                        ("🎬", tr("أفلام", "Movies"), "vod", Color(red: 217/255, green: 142/255, blue: 11/255), 2, "sec:vod"),
                        ("🗂", tr("مسلسلات", "Series"), "series", Color(red: 139/255, green: 63/255, blue: 224/255), 3, "sec:series"),
                        ("📻", tr("راديو", "Radio & Quran"), "radio", Color(red: 192/255, green: 57/255, blue: 43/255), 4, "sec:radio")]
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(tiles.filter { !st.hidden($0.5) }, id: \.2) { t in
                            Button { goTab(t.4) } label: {
                                VStack(spacing: 6) { Text(t.0).font(.system(size: 34)); Text(t.1).font(.headline).foregroundColor(.white) }
                                    .frame(maxWidth: .infinity).padding(.vertical, 22)
                                    .background(t.3.opacity(0.35)).cornerRadius(18)
                                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(t.3, lineWidth: 1.5))
                            }.buttonStyle(.plain)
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
