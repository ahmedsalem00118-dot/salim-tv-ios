import SwiftUI

extension Color {
    static let bg = Color(red: 4/255, green: 6/255, blue: 21/255)
    static let card = Color(red: 14/255, green: 21/255, blue: 40/255)
    static let chip = Color(red: 17/255, green: 24/255, blue: 44/255)
    static let accent = Color(red: 34/255, green: 211/255, blue: 238/255)
    static let neonBlue = Color(red: 45/255, green: 156/255, blue: 255/255)
    static let neonRed = Color(red: 255/255, green: 59/255, blue: 92/255)
    static let neonGreen = Color(red: 57/255, green: 255/255, blue: 136/255)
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
                .background(selected ? accent : Color.chip).cornerRadius(14)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? accent : Color.white.opacity(0.12), lineWidth: 1))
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
    let item: Item
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                Color.card
                if let u = item.icon, let url = URL(string: u) {
                    AsyncImage(url: url) { ph in
                        switch ph { case .success(let img): img.resizable().scaledToFill(); default: Color.card }
                    }
                }
                if item.kind == "radio" { Text("📻").font(.system(size: 36)) }
            }
            .aspectRatio(0.68, contentMode: .fit).clipped().cornerRadius(10)
            Text(item.name).font(.system(size: 12)).foregroundColor(.white).lineLimit(2)
        }
    }
}
