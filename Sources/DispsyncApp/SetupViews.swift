import AppKit
import NitsCore

/// The look of the guided setup: near-black, with the icon's gold as the only accent. While colours or
/// brightness are compared there is nothing but greys.
enum SetupLook {
    static let background = NSColor(white: 0.045, alpha: 1)
    static let gold = NSColor(srgbRed: 0xd9 / 255, green: 0xb3 / 255, blue: 0x6c / 255, alpha: 1)
    static let fade = 0.3

    /// For the pictures in docs, which show everything at rest.
    static var isStill = false
    static var reducesMotion: Bool { isStill || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Texts grow with the screen. They are made for a MacBook's 982 points of height.
    static func scale(for size: NSSize) -> CGFloat { min(max(min(size.height / 982, size.width / 1512), 0.75), 2) }

    static func announce(_ text: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}

/// A button in one of the setup's few styles. Takes the focus whatever the system's keyboard setting.
class SetupButton: NSButton {
    enum Style {
        /// The step's main button on the dark background.
        case gold
        /// Only text, on the dark background.
        case quiet
        /// The same two between greys, and one with an outline.
        case grey, quietGrey, outlined
    }

    private let style: Style
    private let scale: CGFloat
    private let press: () -> Void

    init(_ title: String, _ style: Style, scale: CGFloat = 1, press: @escaping () -> Void) {
        (self.style, self.scale, self.press) = (style, scale, press)
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        focusRingType = .none  // The system's is blue. This one draws its own.
        target = self
        action = #selector(pressed)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func pressed() { press() }

    override var acceptsFirstResponder: Bool { isEnabled }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var isMain: Bool { style == .gold || style == .grey }

    private var text: NSAttributedString {
        let colour = switch style {
        case .gold: NSColor(white: 0.08, alpha: 1)
        case .quiet: NSColor(white: 0.72, alpha: 1)
        case .grey: NSColor(white: 0.26, alpha: 1)
        case .quietGrey, .outlined: NSColor(white: 0.36, alpha: 1)
        }
        return NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: (isMain ? 17 : 15) * scale, weight: isMain ? .semibold : .regular),
            .foregroundColor: isEnabled ? colour : colour.withAlphaComponent(0.4),
        ])
    }

    override var intrinsicContentSize: NSSize {
        let size = text.size()
        let sides = (isMain ? 28 : 14) * scale
        return NSSize(width: ceil(size.width) + 2 * sides, height: ceil((isMain ? 44 : 34) * scale))
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = bounds.insetBy(dx: 2.5, dy: 2.5)
        let path = NSBezierPath(roundedRect: shape, xRadius: shape.height / 2, yRadius: shape.height / 2)
        switch style {
        case .gold: SetupLook.gold.withAlphaComponent(isHighlighted ? 0.8 : 1).setFill()
        case .grey: NSColor(white: isHighlighted ? 0.68 : 0.75, alpha: 1).setFill()
        case .quiet: NSColor(white: 1, alpha: isHighlighted ? 0.16 : 0).setFill()
        case .quietGrey, .outlined: NSColor(white: 0, alpha: isHighlighted ? 0.1 : 0).setFill()
        }
        path.fill()
        if style == .outlined {
            path.lineWidth = 1.5
            NSColor(white: 0.36, alpha: isEnabled ? 0.7 : 0.3).setStroke()
            path.stroke()
        }
        let text = text
        let size = text.size()
        text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
        if window?.firstResponder === self, window?.isKeyWindow == true, showsFocus {
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
            ring.lineWidth = 2
            NSColor(white: style == .gold || style == .quiet ? 0.85 : 0.4, alpha: 1).setStroke()
            ring.stroke()
        }
    }

    /// Set once the owner moves the focus with Tab.
    var showsFocus = false { didSet { needsDisplay = true } }

    override func becomeFirstResponder() -> Bool {
        needsDisplay = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        showsFocus = false
        return super.resignFirstResponder()
    }
}

/// Acts for as long as it is held, with the mouse or the space bar. VoiceOver cannot hold, so there it switches.
final class SetupHoldButton: SetupButton {
    private let held: (Bool) -> Void
    private var isHeld = false

    init(_ title: String, scale: CGFloat = 1, held: @escaping (Bool) -> Void) {
        self.held = held
        super.init(title, .quiet, scale: scale) {}
    }

    required init?(coder: NSCoder) { fatalError() }

    private func hold(_ on: Bool) {
        guard on != isHeld else { return }
        isHeld = on
        highlight(on)
        held(on)
    }

