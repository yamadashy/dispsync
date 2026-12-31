import AppKit
import NitsCore

/// One plain colour. Its values are those of the screen's own colour space, so they reach the
/// gamma table as they are.
class PlainView: NSView {
    var color: NSColor { didSet { needsDisplay = true } }

    init(_ color: NSColor) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = color.cgColor }

    /// The first click counts, whichever window or app has the keys.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension NSColor {
    /// In a screen's own colour space, so that nothing converts it.
    static func plain(_ red: Double, _ green: Double, _ blue: Double, in space: NSColorSpace) -> NSColor {
        NSColor(colorSpace: space, components: [red, green, blue, 1], count: 4)
    }
}

/// The built-in display's side: the grey to compare with, and at the bottom what to do.
final class WhiteReferenceView: PlainView {
    var use: () -> Void = {}
    var startOver: () -> Void = {}
    var cancel: () -> Void = {}
    private let monitorName: String
    private let instruction = NSTextField(wrappingLabelWithString: "")
    private lazy var useButton = button(tr("Use This"), #selector(pressUse))
    private lazy var startOverButton = button(tr("Start Over"), #selector(pressStartOver))
    private lazy var cancelButton = button(tr("Cancel"), #selector(pressCancel))

    init(monitorName: String) {
        self.monitorName = monitorName
        super.init(.white)
        instruction.font = .systemFont(ofSize: 17)
        instruction.textColor = NSColor(white: 0.2, alpha: 1)
        instruction.alignment = .center
        instruction.isSelectable = false
        let buttons = NSStackView(views: [cancelButton, startOverButton, useButton])
        buttons.spacing = 12
        let stack = NSStackView(views: [instruction, buttons])
        stack.orientation = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -48),
            stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.8),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(tr("Reference color"))
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ stage: WhitePicker.Stage, colorSpace: NSColorSpace) {
        color = .plain(WhitePicker.grey, WhitePicker.grey, WhitePicker.grey, in: colorSpace)
        let isResult = stage == .result
        let text = isResult
            ? tr("Does \(monitorName) look the same as this screen?")
            : tr("On \(monitorName), click the patch that looks closest to this screen.")
        useButton.isHidden = !isResult
        startOverButton.isHidden = !isResult
        guard instruction.stringValue != text else { return }
        instruction.stringValue = text
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        // None is the default button, whose blue would be next to the grey. Return works all the same.
        let button = NSButton(title: title, target: self, action: action)
        button.controlSize = .large
        return button
    }

    @objc private func pressUse() { use() }
    @objc private func pressStartOver() { startOver() }
    @objc private func pressCancel() { cancel() }
}

/// The monitor's side: the patches on a dark grey, or the result over the whole screen.
final class WhitePatchesView: PlainView {
    private static let surround = 0.18

    var choose: (WhitePicker.Place) -> Void = { _ in }
    private var patches: [PatchView] = []
    /// Around the patch chosen with the keys. Hidden until one is used.
    private let ring = PlainView(.clear)
    private var focus = WhitePicker.Place.centre
    private var showsFocus = false
    /// The last round's patches, on their way out.
    private var leaving: [PatchView] = []
    /// Set while patches move. They are in place from the start, and only their layers move.
    private var motion: (parts: [PatchMotion], start: CFTimeInterval, end: DispatchWorkItem)?
    /// The place chosen last, which the next round spreads out from.
    private var chosen: WhitePicker.Place?
    /// Return was pressed while the patches moved. It counts once they can be seen.
    private var choosesAtRest = false
    /// What to do, below the patches, for the guided setup. A grey that does not draw the eye.
    private let caption = NSTextField(labelWithString: "")

    init() {
        super.init(.black)
        caption.textColor = NSColor(white: 0.56, alpha: 1)
        caption.isHidden = true
        addSubview(caption)
        ring.isHidden = true
        ring.setAccessibilityElement(false)
        addSubview(ring)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(tr("Color patches"))
    }

