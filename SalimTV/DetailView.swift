import SwiftUI

struct DetailView: View {
    @EnvironmentObject var st: AppState
    let item: Item
    @Binding var play: PlayRoute?
    @Environment(\.presentationMode) var pm
    @State var plot = ""
    @State var ext = ""
    @State var seasons: [Int: [Episode]] = [:]
    @State var season = 1
    @State var err: String? = nil

    var flat: [Episode] { seasons.keys.sorted().flatMap { seasons[$0] ?? [] } }

    func start(_ reqs: [PlayReq], _ idx: Int) {
        pm.wrappedValue.dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { play = PlayRoute(queue: reqs, index: idx) }
    }

    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Spacer(); Button(tr("إغلاق", "Close")) { pm.wrappedValue.dismiss() }.foregroundColor(.accent) }
                    Poster(item: item).frame(width: 150)
                    Text(item.name).font(.title2.bold()).foregroundColor(.white)
                    if !item.extra.isEmpty && item.kind != "live" { Text("⭐ " + item.extra).foregroundColor(.orange) }
                    Button { st.toggleFav(item) } label: { Text(st.isFav(item) ? "★ " + tr("في المفضلة", "In favorites") : "☆ " + tr("أضف للمفضلة", "Add to favorites")).foregroundColor(.orange) }
                    if !plot.isEmpty { Text(plot).foregroundColor(.gray).font(.callout) }
                    if let e = err { Text(e).foregroundColor(.neonRed) }
                    if item.kind == "vod", let api = st.api {
                        let key = "vod:" + item.id
                        let saved = st.resume.first { $0.req.key == key }
                        Button {
                            var r = PlayReq(url: api.movieUrl(item.id, ext.isEmpty ? item.ext : ext), title: item.name, key: key, live: false, icon: item.icon)
                            if let s = saved { r.startSec = s.pos }
                            start([r], 0)
                        } label: {
                            Text(saved != nil ? "▶ " + tr("كمل من \(fmtTime(saved!.pos))", "Resume from \(fmtTime(saved!.pos))") : "▶ " + tr("تشغيل", "Play"))
                                .font(.headline).foregroundColor(.black).frame(maxWidth: .infinity).padding(12).background(Color.accent).cornerRadius(12)
                        }
                    }
                    if item.kind == "series" {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack { ForEach(seasons.keys.sorted(), id: \.self) { s in ChipView(text: tr("الموسم \(s)", "Season \(s)"), selected: s == season) { season = s } } }
                        }
                        ForEach(seasons[season] ?? []) { e in
                            Button {
                                guard let api = st.api else { return }
                                let all = flat
                                let reqs = all.map { x in PlayReq(url: api.episodeUrl(x.id, x.ext), title: "\(item.name) S\(x.season)E\(x.num)", key: "ep:" + x.id, live: false, icon: item.icon) }
                                var idx = all.firstIndex(where: { $0.id == e.id }) ?? 0
                                idx = max(0, idx)
                                var q = reqs
                                if let sv = st.resume.first(where: { $0.req.key == "ep:" + e.id }) { q[idx].startSec = sv.pos }
                                start(q, idx)
                            } label: {
                                HStack { Text("\(e.num)").foregroundColor(.accent).frame(width: 30); Text(e.title.isEmpty ? tr("الحلقة \(e.num)", "Episode \(e.num)") : e.title).foregroundColor(.white).lineLimit(2); Spacer(); Text("▶").foregroundColor(.accent) }
                                    .padding(10).background(Color.card).cornerRadius(10)
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(16)
            }
        }
        .task {
            guard let api = st.api else { return }
            if item.kind == "vod" { let r = await api.vodPlot(item.id); plot = r.0; ext = r.1 }
            else if item.kind == "series" {
                do { let d = try await api.seriesInfo(item.id); plot = d.plot; seasons = d.seasons; season = d.seasons.keys.sorted().first ?? 1 }
                catch { err = error.localizedDescription }
            }
        }
    }
}
