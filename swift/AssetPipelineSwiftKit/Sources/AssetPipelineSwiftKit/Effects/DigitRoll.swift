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
    /// The animation keys a roll uses on each character layer. A move is
    /// one `CAAnimationGroup` holding the character's transform spring and
    /// the opacity fade on the same spring (`moveSpring(in:)` reads the
    /// spring); under Reduce Motion a character gets only the fade.
    public static let moveKey = "apsk.digitRoll.move"
    public static let fadeKey = "apsk.digitRoll.fade"

    /// The transform spring of a move added under `moveKey`.
    public static func moveSpring(in animation: CAAnimation?) -> CASpringAnimation? {
        let parts = (animation as? CAAnimationGroup)?.animations ?? []
        return parts.first { ($0 as? CASpringAnimation)?.keyPath == "transform" } as? CASpringAnimation
    }

    /// How far a wheel tips as it turns, in radians (70 degrees, as the
    /// web's `rotateX`).
    static let tipAngle: CGFloat = 70 * .pi / 180
    /// How far a character leans in from the pressed side, as a fraction
    /// of the font size (the web's 0.28 em).
    static let sideLean: CGFloat = 0.28

    /// The spring a roll plays. `spring-snappy` by default.
    public var spring: APSKMotionSpring = AssetPipelineMotion.springSnappy {
        didSet {
            springTemplates = [:]
            moveTemplates = [:]
            fadeTemplates = nil
        }
    }

    /// One configured spring animation per key path, copied for a move that
    /// starts somewhere only that roll knows (a character leaving while it
    /// still moves, a kept character sliding).
    private var springTemplates: [String: CASpringAnimation] = [:]

    /// Which way a roll goes, as far as its moves depend on it.
    private struct MoveKey: Hashable {
        let upward: Bool
        let side: CGFloat
        let flipped: Bool
    }

    /// The two moves of a roll, complete with their start and end, each
    /// with its fade: an arriving character from out of the line to its
    /// place, a leaving character from its place (at rest) out of the line.
    /// One group per character is one `addAnimation` where a separate move
    /// and fade were two, and adding is most of what a roll costs the main
    /// thread.
    private struct Moves {
        let arrive: CAAnimationGroup
        let leave: CAAnimationGroup
        let exitTo: CATransform3D
    }

    /// The moves of each way a roll has gone, built once per font and
    /// spring. Core Animation copies an animation when it is added to a
    /// layer, so one finished animation serves every character of every
    /// roll that goes the same way: a tap that rolls a row of labels sets
    /// no animation properties at all.
    private var moveTemplates: [MoveKey: Moves] = [:]
    /// The spring fades in (0 to 1) and out (1 to 0), built once per spring.
    private var fadeTemplates: (fadeIn: CASpringAnimation, fadeOut: CASpringAnimation)?

    /// Layers of characters that finished leaving, at rest out of the line
    /// at zero opacity (`collectFinishedLeaving`), for the next characters
    /// to arrive. Past `spareLimit` they are removed.
    private var spareLayers: [CAShapeLayer] = []
    static let spareLimit = 4
    /// Layers of characters still leaving, with the time their move ends.
    /// The next roll or text change collects the ones that finished: no
    /// completion block runs on the main thread after every roll.
    private var leavingLayers: [(layer: CAShapeLayer, ends: CFTimeInterval)] = []
    private static let identityValue = NSValue(caTransform3D: CATransform3DIdentity)

    public private(set) var text: String = ""
    public private(set) var textStyle: APSKDigitRollTextStyle

    /// Where a character's outline was drawn for: its line height and
    /// whether the layer's geometry is flipped.
    private struct Placement: Equatable {
        let lineHeight: CGFloat
        let flipped: Bool
    }

    /// One character and its layer. It remembers the frame and placement
    /// it was last laid out with, so a layout pass touches only the
    /// characters that moved or are new: a text change on a row of labels
    /// sets a frame or a path on a handful of layers, not on every one.
    private final class Glyph {
        let character: Character
        let layer: CAShapeLayer
        let advance: CGFloat
        var placedFrame: CGRect?
        var placement: Placement?
        /// When the character's arriving move ends; before then it is
        /// still moving and a roll that takes it away starts from where it
        /// is on screen.
        var motionEnds: CFTimeInterval = 0
        /// Whether the layer was made for this character (at rest, full
        /// opacity) rather than reused from one that left.
        let isNew: Bool
        /// The number of the last roll that kept this character in place,
        /// and of the roll it arrived in (`rollNumber`).
        var keptInRoll = 0
        var arrivedInRoll = 0

        init(character: Character, layer: CAShapeLayer, advance: CGFloat, isNew: Bool) {
            self.character = character
            self.layer = layer
            self.advance = advance
            self.isNew = isNew
        }
    }

    /// The characters on screen, left to right.
    private var glyphs: [Glyph] = []
    /// Counts rolls, to mark which characters each one kept or brought.
    private var rollNumber = 0
    private var tabularFont: CTFont {
        didSet {
            outlines = [:]
            placedPaths = [:]
            moveTemplates = [:]
            metrics = Self.metrics(of: tabularFont)
        }
    }
    /// `tabularFont`'s line height and descent, read once per font: layout
    /// runs on every roll.
    private var metrics: (lineHeight: CGFloat, descent: CGFloat)

    private static func metrics(of font: CTFont) -> (lineHeight: CGFloat, descent: CGFloat) {
        (ceil(CTFontGetAscent(font) + CTFontGetDescent(font)), CTFontGetDescent(font))
    }
    /// The outline and advance of each character in `tabularFont`.
    private var outlines: [Character: (path: CGPath, advance: CGFloat)] = [:]
    /// Each character's outline placed on the baseline for
    /// `placedPathsPlacement`, made once: a character that arrives again
    /// is not transformed into a new path.
    private var placedPaths: [Character: CGPath] = [:]
    private var placedPathsPlacement: Placement?

    /// No implicit animation on a character layer: every move is explicit.
    /// Built once and shared, so a new character does not build it again.
    private static let glyphActions: [String: CAAction] = [
        "bounds": NSNull(), "position": NSNull(), "frame": NSNull(), "contents": NSNull(),
        "path": NSNull(), "hidden": NSNull(), "sublayers": NSNull(),
        "transform": NSNull(), "opacity": NSNull(), "fillColor": NSNull(),
    ]

    public init(style: APSKDigitRollTextStyle) {
        self.textStyle = style
        self.tabularFont = APSKDigitRollLayer.tabularDigits(textStyle.font)
        self.metrics = Self.metrics(of: tabularFont)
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
        self.metrics = source?.metrics ?? Self.metrics(of: tabularFont)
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
        let oldStyle = textStyle
        textStyle = newStyle
        if !CFEqual(newStyle.font, oldStyle.font) {
            tabularFont = APSKDigitRollLayer.tabularDigits(newStyle.font)
            setText(text)
            return
        }
        // The host sends its style with every text change; most of the time
        // nothing in it changed, and nothing is touched.
        if newStyle.color != oldStyle.color {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // Spares and leaving characters too: a reused layer is shown
            // without its color being read back.
            for glyph in glyphs { glyph.layer.fillColor = newStyle.color }
            for layer in spareLayers { layer.fillColor = newStyle.color }
            for entry in leavingLayers { entry.layer.fillColor = newStyle.color }
            CATransaction.commit()
        }
        if newStyle.textRect != oldStyle.textRect || newStyle.alignment != oldStyle.alignment {
            setNeedsLayout()
        }
    }

    /// Shows `newText` at once, with no motion, and takes away the
    /// characters still leaving from an earlier roll: a reused list row
    /// shows its new row's text with nothing of the old row moving.
    public func jump(to newText: String) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for entry in leavingLayers where entry.layer.superlayer === self {
            entry.layer.removeAllAnimations()
            entry.layer.removeFromSuperlayer()
        }
        leavingLayers.removeAll()
        CATransaction.commit()
        setText(newText)
    }

    /// Shows `newText` at once, with no motion.
    public func setText(_ newText: String) {
        text = newText
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        collectFinishedLeaving(now: CACurrentMediaTime())
        glyphs.forEach { $0.layer.removeFromSuperlayer() }
        glyphs = newText.map { makeGlyph($0, showAtRest: true) }
        glyphs.forEach { addSublayer($0.layer) }
        placeGlyphs(flipped: contentsAreFlippedForRoll)
        CATransaction.commit()
    }

    /// Rolls to `newText`: each changed character leaves and its successor
    /// arrives, upward when `upward`, leaning in from `side` (-1 the
    /// leading side, 1 the trailing side, 0 straight). With `reduceMotion`
    /// the changed characters cross-fade over 100 ms.
    public func roll(to newText: String, upward: Bool, side: CGFloat, reduceMotion: Bool) {
        guard newText != text else { return }
        let now = CACurrentMediaTime()
        // One transaction for the whole roll, with no implicit actions (every
        // change below is explicit): a reused layer is shown with its new
        // place, outline and motion together, never on its own.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        collectFinishedLeaving(now: now)

        let oldGlyphs = glyphs
        // Match from the right: the ones stay the ones. The glyphs are the
        // old text's characters, one each. A row of labels rolls on every
        // tap, so this runs on the main thread once per changed label: one
        // new array (the new glyphs); each glyph is marked with this roll's
        // number when it stays or arrives, instead of more lists.
        rollNumber &+= 1
        let thisRoll = rollNumber
        let newCount = newText.count
        let offset = newCount - oldGlyphs.count
        var next: [Glyph] = []
        next.reserveCapacity(newCount)
        for (index, character) in newText.enumerated() {
            let oldIndex = index - offset
            if oldIndex >= 0, oldIndex < oldGlyphs.count, oldGlyphs[oldIndex].character == character {
                let glyph = oldGlyphs[oldIndex]
                glyph.keptInRoll = thisRoll
                next.append(glyph)
            } else {
                // The arriving move or fade sets the layer's transform and
                // opacity below.
                let glyph = makeGlyph(character, showAtRest: false)
                glyph.arrivedInRoll = thisRoll
                if glyph.layer.superlayer !== self { addSublayer(glyph.layer) }
                next.append(glyph)
            }
        }

        text = newText
        glyphs = next
        let flipped = contentsAreFlippedForRoll
        // A kept character whose place moved (the text grew or shrank)
        // slides to its new place on the same spring.
        placeGlyphs(flipped: flipped, slidingKeptCharacters: !reduceMotion)

        if reduceMotion {
            let fade = APSKEffectEnvironment.reducedMotionCrossFadeDuration
            for glyph in next {
                if glyph.arrivedInRoll == thisRoll {
                    addFade(on: glyph.layer, from: 0, to: 1, duration: fade)
                    glyph.motionEnds = 0
                } else if glyph.motionEnds > now {
                    glyph.layer.removeAnimation(forKey: Self.moveKey)
                    glyph.motionEnds = 0
                }
            }
            for glyph in oldGlyphs where glyph.keptInRoll != thisRoll {
                addFade(on: glyph.layer, from: 1, to: 0, duration: fade)
                leavingLayers.append((glyph.layer, now + fade))
            }
            return
        }
        let moves = self.moves(upward: upward, side: side, flipped: flipped)
        let ends = now + spring.settleDuration
        for glyph in next where glyph.arrivedInRoll == thisRoll {
            let layer = glyph.layer
            if !glyph.isNew {
                // A reused layer rests out of the line at zero opacity.
                layer.transform = CATransform3DIdentity
                layer.opacity = 1
            }
            layer.add(moves.arrive, forKey: Self.moveKey)
            glyph.motionEnds = ends
        }
        for glyph in oldGlyphs where glyph.keptInRoll != thisRoll {
            let layer = glyph.layer
            // Read before the model changes: where it shows now.
            let shown = glyph.motionEnds > now ? layer.presentation()?.transform : nil
            layer.transform = moves.exitTo
            layer.opacity = 0
            if let shown {
                // Still arriving: it leaves from where it is on screen.
                let move = springAnimation(keyPath: "transform")
                move.fromValue = NSValue(caTransform3D: shown)
                move.toValue = NSValue(caTransform3D: moves.exitTo)
                layer.add(group(move, fades.fadeOut), forKey: Self.moveKey)
            } else {
                // At rest in its place: the shared move.
                layer.add(moves.leave, forKey: Self.moveKey)
            }
            leavingLayers.append((layer, ends))
        }
    }

    public override func layoutSublayers() {
        super.layoutSublayers()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        placeGlyphs(flipped: contentsAreFlippedForRoll)
        CATransaction.commit()
    }

    // MARK: - Drawing

    /// The height of one line, the distance a wheel turns.
    private var lineHeight: CGFloat {
        metrics.lineHeight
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

    /// `spring` for `keyPath`, lasting `spring.settleDuration` (within
    /// 0.1 % of its end, as the web's `spring-snappy` duration). It sets the
    /// spring's terms itself: `APSKMotionSpring.makeAnimation` also asks Core
    /// Animation for its settling time, a simulation this would throw away.
    private func springAnimation(keyPath: String) -> CASpringAnimation {
        if let template = springTemplates[keyPath], let copy = template.copy() as? CASpringAnimation {
            return copy
        }
        let animation = CASpringAnimation(keyPath: keyPath)
        animation.mass = CGFloat(spring.mass)
        animation.stiffness = CGFloat(spring.stiffness)
        animation.damping = CGFloat(spring.damping)
        animation.initialVelocity = 0
        animation.duration = spring.settleDuration
        springTemplates[keyPath] = animation
        return animation.copy() as? CASpringAnimation ?? animation
    }

    /// The moves of a roll that goes `upward` and leans from `side`, built
    /// the first time a roll goes that way.
    private func moves(upward: Bool, side: CGFloat, flipped: Bool) -> Moves {
        let key = MoveKey(upward: upward, side: side, flipped: flipped)
        if let known = moveTemplates[key] { return known }
        let travel = lineHeight
        let lean = CTFontGetSize(tabularFont) * Self.sideLean * side
        // In a y-up layer, a positive y offset is up the screen.
        let up: CGFloat = flipped ? -1 : 1
        let enterFrom = transform(dy: (upward ? -travel : travel) * up, dx: lean, tip: upward ? -1 : 1)
        let exitTo = transform(dy: (upward ? travel : -travel) * up, dx: -lean, tip: upward ? 1 : -1)
        let arrive = springAnimation(keyPath: "transform")
        arrive.fromValue = NSValue(caTransform3D: enterFrom)
        arrive.toValue = Self.identityValue
        let leave = springAnimation(keyPath: "transform")
        leave.fromValue = Self.identityValue
        leave.toValue = NSValue(caTransform3D: exitTo)
        let built = Moves(arrive: group(arrive, fades.fadeIn), leave: group(leave, fades.fadeOut), exitTo: exitTo)
        moveTemplates[key] = built
        return built
    }

    /// `move` and `fade` played together, as one animation.
    private func group(_ move: CASpringAnimation, _ fade: CASpringAnimation) -> CAAnimationGroup {
        let both = CAAnimationGroup()
        both.animations = [move, fade]
        both.duration = spring.settleDuration
        return both
    }

    /// The fades that ride the same spring as the moves, as on the web,
    /// where opacity and transform share the `spring-snappy` keyframes.
    private var fades: (fadeIn: CASpringAnimation, fadeOut: CASpringAnimation) {
        if let known = fadeTemplates { return known }
        let fadeIn = springAnimation(keyPath: "opacity")
        fadeIn.fromValue = Float(0)
        fadeIn.toValue = Float(1)
        let fadeOut = springAnimation(keyPath: "opacity")
        fadeOut.fromValue = Float(1)
        fadeOut.toValue = Float(0)
        fadeTemplates = (fadeIn, fadeOut)
        return (fadeIn, fadeOut)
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

    /// A layer for `character`. Its outline is drawn when it is first laid
    /// out (`placeGlyphs`), where its baseline is known. `showAtRest` shows
    /// a reused layer in place at full opacity; a roll leaves that to the
    /// character's arriving move. The caller holds a transaction with
    /// actions disabled.
    private func makeGlyph(_ character: Character, showAtRest: Bool) -> Glyph {
        let advance = outline(of: character).advance
        if let spare = spareLayers.popLast() {
            // A character that left earlier, at rest out of the line at zero
            // opacity, in the current color (`setStyle`): it needs only its
            // new place and outline.
            if showAtRest {
                spare.transform = CATransform3DIdentity
                spare.opacity = 1
            }
            return Glyph(character: character, layer: spare, advance: advance, isNew: false)
        }
        let layer = CAShapeLayer()
        layer.actions = Self.glyphActions
        layer.fillColor = textStyle.color
        layer.strokeColor = nil
        return Glyph(character: character, layer: layer, advance: advance, isNew: true)
    }

    /// Moves the layers of characters that finished leaving (at zero
    /// opacity, out of the line) to the spares, for the next characters to
    /// arrive: a label that rolls on every tap then makes and removes no
    /// layers. Past `spareLimit` they are removed. The caller holds a
    /// transaction with actions disabled.
    private func collectFinishedLeaving(now: CFTimeInterval) {
        guard !leavingLayers.isEmpty else { return }
        leavingLayers.removeAll { entry in
            guard entry.ends <= now else { return false }
            guard entry.layer.superlayer === self else { return true }
            if spareLayers.count < Self.spareLimit {
                spareLayers.append(entry.layer)
            } else {
                entry.layer.removeFromSuperlayer()
            }
            return true
        }
    }

    /// `character`'s outline and advance in `tabularFont`, from this
    /// layer's own table first.
    private func outline(of character: Character) -> (path: CGPath, advance: CGFloat) {
        if let known = outlines[character] { return known }
        let found = APSKDigitRollLayer.outline(of: character, font: tabularFont)
        outlines[character] = found
        return found
    }

    /// `character`'s outline on the baseline for `placement`.
    private func placedPath(of character: Character, for placement: Placement) -> CGPath {
        if placedPathsPlacement != placement {
            placedPaths = [:]
            placedPathsPlacement = placement
        }
        if let known = placedPaths[character] { return known }
        // The outline is y-up from its baseline; flip it in y-down geometry.
        let height = placement.lineHeight
        let descent = metrics.descent
        var onBaseline = placement.flipped
            ? CGAffineTransform(translationX: 0, y: height - descent).scaledBy(x: 1, y: -1)
            : CGAffineTransform(translationX: 0, y: descent)
        let outlinePath = outline(of: character).path
        let placed = outlinePath.copy(using: &onBaseline) ?? outlinePath
        placedPaths[character] = placed
        return placed
    }

    /// Places each character on the baseline, laid out by `textStyle`. Each
    /// character layer is one advance wide and one line tall, with its
    /// outline drawn from its own baseline. Its place is set as bounds and
    /// position, which a moving character's transform does not disturb. The
    /// caller holds a transaction with actions disabled. With
    /// `slidingKeptCharacters`, a character that was already placed and
    /// moves (the text grew or shrank) slides to its new place on the
    /// roll's spring.
    private func placeGlyphs(flipped: Bool, slidingKeptCharacters: Bool = false) {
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
        let placement = Placement(lineHeight: height, flipped: flipped)
        for glyph in glyphs {
            let layer = glyph.layer
            let frame = CGRect(x: x, y: top, width: glyph.advance, height: height)
            if glyph.placedFrame != frame {
                let oldFrame = glyph.placedFrame
                if oldFrame?.size != frame.size {
                    layer.bounds = CGRect(origin: .zero, size: frame.size)
                }
                layer.position = CGPoint(x: frame.midX, y: frame.midY)
                glyph.placedFrame = frame
                if slidingKeptCharacters, let oldMidX = oldFrame?.midX, oldMidX != frame.midX {
                    let slide = springAnimation(keyPath: "position.x")
                    slide.fromValue = oldMidX
                    slide.toValue = frame.midX
                    layer.add(slide, forKey: "apsk.digitRoll.slide")
                }
            }
            if glyph.placement != placement {
                let path = placedPath(of: glyph.character, for: placement)
                layer.path = path
                glyph.placement = placement
            }
            x += glyph.advance
        }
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

    /// How many callers asked every roll to show its new text at once
    /// (`apsk_value_motion_begin_showing_changes_at_once`); main thread only.
    static var changesShownAtOnceDepth = 0

    /// Whether every roll shows its new text at once, with no motion: set
    /// while a list reuses a row view for another row (Crystal's
    /// `MountedScreen#patch_row`). A patch of a row on screen still rolls.
    static var showsChangesAtOnce: Bool { changesShownAtOnceDepth > 0 }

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
        // The host hands its text over first, so the style is built from
        // the font it measures with while the roll is on.
        host.digitRollShowsOwnText(false)
        let rollLayer = APSKDigitRollLayer(style: host.digitRollTextStyle())
        rollLayer.spring = spring
        rollLayer.frame = layer.bounds
        layer.addSublayer(rollLayer)
        rollLayer.setText(host.digitRollText)
        self.rollLayer = rollLayer
        observation = host.digitRollObserveChanges { [weak self, weak layer] in
            guard let self, let layer else { return }
            self.hostDidChange(layer: layer)
        }
    }

    public func detach() {
        observation = nil
        queuedHint = nil
        rollLayer?.removeFromSuperlayer()
        rollLayer = nil
        host?.digitRollShowsOwnText(true)
        host = nil
    }

    /// The host changed. A reused list row (`showsChangesAtOnce`) takes its
    /// new text here and now, and so does a move or an appearance change
    /// that leaves the text as shown (often from AppKit's layout pass, which
    /// runs inside Core Animation's commit). A text change waits for
    /// `startPendingRolls`, which a patch calls once at its end
    /// (`apsk_value_motion_start_pending_rolls`, from Crystal's
    /// `MountedScreen#update`): every change the patch made to a label rolls
    /// once, to its last text, inside the transaction that carries the
    /// patch, so a tap makes one commit. A change outside a patch is started
    /// by the run-loop observer instead. The host keeps its real text
    /// throughout.
    private func hostDidChange(layer: CALayer) {
        guard let host, let rollLayer else { return }
        if Self.showsChangesAtOnce {
            // A reused list row takes its new row's text: no roll from the
            // old row's value, and none waiting from before.
            pendingHint = nil
            queuedHint = nil
            followHost(layer: layer)
            let newText = host.digitRollText
            if newText != rollLayer.text { rollLayer.jump(to: newText) }
            return
        }
        let newText = host.digitRollText
        if newText == rollLayer.text && !isQueued {
            // A move or an appearance change: follow it in this commit. A
            // roll that already started this turn follows its host's new
            // box here too.
            pendingHint = nil
            followHost(layer: layer)
            return
        }
        // The arrow pressed belongs to this change, which takes it whether
        // or not the change ends on the text shown: a later change in the
        // same turn that leaves the stepper's value as it is (a patch
        // setting the same value) drops the control's hint, never this one,
        // and a hint never outlives its change to steer a later one.
        queuedHint = newText != rollLayer.text ? (pendingHint ?? queuedHint) : nil
        pendingHint = nil
        hostLayer = layer
        if Self.rollsStartedThisTurn && !isQueued {
            // The turn's rolls already started (a change from AppKit's
            // layout or a commit handler, inside Core Animation's commit):
            // start this one now, in the same commit.
            startQueuedRoll()
            return
        }
        guard !isQueued else { return }
        isQueued = true
        Self.queuedEffects.append(self)
        Self.observeCommits()
    }

    /// The way a change waiting in the queue rolls, taken from
    /// `prepareNextRoll` when its text changed.
    private var queuedHint: (upward: Bool, side: CGFloat)?
    /// The layer the host draws in, while a change waits.
    private weak var hostLayer: CALayer?
    private var isQueued = false

    /// Effects whose host changed in this run-loop turn, in the order they
    /// changed. Main thread only.
    private static var queuedEffects: [APSKDigitRollEffect] = []
    private static var commitObserver: CFRunLoopObserver?

    /// The fallback for a change outside a patch (a direct SwiftKit caller,
    /// a stepper press whose action patches nothing). Core Animation's
    /// run-loop commit has order 2000000, and the queued rolls start just
    /// before it. On macOS 27 the update cycle usually commits from a
    /// source inside event handling, before this observer runs on
    /// kCFRunLoopExit; a roll started here is then a commit of its own,
    /// which is why a patch starts its rolls itself. A host change made
    /// during AppKit's layout that leaves the text as shown (a new frame, a
    /// new appearance) is applied at once (see `hostDidChange`).
    static let startOrder: CFIndex = 1_999_500

    /// Just after Core Animation's commit, on the same run-loop activities:
    /// a second observer ends `rollsStartedThisTurn` there.
    static let commitEndOrder: CFIndex = 2_000_500

    /// Set from the turn's roll start (`startOrder`) until Core Animation's
    /// commit ends (`commitEndOrder`), in the same run-loop pass: a host
    /// change in between (AppKit's layout or a commit handler, inside the
    /// commit) starts its roll at once rather than wait for the next pass.
    /// An event handler runs outside that window, so a tap's changes always
    /// wait for the turn's one start.
    static private(set) var rollsStartedThisTurn = false

    private static var commitEndObserver: CFRunLoopObserver?

    private static func observeCommits() {
        guard commitObserver == nil else { return }
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, startOrder) { _, _ in
            APSKDigitRollEffect.startPendingRolls()
            APSKDigitRollEffect.rollsStartedThisTurn = true
        }
        let commitEnd = CFRunLoopObserverCreateWithHandler(nil, activities, true, commitEndOrder) { _, _ in
            APSKDigitRollEffect.rollsStartedThisTurn = false
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), commitEnd, .commonModes)
        commitObserver = observer
        commitEndObserver = commitEnd
    }

    /// Whether any host change waits for `startPendingRolls`.
    public static var hasPendingRolls: Bool { !queuedEffects.isEmpty }

    /// Starts every roll whose host changed since the last call, in one
    /// transaction nested in the caller's: each label rolls from the text it
    /// shows to the text its host holds now. A patch calls it at its end, so
    /// the rolls ride in the transaction that carries the patch's own layer
    /// changes; the run-loop observer calls it for changes outside a patch;
    /// specs and probes call it to see the coming frame. Main thread only.
    public static func startPendingRolls() {
        guard !queuedEffects.isEmpty else { return }
        let effects = queuedEffects
        queuedEffects.removeAll(keepingCapacity: true)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for effect in effects {
            effect.isQueued = false
            effect.startQueuedRoll()
        }
        CATransaction.commit()
    }

    private func startQueuedRoll() {
        guard let host, let rollLayer, let layer = hostLayer else {
            queuedHint = nil
            return
        }
        followHost(layer: layer)
        let newText = host.digitRollText
        let hint = queuedHint
        queuedHint = nil
        guard newText != rollLayer.text else { return }
        let way = hint ?? (direction.rollsUpward(changeGoesUp: Self.changeGoesUp(from: rollLayer.text, to: newText)), 0)
        rollLayer.roll(to: newText, upward: way.upward, side: way.side,
                       reduceMotion: APSKEffectEnvironment.isReduceMotionOn)
    }

    /// Takes the host's box, font and color.
    private func followHost(layer: CALayer) {
        guard let host, let rollLayer else { return }
        // Setting a layer's frame costs even when it does not change, and a
        // text change rarely moves the field.
        if rollLayer.frame != layer.bounds {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            rollLayer.frame = layer.bounds
            CATransaction.commit()
        }
        rollLayer.setStyle(host.digitRollTextStyle())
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
        // Bytes, not characters: only ASCII digits, "." and a leading "-"
        // count, and a list of labels asks this on every tap. Read the way
        // `Double(_:)` reads the kept characters: nil for none, or for a
        // second "." (not a number).
        var sawAnything = false
        var negative = false
        var sawDot = false
        var sawDigit = false
        var value = 0.0
        var scale = 1.0
        for byte in text.utf8 {
            switch byte {
            case 0x30...0x39:
                let digit = Double(byte - 0x30)
                if sawDot {
                    scale /= 10
                    value += digit * scale
                } else {
                    value = value * 10 + digit
                }
                sawDigit = true
                sawAnything = true
            case 0x2E:
                if sawDot { return nil }
                sawDot = true
                sawAnything = true
            case 0x2D where !sawAnything:
                negative = true
                sawAnything = true
            default:
                continue
            }
        }
        guard sawDigit else { return nil }
        return negative ? -value : value
    }
}

