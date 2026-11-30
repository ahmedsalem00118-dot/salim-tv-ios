import SwiftUI

struct OrderSheet: View {
    @EnvironmentObject var st: AppState
    @Environment(\.presentationMode) var pm
    let key: String
    let entries: [(String, String)]
    @State var ids: [String] = []
    var labels: [String: String] { Dictionary(uniqueKeysWithValues: entries.map { ($0.0, $0.1) }) }
    var body: some View {
        NavigationView {
            List {
                ForEach(ids, id: \.self) { id in Text(labels[id] ?? id) }
                    .onMove { from, to in ids.move(fromOffsets: from, toOffset: to); st.setOrder(key, ids) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationBarTitle(Text(tr("ترتيب التصنيفات", "Reorder categories")), displayMode: .inline)
            .navigationBarItems(leading: Button(tr("الترتيب الافتراضي", "Reset")) { st.resetOrder(key); ids = entries.map { $0.0 } },
                                trailing: Button(tr("تم", "Done")) { pm.wrappedValue.dismiss() })
        }
        .onAppear { ids = st.applyOrder(key, entries.map { $0.0 }) { $0 } }
    }
}

struct PinSheet: View {
    @EnvironmentObject var st: AppState
    @Environment(\.presentationMode) var pm
    enum Mode { case create, unlock }
    let mode: Mode
    @State var pin = ""; @State var pin2 = ""; @State var err = ""
    var body: some View {
        NavigationView {
            Form {
                SecureField(tr("الرقم السري (4 أرقام أو أكثر)", "PIN (4+ digits)"), text: $pin).keyboardType(.numberPad)
                if mode == .create { SecureField(tr("أعد كتابته", "Repeat PIN"), text: $pin2).keyboardType(.numberPad) }
                if !err.isEmpty { Text(err).foregroundColor(.red) }
                Button(mode == .create ? tr("حفظ", "Save") : tr("فتح", "Unlock")) {
                    if mode == .create {
                        if pin.count < 4 { err = tr("4 أرقام على الأقل", "At least 4 digits") }
                        else if pin != pin2 { err = tr("غير متطابق", "Does not match") }
                        else { st.setPin(pin); pm.wrappedValue.dismiss() }
                    } else {
                        if st.tryUnlock(pin) { pm.wrappedValue.dismiss() } else { err = tr("رقم خاطئ", "Wrong PIN") }
                    }
                }
            }
            .navigationBarTitle(Text(mode == .create ? tr("إنشاء رقم سري", "Create PIN") : tr("فتح القفل", "Unlock")), displayMode: .inline)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var st: AppState
    @State var pinSheet: PinSheet.Mode? = nil
    @ObservedObject var lic = LicenseMgr.shared
    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(tr("حالة الاشتراك", "Subscription"))) {
                    Text(lic.statusLine)
                    if !lic.isLifetime { Button(tr("إدخال كود تفعيل", "Enter activation code")) { lic.error = ""; lic.showEntry = true }.foregroundColor(.accent) }
                }
                Section(header: Text(tr("اللغة", "Language"))) {
                    Picker("", selection: $st.lang) { Text("العربية").tag("ar"); Text("English").tag("en") }.pickerStyle(.segmented)
                }
                Section(header: Text(tr("القفل بالرقم السري", "PIN lock"))) {
                    if !st.pinSet {
                        Button(tr("إنشاء رقم سري", "Create PIN")) { pinSheet = .create }
                    } else {
                        if st.unlocked {
                            Button(tr("🔒 قفل الآن", "🔒 Lock now")) { st.lockNow() }
                            ForEach([("sec:live", tr("مباشر", "Live")), ("sec:vod", tr("أفلام", "Movies")), ("sec:series", tr("مسلسلات", "Series")), ("sec:radio", tr("راديو", "Radio")), ("adult", tr("محتوى للكبار", "Adult content"))], id: \.0) { k in
                                Toggle(tr("إخفاء: ", "Hide: ") + k.1, isOn: Binding(get: { st.isLocked(k.0) }, set: { _ in st.toggleLock(k.0) }))
                            }
                            Button(tr("إزالة الرقم السري", "Remove PIN")) { st.removePin() }.foregroundColor(.red)
                        } else { Button(tr("🔓 فتح بالرقم السري", "🔓 Unlock with PIN")) { pinSheet = .unlock } }
                    }
                }
                Section {
                    if let a = st.acct { Text(a.exp.map { tr("ينتهي الاشتراك: ", "Expires: ") + Date(timeIntervalSince1970: $0).formatted(date: .numeric, time: .omitted) } ?? tr("بدون تاريخ انتهاء", "No expiry date")) }
                    Button(tr("👥 إدارة الحسابات", "👥 Accounts")) { st.showAccounts = true }.foregroundColor(.accent)
                    Button(tr("تسجيل خروج من هذا الحساب", "Log out of this account")) { st.logout() }.foregroundColor(.red)
                    Text("Salim TV iOS 1.0").foregroundColor(.gray)
                }
            }
            .navigationBarTitle(Text(tr("الإعدادات", "Settings")), displayMode: .inline)
        }
        .navigationViewStyle(.stack)
        .sheet(item: Binding(get: { pinSheet.map { PinMode(mode: $0) } }, set: { pinSheet = $0?.mode })) { m in PinSheet(mode: m.mode) }
    }
}
struct PinMode: Identifiable { let mode: PinSheet.Mode; var id: Int { mode == .create ? 0 : 1 } }
