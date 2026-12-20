#if os(macOS)
import AppKit
typealias BrandNativeSlider = APSKCellDrawnSlider
#else
import UIKit
typealias BrandNativeSlider = UISlider
#endif

/// A system toggle button retains keyboard focus and accessibility activation.
/// The switch track and its thumb are the only custom parts.
final class BrandSwitch:NativeButton {
    typealias S = ComponentStyle
    var token:UInt64 = 0
    var active = false
    let thumb = CALayer()
    init(active:Bool) {
        self.active = active
        super.init(frame:.zero)
        #if os(macOS)
        isBordered = false
        setButtonType(.switch)
        title = ""
        target = self
        action = #selector(changed)
        setAccessibilityRole(.checkBox)
        #else
        isOpaque = false
        if #available(iOS 17.0,*) {accessibilityTraits.insert(.toggleButton)}
        addTarget(self,action:#selector(changed),for:.primaryActionTriggered)
        #endif
        thumb.cornerRadius = 9
        componentLayer.addSublayer(thumb)
        sizeToContent()
        sizeToContent(false)
        update(false)
    }
    required init?(coder:NSCoder){nil}
    override var intrinsicContentSize:CGSize {CGSize(width:46,height:26)}
    #if os(macOS)
    override var isFlipped:Bool {true}
    override func layout(){super.layout();positionThumb()}
    #else
    override func layoutSubviews(){super.layoutSubviews();positionThumb()}
    #endif
    private func positionThumb() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        thumb.frame = CGRect(x:active ? bounds.width-22 : 4,y:bounds.midY-9,width:18,height:18)
        thumb.backgroundColor = S.color(active ? "thumb":"idleThumb").cgColor
        CATransaction.commit()
    }
    private func update(_ animated:Bool) {
        #if os(macOS)
        state = active ? .on : .off
        setAccessibilityValue(active ? 1 : 0)
        #else
        isSelected = active
        accessibilityValue = active ? "On":"Off"
        #endif
        let previous = thumb.position.x
        positionThumb()
        if animated {
            if !S.reduced {
                let move = CABasicAnimation(keyPath:"position.x")
                move.fromValue = previous
                move.toValue = thumb.position.x
                move.duration = S.time("fast")
                thumb.add(move,forKey:"switch")
            }
            let cross = CATransition()
            cross.type = .fade
            cross.duration = S.time("fast")
            componentLayer.add(cross,forKey:"tint")
        }
        redrawComponent()
    }
    override func draw(_ rect:CGRect) {
        S.shape(bounds,fill:active ? "on" : "off",radius:bounds.midY,line:"strong")
        // AppKit's print and bitmap contexts omit view-owned sublayers.
        #if os(macOS)
        if NSGraphicsContext.current?.isDrawingToScreen != true {
            S.shape(thumb.frame,fill:active ? "thumb":"idleThumb",radius:9)
        }
        #endif
    }
    @objc func changed() {
        active.toggle()
        update(true)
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
        isContinuous = false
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
    // The short leading cap keeps a large custom thumb clear of the
    // edge. The native track still owns the entire selectable range.
    static func sliderControl(_ o:ComponentOptions,_ token:UInt64)->V {
        let slider = BrandSlider(o,token)
        guard o.icon != nil else {return slider}
        let host = BrandSurface()
        let cap = BrandSurface("accent",radius:3)
        let inset = S.section
        slider.translatesAutoresizingMaskIntoConstraints = false
        cap.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(cap)
        host.addSubview(slider)
        NSLayoutConstraint.activate([
            slider.leadingAnchor.constraint(equalTo:host.leadingAnchor,constant:inset),
            slider.trailingAnchor.constraint(equalTo:host.trailingAnchor),
            slider.topAnchor.constraint(equalTo:host.topAnchor),
            slider.bottomAnchor.constraint(equalTo:host.bottomAnchor),
            cap.leadingAnchor.constraint(equalTo:host.leadingAnchor),
            cap.centerYAnchor.constraint(equalTo:slider.centerYAnchor),
            cap.widthAnchor.constraint(equalToConstant:inset+S.panel),
            cap.heightAnchor.constraint(equalToConstant:6)
        ])
        return host
    }
    static func toggle(_ o:ComponentOptions,_ token:UInt64)->V {
        let control = BrandSwitch(active:o.checked == true)
        control.token = token
        control.isEnabled = o.disabled != true
        control.accessible(o.name ?? o.text)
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
        let row = stack([button("remove",false),separator(true),label,separator(true),button("add",true)])
        for rule in [row.arrangedSubviews[1],row.arrangedSubviews[3]] {
            rule.heightAnchor.constraint(equalTo:row.heightAnchor).isActive = true
        }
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
        if !S.compact && choices.contains(where:{$0.contains("(")}) {selector.prefer(selector.widthAnchor.constraint(equalToConstant:480),800)}
        selector.pin(row,horizontal:3,vertical:3)
        if let selected = buttons.first(where:{$0.chosen}) {
            active.componentID = "selection"
            NSLayoutConstraint.activate([active.topAnchor.constraint(equalTo:selected.topAnchor),active.bottomAnchor.constraint(equalTo:selected.bottomAnchor),active.leadingAnchor.constraint(equalTo:selected.leadingAnchor),active.trailingAnchor.constraint(equalTo:selected.trailingAnchor)])
        }
        return selector
    }
}
