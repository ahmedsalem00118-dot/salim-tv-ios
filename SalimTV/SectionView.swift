import SwiftUI

/// Disk + memory index of one section, used by search.
final class SectionIndex: ObservableObject {
    @Published var items: [Item] = []
    @Published var norm: [String] = []
    @Published var loading = false
    @Published var progress = ""
    @Published var error: String? = nil
    private let kind: String
    private var started = false
    init(kind: String) { self.kind = kind }

    private func file(_ api: Api) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("idx_\(kind)_\(abs((api.server + api.user).hashValue)).json")
    }
    private struct Disk: Codable { var ts: Double; var items: [Item] }

    func start(api: Api) {
        if started { return }; started = true
        Task {
            var fresh = false
            if let data = try? Data(contentsOf: file(api)), let d = try? JSONDecoder().decode(Disk.self, from: data) {
                await apply(d.items)
                fresh = Date().timeIntervalSince1970 - d.ts < 86400
            }
            if fresh { return }
            await MainActor.run { loading = true }
            let cats = (try? await api.categories(kind)) ?? []
            var acc: [Item] = []
            var done = 0
            for chunk in stride(from: 0, to: cats.count, by: 6).map({ Array(cats[$0..<min($0 + 6, cats.count)]) }) {
                await withTaskGroup(of: [Item].self) { g in
                    for c in chunk { g.addTask { (try? await api.items(self.kind, cat: c.id)) ?? [] } }
                    for await part in g { acc.append(contentsOf: part) }
                }
                done += chunk.count
                let p = "\(done)/\(cats.count)"
                await MainActor.run { progress = p }
                if items.isEmpty && !acc.isEmpty { await apply(acc) }
            }
            if acc.isEmpty { acc = (try? await api.items(kind, cat: nil)) ?? [] }
            if acc.isEmpty { await MainActor.run { error = "empty"; loading = false }; return }
            var seen = Set<String>(); acc = acc.filter { seen.insert($0.id).inserted }
            await apply(acc)
            if let data = try? JSONEncoder().encode(Disk(ts: Date().timeIntervalSince1970, items: acc)) { try? data.write(to: file(api)) }
            await MainActor.run { loading = false }
        }
    }
    private func apply(_ list: [Item]) async {
        let n = await Task.detached(priority: .userInitiated) { list.map { normSearch($0.name) } }.value
        await MainActor.run { items = list; norm = n }
    }
    func search(_ q: String) -> [Item] {
        let words = normSearch(q).split(separator: " ").map(String.init)
        if words.isEmpty { return [] }
        var all: [Item] = []
        for (i, n) in norm.enumerated() where words.allSatisfy({ n.contains($0) }) { all.append(items[i]) }
        if !all.isEmpty { return arabicFirst(all) }
        let w2 = words.filter { $0.count > 1 }
        let scored: [(Int, Int)] = norm.enumerated().map { (e: (offset: Int, element: String)) -> (Int, Int) in (e.offset, w2.filter { w in e.element.contains(w) }.count) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        return scored.map { items[$0.0] }
    }
}

struct SectionView: View {
    @EnvironmentObject var st: AppState
    let kind: String
    @Binding var play: PlayRoute?
    @StateObject var index: SectionIndex
    @State var cats: [Category] = []
    @State var sel: String? = nil
    @State var list: [Item] = []
    @State var loadingCat = false
    @State var err: String? = nil
    @State var q = ""
    @State var shownQ = ""
    @State var limit = 100
    @State var showOrder = false

    init(kind: String, play: Binding<PlayRoute?>) {
        self.kind = kind; self._play = play; self._index = StateObject(wrappedValue: SectionIndex(kind: kind))
    }

    var visibleCats: [Category] {
        let base = arabicFirstCats(cats.filter { !st.hidden("cat:\(kind):\($0.id)") })
        return st.applyOrder("cats:\(kind)", base) { $0.id }
    }
    func arabicFirstCats(_ c: [Category]) -> [Category] { c.filter { isArabicName($0.name) } + c.filter { !isArabicName($0.name) } }

