import SwiftUI
import AVKit
import AVFoundation

final class PlayerModel: ObservableObject {
    let player = AVPlayer()
    @Published var failed = false
    private var timeObs: Any?
    private var statusObs: NSKeyValueObservation?
    var current: PlayReq?
    var onEnd: (() -> Void)?

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        timeObs = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 10, preferredTimescale: 1), queue: .main) { [weak self] _ in self?.saveNow() }
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            guard let self = self, let r = self.current else { return }
            AppState.shared.saveProgress(r, pos: 0, dur: 0)
            self.onEnd?()
        }
    }
    func saveNow() {
        guard let r = current, let item = player.currentItem else { return }
        let d = item.duration.seconds
        AppState.shared.saveProgress(r, pos: player.currentTime().seconds, dur: d.isFinite ? d : 0)
    }
    func load(_ req: PlayReq) {
        saveNow()
        current = req; failed = false
        guard let url = URL(string: req.url) else { failed = true; return }
        let item = AVPlayerItem(url: url)
        statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            if it.status == .failed { DispatchQueue.main.async { self?.failed = true } }
        }
        player.replaceCurrentItem(with: item)
        if req.startSec > 0 && !req.live { player.seek(to: CMTime(seconds: req.startSec, preferredTimescale: 1)) }
        player.play()
    }
    func stop() { saveNow(); player.pause(); player.replaceCurrentItem(with: nil) }
}

struct AVPlayerControllerView: UIViewControllerRepresentable {
    let player: AVPlayer
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.allowsPictureInPicturePlayback = true
        return vc
    }
    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {}
}

struct PlayerScreen: View {
    let queue: [PlayReq]
    @State var index: Int
    @Environment(\.presentationMode) var pm
    @StateObject private var model = PlayerModel()

    var req: PlayReq { queue[index] }
    var isEp: Bool { req.key.hasPrefix("ep:") }

    func go(_ i: Int) { guard i >= 0 && i < queue.count else { return }; index = i; model.load(queue[i]) }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            AVPlayerControllerView(player: model.player).ignoresSafeArea()
            if req.audio {
                VStack(spacing: 12) { Text("📻").font(.system(size: 72)); Text(req.title).foregroundColor(.white).font(.title3) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false)
            }
            if model.failed {
                VStack(spacing: 10) {
                    Text(tr("تعذر التشغيل (قد يكون الصيغة MKV غير مدعومة على الآيفون)", "Playback failed (MKV is not supported on iPhone)")).foregroundColor(.white).multilineTextAlignment(.center)
                    Button(tr("إعادة المحاولة", "Retry")) { model.load(req) }.foregroundColor(.accent)
                }.padding().background(Color.black.opacity(0.7)).cornerRadius(12).frame(maxHeight: .infinity)
            }
            HStack {
                Button { model.stop(); pm.wrappedValue.dismiss() } label: {
                    Text("✕").font(.system(size: 18, weight: .bold)).foregroundColor(.white).padding(10).background(Color.black.opacity(0.6)).clipShape(Circle())
                }
                Spacer()
                if queue.count > 1 {
                    if index > 0 { navBtn(isEp ? tr("⏮ السابقة", "⏮ Prev") : "⏮") { go(index - 1) } }
                    if index < queue.count - 1 { navBtn(isEp ? tr("التالية ⏭", "Next ⏭") : "⏭") { go(index + 1) } }
                }
            }.padding(.horizontal, 12).padding(.top, 8)
        }
        .onAppear {
            model.onEnd = { if index < queue.count - 1 { go(index + 1) } }
            model.load(req)
        }
        .onDisappear { model.stop() }
        .statusBar(hidden: false)
    }

    func navBtn(_ t: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Text(t).font(.system(size: 15, weight: .semibold)).foregroundColor(.white).padding(.horizontal, 12).padding(.vertical, 8).background(Color.black.opacity(0.6)).cornerRadius(18) }
    }
}
