import SwiftUI
import Security
import CryptoKit

/// Trial / activation-code gate. Checked only at app start and when the app comes back to the foreground. Playback code is not touched.
@MainActor final class LicenseMgr: ObservableObject {
    static let shared = LicenseMgr()
    enum S { case checking, trial, active, locked, needsInternet }

    static let baseURL = "https://salimtv-license.ahmedsalem00118.workers.dev"
    static let pubB64 = "MIIBCgKCAQEApqNyhW0KALEMItqm+i8DwSs4EweeektjDaxK8gJOZbMnjq6E77FzeFBRfQDU940ElLKWVcpFd3iGc9ixLSRmlD1qJ/EEHQa9KK0g7Rebk5GCCCWd1znsF5h1HFcoNAUUJVgAbS4KlqXhLL2D1qIdXiDEapguZ8ieFY6rJ6Wzx8WUGuDya7HkTklBPT9aH4jJuJGMnu+1kkyeZoe0gIO+hqYfLnBDuSMrj4X/sL8KFF4g4dyxW+c05MPVCrTdKatFooZoa1KBPSqHyUjvKShC5LDvNd+UzdUG3oSK8DZAcCjgxMh5kTTapkkc3gAveaslAqF+v3CPGKMNOCNwZmiO0QIDAQAB"

    @Published var status: S = .checking
    @Published var expiresAt: Double = 0
    @Published var showEntry = false
    @Published var busy = false
    @Published var error = ""
    /// Server asked this device to update (signed flag). Decided once per app start.
    @Published var forceUpdate = false
    private var forceDone = false
    static var appVersion: String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0" }

    private let day = 86_400_000.0
    private var pub: Data { Data(base64Encoded: LicenseMgr.pubB64) ?? Data() }
    private func nowMs() -> Double { Date().timeIntervalSince1970 * 1000 }

    /// Random id kept in the Keychain, so it survives deleting and reinstalling the app.
    let deviceId: String = {
        if let d = SecretStore.get("license.device"), let s = String(data: d, encoding: .utf8), s.count >= 16 { return s }
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        SecretStore.set("license.device", Data(id.utf8))
        return id
    }()
    var shortId: String { let s = String(deviceId.prefix(8)).uppercased(); return String(s.prefix(4)) + "-" + String(s.suffix(4)) }

