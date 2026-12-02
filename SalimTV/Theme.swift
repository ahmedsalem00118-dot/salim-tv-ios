import SwiftUI

extension Color {
    // Cappuccino palette (matches web v23.1 and Android 2.25)
    static let bg = Color(red: 53/255, green: 41/255, blue: 35/255)          // #352923
    static let card = Color(red: 58/255, green: 44/255, blue: 38/255)        // #3A2C26
    static let chip = Color(red: 49/255, green: 38/255, blue: 32/255)        // #312620
    static let accent = Color(red: 191/255, green: 147/255, blue: 102/255)   // #BF9366
    static let purpleTop = Color(red: 201/255, green: 164/255, blue: 128/255)  // #C9A480 (was purple; name kept for shared modifiers)
    static let purpleBot = Color(red: 176/255, green: 134/255, blue: 90/255)   // #B0865A
    static let purpleEdge = Color(red: 71/255, green: 54/255, blue: 46/255)    // #47362E
    static let headerBtn = Color(red: 62/255, green: 48/255, blue: 41/255)   // #3E3029
    static let glassBot = Color(red: 43/255, green: 33/255, blue: 28/255)    // #2B211C
    static let panelTitle = Color(red: 209/255, green: 177/255, blue: 146/255) // #D1B192
    static let muted = Color(red: 204/255, green: 170/255, blue: 135/255)    // #CCAA87
    static let secText = Color(red: 156/255, green: 147/255, blue: 139/255)  // #9C938B
    static let neonBlue = Color(red: 45/255, green: 156/255, blue: 255/255)
    static let neonRed = Color(red: 199/255, green: 107/255, blue: 119/255)  // #C76B77 dusty rose
    static let neonGreen = Color(red: 57/255, green: 255/255, blue: 136/255)
    static let orange = Color(red: 193/255, green: 151/255, blue: 109/255)   // #C1976D (secondary)
    static let orangeText = Color(red: 26/255, green: 18/255, blue: 0/255)   // #1A1200 text on accent
    static let seekTrack = Color(red: 111/255, green: 90/255, blue: 75/255)  // #6F5A4B
    static let seekPlayed = Color(red: 226/255, green: 185/255, blue: 138/255) // #E2B98A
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
