import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AVFoundation

// MARK: - Paths & helpers

enum Paths {
    static let root: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tuck", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static func dir(_ name: String) -> URL {
        let u = root.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static let shelf = dir("Shelf")
    static let clips = dir("Clipboard")
}

func uniqueURL(in dir: URL, name: String) -> URL {
    var url = dir.appendingPathComponent(name)
    let base = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension
    var i = 2
    while FileManager.default.fileExists(atPath: url.path) {
        url = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)")
        i += 1
    }
    return url
}

func loadJSON<T: Decodable>(_ t: T.Type, _ url: URL) -> T? {
    guard let d = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(t, from: d)
}

func saveJSON<T: Encodable>(_ v: T, _ url: URL) {
    if let d = try? JSONEncoder().encode(v) { try? d.write(to: url, options: .atomic) }
}

extension NSImage {
    var pngData: Data? {
        guard let tiff = tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255,
                  opacity: alpha)
    }
}

enum NoteColors {
    static let all: [Color] = [Color(hex: 0xFFF1A6), Color(hex: 0xFFD5DC), Color(hex: 0xCFE6FF), Color(hex: 0xD3F3CC)]
}

// MARK: - Pasteboard

enum Clipboard {
    /// changeCount right after Tuck itself wrote, so the history ignores our own copies.
    static var ownChange = -1

    static func write(file url: URL, isImage: Bool) {
        let pb = NSPasteboard.general
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        if isImage, let img = NSImage(contentsOf: url), let tiff = img.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
            if let png = img.pngData { item.setData(png, forType: .png) }
        }
        pb.writeObjects([item])
        ownChange = pb.changeCount
    }

    static func write(text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        ownChange = pb.changeCount
    }

    static func write(image: NSImage) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        ownChange = pb.changeCount
    }
}

// MARK: - Shelf

struct ShelfItem: Identifiable, Codable, Equatable {
    enum Kind: String, Codable { case image, video, file, note }
    var id = UUID()
    var kind: Kind
    var file: String? = nil
    var text: String? = nil
    var tilt: Double = Double.random(in: -2.2...2.2)
    var color: Int = 0
    var added = Date()
}

final class ShelfStore: ObservableObject {
    @Published var items: [ShelfItem] = []
    let folder: URL
    private let index: URL

    init(folder: URL = Paths.shelf, index: URL = Paths.root.appendingPathComponent("shelf.json"), load: Bool = true) {
        self.folder = folder
        self.index = index
        guard load else { return }
        items = (loadJSON([ShelfItem].self, index) ?? []).filter {
            $0.kind == .note || FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.file ?? "").path)
        }
    }

    func url(_ it: ShelfItem) -> URL? { it.file.map { folder.appendingPathComponent($0) } }

    static func kind(for url: URL) -> ShelfItem.Kind {
        guard let t = UTType(filenameExtension: url.pathExtension) else { return .file }
        if t.conforms(to: .image) { return .image }
        if t.conforms(to: .movie) || t.conforms(to: .video) { return .video }
        return .file
    }

    func add(fileURL src: URL) {
        let folder = self.folder
        DispatchQueue.global(qos: .userInitiated).async {
            let dst = uniqueURL(in: folder, name: src.lastPathComponent)
            guard (try? FileManager.default.copyItem(at: src, to: dst)) != nil else { return }
            DispatchQueue.main.async {
                self.insert(ShelfItem(kind: Self.kind(for: dst), file: dst.lastPathComponent))
            }
        }
    }

    func add(imageData: Data, ext: String = "png") {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let dst = uniqueURL(in: folder, name: "Image \(f.string(from: Date())).\(ext)")
        guard (try? imageData.write(to: dst)) != nil else { return }
        insert(ShelfItem(kind: .image, file: dst.lastPathComponent))
    }

    func add(text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        insert(ShelfItem(kind: .note, text: t, color: Int.random(in: 0..<NoteColors.all.count)))
    }

    func insert(_ it: ShelfItem) {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) { items.insert(it, at: 0) }
        save()
    }

    func remove(_ it: ShelfItem) {
        if let u = url(it) {
            Thumbs.shared.evict(u)
            try? FileManager.default.trashItem(at: u, resultingItemURL: nil)
        }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { items.removeAll { $0.id == it.id } }
        save()
    }

    private func save() { saveJSON(items, index) }
}

