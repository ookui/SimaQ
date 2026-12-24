import AppKit

/// The editor owns presentation and gestures. The host validates paths and
/// commits changes using its own document and attachment lifecycle.
extension EditorModel {
    var imageAssetRoot: URL? { root }
    var doubleClickResetsImageSize: Bool { true }
    static func imageReferencePath(_ path: String) -> String { NotePaste.assetPath(path) }
    func mayMoveImage(_ url: URL) -> Bool { (try? documentKey(for:url)) != nil }

    func localMediaURL(_ src: String, path: String, wiki: Bool) throws -> URL {
        guard let relative = src.prefix(while: { $0 != "?" && $0 != "#" }).removingPercentEncoding,
              !relative.hasPrefix("//"), !relative.contains("\0"), URL(string:relative)?.scheme == nil else {
            throw Failure("图片或视频路径无效。")
        }
        let directory = try documentURL(path).deletingLastPathComponent()
        let rootRelative = relative.hasPrefix("/")
        let base = rootRelative ? (root ?? directory) : directory
        var url = base.appendingPathComponent(rootRelative ? String(relative.dropFirst()) : relative).standardizedFileURL.resolvingSymlinksInPath()
        _ = try documentKey(for:url)
        if !rootRelative, !fm.fileExists(atPath:url.path), !relative.split(separator:"/").contains("..") {
            let folder = directory.appendingPathComponent(assetDirectory)
            let alternative = folder.appendingPathComponent(relative).standardizedFileURL.resolvingSymlinksInPath()
            if (try? documentKey(for:alternative)) != nil, fm.fileExists(atPath:alternative.path) {
                url = alternative
            } else if wiki, let key = wikiImagePath?(relative) {
                url = try documentURL(key)
            }
        }
        return url
    }
}

extension NativeReaderView {
    var mediaEditingAllowed: Bool { true }
    func ensureMediaDraft() -> Bool { ensureDraft() }
}

extension NativeMediaView {
    func imageMoveBody() throws -> String? {
        reader?.text.string
    }

    func commitImageMove(from source: URL, to target: URL, body: String, range: NSRange, replacement: String) throws {
        guard let reader, reader.text.string == body, !reader.composing, reader.ensureDraft() else {
            throw Failure("正文已更新，请重新选择图片。")
        }
        try fm.copyItem(at:source,to:target)
        // Reuse the same undoable change path as drag, reference and caption edits.
        // Orphans are checked only after the host has saved the new reference.
        onChange?(replacement)
        model.onSave?()
    }
}

extension NoteImageClipboard {
    // Same-page paste can keep a reference to an existing asset, including
    // SimaQ's workspace-level attachment folder reached via "../".
    static func onDisk(_ source: NativeMediaSource, beside note: URL) -> Bool {
        guard let relative = source.src?.prefix(while: { $0 != "?" && $0 != "#" }).removingPercentEncoding,
              !relative.isEmpty, !relative.contains("\0"), !relative.hasPrefix("//") else { return false }
        let parent = note.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        let root = (NotePaste.workspaceRoot ?? parent).standardizedFileURL.resolvingSymlinksInPath()
        let prefix = root.path == "/" ? "/" : root.path + "/"
        func exists(_ base: URL, _ path: String) -> Bool {
            let file = base.appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath()
            return file.path.hasPrefix(prefix) && fm.fileExists(atPath:file.path)
        }
        if relative.hasPrefix("/") { return exists(root,String(relative.dropFirst())) }
        if exists(parent,relative) { return true }
        guard !relative.split(separator:"/").contains("..") else { return false }
        return exists(parent.appendingPathComponent(NotePaste.directory),relative)
    }
}

/// Keep dropped references beside their note. The source file is never moved.
enum PageAttachment {
    static func insert(_ file: URL, name: String, beside note: URL, label: String = "") throws -> String {
        let folder = try NotePaste.assetFolder(beside: note, directory: NotePaste.directory, root: NotePaste.workspaceRoot)
        guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw Failure("请选择文件。") }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = (name as NSString).lastPathComponent
        let filename = UUID().uuidString + "-" + name
        let relative = NotePaste.directory + "/" + filename
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~/")
        guard let src = relative.addingPercentEncoding(withAllowedCharacters: allowed) else { throw Failure("无法生成附件路径。") }
        try fm.copyItem(at: file, to: Files.child(folder, filename))
        let link = NotePaste.link(label.isEmpty ? name : label, src)
        guard NoteVideo.mime((name as NSString).pathExtension) != nil else { return link }
        return "<video controls playsinline src=\"\(src)\"></video>\n\n" + link
    }
}
