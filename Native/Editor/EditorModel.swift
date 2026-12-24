import AppKit

let fm = FileManager.default
struct Failure: LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

enum Files {
    static func child(_ root: URL, _ path: String) throws -> URL {
        let parts = path.components(separatedBy: "/")
        guard !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." || $0.contains("\0") }) else { throw Failure("文件路径无效。") }
        let base = root.standardizedFileURL.resolvingSymlinksInPath()
        var url = base
        for part in parts {
            url = url.appendingPathComponent(part)
            if let link = try? fm.destinationOfSymbolicLink(atPath: url.path) {
                let target = URL(fileURLWithPath: link, relativeTo: url.deletingLastPathComponent()).standardizedFileURL
                guard fm.fileExists(atPath: target.path) else { throw Failure("资料链接失效。") }
                url = target.resolvingSymlinksInPath()
            }
            guard url.path.hasPrefix(base.path + "/") else { throw Failure("链接指向所选目录之外。") }
        }
        return url
    }
}

enum MaterialLinks {
    static func isWeb(_ source: String) -> Bool {
        guard let scheme = URL(string: source)?.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }
}

/// The host owns file versions, conflicts and saving. TextKit is the only live copy.
/// The draft keeps only state needed by media edits during this editing session.
@MainActor final class InlineNoteDraft {
    let id = UUID()
    let root: URL
    let url: URL
    var removedImages: [URL: NoteImageFile] = [:]
    init(root: URL, url: URL) {
        self.root = root
        self.url = url
    }
}

@MainActor final class EditorModel {
    var language = "zh-Hans" {
        didSet {
            guard oldValue != language, let reader = noteReader else { return }
            for block in reader.blocks { (block.view as? NativeTableView)?.language = language }
        }
    }
    func menuTitle(_ title: String) -> String { EditorMenu.title(title, in:language) }
    var autoHideYaml = true
    var highlightColor = "yellow"
    var onChange: (() -> Void)?
    var onSave: (() -> Void)?
    var onFollow: ((String) -> Void)?
    var wikiImagePath: ((String) -> String?)?
    /// Include unsaved, non-TextKit sources in the last check before moving
    /// an otherwise unreferenced managed image to the Trash.
    var openDrafts: (() -> [String])?
    var onFollowWiki: ((String) -> Void)?
    var onPickLink: (() -> Void)?
    var onContextMenu: ((NSMenu) -> Void)?
    var onKeyDown: ((NSEvent) -> Bool)?
    var onError: ((String) -> Void)?
    var onNotice: ((String) -> Void)?
    var error: String = "" { didSet { onError?(error) } }
    var notice: String = "" { didSet { onNotice?(notice) } }
    var root: URL?
    var inlineNote: InlineNoteDraft?
    weak var noteReader: NativeReaderView?
    let noteImages = NoteImageFiles()
    var assetDirectory = "assets" {
        didSet { noteReader?.text.assetDirectory = assetDirectory }
    }

    /// Accept ../ only to address the configured workspace-level image folder.
    /// Resolve it from the authorized root and reject every symlink in a write path.
    func withAssets<T>(_ action: () throws -> T) rethrows -> T {
        try NotePaste.$workspaceRoot.withValue(root) {
            try NotePaste.$directory.withValue(assetDirectory, operation: action)
        }
    }
    func canEditNote(_ path: String) -> Bool {
        path == noteReader?.path && noteReader?.editable == true
    }
    func documentURL(_ path: String) throws -> URL {
        guard let root else { throw Failure("尚未打开工作区。") }
        return try Files.child(root, path)
    }
    func documentKey(for url: URL) throws -> String {
        guard let root else { throw Failure("尚未打开工作区。") }
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        let prefix = root.path == "/" ? "/" : root.path + "/"
        guard resolved.isFileURL, resolved.path.hasPrefix(prefix) else { throw Failure("链接超出工作区。") }
        return String(resolved.path.dropFirst(prefix.count))
    }
    func attempt(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}
