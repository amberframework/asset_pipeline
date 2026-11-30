// DigitRoll — a line of text whose changed characters roll like the wheels
// of a combination lock or an odometer: the stepper's value roll (catalog)
// and the rolling number (survey rows 09 and 32, a price that rolls to its
// new value).
//
// Each character is its own shape layer, drawn from the font's glyph
// outline, so it sits on the text's baseline at any scale. When the text
// changes, only the characters that changed move: the old one leaves
// upward or downward and the new one arrives from the other side, tipping
// slightly as a wheel would, and leaning in from the side of the button
// that was pressed. Strings are matched from the right, so 9 to 10 rolls the
// ones and adds a tens wheel. The move plays `spring-snappy` as a
// `CASpringAnimation` (design guide section 4.3), on the render server:
// nothing here ticks per frame. Under Reduce Motion (section 1.6) the
// changed characters cross-fade over 100 ms and nothing moves.
//
// `APSKDigitRollEffect` puts the roll on any view that adopts
// `APSKDigitRollTextHost` (the AppKit label, the AppKit stepper's value),
// through the effect seam. The roll is drawing only: the host keeps its
// real text for VoiceOver and for measuring.

import CoreText
import Foundation
import QuartzCore

/// Which way changed characters roll.
@objc public enum APSKDigitRollDirection: Int32 {
    /// Up when the change goes up (a larger number, the plus button), down
    /// when it goes down.
    case followChange = 0
    /// Always up, like an odometer.
    case up = 1
    /// Always down.
    case down = 2

    /// Whether a change rolls upward, given whether the change itself goes
    /// up.
    public func rollsUpward(changeGoesUp: Bool) -> Bool {
        switch self {
        case .followChange: return changeGoesUp
        case .up: return true
        case .down: return false
        }
    }
}

/// Where a line of text sits across its box.
public enum APSKDigitRollAlignment {
    case leading
    case center
    case trailing
}

/// How a host draws its text, so the roll draws the same characters in the
/// same place.
public struct APSKDigitRollTextStyle {
    /// The host's font. The roll gives its digits equal widths, so a wheel
    /// does not jump sideways as it turns.
    public var font: CTFont
    /// The text color, resolved for the host's current appearance.
    public var color: CGColor
    /// The box the host draws its line of text in, in the host layer's
    /// coordinates.
    public var textRect: CGRect
    public var alignment: APSKDigitRollAlignment

    public init(font: CTFont, color: CGColor, textRect: CGRect, alignment: APSKDigitRollAlignment) {
        self.font = font
        self.color = color
        self.textRect = textRect
        self.alignment = alignment
    }
}

/// A view whose one line of text a digit roll can draw over.
public protocol APSKDigitRollTextHost: AnyObject {
    /// The text the host shows now.
    var digitRollText: String { get }
    /// How the host draws that text now.
    func digitRollTextStyle() -> APSKDigitRollTextStyle
    /// Hides (false) or shows (true) the host's own drawn text, which the
    /// roll replaces while it is attached. The host keeps the text itself.
    func digitRollShowsOwnText(_ shows: Bool)
    /// Calls `handler` on the main thread after the text, the size or the
    /// appearance changes. The host keeps the observation while the
    /// returned token lives.
    func digitRollObserveChanges(_ handler: @escaping () -> Void) -> AnyObject
}

/// One line of text drawn character by character, whose changed characters
/// roll. Main thread only.
public final class APSKDigitRollLayer: CALayer {
    /// The animation keys a roll uses on each character layer.
    public static let moveKey = "apsk.digitRoll.move"
    public static let fadeKey = "apsk.digitRoll.fade"
    /// How far a wheel tips as it turns, in radians (70 degrees, as the
    /// web's `rotateX`).
    static let tipAngle: CGFloat = 70 * .pi / 180
    /// How far a character leans in from the pressed side, as a fraction
    /// of the font size (the web's 0.28 em).
    static let sideLean: CGFloat = 0.28

    /// The spring a roll plays. `spring-snappy` by default.
    public var spring: APSKMotionSpring = AssetPipelineMotion.springSnappy

    public private(set) var text: String = ""
    public private(set) var textStyle: APSKDigitRollTextStyle

    private struct Glyph {
        let character: Character
        let layer: CAShapeLayer
        let advance: CGFloat
    }

