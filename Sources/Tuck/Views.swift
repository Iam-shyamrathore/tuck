import AppKit
import AVFoundation
import SwiftUI

let accent = Color(hex: 0x9DB4FF)

/// Tuck, the fluffy mascot (made with open-bot-avatar), bundled as Mascot.png.
enum Mascot {
    static let image: NSImage? = Bundle.main.image(forResource: "Mascot")
        ?? NSImage(contentsOfFile: FileManager.default.currentDirectoryPath + "/Mascot.png")
}
private let spring = Animation.spring(response: 0.42, dampingFraction: 0.8)

// MARK: - Notch shape (flared top corners like the hardware notch)

struct NotchShape: Shape {
    var topR: CGFloat
    var botR: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(topR, botR) }
        set { topR = newValue.first; botR = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + topR, y: r.minY + topR), control: CGPoint(x: r.minX + topR, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + topR, y: r.maxY - botR))
        p.addQuadCurve(to: CGPoint(x: r.minX + topR + botR, y: r.maxY), control: CGPoint(x: r.minX + topR, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - topR - botR, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - topR, y: r.maxY - botR), control: CGPoint(x: r.maxX - topR, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - topR, y: r.minY + topR))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - topR, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Root

struct NotchRoot: View {
    @ObservedObject var m: AppModel
    @ObservedObject var focus: FocusTimer
    init(m: AppModel) { self.m = m; self.focus = m.focus }

