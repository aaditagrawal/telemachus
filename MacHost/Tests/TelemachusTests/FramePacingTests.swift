import CoreVideo
import XCTest
@testable import Telemachus

final class FramePacingTests: XCTestCase {
    private func makeFrame() throws -> ScreenCapture.PixelBufferBox {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 16, 16, kCVPixelFormatType_32BGRA, nil, &buffer)
        return ScreenCapture.PixelBufferBox(try XCTUnwrap(buffer))
    }

    func testStaticScreenFinishesBurstThenSendsOnlyKeepalives() throws {
        var pacer = ScreenCapture.PacingState()
        let start = DispatchTime.now()
        XCTAssertNil(pacer.frame(at: start))
        let frame = try makeFrame()
        pacer.update(frame)

        XCTAssertTrue(pacer.frame(at: start) === frame)
        XCTAssertTrue(pacer.frame(at: start + .milliseconds(17)) === frame)
        XCTAssertTrue(pacer.frame(at: start + .milliseconds(34)) === frame)
        XCTAssertNil(pacer.frame(at: start + .milliseconds(51)))
        XCTAssertNil(pacer.frame(at: start + .milliseconds(1033)))
        XCTAssertTrue(pacer.frame(at: start + .milliseconds(1034)) === frame)
        XCTAssertNil(pacer.frame(at: start + .milliseconds(1051)))
    }

    func testMotionUsesNewestFrameAndReplaysWithoutWaitingForKeepalive() throws {
        var pacer = ScreenCapture.PacingState()
        let first = try makeFrame()
        let second = try makeFrame()
        let start = DispatchTime.now()
        for tick in 0..<60 {
            let frame = tick.isMultiple(of: 2) ? first : second
            pacer.update(frame)
            XCTAssertTrue(pacer.frame(at: start + .milliseconds(tick * 17)) === frame)
        }
        XCTAssertTrue(pacer.frame(at: start + .milliseconds(1020)) === second)
        XCTAssertTrue(pacer.frame(at: start + .milliseconds(1037)) === second)
        XCTAssertNil(pacer.frame(at: start + .milliseconds(1054)))

        pacer.requestReplay()
        XCTAssertTrue(pacer.frame(at: start + .milliseconds(1100)) === second)
        XCTAssertTrue(pacer.frame(at: start + .milliseconds(1117)) === second)
        XCTAssertTrue(pacer.frame(at: start + .milliseconds(1134)) === second)
        XCTAssertNil(pacer.frame(at: start + .milliseconds(1151)))

        pacer.update(second)
        pacer.update(first)
        XCTAssertTrue(pacer.frame(at: start + .milliseconds(1200)) === first)
    }
}
