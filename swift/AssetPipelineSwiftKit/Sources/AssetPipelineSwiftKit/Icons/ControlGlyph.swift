import SwiftUI

/// A single-ink toolkit glyph. The accompanying control supplies the
/// accessible label, selection, disabled state and accent.
public struct APSKControlGlyph: View {
    public let name: APSKIconName
    public let selected: Bool
    public let pressed: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    @APSKViewState private var hovering = false

    public init(_ name: APSKIconName, selected: Bool = false, pressed: Bool = false) {
        self.name = name
        self.selected = selected
        self.pressed = pressed
    }

    enum StateInk: Equatable {
        case disabled, down, selected, hover, rest
        init(enabled: Bool, pressed: Bool, selected: Bool, hovering: Bool) {
            if !enabled { self = .disabled }
            else if pressed { self = .down }
            else if hovering { self = .hover }
            else if selected { self = .selected }
            else { self = .rest }
        }
    }

    public var body: some View {
        let state = StateInk(enabled: enabled, pressed: pressed, selected: selected, hovering: hovering)
        let duration = reduced ? AssetPipelineMotion.durationReducedMotion :
            (pressed ? AssetPipelineMotion.durationInstant : AssetPipelineMotion.durationFast)
        ZStack {
            Canvas { context, size in
                let scale = min(size.width, size.height) / APSKIcons.gridSize
                let ink: GraphicsContext.Shading
                switch state {
                case .disabled: ink = .style(.secondary.opacity(0.4))
                case .rest: ink = .style(.primary)
                case .hover: ink = .style(.tint.opacity(0.8))
                case .selected: ink = .style(.tint)
                case .down: ink = .style(.tint.opacity(0.58))
                }
                context.scaleBy(x: scale, y: scale)
                for element in APSKIcons.glyph(name).elements {
                    let path = Path(element.path)
                    if element.role.isStroked {
                        context.stroke(path, with: ink, style: StrokeStyle(lineWidth: APSKIcons.strokeWidth,
                                                                          lineCap: .round, lineJoin: .round))
                    } else {
                        context.fill(path, with: ink)
                    }
                }
            }
            .id(state)
            .transition(.opacity)
        }
        .frame(width: 22, height: 22)
        .animation(AssetPipelineMotion.easeStandard.animation(duration: duration), value: state)
        .onHover { hovering = $0 }
        .accessibilityHidden(true)
    }
}

struct GlyphChoices: View {
    @ObservedObject var storage: IntStorage
    let names: [String]
    let labels: [String]
    @Namespace var indicator
    @Environment(\.accessibilityReduceMotion) var reduced

    var body: some View {
        HStack(spacing: 0) {
            ForEach(labels.indices, id: \.self) { index in
                let selected = storage.value == index
                Button {
                    guard !selected else { return }
                    storage.binding.wrappedValue = index
                } label: {
                    Text(labels[index]).lineLimit(1).minimumScaleFactor(0.8)
                }
                .buttonStyle(ChoiceStyle(icon: names.indices.contains(index) ? APSKIconName(rawValue: names[index]) : nil, selected: selected))
                .background {
                    if selected {
                        if reduced {
                            Capsule().fill(.tint.opacity(0.14))
                        } else {
                            Capsule().fill(.tint.opacity(0.14)).matchedGeometryEffect(id: "current", in: indicator)
                        }
                    }
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .background(.quaternary, in: Capsule())
        .animation(AssetPipelineMotion.easeStandard.animation(duration: reduced ?
                   AssetPipelineMotion.durationReducedMotion : AssetPipelineMotion.durationFast), value: storage.value)
    }

    private struct ChoiceStyle: ButtonStyle {
        let icon: APSKIconName?
        let selected: Bool
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 4) {
                if let icon { APSKControlGlyph(icon, selected: selected, pressed: configuration.isPressed) }
                configuration.label
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
    }
}
