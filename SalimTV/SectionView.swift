import SwiftUI

/// Disk + memory index of one section, used by search.
final class SectionIndex: ObservableObject {
    @Published var items: [Item] = []
    @Published var norm: [String] = []
    @Published var loading = false
    @Published var progress = ""
    @Published var error: String? = nil
    @Published var counts: [String: Int] = [:]
    private let kind: String
    private var started = false
    init(kind: String) { self.kind = kind }

    private func file(_ api: Api) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("idx2_\(kind)_\(abs((api.server + api.user).hashValue)).json")
    }
    private struct Disk: Codable { var ts: Double; var items: [Item] }

    func reload(api: Api) {
        try? FileManager.default.removeItem(at: file(api))
        started = false
        start(api: api)
    }
    func start(api: Api) {
        if started { return }; started = true
        Task { await IndexGate.shared.run { await self.runLoad(api) } }
    }
    private func runLoad(_ api: Api) async {
        do {
            var fresh = false
            if let data = try? Data(contentsOf: file(api)), let d = try? JSONDecoder().decode(Disk.self, from: data) {
                await apply(d.items)
                fresh = Date().timeIntervalSince1970 - d.ts < 86400
            }
            if fresh { return }
            await MainActor.run { loading = true }
            // 1.17: one request for the whole section first (partial per-category loads were cached before)
            if let whole = try? await api.items(kind, cat: nil), !whole.isEmpty {
                var seen0 = Set<String>(); let w = whole.filter { seen0.insert($0.id).inserted }
                await apply(w)
                if let data = try? JSONEncoder().encode(Disk(ts: Date().timeIntervalSince1970, items: w)) { try? data.write(to: file(api)) }
                await MainActor.run { loading = false }
                return
            }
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
        var c: [String: Int] = [:]; for i in list { c[i.cat, default: 0] += 1 }
        await MainActor.run { items = list; norm = n; counts = c }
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

final class SectionIndexes {
    static let shared = SectionIndexes()
    private var map: [String: SectionIndex] = [:]
    func get(_ kind: String) -> SectionIndex {
        let key = AppState.shared.activeId + "|" + kind
        if let i = map[key] { return i }
        let i = SectionIndex(kind: kind); map[key] = i; return i
    }
}

extension Color {
    static let panel = Color.chip
    static let section = Color.bg
    static let selCat = Color.accent
}

struct SectionView: View {
    @EnvironmentObject var st: AppState
    let kind: String
    @Binding var play: PlayRoute?
    @ObservedObject var index: SectionIndex
    @State var catQ = ""
    @State var showSearch = false
    @State var cats: [Category] = []
    @State var sel: String? = nil
    @State var list: [Item] = []
    @State var loadingCat = false
    @State var err: String? = nil
    @State var q = ""
    @State var shownQ = ""
    @State var limit = 100
    @State var showOrder = false
    @State var showCats = false
    @Environment(\.horizontalSizeClass) var hSize
    @Environment(\.verticalSizeClass) var vSize
    var portraitPhone: Bool { hSize == .compact && vSize == .regular }

    init(kind: String, play: Binding<PlayRoute?>) {
        self.kind = kind; self._play = play; self.index = SectionIndexes.shared.get(kind)
    }

    var visibleCats: [Category] {
        let base = arabicFirstCats(cats.filter { !st.hidden("cat:\(kind):\($0.id)") && !isProviderInfoCat($0.name) })
        return st.applyOrder("cats:\(kind)", base) { $0.id }
    }
    func arabicFirstCats(_ c: [Category]) -> [Category] { c.filter { isArabicName($0.name) } + c.filter { !isArabicName($0.name) } }

    var favList: [Item] { st.favs.filter { $0.kind == kind && !st.itemHidden($0) } }
    var contList: [Resume] {
        let p = kind == "vod" ? "vod:" : kind == "series" ? "ep:" : "live:"
        return st.resume.filter { $0.req.key.hasPrefix(p) }
    }

    var sidebarW: CGFloat { portraitPhone ? UIScreen.main.bounds.width * 0.55 : (hSize == .compact ? max(UIScreen.main.bounds.width * 0.23, 130) : min(max(UIScreen.main.bounds.width * 0.26, 104), 200)) }
    var selName: String {
        if sel == "__fav" { return tr("المفضلة", "Favorites") }
        if sel == "__cont" { return tr("متابعة المشاهدة", "Continue watching") }
        return cats.first(where: { $0.id == sel })?.name ?? title
    }
    var selCount: Int? {
        if sel == "__fav" { return favList.count }
        if sel == "__cont" { return contList.count }
        if let s = sel { return index.counts[s] }
        return nil
    }
    var kindLabel: String { kind == "live" ? tr("قناة", "channels") : kind == "vod" ? tr("فيلم", "movies") : tr("مسلسل", "series") }

    var body: some View {
        NavigationView {
            ZStack {
                Color.section.ignoresSafeArea()
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        if portraitPhone { Button { withAnimation { showCats.toggle() } } label: { Text("☰").font(.system(size: 18, weight: .bold)).foregroundColor(.white).padding(.horizontal, 12).padding(.vertical, 4).purple3D(10) } }
                        Spacer()
                        Text(selName).font(.system(size: 18, weight: .bold)).foregroundColor(.white).lineLimit(1)
                        if let c = selCount { Text("(\(c))").font(.system(size: 14, weight: .bold)).foregroundColor(.accent) }
                        Spacer()
                        Button { showSearch.toggle(); if !showSearch { q = ""; shownQ = "" } } label: { Image(systemName: showSearch ? "xmark" : "magnifyingglass").foregroundColor(.white).padding(8) }
                    }.padding(.horizontal, 10).frame(height: 48).background(Color.panel)
                    Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
                    if showSearch { SearchField(text: $q, placeholder: tr("ابحث في هذا القسم", "Search this section")).padding(.vertical, 6) }
                    HStack(spacing: 0) {
                        if !portraitPhone || showCats {
                            sidebar.frame(width: sidebarW).background(Color.panel)
                            Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1)
                        }
                        VStack(spacing: 0) { if !shownQ.isEmpty { searchResults } else { content } }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }.frame(maxHeight: .infinity, alignment: .top)
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showOrder) { OrderSheet(key: "cats:\(kind)", entries: arabicFirstCats(cats).map { ($0.id, $0.name) }) }
        }
        .navigationViewStyle(.stack)
        .task(id: st.contentEpoch) { if let api = st.api { index.start(api: api); await loadCats(api) } }
        .onChange(of: sel) { _ in if portraitPhone { withAnimation { showCats = false } } }
        .onChange(of: q) { v in
            limit = 100
            let t = v
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { if q == t { shownQ = t.trimmingCharacters(in: .whitespaces); if shownQ.isEmpty { shownQ = "" } } }
        }
    }

    func sideRow(_ label: String, _ count: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(label).font(.system(size: 12, weight: on ? .bold : .regular)).foregroundColor(.white).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                if !count.isEmpty { Text(count).font(.system(size: 10, design: .monospaced)).fontWeight(on ? .bold : .regular).foregroundColor(on ? Color.white : Color(white: 0.72)) }
            }.padding(.horizontal, 10).padding(.vertical, 12).background(on ? Color.selCat : Color.clear).cornerRadius(9).padding(.horizontal, 6)
        }.buttonStyle(.plain)
    }

    var sidebar: some View {
        VStack(spacing: 6) {
            HStack { Text(kindLabel).font(.system(size: 11)).foregroundColor(.gray); Spacer()
                Text(index.items.isEmpty ? "…" : fmtNum(index.items.count)).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundColor(.accent) }
                .padding(.horizontal, 10).padding(.vertical, 6).background(Color.chip).cornerRadius(8).padding(.horizontal, 6).padding(.top, 6)
            ScrollView {
                LazyVStack(spacing: 0) {
                    sideRow("★ " + tr("المفضلة", "Favorites"), "\(favList.count)", sel == "__fav") { sel = "__fav" }
                    if kind != "live" { sideRow("▶ " + tr("متابعة المشاهدة", "Continue watching"), "\(contList.count)", sel == "__cont") { sel = "__cont" } }
                    ForEach(visibleCats.filter { catQ.isEmpty || $0.name.localizedCaseInsensitiveContains(catQ) }) { c in
                        sideRow((st.isLocked("cat:\(kind):\(c.id)") ? "🔒 " : "") + c.name, index.counts[c.id].map { "\($0)" } ?? "", sel == c.id) { sel = c.id; Task { await loadItems(c.id) } }
                        Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
                    }
                }
            }
        }
    }

    var title: String { kind == "live" ? tr("مباشر", "Live") : kind == "vod" ? tr("أفلام", "Movies") : tr("مسلسلات", "Series") }

    var searchResults: some View {
        let res = index.search(shownQ).filter { !st.itemHidden($0) }
        return VStack(spacing: 6) {
            if index.loading { Text(tr("جاري تحديث القائمة... ", "Updating list... ") + index.progress).font(.caption).foregroundColor(.gray) }
            if index.items.isEmpty && index.error == nil { ProgressView().padding(.top, 28); Text(tr("جاري تحميل القسم للبحث...", "Loading section for search...") + " " + index.progress).font(.caption).foregroundColor(.gray); Spacer(minLength: 0) }
            else if let e = index.error, index.items.isEmpty { Spacer(); Text(tr("تعذر تحميل القسم", "Could not load section") + " (\(e))").foregroundColor(.white); Spacer() }
            else if res.isEmpty { Spacer(); Text(tr("لا توجد نتائج", "No results") + " (\(index.items.count))").foregroundColor(.white); Spacer() }
            else {
                ItemsGrid(items: Array(res.prefix(limit)), kind: kind, play: $play)
                if res.count > limit { Button(tr("عرض المزيد (\(res.count - limit))", "Show more (\(res.count - limit))")) { limit += 100 }.foregroundColor(.accent).padding(.bottom, 6) }
            }
        }
    }

    @ViewBuilder var content: some View {
        if sel == "__fav" {
            if favList.isEmpty { Spacer(); Text(tr("لا توجد مفضلة بعد", "No favorites yet")).foregroundColor(.white); Spacer() }
            else { ItemsGrid(items: favList, kind: kind, play: $play) }
        } else if sel == "__cont" {
            if contList.isEmpty { Spacer(); Text(tr("لا شيء للمتابعة", "Nothing to continue")).foregroundColor(.white); Spacer() }
            else {
                ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                    ForEach(contList, id: \.req.key) { r in
                        Button { var q = r.req; q.startSec = r.pos; play = PlayRoute(queue: [q], index: 0) } label: {
                            Poster(item: Item(kind: "resume", id: r.req.key, name: r.req.title, icon: r.req.icon))
                        }.buttonStyle(.plain)
                    }
                }.padding(12) }
            }
        } else if loadingCat { ProgressView().padding(.top, 28); Spacer(minLength: 0) }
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
                    if !contList.isEmpty { sel = "__cont" } else if !favList.isEmpty { sel = "__fav" } else { sel = visibleCats.first?.id }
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
    @Environment(\.horizontalSizeClass) var hSize
    @Environment(\.verticalSizeClass) var vSize
    var cols: [GridItem] {
        if vSize == .compact { return Array(repeating: GridItem(.flexible(), spacing: 10), count: 5) }   // iPhone landscape
        if hSize == .compact { return Array(repeating: GridItem(.flexible(), spacing: 10), count: 3) }   // iPhone portrait
        return [GridItem(.adaptive(minimum: kind == "live" ? 100 : 104), spacing: 10)]
    }
    var body: some View {
        ScrollView {
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(items) { it in ItemLink(item: it, play: $play) }
            }.padding(10)
        }
    }
}

func fmtNum(_ n: Int) -> String { let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US"); return f.string(from: NSNumber(value: n)) ?? "\(n)" }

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

/// Provider pseudo-category that holds account info, not channels.
func isProviderInfoCat(_ n: String) -> Bool { let l = n.lowercased(); return l.contains("account information") || l.contains("accout information") }

/// Runs index loads one at a time so live, movies and series are never decoded in memory together.
actor IndexGate {
    static let shared = IndexGate()
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func run(_ work: @escaping () async -> Void) async {
        if busy { await withCheckedContinuation { waiters.append($0) } }
        busy = true
        await work()
        busy = false
        if !waiters.isEmpty { waiters.removeFirst().resume() }
    }
}
