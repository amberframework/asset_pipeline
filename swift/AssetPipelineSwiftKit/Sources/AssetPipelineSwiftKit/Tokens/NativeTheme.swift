// A mount reads one snapshot of UI::DesignTokens::AppleTheme. The two
// appearances stay paired so a system appearance change needs no remount.
import SwiftUI
import Foundation

struct NativeTheme: Decodable {
    typealias PlatformColor = APSKThemePlatformColor
    struct Paint: Decodable {
        let r, g, b, a: CGFloat
        var value: PlatformColor { APSKThemeColors.srgb(r, g, b, a) }
    }
    struct Palette: Decodable {
        let canvas, panel, raised, field, ink, secondary, muted, inverse, link, line, border, error: Paint
        let focus, primary, pressed, selection: Paint?
    }
    struct Shadow: Decodable {
        let x, y, blur: CGFloat
        let color: Paint
    }
    let light, dark: Palette
    let componentPalette: [String:[String]]?
    let durations: [String:Double]?
    let steps: [CGFloat]?
    let interfaceFace, displayFace: String
    let bodySize, displaySize, fieldRadius, cardRadius, surfaceRadius, inset, gap, padding: CGFloat
    let raised, floating, overlay: [Shadow]

    // Accessed on the same main thread as the renderer's existing tint.
    static var current: NativeTheme?

    func platform(_ key: KeyPath<Palette, Paint>) -> PlatformColor {
        APSKThemeColors.dynamic(light: light[keyPath: key].value, dark: dark[keyPath: key].value)
    }

    func optional(_ key: KeyPath<Palette, Paint?>) -> PlatformColor? {
        guard let day = light[keyPath: key], let night = dark[keyPath: key] else { return nil }
        return APSKThemeColors.dynamic(light: day.value, dark: night.value)
    }

    func color(_ key: KeyPath<Palette, Paint>) -> Color {
        APSKThemeMountColors.swiftColor(platform(key))
    }

    func accent(_ key: KeyPath<Palette, Paint?> = \.primary) -> Color {
        optional(key).map(APSKThemeMountColors.swiftColor) ?? .accentColor
    }

    func text(_ role: String?) -> PlatformColor {
        switch role {
        case "secondary": return platform(\.secondary)
        case "tertiary", "quaternary": return platform(\.muted)
        default: return platform(\.ink)
        }
    }

    func font(display: Bool = false, size: CGFloat? = nil) -> Font {
        let override = size.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        return .custom(display ? displayFace : interfaceFace, size: override ?? (display ? displaySize : bodySize),
                relativeTo: display ? .largeTitle : .body)
    }

    func shadows(_ level: Double) -> [Shadow] {
        guard level.isFinite, level > 0 else { return [] }
        if level <= 1 { return raised }
        return level <= 2 ? floating : overlay
    }
}

extension View {
    func nativeElevation(_ shadows: [NativeTheme.Shadow]) -> AnyView {
        shadows.reduce(AnyView(self)) { view, shadow in
            AnyView(view.shadow(color: APSKThemeMountColors.swiftColor(shadow.color.value),
                                radius: shadow.blur / 2, x: shadow.x, y: shadow.y))
        }
    }
}

// A detached subtree shares the current mount's fonts and colors until
// another renderer changes the theme. Keep just the active payload.
@MainActor private var installedPayload: Data?

@MainActor @_cdecl("apsk_ensure_native_theme")
func ensureNativeTheme(_ raw: UnsafePointer<CChar>?) -> Bool {
    if let raw, let installedPayload, NativeTheme.current != nil,
       installedPayload == Data(bytes: raw, count: strlen(raw)) {
        return true
    }
    return installNativeTheme(raw)
}

// The JSON string belongs to Crystal for this synchronous call only.
// A missing or invalid payload must also clear the previous mount.
@MainActor @_cdecl("apsk_install_native_theme")
func installNativeTheme(_ raw: UnsafePointer<CChar>?) -> Bool {
    installedPayload = nil
    ComponentStyle.resetTheme()
    NativeTheme.current = nil
    APSKThemeMountColors.forget()
    guard let raw else { return true }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let payload = Data(bytes: raw, count: strlen(raw))
    guard let theme = try? decoder.decode(NativeTheme.self, from: payload) else {
        return false
    }
    installedPayload = payload
    NativeTheme.current = theme
    return true
}

@MainActor @_cdecl("apsk_rating_tint")
func ratingTint() -> UnsafeMutableRawPointer? {
    guard let tint = APSKThemeMountColors.current.controlAccent else { return nil }
    return Unmanaged.passUnretained(tint).toOpaque()
}

