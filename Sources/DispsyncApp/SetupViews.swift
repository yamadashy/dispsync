import AppKit
import NitsCore

/// The look of the guided setup: near-black, with the icon's gold as the only accent. While colours or
/// brightness are compared there is nothing but greys.
enum SetupLook {
    static let background = NSColor(white: 0.045, alpha: 1)
    static let gold = NSColor(srgbRed: 0xd9 / 255, green: 0xb3 / 255, blue: 0x6c / 255, alpha: 1)
    static let fade = 0.3

    static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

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

/// Where the monitor's brightness is between its ends. Only shows it: the arrows move it.
private final class SetupLevelView: NSView {
    var percent: Double? {
        didSet {
            needsDisplay = true
            if percent != oldValue { NSAccessibility.post(element: self, notification: .valueChanged) }
        }
    }
    private let nudge: (Int) -> Void

    init(label: String, nudge: @escaping (Int) -> Void) {
        self.nudge = nudge
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let thickness = bounds.height * 0.28
        let track = NSRect(x: 0, y: bounds.midY - thickness / 2, width: bounds.width, height: thickness)
        NSColor(white: 0.72, alpha: 1).setFill()
        NSBezierPath(roundedRect: track, xRadius: thickness / 2, yRadius: thickness / 2).fill()
        guard let percent else { return }
        let knob = NSRect(
            x: (bounds.width - bounds.height) * percent / 100, y: 0, width: bounds.height, height: bounds.height)
        NSColor(white: 0.42, alpha: 1).setFill()
        NSBezierPath(ovalIn: knob).fill()
    }

    override func accessibilityValue() -> Any? { percent.map { tr("\(Int($0.rounded()))%") } }

    override func accessibilityPerformIncrement() -> Bool {
        nudge(1)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        nudge(-1)
        return true
    }
}

/// How far along the setup is. Without colour, so that it can be next to the greys too.
private final class SetupDots: NSView {
    private let current: Int
    private let isGrey: Bool
    private let scale: CGFloat

    init(_ step: GuidedSetup.Step, isGrey: Bool, scale: CGFloat) {
        (current, self.isGrey, self.scale) = (step.rawValue, isGrey, scale)
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(tr("Step \(step.rawValue + 1) of \(GuidedSetup.Step.allCases.count)"))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: CGFloat(GuidedSetup.Step.allCases.count * 18 + 6) * scale, height: 8 * scale)
    }

    override func draw(_ dirtyRect: NSRect) {
        var x: CGFloat = 0
        for index in GuidedSetup.Step.allCases.indices {
            let width = (index == current ? 24 : 8) * scale
            let colour = switch (index == current, isGrey) {
            case (true, true): NSColor(white: 0.42, alpha: 1)
            case (false, true): NSColor(white: 0.7, alpha: 1)
            case (true, false): SetupLook.gold
            case (false, false): NSColor(white: 0.32, alpha: 1)
            }
            colour.setFill()
            NSBezierPath(
                roundedRect: NSRect(x: x, y: 0, width: width, height: 8 * scale), xRadius: 4 * scale, yRadius: 4 * scale).fill()
            x += width + 10 * scale
        }
    }
}

/// What the views can ask for.
struct SetupActions {
    var next: () -> Void = {}
    var back: () -> Void = {}
    var leave: () -> Void = {}
    var nudge: (Int) -> Void = { _ in }
}

/// One screen of one step, except the monitor's in the colour step, which is the picker's own.
final class SetupScreenView: PlainView {
    /// In the order of the Tab key.
    private(set) var buttons: [SetupButton] = []
    /// What VoiceOver says when the step begins.
    private(set) var announcement: String?
    private let isGrey: Bool
    private let scale: CGFloat
    private var level: SetupLevelView?
    private var progress: NSTextField?
    private var waiting: [SetupButton] = []

    /// The built-in display's side.
    init(builtInFor step: GuidedSetup.Step, monitorName: String, size: NSSize, actions: SetupActions) {
        isGrey = step != .welcome
        scale = SetupLook.scale(for: size)
        super.init(SetupLook.background)
        frame.size = size
        let dots = SetupDots(step, isGrey: isGrey, scale: scale)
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
        announcement = text
        let back = SetupButton(tr("Back"), .quietGrey, scale: 1.2 * scale, press: actions.back)
        let cancel = SetupButton(tr("Cancel"), .quietGrey, scale: 1.2 * scale, press: actions.leave)
        buttons = [back, cancel]
        // The picker counts its own rounds, and two kinds of progress would be one too many.
        let count = label("", 21, white: 0.36)
        progress = step == .white ? count : nil
        let row = NSStackView(views: [back, cancel])
        row.spacing = 12 * scale
        place(stack([label(text, 36, .semibold, white: 0.3), step == .white ? count : dots, row], spacing: 22), atBottom: true)
    }

    /// The monitor's side.
    init(monitorFor step: GuidedSetup.Step, monitorName: String, size: NSSize, actions: SetupActions) {
        isGrey = step != .welcome
        scale = SetupLook.scale(for: size)
        super.init(SetupLook.background)
        frame.size = size
        guard isGrey else {
            let mark = NSImageView()
            let image = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
            image?.size = NSSize(width: 190 * scale, height: 190 * scale)
            image?.isTemplate = true
            mark.image = image
            mark.contentTintColor = SetupLook.gold
            mark.setAccessibilityElement(false)
            place(stack([mark, label(monitorName, 28, .medium, white: 0.66)], spacing: 30), atBottom: false)
            return
        }
        let darker = SetupButton("←", .outlined, scale: 1.5 * scale) { actions.nudge(-1) }
        let brighter = SetupButton("→", .outlined, scale: 1.5 * scale) { actions.nudge(1) }
        for (button, name) in [(darker, tr("Darker")), (brighter, tr("Brighter"))] {
            button.isContinuous = true
            button.setPeriodicDelay(0.4, interval: 0.06)
            button.setAccessibilityLabel(name)
        }
        let level = SetupLevelView(label: tr("\(monitorName) brightness"), nudge: actions.nudge)
        self.level = level
        level.widthAnchor.constraint(equalToConstant: 340 * scale).isActive = true
        level.heightAnchor.constraint(equalToConstant: 22 * scale).isActive = true
        let next = SetupButton(tr("Next"), .grey, scale: 1.3 * scale, press: actions.next)
        buttons = [darker, brighter, next]
        waiting = buttons
        let row = NSStackView(views: [darker, level, brighter])
        row.spacing = 18 * scale
        place(stack([row, next], spacing: 26), atBottom: true)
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
        level?.percent = setup.percent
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
        let content = NSStackView(views: [row])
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
            content.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: turnsSyncOn ? -14 : -12),
        ])
        frame.size = fittingSize
    }

    required init?(coder: NSCoder) { fatalError() }

    func release() { hold.release() }
}
