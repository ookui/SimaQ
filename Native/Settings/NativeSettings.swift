import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Shared by the preferences window, command palette, menu bar and editor.
/// Unknown preference keys are preserved when reading an older workspace.
@MainActor final class NativeSettings: NSObject, ObservableObject {
    let data: LocalData
    let workspace: Workspace
    let writing: WritingAssistant
    var onChange: (() -> Void)?
    var onWorkspaceChange: (() -> Void)?
    var onCommand: ((String) -> Void)?
    var isEnabled: ((String) -> Bool)?
    @Published private(set) var preferences: JSONObject
    @Published private(set) var theme = NativeTheme()
    @Published private(set) var themes: [String] = []
    @Published var section = "general"
    @Published var recording: String?
    @Published var status = ""
    @Published private(set) var excluded = [String]()
    @Published private(set) var journal: String?
    private var panel: NSWindow?
    private var palette: NSPanel?
    private var appearanceObservation: NSKeyValueObservation?
    private var watchers = [DispatchSourceFileSystemObject]()
    private var pendingReload: DispatchWorkItem?
    private var keyboardMonitor: Any?
    private var defaultsCSS = ""
    private var styleSheets = [String: String]()
    private static let builtins = [
        ("Neutral Light","neutral-light.css",false), ("Neutral Dark","neutral-dark.css",true),
        ("Tana Light","tana.css",false), ("Tana Dark","tanadark.css",true)
    ]
    static let defaults: JSONObject = [
        "appearance":"system", "menuLanguage":"system", "lightTheme":"Tana Light", "darkTheme":"Tana Dark",
        "writingProvider":"codex", "highlightColor":"yellow", "autoHideYaml":true, "graphJournals":false,
        "attachmentFolder":"attachments", "attachmentPath":"relative", "mouseScrollSpeed":1.5, "trackpadScrollSpeed":1.0,
        "typography":[String:String](), "bindings":[String:String](), "userCSS":""
    ]
    init(data: LocalData, workspace: Workspace, writing: WritingAssistant, observe: Bool = true) {
        self.data = data
        self.workspace = workspace
        self.writing = writing
        preferences = Self.defaults.merging(data.read("preferences")) { _, value in value }
        super.init()
        if !["codex","gemini","claude"].contains(string("writingProvider")) { preferences["writingProvider"] = "codex" }
        if !NativeCommands.all.contains(where: { $0.id == "highlight." + string("highlightColor") }) {
            preferences["highlightColor"] = "yellow"
        }
        reloadThemes()
        if observe {
            watchThemes()
            appearanceObservation = NSApplication.shared.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async {
                    guard let self, self.string("appearance") == "system" else { return }
                    self.applyTheme()
                    self.onChange?()
                }
            }
            NotificationCenter.default.addObserver(self, selector: #selector(localeChanged),
                                                   name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        }
    }

    deinit {
        watchers.forEach { $0.cancel() }
        pendingReload?.cancel()
        if let keyboardMonitor { NSEvent.removeMonitor(keyboardMonitor) }
    }

