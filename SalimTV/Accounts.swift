import SwiftUI

struct AccountsSheet: View {
    @EnvironmentObject var st: AppState
    @State var adding = false
    @State var server = ""; @State var user = ""; @State var pass = ""
    @State var busy = false; @State var err = ""
    func host(_ s: String) -> String { s.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "") }
    var body: some View {
        ZStack {
            Color(red: 11/255, green: 12/255, blue: 18/255).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Text("+").font(.system(size: 22, weight: .bold)).foregroundColor(.neonGreen).frame(width: 40, height: 40)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.neonGreen, lineWidth: 1))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("إدارة الحسابات", "Accounts")).font(.system(size: 18, weight: .bold)).foregroundColor(.white)
                            Text(tr("أضف أكتر من حساب Xtream وبدّل بينهم", "Add more than one Xtream account and switch between them")).font(.caption).foregroundColor(.gray)
                        }
                        Spacer()
                        Button { st.showAccounts = false } label: { Image(systemName: "xmark").foregroundColor(.white).padding(8) }
                    }
                    ForEach(st.accounts) { a in
                        let on = a.id == st.activeId
                        HStack {
                            Button {
                                if !on { st.activate(a) }; st.showAccounts = false
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(a.user).font(.system(size: 16, weight: .bold)).foregroundColor(.white).lineLimit(1)
                                    Text(host(a.server)).font(.caption).foregroundColor(.gray).lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }.buttonStyle(.plain)
                            if on { Text(tr("نشط", "Active")).font(.caption).foregroundColor(.accent) }
                            Button { st.removeAccount(a.id); if st.accounts.isEmpty { st.showAccounts = false } } label: { Image(systemName: "trash").foregroundColor(.red).padding(8) }
                        }
                        .padding(14).background(on ? Color(red: 18/255, green: 49/255, blue: 58/255) : Color(red: 20/255, green: 20/255, blue: 24/255)).cornerRadius(14)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? Color.accent : Color.white.opacity(0.12), lineWidth: 1))
                    }
                    if !adding {
                        Button { adding = true } label: {
                            Text(tr("+ إضافة حساب", "+ Add account")).font(.headline).foregroundColor(.black).frame(maxWidth: .infinity).padding(12).background(Color.accent).cornerRadius(12)
                        }
                    } else {
                        TextField(tr("رابط السيرفر (http://host:port)", "Server URL (http://host:port)"), text: $server).autocapitalization(.none).disableAutocorrection(true).keyboardType(.URL).padding(12).background(Color.card).cornerRadius(12).foregroundColor(.white)
                        TextField(tr("اسم المستخدم", "Username"), text: $user).autocapitalization(.none).disableAutocorrection(true).padding(12).background(Color.card).cornerRadius(12).foregroundColor(.white)
                        SecureField(tr("كلمة المرور", "Password"), text: $pass).padding(12).background(Color.card).cornerRadius(12).foregroundColor(.white)
                        if !err.isEmpty { Text(err).foregroundColor(.neonRed).font(.footnote) }
                        Button {
                            busy = true; err = ""
                            Task {
                                let e = await st.login(server: server, user: user, pass: pass)
                                await MainActor.run { busy = false; if let e = e { err = e } else { st.showAccounts = false } }
                            }
                        } label: {
                            Text(busy ? "..." : tr("اتصال وحفظ", "Connect and save")).font(.headline).foregroundColor(.black).frame(maxWidth: .infinity).padding(12).background(Color.accent).cornerRadius(12)
                        }.disabled(busy || server.isEmpty || user.isEmpty || pass.isEmpty)
                    }
                }.padding(18)
            }
        }
        .onAppear { adding = st.accounts.isEmpty }
    }
}
