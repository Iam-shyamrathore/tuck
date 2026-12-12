import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum Tab: String, CaseIterable {
    case shelf, clipboard, notes, focus
    var icon: String {
        switch self {
        case .shelf: "tray.full"
        case .clipboard: "doc.on.clipboard"
        case .notes: "note.text"
        case .focus: "timer"
        }
    }
    var title: String {
        switch self {
        case .shelf: "Shelf"
        case .clipboard: "Clipboard"
        case .notes: "Notes"
        case .focus: "Focus"
        }
    }
}

final class AppModel: ObservableObject {
    @Published var expanded = false
    @Published var pinned = false
    @Published var tab: Tab = .shelf
    @Published var dropTargeted = false { didSet { if dropTargeted { tab = .shelf } } }
    @Published var notch = CGSize(width: 185, height: 32)
    @Published var hasNotch = true

    let shelf: ShelfStore
    let clips: ClipboardStore
    let notes: NotesStore
    let focus: FocusTimer
    let isSnapshot: Bool

    static let expandedSize = CGSize(width: 680, height: 268)
    static let windowSize = CGSize(width: 780, height: 340)

    init(shelf: ShelfStore = ShelfStore(), clips: ClipboardStore = ClipboardStore(),
         notes: NotesStore = NotesStore(), focus: FocusTimer = FocusTimer(), isSnapshot: Bool = false) {
        self.shelf = shelf; self.clips = clips; self.notes = notes; self.focus = focus
        self.isSnapshot = isSnapshot
        if let t = UserDefaults.standard.string(forKey: "tab").flatMap(Tab.init(rawValue:)), !isSnapshot { tab = t }
    }

    func select(_ t: Tab) {
        tab = t
        if !isSnapshot { UserDefaults.standard.set(t.rawValue, forKey: "tab") }
    }

    var collapsedSize: CGSize {
        if focus.running { return CGSize(width: notch.width + 128, height: notch.height) }
        return CGSize(width: notch.width + 14, height: notch.height + 1.5)
    }

    // MARK: drop & paste into the shelf

    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.isFileURL else { return }
                    DispatchQueue.main.async {
                        // dragged out of the shelf and let go on it again
                        if url.standardizedFileURL.path.hasPrefix(self.shelf.folder.standardizedFileURL.path) { return }
                        self.shelf.add(fileURL: url)
                    }
                }
            } else if p.canLoadObject(ofClass: NSImage.self) {
                handled = true
                _ = p.loadObject(ofClass: NSImage.self) { obj, _ in
                    guard let img = obj as? NSImage, let png = img.pngData else { return }
                    DispatchQueue.main.async { self.shelf.add(imageData: png) }
                }
            } else if p.canLoadObject(ofClass: NSURL.self) {
                handled = true
                _ = p.loadObject(ofClass: NSURL.self) { obj, _ in
                    guard let u = obj as? NSURL, let s = u.absoluteString else { return }
                    DispatchQueue.main.async { self.shelf.add(text: s) }
                }
            } else if p.canLoadObject(ofClass: NSString.self) {
                handled = true
                _ = p.loadObject(ofClass: NSString.self) { obj, _ in
                    guard let s = obj as? NSString else { return }
                    DispatchQueue.main.async { self.shelf.add(text: s as String) }
                }
            }
        }
        if handled { select(.shelf) }
        return handled
    }

    func pasteIntoShelf() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            urls.forEach { shelf.add(fileURL: $0) }
        } else if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // text first: apps like Word also put a picture of the text on the clipboard
            shelf.add(text: s)
        } else if let img = NSImage(pasteboard: pb), let png = img.pngData {
            shelf.add(imageData: png)
        }
        select(.shelf)
    }
}
