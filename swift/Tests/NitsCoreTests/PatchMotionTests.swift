import XCTest
@testable import NitsCore

final class PatchMotionTests: XCTestCase {
    /// Nine patches, the centre one at 4.
    private let frames = (0..<9).map { CGRect(x: ($0 % 3) * 30, y: ($0 / 3) * 30, width: 22, height: 22) }

    func testEveryMotionIsShortAndEndsExactlyInPlace() {
        for motions in [PatchMotion.appear(frames), PatchMotion.still(frames), PatchMotion.spread(from: frames[5], to: frames, centre: 4)] {
            XCTAssertLessThanOrEqual(motions.map(\.length).max()!, 0.401)
            XCTAssertEqual(motions.map { $0.frame(at: $0.length) }, frames)
            XCTAssertTrue(motions.allSatisfy { $0.opacity(at: $0.length) == 1 })
        }
    }

    func testAClickGetsThePatchThatIsSeenThere() {
        let motions = PatchMotion.spread(from: frames[5], to: frames, centre: 4)
        func patch(_ point: CGPoint, _ time: Double) -> Int? {
            PatchMotion.patch(at: point, of: motions, centre: 4, at: time)
        }
        let chosen = CGPoint(x: frames[5].midX, y: frames[5].midY)
        // The last round's patches are still leaving, and nothing of the next is there to click.
        XCTAssertNil(patch(chosen, 0.1))
        // The centre comes out of the chosen patch, on top of the others.
        XCTAssertEqual(patch(chosen, PatchMotion.leaving + 0.02), 4)
        for time in stride(from: 0.15, through: 0.5, by: 0.01) {
            for (index, motion) in motions.enumerated() where motion.opacity(at: time) > 0.1 {
                let frame = motion.frame(at: time)
                let hit = patch(CGPoint(x: frame.midX, y: frame.midY), time)
                XCTAssertNotNil(hit)
                if time > 0.3 { XCTAssertEqual(hit, index) }
            }
        }
    }
}