    var body: some View {
        let size = m.expanded ? AppModel.expandedSize : m.collapsedSize
        let shape = NotchShape(topR: m.expanded ? 14 : 6, botR: m.expanded ? 30 : 12)
        ZStack(alignment: .top) {
            if m.expanded {
                ExpandedView(m: m)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            } else if focus.running {
                CollapsedFocus(focus: focus, notch: m.notch)
                    .transition(.opacity)
            } else {
                CollapsedIdle(shelf: m.shelf, notch: m.notch)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(Color.black)
        .clipShape(shape)
        .overlay(
            shape.stroke(Color.white.opacity(m.expanded ? 0.08 : 0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(m.expanded ? 0.45 : 0.25), radius: m.expanded ? 26 : 8, y: m.expanded ? 12 : 3)
        .modifier(DropIn(m: m))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(spring, value: m.expanded)
        .animation(spring, value: focus.running)
        .environment(\.colorScheme, .dark)
    }
}

/// Drop files onto the notch. Left out when rendering screenshots (the renderer can't draw it).
struct DropIn: ViewModifier {
    @ObservedObject var m: AppModel
    func body(content: Content) -> some View {
        if m.isSnapshot { content }
        else { content.onDrop(of: [.fileURL, .image, .url, .plainText], isTargeted: $m.dropTargeted) { m.handleDrop($0) } }
    }
}

struct CollapsedIdle: View {
    @ObservedObject var shelf: ShelfStore
    let notch: CGSize
    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 0) {
                Group {
                    if let mascot = Mascot.image {
                        Image(nsImage: mascot)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 15, height: 15)
                            .opacity(0.92)
                    } else {
                        Circle().fill(accent.opacity(0.85)).frame(width: 6, height: 6)
                    }
                }
                .frame(maxWidth: .infinity)
                Color.clear.frame(width: notch.width)
                Group {
                    if shelf.items.isEmpty {
                        Circle()
                            .fill(accent.opacity(0.55))
                            .frame(width: 5, height: 5)
                    } else {
                        Text("\(shelf.items.count)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(accent)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 6)
            .frame(height: notch.height)
            .frame(maxHeight: .infinity, alignment: .top)

            Capsule()
                .fill(accent.opacity(0.5))
                .frame(width: 28, height: 2)
                .padding(.bottom, 1.5)
        }
        .frame(height: notch.height + 4)
    }
}

struct CollapsedFocus: View {
    @ObservedObject var focus: FocusTimer
    let notch: CGSize
    var body: some View {
        HStack(spacing: 0) {
            Ring(progress: focus.progress, width: 2.2)
                .frame(width: 13, height: 13)
                .frame(maxWidth: .infinity)
            Color.clear.frame(width: notch.width)
            Text(focus.label)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
        }
        .frame(height: notch.height)
    }
}

// MARK: - Expanded

struct ExpandedView: View {
    @ObservedObject var m: AppModel
    var body: some View {
        VStack(spacing: 0) {
            Header(m: m).frame(height: max(m.notch.height, 30))
            Group {
                switch m.tab {
                case .shelf: ShelfView(store: m.shelf, m: m)
                case .clipboard: ClipsView(store: m.clips, m: m)
                case .notes: NotesView(store: m.notes, m: m)
                case .focus: FocusView(focus: m.focus)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }
}

struct Header: View {
    @ObservedObject var m: AppModel
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases, id: \.self) { t in
                IconButton(icon: t.icon, active: m.tab == t, help: t.title) { withAnimation(spring) { m.select(t) } }
            }
            Spacer(minLength: m.notch.width + 16)
            IconButton(icon: "folder", help: "Open the shelf folder in Finder") {
                NSWorkspace.shared.open(m.shelf.folder)
            }
            IconButton(icon: m.pinned ? "pin.fill" : "pin", active: m.pinned, help: "Keep open (⌃⌥T)") {
                m.pinned.toggle()
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 2)
    }
}

struct IconButton: View {
    let icon: String
    var active = false
    var help = ""
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(.white.opacity(active ? 1 : hover ? 0.8 : 0.45))
                .frame(width: 30, height: 24)
                .background(Capsule().fill(Color.white.opacity(active ? 0.13 : hover ? 0.07 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct DotGrid: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 16
            var y: CGFloat = step / 2
            while y < size.height {
                var x: CGFloat = step / 2
                while x < size.width {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6)), with: .color(.white.opacity(0.07)))
                    x += step
                }
                y += step
            }
        }
        .allowsHitTesting(false)
    }
}

struct Ring: View {
    var progress: Double
    var width: CGFloat = 3
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.16), lineWidth: width)
            Circle().trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(accent, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

// MARK: - Shelf

struct ShelfView: View {
    @ObservedObject var store: ShelfStore
    @ObservedObject var m: AppModel
    var body: some View {
        ZStack {
            DotGrid()
            if store.items.isEmpty {
                VStack(spacing: 8) {
                    if let mascot = Mascot.image {
                        Image(nsImage: mascot).resizable().frame(width: 74, height: 74)
                            .scaleEffect(m.dropTargeted ? 1.12 : 1)
                            .animation(.spring(response: 0.35, dampingFraction: 0.55), value: m.dropTargeted)
                    } else {
                        Image(systemName: "tray.and.arrow.down").font(.system(size: 26, weight: .light))
                    }
                    Text("Drop files, memes or text · ⌘V to paste")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(m.dropTargeted ? 0.9 : 0.4))
                }
            } else if m.isSnapshot {
                row.frame(maxWidth: .infinity, alignment: .leading).clipped()
            } else {
                ScrollView(.horizontal, showsIndicators: false) { row }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .foregroundColor(accent.opacity(m.dropTargeted ? 0.85 : 0))
                .padding(4)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    var row: some View {
        HStack(alignment: .center, spacing: 20) {
            ForEach(store.items) { ShelfTile(item: $0, store: store, m: m) }
        }
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .padding(.bottom, 20)
        .frame(maxHeight: .infinity)
    }
}

struct InlineVideoView: NSViewRepresentable {
    let url: URL
    let muted: Bool

    final class PlayerView: NSView {
        let playerLayer = AVPlayerLayer()
        var player: AVPlayer?
        var endObserver: NSObjectProtocol?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer = playerLayer
            playerLayer.videoGravity = .resizeAspectFill
        }
        required init?(coder: NSCoder) { fatalError() }

        func start(url: URL, muted: Bool) {
            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            p.isMuted = muted
            playerLayer.player = p
            player = p
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
            ) { [weak p] _ in
                p?.seek(to: .zero)
                p?.play()
            }
            p.play()
        }

        func stop() {
            if let o = endObserver { NotificationCenter.default.removeObserver(o); endObserver = nil }
            player?.pause()
            playerLayer.player = nil
            player = nil
        }

        deinit { stop() }
    }

    func makeNSView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.start(url: url, muted: muted)
        return v
    }

    func updateNSView(_ v: PlayerView, context: Context) {
        v.player?.isMuted = muted
    }

    static func dismantleNSView(_ v: PlayerView, coordinator: ()) {
        v.stop()
    }
}

struct Tape: View {
    var body: some View {
        Rectangle()
            .fill(Color(hex: 0xF4EEDC, alpha: 0.55))
            .frame(width: 46, height: 14)
            .rotationEffect(.degrees(-3))
            .shadow(color: .black.opacity(0.15), radius: 0.5)
    }
}

struct ShelfTile: View {
    let item: ShelfItem
    @ObservedObject var store: ShelfStore
    @ObservedObject var m: AppModel
    @ObservedObject private var thumbs = Thumbs.shared
    @State private var hover = false
    @State private var copied = false
    @State private var playing = false
    @State private var muted = false
    private let h: CGFloat = 132

    var url: URL? { store.url(item) }

    var body: some View {
        content
            .overlay(alignment: .top) { if item.kind != .note { Tape().offset(y: -7) } }
            .rotationEffect(.degrees(hover || playing ? 0 : item.tilt))
            .scaleEffect(hover ? 1.045 : 1)
            .shadow(color: .black.opacity(0.55), radius: hover ? 14 : 7, y: hover ? 9 : 4)
            .overlay(alignment: .topTrailing) {
                if hover {
                    Button {
                        playing = false
                        store.remove(item)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Color(white: 0.12)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.22)))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 8, y: -8)
                    .transition(.scale.combined(with: .opacity))
                    .help("Remove (goes to the Trash)")
                }
            }
            .overlay {
                if copied {
                    Image(systemName: "checkmark")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.black.opacity(0.65)))
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .onHover { h in withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { hover = h } }
            .onChange(of: m.expanded) { _, isOpen in if !isOpen { playing = false } }
            .onDisappear { playing = false }
            .onTapGesture(count: 2) { open() }
            .onTapGesture {
                if item.kind == .video && playing { playing = false }
                else { copy() }
            }
            .onDrag { provider() }
            .contextMenu {
                if item.kind == .video {
                    Button(playing ? "Pause" : "Play") { playing.toggle() }
                    Divider()
                }
                Button("Copy") { copy() }
                if url != nil {
                    Button("Open") { open() }
                    Button("Show in Finder") { reveal() }
                }
                Divider()
                Button("Remove") {
                    playing = false
                    store.remove(item)
                }
            }
            .help(item.kind == .note ? "Click to copy · drag out" : item.kind == .video ? "Click Play to watch · click tile to copy · double-click to open · drag out" : "Click to copy · double-click to open · drag out")
    }

    @ViewBuilder var content: some View {
        switch item.kind {
        case .note:
            Text(item.text ?? "")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(Color(hex: 0x2D2A20))
                .lineLimit(7)
                .padding(12)
                .frame(width: 132, height: h, alignment: .topLeading)
                .background(NoteColors.all[item.color % NoteColors.all.count])
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 12, bottomTrailingRadius: 3, topTrailingRadius: 2))
        case .image, .video:
            let img = url.flatMap { thumbs.image(for: $0, kind: item.kind) }
            let w = img.map { min(230, max(88, h * $0.size.width / max(1, $0.size.height))) } ?? h
            ZStack {
                if item.kind == .video, playing, let u = url {
                    InlineVideoView(url: u, muted: muted)
                } else if let img {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color.white.opacity(0.08)
                }
                if item.kind == .video {
                    if !playing || hover {
                        Button { playing.toggle() } label: {
                            Image(systemName: playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 13))
                                .foregroundColor(.white)
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(Color.black.opacity(0.55)))
                        }
                        .buttonStyle(.plain)
                        .help(playing ? "Pause" : "Play video")
                    }
                    if playing {
                        VStack {
                            Spacer()
                            HStack {
                                Spacer()
                                Button { muted.toggle() } label: {
                                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(.white)
                                        .frame(width: 24, height: 24)
                                        .background(Circle().fill(Color.black.opacity(0.6)))
                                }
                                .buttonStyle(.plain)
                                .padding(6)
                                .help(muted ? "Unmute" : "Mute")
                            }
                        }
                    }
                }
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 3))
        case .file:
            VStack(spacing: 8) {
                if let u = url { Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 54, height: 54) }
                Text(item.file ?? "")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .padding(10)
            .frame(width: 112, height: h)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.14)))
        }
    }

    func copy() {
        if item.kind == .note { Clipboard.write(text: item.text ?? "") }
        else if let u = url { Clipboard.write(file: u, isImage: item.kind == .image) }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { copied = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { withAnimation { copied = false } }
    }
    func open() { if let u = url { NSWorkspace.shared.open(u) } }
    func reveal() { if let u = url { NSWorkspace.shared.activateFileViewerSelecting([u]) } }
    func provider() -> NSItemProvider {
        if let u = url { return NSItemProvider(contentsOf: u) ?? NSItemProvider() }
        return NSItemProvider(object: (item.text ?? "") as NSString)
    }
}

