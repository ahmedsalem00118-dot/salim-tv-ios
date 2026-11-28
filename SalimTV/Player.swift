import SwiftUI
import AVKit
import AVFoundation
import MobileVLCKit

final class PlayerModel: ObservableObject {
    let player = AVPlayer()
    @Published var failed = false
    @Published var useVLC = false
    let vlc = VLCModel()
    private var attempts: [(vlc: Bool, url: String, wait: Double)] = []
    private var attemptIx = 0
    private var gen = 0
    private var timeObs: Any?
    private var statusObs: NSKeyValueObservation?
    var current: PlayReq?
    var onEnd: (() -> Void)?

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        vlc.onEnd = { [weak self] in guard let self = self, let r = self.current else { return }; AppState.shared.saveProgress(r, pos: 0, dur: 0); self.onEnd?() }
        vlc.onFail = { [weak self] in self?.failed = true }
        timeObs = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 10, preferredTimescale: 1), queue: .main) { [weak self] _ in self?.saveNow() }
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            guard let self = self, let r = self.current else { return }
            AppState.shared.saveProgress(r, pos: 0, dur: 0)
            self.onEnd?()
        }
    }
    func saveNow() {
        guard let r = current else { return }
        if useVLC { AppState.shared.saveProgress(r, pos: vlc.posSec, dur: vlc.durSec); return }
        guard let item = player.currentItem else { return }
        let d = item.duration.seconds
        AppState.shared.saveProgress(r, pos: player.currentTime().seconds, dur: d.isFinite ? d : 0)
    }
    func load(_ req: PlayReq) {
        saveNow()
        player.pause(); player.replaceCurrentItem(with: nil); vlc.stop()
        current = req; failed = false; useVLC = false
        gen += 1; attemptIx = 0
        let ext = (req.url as NSString).pathExtension.lowercased()
        let friendly = ["mp4", "m4v", "mov", "m3u8", "m3u", "mp3", "aac", "m4a"]
        attempts = []
        if friendly.contains(ext) || req.audio { attempts.append((false, req.url, 15)) }
        if !req.live && !req.audio && (req.url.contains("/movie/") || req.url.contains("/series/")) && ext != "m3u8" {
            let base = (req.url as NSString).deletingPathExtension
            attempts.append((false, base + ".m3u8", 8))
        }
        attempts.append((true, req.url, 0))
        tryNext()
    }
    private func tryNext() {
        guard attemptIx < attempts.count, let req = current else { failed = true; return }
        let at = attempts[attemptIx]; attemptIx += 1
        let g = gen
        if at.vlc {
            useVLC = true
            vlc.start(url: at.url, startSec: req.live ? 0 : req.startSec, live: req.live)
            return
        }
        useVLC = false
        guard let url = URL(string: at.url) else { tryNext(); return }
        let item = AVPlayerItem(url: url)
        statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            if it.status == .failed { DispatchQueue.main.async { if self?.gen == g { self?.tryNext() } } }
        }
        player.replaceCurrentItem(with: item)
        if req.startSec > 0 && !req.live { player.seek(to: CMTime(seconds: req.startSec, preferredTimescale: 1)) }
        player.play()
        let ix = attemptIx
        DispatchQueue.main.asyncAfter(deadline: .now() + at.wait) { [weak self] in
            guard let self = self, self.gen == g, self.attemptIx == ix, !self.useVLC else { return }
            if item.status != .readyToPlay { self.player.pause(); self.tryNext() }
        }
    }
    func stop() { saveNow(); gen += 1; player.pause(); player.replaceCurrentItem(with: nil); vlc.stop() }
}

struct AVPlayerControllerView: UIViewControllerRepresentable {
    let player: AVPlayer
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.allowsPictureInPicturePlayback = true
        if #available(iOS 14.2, *) { vc.canStartPictureInPictureAutomaticallyFromInline = true }
        vc.entersFullScreenWhenPlaybackBegins = false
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
            if model.useVLC { VLCSurface(model: model.vlc).ignoresSafeArea(); VLCControls(m: model.vlc) } else { AVPlayerControllerView(player: model.player).ignoresSafeArea() }
            if req.audio {
                VStack(spacing: 12) { Text("📻").font(.system(size: 72)); Text(req.title).foregroundColor(.white).font(.title3) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false)
            }
            if model.failed {
                VStack(spacing: 10) {
                    Text(tr("تعذر التشغيل", "Playback failed")).foregroundColor(.white).multilineTextAlignment(.center)
                    Button(tr("إعادة المحاولة", "Retry")) { model.load(req) }.foregroundColor(.accent)
                }.padding().background(Color.black.opacity(0.7)).cornerRadius(12).frame(maxHeight: .infinity)
            }
            HStack {
                Button { model.stop(); pm.wrappedValue.dismiss() } label: {
                    Text("✕").font(.system(size: 18, weight: .bold)).foregroundColor(.white).padding(10).background(Color.black.opacity(0.6)).clipShape(Circle())
                }
                Spacer()
                navBtn("⟳ " + tr("تدوير", "Rotate")) { rotateScreen() }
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

func rotateScreen() {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    let land = scene?.interfaceOrientation.isLandscape ?? false
    if #available(iOS 16.0, *) {
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: land ? .portrait : .landscape)) { _ in }
    } else {
        UIDevice.current.setValue((land ? UIInterfaceOrientation.portrait : UIInterfaceOrientation.landscapeRight).rawValue, forKey: "orientation")
        UIViewController.attemptRotationToDeviceOrientation()
    }
}
