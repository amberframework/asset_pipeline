import CoreGraphics

@main enum BoundsSpec {
    static func main() {
        let frame = CGRect(x: 0, y: 0, width: 320, height: 480)
        precondition(Bounds.contains(frame, frame))
        precondition(!Bounds.contains(frame, nil))
        precondition(!Bounds.contains(frame, .zero))
        precondition(!Bounds.contains(frame, .null))
        for delta in [CGPoint(x: -1, y: 0), CGPoint(x: 1, y: 0),
                      CGPoint(x: 0, y: -1), CGPoint(x: 0, y: 1)] {
            precondition(!Bounds.contains(frame, frame.offsetBy(dx: delta.x, dy: delta.y)))
        }
        let last = CGRect(x: 0, y: 960, width: 320, height: 40)
        let scroll = Bounds.vertical(frame, height: 1000)
        precondition(Bounds.contains(scroll, last))
        precondition(!Bounds.contains(scroll, last.offsetBy(dx: 1, dy: 0)))
        precondition(!Bounds.contains(scroll, last.offsetBy(dx: 0, dy: 1)))
        precondition(!Bounds.contains(frame, CGRect(x: 0, y: 40, width: 340, height: 44)))
        print("12 bounds checks passed")
    }
}