#if canImport(AppKit)
private final class CanvasBackground: NSView {
    let fill: NSColor
    init(root: NSView, fill: NSColor) {
        self.fill = fill
        super.init(frame: root.bounds)
        autoresizingMask = [.width, .height]
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) { fill.setFill(); dirtyRect.intersection(bounds).fill() }
}
#endif

// The app host centers its root. Color the margins and safe-area insets
// as well, and restore system chrome when replacing a branded root.
@MainActor @_cdecl("apsk_window_canvas")
func applyWindowCanvas(_ pointer: UnsafeMutableRawPointer) {
    let container = Unmanaged<APSKPlatformView>.fromOpaque(pointer).takeUnretainedValue()
    let color = NativeTheme.current?.platform(\.canvas)
    #if canImport(UIKit)
    container.backgroundColor = color ?? .systemBackground
    #else
    container.window?.backgroundColor = color ?? .windowBackgroundColor
    #endif
}

@MainActor @_cdecl("apsk_apply_canvas")
func applyCanvas(_ pointer: UnsafeMutableRawPointer?) {
    guard let pointer, let theme = NativeTheme.current else { return }
    let root = Unmanaged<APSKPlatformView>.fromOpaque(pointer).takeUnretainedValue()
    #if canImport(UIKit)
    root.backgroundColor = theme.platform(\.canvas)
    root.tintColor = theme.optional(\.primary)
    #else
    for old in root.subviews where old is CanvasBackground { old.removeFromSuperview() }
    root.addSubview(CanvasBackground(root: root, fill: theme.platform(\.canvas)), positioned: .below, relativeTo: nil)
    #endif
}

struct NativeField: ViewModifier {
    let theme: NativeTheme
    let invalid: Bool
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.fieldRadius, style: APSKCornerShape.style)
        let line = invalid ? theme.color(\.error) : (focused ? theme.accent(\.focus) : theme.color(\.border))
        content.textFieldStyle(.plain).focused($focused)
            .frame(idealWidth: theme.bodySize * 15)
            .foregroundStyle(theme.color(\.ink))
            .padding(.horizontal, theme.padding).padding(.vertical, theme.gap)
            .background(theme.color(\.field), in: shape)
            .overlay(shape.strokeBorder(line, lineWidth: focused ? 3 : 1).allowsHitTesting(false)
                .animation(AssetPipelineMotion.easeStandard.animation(duration: AssetPipelineMotion.durationFast),
                           value: focused))
    }
}

struct NativePrimaryButton: ButtonStyle {
    let theme: NativeTheme
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(theme.font().weight(.semibold))
            .foregroundStyle(enabled ? theme.color(\.inverse) : theme.color(\.muted))
            .padding(.horizontal, theme.inset).padding(.vertical, theme.padding)
            .background(enabled ? theme.accent(configuration.isPressed ? \.pressed : \.primary) : theme.color(\.field),
                        in: RoundedRectangle(cornerRadius: theme.fieldRadius, style: APSKCornerShape.style))
    }
}

struct NativeSwitch: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let theme: NativeTheme
    let tint: APSKThemePlatformColor?
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: theme.gap) {
                configuration.label
                Capsule()
                    .fill(configuration.isOn ? (tint.map(APSKThemeMountColors.swiftColor) ?? theme.accent()) : theme.color(\.border))
                    .frame(width: 44, height: 26)
                    .overlay {
                        let knob = Circle().fill(theme.color(\.inverse)).frame(width: 20, height: 20)
                            .offset(x: configuration.isOn ? 9 : -9)
                        if reduced {
                            knob.id(configuration.isOn).transition(.opacity)
                        } else {
                            knob
                        }
                    }
                    .animation(AssetPipelineMotion.easeStandard.animation(duration: reduced ?
                               AssetPipelineMotion.durationReducedMotion : AssetPipelineMotion.durationFast),
                               value: configuration.isOn)
            }
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct NativeSegments: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var indicator
    let theme: NativeTheme
    @ObservedObject var storage: IntStorage
    let labels: [String]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(labels.indices, id: \.self) { i in
                let selected = i == storage.value
                Button { storage.binding.wrappedValue = i } label: {
                    Text(labels[i]).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true).padding(theme.gap)
                        .foregroundStyle(selected ? theme.color(\.inverse) : theme.color(\.ink))
                        .background {
                            if selected {
                                let pill = RoundedRectangle(cornerRadius: theme.fieldRadius).fill(theme.accent())
                                if reduced {
                                    pill.transition(.opacity)
                                } else {
                                    pill.matchedGeometryEffect(id: "selection", in: indicator)
                                }
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .background(theme.color(\.field), in: RoundedRectangle(cornerRadius: theme.fieldRadius))
        .animation(AssetPipelineMotion.easeStandard.animation(duration: reduced ?
                   AssetPipelineMotion.durationReducedMotion : AssetPipelineMotion.durationFast), value: storage.value)
    }
}
