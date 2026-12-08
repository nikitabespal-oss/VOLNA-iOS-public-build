import XCTest
@testable import Volna

final class AudioCipherTests: XCTestCase {
    func testCTRZeroCounterDecodesMultipleBlocksAndPartialLastBlock() throws {
        // Independent fixture generated with .NET AES/ECB(counter), incrementing a zero big-endian counter.
        let hex = "34B3582C4CF7D5FD7F62B102EA36173B05321B294CC5CBCDCBD407DAB51D1CB5B7525B9F3C10926E1A37565C509174FA68"
        let characters = Array(hex)
        let encrypted = Data(stride(from: 0, to: characters.count, by: 2).map { UInt8(String(characters[$0...$0 + 1]), radix: 16)! })
        let result = try AudioCipher.decrypt(encrypted, hexKey: "2b7e151628aed2a6abf7158809cf4f3c")
        XCTAssertEqual(String(data: result, encoding: .utf8), "ID3 VOLNA AES-CTR fixture across multiple blocks.")
    }
    func testInvalidKeysAreRejected() {
        XCTAssertThrowsError(try AudioCipher.decrypt(Data([1, 2, 3]), hexKey: "short"))
        XCTAssertThrowsError(try AudioCipher.decrypt(Data([1, 2, 3]), hexKey: String(repeating: "z", count: 32)))
    }
}
