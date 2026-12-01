import SwiftUI
import AVKit
import AVFoundation
import MobileVLCKit

final class PlayerModel: ObservableObject {
    let player = AVPlayer()
    @Published var failed = false
    @Published var useVLC = false
    @Published var reconnectMsg: String? = nil
    private var reconnectCount = 0
    private var reconnectTask: Task<Void, Never>? = nil
    private var stableTask: Task<Void, Never>? = nil
    private var tcObs: NSKeyValueObservation?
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
        vlc.onEnd = { [weak self] in guard let self = self, let r = self.current else { return }; if r.live { self.scheduleReconnect() } else { AppState.shared.saveProgress(r, pos: 0, dur: 0); self.onEnd?() } }
        vlc.onFail = { [weak self] in guard let self = self else { return }; if self.current?.live == true { self.scheduleReconnect() } else { self.failed = true } }
        vlc.onPlaying = { [weak self] in self?.notePlaying() }
        tcObs = player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
            DispatchQueue.main.async { if p.timeControlStatus == .playing { self?.notePlaying() } }
        }
        timeObs = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 10, preferredTimescale: 1), queue: .main) { [weak self] _ in self?.saveNow() }
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            guard let self = self, let r = self.current else { return }
            if r.live { self.scheduleReconnect() } else { AppState.shared.saveProgress(r, pos: 0, dur: 0); self.onEnd?() }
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
        reconnectTask?.cancel(); stableTask?.cancel()
        reconnectCount = 0; reconnectMsg = nil
        begin(req)
    }
    private func begin(_ req: PlayReq) {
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
        guard attemptIx < attempts.count, let req = current else {
            if current?.live == true { scheduleReconnect() } else { failed = true }
            return
        }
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
    func stop() { reconnectTask?.cancel(); stableTask?.cancel(); reconnectMsg = nil; reconnectCount = 0; saveNow(); gen += 1; player.pause(); player.replaceCurrentItem(with: nil); vlc.stop() }

    // Live auto-reconnect: when a live stream ends or fails by itself, restart the same
    // channel automatically, up to 3 tries, with a reconnecting message. Live only.
    func scheduleReconnect() {
        guard let r = current, r.live else { return }
        reconnectTask?.cancel()
        if reconnectCount >= 3 {
            reconnectMsg = tr("تعذر إعادة الاتصال تلقائياً، اضغط على القناة مرة أخرى", "Could not reconnect, tap the channel again")
            reconnectTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 7_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run { self?.reconnectMsg = nil; self?.failed = true }
            }
            return
        }
        reconnectCount += 1
        let n = reconnectCount
        reconnectMsg = tr("جاري إعادة الاتصال", "Reconnecting") + "... (\(n)/3)"
        reconnectTask = Task { [weak self] in
            let delays: [UInt64] = [1, 3, 6]
            try? await Task.sleep(nanoseconds: delays[min(n - 1, 2)] * 1_000_000_000)
            guard !Task.isCancelled, let self = self else { return }
            await MainActor.run { self.begin(r) }
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            guard !Task.isCancelled else { return }
            let playing = await MainActor.run { self.useVLC ? self.vlc.playing : (self.player.timeControlStatus == .playing) }
            if !playing { await MainActor.run { self.scheduleReconnect() } }
        }
    }

    // Playback resumed: clear the message, and reset the try counter after 30s of stable play.
    func notePlaying() {
        guard current?.live == true else { return }
        if reconnectMsg != nil { reconnectMsg = nil }
        stableTask?.cancel()
        stableTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.reconnectCount = 0 }
        }
    }
}

final class VCHolder { weak var vc: AVPlayerViewController? }

func avGravity(_ mode: Int) -> AVLayerVideoGravity {
    switch mode { case 1: return .resize; case 2: return .resizeAspectFill; default: return .resizeAspect }
}

