import Foundation
import CommonCrypto

enum AudioCipher {
    static func decrypt(_ bytes: Data, hexKey: String) throws -> Data {
        guard hexKey.count == 32, !bytes.isEmpty else { throw MusicError.invalidResponse }
        let characters = Array(hexKey)
        var key: [UInt8] = []
        for index in stride(from: 0, to: characters.count, by: 2) {
            guard let byte = UInt8(String(characters[index...index + 1]), radix: 16) else { throw MusicError.invalidResponse }
            key.append(byte)
        }
        let iv = [UInt8](repeating: 0, count: kCCBlockSizeAES128)
        var cryptor: CCCryptorRef?
        let status = key.withUnsafeBytes { keyBuffer in
            iv.withUnsafeBytes { ivBuffer in
                CCCryptorCreateWithMode(CCOperation(kCCDecrypt), CCMode(kCCModeCTR), CCAlgorithm(kCCAlgorithmAES), CCPadding(ccNoPadding),
                    ivBuffer.baseAddress, keyBuffer.baseAddress, key.count, nil, 0, 0, CCModeOptions(kCCModeOptionCTR_BE), &cryptor)
            }
        }
        guard status == kCCSuccess, let cryptor else { throw MusicError.invalidResponse }
        defer { CCCryptorRelease(cryptor) }
        var output = Data(count: bytes.count + kCCBlockSizeAES128)
        let capacity = output.count
        var written = 0
        let update = bytes.withUnsafeBytes { source in
            output.withUnsafeMutableBytes { destination in
                CCCryptorUpdate(cryptor, source.baseAddress, bytes.count, destination.baseAddress, capacity, &written)
            }
        }
        guard update == kCCSuccess else { throw MusicError.invalidResponse }
        output.count = written
        return output
    }
}
