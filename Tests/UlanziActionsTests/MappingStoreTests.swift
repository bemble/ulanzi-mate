import Foundation
import Testing
import UlanziActions

private func temporaryStore() throws -> (MappingStore, URL) {
    let directory = FileManager.default.temporaryDirectory.appending(path: "ulanzi-mate-tests-\(UUID().uuidString)")
    return (MappingStore(url: directory.appending(path: "nested/mappings.json")), directory)
}

private func contents(of directory: URL) -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
}

struct MappingStoreTests {
    @Test func missingFileGivesDefaults() throws {
        let (store, directory) = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(store.load() == MappingsFile())
    }

    @Test func savesAndLoads() throws {
        let (store, directory) = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = MappingsFile(devices: [
            "vibeKey": MappingSet(global: Profile(behaviors: [.key2Press: .shortcut(Shortcut(keyCode: 1, modifiers: .command))]))
        ])
        try store.save(file)
        #expect(store.load() == file)
    }

    @Test func corruptFileIsSetAside() throws {
        let (store, directory) = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: store.url)

        #expect(store.load() == MappingsFile())
        let files = contents(of: store.url.deletingLastPathComponent())
        #expect(!files.contains("mappings.json"))
        #expect(files.contains { $0.hasSuffix(".bad.json") })
    }

    @Test func newerSchemaIsSetAsideNotOverwritten() throws {
        let (store, directory) = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let newer = Data(#"{"schemaVersion": 2, "devices": {}}"#.utf8)
        try newer.write(to: store.url)

        #expect(store.load() == MappingsFile())
        let aside = try #require(contents(of: store.url.deletingLastPathComponent()).first { $0.hasSuffix(".bad.json") })
        #expect(try Data(contentsOf: store.url.deletingLastPathComponent().appending(path: aside)) == newer)
    }

    @Test func fileHasSchemaVersion() throws {
        let (store, directory) = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try store.save(MappingsFile())
        let json = try String(contentsOf: store.url, encoding: .utf8)
        #expect(json.contains("\"schemaVersion\" : 1"))
    }
}
