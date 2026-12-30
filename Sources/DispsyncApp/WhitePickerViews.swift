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
    private var reveal: DispatchWorkItem?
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

    func show(_ picker: WhitePicker, preview: TintPreview, colorSpace: NSColorSpace, pause: Bool) {
        let new = picker.patches
        let tints = picker.stage == .result ? [picker.best] : new.map(\.tint)
        let colours = preview.colours(tints, asBrightAs: picker.best, grey: WhitePicker.grey)
            .map { NSColor.plain($0.red, $0.green, $0.blue, in: colorSpace) }
        let dark = NSColor.plain(Self.surround, Self.surround, Self.surround, in: colorSpace)
        color = picker.stage == .result ? colours[0] : dark

        if new.map(\.place) == patches.map(\.place), !pause {
            // Only the colours have changed.
            for (patch, colour) in zip(patches, colours) { patch.color = colour }
            return
        }
        patches.forEach { $0.removeFromSuperview() }
        patches = zip(new, colours).map { patch, colour in
            let view = PatchView(patch.place, colour)
            view.choose = { [weak self] in
                self?.showsFocus = false
                self?.choose(patch.place)
            }
            view.isHidden = pause
            addSubview(view)
            return view
        }
        focus = .centre
        ring.isHidden = true
        needsLayout = true
        reveal?.cancel()
        reveal = nil
        guard pause, !new.isEmpty else { return focusPatch() }
        let reveal = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.reveal = nil
            patches.forEach { $0.isHidden = false }
            focusPatch()
        }
        self.reveal = reveal
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: reveal)
    }

    func say(_ text: String) {
        guard caption.stringValue != text else { return }
        caption.stringValue = text
        caption.isHidden = false
        needsLayout = true
    }

    override func layout() {
        super.layout()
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
        guard reveal == nil else { return }
        // The first key only shows where the focus is.
        if showsFocus { focus = next(focus) }
        showsFocus = true
        focusPatch()
    }

    func chooseFocused() {
        guard reveal == nil else { return }
        guard showsFocus else { return moveFocus { $0 } }
        choose(focus)
    }

    private func focusPatch() {
        // VoiceOver follows the first responder.
        if let patch = patches.first(where: { $0.place == focus }) { window?.makeFirstResponder(patch) }
        placeRing()
    }

    private func placeRing() {
        guard let patch = patches.first(where: { $0.place == focus }), !patch.isHidden, showsFocus else {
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
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { choose() }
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
