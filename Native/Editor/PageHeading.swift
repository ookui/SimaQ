import AppKit

/// The title and YAML remain the original TextKit paragraphs. Only the first
/// level-one heading reserves space for a non-editable folder label.
extension NativeReaderView {
    private static let originalTitleStyle = NSAttributedString.Key("SimaOriginalTitleStyle")

    var pageFolder: String {
        let folder = (path as NSString).deletingLastPathComponent
        return (folder.isEmpty ? model.root?.lastPathComponent ?? "" : (folder as NSString).lastPathComponent).lowercased()
    }
    private var tagHeight: CGFloat { ceil(NativeTheme.current.bodyFont.pointSize * 0.83 * 1.61) }

    func stylePageTitle(after edit: NSRange? = nil) {
        let previous = titlePosition
        if let edit {
            if let previous, edit.location > previous { return }
            if previous == nil && storage.length > 0 {
                var heading = false
                storage.enumerateAttribute(NativeMarkdown.headingKey, in:edit) { value,_,stop in
                    if value as? Int == 1 { heading = true; stop.pointee = true }
                }
                if !heading { return }
            }
        }
        titlePosition = nil
        if storage.length > frontLength {
            let body = NSRange(location:frontLength,length:storage.length-frontLength)
            storage.enumerateAttribute(NativeMarkdown.headingKey,in:body) { value,range,stop in
                if value as? Int == 1 {
                    self.titlePosition = self.line(at:range.location).location
                    stop.pointee = true
                }
            }
        }
        guard previous != nil || titlePosition != nil else { return }
        if let previous, previous != titlePosition, previous < storage.length,
           let original = storage.attribute(Self.originalTitleStyle,at:previous,effectiveRange:nil) as? NSParagraphStyle {
            let old = line(at:previous)
            storage.addAttribute(.paragraphStyle,value:original,range:old)
            storage.removeAttribute(Self.originalTitleStyle,range:old)
        }
        text.setNeedsDisplay(text.visibleRect)
        guard let start = titlePosition, start < storage.length,
              let original = (storage.attribute(Self.originalTitleStyle,at:start,effectiveRange:nil)
                ?? storage.attribute(.paragraphStyle,at:start,effectiveRange:nil)) as? NSParagraphStyle,
              let p = original.mutableCopy() as? NSMutableParagraphStyle else { return }
        p.paragraphSpacingBefore = 0
        p.paragraphSpacing = tagHeight + 35
        storage.addAttributes([Self.originalTitleStyle:original, .paragraphStyle:p],range:line(at:start))
    }

    /// Read the last baseline, so the tag also follows a long, wrapped title.
    var pageTagRect: NSRect? {
        guard let start = titlePosition, start < storage.length, let layout = text.layoutManager else { return nil }
        var end = NSMaxRange(line(at:start))
        while end > start, [10,13].contains(source.character(at:end-1)) { end -= 1 }
        guard end > start else { return nil }
        let index = layout.glyphIndexForCharacter(at:end-1)
        let fragment = layout.lineFragmentRect(forGlyphAt:index,effectiveRange:nil)
        let baseline = fragment.minY + layout.location(forGlyphAt:index).y
        let theme = NativeTheme.current
        let descent = theme.font("h1-font",theme.size("h1-size",23)).descender
        let x = text.textContainerOrigin.x
        let y = ceil(text.textContainerOrigin.y + baseline - descent + 7)
        return NSRect(x:x,y:y,width:max(1,text.bounds.width-2*x),height:tagHeight)
    }

    func drawPageHeading(in dirty: NSRect) {
        guard let tag = pageTagRect, let context = NSGraphicsContext.current?.cgContext else { return }
        let rect = NSRect(x:0,y:0,width:text.bounds.width,height:tag.maxY+16)
        guard rect.intersects(dirty), rect.width > 1 else { return }
        let theme = NativeTheme.current
        let ink = pageAccent ?? theme.accent
        let base = theme.background
        let space = CGColorSpace(name:CGColorSpace.sRGB)!
        func mix(_ a:NSColor, _ b:NSColor, _ fraction:CGFloat) -> NSColor {
            let start = a.usingColorSpace(.sRGB) ?? a
            return start.blended(withFraction:fraction,of:b.usingColorSpace(.sRGB) ?? b) ?? a
        }
        let colors = [CGFloat(0.17),0.15,0.10,0.03,0].map { mix(base,ink,$0).cgColor }
        if let fill = CGGradient(colorsSpace:space,colors:colors as CFArray,locations:[0,0.24,0.51,0.82,1]) {
            context.saveGState()
            context.clip(to:rect)
            context.translateBy(x:rect.midX,y:0)
            context.scaleBy(x:rect.width*0.54,y:rect.height*1.03)
            context.drawRadialGradient(fill,startCenter:.zero,startRadius:0,endCenter:.zero,endRadius:1,options:.drawsAfterEndLocation)
            context.restoreGState()
        }
        let border = theme.color("border",.separatorColor)
        let edge = mix(base,border,0.45)
        NSGradient(colors:[edge,border,edge])?.draw(in:NSRect(x:0,y:rect.height-1,width:rect.width,height:1),angle:0)
        let name = "# " + pageFolder
        let font = NSFont.systemFont(ofSize:theme.bodyFont.pointSize * 0.83,weight:.medium)
        let labelWidth = ceil((name as NSString).size(withAttributes:[.font:font]).width)
        let badge = NSRect(x:tag.minX,y:tag.minY,width:min(tag.width,labelWidth+font.pointSize),height:tag.height)
        mix(base,ink,0.11).setFill()
        NSBezierPath(roundedRect:badge,xRadius:4,yRadius:4).fill()
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        let dark = (base.usingColorSpace(.sRGB)?.brightnessComponent ?? 1) < 0.5
        let label = dark ? mix(.white,ink,0.4) : mix(theme.text,ink,0.75)
        let y = floor(badge.midY-(font.ascender-font.descender+font.leading)*0.5)
        (name as NSString).draw(in:NSRect(x:badge.minX+font.pointSize*0.5,y:y,width:max(1,badge.width-font.pointSize),height:badge.height),
                                withAttributes:[.font:font,.foregroundColor:label,.paragraphStyle:p])
    }
}
