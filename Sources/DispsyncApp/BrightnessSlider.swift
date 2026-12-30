import AppKit
import SwiftUI

/// A small slider from 0 to `max` in whole steps. SwiftUI's own cannot tell the arrow keys'
/// step without drawing a tick mark for each.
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
        slider.controlSize = .small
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

    /// The cell is what knows when a drag starts and ends, and what VoiceOver adjusts.
    private final class Cell: NSSliderCell {
        private var slider: Control? { controlView as? Control }

        override func startTracking(at startPoint: NSPoint, in controlView: NSView) -> Bool {
            slider?.isDragging = true
            return super.startTracking(at: startPoint, in: controlView)
        }

        override func stopTracking(last: NSPoint, current: NSPoint, in controlView: NSView, mouseIsUp: Bool) {
            super.stopTracking(last: last, current: current, in: controlView, mouseIsUp: mouseIsUp)
            slider?.isDragging = false
            slider?.released()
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
        fileprivate(set) var isDragging = false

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
            super.mouseDown(with: event)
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