// MARK: - @_cdecl entry points

/// Starts the digit rolls whose text changed since the last start, now, in
/// the current Core Animation transaction: Crystal's `MountedScreen#update`
/// calls it at the end of each patch, so a tap's rolls share the patch's
/// commit instead of making a second one after it. Main thread only.
@_cdecl("apsk_value_motion_start_pending_rolls")
public func apskValueMotionStartPendingRolls() {
    APSKDigitRollEffect.startPendingRolls()
}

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

/// Starts a stretch in which every digit roll, a label's or a stepper's,
/// shows its new text at once, with no motion (a list reusing a row view
/// for another row). Calls nest; each ends with
/// `apsk_value_motion_end_showing_changes_at_once`. Main thread only.
@_cdecl("apsk_value_motion_begin_showing_changes_at_once")
public func apskValueMotionBeginShowingChangesAtOnce() {
    APSKDigitRollEffect.changesShownAtOnceDepth += 1
}

/// Ends a stretch `apsk_value_motion_begin_showing_changes_at_once`
/// started. Main thread only.
@_cdecl("apsk_value_motion_end_showing_changes_at_once")
public func apskValueMotionEndShowingChangesAtOnce() {
    APSKDigitRollEffect.changesShownAtOnceDepth = max(0, APSKDigitRollEffect.changesShownAtOnceDepth - 1)
}

/// Forces Reduce Motion on (1) or off (0) for every effect and drawn
/// control, or hands it back to the system setting (-1). The value motion
/// capture tool and probes use it to record the Reduce Motion forms. Main
/// thread only.
@_cdecl("apsk_value_motion_override_reduce_motion")
public func apskValueMotionOverrideReduceMotion(_ setting: Int32) {
    APSKEffectEnvironment.reduceMotionOverride = setting < 0 ? nil : setting != 0
}
