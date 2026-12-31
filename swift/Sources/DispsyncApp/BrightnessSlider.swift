import AppKit
import SwiftUI

/// A capsule from 0 to `max` in whole steps, like the ones in Control Center. SwiftUI's own slider
/// cannot tell the arrow keys' step without drawing a tick mark for each.
struct BrightnessSlider: NSViewRepresentable {
    let value: Double
    let max: Double
    let label: String
    let valueText: String
    let changed: (Double) -> Void
    /// After a drag, a key press or a VoiceOver adjustment.
    let released: () -> Void

    func makeNSView(context: Context) -> Control {
        let slider = Control()
        slider.isContinuous = true
        slider.target = slider
        slider.action = #selector(Control.moved)
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return slider
    }

    func updateNSView(_ slider: Control, context: Context) {
        slider.changed = changed
        slider.released = released
        slider.maxValue = max
        // A drag is never moved from outside.
        if !slider.isDragging { slider.doubleValue = value }
        // VoiceOver reads the cell, not the view.
        slider.cell?.setAccessibilityLabel(label)
        slider.cell?.setAccessibilityValueDescription(valueText)
    }

    /// The cell draws the capsule, and is what VoiceOver adjusts.
    private final class Cell: NSSliderCell {
        private var slider: Control? { controlView as? Control }

        override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
            guard let slider else { return }
            let isDark = controlView.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let isHighContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            let bounds = slider.bounds
            let radius = bounds.height / 2

            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).addClip()
            (isHighContrast && !isDark ? NSColor.secondaryLabelColor : .quaternaryLabelColor).setFill()
            bounds.fill()
            // Ends in a round cap, so that at 0 there is still a circle around the sun.
            let fill = NSRect(x: 0, y: 0, width: slider.capRect.maxX, height: bounds.height)
            let shadow = NSShadow()
            shadow.shadowColor = .black.withAlphaComponent(0.3)
            shadow.shadowBlurRadius = 3
            shadow.set()
            NSColor(white: isDark && !isHighContrast ? 0.92 : 1, alpha: 1).setFill()
            NSBezierPath(roundedRect: fill, xRadius: radius, yRadius: radius).fill()
            NSGraphicsContext.restoreGraphicsState()

            // Without it, a full white capsule would be lost on a light panel.
            (isHighContrast ? NSColor.labelColor : .separatorColor).setStroke()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
                .stroke()

            // Always on the light fill, so its colour does not depend on the appearance.
            let colour = NSColor(white: isHighContrast ? 0 : 0.42, alpha: 1)
            let style = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
                .applying(NSImage.SymbolConfiguration(paletteColors: [colour]))
            if let sun = NSImage(systemSymbolName: "sun.max", accessibilityDescription: nil)?.withSymbolConfiguration(style) {
                sun.draw(in: NSRect(
                    x: radius - sun.size.width / 2, y: radius - sun.size.height / 2,
                    width: sun.size.width, height: sun.size.height))
            }
        }

        override func drawFocusRingMask(withFrame cellFrame: NSRect, in controlView: NSView) {
            let radius = controlView.bounds.height / 2
            NSBezierPath(roundedRect: controlView.bounds, xRadius: radius, yRadius: radius).fill()
        }

        override func focusRingMaskBounds(forFrame cellFrame: NSRect, in controlView: NSView) -> NSRect {
            controlView.bounds
        }

        override func accessibilityPerformIncrement() -> Bool {
            guard let slider else { return false }
            slider.move(by: slider.step)
            return true
        }

        override func accessibilityPerformDecrement() -> Bool {
            guard let slider else { return false }
            slider.move(by: -slider.step)
            return true
        }
    }

    final class Control: NSSlider {
        override class var cellClass: AnyClass? {
            get { Cell.self }
            set {}
        }

        var changed: (Double) -> Void = { _ in }
        var released: () -> Void = {}
        private(set) var isDragging = false

        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 22) }
        /// The capsule fills the whole view, without the room a standard slider keeps around its bar.
        override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
        /// The white has to stay white on the panel's material.
        override var allowsVibrancy: Bool { false }

        /// The round end of the fill, which is what a drag moves.
        fileprivate var capRect: NSRect {
            let share = maxValue > minValue ? (doubleValue - minValue) / (maxValue - minValue) : 0
            return NSRect(x: share * (bounds.width - bounds.height), y: 0, width: bounds.height, height: bounds.height)
        }

        /// One DDC/CI unit, or about 1% for a monitor with a finer scale.
        fileprivate var step: Double { Swift.max(1, (maxValue / 100).rounded()) }

        /// Takes the keys once clicked, also without the system's keyboard navigation.
        override var acceptsFirstResponder: Bool { true }

        @objc func moved() {
            doubleValue = doubleValue.rounded()
            changed(doubleValue)
            if !isDragging { released() }
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            let start = convert(event.locationInWindow, from: nil).x
            let cap = capRect
            // Taken by its end, the fill does not jump. Anywhere else, it goes to the pointer.
            let grip = cap.minX...cap.maxX ~= start ? start - cap.midX : 0
            isDragging = true
            drag(to: start - grip)
            window?.trackEvents(
                matching: [.leftMouseDragged, .leftMouseUp], timeout: NSEvent.foreverDuration, mode: .eventTracking
            ) { event, stop in
                guard let event else { return }
                self.drag(to: self.convert(event.locationInWindow, from: nil).x - grip)
                if event.type == .leftMouseUp { stop.pointee = true }
            }
            isDragging = false
            released()
        }

        private func drag(to x: Double) {
            let share = (x - bounds.height / 2) / Swift.max(1, bounds.width - bounds.height)
            let new = (minValue + Swift.min(Swift.max(share, 0), 1) * (maxValue - minValue)).rounded()
            guard new != doubleValue else { return }
            doubleValue = new
            changed(new)
        }

        override func keyDown(with event: NSEvent) {
            switch event.specialKey {
            case .leftArrow, .downArrow: move(by: -step)
            case .rightArrow, .upArrow: move(by: step)
            default: super.keyDown(with: event)
            }
        }

        fileprivate func move(by amount: Double) {
            let new = Swift.min(Swift.max(doubleValue + amount, minValue), maxValue)
            guard new != doubleValue else { return }
            doubleValue = new
            changed(new)
            released()
        }
    }
}
