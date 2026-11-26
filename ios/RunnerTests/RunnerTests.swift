import UIKit
import XCTest
import Security
import ImageIO
import PDFKit
@testable import Runner

final class RunnerTests: XCTestCase {
    private var directory: URL!
    private var service: String!
    private var vault: SecureVault!
    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        service = "mw.integrity.tests." + UUID().uuidString
        vault = SecureVault(directory: directory, service: service)
    }
    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service!] as CFDictionary)
    }
    func testEncryptedPersistenceAndAccountIsolation() throws {
        try vault.write("shared-business-alice", "private offline sale")
        try vault.write("shared-business-bob", "different sale")
        let reopened = SecureVault(directory: directory, service: service)
        XCTAssertEqual(try reopened.read("shared-business-alice"), "private offline sale")
        XCTAssertEqual(try reopened.read("shared-business-bob"), "different sale")
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            XCTAssertNil(try Data(contentsOf: file).range(of: Data("private offline sale".utf8)))
        }
        try reopened.delete("shared-business-alice")
        XCTAssertNil(try reopened.read("shared-business-alice"))
        XCTAssertEqual(try reopened.read("shared-business-bob"), "different sale")
    }
    func testVaultRejectsTraversalOversizeAndTampering() throws {
        XCTAssertThrowsError(try vault.write("../session", "bad"))
        XCTAssertThrowsError(try vault.write("session", String(repeating: "x", count: SecureVault.limit + 1)))
        try vault.write("session", "secret")
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        var bytes = try Data(contentsOf: file); bytes[bytes.count - 1] ^= 1; try bytes.write(to: file)
        XCTAssertThrowsError(try vault.read("session"))
    }
    func testMissingKeyNeverOverwritesEncryptedRecords() throws {
        try vault.write("session", "saved")
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service!] as CFDictionary)
        XCTAssertThrowsError(try vault.write("session", "replacement"))
        XCTAssertThrowsError(try vault.read("session"))
    }
    private func sample() -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 1000), format: format).image { context in
            UIColor.green.setFill(); context.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000))
        }
    }
    func testPaymentPhotoIsSmallJpegWithoutLocationMetadata() throws {
        let data = try PaymentPhotos.jpeg(sample())
        XCTAssertLessThanOrEqual(data.count, 1_048_576)
        XCTAssertTrue(data.starts(with: [255, 216]))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertNil(properties[kCGImagePropertyGPSDictionary])
        XCTAssertLessThanOrEqual(properties[kCGImagePropertyPixelWidth] as? Int ?? 0, 1600)
    }
    func testReceiptPdfPreservesPageCountAndRejectsNonImages() throws {
        let png = try XCTUnwrap(sample().pngData())
        let pdf = try DeviceBridge.receiptPDF([png, png])
        XCTAssertEqual(PDFDocument(data: pdf)?.pageCount, 2)
        XCTAssertThrowsError(try DeviceBridge.validatePages([]))
        XCTAssertThrowsError(try DeviceBridge.validatePages([Data("invalid".utf8)]))
        XCTAssertThrowsError(try DeviceBridge.validatePages(Array(repeating: png, count: 101)))
    }
    func testExportNamesCannotEscapeTheirDirectory() {
        XCTAssertFalse(DeviceBridge.safeFilename("../../receipt.png").contains("/"))
        XCTAssertEqual(DeviceBridge.safeFilename(".."), "Integrity-document")
        XCTAssertTrue(DeviceBridge.safeFilename(String(repeating: "a", count: 300) + ".pdf").hasSuffix(".pdf"))
    }
}
