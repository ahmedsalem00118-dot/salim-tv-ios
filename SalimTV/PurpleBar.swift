import SwiftUI
import AVKit
import AVFoundation
import MobileVLCKit

// Unified controls for both players (system AVPlayer and VLC), same look as the Android bar.

extension PlayerModel {
    var posSec: Double {
        if useVLC { return vlc.posSec }
        let t = player.currentTime().seconds
        return t.isFinite ? t : 0
    }
    var durSec: Double {
        if useVLC { return vlc.durSec }
        let d = player.currentItem?.duration.seconds ?? 0
        return d.isFinite ? d : 0
    }
    var isPlayingNow: Bool { useVLC ? vlc.player.isPlaying : player.timeControlStatus != .paused }
    func togglePlay() {
        if useVLC { vlc.toggle() } else { if player.timeControlStatus == .paused { player.play() } else { player.pause() } }
    }
    func seekTo(_ s: Double) {
        let v = max(0, s)
        if useVLC { vlc.player.time = VLCTime(int: Int32(v * 1000)) }
        else { player.seek(to: CMTime(seconds: v, preferredTimescale: 600)) }
    }
    func jumpBy(_ d: Double) { seekTo(posSec + d) }

    /// Next audio track name, or nil when there is only one.
    func cycleAudio() -> String? {
        if useVLC {
            guard let idx = vlc.player.audioTrackIndexes as? [NSNumber], let names = vlc.player.audioTrackNames as? [String], idx.count > 1 else { return nil }
            let cur = vlc.player.currentAudioTrackIndex
            let i = idx.firstIndex { $0.int32Value == cur } ?? -1
            let n = (i + 1) % idx.count
            vlc.player.currentAudioTrackIndex = idx[n].int32Value
            return n < names.count ? names[n] : nil
        }
        guard let item = player.currentItem, let g = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible), g.options.count > 1 else { return nil }
        let cur = item.currentMediaSelection.selectedMediaOption(in: g)
        let i = g.options.firstIndex { $0 == cur } ?? -1
        let n = g.options[(i + 1) % g.options.count]
        item.select(n, in: g)
        return n.displayName
    }
    /// Next subtitle track name; "" means off; nil when there are none.
    func cycleSubs() -> String? {
        if useVLC {
            guard let idx = vlc.player.videoSubTitlesIndexes as? [NSNumber], let names = vlc.player.videoSubTitlesNames as? [String], idx.count > 1 else { return nil }
            let cur = vlc.player.currentVideoSubTitleIndex
            let i = idx.firstIndex { $0.int32Value == cur } ?? 0
            let n = (i + 1) % idx.count
            vlc.player.currentVideoSubTitleIndex = idx[n].int32Value
            let nm = n < names.count ? names[n] : ""
            return n == 0 ? "" : nm
        }
        guard let item = player.currentItem, let g = item.asset.mediaSelectionGroup(forMediaCharacteristic: .legible), !g.options.isEmpty else { return nil }
        let cur = item.currentMediaSelection.selectedMediaOption(in: g)
        if cur == nil { item.select(g.options[0], in: g); return g.options[0].displayName }
        let i = g.options.firstIndex { $0 == cur } ?? 0
        if i + 1 < g.options.count { item.select(g.options[i + 1], in: g); return g.options[i + 1].displayName }
        item.select(nil, in: g); return ""
    }
}


struct GlassOrb<Content: View>: View {
    var size: CGFloat
    let action: () -> Void
    @ViewBuilder let content: Content
    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(LinearGradient(colors: [Color.purpleTop.opacity(0.32), Color.purpleBot.opacity(0.32)], startPoint: .top, endPoint: .bottom))
                Circle().fill(LinearGradient(colors: [Color.white.opacity(0.26), Color.white.opacity(0)], startPoint: .top, endPoint: .center)).padding(4)
                Circle().stroke(LinearGradient(colors: [Color.white.opacity(0.8), Color.purpleEdge.opacity(0.35)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
                content
            }.frame(width: size, height: size).shadow(color: Color.black.opacity(0.35), radius: 4, y: 3)
        }.buttonStyle(.plain)
    }
}

struct EdgeBar: View {
    var frac: Double
    var gold: Bool
    var body: some View {
        ZStack(alignment: .bottom) {
            Capsule().fill(Color.black.opacity(0.35))
            Capsule().fill(LinearGradient(colors: gold ? [Color(red: 1, green: 0.91, blue: 0.66), Color(red: 1, green: 0.73, blue: 0.24)] : [Color.seekPlayed, Color.accent], startPoint: .top, endPoint: .bottom))
                .frame(height: 150 * CGFloat(min(1, max(0, frac))))
        }
        .frame(width: 8, height: 150)
        .overlay(Capsule().stroke(Color.white.opacity(0.45), lineWidth: 1))
    }
}

