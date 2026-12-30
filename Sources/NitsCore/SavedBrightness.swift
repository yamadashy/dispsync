import Foundation

/// The brightness a monitor had before the command line tool first changed it.
public struct SavedBrightness: Codable, Equatable {
    public let displayID: String
    public let displayName: String
    public let value: UInt16
    public let savedAt: Date
}

/// Holds at most one saved brightness, in a small JSON file.
public struct SavedBrightnessStore {
    public let file: URL
    public init(file: URL) { self.file = file }

    /// The command line tool's file. The app does not use it.
    public static let standard = SavedBrightnessStore(
        file: URL.applicationSupportDirectory.appending(path: "dispsync/saved-brightness.json"))

    /// nil when nothing is saved. An unreadable file is an error, so it is never mistaken for "nothing saved".
    public func load() throws -> SavedBrightness? {
        do {
            return try Self.decoder.decode(SavedBrightness.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw Failure("could not read the saved brightness in \(file.path): \(error.localizedDescription)")
        }
    }

    /// Fails if something is already saved, and checks that the file can be read back.
    func save(_ saved: SavedBrightness) throws {
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.encoder.encode(saved).write(to: file, options: .withoutOverwriting)
        } catch {
            throw Failure("could not save the current brightness, so nothing was written to the monitor:"
                + " \(error.localizedDescription)")
        }
        guard let stored = try load(), stored.displayID == saved.displayID, stored.value == saved.value else {
            throw Failure("the saved brightness in \(file.path) is wrong, so nothing was written to the monitor")
        }
    }

    func clear() throws {
        do {
            try FileManager.default.removeItem(at: file)
        } catch {
            throw Failure("the brightness is restored, but \(file.path) could not be removed:"
                + " \(error.localizedDescription)")
        }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
