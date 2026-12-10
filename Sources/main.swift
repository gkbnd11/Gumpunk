// Gumpunk — highlight teks di Preview, terjemahan muncul otomatis.
// Terjemahan 100% lokal memakai Apple Translation framework (on-device, macOS 15+).

import SwiftUI
import AppKit
import ApplicationServices
import Translation
import ServiceManagement

// MARK: - App

/// App tetap hidup di latar sampai benar-benar di-Quit (⌘Q / menu bar → Keluar) atau Mac dimatikan.
/// Menutup jendela (tombol merah / ⌘W) hanya menyembunyikannya.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static private(set) var shared: AppDelegate!
    private(set) var model: TranslatorModel!
    private var window: NSWindow!
    var mainWindow: NSWindow? { window }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        model = TranslatorModel.shared
        model.installStatusBar()
        BackgroundCursor.enable()   // dibuat setelah app selesai launching, bukan saat menu SwiftUI dibangun
        // Jendela utama dibuat manual (bukan SwiftUI Window) supaya tombol tutup bisa diubah jadi "sembunyikan".
        // Jendela ini juga yang menjalankan mesin terjemahan, jadi tidak pernah benar-benar ditutup.
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 420),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Gumpunk"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: ContentView()
            .environmentObject(model)
            .frame(minWidth: 380, minHeight: 300))
        window.setFrameAutosaveName("MainWindow")
        if !window.setFrameUsingName("MainWindow") { window.center() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        TranslatorModel.log("window hidden (app tetap aktif)")
        return false
    }

    /// Klik ikon di Dock / buka lagi dari Launchpad → tampilkan jendela.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func showMainWindow(activate: Bool = true) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        if activate {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
    }

    var isMainWindowVisible: Bool { window.isVisible && !window.isMiniaturized }

    func hideMainWindowForTest() { window.performClose(nil) }
}

@main
struct GumpunkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {}
                TranslatorCommands(model: .shared)
            }
    }
}

// MARK: - Bahasa

// Bahasa tampilan app: "id" (Indonesia) atau "en" (English).
var uiLang: String {
    if let v = UserDefaults.standard.string(forKey: "uiLang") { return v }
    return (Locale.preferredLanguages.first ?? "en").hasPrefix("id") ? "id" : "en"
}

/// Pilih teks sesuai bahasa tampilan: tr("Indonesia", "English").
func tr(_ id: String, _ en: String) -> String { uiLang == "id" ? id : en }

/// Nama bahasa dalam bahasa tampilan, mis. "en" → "Inggris" / "English".
func langName(_ code: String) -> String {
    let name = Locale(identifier: uiLang).localizedString(forIdentifier: code) ?? code
    return name.prefix(1).uppercased() + name.dropFirst()
}

struct Lang: Identifiable, Hashable {
    let code: String
    var name: String { langName(code) }
    var id: String { code }
}

let languages: [Lang] = ["id", "en", "ja", "zh-Hans", "ko", "ar", "de", "fr", "es", "nl", "it", "pt-BR", "ru", "th", "vi"]
    .map { Lang(code: $0) }

// MARK: - Model