    override func mouseDown(with event: NSEvent) {
        hold(true)
        // Tracked here, so that the release is seen wherever the pointer is then.
        window?.trackEvents(matching: [.leftMouseUp], timeout: NSEvent.foreverDuration, mode: .eventTracking) { _, stop in
            stop.pointee = true
        }
        hold(false)
    }

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " { hold(true) } else { super.keyDown(with: event) }
    }

    override func keyUp(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " { hold(false) } else { super.keyUp(with: event) }
    }

    override func resignFirstResponder() -> Bool {
        hold(false)
        return super.resignFirstResponder()
    }

    /// The key may be let go while another window has the keys.
    func release() { hold(false) }

    override func accessibilityPerformPress() -> Bool {
        hold(!isHeld)
        SetupLook.announce(isHeld ? tr("Showing the picture from before") : tr("Showing the new picture"))
        return true
    }
}

/// Where the monitor's brightness is between its ends. Dragged by its knob, or clicked anywhere.
/// The arrow keys come from the window, whatever has the focus.
private final class SetupLevelView: NSView {
    var percent: Double? {
        didSet {
            guard percent != oldValue else { return }
            needsDisplay = true
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }
    var isEnabled = false {
        didSet {
            guard isEnabled != oldValue else { return }
            needsDisplay = true
            setAccessibilityEnabled(isEnabled)
        }
    }
    private let actions: SetupActions

    init(label: String, actions: SetupActions) {
        self.actions = actions
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(label)
        setAccessibilityEnabled(false)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var knob: NSRect? {
        percent.map {
            NSRect(x: (bounds.width - bounds.height) * $0 / 100, y: 0, width: bounds.height, height: bounds.height)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let thickness = bounds.height * 0.28
        let track = NSRect(x: 0, y: bounds.midY - thickness / 2, width: bounds.width, height: thickness)
        NSColor(white: 0.72, alpha: 1).setFill()
        NSBezierPath(roundedRect: track, xRadius: thickness / 2, yRadius: thickness / 2).fill()
        guard let knob else { return }
        NSColor(white: isEnabled ? 0.42 : 0.64, alpha: 1).setFill()
        NSBezierPath(ovalIn: knob).fill()
    }

    // MARK: Mouse

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled, let knob else { return }
        let start = convert(event.locationInWindow, from: nil).x
        // Taken by the knob, it does not jump. Anywhere else, the knob goes to the pointer.
        let grip = knob.minX...knob.maxX ~= start ? start - knob.midX : 0
        if grip == 0 { drag(to: start) }
        window?.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp], timeout: NSEvent.foreverDuration, mode: .eventTracking
        ) { [weak self] event, stop in
            guard let event else { return }
            guard let self, window != nil else { return stop.pointee = true }
            if event.type == .leftMouseUp {
                stop.pointee = true
            } else {
                drag(to: convert(event.locationInWindow, from: nil).x - grip)
            }
        }
    }

    private func drag(to x: CGFloat) {
        guard isEnabled else { return }  // The screens may be prepared again meanwhile.
        let share = (x - bounds.height / 2) / max(1, bounds.width - bounds.height)
        actions.move(min(max(share, 0), 1) * 100)
    }

    // MARK: VoiceOver

    override func accessibilityValue() -> Any? { percent.map { NSNumber(value: $0.rounded()) } }
    override func accessibilityMinValue() -> Any? { NSNumber(value: 0) }
    override func accessibilityMaxValue() -> Any? { NSNumber(value: 100) }
    override func accessibilityValueDescription() -> String? { percent.map { tr("\(Int($0.rounded()))%") } }

    override func setAccessibilityValue(_ value: Any?) {
        if isEnabled, let value = value as? NSNumber { actions.move(value.doubleValue) }
    }

    override func accessibilityPerformIncrement() -> Bool {
        actions.nudge(1)
        return isEnabled
    }

    override func accessibilityPerformDecrement() -> Bool {
        actions.nudge(-1)
        return isEnabled
    }
}

extension WhitePatchesView {
    /// What to do on the monitor, and in which round.
    func say(_ picker: WhitePicker) {
        guard case .round(let round) = picker.stage else { return }
        say(tr("Click the color closest to your MacBook’s screen") + "   "
            + tr("\(round + 1) / \(WhitePicker.steps.count)"))
    }
}

/// How far along the setup is. Without colour, so that it can be next to the greys too.
private final class SetupDots: NSView {
    private let current: Int
    private let colours: (current: NSColor, other: NSColor)
    private let scale: CGFloat

