#if os(macOS)
import AppKit
typealias PaperBase = NSView
typealias PaperColor = NSColor
typealias PaperFont = NSFont
typealias PaperImage = NSImage
#elseif os(iOS)
import UIKit
typealias PaperBase = UIView
typealias PaperColor = UIColor
typealias PaperFont = UIFont
typealias PaperImage = UIImage
#endif

#if os(macOS) || os(iOS)
import CoreText
import QuartzCore

struct PaperNode: Decodable {
    let kind, fill, border, action, icon, text, tone, align, face: String
    let x, y, w, h, size, radius: CGFloat
    let focused: Bool
    let children: [PaperNode]
    var frame: CGRect { CGRect(x:x,y:y,width:w,height:h) }
    var isInput: Bool { ["field","search","secure","notes"].contains(kind) }
}

@MainActor final class PaperStyle {
    var palette = [String:PaperColor]()
    var timing = [String:Double]()
    var reduced = false, dark = false
    var scale:CGFloat = 1
    var event: (String,String)->Void = {_,_ in }
    var focus = ""
    var images = [String:PaperImage]()
    private var faces = [String:CTFontDescriptor]()
    private var fonts = [String:PaperFont]()
    init() {
        for (name,file) in ["regular":"Manrope-Variable","display":"Fraunces-Variable","italic":"Fraunces-Italic"] {
            if let url = Bundle.main.url(forResource:file,withExtension:"woff2"),
               let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] {
                faces[name] = descriptors.first
            }
        }
    }
    func configure(_ colors:[String:String]) {
        palette = colors.mapValues { raw in
            let n = UInt32(raw,radix:16) ?? 0
            return PaperColor(red:CGFloat(n >> 16)/255,green:CGFloat(n >> 8 & 255)/255,blue:CGFloat(n & 255)/255,alpha:1)
        }
    }
    func color(_ name:String) -> PaperColor { palette[name] ?? .clear }
    func duration(_ key:String)->Double { timing[reduced ? "reduced" : key] ?? 0 }
    func font(_ role:String,_ size:CGFloat) -> PaperFont {
        if role == "mono" { return .monospacedSystemFont(ofSize:size,weight:.semibold) }
        let key = "\(role)-\(size)"
        if let known = fonts[key] { return known }
        let family = ["italic","display"].contains(role) ? role : "regular"
        guard let face = faces[family] else {return .systemFont(ofSize:size)}
        let weight = role == "regular" ? 410 : role == "italic" ? 545 : role == "display" ? 680 : 645
        let variable = CTFontDescriptorCreateCopyWithVariation(face,0x77676874 as NSNumber,CGFloat(weight))
        let result = CTFontCreateWithFontDescriptor(variable,size,nil) as PaperFont
        fonts[key] = result
        return result
    }
    func image(_ name:String)->PaperImage? {
        if let image = images[name] { return image }
        #if os(macOS)
        guard let url = Bundle.main.url(forResource:name,withExtension:"svg"),let image = NSImage(contentsOf:url) else { return nil }
        #else
        guard let image = UIImage(named:name) else { return nil }
        #endif
        images[name] = image
        return image
    }
}

// Each semantic node mounts a native view. Using the same painter for the
// two hosts keeps the layout in logical points and the artwork resolution independent.
@MainActor final class PaperView: PaperBase {
    let item: PaperNode
    let style: PaperStyle
    var hover = false, pressed = false
    var clearCanvas = false
    var phase = ""
    var selectedField = false
    var parts = [PaperView]()
    var scrollHost: PaperBase?
    var displayText: String { phase.isEmpty || phase == "error" ? item.text : "" }
    var backing: CALayer {
        #if os(macOS)
        return layer!
        #else
        return layer
        #endif
    }
    var active: Bool { selectedField || (style.focus.isEmpty && item.focused) || item.action == style.focus && !style.focus.isEmpty }
    #if os(macOS)
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    #endif

