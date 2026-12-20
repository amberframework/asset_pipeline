#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

#if os(macOS) || os(iOS)
import QuartzCore

extension PaperView {
    func activate(_ at:CGPoint) {
        if item.kind == "slider" {
            let fraction = max(0,min(1,(at.x/item.w-0.14)/0.81))
            style.event("age",String(Int((fraction*11).rounded())+1))
        } else {
            let route = item.action.split(separator:":",maxSplits:1)
            if let key = route.first { style.event(String(key),route.count > 1 ? String(route[1]) : "") }
        }
    }
    func refresh(_ duration:Double) {
        let fade = CATransition()
        fade.type = .fade
        fade.duration = duration
        backing.add(fade,forKey:"tint")
        #if os(macOS)
        needsDisplay = true
        #else
        setNeedsDisplay()
        #endif
    }
    func highlight(_ down:Bool) {
        pressed = down
        refresh(style.duration("press"))
        guard !style.reduced else {return}
        let target = item.kind == "slider" ? find("thumb")?.backing ?? backing : backing
        let a = CABasicAnimation(keyPath:"transform.scale")
        a.duration = style.duration("press")
        a.fromValue = target.presentation()?.value(forKeyPath:"transform.scale") ?? 1
        let scale:CGFloat = down ? (item.kind == "slider" ? 1.18 : 0.975) : 1
        a.toValue = scale
        target.setAffineTransform(CGAffineTransform(scaleX:scale,y:scale))
        target.add(a,forKey:"press")
    }
    func focus(_ state:Bool) {
        selectedField = state
        style.focus = state ? item.action : ""
        backing.shadowOpacity = 0
        updateShadow()
        refresh(style.duration("fast"))
    }
    func installEditor() {
        let n = item
        let left:CGFloat = n.kind == "search" ? 36 : 13
        let right:CGFloat = n.action == "password" || n.kind == "search" && n.w < 320 ? 44 : 13
        let font = style.font("regular",(n.kind == "notes" ? 13 : 14) * style.scale)
        let ink = style.color("ink")
        let fieldFrame = CGRect(x:left,y:0,width:n.w-left-right,height:n.h)
        if n.kind == "notes" {
            #if os(macOS)
            let area = NSTextView(frame:bounds.insetBy(dx:8,dy:10))
            area.frame.size.height -= 22
            area.drawsBackground = false
            area.isRichText = false
            area.isVerticallyResizable = false
            area.string = n.text
            #else
            let area = UITextView(frame:bounds.insetBy(dx:8,dy:2))
            area.backgroundColor = .clear
            area.text = n.text
            #endif
            area.font = font
            area.textColor = ink
            area.delegate = self
            addSubview(area)
            return
        }
        #if os(macOS)
        let f = n.kind == "secure" ? NSSecureTextField(frame:fieldFrame) : NSTextField(frame:fieldFrame)
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.stringValue = n.text
        f.lineBreakMode = .byTruncatingTail
        f.maximumNumberOfLines = 1
        f.font = font
        let height = ceil(f.fittingSize.height)
        f.frame = CGRect(x:left,y:(n.h-height)/2,width:fieldFrame.width,height:height)
        f.placeholderAttributedString = NSAttributedString(string:n.icon,attributes:[.font:font,.foregroundColor:style.color("muted")])
        #else
        let f = UITextField(frame:fieldFrame)
        f.isSecureTextEntry = n.kind == "secure"
        f.autocorrectionType = .no
        if n.action == "email" { f.keyboardType = .emailAddress; f.autocapitalizationType = .none }
        f.text = n.text
        f.font = font
        f.tintColor = style.color("accent")
        f.attributedPlaceholder = NSAttributedString(string:n.icon,attributes:[.font:font,.foregroundColor:style.color("muted")])
        f.addTarget(self,action:#selector(typed(_:)),for:.editingChanged)
        #endif
        f.textColor = ink
        f.delegate = self
        addSubview(f)
    }
}
#if os(macOS)
extension PaperView:NSTextFieldDelegate,NSTextViewDelegate {
    func controlTextDidChange(_ obj:Notification) { if let field = obj.object as? NSTextField { style.event(item.action,field.stringValue) } }
    func textDidChange(_ obj:Notification) {
        if let area = obj.object as? NSTextView {
            if area.string.count > 400 { area.string = String(area.string.prefix(400)) }
            style.event(item.action,area.string)
        }
    }
    func controlTextDidBeginEditing(_ obj:Notification) { focus(true) }
    func controlTextDidEndEditing(_ obj:Notification) { focus(false) }
    func textDidBeginEditing(_ obj:Notification) { focus(true) }
    func textDidEndEditing(_ obj:Notification) { focus(false) }
}
#else
extension PaperView:UITextFieldDelegate,UITextViewDelegate,UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer,shouldReceive touch:UITouch)->Bool {
        var view = touch.view
        while let v = view, v !== self {
            if let p = v as? PaperView,!p.item.action.isEmpty {return false}
            if v is UIControl || v is UITextView {return false}
            view = v.superview
        }
        return true
    }
    @objc func tapped(_ tap:UITapGestureRecognizer) { highlight(false);activate(tap.location(in:self)) }
    @objc func slid(_ pan:UIPanGestureRecognizer) { activate(pan.location(in:self)) }
    @objc func hovered(_ recognizer:UIHoverGestureRecognizer) { hover = recognizer.state != .ended;refresh(style.duration("fast")) }
    @objc func typed(_ field:UITextField) { style.event(item.action,field.text ?? "") }
    func textFieldDidBeginEditing(_ field:UITextField){ focus(true) }
    func textFieldDidEndEditing(_ field:UITextField){ focus(false) }
    func textFieldShouldReturn(_ field:UITextField)->Bool { field.resignFirstResponder();return true }
    func textViewDidChange(_ area:UITextView) {
        if area.text.count > 400 {area.text = String(area.text.prefix(400))}
        style.event(item.action,area.text)
    }
    func textViewDidBeginEditing(_ area:UITextView) {focus(true)}
    func textViewDidEndEditing(_ area:UITextView) {focus(false)}
}
#endif
#endif