    /// The characters on screen, left to right.
    private var glyphs: [Glyph] = []
    private var tabularFont: CTFont

    public init(style: APSKDigitRollTextStyle) {
        self.textStyle = style
        self.tabularFont = APSKDigitRollLayer.tabularDigits(textStyle.font)
        super.init()
        masksToBounds = true
        APSKEffectLayers.disableImplicitAnimations(on: self)
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / 400
        sublayerTransform = perspective
    }

    /// Core Animation's copy for the presentation layer.
    public override init(layer: Any) {
        let source = layer as? APSKDigitRollLayer
        let style = source?.textStyle ?? APSKDigitRollTextStyle(
            font: CTFontCreateUIFontForLanguage(.system, 13, nil)!, color: CGColor(gray: 0, alpha: 1),
            textRect: .zero, alignment: .leading)
        self.textStyle = style
        self.tabularFont = source?.tabularFont ?? APSKDigitRollLayer.tabularDigits(textStyle.font)
        self.text = source?.text ?? ""
        super.init(layer: layer)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("APSKDigitRollLayer is created in code")
    }

    /// The characters on screen, for tests: each with its layer's frame.
    public var characterFrames: [(Character, CGRect)] {
        glyphs.map { ($0.character, $0.layer.frame) }
    }

    /// Changes the font, color or box without motion.
    public func setStyle(_ newStyle: APSKDigitRollTextStyle) {
        let fontChanged = !CFEqual(newStyle.font, textStyle.font)
        textStyle = newStyle
        if fontChanged {
            tabularFont = APSKDigitRollLayer.tabularDigits(newStyle.font)
            setText(text)
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for glyph in glyphs { glyph.layer.fillColor = newStyle.color }
        CATransaction.commit()
        setNeedsLayout()
    }

    /// Shows `newText` at once, with no motion.
    public func setText(_ newText: String) {
        text = newText
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glyphs.forEach { $0.layer.removeFromSuperlayer() }
        glyphs = newText.map { makeGlyph($0) }
        glyphs.forEach { addSublayer($0.layer) }
        CATransaction.commit()
        layoutGlyphs(animated: false)
    }

    /// Rolls to `newText`: each changed character leaves and its successor
    /// arrives, upward when `upward`, leaning in from `side` (-1 the
    /// leading side, 1 the trailing side, 0 straight). With `reduceMotion`
    /// the changed characters cross-fade over 100 ms.
    public func roll(to newText: String, upward: Bool, side: CGFloat, reduceMotion: Bool) {
        guard newText != text else { return }
        let oldGlyphs = glyphs
        let oldCharacters = Array(text)
        let newCharacters = Array(newText)
        // Match from the right: the ones stay the ones.
        let offset = newCharacters.count - oldCharacters.count
        var kept: [Glyph] = []
        var leaving: [Glyph] = []
        var arriving: [Glyph] = []
        var next: [Glyph] = []
        for (index, character) in newCharacters.enumerated() {
            let oldIndex = index - offset
            if oldIndex >= 0, oldIndex < oldGlyphs.count, oldGlyphs[oldIndex].character == character {
                kept.append(oldGlyphs[oldIndex])
                next.append(oldGlyphs[oldIndex])
            } else {
                let glyph = makeGlyph(character)
                arriving.append(glyph)
                next.append(glyph)
            }
        }
        let keptLayers = Set(kept.map { ObjectIdentifier($0.layer) })
        leaving = oldGlyphs.filter { !keptLayers.contains(ObjectIdentifier($0.layer)) }

        text = newText
        let oldPositions = Dictionary(uniqueKeysWithValues: oldGlyphs.map { (ObjectIdentifier($0.layer), $0.layer.position) })
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glyphs = next
        arriving.forEach { addSublayer($0.layer) }
        CATransaction.commit()
        layoutGlyphs(animated: false)

        CATransaction.begin()
        CATransaction.setCompletionBlock {
            leaving.forEach { $0.layer.removeFromSuperlayer() }
        }
        if reduceMotion {
            let fade = APSKEffectEnvironment.reducedMotionCrossFadeDuration
            for glyph in arriving { addFade(on: glyph.layer, from: 0, to: 1, duration: fade) }
            for glyph in leaving { addFade(on: glyph.layer, from: 1, to: 0, duration: fade) }
            for glyph in kept { glyph.layer.removeAnimation(forKey: Self.moveKey) }
        } else {
            let travel = lineHeight
            let lean = CTFontGetSize(tabularFont) * Self.sideLean * side
            // In a y-up layer, a positive y offset is up the screen.
            let up: CGFloat = contentsAreFlippedForRoll ? -1 : 1
            let enterFrom = transform(dy: (upward ? -travel : travel) * up, dx: lean, tip: upward ? -1 : 1)
            let exitTo = transform(dy: (upward ? travel : -travel) * up, dx: -lean, tip: upward ? 1 : -1)
            for glyph in arriving {
                addMove(on: glyph.layer, from: enterFrom, to: CATransform3DIdentity)
                addSpringFade(on: glyph.layer, from: 0, to: 1)
            }
            for glyph in leaving {
                glyph.layer.transform = exitTo
                glyph.layer.opacity = 0
                addMove(on: glyph.layer, from: glyph.layer.presentation()?.transform ?? CATransform3DIdentity, to: exitTo)
                addSpringFade(on: glyph.layer, from: 1, to: 0)
            }
            // A kept character whose place moved (the text grew or shrank)
            // slides to its new place on the same spring.
            for glyph in kept {
                guard let oldPosition = oldPositions[ObjectIdentifier(glyph.layer)], oldPosition.x != glyph.layer.position.x else { continue }
                let slide = spring.makeAnimation(keyPath: "position.x")
                slide.duration = spring.settleDuration
                slide.fromValue = oldPosition.x
                slide.toValue = glyph.layer.position.x
                glyph.layer.add(slide, forKey: "apsk.digitRoll.slide")
            }
        }
        CATransaction.commit()
    }

    public override func layoutSublayers() {
        super.layoutSublayers()
        layoutGlyphs(animated: false)
    }

    // MARK: - Drawing

    /// The height of one line, the distance a wheel turns.
    private var lineHeight: CGFloat {
        ceil(CTFontGetAscent(tabularFont) + CTFontGetDescent(tabularFont))
    }

    /// Whether this layer's geometry is y-down: on macOS when an ancestor
    /// view flips it, always on iOS.
    private var contentsAreFlippedForRoll: Bool {
        #if os(macOS)
        return contentsAreFlipped()
        #else
        return true
        #endif
    }

    private func transform(dy: CGFloat, dx: CGFloat, tip: CGFloat) -> CATransform3D {
        let moved = CATransform3DMakeTranslation(dx, dy, 0)
        return CATransform3DRotate(moved, Self.tipAngle * tip, 1, 0, 0)
    }

    private func addMove(on layer: CALayer, from: CATransform3D, to: CATransform3D) {
        let move = spring.makeAnimation(keyPath: "transform")
        // Within 0.1 % of its end, as the web's `spring-snappy` duration.
        move.duration = spring.settleDuration
        move.fromValue = NSValue(caTransform3D: from)
        move.toValue = NSValue(caTransform3D: to)
        layer.transform = to
        layer.add(move, forKey: Self.moveKey)
    }

    private func addSpringFade(on layer: CALayer, from: Float, to: Float) {
        // The fade rides the same spring as the move, as on the web, where
        // opacity and transform share the `spring-snappy` keyframes.
        let fade = spring.makeAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = to
        fade.duration = spring.settleDuration
        layer.opacity = to
        layer.add(fade, forKey: Self.fadeKey)
    }

    private func addFade(on layer: CALayer, from: Float, to: Float, duration: CFTimeInterval) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = to
        fade.duration = duration
        fade.timingFunction = CAMediaTimingFunction(name: .linear)
        layer.opacity = to
        layer.removeAnimation(forKey: Self.moveKey)
        layer.transform = CATransform3DIdentity
        layer.add(fade, forKey: Self.fadeKey)
    }

