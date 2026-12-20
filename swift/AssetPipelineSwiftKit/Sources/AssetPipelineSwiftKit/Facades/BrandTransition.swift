#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension BrandButton {
    func submit(_ success:@escaping ()->Bool,completion:@escaping ()->Void) {
        guard phase == "" else {return}
        let press = S.time("press")
        #if os(macOS)
        highlight(true)
        #else
        isHighlighted = true
        #endif
        DispatchQueue.main.asyncAfter(deadline:.now()+press) {
            #if os(macOS)
            self.highlight(false)
            #else
            self.isHighlighted = false
            #endif
            self.phase = "busy"
            self.redrawComponent()
            self.indicator()
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+press+S.time("busy")) {
            let ok = success()
            self.phase = ok ? "success" : "error"
            self.componentLayer.sublayers?.filter{$0.name == "phase"}.forEach{$0.removeFromSuperlayer()}
            self.redrawComponent()
            self.indicator()
            DispatchQueue.main.asyncAfter(deadline:.now()+S.time(ok ? "success" : "smooth")) {
                self.phase = ""
                self.componentLayer.sublayers?.filter{$0.name == "phase"}.forEach{$0.removeFromSuperlayer()}
                self.redrawComponent()
                completion()
            }
        }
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
        } else if !S.reduced {
            let shake = CAKeyframeAnimation(keyPath:"transform.translation.x")
            shake.values = [0,-4,4,-2,2,0]
            shake.duration = S.time("smooth")
            componentLayer.add(shake,forKey:"error")
            return
        }
        shape.path = path
        shape.strokeColor = S.color(phase == "success" ? "done" : "terminal").cgColor
        shape.lineWidth = 2
        shape.lineCap = .round
        shape.fillColor = nil
        componentLayer.addSublayer(shape)
        guard !S.reduced else {return}
        let a = CABasicAnimation(keyPath:phase == "busy" ? "transform.rotation" : "strokeEnd")
        a.fromValue = 0
        a.toValue = phase == "busy" ? 2*Double.pi : 1
        a.duration = S.time(phase == "busy" ? "spin" : "smooth")
        if phase == "busy" {a.repeatCount = .infinity}
        shape.add(a,forKey:"phase")
    }
}

extension APSKPlatformView {
    func interpolate(_ path:String,_ from:Double,_ to:Double,_ seconds:Double,delay:Double = 0) {
        guard seconds > 0 else {return}
        let a = CABasicAnimation(keyPath:path)
        a.fromValue = from
        a.toValue = to
        a.duration = seconds
        a.beginTime = componentLayer.convertTime(CACurrentMediaTime(),from:nil) + delay
        a.fillMode = .both
        a.timingFunction = CAMediaTimingFunction(controlPoints:0.22,1,0.36,1)
        componentLayer.add(a,forKey:path)
    }
    func components(_ key:String)->[APSKPlatformView] {
        (componentID == key ? [self] : []) + subviews.flatMap{$0.components(key)}
    }
}

// The incoming view has its own opaque canvas throughout a push.
@MainActor enum BrandTransition {
    case reveal, resolve, push, pop, present, dismiss, theme, control
    typealias S = ComponentStyle
    func run(from old:APSKPlatformView,to next:APSKPlatformView) {
        var span = S.time("fast")
        if S.reduced {next.interpolate("opacity",0,1,span)}
        else {
            switch self {
            case .theme:
                span = S.time("theme")
                next.interpolate("opacity",0,1,span)
            case .reveal:
                let time = S.time("resolve")
                span = time*1.5
                old.interpolate("transform.translation.y",0,-S.inset,time)
                old.interpolate("opacity",1,0,time)
                next.interpolate("transform.translation.y",S.inset,0,time,delay:time/2)
                next.interpolate("opacity",0,1,time,delay:time/2)
            case .resolve:
                let cards = next.components("Card").filter{($0 as? BrandSurface)?.onPress != nil}
                let time = S.time("resolve")
                span = time + Double(cards.count)*S.time("step")
                next.interpolate("opacity",0,1,time)
                for (index,card) in cards.enumerated() {
                    card.interpolate("opacity",0,1,time,delay:Double(index)*S.time("step"))
                }
            case .present,.dismiss,.push,.pop:
                let forward = self == .push || self == .present
                let sheet = self == .present || self == .dismiss
                span = S.time(sheet ? "sheet":"push")
                #if os(iOS)
                let front = forward ? next : old
                let back = forward ? old : next
                if !forward {front.superview?.bringSubviewToFront(front)}
                let distance = sheet ? next.bounds.height : next.bounds.width
                front.interpolate(sheet ? "transform.translation.y":"transform.translation.x",forward ? distance : 0,forward ? 0 : distance,span)
                if sheet {
                    back.interpolate("transform.scale",forward ? 1 : 0.94,forward ? 0.94 : 1,span)
                } else {
                    back.interpolate("transform.translation.x",forward ? 0 : -distance*0.3,forward ? -distance*0.3 : 0,span)
                }
                back.interpolate("opacity",forward ? 1 : 0.9,forward ? 0.9 : 1,span)
                #else
                let column = next.findComponent("ScrollView") ?? next
                column.interpolate("transform.translation.x",forward ? 48 : -48,0,span)
                column.interpolate("opacity",0,1,S.time("resolve"))
                #endif
            case .control:
                for (before,after) in zip(old.components("selection"),next.components("selection")) {
                    after.interpolate("transform.translation.x",before.frame.midX-after.frame.midX,0,span)
                }
                next.interpolate("opacity",0,1,span)
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+span) {old.removeFromSuperview()}
    }
}
