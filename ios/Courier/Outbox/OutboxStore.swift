import Foundation

/// Files of the queue: one JSON and the photos next to it.
struct OutboxStore: Sendable {
    let folder: URL

    static let standard = OutboxStore(folder: URL.applicationSupportDirectory.appending(path: "Outbox"))

    private var stateFile: URL { folder.appending(path: "state.json") }

    /// A broken file is set aside, not overwritten: it may be the only trace of a delivery.
    func load() throws -> OutboxState {
        guard FileManager.default.fileExists(atPath: stateFile.path) else { return OutboxState() }
        let data = try Data(contentsOf: stateFile)
        do {
            return try JSONDecoder().decode(OutboxState.self, from: data)
        } catch {
            try? FileManager.default.moveItem(at: stateFile, to: folder.appending(path: "broken-\(UUID().uuidString).json"))
            throw error
        }
    }

    func save(_ state: OutboxState) throws {
        try write(try JSONEncoder().encode(state), to: stateFile)
    }

    func savePhoto(_ data: Data) throws -> String {
        let name = "\(UUID().uuidString).jpg"
        try write(data, to: folder.appending(path: name))
        return name
    }

    func photo(_ name: String) throws -> Data {
        try Data(contentsOf: folder.appending(path: name))
    }

    func deletePhoto(_ name: String) {
        try? FileManager.default.removeItem(at: folder.appending(path: name))
    }

    private func write(_ data: Data, to file: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
