import AppKit
import Carbon.HIToolbox
import Combine
import ServiceManagement
import SwiftUI

// MARK: - Window that sits over the notch

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class NotchController {
    let m: AppModel
    private var panel: NotchPanel!
    private var screen: NSScreen!
    private var openPoll: Timer?
    private var globalMonitor: Any?
    private var hoverWork: DispatchWorkItem?
    private var shrinkWork: DispatchWorkItem?
    private var trimWork: DispatchWorkItem?
    private var focusSub: AnyCancellable?
    private var expanding = false
    private var lastInside = Date()
    private var peekUntil: Date?

    init(model: AppModel) { m = model }

    func show() {
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        let host = NSHostingView(rootView: NotchRoot(m: m))
        host.wantsLayer = true
        panel.contentView = host
        place()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.place() }

        // Event-driven hover detection while collapsed (zero wakeups when mouse is still).
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            self?.handlePointerMove()
        }

        // Resize compact collapsed window when Focus timer starts/stops.
        focusSub = m.focus.$end.combineLatest(m.focus.$paused)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _ in
                guard let self, !self.m.expanded else { return }
                self.updatePanelFrame(expanded: false)
            }

        m.focus.onFinish = { [weak self] in self?.peek(.focus) }

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, self.m.expanded else { return e }
            if e.keyCode == UInt16(kVK_Escape) { self.collapse(); return nil }
            let typing = self.panel.firstResponder is NSTextView
            if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "v", !typing, self.m.tab != .notes {
                self.m.pasteIntoShelf(); return nil
            }
            return e
        }
    }

    /// Pick the screen with the notch (the built-in display), else the main one.
    private func place() {
        screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        let f = screen.frame
        if screen.safeAreaInsets.top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            m.notch = CGSize(width: f.width - l.width - r.width, height: screen.safeAreaInsets.top)
            m.hasNotch = true
        } else {
            m.notch = CGSize(width: 190, height: max(24, f.maxY - screen.visibleFrame.maxY))
            m.hasNotch = false
        }
        updatePanelFrame(expanded: m.expanded)
    }

    /// Shrink the NSPanel backing buffer to just the collapsed pill when idle (~94% less GPU/IOSurface RAM).
    private func updatePanelFrame(expanded: Bool) {
        let f = screen.frame
        let w: CGSize
        if expanded {
            w = AppModel.windowSize
        } else {
            let c = m.collapsedSize
            w = CGSize(width: c.width + 24, height: c.height + 16)
        }
        let target = NSRect(x: f.midX - w.width / 2, y: f.maxY - w.height, width: w.width, height: w.height)
        if panel.frame != target {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            panel.setFrame(target, display: true)
            panel.contentView?.layoutSubtreeIfNeeded()
            CATransaction.commit()
        }
    }

    private func notchZone() -> CGRect {
        let f = screen.frame
        let c = m.collapsedSize
        return CGRect(x: f.midX - c.width / 2 - 10, y: f.maxY - c.height - 6, width: c.width + 20, height: c.height + 6)
    }

    private func handlePointerMove() {
        guard !m.expanded else { return }
        let p = NSEvent.mouseLocation
        // Fast bail-out: ignore pointer moves below the top edge.
        guard p.y >= screen.frame.maxY - 60 else {
            hoverWork?.cancel()
            hoverWork = nil
            return
        }
        if notchZone().contains(p) {
            let dragging = NSEvent.pressedMouseButtons & 1 != 0
            if dragging {
                hoverWork?.cancel()
                hoverWork = nil
                expand()
            } else if hoverWork == nil {
                let w = DispatchWorkItem { [weak self] in
                    guard let self, !self.m.expanded else { return }
                    self.hoverWork = nil
                    if self.notchZone().contains(NSEvent.mouseLocation) { self.expand() }
                }
                hoverWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
            }
        } else {
            hoverWork?.cancel()
            hoverWork = nil
        }
    }

    private func openTick() {
        guard m.expanded else { stopOpenPoll(); return }
        let p = NSEvent.mouseLocation
        let f = screen.frame
        let now = Date()
        let e = AppModel.expandedSize
        let openZone = CGRect(x: f.midX - e.width / 2 - 14, y: f.maxY - e.height - 16, width: e.width + 28, height: e.height + 16)
        if openZone.contains(p) { lastInside = now; peekUntil = nil; return }
        if m.pinned || NSEvent.pressedMouseButtons & 1 != 0 { return }
        if let pk = peekUntil, now < pk { return }
        if now.timeIntervalSince(lastInside) > 0.3 { collapse() }
    }

    private func startOpenPoll() {
        guard openPoll == nil else { return }
        let t = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in self?.openTick() }
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        openPoll = t
    }

    private func stopOpenPoll() {
        openPoll?.invalidate()
        openPoll = nil
    }

    func expand(pinAndFocus: Bool = false) {
        guard !m.expanded, !expanding else { return }
        hoverWork?.cancel(); hoverWork = nil
        shrinkWork?.cancel(); shrinkWork = nil
        trimWork?.cancel(); trimWork = nil
        lastInside = Date()
        let finish = { [weak self] in
            guard let self else { return }
            self.m.expanded = true
            if pinAndFocus {
                self.m.pinned = true
                self.panel.makeKey()
            }
            self.startOpenPoll()
        }
        let needsResize = panel.frame.size != AppModel.windowSize
        if needsResize {
            expanding = true
            updatePanelFrame(expanded: true)
            panel.ignoresMouseEvents = false
            // Let SwiftUI commit the centered collapsed geometry in the resized panel before springing open.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.expanding else { return }
                self.expanding = false
                finish()
            }
        } else {
            panel.ignoresMouseEvents = false
            finish()
        }
    }

    func collapse() {
        expanding = false
        guard m.expanded else { return }
        stopOpenPoll()
        m.expanded = false
        m.pinned = false
        m.dropTargeted = false
        peekUntil = nil
        panel.ignoresMouseEvents = true
        if panel.isKeyWindow { // hand the keyboard back to the app you were in
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        // Shrink the NSPanel backing store once the collapse spring settles.
        let shrink = DispatchWorkItem { [weak self] in
            guard let self, !self.m.expanded else { return }
            self.updatePanelFrame(expanded: false)
        }
        shrinkWork = shrink
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: shrink)

        // Release cached image/video thumbnails after staying idle to keep background RAM minimal.
        let trim = DispatchWorkItem { [weak self] in
            guard let self, !self.m.expanded else { return }
            Thumbs.shared.trim()
        }
        trimWork = trim
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: trim)
    }

    func toggle() {
        if m.expanded || expanding { collapse(); return }
        expand(pinAndFocus: true)
    }

    func peek(_ tab: Tab) {
        m.select(tab)
        peekUntil = Date().addingTimeInterval(4)
        expand()
    }
}

