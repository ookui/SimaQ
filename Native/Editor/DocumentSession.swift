import AppKit

extension NativeReaderView {
    var draft: InlineNoteDraft? { model.inlineNote }

    /// Replacing the same path (external refresh, source switch) also starts a
    /// new undo generation. No delayed layout can move the new caret.
    func load(root: URL, path: String, text value: String, editable: Bool = true) {
        resizingImage?.image?.cancelResize()
        let base = root.standardizedFileURL.resolvingSymlinksInPath()
        let sameFile = self.path == path && base == model.root
        let oldOffset = contentView.bounds.minY
        saveScroll()
        scrollSave?.cancel()
        deferredBlocks?.cancel()
        applying = true
        defer { applying = false }
        dismissImageReference()
        currentCaption?.cancelEditing()
        currentCaption = nil
        text.clearLinkHover()
        text.breakUndoCoalescing()
        edits.removeAllActions()
        text.enteringBelowImage = false
        activeLine = nil
        editingSource = nil
        resetPendingChanges()
        persistentScroll = false
        searchRange = nil
        findRanges = []
        findIndex = nil
        findQuery = ""
        for block in blocks { block.view.removeFromSuperview() }
        blocks = []
        focusedTable = nil
        self.path = path
        projectID = base.path
        model.root = base
        model.noteReader = self
        NoteImageFiles.editors.add(model)
        model.inlineNote = nil
        let url = try? model.documentURL(path)
        self.editable = editable && url != nil
        text.isEditable = self.editable
        text.noteURL = self.editable ? url : nil
        text.assetDirectory = model.assetDirectory
        text.workspaceRoot = base
        editID = UUID()
        frontFolded = model.autoHideYaml
        frontHovered = false
        storage.setAttributedString(NSAttributedString(string: value))
        configureTheme()
        styleDocument()
        text.setSelectedRange(.init(location: frontMatterCollapsed ? frontLength : 0, length: 0))
        let y = sameFile ? oldOffset : UserDefaults.standard.double(forKey: preferencesKey)
        layoutSubtreeIfNeeded()
        positionBlocks()
        contentView.scroll(to: .init(x: 0, y: min(y, max(0, text.bounds.height - contentSize.height))))
        reflectScrolledClipView(contentView)
        persistentScroll = true
    }

    private func configureTheme() {
        let theme = NativeTheme.current
        text.insertionPointColor = theme.accent
        text.selectedTextAttributes = [.backgroundColor:theme.selection,.foregroundColor:theme.selectionText]
        text.linkTextAttributes = [.foregroundColor: theme.link, .underlineStyle: NSUnderlineStyle.single.rawValue]
        backgroundColor = theme.background
        drawsBackground = true
        lastWidth = 0
        needsLayout = true
    }

    func applyTheme() {
        resizingImage?.image?.cancelResize()
        guard !composing else { return }
        applying = true
        defer { applying = false }
        configureTheme()
        for block in blocks { (block.view as? NativeTableView)?.applyTheme() }
        styleDocument()
        refreshPassages()
    }

    @discardableResult func commitPendingEdits() -> Bool {
        guard !composing else { return false }
        currentCaption?.finishEditing()
        if pendingEdit != nil {
            finishChange()
            model.onChange?()
        }
        return !composing
    }

    /// Call only when this exact generation and text have been saved.
    func didSave() {
        if let draft { model.recycleRemovedImages(in: draft) }
    }

    func ensureDraft() -> Bool {
        guard editable, !applying, model.noteReader === self, let root = model.root, let url = text.noteURL else { return false }
        if model.inlineNote == nil {
            model.inlineNote = InlineNoteDraft(root: root, url: url)
            editID = model.inlineNote?.id
        }
        return draft?.id == editID
    }

    func textDidEndEditing(_ notification: Notification) {
        guard !applying, !changingBlock, !composing else { return }
        setActiveLine(nil)
        hoverFrontMatter(at:nil)
    }
}
