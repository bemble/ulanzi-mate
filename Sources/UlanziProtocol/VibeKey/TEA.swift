/// 32-round Tiny Encryption Algorithm (TEA) used by the VibeKey command channel.
///
/// See `docs/specs/devices/vibekey.md` › Encryption. Each 8-byte block is two
/// little-endian `UInt32` words, encrypted independently (ECB).
public enum TEA {
    public enum Error: Swift.Error, Equatable {
        /// Input length must be a non-zero multiple of 8.
        case invalidLength(Int)
    }

    static let key: [UInt32] = [0xCAA5_BACA, 0xBC2A_8A6D, 0xCA5A_9EBA, 0x9BB8_8BCA]
    static let delta: UInt32 = 0x9E37_79B9
    static let rounds = 32

    public static func encrypt(_ plaintext: [UInt8]) throws(Error) -> [UInt8] {
        try transform(plaintext, encryptBlock)
    }

    public static func decrypt(_ ciphertext: [UInt8]) throws(Error) -> [UInt8] {
        try transform(ciphertext, decryptBlock)
    }

    private static func transform(
        _ input: [UInt8],
        _ block: (UInt32, UInt32) -> (UInt32, UInt32)
    ) throws(Error) -> [UInt8] {
        guard !input.isEmpty, input.count.isMultiple(of: 8) else { throw .invalidLength(input.count) }
        var output = [UInt8]()
        output.reserveCapacity(input.count)
        for offset in stride(from: 0, to: input.count, by: 8) {
            let (left, right) = block(word(input, at: offset), word(input, at: offset + 4))
            append(left, to: &output)
            append(right, to: &output)
        }
        return output
    }

    private static func encryptBlock(_ left: UInt32, _ right: UInt32) -> (UInt32, UInt32) {
        var (left, right, sum) = (left, right, UInt32(0))
        for _ in 0 ..< rounds {
            sum &+= delta
            left &+= ((right << 4) &+ key[0]) ^ (right &+ sum) ^ ((right >> 5) &+ key[1])
            right &+= ((left << 4) &+ key[2]) ^ (left &+ sum) ^ ((left >> 5) &+ key[3])
        }
        return (left, right)
    }

    private static func decryptBlock(_ left: UInt32, _ right: UInt32) -> (UInt32, UInt32) {
        var (left, right) = (left, right)
        var sum = delta &* UInt32(rounds)
        for _ in 0 ..< rounds {
            right &-= ((left << 4) &+ key[2]) ^ (left &+ sum) ^ ((left >> 5) &+ key[3])
            left &-= ((right << 4) &+ key[0]) ^ (right &+ sum) ^ ((right >> 5) &+ key[1])
            sum &-= delta
        }
        return (left, right)
    }

    private static func word(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | UInt32(bytes[offset + 1]) << 8
            | UInt32(bytes[offset + 2]) << 16
            | UInt32(bytes[offset + 3]) << 24
    }

    private static func append(_ word: UInt32, to bytes: inout [UInt8]) {
        for shift in stride(from: 0, to: 32, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: word >> UInt32(shift)))
        }
    }
}