    var favList: [Item] { st.favs.filter { $0.kind == kind && !st.itemHidden($0) } }
    var contList: [Resume] {
        let p = kind == "vod" ? "vod:" : kind == "series" ? "ep:" : "live:"
        return st.resume.filter { $0.req.key.hasPrefix(p) }
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color.bg.ignoresSafeArea()
                VStack(spacing: 8) {
                    SearchField(text: $q, placeholder: tr("ابحث في هذا القسم", "Search this section"))
                    if !shownQ.isEmpty { searchResults } else { browse }
                }
            }
            .navigationBarTitle(Text(title), displayMode: .inline)
            .navigationBarItems(trailing: Button { showOrder = true } label: { Image(systemName: "arrow.up.arrow.down") })
            .sheet(isPresented: $showOrder) { OrderSheet(key: "cats:\(kind)", entries: arabicFirstCats(cats).map { ($0.id, $0.name) }) }
        }
        .navigationViewStyle(.stack)
        .task { if let api = st.api { index.start(api: api); await loadCats(api) } }
        .onChange(of: q) { v in
            limit = 100
            let t = v
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { if q == t { shownQ = t.trimmingCharacters(in: .whitespaces); if shownQ.isEmpty { shownQ = "" } } }
        }
    }

    var title: String { kind == "live" ? tr("مباشر", "Live") : kind == "vod" ? tr("أفلام", "Movies") : tr("مسلسلات", "Series") }

    var searchResults: some View {
        let res = index.search(shownQ).filter { !st.itemHidden($0) }
        return VStack(spacing: 6) {
            if index.loading { Text(tr("جاري تحديث القائمة... ", "Updating list... ") + index.progress).font(.caption).foregroundColor(.gray) }
            if index.items.isEmpty && index.error == nil { Spacer(); Text(tr("جاري تحميل القسم للبحث...", "Loading section for search...") + " " + index.progress).foregroundColor(.white); Spacer() }
            else if let e = index.error, index.items.isEmpty { Spacer(); Text(tr("تعذر تحميل القسم", "Could not load section") + " (\(e))").foregroundColor(.white); Spacer() }
            else if res.isEmpty { Spacer(); Text(tr("لا توجد نتائج", "No results") + " (\(index.items.count))").foregroundColor(.white); Spacer() }
            else {
                ItemsGrid(items: Array(res.prefix(limit)), kind: kind, play: $play)
                if res.count > limit { Button(tr("عرض المزيد (\(res.count - limit))", "Show more (\(res.count - limit))")) { limit += 100 }.foregroundColor(.accent).padding(.bottom, 6) }
            }
        }
    }

    var browse: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ChipView(text: "★ " + tr("المفضلة", "Favorites") + " (\(favList.count))", selected: sel == "__fav", accent: .orange) { sel = "__fav" }
                    if kind != "live" { ChipView(text: "▶ " + tr("متابعة المشاهدة", "Continue") + " (\(contList.count))", selected: sel == "__cont", accent: .blue) { sel = "__cont" } }
                    ForEach(visibleCats) { c in
                        ChipView(text: (st.isLocked("cat:\(kind):\(c.id)") ? "🔒 " : "") + c.name, selected: sel == c.id) { sel = c.id; Task { await loadItems(c.id) } }
                    }
                }.padding(.horizontal, 12)
            }
            if let s = sel, s != "__fav", s != "__cont", st.pinSet {
                let k = "cat:\(kind):\(s)"
                Button(st.isLocked(k) ? tr("🔓 إظهار التصنيف", "🔓 Unhide category") : tr("🔒 إخفاء التصنيف", "🔒 Hide category")) { if st.unlocked { st.toggleLock(k) } }
                    .font(.footnote).foregroundColor(st.unlocked ? .accent : .gray)
            }
            content
        }
    }

    @ViewBuilder var content: some View {
        if sel == "__fav" {
            if favList.isEmpty { Spacer(); Text(tr("لا توجد مفضلة بعد", "No favorites yet")).foregroundColor(.white); Spacer() }
            else { ItemsGrid(items: favList, kind: kind, play: $play) }
        } else if sel == "__cont" {
            if contList.isEmpty { Spacer(); Text(tr("لا شيء للمتابعة", "Nothing to continue")).foregroundColor(.white); Spacer() }
            else {
                ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 12) {
                    ForEach(contList, id: \.req.key) { r in
                        Button { var q = r.req; q.startSec = r.pos; play = PlayRoute(queue: [q], index: 0) } label: {
                            Poster(item: Item(kind: "resume", id: r.req.key, name: r.req.title, icon: r.req.icon))
                        }.buttonStyle(.plain)
                    }
                }.padding(12) }
            }
        } else if loadingCat { Spacer(); ProgressView(); Spacer() }
        else if let e = err { Spacer(); Text(e).foregroundColor(.white); Spacer() }
        else if list.isEmpty { Spacer(); Text(tr("فارغ", "Empty")).foregroundColor(.white); Spacer() }
        else { ItemsGrid(items: list.filter { !st.itemHidden($0) }, kind: kind, play: $play) }
    }

    func loadCats(_ api: Api) async {
        if !cats.isEmpty { return }
        do {
            let c = try await api.categories(kind)
            await MainActor.run {
                cats = c
                if sel == nil {
                    if !favList.isEmpty { sel = "__fav" } else if !contList.isEmpty { sel = "__cont" } else { sel = visibleCats.first?.id }
                }
            }
            if let s = sel, s != "__fav", s != "__cont" { await loadItems(s) }
        } catch { await MainActor.run { err = error.localizedDescription } }
    }

    func loadItems(_ cat: String) async {
        guard let api = st.api else { return }
        await MainActor.run { loadingCat = true; err = nil }
        do {
            let r = try await api.items(kind, cat: cat)
            await MainActor.run { list = arabicFirst(r); loadingCat = false }
        } catch { await MainActor.run { err = error.localizedDescription; loadingCat = false } }
    }
}