    private func makeGlyph(_ character: Character) -> Glyph {
        let (path, advance) = APSKDigitRollLayer.outline(of: character, font: tabularFont)
        let layer = CAShapeLayer()
        layer.path = path
        layer.fillColor = textStyle.color
        layer.strokeColor = nil
        APSKEffectLayers.disableImplicitAnimations(on: layer)
        layer.actions?["transform"] = NSNull()
        layer.actions?["opacity"] = NSNull()
        layer.actions?["fillColor"] = NSNull()
        return Glyph(character: character, layer: layer, advance: advance)
    }

    /// Places each character on the baseline, laid out by `textStyle`. Each
    /// character layer is one advance wide and one line tall, with its
    /// outline drawn from its own baseline.
    private func layoutGlyphs(animated: Bool) {
        let box = textStyle.textRect.isEmpty ? bounds : textStyle.textRect
        let totalWidth = glyphs.reduce(0) { $0 + $1.advance }
        var x: CGFloat
        switch textStyle.alignment {
        case .leading: x = box.minX
        case .center: x = box.midX - totalWidth / 2
        case .trailing: x = box.maxX - totalWidth
        }
        let height = lineHeight
        let top = box.midY - height / 2
        let descent = CTFontGetDescent(tabularFont)
        let flipped = contentsAreFlippedForRoll
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        for glyph in glyphs {
            let layer = glyph.layer
            let currentTransform = layer.transform
            layer.transform = CATransform3DIdentity
            layer.frame = CGRect(x: x, y: top, width: glyph.advance, height: height)
            layer.transform = currentTransform
            // The outline is y-up from its baseline; flip it in y-down
            // geometry.
            var placement = flipped
                ? CGAffineTransform(translationX: 0, y: height - descent).scaledBy(x: 1, y: -1)
                : CGAffineTransform(translationX: 0, y: descent)
            if let path = APSKDigitRollLayer.outline(of: glyph.character, font: tabularFont).path.copy(using: &placement) {
                layer.path = path
            }
            x += glyph.advance
        }
        CATransaction.commit()
    }

