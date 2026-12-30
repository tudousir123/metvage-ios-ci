import Foundation

enum PetVideoCacheSweep {
    struct Entry {
        let name: String
        let bytes: Int64
        let accessDate: Date
    }

    static func isOrphan(name: String) -> Bool {
        name.hasSuffix(".tmp.mov") || name.hasPrefix("v1_")
    }

    static func evictionNames(
        entries: [Entry],
        maxBytes: Int64 = 150 * 1024 * 1024,
        maxFiles: Int = 15,
        keeping: String? = nil
    ) -> [String] {
        let files = entries.filter {
            !isOrphan(name: $0.name) &&
            $0.name.hasPrefix("v2_") && $0.name.hasSuffix(".mov")
        }.sorted {
            $0.accessDate == $1.accessDate
                ? $0.name < $1.name : $0.accessDate < $1.accessDate
        }
        var total = files.reduce(Int64(0)) { $0 + max(0, $1.bytes) }
        var count = files.count
        var evicted: [String] = []
        for file in files {
            if total <= max(0, maxBytes) && count <= max(0, maxFiles) { break }
            if file.name == keeping { continue }
            evicted.append(file.name)
            total -= max(0, file.bytes)
            count -= 1
        }
        return evicted
    }
}