    var daysLeft: Int { max(0, Int(((expiresAt - nowMs() + day - 1) / day).rounded(.down))) }
    var isLifetime: Bool { status == .active && expiresAt >= 4_102_444_800_000 }
    /// One line for Settings.
    var statusLine: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        let d = f.string(from: Date(timeIntervalSince1970: expiresAt / 1000))
        switch status {
        case _ where isLifetime: return tr("مفعّل مدى الحياة", "Active for life")
        case .active: return tr("مفعّل حتى \(d)", "Active until \(d)")
        case .trial: return tr("تجربة مجانية: باقي " + arDays(daysLeft) + " (حتى \(d))", "Free trial: \(daysLeft) days left (until \(d))")
        default: return tr("غير مفعّل", "Not active")
        }
    }
    var blocking: Bool { forceUpdate || status == .checking || status == .needsInternet || status == .locked || showEntry }
    var bannerVisible: Bool { status == .trial && daysLeft <= 7 && !showEntry }

    func start() { Task { await refresh() } }
    func retry() { status = .checking; Task { await refresh() } }
    func foreground() {
        if status == .locked || status == .checking { return }
        let d = UserDefaults.standard
        let valid = (try? JSONSerialization.jsonObject(with: Data((d.string(forKey: "lic.payload") ?? "{}").utf8)) as? [String: Any])?["valid_until"] as? Double ?? 0
        if status == .needsInternet || (expiresAt > 0 && expiresAt < nowMs()) || valid < nowMs() { Task { await refresh() } }
    }

    private func call(_ path: String, _ body: [String: Any]) async -> (Int, Data)? {
        guard let url = URL(string: LicenseMgr.baseURL + path) else { return nil }
        var r = URLRequest(url: url); r.httpMethod = "POST"; r.timeoutInterval = 10
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, resp) = try? await URLSession.shared.data(for: r), let h = resp as? HTTPURLResponse else { return nil }
        return (h.statusCode, data)
    }
    private func base() -> [String: Any] { ["device_id": deviceId, "platform": "ios", "app_version": LicenseMgr.appVersion] }

    private func refresh() async {
        if let r = await call("/v1/status", base()), r.0 == 200, accept(r.1, online: true) { return }
        let d = UserDefaults.standard
        if let p = d.string(forKey: "lic.payload"), let s = d.string(forKey: "lic.sig"),
           let raw = try? JSONSerialization.data(withJSONObject: ["payload": p, "sig": s]), accept(raw, online: false) { return }
        status = .needsInternet
    }

    private func accept(_ raw: Data, online: Bool) -> Bool {
        guard let o = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let payload = o["payload"] as? String, let sigS = o["sig"] as? String, let sig = Data(base64Encoded: sigS),
              LicenseVerify.verify(payload: Data(payload.utf8), sig: sig, pubPKCS1: pub),
              let p = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
              (p["device_id"] as? String) == deviceId,
              let serverTime = (p["server_time"] as? NSNumber)?.doubleValue, let validUntil = (p["valid_until"] as? NSNumber)?.doubleValue,
              let exp = (p["expires_at"] as? NSNumber)?.doubleValue, let state = p["state"] as? String else { return false }
        let now = nowMs()
        if !online && (now > validUntil || now < serverTime - day) { return false } // stale cache or clock turned back
        if online { UserDefaults.standard.set(payload, forKey: "lic.payload"); UserDefaults.standard.set(sigS, forKey: "lic.sig") }
        expiresAt = exp
        if !forceDone { forceUpdate = (p["force_update"] as? Bool) ?? false; if online { forceDone = true } }
        if state == "active" && exp > now { status = .active }
        else if state == "trial" && exp > now { status = .trial }
        else { status = .locked }
        if status != .locked { showEntry = false }
        return true
    }

    func redeem(_ code: String) {
        if busy { return }
        busy = true; error = ""
        Task {
            var b = base(); b["code"] = code
            let r = await call("/v1/redeem", b)
            busy = false
            guard let r = r else { error = tr("تأكد من الإنترنت وحاول تاني", "Check your internet and try again"); return }
            if r.0 == 200, accept(r.1, online: true) { return }
            let e = ((try? JSONSerialization.jsonObject(with: r.1)) as? [String: Any])?["error"] as? String ?? ""
            switch e {
            case "used_code": error = tr("الكود مستخدم على جهاز آخر", "This code is used on another device")
            case "revoked_code": error = tr("الكود منتهي", "This code is no longer valid")
            case "rate_limited": error = tr("محاولات كتير، حاول بعد ساعة", "Too many attempts, try again in an hour")
            default: error = tr("كود غير صحيح", "Invalid code")
            }
        }
    }
}

struct TrialBanner: View {
    @ObservedObject var lic = LicenseMgr.shared
    var body: some View {
        HStack {
            Text(tr("تجربتك المجانية: باقي " + arDays(lic.daysLeft), "Free trial: \(lic.daysLeft) days left")).font(.footnote).foregroundColor(.white)
            Spacer()
            Button { lic.error = ""; lic.showEntry = true } label: {
                Text(tr("تفعيل", "Activate")).font(.footnote.bold()).foregroundColor(.black).padding(.horizontal, 12).padding(.vertical, 5).background(Color.white).cornerRadius(8)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(lic.daysLeft <= 3 ? Color(red: 196/255, green: 105/255, blue: 93/255) : Color(red: 30/255, green: 95/255, blue: 168/255))
        .cornerRadius(12).padding(.horizontal, 12).padding(.top, 4)
    }
}

struct LicenseGateView: View {
    @ObservedObject var lic = LicenseMgr.shared
    @State var code = ""
    var body: some View {
        if lic.forceUpdate { ForceUpdateView() } else { gate }
    }
    var gate: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            VStack(spacing: 14) {
                NeonLogo(size: 40)
                switch lic.status {
                case .checking where !lic.showEntry:
                    Text(tr("جاري التحقق...", "Checking...")).foregroundColor(.gray)
                case .needsInternet where !lic.showEntry:
                    Text(tr("محتاج اتصال بالإنترنت للتحقق", "An internet connection is needed to verify")).foregroundColor(.white)
                    Button { lic.retry() } label: {
                        Text(tr("إعادة المحاولة", "Retry")).font(.headline).foregroundColor(.black).frame(maxWidth: .infinity).padding(12).background(Color.accent).cornerRadius(12)
                    }
                default:
                    Text(lic.status == .locked ? tr("انتهت الفترة التجريبية", "Your trial has ended") : tr("تفعيل الاشتراك", "Activate"))
                        .font(.title2.bold()).foregroundColor(.white)
                    Text(tr("أدخل كود التفعيل للمتابعة", "Enter your activation code to continue")).font(.subheadline).foregroundColor(.gray)
                    TextField("XXXX-XXXX-XXXX", text: $code)
                        .textInputAutocapitalization(.characters).disableAutocorrection(true)
                        .padding(12).background(Color.card).cornerRadius(12).foregroundColor(.white)
                        .onChange(of: code) { v in
                            let f = String(v.uppercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(14))
                            if f != v { code = f }
                        }
                    if !lic.error.isEmpty { Text(lic.error).foregroundColor(.neonRed).font(.footnote) }
                    Button { lic.redeem(code) } label: {
                        Text(lic.busy ? "..." : tr("تفعيل", "Activate")).font(.headline).foregroundColor(.black).frame(maxWidth: .infinity).padding(12).background(Color.accent).cornerRadius(12)
                    }.disabled(lic.busy || code.count < 12)
                    if lic.status != .locked {
                        Button { lic.showEntry = false } label: { Text(tr("رجوع", "Back")).foregroundColor(.gray) }
                    }
                    Text(tr("كود الجهاز: ", "Device code: ") + lic.shortId).font(.footnote).foregroundColor(.gray).padding(.top, 10)
                }
            }.padding(24).frame(maxWidth: 460)
        }
    }
}

