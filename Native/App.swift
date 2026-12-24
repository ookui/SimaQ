import AppKit
import CryptoKit
import UniformTypeIdentifiers

final class WorkspaceWindow: NSWindow {
    var scrollSpeed = ScrollSpeed()
    override func sendEvent(_ event:NSEvent) { super.sendEvent(scrollSpeed.applying(to:event)) }
}

@MainActor final class Host: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let workspace = Workspace(stateHome: ProcessInfo.processInfo.environment["SIMAQ_TEST_HOME"].map {
        URL(fileURLWithPath:$0).appendingPathComponent("Workspaces")
    })
    let search = SearchService()
    let writing = WritingAssistant()
    let menus = ShellMenu()
    let io = DispatchQueue(label:"SimaQ.native.documents",qos:.userInitiated)
    let resources = Bundle.main.resourceURL!
    let fm = FileManager.default
    var window: WorkspaceWindow!
    var data: LocalData!
    var settings: NativeSettings!
    var navigation: NativeNavigation!
    var chrome: WorkspaceChrome!
    var exporter: DocumentExporter?
    var renderer: ArticleRenderer?
    var writer: WritingPanel?
    let slash = SlashPicker()
    var tabs = [DocumentTab]()
    var active: DocumentTab?
    var history = [JSONObject](), forward = [JSONObject](), closed = [JSONObject]()
    var positions = [String:JSONObject]()
    var graph = false
    var focusMode = false
    var typewriter = false
    var persistJob: DispatchWorkItem?
    var externalJob: DispatchWorkItem?
    var previewJob: DispatchWorkItem?
    var pendingChanges = Set<String>()
    var restoring = false
    var capturing = false
    var pendingFiles: [URL] = []
    var lastTheme: NativeTheme?
    var wikiImages: [String:[String]]?
    var keyMonitor: Any?
    var testRoot: String? { ProcessInfo.processInfo.environment["SIMAQ_TEST_ROOT"] }
    var isolatedHome: URL? { ProcessInfo.processInfo.environment["SIMAQ_TEST_HOME"].map { URL(fileURLWithPath:$0) } }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do { data = try LocalData(resources:resources,directory:isolatedHome) }
        catch { alert(error.localizedDescription); NSApp.terminate(nil); return }
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1440,height:900)
        window = WorkspaceWindow(contentRect:NSRect(x:0,y:0,width:min(1320,screen.width*0.92),height:min(880,screen.height*0.90)),
            styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width:780,height:480)
        window.delegate = self
        window.title = "SimaQ"
        window.center()
        if isolatedHome == nil { window.setFrameAutosaveName("SimaQ main window") }
        settings = NativeSettings(data:data,workspace:workspace,writing:writing)
        navigation = NativeNavigation(workspace:workspace,search:search)
        chrome = WorkspaceChrome(host:self,frame:window.contentView!.bounds)
        window.contentView = chrome
        bindActions()
        applySettings()
        if let root = testRoot ?? data.recents.first, fm.fileExists(atPath:root) {
            choose(URL(fileURLWithPath:root))
        } else { navigation.refresh(); display() }
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        for url in pendingFiles { openFile(url) }
        pendingFiles = []
        #if NATIVE_ACCEPTANCE
        runAcceptance()
        #endif
    }
    func bindActions() {
        settings.onChange = { [weak self] in self?.applySettings() }
        settings.onWorkspaceChange = { [weak self] in
            guard let self else { return }
            self.search.setExcludedFolders(self.workspace.excludedFolders)
            self.navigation.refresh()
        }
        settings.isEnabled = { [weak self] in self?.enabled($0) ?? false }
        settings.onCommand = { [weak self] id in self?.command(id) }
        menus.activate = { [weak self] id in self?.command(id) }
        navigation.onOpen = { [weak self] path, newTab, options in self?.open(path,newTab:newTab,options:options) }
        navigation.onFolderColorsChanged = { [weak self] in
            guard let self else { return }
            for tab in self.tabs { tab.rich?.pageAccent = self.navigation.pageAccent(tab.path) }
        }
        navigation.shouldLoadBacklinks = { [weak self] path in
            guard let self, let tab = self.active, tab.path == path, !self.graph else { return false }
            return tab.references?.invalidateReferences() ?? false
        }
        navigation.onBacklinks = { [weak self] path,rows in
            guard let self, let tab = self.active, tab.path == path, !self.graph else { return }
            if let footer = tab.references {
                footer.update(rows,count:self.navigation.backlinkPageCount,all:self.navigation.showingAllBacklinks)
            } else if !tab.markdown && self.navigation.showingAllBacklinks { self.showReferencePicker(rows) }
        }
        navigation.beforeMutation = { [weak self] in self?.flushAll() ?? false }
        navigation.onMutation = { [weak self] old,new,changed in self?.mutated(old,new,changed) }
        navigation.onChooseRoot = { [weak self] in self?.command("file.openFolder") }
        navigation.onError = { [weak self] msg in self?.notify(msg) }
        navigation.buffers = { [weak self] in
            var result = [String:String]()
            for t in self?.tabs ?? [] where t.dirty && t.editable { result[t.path] = t.text }
            return result
        }
        navigation.onGraph = { [weak self] in
            guard let self, !self.graph else { return }
            self.closeSlash()
            self.findClose()
            self.capture()
            self.rememberLocation()
            self.graph = true
            self.display()
            self.persistSoon()
        }
        navigation.onCloseGraph = { [weak self] in self?.hideGraph() }
        navigation.onSessionChange = { [weak self] in self?.persistSoon() }
        workspace.onChanges = { [weak self] paths in
            DispatchQueue.main.async { self?.filesChanged(paths) }
        }
        slash.onChoose = { [weak self] id in self?.chooseSlash(id) }
        slash.onClose = { [weak self] in
            if let self, let tab = self.active, tab.dirty { self.scheduleSave(tab) }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.leftMouseDown,.rightMouseDown]) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 && !self.slash.visible {
                    if self.graph { self.hideGraph(); return nil }
                    if self.chrome.findVisible { self.findClose(); return nil }
                }
            } else { self.closeSlash() }
            return event
        }
        NotificationCenter.default.addObserver(self, selector:#selector(localeChanged),
                                               name:NSLocale.currentLocaleDidChangeNotification,object:nil)
    }
    @objc func localeChanged() { if settings != nil { applySettings() } }
    func applySettings() {
        window.appearance = settings.appearance
        window.scrollSpeed = ScrollSpeed(settings.preferences)
        let language = settings.language
        slash.language = language
        navigation.translate = { NativeCommands.translate($0,language) }
        navigation.includeJournals = settings.preferences["graphJournals"] as? Bool ?? false
        let styleChanged = lastTheme !== settings.theme
        lastTheme = settings.theme
        if styleChanged { chrome.applyTheme(settings.theme) }
        for t in tabs {
            if let rich = t.rich {
                configure(rich.model, t)
                t.references?.apply(settings.theme,label:settings.localized("引用此页"))
                if styleChanged && !rich.composing { rich.applyTheme() }
            }
            if styleChanged { t.plain?.applyTheme(settings.theme) }
        }
        installMenu()
        updateChrome()
    }
    func configure(_ model: EditorModel, _ tab: DocumentTab) {
        model.language = settings.language
        model.openDrafts = { [weak self] in
            self?.tabs.filter { $0.sourceMode || $0.rich == nil }.compactMap { $0.text } ?? []
        }
        model.assetDirectory = settings.imageFolder(for:tab.path)
        model.autoHideYaml = settings.preferences["autoHideYaml"] as? Bool ?? true
        model.highlightColor = settings.preferences["highlightColor"] as? String ?? "yellow"
    }
    func choose(_ url: URL) {
        guard flushAll() else { return }
        do { try workspace.open(url) } catch { alert(error.localizedDescription); return }
        guard let root = workspace.root else { return }
        restoring = true
        defer { restoring = false; persistSoon() }
        externalJob?.cancel()
        previewJob?.cancel()
        if graph { navigation.hideGraph() }
        wikiImages = nil
        pendingChanges.removeAll()
        writing.cancelCurrent()
        writer?.close()
        writer = nil
        renderer = nil
        tabs.forEach { $0.dispose() }
        tabs.removeAll()
        history.removeAll()
        forward.removeAll()
        closed.removeAll()
        positions.removeAll()
        active = nil
        graph = false
        search.setRoot(root,excludedFolders:workspace.excludedFolders)
        if testRoot == nil { try? data.remember(root) }
        window.representedURL = root
        window.title = "SimaQ — " + root.lastPathComponent
        let session = data.read(data.sessionKey(root))
        navigation.session = session
        for item in session["documentViews"] as? [[Any]] ?? [] where item.count == 2 {
            if let path = item[0] as? String { positions[path] = item[1] as? JSONObject }
        }
        for row in session["tabs"] as? [JSONObject] ?? [] {
            guard let path = row["path"] as? String, let file = try? workspace.fileURL(path),
                  fm.fileExists(atPath:file.path), !tabs.contains(where: { $0.path == path }) else { continue }
            tabs.append(DocumentTab(path,state:row["state"] as? JSONObject ?? [:],pinned:row["pinned"] as? Bool ?? false))
        }
        chrome.sideWidth = CGFloat(session["sidebarWidth"] as? Double ?? 276)
        chrome.rightWidth = CGFloat(session["inspectorWidth"] as? Double ?? 210)
        chrome.sideHidden = session["sidebarHidden"] as? Bool ?? false
        chrome.outlineHidden = session["outlineHidden"] as? Bool ?? false
        if let start = tabs.first(where:{ $0.path == session["active"] as? String }) ?? tabs.first {
            open(start.path,newTab:true,remember:false)
        } else { display() }
        if let state = session["graph"] as? JSONObject { navigation.graphState = state; navigation.showGraph() }
        recoverDrafts()
    }
    func persistSoon() {
        guard !restoring, workspace.root != nil else { return }
        persistJob?.cancel()
        let job = DispatchWorkItem { [weak self] in self?.persist() }
        persistJob = job
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4,execute:job)
    }
    func persist() {
        persistJob?.cancel()
        guard !restoring, let root = workspace.root else { return }
        capture()
        var record = navigation.session
        record["tabs"] = tabs.filter { !$0.pending }.map { ["path":$0.path,"state":$0.state,"pinned":$0.pinned] as JSONObject }
        record["active"] = active?.path
        record["documentViews"] = positions.map { [$0.key,$0.value] as [Any] }
        record["sidebarWidth"] = chrome.sideWidth
        record["sidebarHidden"] = chrome.sideHidden
        record["inspectorWidth"] = chrome.rightWidth
        record["outlineHidden"] = chrome.outlineHidden
        if graph { record["graph"] = navigation.graphState }
        do { try data.write(data.sessionKey(root),record) } catch { notify(error.localizedDescription) }
    }
    func capture() {
        guard !capturing, let tab = active else { return }
        capturing = true
        defer { capturing = false }
        tab.capture()
        positions[tab.path] = tab.state
    }
    func application(_ sender:NSApplication, open urls:[URL]) {
        if chrome == nil { pendingFiles.append(contentsOf:urls) }
        else { for file in urls { openFile(file) } }
    }
    func openFile(_ file: URL) {
        let url = file.standardizedFileURL.resolvingSymlinksInPath()
        if url.hasDirectoryPath { choose(url); return }
        if !url.path.hasPrefix((workspace.root?.path ?? "") + "/") || workspace.root == nil {
            choose(url.deletingLastPathComponent())
        }
        if let root = workspace.root, url.path.hasPrefix(root.path + "/") {
            open(String(url.path.dropFirst(root.path.count+1)),newTab:true)
        }
    }
    func filesChanged(_ paths: [String]) {
        wikiImages = nil
        pendingChanges.formUnion(paths)
        externalJob?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self, let root = self.workspace.root else { return }
            let changed = self.pendingChanges
            self.pendingChanges.removeAll()
            // FSEvents may report only the containing directory or a root rescan.
            let rescan = changed.isEmpty || changed.contains("") || changed.count > 64
            if rescan { self.search.update(root) }
            else {
                for path in changed {
                    if let url = try? self.workspace.fileURL(path) { self.search.update(url) }
                }
            }
            for t in self.tabs where rescan || changed.contains(t.path) || changed.contains(where:{ t.path.hasPrefix($0 + "/") }) {
                self.externalChange(t)
            }
            self.navigation.refresh()
        }
        externalJob = task
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25,execute:task)
    }
    func externalChange(_ t: DocumentTab) {
        guard !t.pending, !t.composing else { return }
        guard let store = t.store else {
            if let reader = t.reader { try? loadReader(reader,tab:t) }
            return
        }
        let version = io.sync { store.version }
        let record = try? workspace.call("read",["path":t.path]) as? JSONObject
        if record?["version"] as? String == version { return }
        if t.dirty || record == nil {
            t.conflict = record ?? ["deleted":true,"version":"","text":""]
            updateChrome()
            return
        }
        t.conflict = nil
        guard let record, let text = record["text"] as? String else { return }
        io.sync { store.adopt(record) }
        t.capture()
        reloadEditor(t,text:text)
        t.baseline = text
        if t === active { display(); restorePosition(t) }
    }
    func mutated(_ old: String, _ new: String?, _ changed: [String]) {
        wikiImages = nil
        let prior = active
        let graphPosition = graph ? navigation.graphState : nil
        let affected = Set(changed)
        func mapped(_ path:String) -> String? {
            guard path == old || path.hasPrefix(old + "/") else { return path }
            return new.map { $0 + String(path.dropFirst(old.count)) }
        }
        func mappedEntry(_ item:JSONObject) -> JSONObject? {
            var result = item
            if let path = item["path"] as? String {
                guard let next = mapped(path) else { return nil }
                result["path"] = next
                if var pending = item["pendingJournal"] as? JSONObject {
                    pending["path"] = next
                    result["pendingJournal"] = pending
                }
            }
            if var graph = item["graph"] as? JSONObject, let path = graph["selected"] as? String {
                graph["selected"] = mapped(path)
                result["graph"] = graph
            }
            if var side = item["navigation"] as? JSONObject {
                if let path = side["selectedPath"] as? String { side["selectedPath"] = mapped(path) }
                if let folders = side["expanded"] as? [String] { side["expanded"] = folders.compactMap(mapped) }
                if var search = side["search"] as? JSONObject {
                    for key in ["document","folder"] {
                        if let path = search[key] as? String { search[key] = mapped(path) }
                    }
                    if search["document"] == nil { search["scope"] = "all" }
                    side["search"] = search
                }
                result["navigation"] = side
            }
            return result
        }
        history = history.compactMap(mappedEntry)
        forward = forward.compactMap(mappedEntry)
        closed = closed.compactMap(mappedEntry)
        // A previously deleted destination can have cached view state. The
        // moved note's actual position takes precedence over that stale entry.
        let moved = positions.filter { mapped($0.key) != $0.key }
        for key in moved.keys { positions.removeValue(forKey:key) }
        for (key,state) in moved { if let next = mapped(key) { positions[next] = state } }
        for t in tabs {
            let next = mapped(t.path)
            guard next != t.path || affected.contains(t.path) || next.map(affected.contains) == true else { continue }
            t.capture()
            t.dispose()
            guard let next else {
                tabs.removeAll { $0 === t }
                continue
            }
            t.path = next
            t.sourceMode = t.editable && (!t.markdown || t.state["source"] as? Bool == true)
            positions[next] = t.state
        }
        active = nil
        if let t = tabs.first(where:{ $0 === prior }) ?? tabs.first {
            if !open(t.path,newTab:true,remember:false) { display() }
        } else { display() }
        if let graphPosition {
            restoring = true
            navigation.graphState = mappedEntry(["graph":graphPosition])?["graph"] as? JSONObject ?? graphPosition
            navigation.showGraph()
            restoring = false
        }
        if let root = workspace.root { search.update(root) }
        navigation.refresh()
        persistSoon()
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool { flushAll() }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        return chrome == nil || flushAll() ? .terminateNow : .terminateCancel
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification:Notification) {
        writing.cancelCurrent()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        tabs.forEach { $0.dispose() }
    }
    func alert(_ message:String) {
        let box = NSAlert()
        box.messageText = "SimaQ"
        box.informativeText = message
        box.runModal()
    }
    func notify(_ message:String) { chrome?.notify(message) }
}
