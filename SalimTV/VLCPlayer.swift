import SwiftUI
import MobileVLCKit

final class VLCModel: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let player = VLCMediaPlayer()
    @Published var progress: Double = 0
    @Published var timeText = "00:00"
    @Published var lenText = "00:00"
    @Published var playing = false
    @Published var failed = false
    @Published var live = false
    var onEnd: (() -> Void)?
    var onFail: (() -> Void)?
    var onPlaying: (() -> Void)?
    var seeking = false

    override init() { super.init(); player.delegate = self }

    func start(url: String, startSec: Double, live: Bool) {
        self.live = live; failed = false; progress = 0
        guard let u = URL(string: url) else { failed = true; onFail?(); return }
        let media = VLCMedia(url: u)
        media.addOptions(["network-caching": 1500])
        player.media = media
        player.play()
        if startSec > 0 && !live {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.player.time = VLCTime(int: Int32(startSec * 1000)) }
        }
    }
    func stop() { player.stop(); player.media = nil; playing = false }
    func toggle() { if player.isPlaying { player.pause() } else { player.play() } }
    func jump(_ s: Int32) { if s > 0 { player.jumpForward(s) } else { player.jumpBackward(-s) } }
    func seek(_ f: Double) { player.position = Float(f) }
    var posSec: Double { Double(player.time.intValue) / 1000 }
    var durSec: Double { Double(player.media?.length.intValue ?? 0) / 1000 }

    func mediaPlayerStateChanged(_ aNotification: Notification) {
        DispatchQueue.main.async {
            self.playing = self.player.isPlaying
            switch self.player.state {
            case .error: self.failed = true; self.onFail?()
            case .ended: self.onEnd?()
            case .playing: self.onPlaying?()
            default: break
            }
        }
    }
    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        DispatchQueue.main.async {
            if !self.seeking { self.progress = Double(self.player.position) }
            self.timeText = self.player.time.stringValue ?? "00:00"
            self.lenText = self.player.media?.length.stringValue ?? "00:00"
        }
    }
}

struct VLCSurface: UIViewRepresentable {
    let model: VLCModel
    func makeUIView(context: Context) -> UIView {
        let v = UIView(); v.backgroundColor = .black
        model.player.drawable = v
        return v
    }
    func updateUIView(_ v: UIView, context: Context) {}
}

struct VLCControls: View {
    @ObservedObject var m: VLCModel
    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 6) {
                if !m.live {
                    Slider(value: Binding(get: { m.progress }, set: { m.progress = $0 }), in: 0...1, onEditingChanged: { e in
                        m.seeking = e; if !e { m.seek(m.progress) }
                    }).accentColor(.accent)
                    HStack { Text(m.timeText); Spacer(); Text(m.lenText) }.font(.caption).foregroundColor(.white)
                }
                HStack(spacing: 28) {
                    if !m.live { Button { m.jump(-10) } label: { Image(systemName: "gobackward.10").font(.title2) } }
                    Button { m.toggle() } label: { Image(systemName: m.playing ? "pause.fill" : "play.fill").font(.title) }
                    if !m.live { Button { m.jump(10) } label: { Image(systemName: "goforward.10").font(.title2) } }
                }.foregroundColor(.white)
            }.padding(12).background(Color.black.opacity(0.55)).cornerRadius(14).padding(.horizontal, 12).padding(.bottom, 24)
        }
    }
}
