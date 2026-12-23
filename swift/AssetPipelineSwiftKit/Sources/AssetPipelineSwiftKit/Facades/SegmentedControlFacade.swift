// SegmentedControlFacade — SwiftUI Picker(...).pickerStyle(.segmented) bridge.

import SwiftUI
import Foundation

@objc(APSKSegmentedControlFacade)
public class SegmentedControlFacade: NSObject {
    @objc public static func makeSegmentedControl(
        segments: [String],
        selectedIndex: Int,
        overrides: SegmentedControlOverrides,
        actionToken: UInt64
    ) -> APSKPlatformView {
        if !segments.isEmpty && overrides.segmentIcons.count == segments.count {
            let selection = IntStorage(initial: selectedIndex, token: actionToken)
            let choices = GlyphChoices(storage: selection, names: overrides.segmentIcons, labels: segments)
            return HostingHelpers.host(CommonModifiers.apply(AnyView(choices), overrides: overrides))
        }
        let storage = IntStorage(initial: selectedIndex, token: actionToken)

        if let theme = NativeTheme.current {
            let control = NativeSegments(theme: theme, storage: storage, labels: segments)
            return HostingHelpers.host(CommonModifiers.apply(AnyView(control), overrides: overrides))
        }
        var content: AnyView = AnyView(
            MovingSegments(storage: storage, segments: segments)
        )

        content = CommonModifiers.apply(content, overrides: overrides)
        return HostingHelpers.host(IntHost(storage: storage, content: content))
    }
}

private struct MovingSegments: View {
    @ObservedObject var storage: IntStorage
    let segments: [String]
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        HStack(spacing: 0) {
            ForEach(segments.indices, id: \.self) { index in
                let selected = index == storage.value
                Button {
                    guard !selected else { return }
                    withAnimation(reduced ? APSKDefaultMotion.fade : APSKDefaultMotion.fast) {
                        storage.binding.wrappedValue = index
                    }
                } label: {
                    Text(segments[index]).lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .background {
                            if selected {
                                if reduced {
                                    Capsule().fill(.tint.opacity(0.25)).transition(.opacity)
                                } else {
                                    Capsule().fill(.tint.opacity(0.25))
                                        .matchedGeometryEffect(id: "current", in: selection)
                                }
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.quaternary, in: Capsule())
        .accessibilityRepresentation {
            Picker("", selection: storage.binding) {
                ForEach(segments.indices, id: \.self) { Text(segments[$0]).tag($0) }
            }.pickerStyle(.segmented)
        }
    }
}
