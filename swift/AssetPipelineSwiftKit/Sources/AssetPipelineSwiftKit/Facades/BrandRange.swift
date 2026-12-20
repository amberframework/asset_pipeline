#if os(macOS)
import AppKit
typealias BrandNativeSwitch = NSSwitch
typealias BrandNativeSlider = APSKCellDrawnSlider
#else
import UIKit
typealias BrandNativeSwitch = UISwitch
typealias BrandNativeSlider = UISlider
#endif

final class BrandSwitch:BrandNativeSwitch {
    var token:UInt64 = 0
    @objc func changed() {
        #if os(macOS)
        let active = state == .on
        #else
        let active = isOn
        #endif
        CallbackBridge.fire(token:token,value:active ? 1 : 0)
    }
}

final class BrandSlider:BrandNativeSlider {
    typealias S = ComponentStyle
    let token:UInt64
    let step:Double
    let glyph:String?
    var current:Double
    init(_ options:ComponentOptions,_ token:UInt64) {
        self.token = token
        step = options.step ?? 0
        current = options.value ?? 0
        glyph = options.icon
        super.init(frame:.zero)
        accessible(options.name ?? options.text)
        #if os(macOS)
        minValue = options.minimum ?? 0
        maxValue = options.maximum ?? 1
        doubleValue = current
        trackFillColor = S.color("accent")
        target = self
        action = #selector(changed)
        if step > 0 {altIncrementValue = step}
        #else
        minimumValue = Float(options.minimum ?? 0)
        maximumValue = Float(options.maximum ?? 1)
        value = Float(current)
        minimumTrackTintColor = S.color("accent")
        maximumTrackTintColor = S.color("rail")
        addTarget(self,action:#selector(changed),for:.valueChanged)
        if let glyph {
            for state in [UIControl.State.normal,.highlighted] {
                let d:CGFloat = state == .highlighted && !S.reduced ? 30 : 26
                let size = CGSize(width:d,height:d)
                let thumb = UIGraphicsImageRenderer(size:size).image{c in
                    let box = CGRect(origin:.zero,size:size)
                    if glyph == "crystal" {S.resource("knob")?.draw(in:box)}
                    else {S.drawGlyph(glyph,in:box,tint:S.color("link"),context:c.cgContext)}
                }
                setThumbImage(thumb,for:state)
            }
        }
        #endif
    }
    required init?(coder:NSCoder){nil}
    override var intrinsicContentSize:CGSize {CGSize(width:140,height:32)}
    @objc func changed() {
        #if os(macOS)
        let raw = doubleValue, low = minValue, high = maxValue
        #else
        let raw = Double(value), low = Double(minimumValue), high = Double(maximumValue)
        #endif
        let next = step > 0 ? min(high,max(low,low+((raw-low)/step).rounded()*step)) : raw
        #if os(macOS)
        doubleValue = next
        #else
        value = Float(next)
        #endif
        guard next != current else {return}
        current = next
        CallbackBridge.fire(token:token,value:next)
    }
    #if os(iOS)
    override func accessibilityIncrement() {
        guard step > 0 else {super.accessibilityIncrement();return}
        value += Float(step)
        changed()
    }
    override func accessibilityDecrement() {
        guard step > 0 else {super.accessibilityDecrement();return}
        value -= Float(step)
        changed()
    }
    #endif
}

@MainActor extension BrandLayout {
    static func toggle(_ o:ComponentOptions,_ token:UInt64)->V {
        let control = BrandSwitch()
        control.token = token
        control.isEnabled = o.disabled != true
        control.accessible(o.name ?? o.text)
        #if os(macOS)
        control.state = o.checked == true ? .on : .off
        control.target = control
        control.action = #selector(BrandSwitch.changed)
        #else
        control.isOn = o.checked == true
        control.onTintColor = S.color("on")
        control.thumbTintColor = S.color(o.checked == true ? "thumb" : "idleThumb")
        control.addTarget(control,action:#selector(BrandSwitch.changed),for:.valueChanged)
        #endif
        guard let label = o.text,!label.isEmpty else {return control}
        let text = BrandTypography.label(label)
        return stack([text,control],gap:S.small)
    }
    static func stepper(_ o:ComponentOptions,_ token:UInt64)->V {
        let value = o.value ?? 0
        let label = BrandTypography.label(String(format:"%g",Double(value)),center:true)
        func button(_ glyph:String,_ up:Bool)->BrandButton {
            let next = value + (up ? 1 : -1)*(o.step ?? 1)
            let key = BrandButton("",icon:glyph,role:"step") {
                CallbackBridge.fire(token:token,value:Double(next))
            }
            key.isEnabled = next >= o.minimum ?? 0 && next <= o.maximum ?? 1
            key.accessible((up ? "Increase " : "Decrease ")+(o.name ?? o.text ?? "value"))
            return key
        }
        let row = stack([button("remove",false),label,button("add",true)])
        label.componentID = "stepperValue"
        label.setContentHuggingPriority(.init(rawValue:1),for:.horizontal)
        return wrap(row,fill:"field",x:1,y:1,radius:S.radius,line:"fieldLine")
    }
    static func segments(_ o:ComponentOptions,_ token:UInt64)->V {
        let choices = o.labels ?? []
        let selector = BrandSurface("track",radius:S.radius,line:"fieldLine")
        let active = BrandSurface("selected",radius:S.radius-2,line:"strong")
        let buttons = choices.enumerated().map { i,title -> BrandButton in
            let icon = o.icons.flatMap{$0.indices.contains(i) ? $0[i] : nil} ?? ""
            let key = BrandButton(title,icon:icon,role:"segment") {CallbackBridge.fire(token:token,value:Double(i))}
            key.chosen = i == o.index
            #if os(macOS)
            key.setAccessibilitySelected(key.chosen)
            #else
            if key.chosen {key.accessibilityTraits.insert(.selected)}
            #endif
            return key
        }
        active.translatesAutoresizingMaskIntoConstraints = false
        selector.addSubview(active)
        let row = stack(buttons,equal:S.compact || choices.allSatisfy{!$0.contains("(")})
        if !S.compact && choices.contains(where:{$0.contains("(")}) {selector.prefer(selector.widthAnchor.constraint(equalToConstant:480),630)}
        selector.pin(row,horizontal:3,vertical:3)
        if let selected = buttons.first(where:{$0.chosen}) {
            active.componentID = "selection"
            NSLayoutConstraint.activate([active.topAnchor.constraint(equalTo:selected.topAnchor),active.bottomAnchor.constraint(equalTo:selected.bottomAnchor),active.leadingAnchor.constraint(equalTo:selected.leadingAnchor),active.trailingAnchor.constraint(equalTo:selected.trailingAnchor)])
        }
        return selector
    }
}
