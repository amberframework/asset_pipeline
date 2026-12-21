#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

/// Positions the recording guide in the same coordinate space as the
/// live controls, including the scroll offset and the phone's safe area.
@MainActor final class TouchGuide {
    unowned let host: Host
    let marker = CALayer()
    var anchor = CGPoint.zero
    private var previous = CGPoint.zero
    private var began = 0.0
    private var deadline = 0.0
    private var contact = -1.0
    private var destination = CGPoint.zero
    private var targetIndex = -1
    private var contactIndex = -1
    private(set) var log = ""

    init(_ host: Host) {
        self.host = host
        marker.zPosition = 500
        marker.contentsScale = 2
        #if os(macOS)
            let cursor = NSCursor.arrow
            let image = cursor.image
            marker.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            let size = image.size
            marker.bounds = CGRect(origin: .zero, size: CGSize(width: size.width * 1.45, height: size.height * 1.45))
            marker.anchorPoint = CGPoint(x: cursor.hotSpot.x / size.width, y: cursor.hotSpot.y / size.height)
            anchor = CGPoint(x: host.frame.bounds.midX, y: host.frame.bounds.height * 0.84)
        #else
            marker.bounds = CGRect(x: 0, y: 0, width: 48, height: 48)
            marker.cornerRadius = 24
            marker.backgroundColor = UIColor.white.withAlphaComponent(0.36).cgColor
            marker.borderColor = ComponentStyle.color("accent").cgColor
            marker.borderWidth = 2
            marker.shadowColor = UIColor.black.cgColor
            marker.shadowOpacity = 0.22
            marker.shadowRadius = 4
            marker.shadowOffset = .zero
            marker.opacity = 0
        #endif
        marker.position = anchor
        host.frame.componentLayer.addSublayer(marker)
    }

    func prepare(_ index: Int, time: Double) {
        guard index < Film.events.count, index != targetIndex else { return }
        let (planned, event, value) = Film.events[index]
        guard planned - time <= 0.46 else { return }
        targetIndex = index
        guard !["ready", "loading", "land"].contains(event) else { return }
        if (event == "name" || event == "notes") && Film.events[index-1].1 == event { return }
        let id = ["open", "toggle"].contains(event) ? event + ":" + value : event
        guard let control = host.content.findComponent(id) ?? host.chrome?.findComponent(id) else {
            log += "\(event),missing\n"
            return
        }
        var target = control
        if event == "group" { target = control.findComponent("increase") ?? control }
        if event == "species" || event == "filter" { target = control.findComponent("segment:2") ?? control }
        if event == "age" { target = control.firstControl(BrandSlider.self) ?? control }
        var point = CGPoint(x: target.bounds.midX, y: target.bounds.midY)
        if event == "age", let age = Double(value) {
            let radius = min(target.bounds.height / 2, 13)
            point.x = radius + (target.bounds.width - 2 * radius) * (age - 1) / 11
        }
        if event == "name" || event == "notes" { point = CGPoint(x: 26, y: min(25, target.bounds.midY)) }
        #if os(macOS)
            if event == "notes" && !target.isFlipped { point.y = target.bounds.height - point.y }
        #else
            if let scroll = host.content.firstControl(UIScrollView.self), target.isDescendant(of: scroll) {
                let rect = target.convert(target.bounds, to: scroll)
                if !scroll.bounds.contains(rect) {
                    scroll.scrollRectToVisible(rect.insetBy(dx: 0, dy: -6), animated: false)
                }
            }
        #endif
        contactIndex = index
        previous = anchor
        destination = target.convert(point, to: host.frame)
        if !host.frame.bounds.contains(destination) {
            log += "\(event),outside\n"
            return
        }
        began = time
        deadline = max(began, planned - 0.075)
        log += "\(event),\(id),\(destination.x),\(destination.y),\(time),\(planned)\n"
    }

    func draw(_ time: Double, event: Int?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        #if os(macOS)
            if began > 0 {
                let fraction = min(1, max(0, (time - began) / max(0.001, deadline - began)))
                let ease = fraction * fraction * (3 - 2 * fraction)
                anchor = CGPoint(x: previous.x + (destination.x - previous.x) * ease,
                                 y: previous.y + (destination.y - previous.y) * ease)
            }
            marker.position = anchor
        #endif
        if let event, event == contactIndex, began > 0, time <= deadline + 0.2 {
            contact = time
            #if os(iOS)
                marker.position = destination
            #endif
        }
        let age = min(1, max(0, (time - contact) / 0.43))
        #if os(macOS)
            let scale = 1 - 0.18 * sin(.pi * min(1, age * 2))
        #else
            let scale = 0.32 + 1.07 * (1 - (1 - age) * (1 - age))
            marker.opacity = Float(1 - age * age)
        #endif
        marker.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
    }
}
