import SwiftUI

extension Color {
    static let bg = Color(red: 11/255, green: 18/255, blue: 48/255)
    static let card = Color(red: 15/255, green: 23/255, blue: 56/255)
    static let chip = Color(red: 10/255, green: 15/255, blue: 38/255)
    static let accent = Color(red: 139/255, green: 92/255, blue: 246/255)
    static let purpleTop = Color(red: 155/255, green: 109/255, blue: 255/255)
    static let purpleBot = Color(red: 109/255, green: 63/255, blue: 224/255)
    static let purpleEdge = Color(red: 44/255, green: 22/255, blue: 112/255)
    static let neonBlue = Color(red: 45/255, green: 156/255, blue: 255/255)
    static let neonRed = Color(red: 255/255, green: 59/255, blue: 92/255)
    static let neonGreen = Color(red: 57/255, green: 255/255, blue: 136/255)
    static let orange = Color(red: 255/255, green: 157/255, blue: 28/255)
    static let orangeText = Color(red: 26/255, green: 18/255, blue: 0/255)
}

struct NeonLogo: View {
    var size: CGFloat = 24
    static func letters() -> [(String, Color)] {
        let cols: [Color] = [.neonBlue, .neonRed, .neonGreen]
        var out: [(String, Color)] = []
        var k = 0
        for ch in "Salim TV" {
            if ch == " " { out.append((" ", .clear)) } else { out.append((String(ch), cols[k % 3])); k += 1 }
        }
        return out
    }
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(NeonLogo.letters().enumerated()), id: \.offset) { _, l in
                Text(l.0).font(.system(size: size, weight: .heavy)).foregroundColor(l.1).shadow(color: l.1, radius: 6)
            }
        }.environment(\.layoutDirection, .leftToRight)
    }
}

struct ChipView: View {
    let text: String; let selected: Bool; var accent: Color = .accent; let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(selected ? Color.clear : Color.chip).cornerRadius(20)
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(selected ? Color.clear : Color.white.opacity(0.12), lineWidth: 1))
                .modifier(ChipPurple(on: selected))
        }.buttonStyle(.plain)
    }
}

struct SearchField: View {
    @Binding var text: String; let placeholder: String
    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundColor(.gray)
            TextField(placeholder, text: $text).foregroundColor(.white).disableAutocorrection(true).autocapitalization(.none)
            if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.gray) } }
        }
        .padding(10).background(Color.card).cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accent.opacity(0.5), lineWidth: 1))
        .padding(.horizontal, 12)
    }
}

struct Poster: View {
    @EnvironmentObject var st: AppState
    let item: Item
    var isLive: Bool { item.kind == "live" || item.kind == "radio" }
    var rating: Int? {
        guard item.kind == "vod" || item.kind == "series", let r = Double(item.extra), r > 0 else { return nil }
        return min(10, Int(r.rounded()))
    }
    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Color(red: 11/255, green: 15/255, blue: 30/255)
                if let u = item.icon, let url = URL(string: u) {
                    AsyncImage(url: url) { ph in
                        switch ph {
                        case .success(let img): if isLive { img.resizable().scaledToFit().padding(12) } else { img.resizable().scaledToFill() }
                        default: Color.clear
                        }
                    }
                } else {
                    Text(item.kind == "live" ? "📺" : item.kind == "series" ? "🗂" : item.kind == "radio" ? "📻" : "🎬").font(.system(size: 22))
                        .frame(width: 44, height: 44).background(Color(red: 27/255, green: 34/255, blue: 54/255)).cornerRadius(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if let r = rating {
                    Text("★ \(r)/10").font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Color(red: 52/255, green: 152/255, blue: 219/255)).cornerRadius(6).padding(6)
                }
                if item.kind == "live" {
                    HStack { Spacer(); Button { st.toggleFav(item) } label: { Text(st.isFav(item) ? "★" : "☆").font(.system(size: 16)).foregroundColor(.orange).padding(6) } }
                }
            }
            .aspectRatio(isLive ? 1.1 : 0.72, contentMode: .fit).clipped()
            Text(item.name).font(.system(size: 12, weight: .bold)).foregroundColor(.white).lineLimit(2).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 34).padding(.horizontal, 6).padding(.vertical, 8)
        }
        .background(Color(red: 10/255, green: 15/255, blue: 38/255)).cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 27/255, green: 37/255, blue: 80/255), lineWidth: 1))
    }
}


/// Purple 3D look shared with the Android app: vertical gradient, darker bottom edge.
struct Purple3D: ViewModifier {
    var radius: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: radius).fill(Color.purpleEdge).offset(y: 3)
                    RoundedRectangle(cornerRadius: radius).fill(LinearGradient(colors: [.purpleTop, .purpleBot], startPoint: .top, endPoint: .bottom))
                }
            )
            .padding(.bottom, 3)
    }
}
extension View { func purple3D(_ radius: CGFloat = 14) -> some View { modifier(Purple3D(radius: radius)) } }

struct ChipPurple: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { if on { content.purple3D(20) } else { content } }
}
