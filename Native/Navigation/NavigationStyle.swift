import AppKit

/// Colors are resolved from the same CSS variables as the shell. The document
/// outline has a separate palette from tree selections and search matches.
enum NavigationKind {
    case standard, search, outline

    func selection(_ theme:NativeTheme,sectionTint:NSColor?) -> NSColor {
        switch self {
        case .standard:
            guard let sectionTint else { return theme.selected }
            return theme.sidebar.blended(withFraction:theme.isDark ? 0.20 : 0.14,of:sectionTint) ?? theme.selected
        case .search: return theme.searchRow
        case .outline:
            let base = theme.background.blended(withFraction:0.19,of:NativeTheme.parseColor("#829baa")!) ?? theme.selected
            return theme.color("tana-event-bg",base)
        }
    }
    func text(_ theme:NativeTheme, selected:Bool) -> NSColor {
        guard self == .outline else { return selected ? theme.selectedText : theme.text }
        if selected {
            let base = theme.text.blended(withFraction:0.12,of:NativeTheme.parseColor("#658295")!) ?? theme.text
            return theme.color("tana-event",base)
        }
        if theme.isTana && !theme.isDark { return theme.text }
        return theme.text.blended(withFraction:0.25,of:theme.muted) ?? theme.text
    }

    static func outlineBackground(_ theme:NativeTheme) -> NSColor {
        if theme.isTana && !theme.isDark { return theme.surface }
        return theme.background.blended(withFraction:0.06,of:theme.text) ?? theme.sidebar
    }
}

/// AppKit normally repaints selected rows using the system accent, including
/// after the table loses focus. Keep AppKit selection and accessibility, and
/// render both states ourselves so the text and background stay paired.
@MainActor final class NavigationRowView: NSTableRowView {
    var kind: NavigationKind = .standard
    var sectionTint: NSColor?
    var hovered = false { didSet { if oldValue != hovered { needsDisplay = true } } }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    override var allowsVibrancy: Bool { false }
    override var isSelected: Bool {
        didSet {
            guard oldValue != isSelected else { return }
            needsDisplay = true
            for i in 0..<numberOfColumns { (view(atColumn:i) as? NavigationCell)?.setSelected(isSelected) }
        }
    }
    override func drawSelection(in dirtyRect:NSRect) {}
    override func drawBackground(in dirtyRect:NSRect) {
        guard isSelected || hovered else { return }
        let theme = NativeTheme.current
        (isSelected ? kind.selection(theme,sectionTint:sectionTint) : theme.hover).setFill()
        NSBezierPath(roundedRect:bounds.insetBy(dx:7,dy:0),xRadius:5,yRadius:5).fill()
    }
    override func drawDraggingDestinationFeedback(in dirtyRect:NSRect) {
        NativeTheme.current.accent.setStroke()
        NSBezierPath(roundedRect:bounds.insetBy(dx:7.5,dy:0.5),xRadius:5,yRadius:5).stroke()
    }
}