@MainActor
final class TranslatorModel: ObservableObject {
    static let shared = TranslatorModel()
    @Published var original = ""
    @Published var translated = ""
    @Published var status = ""
    var statusText: String { status.isEmpty ? tr("Highlight paragraf di Preview…", "Highlight a paragraph in Preview…") : status }
    @Published var uiLanguage: String = uiLang {
        didSet { UserDefaults.standard.set(uiLanguage, forKey: "uiLang") }
    }
    @Published var isTranslating = false
    @Published var enabled = true
    @Published var alwaysOnTop = true
    @Published var axTrusted = AXIsProcessTrusted()
    @Published var sourceCode = "auto" { didSet { rebuildConfig() } }
    @Published var targetCode = "id" { didSet { rebuildConfig() } }
    @Published var config: TranslationSession.Configuration?
    @Published var popupMode = UserDefaults.standard.object(forKey: "popupMode") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(popupMode, forKey: "popupMode")
            if !popupMode { popup?.hide() }
        }
    }

    @Published var fontSize: Double = UserDefaults.standard.object(forKey: "fontSize") as? Double ?? 16 {
        didSet { UserDefaults.standard.set(fontSize, forKey: "fontSize") }
    }
    func bumpFont(_ d: Double) { fontSize = min(max(fontSize + d, 11), 32) }

    /// Ukuran popup. popupHeight 0 = tinggi otomatis mengikuti panjang teks.
    @Published var popupWidth: Double = UserDefaults.standard.object(forKey: "popupWidth") as? Double ?? 440 {
        didSet { UserDefaults.standard.set(popupWidth, forKey: "popupWidth") }
    }
    @Published var popupHeight: Double = UserDefaults.standard.object(forKey: "popupHeight") as? Double ?? 0 {
        didSet { UserDefaults.standard.set(popupHeight, forKey: "popupHeight") }
    }
    func resetPopupSize() { popupWidth = 440; popupHeight = 0 }

    var popupController: PopupController? { popup }

    func installStatusBar() {
        if statusBar == nil { statusBar = StatusBarController(model: self) }
    }

    private var pending: String?
    private let watcher = SelectionWatcher()
    private var trustTimer: Timer?
    private var popup: PopupController?
    private var statusBar: StatusBarController?

    var sourceName: String {
        sourceCode == "auto" ? tr("Otomatis", "Auto") : (languages.first { $0.code == sourceCode }?.name ?? sourceCode)
    }
    var targetName: String { languages.first { $0.code == targetCode }?.name ?? targetCode }

    init() {
        popup = PopupController(model: self)
        watcher.onText = { [weak self] text, point in
            Task { @MainActor in self?.receive(text, at: point) }
        }
        watcher.onDismiss = { [weak self] in
            Task { @MainActor in self?.popup?.hide() }
        }
        watcher.isInsidePopup = { [weak self] p in
            MainActor.assumeIsolated { self?.popup?.contains(p) ?? false }
        }
        watcher.start()

        if !axTrusted {
            // Munculkan dialog sistem untuk izin Accessibility.
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
        trustTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let t = AXIsProcessTrusted()
                if t != self.axTrusted { self.axTrusted = t; Self.log("AXIsProcessTrusted = \(t)") }
            }
        }
        Self.log("start pid=\(getpid()) path=\(Bundle.main.bundlePath) trusted=\(axTrusted)")
    }

    func receive(_ raw: String, at point: NSPoint) {
        guard enabled else { return }
        let text = Self.clean(raw)
        guard !text.isEmpty else { return }
        if popupMode {
            popup?.show(near: point)
        } else if AppDelegate.shared?.isMainWindowVisible == false {
            AppDelegate.shared?.showMainWindow(activate: false)
        }
        guard text != original else { return }
        original = text
        translated = ""
        pending = text
        trigger()
    }

    func retranslate() {
        guard !original.isEmpty else { return }
        pending = original
        trigger()
    }

    private func trigger() {
        if config == nil {
            config = makeConfig()
        } else {
            config?.invalidate()
        }
    }

    private func rebuildConfig() {
        if !original.isEmpty { pending = original }
        config = makeConfig()
    }

    private func makeConfig() -> TranslationSession.Configuration {
        let src: Locale.Language? = sourceCode == "auto" ? nil : Locale.Language(identifier: sourceCode)
        return TranslationSession.Configuration(source: src, target: Locale.Language(identifier: targetCode))
    }

    func run(_ session: TranslationSession) async {
        guard let text = pending else { return }
        pending = nil
        isTranslating = true
        status = tr("Menerjemahkan…", "Translating…")
        do {
            let r = try await session.translate(text)
            // Abaikan hasil lama kalau user sudah highlight teks baru.
            guard text == original else { return }
            translated = r.targetText
            popup?.relayout()
            Self.log("translated ok (\(text.count) → \(r.targetText.count) chars)")
            status = "\(langName(r.sourceLanguage.minimalIdentifier)) → \(langName(r.targetLanguage.minimalIdentifier))"
        } catch {
            if text == original {
                status = tr("Gagal: ", "Failed: ") + error.localizedDescription
            }
            Self.log("translate error: \(error)")
        }
        isTranslating = false
    }

    /// Log diagnostik, MATI secara default. Nyalakan untuk debugging:
    ///   defaults write app.gumpunk debugLog -bool true    → ~/Library/Logs/Gumpunk.log
    nonisolated static func log(_ msg: String) {
        guard UserDefaults.standard.bool(forKey: "debugLog") else { return }
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Gumpunk.log")
        let line = "\(Date()) \(msg)\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Rapikan teks hasil copy PDF: gabungkan baris yang terpotong & tanda hubung di akhir baris.
    static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\r\n", with: "\n")
        t = t.replacingOccurrences(of: "\u{00AD}", with: "")                         // soft hyphen
        t = t.replacingOccurrences(of: "(\\p{L})-\\n(\\p{Ll})", with: "$1$2", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\n{2,}", with: "\u{2029}", options: .regularExpression) // jaga paragraf
        t = t.replacingOccurrences(of: "\\s*\\n\\s*", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\u{2029}", with: "\n\n")
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Menu "Penerjemah / Translator" di menu bar app (kiri atas)

struct TranslatorCommands: Commands {
    @ObservedObject var model: TranslatorModel

    var body: some Commands {
        CommandMenu(tr("Penerjemah", "Translator")) {
            Toggle(tr("Aktif", "Enabled"), isOn: $model.enabled)
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Divider()
            Picker(tr("Tampilkan", "Show as"), selection: $model.popupMode) {
                Text("Popup").tag(true)
                Text(tr("Jendela", "Window")).tag(false)
            }
            .pickerStyle(.inline)
            Divider()
            Button(tr("Tampilkan jendela utama", "Show main window")) { AppDelegate.shared?.showMainWindow() }
                .keyboardShortcut("0", modifiers: .command)
            Button(tr("Perbesar huruf", "Larger text")) { model.bumpFont(1) }
                .keyboardShortcut("+", modifiers: .command)
            Button(tr("Perkecil huruf", "Smaller text")) { model.bumpFont(-1) }
                .keyboardShortcut("-", modifiers: .command)
        }
    }
}

// MARK: - Ikon di menu bar (atas layar)

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private weak var model: TranslatorModel?
    private let menu = NSMenu()

    init(model: TranslatorModel) {
        self.model = model
        super.init()
        if let button = item.button {
            if let img = Bundle.main.image(forResource: "MenuBarIcon") {
                img.isTemplate = true
                img.size = NSSize(width: 18, height: 18)
                button.image = img
                button.imagePosition = .imageOnly
            } else {
                button.image = NSImage(systemSymbolName: "character.bubble", accessibilityDescription: "Gumpunk")
            }
            button.toolTip = "Gumpunk"
        }
        menu.delegate = self
        item.menu = menu
        item.isVisible = true
    }

    // Isi menu dibangun ulang tiap kali dibuka, supaya tanda centang selalu sesuai.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let model else { return }
        menu.removeAllItems()
        add(tr("Buka Gumpunk", "Open Gumpunk"), #selector(openMain))
        menu.addItem(.separator())
        add(tr("Aktif", "Enabled"), #selector(toggleEnabled)).state = model.enabled ? .on : .off
        add(tr("Tampilkan sebagai popup", "Show as popup"), #selector(setPopup)).state = model.popupMode ? .on : .off
        add(tr("Tampilkan di jendela", "Show in window"), #selector(setWindow)).state = model.popupMode ? .off : .on
        menu.addItem(.separator())
        let target = NSMenuItem(title: tr("Bahasa tujuan", "Translate to"), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for lang in languages {
            let it = NSMenuItem(title: lang.name, action: #selector(setTarget(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = lang.code
            it.state = lang.code == model.targetCode ? .on : .off
            sub.addItem(it)
        }
        target.submenu = sub
        menu.addItem(target)
        let ui = NSMenuItem(title: tr("Bahasa aplikasi", "App language"), action: nil, keyEquivalent: "")
        let uiSub = NSMenu()
        for (code, name) in [("id", "Bahasa Indonesia"), ("en", "English")] {
            let it = NSMenuItem(title: name, action: #selector(setUILang(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = code
            it.state = code == model.uiLanguage ? .on : .off
            uiSub.addItem(it)
        }
        ui.submenu = uiSub
        menu.addItem(ui)
        menu.addItem(.separator())
        add(tr("Buka otomatis saat login", "Open at login"), #selector(toggleLoginItem)).state =
            SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        add(tr("Keluar", "Quit"), #selector(quit), key: "q")
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.target = self
        menu.addItem(it)
        return it
    }

    @objc private func openMain() { AppDelegate.shared?.showMainWindow() }
    @objc private func toggleLoginItem() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
        } catch {
            TranslatorModel.log("login item error: \(error)")
            let a = NSAlert()
            a.messageText = tr("Gagal mengatur buka saat login", "Couldn't change Open at Login")
            a.informativeText = error.localizedDescription
            a.runModal()
        }
    }
    @objc private func toggleEnabled() { model?.enabled.toggle() }
    @objc private func setPopup() { model?.popupMode = true }
    @objc private func setWindow() { model?.popupMode = false; openMain() }
    @objc private func setTarget(_ sender: NSMenuItem) {
        if let code = sender.representedObject as? String { model?.targetCode = code }
    }
    @objc private func setUILang(_ sender: NSMenuItem) {
        if let code = sender.representedObject as? String { model?.uiLanguage = code }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

// MARK: - Popup mengambang (gaya Look Up)

/// Panel yang tidak mencuri fokus dari Preview, tapi tombolnya tetap bisa diklik.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PopupController {
    private let panel: FloatingPanel
    private let hosting: NSHostingView<AnyView>
    private let measurer: NSHostingController<AnyView>   // khusus untuk mengukur tinggi otomatis
    private weak var model: TranslatorModel?
    private var cancellable: Any?
    // Status saat sedang di-resize lewat pegangan di pojok kanan bawah.
    private var resizeStartMouse: NSPoint?
    private var resizeStartFrame: NSRect = .zero

    static let minSize = NSSize(width: 280, height: 110)
    static let maxSize = NSSize(width: 1200, height: 1000)

    init(model: TranslatorModel) {
        self.model = model
        hosting = NSHostingView(rootView: AnyView(PopupView().environmentObject(model)))
        measurer = NSHostingController(rootView: AnyView(PopupView().environmentObject(model)))
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 120),
                              styleMask: [.nonactivatingPanel, .borderless],
                              backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true      // geser popup dengan drag area kosong/judul
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hosting.sizingOptions = []          // ukuran jendela diatur sendiri, bukan dipaksa oleh SwiftUI
        panel.contentView = hosting
        // Ukuran popup mengikuti isi (teks baru, ganti ukuran huruf, resize, dll).
        cancellable = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.relayout() }
        }
    }

    func contains(_ p: NSPoint) -> Bool { panel.isVisible && panel.frame.contains(p) }

    /// Tampilkan di dekat titik seleksi (di bawah kursor, atau di atas kalau tidak muat).
    func show(near anchor: NSPoint) {
        let size = currentSize()
        let vis = visibleFrame(for: anchor)
        let gap: CGFloat = 18
        var y = anchor.y - gap - size.height
        if y < vis.minY { y = anchor.y + gap }
        let frame = NSRect(x: anchor.x - size.width / 2, y: y, width: size.width, height: size.height)
        panel.setFrame(clamp(frame, to: vis), display: true)
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }

    /// Ubah ukuran sambil mempertahankan posisi sudut kiri-atas (supaya popup tidak "loncat").
    func relayout() {
        guard panel.isVisible, resizeStartMouse == nil else { return }
        let size = currentSize()
        let old = panel.frame
        let frame = NSRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height)
        panel.setFrame(clamp(frame, to: visibleFrame(for: NSPoint(x: old.midX, y: old.maxY))), display: true)
    }

    // MARK: Resize lewat pegangan

    func resizeBegan() {
        resizeStartMouse = NSEvent.mouseLocation
        resizeStartFrame = panel.frame
        // Kunci ke mode "tinggi tetap" sekali di awal; selama drag isi popup cukup mengikuti ukuran jendela.
        model?.popupWidth = Double(resizeStartFrame.width)
        model?.popupHeight = Double(resizeStartFrame.height)
    }

    /// Selama drag hanya jendela yang diubah ukurannya (tanpa update model → tanpa gambar ulang berlebihan).
    func resizeChanged() {
        guard let start = resizeStartMouse else { return }
        let mouse = NSEvent.mouseLocation
        let w = min(max(resizeStartFrame.width + (mouse.x - start.x), Self.minSize.width), Self.maxSize.width)
        let h = min(max(resizeStartFrame.height - (mouse.y - start.y), Self.minSize.height), Self.maxSize.height)
        // Sudut kiri-atas tetap; pojok kanan-bawah mengikuti mouse.
        panel.setFrame(NSRect(x: resizeStartFrame.minX, y: resizeStartFrame.maxY - h, width: w, height: h),
                       display: true)
    }

    func resizeEnded() {
        guard resizeStartMouse != nil else { return }
        model?.popupWidth = Double(panel.frame.width)
        model?.popupHeight = Double(panel.frame.height)
        resizeStartMouse = nil
    }

    // MARK: Helper

    private func currentSize() -> NSSize {
        guard let model else { return NSSize(width: 440, height: 160) }
        let w = CGFloat(model.popupWidth)
        if model.popupHeight > 0 { return NSSize(width: w, height: CGFloat(model.popupHeight)) }
        // Ukur tinggi isi popup secara eksplisit. (hosting.fittingSize tidak bisa dipakai karena
        // sizingOptions = [] — tanpa itu popup bisa terukur 0 px dan tidak terlihat.)
        let fitted = measurer.sizeThatFits(in: NSSize(width: w, height: 5000))
        let h = max(ceil(fitted.height), Self.minSize.height)
        TranslatorModel.log("popup auto size w=\(w) measured=\(fitted.height) used=\(h)")
        return NSSize(width: w, height: h)
    }

    private func visibleFrame(for p: NSPoint) -> NSRect {
        let screen = NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main
        return screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func clamp(_ f: NSRect, to vis: NSRect) -> NSRect {
        var r = f
        r.size.height = min(r.height, vis.height - 16)
        r.origin.x = min(max(r.minX, vis.minX + 8), vis.maxX - r.width - 8)
        r.origin.y = min(max(r.minY, vis.minY + 8), vis.maxY - r.height - 8)
        return r
    }
}

struct PopupView: View {
    @EnvironmentObject var model: TranslatorModel
    private let autoMaxTextHeight: CGFloat = 360

    var body: some View {
        let width = CGFloat(model.popupWidth)
        let fixed = model.popupHeight > 0

        VStack(alignment: .leading, spacing: 8) {
            header

            if model.translated.isEmpty {
                Text(model.isTranslating ? tr("Menerjemahkan…", "Translating…") : model.statusText)
                    .font(.system(size: model.fontSize))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if fixed { Spacer(minLength: 0) }
            } else {
                ScrollView {
                    Text(model.translated)
                        .font(.system(size: model.fontSize))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: fixed ? nil : autoTextHeight(width: width))
                .frame(maxHeight: fixed ? .infinity : nil)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .frame(width: fixed ? nil : width, alignment: .topLeading)
        .frame(maxWidth: fixed ? .infinity : nil, maxHeight: fixed ? .infinity : nil, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.12)))
        .overlay(alignment: .bottomTrailing) { ResizeGrip() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("\(model.sourceName) → \(model.targetName)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            Rectangle().fill(Color.secondary.opacity(0.3)).frame(height: 1)
            if model.isTranslating { ProgressView().controlSize(.mini) }
            Button { model.bumpFont(-1) } label: { Text("A−").font(.system(size: 11)) }
                .buttonStyle(.borderless).help(tr("Perkecil huruf", "Smaller text"))
            Button { model.bumpFont(1) } label: { Text("A+").font(.system(size: 14, weight: .semibold)) }
                .buttonStyle(.borderless).help(tr("Perbesar huruf", "Larger text"))
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(model.translated, forType: .string)
            } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(.borderless).help(tr("Salin terjemahan", "Copy translation"))
                .disabled(model.translated.isEmpty)
            Button { model.popupController?.hide() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless).help(tr("Tutup (Esc)", "Close (Esc)"))
        }
    }

    private func autoTextHeight(width: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: model.fontSize)
        let r = (model.translated as NSString).boundingRect(
            with: NSSize(width: width - 40, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        return min(ceil(r.height) + 4, autoMaxTextHeight)
    }
}

/// Pegangan resize di pojok kanan bawah. Double-click = kembali ke ukuran otomatis.
struct ResizeGrip: NSViewRepresentable {
    @EnvironmentObject var model: TranslatorModel

    func makeNSView(context: Context) -> ResizeGripView {
        let v = ResizeGripView()
        v.toolTip = tr("Tarik untuk ubah ukuran · double-click untuk ukuran otomatis", "Drag to resize · double-click for automatic size")
        v.onBegin = { model.popupController?.resizeBegan() }
        v.onDrag = { model.popupController?.resizeChanged() }
        v.onEnd = { model.popupController?.resizeEnded() }
        v.onDoubleClick = { model.resetPopupSize() }
        return v
    }

    func updateNSView(_ v: ResizeGripView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ResizeGripView, context: Context) -> CGSize? {
        CGSize(width: 22, height: 22)
    }
}

/// macOS biasanya hanya mengizinkan app yang sedang aktif mengganti kursor. Popup kita sengaja tidak
/// mengambil fokus dari Preview, jadi aktifkan properti "SetsCursorInBackground" (API privat CoreGraphics,
/// dipakai banyak utilitas macOS). Dipanggil lewat dlsym supaya app tetap jalan kalau simbolnya tidak ada.
enum BackgroundCursor {
    private typealias MainConnFn = @convention(c) () -> Int32
    private typealias SetPropFn = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32

    static func enable() {
        guard let h = dlopen(nil, RTLD_NOW),
              let mainSym = dlsym(h, "CGSMainConnectionID") ?? dlsym(h, "_CGSDefaultConnection"),
              let setSym = dlsym(h, "CGSSetConnectionProperty") else {
            TranslatorModel.log("background cursor: symbols not found")
            return
        }
        let mainConn = unsafeBitCast(mainSym, to: MainConnFn.self)
        let setProp = unsafeBitCast(setSym, to: SetPropFn.self)
        let cid = mainConn()
        let err = setProp(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        TranslatorModel.log("background cursor enabled err=\(err)")
    }
}

/// Pegangan resize versi AppKit: menangani mouse sendiri dan TIDAK ikut menggeser jendela,
/// jadi tidak "berebut" dengan fitur geser popup (penyebab popup bergetar).
final class ResizeGripView: NSView {
    var onBegin: (() -> Void)?
    var onDrag: (() -> Void)?
    var onEnd: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    private var dragging = false

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Kursor panah dua sisi diagonal (↖↘), sama seperti saat resize pojok jendela macOS.
    private let resizeCursor = NSCursor.frameResize(position: .bottomRight, directions: .all)
    private var tracking: NSTrackingArea?

    // Popup tidak pernah jadi jendela "key", jadi cursor rect biasa tidak jalan;
    // pakai tracking area yang aktif selalu.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds,
                               options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }
    override func cursorUpdate(with event: NSEvent) { resizeCursor.set() }
    override func mouseEntered(with event: NSEvent) {
        resizeCursor.set()
    }
    override func mouseExited(with event: NSEvent) { if !dragging { NSCursor.arrow.set() } }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onDoubleClick?(); return }
        dragging = true
        resizeCursor.set()
        onBegin?()
    }
    override func mouseDragged(with event: NSEvent) {
        guard dragging else { return }
        resizeCursor.set()          // tetap panah dua sisi walau mouse keluar dari pegangan
        onDrag?()
    }
    override func mouseUp(with event: NSEvent) {
        guard dragging else { return }
        dragging = false
        onEnd?()
        let p = convert(event.locationInWindow, from: nil)
        (bounds.contains(p) ? resizeCursor : NSCursor.arrow).set()
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.secondaryLabelColor.withAlphaComponent(0.7).setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1.2
        // Tiga garis diagonal di pojok kanan bawah (koordinat AppKit: y=0 di bawah).
        for i in 0..<3 {
            let o = CGFloat(i) * 4 + 4
            path.move(to: NSPoint(x: bounds.maxX - o, y: 4))
            path.line(to: NSPoint(x: bounds.maxX - 4, y: o))
        }
        path.stroke()
    }
}

// MARK: - Penangkap seleksi di Preview

final class SelectionWatcher {
    var onText: ((String, NSPoint) -> Void)?
    var onDismiss: (() -> Void)?
    var isInsidePopup: ((NSPoint) -> Bool)?
    private var downMonitor: Any?
    private var upMonitor: Any?
    private var keyMonitor: Any?
    private var downPoint: NSPoint = .zero
    private var upPoint: NSPoint = .zero
    private let targetBundles: Set<String> = ["com.apple.Preview"]

    func start() {
        downMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self else { return }
            let p = NSEvent.mouseLocation
            self.downPoint = p
            if !(self.isInsidePopup?(p) ?? false) { self.onDismiss?() }
        }
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 { self?.onDismiss?() }   // Esc
        }
        // Scroll di PDF sengaja TIDAK menutup popup; hanya klik di luar popup atau Esc.
        upMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            self?.mouseUp(clickCount: event.clickCount)
        }
    }

    private func mouseUp(clickCount: Int) {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bid = app.bundleIdentifier, targetBundles.contains(bid) else { return }
        let p = NSEvent.mouseLocation
        let dragged = hypot(p.x - downPoint.x, p.y - downPoint.y) > 4
        // Hanya bereaksi pada drag-select atau double/triple click (pilih kata/paragraf).
        guard dragged || clickCount >= 2 else { return }
        let pid = app.processIdentifier
        upPoint = p
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.capture(pid: pid)
        }
    }

    private func capture(pid: pid_t) {
        if let t = axSelectedText(pid: pid), !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            onText?(t, upPoint)
            return
        }
        let p = upPoint
        copyViaClipboard { [weak self] t in self?.onText?(t, p) }
    }

    /// Cara 1: baca teks terpilih langsung lewat Accessibility API (tanpa menyentuh clipboard).
    private func axSelectedText(pid: pid_t) -> String? {
        let app = AXUIElementCreateApplication(pid)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let el = focused else { return nil }
        var sel: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el as! AXUIElement, kAXSelectedTextAttribute as CFString, &sel) == .success
        else { return nil }
        return sel as? String
    }

    /// Cara 2 (fallback): kirim ⌘C ke Preview, baca clipboard, lalu kembalikan isi clipboard semula.
    private func copyViaClipboard(_ done: @escaping (String) -> Void) {
        let pb = NSPasteboard.general
        let saved: [[NSPasteboard.PasteboardType: Data]] = (pb.pasteboardItems ?? []).map { item in
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types { if let data = item.data(forType: type) { d[type] = data } }
            return d
        }
        let before = pb.changeCount

        let src = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: true)   // 8 = 'c'
        let up = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            guard pb.changeCount != before else { return }
            let text = pb.string(forType: .string)
            // Kembalikan clipboard user.
            pb.clearContents()
            let items: [NSPasteboardItem] = saved.map { dict in
                let it = NSPasteboardItem()
                for (type, data) in dict { it.setData(data, forType: type) }
                return it
            }
            if !items.isEmpty { pb.writeObjects(items) }
            if let text, !text.isEmpty { done(text) }
        }
    }
}

