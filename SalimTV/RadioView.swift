import SwiftUI

func loadStations() -> [Station] {
    guard let url = Bundle.main.url(forResource: "radio", withExtension: "json"), let data = try? Data(contentsOf: url),
          let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
    return arr.compactMap { o in
        guard let id = o["id"] as? String, let u = o["url"] as? String else { return nil }
        let ar = o["ar"] as? String ?? ""
        return Station(id: id, ar: ar, en: (o["en"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? ar, cat: o["cat"] as? String ?? "", url: u)
    }
}

func radioCatName(_ c: String) -> String {
    switch c { case "all": return tr("الكل", "All"); case "quran": return tr("القرآن الكريم", "Quran"); case "egypt": return tr("مصر", "Egypt"); case "saudi": return tr("السعودية", "Saudi Arabia"); default: return c }
}

struct RadioView: View {
    @EnvironmentObject var st: AppState
    @Binding var play: PlayRoute?
    @State var all: [Station] = []
    @State var cat = "all"
    @State var q = ""
    @State var showOrder = false
    var baseCats: [String] { var s: [String] = []; for x in all where !s.contains(x.cat) { s.append(x.cat) }; return s }
    var cats: [String] { ["all"] + st.applyOrder("cats:radio", baseCats) { $0 } }
    var shown: [Station] {
        all.filter { cat == "all" || $0.cat == cat }.filter { q.isEmpty || normSearch($0.ar).contains(normSearch(q)) || normSearch($0.en).contains(normSearch(q)) }
    }
    func item(_ s: Station) -> Item { Item(kind: "radio", id: s.id, name: st.lang == "ar" ? s.ar : s.en, icon: nil, ext: s.url) }
    var body: some View {
        NavigationView {
            ZStack {
                Color.bg.ignoresSafeArea()
                VStack(spacing: 8) {
                    SearchField(text: $q, placeholder: tr("ابحث في الراديو", "Search radio"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) { ForEach(cats, id: \.self) { c in ChipView(text: radioCatName(c), selected: c == cat, accent: Color(red: 192/255, green: 57/255, blue: 43/255)) { cat = c } } }.padding(.horizontal, 12)
                    }
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(shown) { s in
                                let it = item(s)
                                HStack {
                                    Button { play = PlayRoute(queue: [PlayReq(url: s.url, title: it.name, key: "radio:" + s.id, live: true, icon: nil, audio: true)], index: 0) } label: {
                                        HStack { Text("📻").font(.title2); Text(it.name).foregroundColor(.white).lineLimit(2); Spacer() }
                                    }.buttonStyle(.plain)
                                    Button { st.toggleFav(it) } label: { Text(st.isFav(it) ? "★" : "☆").font(.title2).foregroundColor(.orange) }
                                }.padding(10).background(Color.card).cornerRadius(12)
                            }
                        }.padding(12)
                    }
                }
            }
            .navigationBarTitle(Text(tr("راديو", "Radio")), displayMode: .inline)
            .navigationBarItems(trailing: Button { showOrder = true } label: { Image(systemName: "arrow.up.arrow.down") })
            .sheet(isPresented: $showOrder) { OrderSheet(key: "cats:radio", entries: baseCats.map { ($0, radioCatName($0)) }) }
        }
        .navigationViewStyle(.stack)
        .onAppear { if all.isEmpty { all = loadStations() } }
    }
}
