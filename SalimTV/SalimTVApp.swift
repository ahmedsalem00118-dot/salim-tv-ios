import SwiftUI

@main
struct SalimTVApp: App {
    @StateObject private var st = AppState.shared
    @StateObject private var lic = LicenseMgr.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(st).task { lic.start() }.preferredColorScheme(.dark)
                .environment(\.layoutDirection, st.lang == "ar" ? .rightToLeft : .leftToRight)
                .onChange(of: phase) { p in
                    if p == .background { st.lockNow() }
                    if p == .active { Task { await st.refreshAccount() }; lic.foreground() }
                }
        }
    }
}

struct PlayRoute: Identifiable { let id = UUID(); let queue: [PlayReq]; let index: Int }

struct RootView: View {
    @EnvironmentObject var st: AppState
    @ObservedObject var lic = LicenseMgr.shared
    var body: some View {
        if lic.blocking { LicenseGateView() } else {
            VStack(spacing: 0) {
                if lic.bannerVisible { TrialBanner() }
                if st.api == nil { LoginView() } else { MainTabs().id(st.activeId) }
            }.background(Color.bg)
        }
    }
}

struct LoginView: View {
    @EnvironmentObject var st: AppState
    @State var server = ""; @State var user = ""; @State var pass = ""
    @State var busy = false; @State var err = ""
    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            VStack(spacing: 14) {
                NeonLogo(size: 44)
                Text(tr("تسجيل الدخول (Xtream)", "Xtream login")).foregroundColor(.gray)
                field(tr("رابط السيرفر (http://host:port)", "Server URL (http://host:port)"), $server, secure: false)
                field(tr("اسم المستخدم", "Username"), $user, secure: false)
                field(tr("كلمة المرور", "Password"), $pass, secure: true)
                if !err.isEmpty { Text(err).foregroundColor(.neonRed).font(.footnote) }
                Button {
                    busy = true; err = ""
                    Task { let e = await st.login(server: server, user: user, pass: pass); await MainActor.run { busy = false; if let e = e { err = e } } }
                } label: {
                    Text(busy ? "..." : tr("دخول", "Login")).font(.headline).foregroundColor(.black).frame(maxWidth: .infinity).padding(12).background(Color.accent).cornerRadius(12)
                }.disabled(busy || server.isEmpty || user.isEmpty || pass.isEmpty)
            }.padding(24).frame(maxWidth: 460)
        }
    }
    func field(_ ph: String, _ b: Binding<String>, secure: Bool) -> some View {
        Group { if secure { SecureField(ph, text: b) } else { TextField(ph, text: b).autocapitalization(.none).disableAutocorrection(true) } }
            .padding(12).background(Color.card).cornerRadius(12).foregroundColor(.white)
    }
}

struct MainTabs: View {
    @EnvironmentObject var st: AppState
    @State var play: PlayRoute? = nil
    @State var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            HomeView(play: $play, goTab: { tab = $0 }).tabItem { Label(tr("الرئيسية", "Home"), systemImage: "house") }.tag(0)
            if !st.hidden("sec:live") { SectionView(kind: "live", play: $play).tabItem { Label(tr("مباشر", "Live"), systemImage: "tv") }.tag(1) }
            if !st.hidden("sec:vod") { SectionView(kind: "vod", play: $play).tabItem { Label(tr("أفلام", "Movies"), systemImage: "film") }.tag(2) }
            if !st.hidden("sec:series") { SectionView(kind: "series", play: $play).tabItem { Label(tr("مسلسلات", "Series"), systemImage: "rectangle.stack") }.tag(3) }
            if !st.hidden("sec:radio") { RadioView(play: $play).tabItem { Label(tr("راديو", "Radio"), systemImage: "dot.radiowaves.left.and.right") }.tag(4) }
            SettingsView().tabItem { Label(tr("الإعدادات", "Settings"), systemImage: "gearshape") }.tag(5)
        }
        .accentColor(.accent)
        .fullScreenCover(item: $play) { r in PlayerScreen(queue: r.queue, index: r.index) }
        .task { await st.refreshAccount() }
        .sheet(isPresented: $st.showAccounts) { AccountsSheet().environmentObject(st) }
    }
}
