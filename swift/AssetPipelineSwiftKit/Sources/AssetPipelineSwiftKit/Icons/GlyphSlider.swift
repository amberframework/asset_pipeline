import SwiftUI

struct GlyphSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let icon: APSKIconName
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.layoutDirection) private var direction
    @GestureState private var held = false

    static func snapped(_ fraction: Double, range: ClosedRange<Double>, step: Double) -> Double {
        if fraction <= 0 { return range.lowerBound }
        if fraction >= 1 { return range.upperBound }
        let distance = (range.upperBound - range.lowerBound) * fraction
        let offset = step > 0 ? (distance / step).rounded() * step : distance
        return min(range.upperBound, range.lowerBound + offset)
    }

    private var fraction: Double {
        let span = range.upperBound - range.lowerBound
        return span > 0 ? max(0, min(1, (value - range.lowerBound) / span)) : 0
    }

    var body: some View {
        GeometryReader { geometry in
            let travel = max(0, geometry.size.width - 32)
            let x = travel * fraction
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary).frame(width: travel, height: 5).padding(.horizontal, 16)
                Capsule().fill(.tint).frame(width: x, height: 5).padding(.leading, 16)
                APSKControlGlyph(icon, selected: true, pressed: held)
                    .background(.background, in: Circle())
                    .scaleEffect(held && !reduced ? 1.12 : 1)
                    .animation(AssetPipelineMotion.easeOut.animation(duration: AssetPipelineMotion.durationInstant),
                               value: held)
                    .padding(.leading, x + 5)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($held) { _, pressed, _ in pressed = true }
                .onChanged { sample in
                    guard travel > 0 else { return }
                    let location = (sample.location.x - 16) / travel
                    let next = Self.snapped(direction == .rightToLeft ? 1 - location : location,
                                            range: range, step: step)
                    if next != value { value = next }
                })
        }
        .frame(minWidth: 44, idealWidth: 200, maxWidth: .infinity, minHeight: 44, maxHeight: 44)
        .accessibilityRepresentation {
            if step > 0 {
                Slider(value: $value, in: range, step: step)
            } else {
                Slider(value: $value, in: range)
            }
        }
        #if os(macOS)
        .focusable()
        .onMoveCommand { command in
            let delta = step > 0 ? step : (range.upperBound - range.lowerBound) / 100
            switch command {
            case .right, .up: value = min(range.upperBound, value + delta)
            case .left, .down: value = max(range.lowerBound, value - delta)
            default: break
            }
        }
        #endif
    }
}
