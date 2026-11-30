import Foundation
import os

private let logger = Logger(subsystem: "app.ulanzimate", category: "mappings")

/// The mappings file: one ``MappingSet`` per device model, keyed by a stable
/// device name (`"vibeKey"`).
public struct MappingsFile: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var devices: [String: MappingSet]

    public init(devices: [String: MappingSet] = [:]) {
        schemaVersion = Self.currentSchemaVersion
        self.devices = devices
    }
}

/// Loads and saves ``MappingsFile`` as JSON with atomic writes.
///
/// A file that can't be read (corrupt, or written by a newer version) is
/// renamed aside, never overwritten, and defaults are used (spec 0004,
/// criterion 7).
public struct MappingStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// `~/Library/Application Support/Ulanzi Mate/mappings.json`.
    public static var defaultURL: URL {
        URL.applicationSupportDirectory
            .appending(path: "Ulanzi Mate", directoryHint: .isDirectory)
            .appending(path: "mappings.json")
    }

    public func load() -> MappingsFile {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return MappingsFile() // no file yet
        }
        do {
            let file = try JSONDecoder().decode(MappingsFile.self, from: data)
            guard file.schemaVersion == MappingsFile.currentSchemaVersion else {
                setAside(reason: "schema version \(file.schemaVersion)")
                return MappingsFile()
            }
            return file
        } catch {
            setAside(reason: "unreadable")
            return MappingsFile()
        }
    }

    public func save(_ file: MappingsFile) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(file).write(to: url, options: .atomic)
    }

    private func setAside(reason: String) {
        let stamp = Int(Date().timeIntervalSince1970)
        let aside = url.deletingPathExtension().appendingPathExtension("\(stamp).bad.json")
        do {
            try FileManager.default.moveItem(at: url, to: aside)
            logger.error("Mappings file \(reason, privacy: .public); moved to \(aside.lastPathComponent, privacy: .public)")
        } catch {
            logger.error("Mappings file \(reason, privacy: .public); could not move it aside: \(error, privacy: .public)")
        }
    }
}
