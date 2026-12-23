// CheckboxFacade — SwiftUI Toggle(...).toggleStyle(.checkbox) bridge.
// On macOS this produces a native checkbox; on iOS the system falls back
// to the switch style (SwiftUI behaviour) which is the platform-correct
// HIG default.

import SwiftUI
import Foundation

@objc(APSKCheckboxFacade)
public class CheckboxFacade: NSObject {
    @objc public static func makeCheckbox(
        label: String,
        isOn: Bool,
        overrides: CheckboxOverrides,
        actionToken: UInt64
    ) -> APSKPlatformView {
        let storage = BoolStorage(initial: isOn, token: actionToken)
        var content: AnyView = AnyView(Toggle(label, isOn: storage.binding))
        content = AnyView(content.toggleStyle(DrawCheck()))
        content = content.apskControlAccent(explicit: overrides.foregroundColor)

        content = CommonModifiers.apply(content, overrides: overrides)
        return HostingHelpers.host(CheckboxHost(storage: storage, content: content))
    }
}

private struct CheckboxHost<Content: View>: View {
    @ObservedObject var storage: BoolStorage
    let content: Content
    var body: some View { content }
}

private struct DrawCheck: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 4).strokeBorder(.secondary)
                    Path { path in
                        path.move(to: CGPoint(x: 4, y: 10))
                        path.addLine(to: CGPoint(x: 8, y: 14))
                        path.addLine(to: CGPoint(x: 16, y: 5))
                    }
                    .trim(from: 0, to: reduced || configuration.isOn ? 1 : 0)
                    .stroke(.tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .opacity(reduced && !configuration.isOn ? 0 : 1)
                }
                .frame(width: 20, height: 20)
                .animation(reduced ? APSKDefaultMotion.fade : APSKDefaultMotion.fast, value: configuration.isOn)
                configuration.label
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}