// MARK: - Thumbnails

final class Thumbs: ObservableObject {
    static let shared = Thumbs()
    @Published private(set) var cache: [URL: NSImage] = [:]
    private var loading = Set<URL>()

    func image(for url: URL, kind: ShelfItem.Kind) -> NSImage? {
        if let i = cache[url] { return i }
        guard !loading.contains(url) else { return nil }
        loading.insert(url)
        if kind == .video {
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 320, height: 320)
            gen.generateCGImageAsynchronously(for: CMTime(seconds: 0.4, preferredTimescale: 600)) { cg, _, _ in
                guard let cg else { return }
                let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                DispatchQueue.main.async { self.cache[url] = img }
            }
        } else {
            DispatchQueue.global(qos: .userInitiated).async {
                let img = autoreleasepool { Self.downsample(url) }
                DispatchQueue.main.async { if let img { self.cache[url] = img } }
            }
        }
        return nil
    }

    func preload(_ url: URL) { if let i = Self.downsample(url) { cache[url] = i } }

    func evict(_ url: URL) {
        cache.removeValue(forKey: url)
        loading.remove(url)
    }

    /// Release decoded thumbnail bitmaps while Tuck is collapsed and idle.
    func trim() {
        guard !cache.isEmpty || !loading.isEmpty else { return }
        cache.removeAll(keepingCapacity: false)
        loading.removeAll(keepingCapacity: false)
    }

    static func downsample(_ url: URL, max: Int = 320) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceShouldCache: false,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}

// MARK: - Clipboard history

struct Clip: Identifiable, Codable, Equatable {
    enum Kind: String, Codable { case text, image }
    var id = UUID()
    var kind: Kind
    var text: String? = nil
    var file: String? = nil
    var date = Date()
}

final class ClipboardStore: ObservableObject {
    @Published var clips: [Clip] = []
    @Published var paused = false {
        didSet {
            UserDefaults.standard.set(paused, forKey: "clipsPaused")
            if persist { paused ? stopPolling() : startPolling() }
        }
    }
    var folder = Paths.clips
    private let index = Paths.root.appendingPathComponent("clipboard.json")
    private var last = NSPasteboard.general.changeCount
    private var timer: Timer?
    private var persist = true

    init(monitor: Bool = true) {
        guard monitor else { persist = false; return }
        clips = loadJSON([Clip].self, index) ?? []
        paused = UserDefaults.standard.bool(forKey: "clipsPaused")
        if !paused { startPolling() }
    }

    private func startPolling() {
        guard timer == nil else { return }
        last = NSPasteboard.general.changeCount
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.4
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    func url(_ c: Clip) -> URL? { c.file.map { folder.appendingPathComponent($0) } }

    private static let skipTypes: Set<String> = [
        "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType",
        "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword",
    ]

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != last else { return }
        last = pb.changeCount
        if paused || pb.changeCount == Clipboard.ownChange { return }
        let types = pb.types ?? []
        // Password managers mark secrets as concealed: never keep those.
        if types.contains(where: { Self.skipTypes.contains($0.rawValue) }) { return }
        if types.contains(.fileURL) { return }
        if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let text = String(s.prefix(20_000))
            clips.removeAll { $0.kind == .text && $0.text == text }
            push(Clip(kind: .text, text: text))
        } else if let png = pb.data(forType: .png) {
            saveClipImage(raw: png, isPNG: true)
        } else if let tiff = pb.data(forType: .tiff) {
            saveClipImage(raw: tiff, isPNG: false)
        }
    }

    private func saveClipImage(raw: Data, isPNG: Bool) {
        let folder = self.folder
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let pngData: Data? = autoreleasepool {
                isPNG ? raw : NSBitmapImageRep(data: raw)?.representation(using: .png, properties: [:])
            }
            guard let png = pngData else { return }
            let name = UUID().uuidString + ".png"
            guard (try? png.write(to: folder.appendingPathComponent(name))) != nil else { return }
            DispatchQueue.main.async { self?.push(Clip(kind: .image, file: name)) }
        }
    }

    func push(_ c: Clip) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { clips.insert(c, at: 0) }
        while clips.count > 40 { drop(clips.removeLast()) }
        save()
    }

    func copy(_ c: Clip) {
        if c.kind == .text { Clipboard.write(text: c.text ?? "") }
        else if let u = url(c) {
            autoreleasepool {
                if let img = NSImage(contentsOf: u) { Clipboard.write(image: img) }
            }
        }
    }

    func remove(_ c: Clip) {
        withAnimation { clips.removeAll { $0.id == c.id } }
        drop(c); save()
    }

    func clear() {
        clips.forEach(drop)
        withAnimation { clips.removeAll() }
        save()
    }

    private func drop(_ c: Clip) {
        if let u = url(c) {
            Thumbs.shared.evict(u)
            try? FileManager.default.removeItem(at: u)
        }
    }
    private func save() { if persist { saveJSON(clips, index) } }
}

