import Foundation
import SnowCore

/// Reads and writes the two small files the app keeps about itself: what was lying when it was
/// last open, and the almanac. Both stay in the app's own folder on this Mac.
@MainActor
final class Keeper {
    private let folder: URL

    init() {
        // Testing aid: SNOWDRIFT_SUPPORT_DIR keeps them somewhere other than Application Support.
        if let override = ProcessInfo.processInfo.environment["SNOWDRIFT_SUPPORT_DIR"] {
            folder = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            folder = support.appendingPathComponent("Snowdrift", isDirectory: true)
        }
    }

    var snowFile: URL { folder.appendingPathComponent("lying-snow.json") }
    var almanacFile: URL { folder.appendingPathComponent("almanac.json") }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private func read<Value: Decodable>(_ type: Value.Type, from file: URL) -> Value? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? Self.decoder.decode(type, from: data)
    }

    @discardableResult
    private func write<Value: Encodable>(_ value: Value, to file: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Self.encoder.encode(value).write(to: file, options: .atomic)
            return true
        } catch {
            Narrator.say("keeper: could not write \(file.lastPathComponent): \(error.localizedDescription)")
            return false
        }
    }

    /// What was lying when it was last written down, if anything was.
    func loadSnow() -> SnowMemory? {
        read(SnowMemory.self, from: snowFile)
    }

    /// Writes down what is lying. Nil, or nothing lying, takes the file away.
    func keep(_ memory: SnowMemory?) {
        guard let memory, !memory.isEmpty else {
            try? FileManager.default.removeItem(at: snowFile)
            return
        }
        write(memory, to: snowFile)
    }

    /// The almanac as it was last written, or a new one.
    func loadAlmanac() -> Almanac {
        read(Almanac.self, from: almanacFile) ?? Almanac()
    }

    func keep(_ almanac: Almanac) {
        write(almanac, to: almanacFile)
    }
}