    required init?(coder: NSCoder) { fatalError() }

    /// `animated` for a new round, or when the patches are shown for the first time.
    func show(_ picker: WhitePicker, preview: TintPreview, colorSpace: NSColorSpace, animated: Bool) {
        let new = picker.patches
        let tints = picker.stage == .result ? [picker.best] : new.map(\.tint)
        let colours = preview.colours(tints, asBrightAs: picker.best, grey: WhitePicker.grey)
            .map { NSColor.plain($0.red, $0.green, $0.blue, in: colorSpace) }
        let dark = NSColor.plain(Self.surround, Self.surround, Self.surround, in: colorSpace)
        color = picker.stage == .result ? colours[0] : dark

        if new.map(\.place) == patches.map(\.place), !animated {
            // Only the colours have changed.
            for (patch, colour) in zip(patches, colours) { patch.color = colour }
            return
        }
        stopMotion()
        let old = patches
        let from = animated ? old.first { $0.place == chosen } : nil
        chosen = nil
        patches = zip(new, colours).map { patch, colour in
            let view = PatchView(patch.place, colour)
            view.choose = { [weak self] in
                self?.showsFocus = false
                self?.pick(patch.place)
            }
            addSubview(view)
            return view
        }
        focus = .centre
        placePatches()
        if animated, !new.isEmpty { move(from: from, old) } else { old.forEach { $0.removeFromSuperview() } }
        focusPatch()
    }

    private func pick(_ place: WhitePicker.Place) {
        chosen = place
        choose(place)
    }

    // MARK: Motion

    /// Nothing waits for it. Only layers are animated, never a colour, so what is left at the end is exact.
    private func move(from chosen: PatchView?, _ old: [PatchView]) {
        let frames = patches.map(\.frame)
        let centre = patches.firstIndex { $0.place == .centre }
        let parts: [PatchMotion]
        if let chosen, !SetupLook.reducesMotion {
            parts = PatchMotion.spread(from: chosen.frame, to: frames, centre: centre)
            leaving = old
            for patch in old {
                patch.setAccessibilityElement(false)
                if patch === chosen {
                    patch.layer?.move(from: chosen.frame, to: PatchMotion.grown(chosen.frame), PatchMotion.leaving, stays: true)
                } else {
                    patch.layer?.fade(from: 1, to: 0, PatchMotion.leaving, stays: true)
                }
            }
        } else {
            old.forEach { $0.removeFromSuperview() }
            parts = SetupLook.reducesMotion ? PatchMotion.still(frames) : PatchMotion.appear(frames)
        }
        let start = CACurrentMediaTime()
        for (patch, part) in zip(patches, parts) { patch.layer?.play(part, from: start) }
        if let centre { patches[centre].layer?.zPosition = 1 }
        // The leaving ones go as soon as the next ones are there to cover them.
        DispatchQueue.main.asyncAfter(deadline: .now() + PatchMotion.leaving) { [old] in
            old.forEach { $0.removeFromSuperview() }
        }
        let end = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let chooses = choosesAtRest
            stopMotion()
            placeRing()
            if chooses { pick(focus) }
        }
        motion = (parts, start, end)
        DispatchQueue.main.asyncAfter(deadline: .now() + (parts.map(\.length).max() ?? 0), execute: end)
    }

    private func stopMotion() {
        motion?.end.cancel()
        motion = nil
        choosesAtRest = false
        leaving.forEach { $0.removeFromSuperview() }
        leaving = []
        for patch in patches {
            patch.layer?.removeAllAnimations()
            patch.layer?.zPosition = 0
        }
    }

    fileprivate var isMoving: Bool { motion != nil }