    init(_ step: GuidedSetup.Step, scale: CGFloat) {
        (current, self.scale) = (step.part, scale)
        colours = switch step {
        case .welcome, .done: (SetupLook.gold, NSColor(white: 0.32, alpha: 1))
        case .check: (NSColor(white: 0.66, alpha: 1), NSColor(white: 0.32, alpha: 1))
        case .white, .bright, .dark: (NSColor(white: 0.42, alpha: 1), NSColor(white: 0.7, alpha: 1))
        }
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(tr("Step \(step.part + 1) of \(GuidedSetup.Step.parts)"))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: CGFloat(GuidedSetup.Step.parts * 18 + 6) * scale, height: 8 * scale)
    }

    override func draw(_ dirtyRect: NSRect) {
        var x: CGFloat = 0
        for index in 0..<GuidedSetup.Step.parts {
            let width = (index == current ? 24 : 8) * scale
            (index == current ? colours.current : colours.other).setFill()
            NSBezierPath(
                roundedRect: NSRect(x: x, y: 0, width: width, height: 8 * scale), xRadius: 4 * scale, yRadius: 4 * scale).fill()
            x += width + 10 * scale
        }
    }
}

/// Six ordinary colors in a row: the same on both screens.
///
/// Unlike the picker's patches, which are the screen's own values, these are color-managed sRGB. The picker
/// compares two whites, so nothing may convert them. Here the question is what comes of it for the owner's
/// windows and photos, and those go through each screen's profile, and then through the tint in the gamma table.
final class SetupSwatches: NSView {
    /// Muted, well inside sRGB, so that both screens can show them.
    private static let colours: [(name: String, colour: Int)] = [
        ("Paper", 0xf3f1ea), ("Light skin", 0xe9c4a6), ("Dark skin", 0xa8714e),
        ("Wood", 0xc9a66b), ("Sky", 0x8fb6cf), ("Leaf", 0x8a9c6c),
    ]
    private let swatches: [NSView]
    private var hasRisen = false

    init() {
        swatches = Self.colours.map { name, colour in
            func part(_ shift: Int) -> CGFloat { CGFloat(colour >> shift & 0xff) / 255 }
            let view = PlainView(NSColor(srgbRed: part(16), green: part(8), blue: part(0), alpha: 1))
            view.setAccessibilityElement(true)
            view.setAccessibilityRole(.image)
            view.setAccessibilityLabel(tr(String.LocalizationValue(name)))
            return view
        }
        super.init(frame: .zero)
        swatches.forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let gap = bounds.width * 0.014
        let width = (bounds.width - gap * CGFloat(swatches.count - 1)) / CGFloat(swatches.count)
        for (index, swatch) in swatches.enumerated() {
            swatch.frame = NSRect(x: CGFloat(index) * (width + gap), y: 0, width: width, height: bounds.height)
        }
        guard !hasRisen, window != nil, bounds.width > 0 else { return }
        hasRisen = true
        guard !SetupLook.reducesMotion else { return }
        for (index, swatch) in swatches.enumerated() {
            swatch.layer?.rise(by: bounds.height * 0.08, after: Double(index) * 0.06)
        }
    }
}

/// What the views can ask for.
struct SetupActions {
    var next: () -> Void = {}
    var back: () -> Void = {}
    var leave: () -> Void = {}
    /// The color once more, from the first round.
    var again: () -> Void = {}
    var nudge: (Int) -> Void = { _ in }
    /// Sets the monitor's brightness in percent.
    var move: (Double) -> Void = { _ in }
}

/// One screen of one step, except the monitor's in the colour step, which is the picker's own.
final class SetupScreenView: PlainView {
    /// In the order of the Tab key.
    private(set) var buttons: [SetupButton] = []
    /// What VoiceOver says when the step begins.
    private(set) var announcement: String?
    /// Of the brightness steps and of the reference beside the patches. The others are near-black.
    let isGrey: Bool
    private let scale: CGFloat
    private var level: SetupLevelView?
    private var progress: NSTextField?
    /// In the brightness steps, and what it says once there is something to compare.
    private var instruction: (label: NSTextField, text: String)?
    private var waiting: [SetupButton] = []

