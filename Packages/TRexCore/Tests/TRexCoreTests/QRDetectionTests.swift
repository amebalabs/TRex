import CoreImage
import XCTest

@testable import TRexCore

/// QR detection now runs off the main actor so a capture never blocks the UI or the
/// pasteboard write while the scan runs (issue #115 capture latency).
final class QRDetectionTests: XCTestCase {
    func testDetectsGeneratedQRCode() throws {
        let payload = "https://example.com/trex"
        let image = try Self.makeQRImage(payload: payload)

        XCTAssertEqual(TRex.detectQRPayload(in: image), payload)
    }

    func testReturnsEmptyPayloadForImageWithoutCode() throws {
        let image = try Self.makeQRImage(payload: nil)

        XCTAssertEqual(TRex.detectQRPayload(in: image), "")
    }

    @MainActor
    func testParseQRAwaitsTheScan() async throws {
        let payload = "trex://capture"
        let image = try Self.makeQRImage(payload: payload)

        let detected = await TRex.shared.parseQR(image: image)

        XCTAssertEqual(detected, payload)
    }

    // MARK: - Helpers

    /// Render a QR code onto a white background, or a plain white card when `payload` is nil.
    private static func makeQRImage(payload: String?) throws -> CGImage {
        let width = 320
        let height = 320
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))

        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        if let payload {
            let filter = CIFilter(name: "CIQRCodeGenerator")
            filter?.setValue(Data(payload.utf8), forKey: "inputMessage")
            filter?.setValue("M", forKey: "inputCorrectionLevel")
            let output = try XCTUnwrap(filter?.outputImage).transformed(by: CGAffineTransform(scaleX: 10, y: 10))
            let qrImage = try XCTUnwrap(CIContext().createCGImage(output, from: output.extent))
            context.draw(qrImage, in: CGRect(x: 10, y: 10, width: 300, height: 300))
        }

        return try XCTUnwrap(context.makeImage())
    }
}