struct PBarButton: View {
    var label: String? = nil
    var round = false
    let action: () -> Void
    var content: AnyView? = nil
    var body: some View {
        Button(action: action) {
            Group {
                if let c = content { c } else { Text(label ?? "").font(.system(size: 14, weight: .semibold)).foregroundColor(.white).lineLimit(1) }
            }
            .frame(minWidth: round ? 34 : 44, minHeight: 30)
            .padding(.horizontal, round ? 0 : 10)
            .purple3D(round ? 17 : 12)
        }.buttonStyle(.plain)
    }
}

struct FitIcon: View {
    var body: some View {
        GeometryReader { g in
            let w = min(g.size.width, g.size.height); let l = w * 0.38
            Path { p in
                for (sx, sy) in [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)] {
                    let x = sx * w, y = sy * w
                    p.move(to: CGPoint(x: x + (sx == 0 ? l : -l), y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + (sy == 0 ? l : -l)))
                }
            }.stroke(Color.white, style: StrokeStyle(lineWidth: w * 0.12, lineCap: .round, lineJoin: .round))
        }.frame(width: 15, height: 15)
    }
}

struct CCIcon: View {
    var body: some View {
        Text("CC").font(.system(size: 9, weight: .heavy)).foregroundColor(.white)
            .padding(.horizontal, 3).padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white, lineWidth: 1.6))
    }
}

struct PurpleBar: View {
    @ObservedObject var model: PlayerModel
    let title: String
    let live: Bool
    let showPrev: Bool
    let showNext: Bool
    let isEp: Bool
    var onPrev: () -> Void
    var onNext: () -> Void
    var onFit: () -> Void
    var onRotate: () -> Void
    var onMsg: (String) -> Void
    var poke: () -> Void

    @State private var pos: Double = 0
    @State private var dur: Double = 0
    @State private var playing = true
    @State private var dragging = false
    @State private var sleepDlg = false
    @State private var sleepMin = 0
    @State private var sleepTxt = ""
    @State private var sleepTask: Task<Void, Never>? = nil
    private let tick = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    func fmt(_ s: Double) -> String { let t = Int(max(0, s)); return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, (t % 3600) / 60, t % 60) : String(format: "%02d:%02d", t / 60, t % 60) }

    func startDownload() {
        guard !live, let r = model.current else { return }
        downloadVideo(r, onMsg: onMsg); poke()
    }

    func setSleep(_ m: Int) {
        sleepTask?.cancel(); sleepMin = m
        if m <= 0 { onMsg(tr("مؤقت النوم: إيقاف", "Sleep timer: off")); return }
        onMsg(tr("مؤقت النوم \(m) دقيقة", "Sleep timer \(m) min"))
        sleepTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(m) * 60 * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { if model.isPlayingNow { model.togglePlay() }; sleepMin = 0; onMsg(tr("انتهى مؤقت النوم", "Sleep timer ended")) }
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(.white).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if !live {
                HStack(spacing: 8) {
                    Text(fmt(pos)).font(.system(size: 11, design: .monospaced)).foregroundColor(.white)
                    GeometryReader { g in
                        let frac = CGFloat(dur > 0 ? min(1, pos / dur) : 0)
                        let w = g.size.width * frac
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.seekTrack).frame(height: 14)
                            Capsule().fill(LinearGradient(colors: [Color.black.opacity(0.5), Color.clear], startPoint: .top, endPoint: .bottom)).frame(height: 14)
                            Capsule().fill(LinearGradient(colors: [Color.white.opacity(0.16), Color.clear], startPoint: .bottom, endPoint: .top)).frame(height: 14)
                            Capsule().fill(LinearGradient(colors: [Color.seekPlayed, Color(red: 217/255, green: 176/255, blue: 131/255)], startPoint: .top, endPoint: .bottom)).frame(width: w, height: 14)
                            Capsule().fill(LinearGradient(colors: [Color.white.opacity(0.35), Color.clear], startPoint: .top, endPoint: .bottom)).frame(width: max(w - 8, 0), height: 5).padding(.leading, 4).offset(y: 1)
                            Circle().fill(LinearGradient(colors: [Color.white, Color(red: 255/255, green: 243/255, blue: 230/255)], startPoint: .top, endPoint: .bottom))
                                .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 1.5))
                                .shadow(color: .black.opacity(0.5), radius: 2, x: 0, y: 1)
                                .frame(width: 15, height: 15)
                                .offset(x: max(w - 7.5, 0))
                        }
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                            guard dur > 0 else { return }
                            dragging = true; poke()
                            pos = Double(max(0, min(1, v.location.x / max(g.size.width, 1)))) * dur
                        }.onEnded { v in
                            guard dur > 0 else { dragging = false; return }
                            let t = Double(max(0, min(1, v.location.x / max(g.size.width, 1)))) * dur
                            model.seekTo(t); pos = t; dragging = false; poke()
                        })
                    }.frame(height: 32)
                    Text(fmt(dur)).font(.system(size: 11, design: .monospaced)).foregroundColor(.white)
                }.environment(\.layoutDirection, .leftToRight)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if showPrev { PBarButton(label: isEp ? tr("⏮ السابقة", "⏮ Prev") : "⏮", action: { onPrev() }) }
                    if showNext { PBarButton(label: isEp ? tr("التالية ⏭", "Next ⏭") : "⏭", action: { onNext() }) }
                    PBarButton(round: true, action: { onFit() }, content: AnyView(FitIcon()))
                    if UiFlags.showAudioTrackButton {
                        PBarButton(label: tr("صوت", "Audio"), action: {
                            onMsg(model.cycleAudio().map { tr("الصوت: ", "Audio: ") + $0 } ?? tr("لا يوجد صوت آخر", "No other audio")); poke()
                        })
                    }
                    if model.useVLC {
                        PBarButton(label: tr("صوت ", "Vol ") + model.boostLabel, action: {
                            onMsg(model.cycleBoost()); poke()
                        })
                    }
                    if UiFlags.showSubtitleButton {
                    PBarButton(round: true, action: {
                        if let r = model.cycleSubs() { onMsg(r.isEmpty ? tr("الترجمة: إيقاف", "Subtitles: off") : tr("الترجمة: ", "Subtitles: ") + r) } else { onMsg(tr("لا توجد ترجمة", "No subtitles")) }
                        poke()
                    }, content: AnyView(CCIcon()))
                    }
                    PBarButton(label: sleepMin > 0 ? "⏲ \(sleepMin)" : "⏲", round: sleepMin == 0, action: { sleepTxt = sleepMin > 0 ? "\(sleepMin)" : ""; sleepDlg = true; poke() })
                    if UiFlags.showRotateButton { PBarButton(label: "⟳", round: true, action: { onRotate() }) }
                }.padding(.bottom, 3)
            }
        }
        .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 14)
        .background(LinearGradient(colors: [Color.card, Color.glassBot], startPoint: .top, endPoint: .bottom))
        .onReceive(tick) { _ in
            playing = model.isPlayingNow
            if !dragging { pos = model.posSec }
            dur = model.durSec
        }
        .sheet(isPresented: $sleepDlg) {
            SleepPicker(txt: $sleepTxt, current: sleepMin) { m in sleepDlg = false; setSleep(m) }
        }
    }

}

