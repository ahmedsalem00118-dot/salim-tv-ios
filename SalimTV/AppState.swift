import Foundation
import SwiftUI
import CryptoKit

struct Account: Codable, Identifiable, Equatable { var id: String; var server: String; var user: String; var pass: String }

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
    @Published var accounts: [Account] = []
    @Published var activeId = ""
    @Published var showAccounts = false
    func k(_ b: String) -> String { (activeId.isEmpty || activeId == "a1") ? b : b + "_" + activeId }

    var server: String { d.string(forKey: "server") ?? "" }
    var user: String { d.string(forKey: "user") ?? "" }
    var pass: String { d.string(forKey: "pass") ?? "" }

    init() {
        lang = UserDefaults.standard.string(forKey: "lang") ?? "ar"
        if let data = d.data(forKey: "accounts"), let a = try? JSONDecoder().decode([Account].self, from: data) { accounts = a }
        if accounts.isEmpty && !server.isEmpty && !user.isEmpty {
            accounts = [Account(id: "a1", server: server, user: user, pass: pass)]
            if let data = try? JSONEncoder().encode(accounts) { d.set(data, forKey: "accounts") }
            d.set("a1", forKey: "activeId")
        }
        activeId = d.string(forKey: "activeId") ?? ""
        if !accounts.isEmpty && !accounts.contains(where: { $0.id == activeId }) { activeId = accounts[0].id; d.set(activeId, forKey: "activeId") }
        favs = decode(k("favs")) ?? []
        resume = decode(k("resume")) ?? []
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
                addAccount(server: a.server, user: a.user, pass: a.pass)
                acct = info
            }
            return nil
        } catch { return (error as? ApiError).map { if case .bad(let m) = $0 { return m } else { return "Error" } } ?? error.localizedDescription }
    }
    private func saveAccounts() { if let data = try? JSONEncoder().encode(accounts) { d.set(data, forKey: "accounts") } }
    func activate(_ a: Account) {
        activeId = a.id; d.set(a.id, forKey: "activeId")
        d.set(a.server, forKey: "server"); d.set(a.user, forKey: "user"); d.set(a.pass, forKey: "pass")
        favs = decode(k("favs")) ?? []
        resume = decode(k("resume")) ?? []
        acct = nil
        api = Api(server: a.server, user: a.user, pass: a.pass)
    }
    func addAccount(server: String, user: String, pass: String) {
        if let i = accounts.firstIndex(where: { $0.server == server && $0.user == user }) {
            accounts[i].pass = pass; saveAccounts(); activate(accounts[i])
        } else {
            let a = Account(id: "a" + String(Int(Date().timeIntervalSince1970 * 1000)), server: server, user: user, pass: pass)
            accounts.append(a); saveAccounts(); activate(a)
        }
    }
    func removeAccount(_ id: String) {
        let was = id == activeId
        accounts.removeAll { $0.id == id }; saveAccounts()
        if was {
            if let f = accounts.first { activate(f) }
            else { d.removeObject(forKey: "server"); d.removeObject(forKey: "user"); d.removeObject(forKey: "pass"); d.removeObject(forKey: "activeId"); activeId = ""; favs = []; resume = []; api = nil; acct = nil }
        }
    }
    func logout() { removeAccount(activeId) }
    func refreshAccount() async { if let a = api, let i = try? await a.accountInfo() { await MainActor.run { acct = i } } }

    // MARK: favorites
    func isFav(_ i: Item) -> Bool { favs.contains { $0.uid == i.uid } }
    func toggleFav(_ i: Item) {
        if let ix = favs.firstIndex(where: { $0.uid == i.uid }) { favs.remove(at: ix) } else { favs.insert(i, at: 0) }
        save(favs, k("favs"))
    }

    // MARK: continue watching
    func saveProgress(_ req: PlayReq, pos: Double, dur: Double) {
        if req.live || req.audio { return }
        if let ix = resume.firstIndex(where: { $0.req.key == req.key }) { resume.remove(at: ix) }
        let finished = dur > 0 && pos > dur * 0.95
        if !finished && pos > 5 { resume.insert(Resume(req: req, pos: pos, dur: dur), at: 0) }
        if resume.count > 20 { resume.removeLast(resume.count - 20) }
        save(resume, k("resume"))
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
