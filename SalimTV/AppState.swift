import Foundation
import SwiftUI
import CryptoKit

final class AppState: ObservableObject {
    static let shared = AppState()
    private let d = UserDefaults.standard

    @Published var api: Api? = nil
    @Published var lang: String { didSet { d.set(lang, forKey: "lang") } }
    @Published var favs: [Item] = []
    @Published var resume: [Resume] = []
    @Published var locked: Set<String> = []
    @Published var order: [String: [String]] = [:]
    @Published var pinHash: String = ""
    @Published var unlocked = false
    @Published var acct: AccountInfo? = nil

    var server: String { d.string(forKey: "server") ?? "" }
    var user: String { d.string(forKey: "user") ?? "" }
    var pass: String { d.string(forKey: "pass") ?? "" }

    init() {
        lang = UserDefaults.standard.string(forKey: "lang") ?? "ar"
        favs = decode("favs") ?? []
        resume = decode("resume") ?? []
        locked = Set(d.stringArray(forKey: "locked") ?? [])
        order = (d.dictionary(forKey: "order") as? [String: [String]]) ?? [:]
        pinHash = d.string(forKey: "pin") ?? ""
        if !server.isEmpty { api = Api(server: server, user: user, pass: pass) }
    }

    private func decode<T: Decodable>(_ k: String) -> T? {
        guard let data = d.data(forKey: k) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
    private func save<T: Encodable>(_ v: T, _ k: String) { if let data = try? JSONEncoder().encode(v) { d.set(data, forKey: k) } }

    // MARK: login
    func login(server: String, user: String, pass: String) async -> String? {
        let a = Api(server: normalizeServer(server), user: user.trimmingCharacters(in: .whitespaces), pass: pass)
        do {
            let info = try await a.accountInfo()
            await MainActor.run {
                d.set(a.server, forKey: "server"); d.set(a.user, forKey: "user"); d.set(a.pass, forKey: "pass")
                api = a; acct = info
            }
            return nil
        } catch { return (error as? ApiError).map { if case .bad(let m) = $0 { return m } else { return "Error" } } ?? error.localizedDescription }
    }
    func logout() { d.removeObject(forKey: "server"); d.removeObject(forKey: "user"); d.removeObject(forKey: "pass"); api = nil; acct = nil }
    func refreshAccount() async { if let a = api, let i = try? await a.accountInfo() { await MainActor.run { acct = i } } }

    // MARK: favorites
    func isFav(_ i: Item) -> Bool { favs.contains { $0.uid == i.uid } }
    func toggleFav(_ i: Item) {
        if let ix = favs.firstIndex(where: { $0.uid == i.uid }) { favs.remove(at: ix) } else { favs.insert(i, at: 0) }
        save(favs, "favs")
    }

    // MARK: continue watching
    func saveProgress(_ req: PlayReq, pos: Double, dur: Double) {
        if req.live || req.audio { return }
        if let ix = resume.firstIndex(where: { $0.req.key == req.key }) { resume.remove(at: ix) }
        let finished = dur > 0 && pos > dur * 0.95
        if !finished && pos > 5 { resume.insert(Resume(req: req, pos: pos, dur: dur), at: 0) }
        if resume.count > 20 { resume.removeLast(resume.count - 20) }
        save(resume, "resume")
    }

    // MARK: PIN lock
    var pinSet: Bool { !pinHash.isEmpty }
    static func hash(_ pin: String) -> String { SHA256.hash(data: Data(("salimtv:" + pin).utf8)).map { String(format: "%02x", $0) }.joined() }
    func setPin(_ pin: String) { pinHash = Self.hash(pin); d.set(pinHash, forKey: "pin"); unlocked = true }
    func tryUnlock(_ pin: String) -> Bool { if Self.hash(pin) == pinHash { unlocked = true; return true }; return false }
    func lockNow() { unlocked = false }
    func removePin() { pinHash = ""; d.removeObject(forKey: "pin"); locked = []; d.removeObject(forKey: "locked"); unlocked = false }
    func isLocked(_ key: String) -> Bool { locked.contains(key) }
    func hidden(_ key: String) -> Bool { pinSet && !unlocked && locked.contains(key) }
    func toggleLock(_ key: String) {
        if locked.contains(key) { locked.remove(key) } else { locked.insert(key) }
        d.set(Array(locked), forKey: "locked")
    }
    func itemHidden(_ i: Item) -> Bool {
        hidden("sec:" + i.kind) || hidden("cat:\(i.kind):\(i.cat)") || (pinSet && !unlocked && looksAdult(i.name) && locked.contains("adult"))
    }

    // MARK: order
    func applyOrder<T>(_ key: String, _ list: [T], id: (T) -> String) -> [T] {
        guard let o = order[key] else { return list }
        var pos: [String: Int] = [:]; for (i, v) in o.enumerated() { pos[v] = i }
        return list.enumerated().sorted { (pos[id($0.element)] ?? Int.max, $0.offset) < (pos[id($1.element)] ?? Int.max, $1.offset) }.map { $0.element }
    }
    func setOrder(_ key: String, _ ids: [String]) { order[key] = ids; d.set(order, forKey: "order") }
    func resetOrder(_ key: String) { order.removeValue(forKey: key); d.set(order, forKey: "order") }
}
