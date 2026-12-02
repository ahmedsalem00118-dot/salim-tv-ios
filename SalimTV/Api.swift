import Foundation

enum ApiError: Error { case bad(String) }

private func str(_ v: Any?) -> String {
    guard let v = v, !(v is NSNull) else { return "" }
    if let s = v as? String { return s == "null" ? "" : s }
    if let n = v as? NSNumber { return n.stringValue }
    return ""
}

func normalizeServer(_ raw: String) -> String {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") { s = "http://" + s }
    while s.hasSuffix("/") { s.removeLast() }
    if let r = s.range(of: "/player_api.php") { s = String(s[..<r.lowerBound]) }
    return s
}

struct Api {
    let server: String, user: String, pass: String

    private func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?&=+#"))) ?? s }

    private func get(_ params: String) async throws -> Data {
        guard let url = URL(string: "\(server)/player_api.php?username=\(enc(user))&password=\(enc(pass))\(params)") else { throw ApiError.bad("URL") }
        var req = URLRequest(url: url, timeoutInterval: 40)
        req.setValue("Mozilla/5.0 (iPhone) SalimTV", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 400 { throw ApiError.bad("HTTP \(h.statusCode)") }
        return data
    }

    func accountInfo() async throws -> AccountInfo {
        let d = try await get("")
        guard let o = try JSONSerialization.jsonObject(with: d) as? [String: Any], let ui = o["user_info"] as? [String: Any] else { throw ApiError.bad("Bad response") }
        if str(ui["auth"]) != "1" { throw ApiError.bad("Auth failed") }
        let st = str(ui["status"])
        if !st.isEmpty && st.lowercased() != "active" { throw ApiError.bad("Account " + st) }
        let exp = Double(str(ui["exp_date"])).flatMap { $0 > 0 ? $0 : nil }
        return AccountInfo(status: st, exp: exp, active: Int(str(ui["active_cons"])), maxConn: Int(str(ui["max_connections"])), trial: str(ui["is_trial"]) == "1")
    }

    private func arr(_ d: Data) -> [[String: Any]] { (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] ?? [] }

    func categories(_ kind: String) async throws -> [Category] {
        let action = kind == "live" ? "get_live_categories" : kind == "vod" ? "get_vod_categories" : "get_series_categories"
        return arr(try await get("&action=\(action)")).map { Category(id: str($0["category_id"]), name: str($0["category_name"])) }
    }

    func items(_ kind: String, cat: String?) async throws -> [Item] {
        let action = kind == "live" ? "get_live_streams" : kind == "vod" ? "get_vod_streams" : "get_series"
        let extra = (cat?.isEmpty == false) ? "&category_id=\(cat!)" : ""
        return arr(try await get("&action=\(action)\(extra)")).map { o in
            switch kind {
            case "live": return Item(kind: "live", id: str(o["stream_id"]), name: str(o["name"]), icon: nilIfEmpty(str(o["stream_icon"])), ext: "", extra: str(o["epg_channel_id"]), cat: str(o["category_id"]))
            case "vod": return Item(kind: "vod", id: str(o["stream_id"]), name: str(o["name"]), icon: nilIfEmpty(str(o["stream_icon"])), ext: nilIfEmpty(str(o["container_extension"])) ?? "mp4", extra: str(o["rating"]), cat: str(o["category_id"]))
            default: return Item(kind: "series", id: str(o["series_id"]), name: str(o["name"]), icon: nilIfEmpty(str(o["cover"])), ext: "", extra: str(o["rating"]), cat: str(o["category_id"]))
            }
        }
    }

    /// Duration in seconds from get_vod_info (0 when unknown), for the advisor's max_minutes filter.
    func vodDurationSecs(_ id: String) async -> Int {
        guard let d = try? await get("&action=get_vod_info&vod_id=\(id)"),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let info = o["info"] as? [String: Any] else { return 0 }
        if let s = Double(str(info["duration_secs"])), s > 0 { return Int(s) }
        let t = str(info["duration"])  // "HH:MM:SS"
        let p = t.split(separator: ":").compactMap { Int($0) }
        if p.count == 3 { return p[0] * 3600 + p[1] * 60 + p[2] }
        return 0
    }

    func vodPlot(_ id: String) async -> (String, String) {
        guard let d = try? await get("&action=get_vod_info&vod_id=\(id)"),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return ("", "") }
        let info = o["info"] as? [String: Any] ?? [:]
        let md = o["movie_data"] as? [String: Any] ?? [:]
        return (str(info["plot"]).isEmpty ? str(info["description"]) : str(info["plot"]), str(md["container_extension"]))
    }

    func seriesInfo(_ id: String) async throws -> SeriesDetail {
        let d = try await get("&action=get_series_info&series_id=\(id)")
        guard let o = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw ApiError.bad("Bad response") }
        let plot = str((o["info"] as? [String: Any])?["plot"])
        var seasons: [Int: [Episode]] = [:]
        func parse(_ a: [[String: Any]], _ fallbackSeason: Int) -> [Episode] {
            a.map { e in
                Episode(id: str(e["id"]), title: str(e["title"]), season: Int(str(e["season"])) ?? fallbackSeason, num: Int(str(e["episode_num"])) ?? 0,
                        ext: nilIfEmpty(str(e["container_extension"])) ?? "mp4", image: nilIfEmpty(str((e["info"] as? [String: Any])?["movie_image"])))
            }.sorted { $0.num < $1.num }
        }
        if let eps = o["episodes"] as? [String: Any] {
            for (k, v) in eps { if let a = v as? [[String: Any]] { let s = Int(k) ?? 1; seasons[s] = parse(a, s) } }
        } else if let eps = o["episodes"] as? [Any] {
            for (i, v) in eps.enumerated() { if let a = v as? [[String: Any]] { seasons[i + 1] = parse(a, i + 1) } }
        }
        return SeriesDetail(plot: plot, seasons: seasons)
    }

    func liveUrl(_ id: String) -> String { "\(server)/live/\(enc(user))/\(enc(pass))/\(id).m3u8" }
    func movieUrl(_ id: String, _ ext: String) -> String { "\(server)/movie/\(enc(user))/\(enc(pass))/\(id).\(ext)" }
    func episodeUrl(_ id: String, _ ext: String) -> String { "\(server)/series/\(enc(user))/\(enc(pass))/\(id).\(ext)" }
}

func nilIfEmpty(_ s: String) -> String? { s.isEmpty ? nil : s }