// MARK: - Global hotkeys (⌃⌥T and ⌘⌥T)

enum Hotkey {
    static var handler: (() -> Void)?
    private static var refs: [EventHotKeyRef] = []

    static func register(_ h: @escaping () -> Void) {
        handler = h
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { Hotkey.handler?() }
            return noErr
        }, 1, &spec, nil, nil)
        let combos: [(UInt32, Int)] = [
            (UInt32(controlKey | optionKey), 1), // ⌃⌥T
            (UInt32(cmdKey | optionKey), 2),     // ⌘⌥T
        ]
        for (mods, idx) in combos {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x5455_434B), id: UInt32(idx)) // 'TUCK'
            if RegisterEventHotKey(UInt32(kVK_ANSI_T), mods, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                refs.append(ref)
            }
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: NotchController!
    private var statusItem: NSStatusItem!
    private var model: AppModel!

    func applicationDidFinishLaunching(_ note: Notification) {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot") {
            let s = args.firstIndex(of: "--samples").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
            Snapshot.run(to: i + 1 < args.count ? args[i + 1] : FileManager.default.currentDirectoryPath, samples: s)
            NSApp.terminate(nil)
            return
        }
        model = AppModel()
        controller = NotchController(model: model)
        controller.show()
        Hotkey.register { [weak self] in self?.controller.toggle() }
        setupStatusItem()
        if args.contains("--open") { // start open, e.g. for screenshots
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.controller.toggle() }
        }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "tray.full", accessibilityDescription: "Tuck")
        let menu = NSMenu()
        menu.addItem(item("Open Tuck", #selector(openTuck), "t", [.control, .option]))
        menu.addItem(item("Open Shelf Folder", #selector(openFolder)))
        menu.addItem(.separator())
        let login = item("Open at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item("Quit Tuck", #selector(quit), "q"))
        statusItem.menu = menu
    }

    private func item(_ title: String, _ sel: Selector, _ key: String = "", _ mods: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        i.target = self
        return i
    }

    @objc private func openTuck() { controller.toggle() }
    @objc private func openFolder() { NSWorkspace.shared.open(model.shelf.folder) }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func toggleLogin(_ sender: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let a = NSAlert()
            a.messageText = "Couldn't change Open at Login"
            a.informativeText = "Move Tuck to the Applications folder and try again.\n\n\(error.localizedDescription)"
            a.runModal()
        }
        sender.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
}

// MARK: - Screenshots for the website (`Tuck --snapshot <folder>`)

enum Snapshot {
    @MainActor static func run(to folder: String, samples: String? = nil) {
        let out = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("tuck-sample-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let shelf = ShelfStore(folder: tmp, index: tmp.appendingPathComponent("i.json"), load: false)
        var items: [ShelfItem] = []
        // Sample pictures: files in --samples <folder> (a name containing "video" shows as a clip), else gradients.
        let files = samples.flatMap { try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: $0), includingPropertiesForKeys: nil) }?
            .filter { ["png", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
        let tilts = [-1.6, 1.2, -0.8, 1.5]
        if files.isEmpty {
            let sample: [(Int, Int, UInt32, UInt32, ShelfItem.Kind)] = [
                (600, 800, 0x7FA7E8, 0xE9C9F2, .image), (800, 600, 0xFF7A59, 0xFFC36B, .video),
                (700, 700, 0x5BC0A0, 0xC9F2D9, .image),
            ]
            for (i, s) in sample.enumerated() {
                let u = tmp.appendingPathComponent("s\(i).png")
                try? gradient(s.0, s.1, s.2, s.3).pngData?.write(to: u)
                Thumbs.shared.preload(u)
                items.append(ShelfItem(kind: s.4, file: u.lastPathComponent, tilt: tilts[i]))
            }
        } else {
            for (i, f) in files.prefix(4).enumerated() {
                let u = tmp.appendingPathComponent(f.lastPathComponent)
                try? FileManager.default.copyItem(at: f, to: u)
                Thumbs.shared.preload(u)
                items.append(ShelfItem(kind: f.lastPathComponent.contains("video") ? .video : .image, file: u.lastPathComponent, tilt: tilts[i]))
            }
        }
        items.insert(ShelfItem(kind: .note, text: "ship the landing page before lunch ✦", tilt: 1.4, color: 0), at: min(2, items.count))
        shelf.items = items

        let clips = ClipboardStore(monitor: false)
        clips.folder = tmp
        if let first = files.first { clips.clips.append(Clip(kind: .image, file: first.lastPathComponent)) }
        clips.clips += [
            Clip(kind: .text, text: "https://github.com/Iam-shyamrathore/tuck"),
            Clip(kind: .text, text: "Rolls up the work. Tucks away the rest."),
            Clip(kind: .text, text: "Meeting moved to 4:30 — same link"),
        ]
        let notes = NotesStore(load: false)
        notes.text = "Today\n• reply to Priya about the launch\n• export hero video at 1080p\n• 3 focus sessions before 6pm"
        let focus = FocusTimer(persist: false)
        focus.fake(minutes: 25, left: 17 * 60 + 42, done: 2)

        let m = AppModel(shelf: shelf, clips: clips, notes: notes, focus: focus, isSnapshot: true)
        m.notch = CGSize(width: 190, height: 34)
        m.expanded = true
        for tab in Tab.allCases {
            m.tab = tab
            render(NotchRoot(m: m), to: out.appendingPathComponent("tuck-\(tab.rawValue).png"))
        }
        m.expanded = false
        render(NotchRoot(m: m), to: out.appendingPathComponent("tuck-collapsed-focus.png"))
        try? FileManager.default.removeItem(at: tmp)
        print("snapshots written to \(out.path)")
    }

    @MainActor private static func render<V: View>(_ v: V, to url: URL) {
        let view = v.frame(width: AppModel.windowSize.width, height: AppModel.windowSize.height)
        let r = ImageRenderer(content: view)
        r.scale = 2
        r.isOpaque = false
        if let png = r.nsImage?.pngData { try? png.write(to: url) }
    }

    private static func gradient(_ w: Int, _ h: Int, _ a: UInt32, _ b: UInt32) -> NSImage {
        let img = NSImage(size: NSSize(width: w, height: h))
        img.lockFocus()
        let c = { (x: UInt32) in NSColor(srgbRed: CGFloat((x >> 16) & 0xff) / 255, green: CGFloat((x >> 8) & 0xff) / 255, blue: CGFloat(x & 0xff) / 255, alpha: 1) }
        NSGradient(starting: c(a), ending: c(b))?.draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: -55)
        img.unlockFocus()
        return img
    }
}
