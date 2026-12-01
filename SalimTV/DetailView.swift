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
    @State var askResume: (reqs: [PlayReq], idx: Int, pos: Double)? = nil
    @Environment(\.horizontalSizeClass) var hSize
    @Environment(\.verticalSizeClass) var vSize
    var epCols: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 8), count: vSize == .compact ? 5 : (hSize == .compact ? 3 : 5)) }

    var flat: [Episode] { seasons.keys.sorted().flatMap { seasons[$0] ?? [] } }

    /// Same behavior as Android: when a saved position exists, ask before resuming.
    func askOrStart(_ reqs: [PlayReq], _ idx: Int) {
        let pos = reqs[idx].startSec
        if pos > 5 { askResume = (reqs, idx, pos) } else { start(reqs, idx) }
    }

    func start(_ reqs: [PlayReq], _ idx: Int) {
        pm.wrappedValue.dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { play = PlayRoute(queue: reqs, index: idx) }
    }

    func playEp(_ idx: Int, _ all: [Episode]) {
        guard let api = st.api, idx >= 0, idx < all.count else { return }
        var q = all.map { x in PlayReq(url: api.episodeUrl(x.id, x.ext), title: "\(item.name) S\(x.season)E\(x.num)", key: "ep:" + x.id, live: false, icon: item.icon) }
        let sv = st.resumePos("ep:" + all[idx].id)
        if sv > 0 { q[idx].startSec = sv }
        askOrStart(q, idx)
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
                            askOrStart([r], 0)
                        } label: {
                            Text(saved != nil ? "▶ " + tr("كمل من \(fmtTime(saved!.pos))", "Resume from \(fmtTime(saved!.pos))") : "▶ " + tr("تشغيل", "Play"))
                                .font(.headline).foregroundColor(.white).frame(maxWidth: .infinity).padding(12).purple3D(12)
                        }
                    }
                    if item.kind == "series" {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack { ForEach(seasons.keys.sorted(), id: \.self) { s in ChipView(text: tr("الموسم \(s)", "Season \(s)"), selected: s == season) { season = s } } }
                        }
                        let all = flat
                        let lastIdx = all.lastIndex { st.isWatched("ep:" + $0.id) || st.resumePos("ep:" + $0.id) > 0 } ?? -1
                        let inProg = lastIdx >= 0 && st.resumePos("ep:" + all[lastIdx].id) > 0
                        let contIdx = lastIdx < 0 ? -1 : (inProg ? lastIdx : min(lastIdx + 1, all.count - 1))
                        if contIdx >= 0 {
                            Button { playEp(contIdx, all) } label: {
                                Text("▶ " + tr("متابعة مشاهدة", "Continue watching"))
                                    .font(.headline).foregroundColor(.white).frame(maxWidth: .infinity).padding(12).purple3D(12)
                            }
                        }
                        ScrollViewReader { proxy in
                            LazyVGrid(columns: epCols, spacing: 8) {
                                ForEach(seasons[season] ?? []) { e in
                                    let gi = all.firstIndex(where: { $0.id == e.id }) ?? -1
                                    let done = st.isWatched("ep:" + e.id) || (lastIdx >= 0 && gi >= 0 && gi < lastIdx)
                                    let label = tr("حلقة ", "Episode ") + "\(e.num)" + ((e.title.isEmpty || e.title == tr("حلقة ", "Episode ") + "\(e.num)") ? "" : " - " + e.title)
                                    Button { playEp(gi, all) } label: {
                                        ZStack(alignment: .topTrailing) {
                                            Text(label).font(.system(size: 12, weight: .bold)).foregroundColor(.white).lineLimit(2).multilineTextAlignment(.center)
                                                .frame(maxWidth: .infinity, minHeight: 64).padding(.horizontal, 6)
                                                .background(gi == contIdx ? Color.accent.opacity(0.55) : Color.card).cornerRadius(12)
                                                .opacity(done ? 0.6 : 1)
                                            if done { Text("✓").font(.system(size: 12, weight: .bold)).foregroundColor(.green).padding(5) }
                                        }
                                    }.buttonStyle(.plain).id(e.id)
                                }
                            }
                            .onAppear { if contIdx >= 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { proxy.scrollTo(all[contIdx].id, anchor: .center) } } }
                        }
                    }
                }.padding(16)
            }
        }
        .alert(isPresented: Binding(get: { askResume != nil }, set: { if !$0 { askResume = nil } })) {
            let a = askResume
            return Alert(title: Text(tr("كنت واقف عند \(fmtTime(a?.pos ?? 0))", "You stopped at \(fmtTime(a?.pos ?? 0))")),
                primaryButton: .default(Text(tr("تابع المشاهدة", "Resume"))) { if let a = a { start(a.reqs, a.idx) } },
                secondaryButton: .default(Text(tr("شاهد من البداية", "Start over"))) { if var a = a { a.reqs[a.idx].startSec = 0; start(a.reqs, a.idx) } })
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
