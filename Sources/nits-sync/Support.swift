import Foundation
import IOKit

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Looks up a private function, so that a missing one is a clear error and not a crash.
func privateSymbol<T>(_ name: String, in framework: String, as type: T.Type) throws -> T {
    guard let handle = dlopen(framework, RTLD_NOW), let symbol = dlsym(handle, name) else {
        throw Failure("private function \(name) is not available on this macOS version")
    }
    return unsafeBitCast(symbol, to: type)
}

/// A retained I/O Registry entry.
final class RegistryEntry {
    let id: io_registry_entry_t
    private init(id: io_registry_entry_t) { self.id = id }
    deinit { IOObjectRelease(id) }

    static func all(ofClass name: String) -> [RegistryEntry] { matching(IOServiceMatching(name)) }
    static func all(named name: String) -> [RegistryEntry] { matching(IOServiceNameMatching(name)) }

    private static func matching(_ dictionary: CFDictionary) -> [RegistryEntry] {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, dictionary, &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var entries: [RegistryEntry] = []
        while case let id = IOIteratorNext(iterator), id != 0 { entries.append(RegistryEntry(id: id)) }
        return entries
    }

    subscript(key: String) -> Any? {
        IORegistryEntryCreateCFProperty(id, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    var path: String {
        IORegistryEntryCopyPath(id, kIOServicePlane)?.takeRetainedValue() as String? ?? ""
    }
}
