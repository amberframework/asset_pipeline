import SwiftUI

/// A static, resolution-independent trail illustration. The text stays native.
struct Ridge: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.48, green: 0.78, blue: 0.84),
                                  Color(red: 1, green: 0.83, blue: 0.57)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.68)))
            let sun = min(w, h) * 0.26
            context.fill(Path(ellipseIn: CGRect(x: w * 0.7 - sun / 2, y: h * 0.18,
                                                  width: sun, height: sun)),
                         with: .color(Color(red: 1, green: 0.96, blue: 0.77)))
            func ridge(_ heights: [CGFloat], _ color: Color) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: h))
                for (index, height) in heights.enumerated() {
                    path.addLine(to: CGPoint(x: CGFloat(index) * w / CGFloat(heights.count - 1),
                                             y: height * h))
                }
                path.addLine(to: CGPoint(x: w, y: h))
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            ridge([0.48, 0.39, 0.43, 0.31, 0.48, 0.55, 0.4, 0.47, 0.35],
                  Color(red: 0.36, green: 0.58, blue: 0.62))
            ridge([0.4, 0.51, 0.56, 0.65, 0.6, 0.56, 0.49],
                  Color(red: 0.16, green: 0.42, blue: 0.45))
            let forest = Color(red: 0.035, green: 0.22, blue: 0.23)
            ridge([0.62, 0.69, 0.73, 0.69, 0.66, 0.59], forest)
            for index in 0..<34 {
                let x = CGFloat(index) / 33
                let base = (0.77 - 0.28 * abs(x - 0.5)) * h
                let height = (0.09 + CGFloat(index * 17 % 9) * 0.013) * h
                var pine = Path()
                pine.move(to: CGPoint(x: x * w, y: base - height))
                pine.addLine(to: CGPoint(x: x * w - height / 5, y: base + 4))
                pine.addLine(to: CGPoint(x: x * w + height / 5, y: base + 4))
                pine.closeSubpath()
                context.fill(pine, with: .color(forest))
            }
        }
        .accessibilityHidden(true)
    }
}