    /// While they move, a click goes to the patch that is seen there, not to where one will be.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let motion else { return super.hitTest(point) }
        let index = PatchMotion.patch(
            at: convert(point, from: superview), of: motion.parts,
            centre: patches.firstIndex { $0.place == .centre }, at: CACurrentMediaTime() - motion.start)
        return index.map { patches[$0] } ?? self
    }

    func say(_ text: String) {
        guard caption.stringValue != text else { return }
        caption.stringValue = text
        caption.isHidden = false
        needsLayout = true
    }

    override func layout() {
        super.layout()
        placePatches()
    }

    private func placePatches() {
        // Square patches with wide gaps, the same whatever the shape of the screen.
        let unit = min(bounds.width, bounds.height) / 100
        let (side, pitch) = (22 * unit, 30 * unit)
        // Some more room between the patches and the words.
        let middle = bounds.midY + (caption.isHidden ? 0 : 3 * unit)
        if !caption.isHidden {
            caption.font = .systemFont(ofSize: 2.4 * unit, weight: .medium)
            let size = caption.fittingSize
            let low = middle - pitch - side / 2
            caption.frame = NSRect(
                x: bounds.midX - size.width / 2, y: low - 5.5 * unit - size.height, width: size.width, height: size.height)
        }
        for patch in patches {
            patch.frame = NSRect(
                x: bounds.midX + CGFloat(patch.place.column) * pitch - side / 2,
                y: middle - CGFloat(patch.place.row) * pitch - side / 2, width: side, height: side)
        }
        placeRing()
    }

    // MARK: Keyboard

    func moveFocus(_ next: (WhitePicker.Place) -> WhitePicker.Place) {
        // The first key only shows where the focus is.
        if showsFocus { focus = next(focus) }
        showsFocus = true
        focusPatch()
    }

    func chooseFocused() {
        guard showsFocus else { return moveFocus { $0 } }
        guard !isMoving else { return choosesAtRest = true }
        pick(focus)
    }

    private func focusPatch() {
        // VoiceOver follows the first responder.
        if let patch = patches.first(where: { $0.place == focus }) { window?.makeFirstResponder(patch) }
        placeRing()
    }

    private func placeRing() {
        guard let patch = patches.first(where: { $0.place == focus }), !isMoving, showsFocus else {
            ring.isHidden = true
            return
        }
        let gap = patch.frame.width * 0.06
        ring.frame = patch.frame.insetBy(dx: -gap, dy: -gap)
        ring.layer?.borderWidth = 3
        ring.layer?.borderColor = NSColor(white: 0.5, alpha: 1).cgColor
        ring.isHidden = false
    }
}

/// One patch: a button that shows nothing but its colour.
private final class PatchView: PlainView {
    let place: WhitePicker.Place
    var choose: () -> Void = {}

    init(_ place: WhitePicker.Place, _ color: NSColor) {
        self.place = place
        super.init(color)
        focusRingType = .none
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(Self.label(of: place))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    /// It may move away from under the pointer before the button is let go.
    private var isTakenMoving = false

    override func mouseDown(with event: NSEvent) {
        isTakenMoving = (superview as? WhitePatchesView)?.isMoving == true
    }

    override func mouseUp(with event: NSEvent) {
        // The second half of a double click was not meant for the next round.
        if isTakenMoving && event.clickCount > 1 { return }
        if isTakenMoving || bounds.contains(convert(event.locationInWindow, from: nil)) { choose() }
    }

    override func accessibilityPerformPress() -> Bool {
        choose()
        return true
    }

    private static func label(of place: WhitePicker.Place) -> String {
        switch (place.column, place.row) {
        case (-1, -1): tr("Warmer, greener")
        case (0, -1): tr("Greener")
        case (1, -1): tr("Cooler, greener")
        case (-1, 0): tr("Warmer")
        case (1, 0): tr("Cooler")
        case (-1, 1): tr("Warmer, pinker")
        case (0, 1): tr("Pinker")
        case (1, 1): tr("Cooler, pinker")
        default: tr("Closest so far")
        }
    }
}
