import Foundation

@main enum ControlIconsSpec {
    static func main() {
        typealias Ink = APSKControlGlyph.StateInk
        precondition(Ink(enabled: true, pressed: false, selected: false, hovering: false) == .rest)
        precondition(Ink(enabled: true, pressed: false, selected: false, hovering: true) == .hover)
        precondition(Ink(enabled: true, pressed: true, selected: true, hovering: true) == .down)
        precondition(Ink(enabled: true, pressed: false, selected: true, hovering: false) == .selected)
        precondition(Ink(enabled: false, pressed: true, selected: true, hovering: true) == .disabled)
        for name in [APSKIconName.wrench, .hammer, .search, .people, .crystal] {
            let glyph = APSKIcons.glyph(name)
            precondition(!glyph.elements.isEmpty)
            for element in glyph.elements {
                precondition(!element.path.isEmpty)
                precondition(CGRect(x: 0, y: 0, width: 24, height: 24).contains(element.path.boundingBoxOfPath))
            }
        }
        precondition(APSKIconName(rawValue: "unlisted") == nil)
        for fraction in [-0.01, 0, 1, 1.01] {
            let expected = fraction <= 0 ? 3.0 : 10.0
            precondition(GlyphSlider.snapped(fraction, range: 3...10, step: 2) == expected)
        }
        precondition(GlyphSlider.snapped(0.5, range: 3...10, step: 2) == 7)
        precondition(GlyphSlider.snapped(0.5, range: 3...10, step: 0) == 6.5)
        precondition(GlyphSlider.snapped(0.5, range: 3...3, step: 0) == 3)
        print("5 tint states, 5 glyphs, missing name and 7 slider boundaries passed")
    }
}