struct SleepPicker: View {
    @Binding var txt: String
    let current: Int
    let done: (Int) -> Void
    var body: some View {
        VStack(spacing: 16) {
            Text(tr("مؤقت النوم (بالدقائق)", "Sleep timer (minutes)")).font(.headline).foregroundColor(.white)
            HStack(spacing: 10) {
                ForEach([15, 30, 60, 90], id: \.self) { m in
                    Button { done(m) } label: { Text("\(m)").font(.system(size: 17, weight: .bold)).foregroundColor(.white).frame(minWidth: 52, minHeight: 36).purple3D(12) }.buttonStyle(.plain)
                }
            }
            TextField(tr("اكتب الدقائق", "Type minutes"), text: $txt).keyboardType(.numberPad).multilineTextAlignment(.center)
                .padding(10).background(Color.chip).cornerRadius(10).foregroundColor(.white).frame(width: 160)
            HStack(spacing: 12) {
                Button { done(Int(txt.filter { $0.isNumber }.prefix(4)) ?? 0) } label: { Text(tr("تشغيل", "Start")).foregroundColor(.white).frame(minWidth: 80, minHeight: 36).purple3D(12) }.buttonStyle(.plain)
                Button { done(0) } label: { Text(tr("إيقاف", "Off")).foregroundColor(.white).frame(minWidth: 80, minHeight: 36).purple3D(12) }.buttonStyle(.plain)
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.glassBot.ignoresSafeArea())
    }
}


/// Saves the playing video into the app files. Used by the download button next to the lock in the player.
func downloadVideo(_ r: PlayReq, onMsg: @escaping (String) -> Void) {
    guard !r.live, let u = URL(string: r.url) else { return }
    onMsg(tr("بدأ التحميل", "Download started"))
    Task {
        do {
            let (tmp, _) = try await URLSession.shared.download(from: u)
            let ext = u.pathExtension.isEmpty ? "mp4" : u.pathExtension
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Downloads")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let bad = CharacterSet(charactersIn: "/:\\?%*|\"<>").union(.newlines)
            let nm = r.title.components(separatedBy: bad).joined(separator: " ")
            let dst = dir.appendingPathComponent((nm.isEmpty ? "video" : nm) + "." + ext)
            try? FileManager.default.removeItem(at: dst)
            try FileManager.default.moveItem(at: tmp, to: dst)
            await MainActor.run { onMsg(tr("تم التحميل في ملفات التطبيق", "Saved in the app files")) }
        } catch {
            await MainActor.run { onMsg(tr("تعذر التحميل", "Download failed")) }
        }
    }
}