    /// The built-in display's side.
    init(builtInFor step: GuidedSetup.Step, monitorName: String, size: NSSize, actions: SetupActions) {
        isGrey = step != .welcome && step != .check
        scale = SetupLook.scale(for: size)
        super.init(SetupLook.background)
        frame.size = size
        let dots = SetupDots(step, scale: scale)
        if step == .check {
            let line = tr("\(monitorName) shows the same six colors.")
            let back = SetupButton(tr("Back"), .quiet, scale: 1.2 * scale, press: actions.back)
            let cancel = SetupButton(tr("Cancel"), .quiet, scale: 1.2 * scale, press: actions.leave)
            buttons = [back, cancel]
            announcement = "\(tr("Do they look the same?")) \(line)"
            let row = NSStackView(views: [back, cancel])
            row.spacing = 12 * scale
            placeSwatches()
            place(stack([label(line, 27, white: 0.66), dots, row], spacing: 22), atBottom: true)
            return
        }
        guard isGrey else {
            let title = label(tr("Let’s match your displays"), 56, .bold, white: 0.95)
            let body = label(
                [tr("It takes about a minute. Keep the room lit as usual."),
                 tr("Your Mac’s screen will brighten and dim during setup.")].joined(separator: "\n"),
                27, white: 0.66)
            let start = SetupButton(tr("Start"), .gold, scale: 1.4 * scale, press: actions.next)
            let later = SetupButton(tr("Later"), .quiet, scale: 1.4 * scale, press: actions.leave)
            buttons = [start, later]
            announcement = "\(title.stringValue) \(body.stringValue)"
            let stack = stack([title, body, start, later], spacing: 14)
            stack.setCustomSpacing(26 * scale, after: title)
            stack.setCustomSpacing(48 * scale, after: body)
            place(stack, atBottom: false)
            place(dots, atBottom: true)
            return
        }
        let text = step == .white
            ? tr("On \(monitorName), choose the color closest to this one.")
            : tr("Adjust \(monitorName) until it is as bright as this screen.")
        let heading = label(text, 36, .semibold, white: 0.3)
        if step == .white {
            announcement = text
        } else {
            instruction = (heading, text)
            heading.stringValue = ""
        }
        let back = SetupButton(tr("Back"), .quietGrey, scale: 1.2 * scale, press: actions.back)
        let cancel = SetupButton(tr("Cancel"), .quietGrey, scale: 1.2 * scale, press: actions.leave)
        buttons = [back, cancel]
        // The picker counts its own rounds, and two kinds of progress would be one too many.
        let count = label("", 21, white: 0.36)
        progress = step == .white ? count : nil
        let row = NSStackView(views: [back, cancel])
        row.spacing = 12 * scale
        place(stack([heading, step == .white ? count : dots, row], spacing: 22), atBottom: true)
    }

