import SwiftUI

/// المستشار الذكي (iOS): typed question -> Worker (/ai/consult) turns it into a
/// structured intent (kind/query/max_minutes) -> the user's own library is searched
/// locally with fuzzy keyword matching (Fuzzy.swift) and poster cards are shown.
/// No library data or credentials leave the app: the Worker only sees the question.
final class AdvisorModel: ObservableObject {
    enum Phase { case idle, thinking, results, error }
    @Published var phase: Phase = .idle
    @Published var question = ""
    @Published var reply = ""
    @Published var results: [Item] = []
    @Published var message = ""

    private var base: String { LicenseMgr.baseURL }

    func ask(_ q: String, api: Api) {
        let query = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        question = query; phase = .thinking; message = ""; results = []
        Task {
            do {
                var req = URLRequest(url: URL(string: base + "/ai/consult")!)
                req.httpMethod = "POST"; req.timeoutInterval = 30
                req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
                req.setValue("salimtv-ios", forHTTPHeaderField: "User-Agent")
                req.httpBody = try? JSONSerialization.data(withJSONObject: ["text": query, "lang": "ar"])
                let (data, resp) = try await URLSession.shared.data(for: req)
                if let h = resp as? HTTPURLResponse, h.statusCode >= 400 { throw ApiError.bad("HTTP \(h.statusCode)") }
                let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                let kind = o["kind"] as? String ?? "movie"
                let searchQ = o["query"] as? String ?? query
                let rep = o["reply"] as? String ?? ""
                let maxMin = (o["max_minutes"] as? NSNumber)?.intValue
                let found = await Self.search(api: api, kind: kind, query: searchQ, maxMin: maxMin)
                await MainActor.run {
                    self.reply = rep; self.results = found
                    if found.isEmpty && kind != "none" { self.phase = .error; self.message = "empty" }
                    else { self.phase = .results }
                }
            } catch {
                await MainActor.run { self.phase = .error; self.message = error.localizedDescription }
            }
        }
    }

    /// Local library search with fuzzy keyword matching. Runs off the main thread.
    static func search(api: Api, kind: String, query: String, maxMin: Int?) async -> [Item] {
        let k = kind == "channel" ? "live" : kind
        if k == "none" { return [] }
        let kinds: [String] = (k == "live" || k == "series") ? [k] : ["vod"]
        var out: [Item] = []
        for kk in kinds {
            let items = (try? await api.items(kk, cat: nil)) ?? []
            var ranked = await Task.detached(priority: .userInitiated) { fuzzyRankIndices(query, items.map { $0.name }).map { items[$0] } }.value
            if let mm = maxMin, kk == "vod" {
                var kept: [Item] = []
                for it in ranked {
                    let secs = await api.vodDurationSecs(it.id)
                    if secs == 0 || secs <= mm * 60 { kept.append(it) }
                }
                ranked = kept
            }
            out.append(contentsOf: ranked)
        }
        return out
    }
}

struct AdvisorView: View {
    @EnvironmentObject var st: AppState
    @Binding var play: PlayRoute?
    @Environment(\.presentationMode) var pm
    @StateObject private var m = AdvisorModel()
    @FocusState private var kb: Bool
    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("🎙").font(.system(size: 26))
                    Text(tr("المستشار الذكي", "Smart advisor")).font(.title2).fontWeight(.heavy).foregroundColor(.white)
                    Spacer()
                    Button { pm.wrappedValue.dismiss() } label: {
                        Text("✕").font(.system(size: 16, weight: .bold)).foregroundColor(.white).padding(8).background(Color.chip).clipShape(Circle())
                    }.buttonStyle(.plain)
                }
                Text(tr("اسأل بصوتك أو اكتب: \"عايز فيلم أكشن قصير\"", "Ask: \"short action movie\""))
                    .font(.footnote).foregroundColor(.gray)
                HStack(spacing: 8) {
                    TextField(tr("اكتب سؤالك…", "Type your question…"), text: $m.question)
                        .foregroundColor(.white).disableAutocorrection(true)
                        .padding(12).background(Color.card).cornerRadius(12)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accent.opacity(0.5), lineWidth: 1))
                        .focused($kb)
                        .onSubmit { if let api = st.api { m.ask(m.question, api: api) } }
                    Button { kb = false; if let api = st.api { m.ask(m.question, api: api) } } label: {
                        Text(tr("اسأل", "Ask")).font(.headline).foregroundColor(.orangeText).padding(.horizontal, 18).padding(.vertical, 12).background(Color.accent).cornerRadius(12)
                    }.buttonStyle(.plain).disabled(m.question.trimmingCharacters(in: .whitespaces).isEmpty || m.phase == .thinking)
                }
                if m.phase == .thinking {
                    HStack(spacing: 10) { ProgressView().tint(.accent); Text(tr("بفكر…", "Thinking…")).foregroundColor(.gray) }
                        .frame(maxWidth: .infinity, alignment: .center).padding(.top, 30)
                } else if m.phase == .error {
                    Text(m.message == "empty" ? tr("مفيش نتائج قريبة من طلبك، جرب كلمات تانية", "No close matches, try different words") : tr("تعذر الاتصال بالمستشار", "Advisor unreachable"))
                        .foregroundColor(.neonRed).frame(maxWidth: .infinity, alignment: .center).padding(.top, 30)
                } else if m.phase == .results {
                    if !m.reply.isEmpty { Text(m.reply).font(.system(size: 15, weight: .semibold)).foregroundColor(.panelTitle) }
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                            ForEach(m.results, id: \.uid) { it in ItemLink(item: it, play: $play) }
                        }.padding(.top, 4)
                    }
                } else {
                    Spacer()
                }
                Spacer(minLength: 0)
            }.padding(16)
        }
    }
}
