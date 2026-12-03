import Testing
@testable import UlanziProtocol

struct TEATests {
    /// Test vectors from docs/specs/devices/vibekey.md › Encryption.
    @Test(arguments: [
        ([0x01, 0x06, 0x50, 0x01, 0x00, 0x00, 0x00, 0x00], [0x57, 0xDF, 0x12, 0xE6, 0x02, 0xD7, 0x9D, 0xFD]),
        ([0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00], [0x38, 0x90, 0xC4, 0x99, 0xA3, 0x60, 0xAA, 0xAD])
    ] as [([UInt8], [UInt8])])
    func specVectors(plaintext: [UInt8], ciphertext: [UInt8]) throws {
        #expect(try TEA.encrypt(plaintext) == ciphertext)
        #expect(try TEA.decrypt(ciphertext) == plaintext)
    }

    @Test func blocksAreIndependent() throws {
        let block: [UInt8] = [0x01, 0x06, 0x50, 0x01, 0x00, 0x00, 0x00, 0x00]
        let encrypted = try TEA.encrypt(block + block)
        #expect(Array(encrypted[0 ..< 8]) == Array(encrypted[8 ..< 16]))
    }

    @Test func roundTripsRandom64ByteBuffers() throws {
        var generator = SystemRandomNumberGenerator()
        for _ in 0 ..< 50 {
            let buffer = (0 ..< 64).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
            #expect(try TEA.decrypt(TEA.encrypt(buffer)) == buffer)
        }
    }

    @Test(arguments: [0, 1, 7, 9, 63])
    func rejectsInvalidLengths(length: Int) {
        let input = [UInt8](repeating: 0, count: length)
        #expect(throws: TEA.Error.invalidLength(length)) { try TEA.encrypt(input) }
        #expect(throws: TEA.Error.invalidLength(length)) { try TEA.decrypt(input) }
    }
}
