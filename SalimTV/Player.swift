import SwiftUI
import AVKit
import AVFoundation
import MobileVLCKit

final class PlayerModel: ObservableObject {
    let player = AVPlayer()
    @Published var failed = false
    @Published var useVLC = false
    @Published var reconnectMsg: String? = nil
    // Volume boost (VLC path only): multiplies the slider volume, capped at 200%.
    // AVPlayer cannot exceed 100% on iOS, so the boost button shows only for VLC.
    @Published var boostIx = 0
    let boostMults: [Double] = [1, 1.5, 2]
    var baseVol: Double = 1
    var boostLabel: String { let m = boostMults[boostIx]; return m == 1 ? "1x" : (m == 1.5 ? "1.5x" : "2x") }
    func applyVolume() {
        if useVLC { vlc.player.audio?.volume = Int32((baseVol * boostMults[boostIx] * 100).rounded()) }
        else { player.volume = Float(baseVol) }
    }
    func cycleBoost() -> String {
        boostIx = (boostIx + 1) % boostMults.count
        applyVolume()
        return tr("رفع الصوت: ", "Boost: ") + boostLabel
    }
    func nudgeVolume(_ d: Double) -> Double {
        baseVol = min(1, max(0, baseVol + d))
        applyVolume()
        return baseVol
    }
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
        boostIx = 0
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
    @State private var playing = true
    @State private var locked = false
    @State private var lockHint = false
    @State private var edgeVol: Double = -1
    @State private var edgeBri: Double = -1
    @State private var dragLast: CGFloat = 0
    @State private var dragRight = false
    private let tick = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    // Show the bars and hide them again after 10 seconds without a touch.
    func poke() {
        controls = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if !Task.isCancelled { await MainActor.run { controls = false } }
        }
    }
    // Tap rule: bar visible -> hide it; bar hidden -> show it only. Play/pause lives on the bar button.
    func screenTap() {
        if locked { lockHint = true; Task { try? await Task.sleep(nanoseconds: 2_500_000_000); await MainActor.run { lockHint = false } } }
        else if controls { controls = false; hideTask?.cancel() }
        else { poke() }
    }
    func bumpVol(_ v: Double) { edgeVol = v; Task { try? await Task.sleep(nanoseconds: 1_200_000_000); await MainActor.run { if edgeVol == v { edgeVol = -1 } } } }
    func bumpBri(_ v: Double) { edgeBri = v; Task { try? await Task.sleep(nanoseconds: 1_200_000_000); await MainActor.run { if edgeBri == v { edgeBri = -1 } } } }
    func adjustVolume(_ d: Double) {
        if !model.useVLC && model.boostIx == 0 {
            // keep baseVol in sync with the current players before nudging
            model.baseVol = Double(model.player.volume)
        } else if model.useVLC {
            let raw = Double(model.vlc.player.audio?.volume ?? 100) / 100.0
            model.baseVol = min(1, raw / model.boostMults[model.boostIx])
        }
        let nv = model.nudgeVolume(d)
        say(tr("الصوت ", "Volume ") + "\(Int(nv * 100))%"); bumpVol(nv)
    }
    func adjustBrightness(_ d: Double) {
        let nv = min(1, max(0.02, Double(UIScreen.main.brightness) + d))
        UIScreen.main.brightness = CGFloat(nv)
        say(tr("السطوع ", "Brightness ") + "\(Int(nv * 100))%"); bumpBri(nv)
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
        GeometryReader { geo in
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
                GlassOrb(size: 40, action: { locked = true; controls = false; hideTask?.cancel(); lockHint = false }) {
                    Text("🔒").font(.system(size: 15))
                }
                if !req.live {
                    GlassOrb(size: 40, action: { if let r = model.current { downloadVideo(r) { say($0) } }; poke() }) {
                        Text("⬇").font(.system(size: 15))
                    }
                }
                Spacer()
            }.padding(.horizontal, 12).padding(.top, 8)
            .opacity(controls && !locked ? 1 : 0).allowsHitTesting(controls && !locked)
            .animation(.easeInOut(duration: 0.15), value: controls)
            // Center glass controls: -10 / play-pause / +10, appear and hide with the bar
            HStack {
                if !req.live { GlassOrb(size: 52, action: { model.jumpBy(-10); poke() }) { Text("⏪ 10").font(.system(size: 13, weight: .bold)).foregroundColor(.white) } }
                Spacer()
                GlassOrb(size: 74, action: { model.togglePlay(); poke() }) { Text(playing ? "⏸" : "▶").font(.system(size: 28, weight: .bold)).foregroundColor(.white) }
                Spacer()
                if !req.live { GlassOrb(size: 52, action: { model.jumpBy(10); poke() }) { Text("10 ⏩").font(.system(size: 13, weight: .bold)).foregroundColor(.white) } }
            }
            .padding(.horizontal, 56)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(controls && !locked && !model.failed ? 1 : 0).allowsHitTesting(controls && !locked && !model.failed)
            .animation(.easeInOut(duration: 0.15), value: controls)
            // Locked: only the unlock orb shows on tap
            if locked && lockHint {
                GlassOrb(size: 56, action: { locked = false; lockHint = false; poke() }) {
                    Text("🔓").font(.system(size: 22))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.leading, 24)
            }
            // Edge bars: right = volume (purple), left = brightness (gold)
            if edgeVol >= 0 {
                EdgeBar(frac: edgeVol, gold: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).padding(.trailing, 6).allowsHitTesting(false)
            }
            if edgeBri >= 0 {
                EdgeBar(frac: edgeBri, gold: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.leading, 6).allowsHitTesting(false)
            }
            if let f = flash {
                Text(f).foregroundColor(.white).font(.system(size: 18, weight: .semibold)).padding(12)
                    .background(Color.black.opacity(0.7)).cornerRadius(10).frame(maxHeight: .infinity, alignment: .top).padding(.top, 70).allowsHitTesting(false)
            }
            VStack {
                Spacer()
                PurpleBar(model: model, title: req.title, live: req.live, showPrev: queue.count > 1 && index > 0, showNext: queue.count > 1 && index < queue.count - 1, isEp: isEp,
                          onPrev: { go(index - 1) }, onNext: { go(index + 1) }, onFit: { cycleAspect() }, onRotate: { rotateScreen(); poke() }, onMsg: { say($0) }, poke: poke)
            }
            .opacity(controls && !locked ? 1 : 0).allowsHitTesting(controls && !locked)
            .animation(.easeInOut(duration: 0.15), value: controls)
        }
        .gesture(DragGesture(minimumDistance: 12).onChanged { v in
            if dragLast == 0 { dragRight = v.startLocation.x > geo.size.width / 2 }
            let d = Double(dragLast - v.translation.height) / Double(geo.size.height) * 1.2
            dragLast = v.translation.height
            if abs(d) > 0.001 { if dragRight { adjustVolume(d) } else { adjustBrightness(d) } }
        }.onEnded { _ in dragLast = 0 })
        .onReceive(tick) { _ in playing = model.isPlayingNow }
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
