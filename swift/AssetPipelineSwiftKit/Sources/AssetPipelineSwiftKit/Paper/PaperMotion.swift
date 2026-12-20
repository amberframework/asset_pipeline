#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
#if os(macOS) || os(iOS)
import QuartzCore

// Changes operate on mounted siblings, so a pushed page is opaque for
// the whole gesture and its controls remain native once settled.
extension PaperView {
    func find(_ kind:String,action:String)->PaperView? {
        if item.kind == kind && item.action == action {return self}
        for part in parts { if let child = part.find(kind,action:action) {return child} }
        return nil
    }
    func indicator() {
        let shape = CAShapeLayer()
        shape.name = "phase"
        shape.frame = CGRect(x:bounds.midX-9,y:bounds.midY-9,width:18,height:18)
        let path = CGMutablePath()
        if phase == "success" {
            path.move(to:CGPoint(x:2,y:9))
            path.addLine(to:CGPoint(x:7,y:14))
            path.addLine(to:CGPoint(x:16,y:4))
        } else if phase == "busy" {
            path.addArc(center:CGPoint(x:9,y:9),radius:7,startAngle:0,endAngle:CGFloat.pi*1.5,clockwise:false)
        } else if !style.reduced {
            let shake = CAKeyframeAnimation(keyPath:"transform.translation.x")
            shake.values = [0,-4,4,-2,2,0]
            shake.duration = style.duration("smooth")
            backing.add(shake,forKey:"error")
            return
        }
        shape.path = path
        shape.strokeColor = style.color(phase == "success" ? "done" : "terminal").cgColor
        shape.lineWidth = 2
        shape.lineCap = .round
        shape.fillColor = nil
        backing.addSublayer(shape)
        guard !style.reduced else {return}
        let a = CABasicAnimation(keyPath:phase == "busy" ? "transform.rotation" : "strokeEnd")
        a.fromValue = 0
        a.toValue = phase == "busy" ? 2*Double.pi : 1
        a.duration = style.duration(phase == "busy" ? "spin" : "smooth")
        if phase == "busy" {a.repeatCount = .infinity}
        shape.add(a,forKey:"phase")
    }
    enum Change {
        case reveal, resolve, push(String), pop, present, dismiss, theme, filter, control, replace
    }
    func all(_ kind:String)->[PaperView] {
        (item.kind == kind ? [self] : []) + parts.flatMap{$0.all(kind)}
    }
    func animate(_ path:String, from:Double,to:Double,over seconds:Double,delay:Double = 0) {
        let a = CABasicAnimation(keyPath:path)
        a.fromValue = from
        a.toValue = to
        a.duration = seconds
        a.beginTime = backing.convertTime(CACurrentMediaTime(),from:nil) + delay
        a.fillMode = .both
        a.isRemovedOnCompletion = false
        a.timingFunction = CAMediaTimingFunction(controlPoints:0.22,1,0.36,1)
        backing.add(a,forKey:path)
    }
    func fade(_ seconds:Double, delay:Double = 0) {
        animate("opacity",from:0,to:1,over:seconds,delay:delay)
    }
    func transition(from old:PaperView,change:Change) {
        let fast = style.duration("fast"), spring = style.duration("smooth")
        var span = fast
        if style.reduced { fade(fast) }
        else {
            switch change {
            case .theme:
                span = style.duration("theme")
                fade(span)
            case .reveal:
                let time = style.duration("resolve")
                span = time * 1.5
                old.animate("transform.translation.y",from:0,to:-16,over:time)
                old.animate("opacity",from:1,to:0,over:time)
                animate("transform.translation.y",from:16,to:0,over:time,delay:time/2)
                fade(time,delay:time/2)
            case .resolve:
                let cards = all("card")
                let time = style.duration("resolve")
                span = time + Double(cards.count)*style.duration("step")
                for (index,card) in cards.enumerated() {
                    let delay = Double(index)*style.duration("step")
                    if let placeholder = old.all("placeholder").dropFirst(index).first,
                       let parent = card.superview {
                        placeholder.removeFromSuperview()
                        placeholder.frame = card.frame
                        parent.addSubview(placeholder)
                        placeholder.animate("opacity",from:1,to:0,over:time,delay:delay)
                        DispatchQueue.main.asyncAfter(deadline:.now()+span) {placeholder.removeFromSuperview()}
                    }
                    card.fade(time,delay:delay)
                }
            case .present,.dismiss:
                span = style.duration("sheet")
                let up:Bool
                if case .present = change {up = true} else {up = false}
                let front = up ? self : old
                let behind = up ? old : self
                if !up {old.removeFromSuperview(); superview?.addSubview(old)}
                #if os(iOS)
                front.animate("transform.translation.y",from:up ? bounds.height : 0,to:up ? 0 : bounds.height,over:span)
                behind.backing.cornerRadius = 24
                behind.backing.masksToBounds = true
                behind.animate("transform.scale",from:up ? 1 : 0.94,to:up ? 0.94 : 1,over:span)
                behind.animate("opacity",from:up ? 1 : 0.9,to:up ? 0.9 : 1,over:span)
                #else
                front.find("sheet")?.animate("transform.translation.x",from:up ? 60 : 0,to:up ? 0 : 60,over:span)
                front.animate("opacity",from:up ? 0 : 1,to:up ? 1 : 0,over:span)
                #endif
            case .push,.pop:
                span = style.duration("push")
                let forward:Bool
                if case .push = change {forward = true} else {forward = false}
                let detail = forward ? self : old
                let list = forward ? old : self
                if !forward {old.removeFromSuperview();superview?.addSubview(old)}
                #if os(iOS)
                // Move only the two opaque content regions. Each bar
                // occupies the same rect for the duration of a push.
                detail.clearCanvas = true
                detail.setNeedsDisplay()
                detail.find("scroll")?.edgeShadow()
                detail.find("scroll")?.animate("transform.translation.x",from:forward ? bounds.width : 0,to:forward ? 0 : bounds.width,over:span)
                list.find("scroll")?.animate("transform.translation.x",from:forward ? 0 : -0.30*bounds.width,to:forward ? -0.30*bounds.width : 0,over:span)
                list.find("scroll")?.animate("opacity",from:forward ? 1 : 0.9,to:forward ? 0.9 : 1,over:span)
                for kind in ["navigation","toolbar"] {
                    detail.find(kind)?.animate("opacity",from:forward ? 0 : 1,to:forward ? 1 : 0,over:fast,delay:forward ? fast : 0)
                }
                #else
                if let sheet = detail.find("sheet") {
                    let source:PaperView?
                    if case .push(let key) = change {source = list.find(key)} else {source = list.find("card")}
                    let rect = source.map{$0.convert($0.bounds,to:list)} ?? sheet.frame
                    detail.clearCanvas = true
                    detail.needsDisplay = true
                    for (path,distance) in [("x",rect.midX-sheet.frame.midX),("y",rect.midY-sheet.frame.midY)] {
                        sheet.animate("transform.translation."+path,from:forward ? distance : 0,to:forward ? 0 : distance,over:span)
                    }
                    sheet.animate("transform.scale",from:forward ? 0.36 : 1,to:forward ? 1 : 0.36,over:span)
                    sheet.animate("opacity",from:forward ? 0 : 1,to:forward ? 1 : 0,over:fast,delay:forward ? 0 : span-fast)
                }
                #endif
            case .filter,.control:
                span = spring
                for kind in ["selection","knob","thumb","marker"] {
                    guard let a = old.find(kind),let b = find(kind) else {continue}
                    let start = a.convert(a.bounds,to:old), finish = b.convert(b.bounds,to:self)
                    b.animate("transform.translation.x",from:start.midX-finish.midX,to:0,over:spring)
                    b.animate("transform.translation.y",from:start.midY-finish.midY,to:0,over:spring)
                }
                if let a = old.find("stepper")?.parts.first(where:{$0.item.face == "digit"}),
                   let b = find("stepper")?.parts.first(where:{$0.item.face == "digit"}), a.item.text != b.item.text {
                    let sign:Double = (Int(a.item.text) ?? 0) < (Int(b.item.text) ?? 0) ? 1 : -1
                    b.animate("transform.translation.y",from:sign*b.item.h*1.1,to:0,over:spring)
                    b.fade(spring)
                }
                for card in all("card") {
                    if let prior = old.find(card.item.action) {
                        for (axis,distance) in [("x",prior.frame.minX-card.frame.minX),("y",prior.frame.minY-card.frame.minY)] {
                            card.animate("transform.translation."+axis,from:distance,to:0,over:spring)
                        }
                        if prior.find("status")?.item.fill != card.find("status")?.item.fill { card.find("status")?.fade(spring) }
                    }
                }
                fade(fast)
            case .replace: fade(fast)
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+span) { [weak self] in
            old.removeFromSuperview()
            self?.clearCanvas = false
            #if os(macOS)
            self?.needsDisplay = true
            #else
            self?.setNeedsDisplay()
            #endif
        }
    }
    func edgeShadow() {
        backing.shadowColor = PaperColor.black.cgColor
        backing.shadowOpacity = 0.24
        backing.shadowOffset = CGSize(width:-5,height:0)
        backing.shadowRadius = 10
    }
}
#endif