func arDays(_ d: Int) -> String {
    switch d { case 1: return "يوم واحد"; case 2: return "يومين"; case 3...10: return "\(d) أيام"; default: return "\(d) يوم" }
}


/// Blocking "must update" screen, shown instead of the app when the licence server flags this device.
/// There is no way past it except updating. It lifts by itself when the update channel has nothing newer than the installed version.
struct ForceUpdateView: View {
    @ObservedObject var lic = LicenseMgr.shared
    enum Phase { case checking, update(String, URL), failed }
    @State private var phase: Phase = .checking
    static let channelTag = "ios-test"   // update line this build follows (the test line)

    static func parts(_ v: String) -> [Int] { v.split(separator: ".").map { Int($0.filter { $0.isNumber }) ?? 0 } }
    static func newer(_ a: String, than b: String) -> Bool {
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
    func check() async {
        phase = .checking
        guard let u = URL(string: "https://api.github.com/repos/ahmedsalem00118-dot/salim-tv-ios/releases/tags/" + ForceUpdateView.channelTag) else { phase = .failed; return }
        var r = URLRequest(url: u); r.timeoutInterval = 12; r.setValue("salimtv-app", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200,
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { phase = .failed; return }
        let body = (o["body"] as? String) ?? ""
        var ver = ""
        if let m = body.range(of: "version:\\s*([0-9.]+)", options: .regularExpression) {
            ver = String(body[m]).replacingOccurrences(of: "version:", with: "").trimmingCharacters(in: .whitespaces)
        }
        if ver.isEmpty { phase = .failed; return }
        if !ForceUpdateView.newer(ver, than: LicenseMgr.appVersion) { lic.forceUpdate = false; return }
        let page = URL(string: (o["html_url"] as? String) ?? "") ?? u
        phase = .update(ver, page)
    }
    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            VStack(spacing: 14) {
                NeonLogo(size: 40)
                Text(tr("لازم تحدّث التطبيق عشان تكمل", "You must update to continue")).font(.title2.bold()).foregroundColor(.white).multilineTextAlignment(.center)
                Text(tr("في إصدار جديد جاهز", "A new version is ready")).font(.subheadline).foregroundColor(.gray)
                switch phase {
                case .checking:
                    ProgressView().padding(.top, 6)
                case .update(let ver, let url):
                    Button { UIApplication.shared.open(url) } label: {
                        Text(tr("تحديث", "Update")).font(.headline).foregroundColor(.black).frame(maxWidth: .infinity).padding(12).background(Color.accent).cornerRadius(12)
                    }
                    Text(tr("الإصدار الحالي ", "Current ") + LicenseMgr.appVersion + tr(" ← المطلوب ", " → required ") + ver).font(.footnote).foregroundColor(.gray)
                case .failed:
                    Text(tr("تأكد من الإنترنت وحاول تاني", "Check your internet and try again")).font(.footnote).foregroundColor(.neonRed)
                    Button { Task { await check() } } label: {
                        Text(tr("إعادة المحاولة", "Retry")).font(.headline).foregroundColor(.black).frame(maxWidth: .infinity).padding(12).background(Color.accent).cornerRadius(12)
                    }
                }
            }.padding(24).frame(maxWidth: 460)
        }
        .task { await check() }
    }
}