    /// The monitor's side.
    init(monitorFor step: GuidedSetup.Step, monitorName: String, size: NSSize, actions: SetupActions) {
        isGrey = step != .welcome && step != .check
        scale = SetupLook.scale(for: size)
        super.init(SetupLook.background)
        frame.size = size
        if step == .check {
            let again = SetupButton(tr("Choose Again"), .quiet, scale: 1.3 * scale, press: actions.again)
            // Grey, because gold beside the swatches would be one more color to compare.
            let next = SetupButton(tr("Next"), .grey, scale: 1.3 * scale, press: actions.next)
            buttons = [again, next]
            let row = NSStackView(views: [again, next])
            row.spacing = 16 * scale
            placeSwatches()
            place(stack([label(tr("Do they look the same?"), 36, .semibold, white: 0.8), row], spacing: 28), atBottom: true)
            return
        }
        guard isGrey else {
            let mark = NSImageView()
            let image = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
            image?.size = NSSize(width: 190 * scale, height: 190 * scale)
            image?.isTemplate = true
            mark.image = image
            mark.contentTintColor = SetupLook.gold
            mark.setAccessibilityElement(false)
            place(stack([SetupMarkView(mark), label(monitorName, 28, .medium, white: 0.66)], spacing: 30), atBottom: false)
            place(label(tr("Click Start on your MacBook’s screen"), 24, white: 0.56), atBottom: true)
            return
        }
        let darker = SetupButton("←", .outlined, scale: 1.5 * scale) { actions.nudge(-1) }
        let brighter = SetupButton("→", .outlined, scale: 1.5 * scale) { actions.nudge(1) }
        for (button, name) in [(darker, tr("Darker")), (brighter, tr("Brighter"))] {
            button.isContinuous = true
            button.setPeriodicDelay(0.4, interval: 0.06)
            button.setAccessibilityLabel(name)
        }
        let level = SetupLevelView(label: tr("\(monitorName) brightness"), actions: actions)
        self.level = level
        level.widthAnchor.constraint(equalToConstant: 460 * scale).isActive = true
        level.heightAnchor.constraint(equalToConstant: 34 * scale).isActive = true
        let next = SetupButton(tr("Next"), .grey, scale: 1.3 * scale, press: actions.next)
        buttons = [darker, brighter, next]
        waiting = buttons
        let row = NSStackView(views: [darker, level, brighter])
        row.spacing = 18 * scale
        let heading = label("", 26, .medium, white: 0.42)
        instruction = (heading, tr("Drag until it is as bright as your MacBook"))
        place(stack([heading, row, next], spacing: 26), atBottom: true)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The screen's own values, so that both screens are given the same grey.
    func paint(in space: NSColorSpace) {
        color = isGrey ? .plain(WhitePicker.grey, WhitePicker.grey, WhitePicker.grey, in: space) : SetupLook.background
    }

    func show(_ setup: GuidedSetup) {
        if let progress, case .round(let round) = setup.picker.stage {
            progress.stringValue = tr("\(round + 1) / \(WhitePicker.steps.count)")
        }
        if let instruction {
            let text = setup.isReady ? instruction.text : tr("Preparing the screens…")
            if instruction.label.stringValue != text {
                if window != nil, !instruction.label.stringValue.isEmpty, !SetupLook.reducesMotion {
                    let fade = CATransition()
                    fade.type = .fade
                    fade.duration = SetupLook.fade
                    instruction.label.wantsLayer = true
                    instruction.label.layer?.add(fade, forKey: "text")
                }
                instruction.label.stringValue = text
                // Once is enough, and the built-in display's says more.
                if window != nil, level == nil { SetupLook.announce(text) }
            }
        }
        level?.percent = setup.percent
        level?.isEnabled = setup.isReady
        // Until the built-in display has reached its level there is nothing to compare with.
        for button in waiting where button.isEnabled != setup.isReady { button.isEnabled = setup.isReady }
    }

    // MARK: Parts

    private func label(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular, white: CGFloat) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: size * scale, weight: weight)
        label.textColor = NSColor(white: white, alpha: 1)
        label.alignment = .center
        label.isSelectable = false
        return label
    }

    private func stack(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.spacing = spacing * scale
        return stack
    }

    private func placeSwatches() {
        let swatches = SetupSwatches()
        swatches.translatesAutoresizingMaskIntoConstraints = false
        addSubview(swatches)
        NSLayoutConstraint.activate([
            swatches.centerXAnchor.constraint(equalTo: centerXAnchor),
            swatches.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.84),
            swatches.heightAnchor.constraint(equalTo: heightAnchor, multiplier: 0.44),
            NSLayoutConstraint(
                item: swatches, attribute: .centerY, relatedBy: .equal, toItem: self, attribute: .centerY,
                multiplier: 0.84, constant: 0),
        ])
    }

    /// The greys keep their middle free, because that is where one looks to compare.
    private func place(_ view: NSView, atBottom: Bool) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.centerXAnchor.constraint(equalTo: centerXAnchor),
            view.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.86),
            atBottom
                ? view.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -56 * scale)
                : view.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
}

/// The last step: the owner's own windows are back, and this is all that is left.
final class SetupBarView: NSView {
    private(set) var buttons: [SetupButton] = []
    private let hold: SetupHoldButton

    init(turnsSyncOn: Bool, actions: SetupActions, startOver: @escaping () -> Void, showBefore: @escaping (Bool) -> Void) {
        hold = SetupHoldButton(tr("Hold to see before"), held: showBefore)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = SetupLook.background.cgColor
        layer?.cornerRadius = 20
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(white: 0.24, alpha: 1).cgColor

        let back = SetupButton(tr("Back"), .quiet, press: actions.back)
        let again = SetupButton(tr("Start Over"), .quiet, press: startOver)
        let cancel = SetupButton(tr("Cancel"), .quiet, press: actions.leave)
        let use = SetupButton(tr("Use These Settings"), .gold, scale: 0.9, press: actions.next)
        buttons = [use, hold, back, again, cancel]
        let row = NSStackView(views: [hold, back, again, cancel, use])
        row.spacing = 4
        row.setCustomSpacing(14, after: cancel)
        let heading = NSTextField(labelWithString: tr("Done. Compare your own windows on both displays."))
        heading.font = .systemFont(ofSize: 15, weight: .medium)
        heading.textColor = NSColor(white: 0.86, alpha: 1)
        let content = NSStackView(views: [heading, row])
        content.orientation = .vertical
        content.spacing = 8
        if turnsSyncOn {
            let note = NSTextField(labelWithString: tr("“Use These Settings” also turns on Sync Brightness."))
            note.font = .systemFont(ofSize: 13)
            note.textColor = NSColor(white: 0.62, alpha: 1)
            content.addArrangedSubview(note)
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            content.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: turnsSyncOn ? -14 : -12),
        ])
        frame.size = fittingSize
    }

    required init?(coder: NSCoder) { fatalError() }

    func release() { hold.release() }
}
