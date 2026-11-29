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
        setAspect(UserDefaults.standard.integer(forKey: "resize"))
        if startSec > 0 && !live {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.player.time = VLCTime(int: Int32(startSec * 1000)) }
        }
    }
    func stop() { player.stop(); player.media = nil; playing = false }

    // Screen size: 0 = fit (contain), 1 = fill (stretch), 2 = zoom (center-crop)
    func setAspect(_ mode: Int) {
        switch mode {
        case 1:
            let b = UIScreen.main.bounds
            let a = max(b.width, b.height) / max(min(b.width, b.height), 1)
            player.videoCropGeometry = nil
            player.videoAspectRatio = ("\(Int((a * 100).rounded())):100" as NSString)
        case 2:
            player.videoAspectRatio = nil
            let vs = player.videoSize
            guard vs.width > 1, vs.height > 1 else { return }
            let b = UIScreen.main.bounds
            let target = max(b.width, b.height) / max(min(b.width, b.height), 1)
            let src = vs.width / vs.height
            var cw = vs.width, ch = vs.height
            if src > target { cw = vs.height * target } else { ch = vs.width / target }
            let x = (vs.width - cw) / 2, y = (vs.height - ch) / 2
            player.videoCropGeometry = ("\(Int(cw))x\(Int(ch))+\(Int(x))+\(Int(y))" as NSString)
        default:
            player.videoAspectRatio = nil
            player.videoCropGeometry = nil
        }
    }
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
    var show: Bool
    var poke: () -> Void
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
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { poke() })
        }
        .opacity(show ? 1 : 0)
        .allowsHitTesting(show)
        .animation(.easeInOut(duration: 0.15), value: show)
    }
}