    // MARK: - Fonts and outlines

    /// `font` with equal-width (tabular) digits.
    static func tabularDigits(_ font: CTFont) -> CTFont {
        let descriptor = CTFontCopyFontDescriptor(font)
        let tabular = CTFontDescriptorCreateCopyWithFeature(
            descriptor, kNumberSpacingType as CFNumber, kMonospacedNumbersSelector as CFNumber)
        return CTFontCreateWithFontDescriptor(tabular, CTFontGetSize(font), nil)
    }

    private static var outlineCache: [String: (CGPath, CGFloat)] = [:]

    /// The outline of `character` in `font`, from its baseline, and its
    /// advance. A character the font draws with no outline (a space) has
    /// an empty path and its advance.
    static func outline(of character: Character, font: CTFont) -> (path: CGPath, advance: CGFloat) {
        let key = "\(CTFontCopyPostScriptName(font)) \(CTFontGetSize(font)) \(character)"
        if let cached = outlineCache[key] { return cached }
        let attributed = CFAttributedStringCreate(
            nil, String(character) as CFString,
            [kCTFontAttributeName: font] as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attributed)
        let path = CGMutablePath()
        let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
        for run in runs {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFontValue = attributes[kCTFontAttributeName as String]
            let runFont = runFontValue.map { $0 as! CTFont } ?? font
            var runGlyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &runGlyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for (glyph, position) in zip(runGlyphs, positions) {
                if let glyphPath = CTFontCreatePathForGlyph(runFont, glyph, nil) {
                    path.addPath(glyphPath, transform: CGAffineTransform(translationX: position.x, y: position.y))
                }
            }
        }
        let advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let result = (path.copy() ?? path, advance)
        outlineCache[key] = result
        return result
    }
}

/// The digit roll as an effect: draws a host's line of text and rolls the
/// characters that change. Attached through `apsk_effect_digit_roll_attach`
/// to a view that adopts `APSKDigitRollTextHost`; on any other view it does
/// nothing and the view keeps its own text.
public final class APSKDigitRollEffect: APSKEffect {
    /// The effect's `data-ap-effect` name.
    public static let effectName = "digit-roll"

    public let direction: APSKDigitRollDirection
    public private(set) var rollLayer: APSKDigitRollLayer?
    private weak var host: APSKDigitRollTextHost?
    private var observation: AnyObject?
    private var pendingHint: (upward: Bool, side: CGFloat)?

    /// The spring the roll plays.
    public let spring: APSKMotionSpring

    public init(direction: APSKDigitRollDirection, spring: APSKMotionSpring = AssetPipelineMotion.springSnappy) {
        self.direction = direction
        self.spring = spring
    }