// MARK: - Clipboard history

struct ClipsView: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var m: AppModel
    var body: some View {
        VStack(spacing: 8) {
            if store.clips.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: store.paused ? "pause.circle" : "doc.on.clipboard")
                        .font(.system(size: 24, weight: .light))
                    Text(store.paused ? "History paused" : "Copy anything — it lands here")
                        .font(.system(size: 12))
                }
                .foregroundColor(.white.opacity(0.4))
                Spacer()
            } else if m.isSnapshot {
                row.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).clipped()
            } else {
                ScrollView(.horizontal, showsIndicators: false) { row }.frame(maxHeight: .infinity)
            }
            HStack(spacing: 14) {
                SmallButton(icon: store.paused ? "play.fill" : "pause.fill", label: store.paused ? "Resume" : "Pause") { store.paused.toggle() }
                Spacer()
                if !store.clips.isEmpty { SmallButton(icon: "trash", label: "Clear") { store.clear() } }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
        }
    }

    var row: some View {
        HStack(spacing: 10) {
            ForEach(store.clips) { ClipCard(clip: $0, store: store, m: m) }
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }
}

struct SmallButton: View {
    let icon: String
    let label: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Label(label, systemImage: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.white.opacity(hover ? 0.85 : 0.45))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct ClipCard: View {
    let clip: Clip
    @ObservedObject var store: ClipboardStore
    @ObservedObject var m: AppModel
    @State private var hover = false
    @State private var copied = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(hover ? 0.11 : 0.07))
            if clip.kind == .text {
                Text(clip.text ?? "")
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.88))
                    .lineLimit(6)
                    .padding(11)
            } else if let u = store.url(clip), let img = NSImage(contentsOf: u) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 150, height: 128).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            if hover {
                HStack(spacing: 4) {
                    Spacer()
                    mini("pin", "Stick on the shelf") { stick() }
                    mini("xmark", "Forget") { store.remove(clip) }
                }
                .padding(6)
            }
            if copied {
                Image(systemName: "checkmark").font(.system(size: 18, weight: .semibold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.55)))
            }
        }
        .frame(width: 150, height: 128)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { hover = $0 }
        .onTapGesture {
            store.copy(clip)
            withAnimation { copied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { withAnimation { copied = false } }
        }
        .help("Click to copy again")
    }

    func mini(_ icon: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold)).foregroundColor(.white)
                .frame(width: 20, height: 20).background(Circle().fill(Color.black.opacity(0.7)))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    func stick() {
        if clip.kind == .text { m.shelf.add(text: clip.text ?? "") }
        else if let u = store.url(clip), let d = try? Data(contentsOf: u) { m.shelf.add(imageData: d) }
        withAnimation(spring) { m.select(.shelf) }
    }
}