struct ItemsGrid: View {
    @EnvironmentObject var st: AppState
    let items: [Item]; let kind: String
    @Binding var play: PlayRoute?
    var body: some View {
        ScrollView {
            if kind == "live" {
                LazyVStack(spacing: 8) {
                    ForEach(items) { ch in
                        HStack {
                            ItemLinkRow(item: ch, play: $play)
                            Button { st.toggleFav(ch) } label: { Text(st.isFav(ch) ? "★" : "☆").font(.title2).foregroundColor(.orange) }
                        }.padding(10).background(Color.card).cornerRadius(12)
                    }
                }.padding(12)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 12) {
                    ForEach(items) { it in ItemLink(item: it, play: $play) }
                }.padding(12)
            }
        }
    }
}

struct ItemLinkRow: View {
    @EnvironmentObject var st: AppState
    let item: Item
    @Binding var play: PlayRoute?
    var body: some View {
        Button {
            if let api = st.api { play = PlayRoute(queue: [PlayReq(url: api.liveUrl(item.id), title: item.name, key: "live:" + item.id, live: true, icon: item.icon)], index: 0) }
        } label: {
            HStack(spacing: 10) {
                Group {
                    if let u = item.icon, let url = URL(string: u) { AsyncImage(url: url) { p in if case .success(let i) = p { i.resizable().scaledToFit() } else { Color.chip } } } else { Color.chip }
                }.frame(width: 44, height: 44).cornerRadius(8)
                Text(item.name).foregroundColor(.white).lineLimit(2)
                Spacer()
            }
        }.buttonStyle(.plain)
    }
}