    /// Sets the way the next change rolls, for a control that knows why
    /// its value changed (the stepper's plus or minus button). The hint is
    /// used once; without one, a change rolls by `direction`, reading the
    /// text as numbers.
    public func prepareNextRoll(changeGoesUp: Bool, side: CGFloat) {
        pendingHint = (direction.rollsUpward(changeGoesUp: changeGoesUp), side)
    }

    /// Drops a hint `prepareNextRoll` set, for a change that turned out not
    /// to change the text, so it cannot steer a later change.
    public func clearPendingRoll() {
        pendingHint = nil
    }

    public func attach(to layer: CALayer) {
        guard let host = layer.delegate as? APSKDigitRollTextHost else { return }
        self.host = host
        let rollLayer = APSKDigitRollLayer(style: host.digitRollTextStyle())
        rollLayer.spring = spring
        rollLayer.frame = layer.bounds
        layer.addSublayer(rollLayer)
        rollLayer.setText(host.digitRollText)
        self.rollLayer = rollLayer
        host.digitRollShowsOwnText(false)
        observation = host.digitRollObserveChanges { [weak self, weak layer] in
            guard let self, let layer else { return }
            self.hostDidChange(layer: layer)
        }
    }

    public func detach() {
        observation = nil
        rollLayer?.removeFromSuperlayer()
        rollLayer = nil
        host?.digitRollShowsOwnText(true)
        host = nil
    }

    private func hostDidChange(layer: CALayer) {
        guard let host, let rollLayer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rollLayer.frame = layer.bounds
        CATransaction.commit()
        rollLayer.setStyle(host.digitRollTextStyle())
        let newText = host.digitRollText
        guard newText != rollLayer.text else { return }
        let hint = pendingHint ?? (direction.rollsUpward(changeGoesUp: Self.changeGoesUp(from: rollLayer.text, to: newText)), 0)
        pendingHint = nil
        rollLayer.roll(to: newText, upward: hint.upward, side: hint.side,
                       reduceMotion: APSKEffectEnvironment.isReduceMotionOn)
    }

    /// Whether the number in `newText` is larger than the one in `oldText`.
    /// Digits, one decimal point and a leading minus count; anything else
    /// (a currency sign, thousands separators, a unit) is ignored. Text with
    /// no number counts as going up.
    public static func changeGoesUp(from oldText: String, to newText: String) -> Bool {
        guard let oldValue = number(in: oldText), let newValue = number(in: newText) else { return true }
        return newValue >= oldValue
    }

    static func number(in text: String) -> Double? {
        var digits = ""
        for character in text {
            if character.isASCII, character.isNumber {
                digits.append(character)
            } else if character == "." || (character == "-" && digits.isEmpty) {
                digits.append(character)
            }
        }
        return Double(digits)
    }
}

// MARK: - @_cdecl entry point

/// Attaches the digit roll to the layer behind a rendered view. `direction`
/// is an `APSKDigitRollDirection` raw value; the roll's spring is given as
/// its response in seconds and its damping fraction (`spring-snappy` from
/// Crystal's motion tokens). Main thread only.
@_cdecl("apsk_effect_digit_roll_attach")
public func apskEffectDigitRollAttach(
    _ layerPointer: UnsafeMutableRawPointer,
    _ rawDirection: Int32,
    _ response: Double,
    _ dampingFraction: Double
) {
    let layer = APSKEffectHost.layer(from: layerPointer)
    let direction = APSKDigitRollDirection(rawValue: rawDirection) ?? .followChange
    let effect = APSKDigitRollEffect(
        direction: direction,
        spring: APSKEffectSpring.motionSpring(response: response, dampingFraction: dampingFraction))
    APSKEffectHost.attach(effect, named: APSKDigitRollEffect.effectName, to: layer)
}

/// Forces Reduce Motion on (1) or off (0) for every effect and drawn
/// control, or hands it back to the system setting (-1). The value motion
/// capture tool and probes use it to record the Reduce Motion forms. Main
/// thread only.
@_cdecl("apsk_value_motion_override_reduce_motion")
public func apskValueMotionOverrideReduceMotion(_ setting: Int32) {
    APSKEffectEnvironment.reduceMotionOverride = setting < 0 ? nil : setting != 0
}
