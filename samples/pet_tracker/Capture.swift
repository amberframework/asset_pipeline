#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension Host {
    func png()->Data {
        #if os(macOS)
        let rect = frame.bounds
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(rect.width*2),pixelsHigh:Int(rect.height*2),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        rep.size = rect.size
        frame.layoutSubtreeIfNeeded()
        frame.cacheDisplay(in:rect,to:rep)
        return rep.representation(using:.png,properties:[:])!
        #else
        frame.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(bounds:frame.bounds,format:format).pngData { ctx in frame.layer.render(in:ctx.cgContext) }
        #endif
    }

    func audit(_ parent:PaperBase, _ result:inout [String])->Int {
        var count = 0
        for view in parent.subviews {
            if let node = view as? PaperView {
                count += 1
                let local = parent.bounds.insetBy(dx:-0.5,dy:-0.5)
                if !local.contains(view.frame) {result.append("\(node.item.kind) \(view.frame) outside \(parent.bounds)")}
                let converted = view.convert(view.bounds,to:frame)
                if converted.minX < -0.5 || converted.maxX > frame.bounds.width+0.5 {result.append("\(node.item.kind) outside window \(converted)")}
            }
            count += audit(view,&result)
        }
        return count
    }

    func captures() throws {
        guard let target else {return}
        let chapters = ["03-list","06-full-form","01-empty","02-add-pet","04-detail-edit","05a-remove-confirm","05b-remove-after","07a-signin","07b-loading"]
        #if os(macOS)
        let platform = "mac"
        let sizes = [(1280,820,0,0),(900,640,0,0),(1440,900,0,0)]
        #else
        let platform = "iphone"
        let sizes = [(393,852,59,34),(375,667,20,0),(402,874,62,34),(440,956,62,34)]
        #endif
        var report = "platform,size,large,dark,screen,nodes,violations\n"
        var failures = [String]()
        for (w,h,t,b) in sizes {
            top = CGFloat(t)
            bottom = CGFloat(b)
            frame.frame = CGRect(x:0,y:0,width:w,height:h)
            for large in [false,true] {
                for dark in [false,true] {
                    flags = (flags & 1) | (large ? 2 : 0) | (dark ? 4 : 0)
                    for name in chapters {
                        let chapter = name.split(separator:"-")[0]
                        render("start"+chapter)
                        let key = name+"-"+platform+(dark ? "-dark" : "")
                        if w == sizes[0].0 && !large {
                            try png().write(to:target.appendingPathComponent(key+".png"))
                        }
                        var issues = [String]()
                        let count = audit(frame,&issues)
                        let row = "\(platform),\(w)x\(h),\(large),\(dark),\(name),\(count),\(issues.count)"
                        report += row+"\n"
                        failures += issues.map{row+" "+$0}
                    }
                }
            }
        }
        write(platform+"-issues.txt",failures.joined(separator:"\n"))
        write(platform+".csv",report)
        write("finished","done")
    }
}