// MARK: - UI

struct ContentView: View {
    @EnvironmentObject var model: TranslatorModel
    @State private var showOriginal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !model.axTrusted {
                PermissionBanner()
            }

            HStack(spacing: 6) {
                Picker("", selection: $model.sourceCode) {
                    Text(tr("Deteksi otomatis", "Detect language")).tag("auto")
                    Divider()
                    ForEach(languages) { Text($0.name).tag($0.code) }
                }
                .labelsHidden()
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                Picker("", selection: $model.targetCode) {
                    ForEach(languages) { Text($0.name).tag($0.code) }
                }
                .labelsHidden()
            }

            HStack(spacing: 10) {
                Picker("", selection: $model.popupMode) {
                    Text("Popup").tag(true)
                    Text(tr("Jendela", "Window")).tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)
                .help(tr("Popup: muncul mengambang di dekat teks yang di-highlight", "Popup: floats next to the highlighted text"))
                Spacer()
                Text(tr("Huruf", "Text")).font(.caption).foregroundStyle(.secondary)
                Button { model.bumpFont(-1) } label: { Text("A−").font(.system(size: 11)) }
                    .help(tr("Perkecil huruf", "Smaller text"))
                Text("\(Int(model.fontSize))").font(.caption.monospacedDigit()).frame(width: 20)
                Button { model.bumpFont(1) } label: { Text("A+").font(.system(size: 13, weight: .semibold)) }
                    .help(tr("Perbesar huruf", "Larger text"))
            }
            .controlSize(.small)