    @objc private func localeChanged() {
        if string("menuLanguage") == "system" { objectWillChange.send(); onChange?() }
    }
    var language: String { ShellMenu.language(for: string("menuLanguage")) }
    func localized(_ text: String) -> String { NativeCommands.translate(text, language) }
    func string(_ key: String) -> String { preferences[key] as? String ?? Self.defaults[key] as? String ?? "" }
    func flag(_ key: String) -> Bool { preferences[key] as? Bool ?? Self.defaults[key] as? Bool ?? false }
    var bindings: [String: String] { preferences["bindings"] as? [String: String] ?? [:] }
    var appearance: NSAppearance? {
        switch string("appearance") {
        case "light": return NSAppearance(named: .aqua)
        case "dark": return NSAppearance(named: .darkAqua)
        default: return nil
        }
    }
    private var dark: Bool {
        let look = appearance ?? NSApp?.effectiveAppearance ?? NSAppearance.currentDrawing()
        return look.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
    private var themeKey: String { dark ? "darkTheme" : "lightTheme" }
    private var activeTheme: String {
        let name = string(themeKey)
        return themes.contains(name) ? name : dark ? "Tana Dark" : "Tana Light"
    }
    var commands: [JSONObject] {
        let language = language, prefs = bindings, currentTheme = activeTheme
        func label(_ text: String) -> String { NativeCommands.translate(text, language) }
        var result: [JSONObject] = []
        for command in NativeCommands.all {
            let id = command.id
            if id == "theme.tana" { continue }
            var item: JSONObject = ["id":id, "label":label(command.label), "menu":label(command.group),
                                     "group":command.group, "enabled":isEnabled?(id) ?? true,
                                     "key":NativeCommands.menuKey(prefs[id] ?? command.key)]
            if id.hasPrefix("highlight.") {
                item["submenu"] = label("高亮颜色")
                item["checked"] = id == "highlight." + string("highlightColor")
            }
            if id.hasPrefix("ai.provider.") { item["checked"] = id == "ai.provider." + string("writingProvider") }
            if id == "view.graphJournals" { item["checked"] = flag("graphJournals") }
            if ["theme.light", "theme.dark", "theme.system"].contains(id) { item["checked"] = id == "theme." + string("appearance") }
            if ["ai.provider.codex","ai.settings","theme.light"].contains(id) { item["separatorBefore"] = true }
            result.append(item)
            if id == "theme.settings" {
                for (index, name) in themes.enumerated() {
                    result.append(["id":"theme.select." + name, "label":name, "group":command.group, "menu":label(command.group),
                                   "checked":name == currentTheme, "separatorBefore":index == 0,
                                   "key":name == "Tana Light" ? NativeCommands.menuKey(prefs["theme.tana"] ?? "") : ""])
                }
            }
        }
        return result
    }

    func set(_ key: String, _ value: Any) { update([key:value]) }
    @discardableResult func update(_ changes: JSONObject) -> Bool {
        let next = preferences.merging(changes) { _, value in value }
        do {
            guard JSONSerialization.isValidJSONObject(next) else { throw SQError.message("无效的设置值。") }
            try data.write("preferences", next)
            preferences = next
            if !Set(changes.keys).isDisjoint(with: ["appearance","lightTheme","darkTheme","typography","userCSS"]) {
                applyTheme()
            }
            onChange?()
            return true
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
    }

    func resetAppearance() {
        let keys = ["appearance","lightTheme","darkTheme","typography","userCSS"]
        update(Self.defaults.filter { keys.contains($0.key) })
    }
    func reloadThemes() {
        func load(_ path: String) -> String {
            for name in ["Web/" + path, path] {
                if let css = try? String(contentsOf: data.resources.appendingPathComponent(name), encoding: .utf8) { return css }
            }
            return ""
        }
        defaultsCSS = String(load("settings.css").prefix { $0 != "}" }) + "}"
        var names = Self.builtins.map(\.0)
        var sheets = Dictionary(uniqueKeysWithValues: Self.builtins.map { ($0.0, load("themes/" + $0.1)) })
        for url in cssFiles() {
            let name = url.lastPathComponent
            if !names.contains(name), let css = try? String(contentsOf: url, encoding: .utf8) {
                names.append(name)
                sheets[name] = css
            }
        }
        themes = names
        styleSheets = sheets
        applyTheme()
        onChange?()
    }
    private func applyTheme() {
        let css = defaultsCSS + "\n" + (styleSheets[activeTheme] ?? "")
        let new = NativeTheme(css: css, typography: preferences["typography"] as? JSONObject ?? [:], userCSS: string("userCSS"))
        NativeTheme.current = new
        theme = new
        panel?.appearance = appearance
        panel?.backgroundColor = new.background
        palette?.appearance = appearance
        palette?.backgroundColor = new.background
    }
    private var themeFolder: URL { data.directory.appendingPathComponent("Themes") }
    private func cssFiles() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: themeFolder, includingPropertiesForKeys: nil,
                                                                   options: [.skipsHiddenFiles])) ?? []
        return files.filter { $0.pathExtension.lowercased() == "css" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    private func watchThemes() {
        watchers.forEach { $0.cancel() }
        watchers = ([themeFolder] + cssFiles()).compactMap { url in
            let fd = Darwin.open(url.path, O_EVTONLY)
            guard fd >= 0 else { return nil }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write,.delete,.rename,.extend,.attrib], queue: .main)
            source.setEventHandler { [weak self] in
                self?.pendingReload?.cancel()
                let job = DispatchWorkItem { [weak self] in self?.watchThemes(); self?.reloadThemes() }
                self?.pendingReload = job
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: job)
            }
            source.setCancelHandler { Darwin.close(fd) }
            source.resume()
            return source
        }
    }
    func importTheme() {
        let chooser = NSOpenPanel()
        chooser.allowedContentTypes = [UTType(filenameExtension: "css") ?? .plainText]
        guard chooser.runModal() == .OK, let url = chooser.url else { return }
        do {
            let css = try String(contentsOf: url, encoding: .utf8)
            var dest = themeFolder.appendingPathComponent(url.lastPathComponent)
            var number = 2
            while FileManager.default.fileExists(atPath: dest.path), dest.standardizedFileURL != url.standardizedFileURL {
                dest = themeFolder.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-\(number).css")
                number += 1
            }
            if dest.standardizedFileURL != url.standardizedFileURL { try css.write(to: dest, atomically: true, encoding: .utf8) }
            reloadThemes()
            set(themeKey, dest.lastPathComponent)
        } catch { NSAlert(error: error).runModal() }
    }

    static func validFolder(_ raw: String) throws -> String {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = clean.split(separator: "/").filter { $0 != "." }
        guard !clean.isEmpty, !clean.hasPrefix("/"), !clean.contains("\\"), !clean.contains("\0"), !parts.contains("..") else {
            throw SQError.message("请填写相对子目录，如 images。使用 . 表示基准目录本身。")
        }
        return parts.isEmpty ? "." : parts.joined(separator: "/")
    }
    func imageFolder(for path: String) -> String {
        let file = (path as NSString).lastPathComponent as NSString
        let raw = string("attachmentFolder").replacingOccurrences(of: "$" + "{filename}", with: file.deletingPathExtension)
        let folder = (try? Self.validFolder(raw)) ?? "attachments"
        let depth = max(0, path.split(separator: "/").count - 1)
        return (string("attachmentPath") == "root" ? String(repeating: "../", count: depth) : "") + folder
    }
    private func readWorkspace() {
        excluded = workspace.excludedFolders
        journal = workspace.configuredJournalFolder
    }
    func chooseFolder(journal: Bool) {
        guard let root = workspace.root else { status = "请先打开资料库。"; return }
        let chooser = NSOpenPanel()
        chooser.title = localized(journal ? "日记目录…" : "工作区排除目录…")
        chooser.directoryURL = root
        chooser.canChooseFiles = false
        chooser.canChooseDirectories = true
        chooser.canCreateDirectories = journal
        chooser.allowsMultipleSelection = !journal
        guard chooser.runModal() == .OK else { return }
        do {
            let paths = try chooser.urls.map { url -> String in
                let path = url.standardizedFileURL.resolvingSymlinksInPath().path
                if journal && path == root.path { return "" }
                let base = root.path == "/" ? "/" : root.path + "/"
                guard path.hasPrefix(base), path != root.path else { throw SQError.message("请选择资料库下的目录。") }
                return String(path.dropFirst(base.count))
            }
            if journal, let path = paths.first {
                _ = try workspace.call("setJournalFolder", ["folder":path, "root":root.path])
            } else if !journal {
                try workspace.setExcludedFolders(Array(Set(workspace.excludedFolders + paths)), forRoot: root.path)
            }
            readWorkspace()
            onWorkspaceChange?()
        } catch { NSAlert(error: error).runModal() }
    }
    func includeFolder(_ path: String) {
        guard let root = workspace.root else { return }
        do {
            try workspace.setExcludedFolders(workspace.excludedFolders.filter { $0 != path }, forRoot: root.path)
            readWorkspace()
            onWorkspaceChange?()
        } catch { NSAlert(error: error).runModal() }
    }

    func handle(_ id: String) -> Bool {
        if let key = NSApp?.keyWindow, (key === panel || key === palette) {
            switch id {
            case "file.closeTab": key.close(); return true
            case "edit.undo": key.firstResponder?.undoManager?.undo(); return true
            case "edit.redo": key.firstResponder?.undoManager?.redo(); return true
            case "edit.selectAll": _ = NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil); return true
            default: break
            }
        }
        switch id {
        case "app.settings", "view.scrollSpeed": show("general")
        case "app.palette": showPalette()
        case "theme.settings": show("appearance")
        case "ai.settings": show("writing")
        case "file.images": show("images")
        case "file.exclusions": show("workspace")
        case "file.journalFolder": chooseFolder(journal: true)
        case "theme.system", "theme.dark", "theme.light": set("appearance", String(id.dropFirst(6)))
        case "view.graphJournals": set("graphJournals", !flag("graphJournals"))
        case "ai.provider.codex", "ai.provider.claude", "ai.provider.gemini": set("writingProvider", String(id.dropFirst(12)))
        case let value where value.hasPrefix("highlight."):
            if NativeCommands.all.contains(where: { $0.id == id }) { set("highlightColor", String(id.dropFirst(10))) }
            return false
        case let value where value == "theme.tana" || value.hasPrefix("theme.select."):
            let name = id == "theme.tana" ? "Tana Light" : String(id.dropFirst("theme.select.".count))
            guard themes.contains(name) else { return true }
            let isDark = Self.builtins.first(where: { $0.0 == name })?.2 ?? dark
            var next: JSONObject = [isDark ? "darkTheme" : "lightTheme": name]
            if isDark != dark || id == "theme.tana" { next["appearance"] = isDark ? "dark" : "light" }
            update(next)
        default: return false
        }
        return true
    }
    func show(_ name: String = "general") {
        readWorkspace()
        section = name
        status = ""
        if panel == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 790, height: 580),
                                  styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.delegate = self
            let view = NSHostingView(rootView: ThemedSettings(model:self, content:SettingsRoot(model:self)))
            view.sizingOptions = []
            window.contentView = view
            window.minSize = NSSize(width: 680, height: 460)
            window.center()
            window.setFrameAutosaveName("SimaQ Native Preferences")
            window.appearance = appearance
            window.backgroundColor = theme.background
            panel = window
        }
        panel?.title = localized("设置")
        panel?.makeKeyAndOrderFront(nil)
    }
    func isPalette(_ window: NSWindow?) -> Bool { window != nil && window === palette }
    func showPalette() {
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 540, height: 408),
                             styleMask: [.titled,.closable,.fullSizeContentView], backing: .buffered, defer: false)
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.level = .floating
        window.appearance = appearance
        window.backgroundColor = theme.background
        window.contentView = NSHostingView(rootView: ThemedSettings(model:self, content:CommandPalette(model:self)))
        window.center()
        palette?.close()
        palette = window
        window.makeKeyAndOrderFront(nil)
    }
    func forward(_ id: String) {
        palette?.close()
        panel?.close()
        DispatchQueue.main.async { [weak self] in self?.onCommand?(id) }
    }
    func record(_ id: String?) {
        if let keyboardMonitor { NSEvent.removeMonitor(keyboardMonitor); self.keyboardMonitor = nil }
        recording = id
        guard let id else { return }
        status = "按下新快捷键，Esc 取消。"
        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel?.isKeyWindow == true else { return event }
            if event.keyCode == 53 { self.record(nil); self.status = ""; return nil }
            if let input = NativeCommands.recorded(event) {
                self.record(nil)
                self.bind(id, to: input)
            }
            return nil
        }
    }
    func bind(_ id: String, to key: String) {
        do {
            var next = bindings
            next[id] = key
            set("bindings", try NativeCommands.validate(next))
            status = key.isEmpty ? "已清除快捷键。" : "已设置 \(key)"
        } catch { status = error.localizedDescription }
    }
    func importBindings() {
        let chooser = NSOpenPanel()
        chooser.allowedContentTypes = [.json]
        guard chooser.runModal() == .OK, let file = chooser.url else { return }
        do {
            guard let map = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? JSONObject,
                  let bindings = (map["bindings"] ?? map) as? JSONObject else { throw SQError.message("无效的快捷键文件。") }
            set("bindings", try NativeCommands.validate(bindings))
            status = "已导入快捷键。"
        } catch { status = error.localizedDescription }
    }
    func exportBindings() {
        let chooser = NSSavePanel()
        chooser.allowedContentTypes = [.json]
        chooser.nameFieldStringValue = "SimaQ 快捷键.json"
        guard chooser.runModal() == .OK, let file = chooser.url else { return }
        do {
            let prefs = bindings
            let keys = Dictionary(uniqueKeysWithValues: NativeCommands.all.map { ($0.id, prefs[$0.id] ?? $0.key) })
            try JSONSerialization.data(withJSONObject: ["version":1,"bindings":keys] as JSONObject,
                                       options: [.prettyPrinted,.sortedKeys]).write(to: file, options: .atomic)
            status = "已导出快捷键。"
        } catch { status = error.localizedDescription }
    }
}

private struct ThemedSettings<Content: View>: View {
    @ObservedObject var model: NativeSettings
    let content: Content
    var body: some View {
        content
            .tint(Color(nsColor: model.theme.accent))
            .foregroundStyle(Color(nsColor: model.theme.text), Color(nsColor: model.theme.muted))
            .scrollContentBackground(.hidden)
            .background(Color(nsColor: model.theme.background))
    }
}

extension NativeSettings: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            if window === panel { record(nil); panel = nil }
            if window === palette { palette = nil }
        }
    }
    func windowDidResignKey(_ notification: Notification) {
        if recording != nil { record(nil); status = "" }
    }
}