// MARK: - Notes

struct NotesView: View {
    @ObservedObject var store: NotesStore
    @ObservedObject var m: AppModel
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06))
                if m.isSnapshot {
                    Text(store.text).font(.system(size: 13.5)).foregroundColor(.white.opacity(0.9))
                        .lineSpacing(3).padding(.horizontal, 15).padding(.vertical, 12)
                } else {
                    TextEditor(text: $store.text)
                        .font(.system(size: 13.5))
                        .foregroundColor(.white.opacity(0.9))
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                    if store.text.isEmpty {
                        Text("Jot it down…").font(.system(size: 13.5)).foregroundColor(.white.opacity(0.3))
                            .padding(.horizontal, 15).padding(.vertical, 8).allowsHitTesting(false)
                    }
                }
            }
            VStack(spacing: 6) {
                IconButton(icon: "pin", help: "Stick this note on the shelf") {
                    m.shelf.add(text: store.text)
                    store.text = ""
                    withAnimation(spring) { m.select(.shelf) }
                }
                IconButton(icon: "doc.on.doc", help: "Copy all") { Clipboard.write(text: store.text) }
            }
            .padding(.top, 4)
        }
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .padding(.top, 6)
        .padding(.bottom, 16)
    }
}

// MARK: - Focus

struct FocusView: View {
    @ObservedObject var focus: FocusTimer
    var body: some View {
        HStack(spacing: 34) {
            ZStack {
                Ring(progress: focus.progress, width: 5)
                Text(focus.label)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
            }
            .frame(width: 150, height: 150)

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 6) {
                    ForEach([15, 25, 50], id: \.self) { n in
                        Button { focus.set(minutes: n) } label: {
                            Text("\(n)m")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundColor(.white.opacity(focus.minutes == n ? 1 : 0.5))
                                .frame(width: 46, height: 26)
                                .background(Capsule().fill(Color.white.opacity(focus.minutes == n ? 0.14 : 0.05)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 10) {
                    Button { focus.running ? focus.pause() : focus.start() } label: {
                        Image(systemName: focus.running ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.black)
                            .frame(width: 46, height: 46)
                            .background(Circle().fill(accent))
                    }
                    .buttonStyle(.plain)
                    Button { focus.reset() } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white.opacity(0.7))
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
                HStack(spacing: 5) {
                    ForEach(0..<max(4, focus.today), id: \.self) { i in
                        Circle().fill(i < focus.today ? accent : Color.white.opacity(0.14)).frame(width: 7, height: 7)
                    }
                    Text("today").font(.system(size: 11)).foregroundColor(.white.opacity(0.4)).padding(.leading, 3)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 8)
    }
}