            HStack {
                Toggle(tr("Aktif", "Enabled"), isOn: $model.enabled).toggleStyle(.switch).controlSize(.small)
                Spacer()
                Picker("", selection: $model.uiLanguage) {
                    Text("ID").tag("id")
                    Text("EN").tag("en")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 80)
                .controlSize(.small)
                .help(tr("Bahasa aplikasi", "App language"))
                Toggle(isOn: $model.alwaysOnTop) {
                    Label(tr("Selalu di atas", "Always on top"), systemImage: "pin")
                }
                .toggleStyle(.button).controlSize(.small)
            }

            ScrollView {
                Text(model.translated.isEmpty ? tr("Terjemahan akan muncul di sini.", "The translation will appear here.") : model.translated)
                    .font(.system(size: model.fontSize))
                    .foregroundStyle(model.translated.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
            .frame(maxHeight: .infinity)

            DisclosureGroup(tr("Teks asli", "Original text"), isExpanded: $showOriginal) {
                ScrollView {
                    Text(model.original)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 110)
            }
            .font(.system(size: 12))

            HStack {
                if model.isTranslating { ProgressView().controlSize(.small) }
                Text(model.statusText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button {
                    model.retranslate()
                } label: { Image(systemName: "arrow.clockwise") }
                .help(tr("Terjemahkan ulang", "Translate again"))
                .disabled(model.original.isEmpty)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.translated, forType: .string)
                } label: { Image(systemName: "doc.on.doc") }
                .help(tr("Salin terjemahan", "Copy translation"))
                .disabled(model.translated.isEmpty)
            }
        }
        .padding(12)
        .translationTask(model.config) { session in
            await model.run(session)
        }
        .onAppear { applyWindowLevel() }
        .onChange(of: model.alwaysOnTop) { applyWindowLevel() }
    }

    private func applyWindowLevel() {
        DispatchQueue.main.async {
            // Hanya jendela utama. Jangan sentuh jendela lain (ikon menu bar juga sebuah jendela;
            // kalau levelnya diturunkan ke .floating, ikonnya tertutup menu bar dan "hilang").
            guard let w = AppDelegate.shared?.mainWindow else { return }
            w.level = model.alwaysOnTop ? .floating : .normal
            w.collectionBehavior.insert(.canJoinAllSpaces)
        }
    }
}

struct PermissionBanner: View {
    @EnvironmentObject var model: TranslatorModel
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Butuh izin Accessibility", "Accessibility permission needed")).bold()
                Text(tr("Agar bisa membaca teks yang kamu highlight di Preview. Aktifkan \"Gumpunk\" di System Settings → Privacy & Security → Accessibility.",
                        "So the app can read the text you highlight in Preview. Turn on \"Gumpunk\" in System Settings → Privacy & Security → Accessibility."))
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
                Text(tr("Sudah diizinkan tapi pesan ini masih ada? Klik \"Mulai ulang app\".", "Already allowed but still seeing this? Click \"Restart app\"."))
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(tr("Buka pengaturan", "Open Settings")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                    Button(tr("Mulai ulang app", "Restart app")) { relaunch() }
                }
                .controlSize(.small)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
    }

    private func relaunch() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.7; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }
}