// MARK: - Notes

final class NotesStore: ObservableObject {
    @Published var text = "" { didSet { scheduleSave() } }
    private let url = Paths.root.appendingPathComponent("Notes.md")
    private var work: DispatchWorkItem?
    private var persist = true

    init(load: Bool = true) {
        persist = load
        if load { text = (try? String(contentsOf: url, encoding: .utf8)) ?? "" }
    }

    private func scheduleSave() {
        guard persist else { return }
        work?.cancel()
        let t = text, u = url
        let w = DispatchWorkItem { try? t.write(to: u, atomically: true, encoding: .utf8) }
        work = w
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5, execute: w)
    }
}

// MARK: - Focus timer

final class FocusTimer: ObservableObject {
    @Published private(set) var minutes = 25
    @Published private(set) var end: Date?
    @Published private(set) var paused: TimeInterval?
    @Published var now = Date()
    @Published private(set) var today = 0
    var onFinish: (() -> Void)?
    private var timer: Timer?
    private var persist = true

    init(persist: Bool = true) {
        self.persist = persist
        if persist {
            let d = UserDefaults.standard
            minutes = d.integer(forKey: "focusMinutes").nonZero ?? 25
            today = d.string(forKey: "focusDay") == Self.dayKey ? d.integer(forKey: "focusToday") : 0
        }
    }

    var total: TimeInterval { Double(minutes) * 60 }
    var running: Bool { end != nil }
    var remaining: TimeInterval {
        if let e = end { return max(0, e.timeIntervalSince(now)) }
        return paused ?? total
    }
    var progress: Double { total > 0 ? 1 - remaining / total : 0 }
    var label: String {
        let r = Int(remaining.rounded(.up))
        return String(format: "%02d:%02d", r / 60, r % 60)
    }

    func start() {
        now = Date()
        end = now.addingTimeInterval(paused ?? total)
        paused = nil
        timer?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func pause() {
        guard let e = end else { return }
        paused = max(0, e.timeIntervalSinceNow)
        end = nil
    }

    func reset() { end = nil; paused = nil }

    func set(minutes m: Int) {
        minutes = m
        reset()
        if persist { UserDefaults.standard.set(m, forKey: "focusMinutes") }
    }

    /// Only for rendering screenshots.
    func fake(minutes m: Int, left: TimeInterval, done: Int) {
        minutes = m; now = Date(); end = now.addingTimeInterval(left); today = done
    }

    private static var dayKey: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }

    private func tick() {
        now = Date()
        if let e = end, e <= now {
            end = nil; paused = nil
            today = (UserDefaults.standard.string(forKey: "focusDay") == Self.dayKey ? today : 0) + 1
            if persist {
                UserDefaults.standard.set(Self.dayKey, forKey: "focusDay")
                UserDefaults.standard.set(today, forKey: "focusToday")
            }
            NSSound(named: "Glass")?.play()
            onFinish?()
        }
        if end == nil { timer?.invalidate(); timer = nil }
    }
}

private extension Int { var nonZero: Int? { self == 0 ? nil : self } }