    init(_ node:PaperNode, _ style:PaperStyle) {
        item = node
        self.style = style
        super.init(frame:node.frame)
        #if os(macOS)
        wantsLayer = true
        if !node.action.isEmpty {
            addTrackingArea(NSTrackingArea(rect:bounds,options:[.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self,userInfo:nil))
            setAccessibilityElement(true)
            setAccessibilityRole(node.isInput ? .textField : .button)
            setAccessibilityLabel(node.text.isEmpty ? node.action : node.text)
        }
        #else
        backgroundColor = .clear
        isOpaque = false
        isAccessibilityElement = !node.action.isEmpty && !node.isInput
        accessibilityLabel = node.text.isEmpty ? node.action : node.text
        accessibilityTraits = .button
        if !node.action.isEmpty && !node.isInput {
            let tap = UITapGestureRecognizer(target:self,action:#selector(tapped(_:)))
            tap.delegate = self
            addGestureRecognizer(tap)
            if node.kind == "slider" { addGestureRecognizer(UIPanGestureRecognizer(target:self,action:#selector(slid(_:)))) }
            addGestureRecognizer(UIHoverGestureRecognizer(target:self,action:#selector(hovered(_:))))
        }
        #endif
        if node.kind == "list" || node.kind == "form" {
            frame = node.frame.insetBy(dx:-9,dy:0)
            bounds = CGRect(x:-9,y:0,width:node.w+18,height:node.h)
        }
        let host = node.kind == "scroll" ? makeScroll() : self
        if node.isInput { installEditor() }
        for child in node.children {
            let part = PaperView(child,style)
            host.addSubview(part)
            parts.append(part)
        }
        updateShadow()
        if node.kind == "skeleton" && !style.reduced { shimmer() }
    }
    required init?(coder: NSCoder) { nil }
    #if os(macOS)
    override func mouseDown(with event:NSEvent) {
        if item.action.isEmpty {super.mouseDown(with:event);return}
        highlight(true)
    }
    override func mouseUp(with event:NSEvent) {
        guard !item.action.isEmpty else {super.mouseUp(with:event);return}
        highlight(false)
        let point = convert(event.locationInWindow,from:nil)
        if bounds.contains(point) { activate(point) }
    }
    override func mouseDragged(with event:NSEvent) {
        if item.kind == "slider" {activate(convert(event.locationInWindow,from:nil))}
        else {super.mouseDragged(with:event)}
    }
    override func mouseEntered(with event:NSEvent) { hover = true;refresh(style.duration("fast")) }
    override func mouseExited(with event:NSEvent) { hover = false;refresh(style.duration("fast")) }
    override func accessibilityPerformPress()->Bool { activate(CGPoint(x:bounds.midX,y:bounds.midY));return true }
    #else
    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {
        if !item.action.isEmpty {highlight(true)} else {super.touchesBegan(touches,with:event)}
    }
    override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) {
        if !item.action.isEmpty {highlight(false)} else {super.touchesCancelled(touches,with:event)}
    }
    #endif

    func makeScroll()->PaperBase {
        let size = CGSize(width:bounds.width,height:max(bounds.height,item.children.map{$0.frame.maxY}.max() ?? 0))
        #if os(macOS)
        let scroll = NSScrollView(frame:bounds)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        let host = FlippedPaperDocument(frame:CGRect(origin:.zero,size:size))
        scroll.documentView = host
        #else
        let scroll = UIScrollView(frame:bounds)
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.keyboardDismissMode = .interactive
        scroll.contentSize = size
        let host = UIView(frame:CGRect(origin:.zero,size:size))
        scroll.addSubview(host)
        #endif
        addSubview(scroll)
        scrollHost = scroll
        return host
    }
    func find(_ key:String)->PaperView? {
        if item.action == key || item.kind == key { return self }
        for part in parts { if let child = part.find(key) { return child } }
        return nil
    }
    func updateShadow() {
        let focus = active && (item.isInput || item.kind == "card")
        guard focus || ["card","sheet","button","thumb","alert","knob","selection"].contains(item.kind) else {return}
        let l = backing
        l.shadowColor = style.color(focus ? "accent" : item.kind == "button" || item.kind == "thumb" ? "primaryEnd" : "shadow").cgColor
        l.shadowRadius = focus ? (style.dark ? 8 : 0.5) : (item.kind == "sheet" ? 14 : item.kind == "card" ? 10 : 5)
        l.shadowOpacity = focus ? 0.25 : style.dark ? 0.43 : (item.kind == "button" ? 0.22 : 0.09)
        l.shadowOffset = CGSize(width:0,height:focus ? 0 : 4)
        l.shadowPath = CGPath(roundedRect:focus ? bounds.insetBy(dx:-3,dy:-3) : bounds,cornerWidth:item.radius,cornerHeight:item.radius,transform:nil)
    }
    func shimmer() {
        let shine = CAGradientLayer()
        shine.frame = bounds
        shine.startPoint = CGPoint(x:0,y:0.5)
        shine.endPoint = CGPoint(x:1,y:0.5)
        shine.colors = [style.color("skeleton").cgColor,style.color("shine").cgColor,style.color("skeleton").cgColor]
        shine.cornerRadius = item.radius
        backing.addSublayer(shine)
        let a = CABasicAnimation(keyPath:"locations")
        a.fromValue = [-1.0,-0.5,0.0]
        a.toValue = [1.0,1.5,2.0]
        a.duration = style.duration("shimmer")
        a.repeatCount = .infinity
        shine.add(a,forKey:"shine")
    }

    override func draw(_ rect:CGRect) {
        #if os(macOS)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        #else
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        #endif
        let n = item
        let path = CGPath(roundedRect:bounds,cornerWidth:n.radius,cornerHeight:n.radius,transform:nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let fill = phase == "success" ? "success" : (phase == "error" ? "danger" : n.fill)
        if !fill.isEmpty && !clearCanvas {
            let color = style.color(fill)
            if let end = style.palette[fill+"End"],let g = CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:[color.cgColor,end.cgColor] as CFArray,locations:nil) {
                ctx.drawLinearGradient(g,start:.zero,end:CGPoint(x:style.dark ? 0 : n.w*0.38,y:n.h),options:[.drawsAfterEndLocation])
            } else {
                ctx.setFillColor(color.withAlphaComponent(n.kind == "scrim" ? 0.43 : 1).cgColor)
                ctx.fill(bounds)
            }
        }
        if ["portrait","thumb","art"].contains(n.kind) {
            if let image = style.image(n.icon) {
                var box = bounds
                if n.kind == "portrait" {
                    let factor = n.w == n.h ? n.h/132 : n.h/140
                    box = CGRect(x:(n.w-factor*220)/2,y:(n.h-factor*140)/2,width:factor*220,height:factor*140)
                    if box.minX > 0 {
                        // Continue the exported SVG's full-bleed background at both edges.
                        drawImage(image, bounds)
                    }
                }
                drawImage(image,box)
            }
        }
        if ["card","sheet","alert"].contains(n.kind) {
            let f:CGFloat = n.kind == "sheet" ? 34 : 22
            ctx.move(to:CGPoint(x:n.w-f,y:0))
            ctx.addLine(to:CGPoint(x:n.w-f,y:f-5))
            ctx.addQuadCurve(to:CGPoint(x:n.w-f+5,y:f),control:CGPoint(x:n.w-f,y:f))
            ctx.addLine(to:CGPoint(x:n.w,y:f))
            ctx.closePath()
            ctx.setFillColor(style.color("flap").cgColor)
            ctx.setStrokeColor(style.color("crease").cgColor)
            ctx.setLineWidth(0.8)
            ctx.drawPath(using:.fillStroke)
        }
        if n.kind == "label" || n.kind == "button" { lettering(ctx) }
        for part in parts {
            let child = part.item
            let focus = part.active && (child.isInput || child.kind == "card")
            let rect = child.frame.insetBy(dx:focus ? -3 : 0,dy:focus ? -3 : 0)
            guard focus || ["button","card","alert","thumb"].contains(child.kind) else {continue}
            ctx.saveGState()
            let color = focus || child.kind == "thumb" ? "accent" : (child.kind == "button" ? "primaryEnd" : "shadow")
            let alpha:CGFloat = focus ? (style.dark ? 0.34 : 0.24) : child.kind == "card" ? (style.dark ? 0.4 : 0.08) : 0.21
            let tint = style.color(color).withAlphaComponent(alpha).cgColor
            if !focus || style.dark {
                ctx.setShadow(offset:CGSize(width:0,height:focus ? 0 : 5),blur:child.kind == "alert" ? 30 : 14,color:tint)
            }
            ctx.setFillColor(focus ? tint : style.color(child.fill).cgColor)
            let radius = child.radius+(focus ? 3 : 0)
            ctx.addPath(CGPath(roundedRect:rect,cornerWidth:radius,cornerHeight:radius,transform:nil))
            ctx.fillPath()
            ctx.restoreGState()
        }
        if n.kind == "stepper" {
            ctx.setFillColor(style.color("fieldLine").cgColor)
            for x in [CGFloat(44),n.w-45] {ctx.fill(CGRect(x:x,y:0,width:1,height:n.h))}
        }
        if n.kind == "search" {
            icon("search",at:CGRect(x:14,y:(n.h-15)/2,width:15,height:15),color:style.color("muted"),ctx)
            #if os(macOS)
            if n.w > 190 {
                let key = CGRect(x:n.w-40,y:9,width:27,height:22)
                ctx.setFillColor(style.color("amber").cgColor)
                ctx.addPath(CGPath(roundedRect:key,cornerWidth:6,cornerHeight:6,transform:nil))
                ctx.fillPath()
                ctx.setStrokeColor(style.color("strong").cgColor)
                ctx.addPath(CGPath(roundedRect:key,cornerWidth:6,cornerHeight:6,transform:nil))
                ctx.strokePath()
                ("⌘K" as NSString).draw(at:CGPoint(x:key.minX+5,y:13),withAttributes:[.font:style.font("mono",10),.foregroundColor:style.color("soft")])
            }
            #endif
        }
        if hover || pressed {
            ctx.setFillColor(style.color(pressed ? "press" : "hover").withAlphaComponent(pressed ? 0.13 : 0.045).cgColor)
            ctx.fill(bounds)
        }
        if !n.border.isEmpty {
            ctx.addPath(path)
            ctx.setStrokeColor(style.color(active && n.border != "error" ? "accent" : n.border).cgColor)
            ctx.setLineWidth(active && n.isInput ? 3 : 2)
            if n.kind == "empty" {ctx.setLineDash(phase:0,lengths:[3,3])}
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    func drawImage(_ image:PaperImage,_ box:CGRect) {
        #if os(macOS)
        image.draw(in:box,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        #else
        image.draw(in:box)
        #endif
    }
    func icon(_ key:String,at box:CGRect,color:PaperColor,_ ctx:CGContext) {
        guard let image = style.image("i-"+key) else {return}
        ctx.saveGState()
        ctx.beginTransparencyLayer(auxiliaryInfo:nil)
        drawImage(image,box)
        ctx.setBlendMode(.sourceIn)
        ctx.setFillColor(color.cgColor)
        ctx.fill(box)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    func lettering(_ ctx:CGContext) {
        let n = item
        let title = displayText
        let ink = style.color(n.tone)
        let imageSize = !phase.isEmpty || n.icon.isEmpty ? 0 : max(13,n.size+1)
        let prefix = imageSize == 0 ? 0 : imageSize + (title.isEmpty ? 0 : 6)
        let lines = title.components(separatedBy:"\n")
        var point = n.size * style.scale
        let width = n.w - prefix - (n.kind == "button" ? 10 : 0)
        func line(_ text:String)->NSAttributedString {
            let result = NSMutableAttributedString()
            for (index,part) in text.components(separatedBy:"|").enumerated() {
                let attributes:[NSAttributedString.Key:Any] = [.font:style.font(index == 0 ? n.face : "italic",point), .foregroundColor:index == 0 ? ink : style.color("link"), .kern:n.face == "caps" ? 1.25 : (n.face == "display" || index > 0 ? -point*(point > 30 ? 0.029 : 0.006) : 0)]
                result.append(NSAttributedString(string:part,attributes:attributes))
            }
            return result
        }
        let widest = lines.map{line($0).size().width}.max() ?? 0
        if widest > width && widest > 0 {point *= max(0.1,width/widest)}
        point = min(point,n.h/CGFloat(lines.count)/1.14)
        let step = min(point*1.4,n.h/CGFloat(lines.count))
        for (i,s) in lines.enumerated() {
            let run = line(s)
            let size = run.size()
            let x = n.align == "center" ? (n.w-size.width-prefix)/2 : (n.align == "right" ? n.w-size.width-prefix : 0)
            let mid = n.h/2 + step*(CGFloat(i)-CGFloat(lines.count-1)/2)
            if imageSize > 0 { icon(n.icon,at:CGRect(x:x,y:mid-imageSize/2,width:imageSize,height:imageSize),color:style.color(pressed ? "press" : hover ? "hover" : n.tone),ctx) }
            run.draw(at:CGPoint(x:x+prefix,y:mid-size.height/2))
        }
    }
}
#if os(macOS)
final class FlippedPaperDocument: NSView { override var isFlipped:Bool {true} }
#endif
#endif
