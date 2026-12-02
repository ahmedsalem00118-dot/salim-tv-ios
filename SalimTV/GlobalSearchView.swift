import SwiftUI

/// 1.17: whole-app text search (live, movies, series, radio) opened from the home magnifier.
struct GlobalSearchView: View {
    @EnvironmentObject var st: AppState
    @Environment(\.presentationMode) var pm
    @Binding var play: PlayRoute?
    @ObservedObject var liveIx = SectionIndexes.shared.get("live")
    @ObservedObject var vodIx = SectionIndexes.shared.get("vod")
    @ObservedObject var serIx = SectionIndexes.shared.get("series")
    @State var q = ""
    @State var shownQ = ""
    @State var limit = 120
    var loading: Bool { liveIx.items.isEmpty || vodIx.items.isEmpty || serIx.items.isEmpty }
    var results: [Item] {
        if shownQ.isEmpty { return [] }
        var out: [Item] = []
        out += liveIx.search(shownQ).filter { !st.itemHidden($0) }
        out += vodIx.search(shownQ).filter { !st.itemHidden($0) }
        out += serIx.search(shownQ).filter { !st.itemHidden($0) }
        let words = normSearch(shownQ).split(separator: " ").map(String.init)
        for s in loadStations() {
            let n = normSearch(s.ar + " " + s.en)
            if !words.isEmpty && words.allSatisfy({ n.contains($0) }) {
                out.append(Item(kind: "radio", id: s.id, name: st.lang == "ar" ? s.ar : s.en, icon: nil, ext: s.url))
            }
        }
        return out
    }
    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            VStack(spacing: 8) {
                HStack {
                    SearchField(text: $q, placeholder: tr("ابحث في كل التطبيق", "Search the whole app"))
                    Button(tr("إغلاق", "Close")) { pm.wrappedValue.dismiss() }.foregroundColor(.accent).padding(.trailing, 12)
                }.padding(.top, 10)
                if shownQ.isEmpty {
                    Spacer()
                    Text(tr("اكتب اسم قناة أو فيلم أو مسلسل أو إذاعة", "Type a channel, movie, series or station")).foregroundColor(.gray)
                    Spacer()
                } else {
                    let res = results
                    if res.isEmpty {
                        Spacer()
                        Text(loading ? tr("جاري تحميل الأقسام للبحث...", "Loading sections for search...") : tr("لا توجد نتائج", "No results")).foregroundColor(.white)
                        Spacer()
                    } else {
                        ItemsGrid(items: Array(res.prefix(limit)), kind: "all", play: $play)
                        if res.count > limit { Button(tr("عرض المزيد (\(res.count - limit))", "Show more (\(res.count - limit))")) { limit += 120 }.foregroundColor(.accent).padding(.bottom, 6) }
                    }
                }
            }
        }
        .onAppear { if let api = st.api { liveIx.start(api: api); vodIx.start(api: api); serIx.start(api: api) } }
        .onChange(of: q) { v in
            limit = 120
            let t = v
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { if q == t { shownQ = t.trimmingCharacters(in: .whitespaces) } }
        }
    }
}
