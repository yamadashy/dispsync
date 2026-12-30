import AppKit
import NitsCore

/// The setup's few animations. They only move or fade layers for a moment. The layers themselves have their
/// final state from the start, so nothing has to wait and no blended color can be left.
extension CALayer {
    private func add(_ animation: CAAnimation, _ duration: Double, stays: Bool, key: String) {
        animation.duration = duration
        animation.isRemovedOnCompletion = !stays
        animation.fillMode = stays ? .both : .backwards
        add(animation, forKey: key)
    }

    /// `stays` is for a view that is about to be removed.
    func fade(from: Double, to: Double, _ duration: Double, delay: Double = 0, stays: Bool = false) {
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue) = (from, to)
        if delay > 0 { fade.beginTime = convertTime(CACurrentMediaTime(), from: nil) + delay }
        add(fade, duration, stays: stays, key: "fade")
    }

    /// What makes the layer, whose frame is `frame`, look as if it had the frame `shown`.
    private func transform(from frame: CGRect, to shown: CGRect) -> CATransform3D {
        func anchor(_ rect: CGRect) -> CGPoint {
            CGPoint(x: rect.minX + anchorPoint.x * rect.width, y: rect.minY + anchorPoint.y * rect.height)
        }
        let (old, new) = (anchor(frame), anchor(shown))
        return CATransform3DConcat(
            CATransform3DMakeScale(shown.width / max(frame.width, 1), shown.height / max(frame.height, 1), 1),
            CATransform3DMakeTranslation(new.x - old.x, new.y - old.y, 0))
    }

    /// From its own frame to another.
    func move(from: CGRect, to: CGRect, _ duration: Double, stays: Bool = false) {
        let move = CABasicAnimation(keyPath: "transform")
        move.fromValue = CATransform3DIdentity
        move.toValue = transform(from: from, to: to)
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        add(move, duration, stays: stays, key: "move")
    }

    /// In small steps, so that it is where `PatchMotion` says at every moment.
    func play(_ motion: PatchMotion, from start: CFTimeInterval) {
        let steps = 40
        let times = (0...steps).map { Double($0) / Double(steps) * motion.length }
        let end = motion.frame(at: motion.length)
        let move = CAKeyframeAnimation(keyPath: "transform")
        move.values = times.map { transform(from: end, to: motion.frame(at: $0)) }
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = times.map(motion.opacity)
        for (animation, key) in [(move, "move"), (fade, "fade")] {
            animation.beginTime = convertTime(start, from: nil)
            add(animation, motion.length, stays: false, key: key)
        }
    }

    /// From a little below, for one of several in a row.
    func rise(by distance: CGFloat, after delay: Double) {
        let rise = CABasicAnimation(keyPath: "transform.translation.y")
        (rise.fromValue, rise.toValue) = (-distance, 0)
        rise.timingFunction = CAMediaTimingFunction(name: .easeOut)
        rise.beginTime = convertTime(CACurrentMediaTime(), from: nil) + delay
        add(rise, 0.3, stays: false, key: "rise")
        fade(from: 0, to: 1, 0.3, delay: delay)
    }
}

/// The app's mark, drawn as a line once when it first comes on screen.
final class SetupMarkView: NSView {
    private var wasDrawn = false

    init(_ mark: NSImageView) {
        super.init(frame: .zero)
        wantsLayer = true
        mark.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mark)
        NSLayoutConstraint.activate([
            mark.leadingAnchor.constraint(equalTo: leadingAnchor), mark.trailingAnchor.constraint(equalTo: trailingAnchor),
            mark.topAnchor.constraint(equalTo: topAnchor), mark.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        guard !wasDrawn, window != nil, bounds.width > 0 else { return }
        wasDrawn = true
        if !SetupLook.reducesMotion { drawOnce() }
    }

    /// The real picture is there from the start. A mask uncovers it along its lines and is then taken away,
    /// so these only have to follow Resources/icon/MenuBarIcon.svg roughly.
    private func drawOnce() {
        guard let layer else { return }
        /// In the units of the SVG, 18 x 18 with y downwards.
        func side(_ path: CGMutablePath, _ turn: CGAffineTransform) {
            path.move(to: CGPoint(x: 2.3, y: 4.25), transform: turn)
            path.addLine(to: CGPoint(x: 2.3, y: 4.1), transform: turn)
            path.addQuadCurve(to: CGPoint(x: 4.5, y: 1.9), control: CGPoint(x: 2.3, y: 1.9), transform: turn)
            path.addLine(to: CGPoint(x: 13.5, y: 1.9), transform: turn)
            path.addQuadCurve(to: CGPoint(x: 15.7, y: 4.1), control: CGPoint(x: 15.7, y: 1.9), transform: turn)
            path.addLine(to: CGPoint(x: 15.7, y: 8.7), transform: turn)
        }
        let (top, bottom, stand) = (CGMutablePath(), CGMutablePath(), CGMutablePath())
        side(top, .identity)
        // The other half is the same, turned around the middle of the screen.
        side(bottom, CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 18, ty: 14.8))
        stand.addLines(between: [CGPoint(x: 9, y: 13.6), CGPoint(x: 9, y: 16.1)])
        stand.addLines(between: [CGPoint(x: 9, y: 16.1), CGPoint(x: 5, y: 16.1)])
        stand.addLines(between: [CGPoint(x: 9, y: 16.1), CGPoint(x: 13, y: 16.1)])

        let unit = min(bounds.width, bounds.height) / 18
        var place = CGAffineTransform(
            a: unit, b: 0, c: 0, d: -unit, tx: bounds.midX - 9 * unit, ty: bounds.midY + 9 * unit)
        let mask = CALayer()
        mask.frame = bounds
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        for (path, delay, duration) in [(top, 0.2, 0.8), (bottom, 0.2, 0.8), (stand, 0.9, 0.3)] {
            let line = CAShapeLayer()
            line.path = path.copy(using: &place)
            (line.fillColor, line.strokeColor) = (nil, .black)
            line.lineWidth = 4 * unit
            line.lineCap = .square  // The real line has round ends, which reach a little further.
            let draw = CABasicAnimation(keyPath: "strokeEnd")
            (draw.fromValue, draw.toValue) = (0, 1)
            (draw.beginTime, draw.duration) = (now + delay, duration)
            draw.fillMode = .backwards
            draw.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            line.add(draw, forKey: "draw")
            mask.addSublayer(line)
        }
        layer.mask = mask
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { [weak layer] in layer?.mask = nil }
    }
}
