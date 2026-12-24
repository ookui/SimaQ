import AppKit

extension NativeReaderView {
    /// Fade the surrounding paragraphs at draw time. This never applies styles
    /// to text storage, so it cannot change selection, composition or undo.
    func drawFocus(in rect: NSRect) {
        guard focusMode, window?.firstResponder === text, let activeLine,
              let layout = text.layoutManager, let container = text.textContainer,
              NSMaxRange(activeLine) <= storage.length else { return }
        let active: NSRect
        if activeLine.length > 0 {
            let glyphs = layout.glyphRange(forCharacterRange:activeLine, actualCharacterRange:nil)
            active = layout.boundingRect(forGlyphRange:glyphs,in:container)
        } else { active = layout.extraLineFragmentRect }
        guard !active.isEmpty else { return }
        let top = active.minY + text.textContainerOrigin.y
        let bottom = active.maxY + text.textContainerOrigin.y
        NativeTheme.current.background.withAlphaComponent(0.45).setFill()
        if rect.minY < top { NSRect(x:rect.minX,y:rect.minY,width:rect.width,height:min(rect.maxY,top)-rect.minY).fill() }
        if rect.maxY > bottom { NSRect(x:rect.minX,y:max(rect.minY,bottom),width:rect.width,height:rect.maxY-max(rect.minY,bottom)).fill() }
    }

    func updateWritingModes() {
        if focusMode { text.setNeedsDisplay(text.visibleRect) }
        guard typewriter, !composing, !applying, !changingBlock, !trackingMouse,
              !centering, text.selectedRange().length == 0 else { return }
        centering = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.centering = false
            guard self.typewriter, !self.composing, !self.trackingMouse,
                  self.window?.firstResponder === self.text, let layout = self.text.layoutManager else { return }
            let at = self.text.selectedRange().location
            guard at <= self.storage.length, self.storage.length > 0 else { return }
            let line: NSRect
            if at == self.storage.length && !layout.extraLineFragmentRect.isEmpty { line = layout.extraLineFragmentRect }
            else { line = layout.lineFragmentRect(forGlyphAt:layout.glyphIndexForCharacter(at:min(at,self.storage.length-1)),effectiveRange:nil) }
            let y = max(0, line.midY + self.text.textContainerOrigin.y - self.contentSize.height / 2)
            var next = self.contentView.bounds
            next.origin.y = y.rounded()
            self.contentView.scroll(to:self.contentView.constrainBoundsRect(next).origin)
            self.reflectScrolledClipView(self.contentView)
        }
    }
}