struct AVPlayerControllerView: UIViewControllerRepresentable {
    let player: AVPlayer
    let holder: VCHolder
    var onTap: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap) }
    final class Coordinator: NSObject {
        let onTap: () -> Void
        init(onTap: @escaping () -> Void) { self.onTap = onTap }
        @objc func tapped(_ g: UITapGestureRecognizer) { if g.state == .ended { onTap() } }
    }
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.videoGravity = avGravity(UserDefaults.standard.integer(forKey: "resize"))
        vc.allowsPictureInPicturePlayback = true
        if #available(iOS 14.2, *) { vc.canStartPictureInPictureAutomaticallyFromInline = true }
        vc.entersFullScreenWhenPlaybackBegins = false
        vc.showsPlaybackControls = false   // our own purple bar replaces Apple's controls
        let g = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        g.cancelsTouchesInView = false
        vc.view.addGestureRecognizer(g)
        holder.vc = vc
        return vc
    }
    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {}
}

struct PlayerScreen: View {
    let queue: [PlayReq]
    @State var index: Int
    @Environment(\.presentationMode) var pm
    @StateObject private var model = PlayerModel()
    @State private var holder = VCHolder()
    @State private var controls = true
    @State private var hideTask: Task<Void, Never>? = nil
    @State private var aspect = UserDefaults.standard.integer(forKey: "resize")
    @State private var flash: String? = nil

    // Show the bars and hide them again after 5 seconds without a touch.
    func poke() {
        controls = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled { await MainActor.run { controls = false } }
        }
    }
    // Tap rule: bar visible -> hide it; bar hidden -> toggle play, and when that pauses show the bar again.
    func screenTap() {
        if controls { controls = false; hideTask?.cancel() }
        else { let was = model.isPlayingNow; model.togglePlay(); if was { poke() } }
    }
    func say(_ t: String) { flash = t; Task { try? await Task.sleep(nanoseconds: 2_000_000_000); await MainActor.run { if flash == t { flash = nil } } } }
    func cycleAspect() {
        aspect = (aspect + 1) % 3
        UserDefaults.standard.set(aspect, forKey: "resize")
        holder.vc?.videoGravity = avGravity(aspect)
        model.vlc.setAspect(aspect)
        say(aspectLabel); poke()
    }
    var aspectLabel: String {
        switch aspect { case 1: return tr("ملء", "Fill"); case 2: return tr("تكبير", "Zoom"); default: return tr("احتواء", "Fit") }
    }

    var req: PlayReq { queue[index] }
    var isEp: Bool { req.key.hasPrefix("ep:") }

    func go(_ i: Int) { guard i >= 0 && i < queue.count else { return }; index = i; model.load(queue[i]) }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            if model.useVLC {
                VLCSurface(model: model.vlc).ignoresSafeArea()
                Color.clear.contentShape(Rectangle()).onTapGesture { screenTap() }
            } else { AVPlayerControllerView(player: model.player, holder: holder, onTap: screenTap).ignoresSafeArea() }
            if req.audio {
                VStack(spacing: 12) { Text("📻").font(.system(size: 72)); Text(req.title).foregroundColor(.white).font(.title3) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false)
            }
            if let m = model.reconnectMsg {
                Text(m).foregroundColor(.white).font(.system(size: 16, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color.black.opacity(0.7)).cornerRadius(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 60).allowsHitTesting(false)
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
            }.padding(.horizontal, 12).padding(.top, 8)
            .opacity(controls ? 1 : 0).allowsHitTesting(controls)
            .animation(.easeInOut(duration: 0.15), value: controls)
            if let f = flash {
                Text(f).foregroundColor(.white).font(.system(size: 18, weight: .semibold)).padding(12)
                    .background(Color.black.opacity(0.7)).cornerRadius(10).frame(maxHeight: .infinity, alignment: .top).padding(.top, 70).allowsHitTesting(false)
            }
            VStack {
                Spacer()
                PurpleBar(model: model, title: req.title, live: req.live, showPrev: queue.count > 1 && index > 0, showNext: queue.count > 1 && index < queue.count - 1, isEp: isEp,
                          onPrev: { go(index - 1) }, onNext: { go(index + 1) }, onFit: { cycleAspect() }, onRotate: { rotateScreen(); poke() }, onMsg: { say($0) }, poke: poke)
            }
            .opacity(controls ? 1 : 0).allowsHitTesting(controls)
            .animation(.easeInOut(duration: 0.15), value: controls)
        }
        .onAppear {
            poke()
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
