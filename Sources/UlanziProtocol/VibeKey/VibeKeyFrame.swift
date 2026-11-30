/// HID report framing for the VibeKey command interface.
///
/// See `docs/specs/devices/vibekey.md` › Sending / Receiving.
public enum VibeKeyFrame {
    public static let reportID: UInt8 = 0x55
    /// Plaintext length before encryption.
    public static let plaintextLength = 64

    public enum Error: Swift.Error, Equatable {
        /// The plaintext is longer than ``plaintextLength``.
        case plaintextTooLong(Int)
        /// The report holds no complete 8-byte block.
        case reportTooShort(Int)
    }

    /// Builds an output report: `[0x55]` followed by the first 63 bytes of the
    /// encrypted, zero-padded 64-byte plaintext.
    public static func outputReport(plaintext: [UInt8]) throws(Error) -> [UInt8] {
        guard plaintext.count <= plaintextLength else { throw .plaintextTooLong(plaintext.count) }
        let padded = plaintext + [UInt8](repeating: 0, count: plaintextLength - plaintext.count)
        do {
            let ciphertext = try TEA.encrypt(padded)
            return [reportID] + ciphertext.prefix(plaintextLength - 1)
        } catch {
            // Unreachable: `padded` is always 64 bytes.
            throw .plaintextTooLong(plaintext.count)
        }
    }

    /// Decrypts an input report. Drops the report ID when `hasReportID` is true,
    /// then decrypts every complete 8-byte block (trailing bytes are ignored).
    public static func plaintext(fromInputReport report: [UInt8], hasReportID: Bool) throws(Error) -> [UInt8] {
        let payload = hasReportID ? Array(report.dropFirst()) : report
        let usable = payload.count - payload.count % 8
        guard usable > 0 else { throw .reportTooShort(report.count) }
        do {
            return try TEA.decrypt(Array(payload.prefix(usable)))
        } catch {
            throw .reportTooShort(report.count)
        }
    }
}
