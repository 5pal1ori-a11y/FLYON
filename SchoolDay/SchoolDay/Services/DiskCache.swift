import Foundation

struct CacheEntry<Value: Codable>: Codable {
    let savedAt: Date
    let truncated: Bool
    let value: Value
}

/// Caches 폴더에 JSON 파일로 저장하는 단순 캐시.
/// 학교 공개 정보(급식·시간표·학사일정)만 저장하며, 시스템이 필요하면 지울 수 있다.
struct DiskCache {
    private let directory: URL

    init(folderName: String = "SchoolData") {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        directory = base.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func url(for key: String) -> URL {
        let safe = key.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }
        return directory.appendingPathComponent(String(safe) + ".json")
    }

    func read<Value: Codable>(_ key: String) -> CacheEntry<Value>? {
        guard let data = try? Data(contentsOf: url(for: key)) else { return nil }
        return try? JSONDecoder().decode(CacheEntry<Value>.self, from: data)
    }

    func write<Value: Codable>(_ entry: CacheEntry<Value>, key: String) {
        guard let data = try? JSONEncoder().encode(entry) else { return }
        try? data.write(to: url(for: key), options: .atomic)
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}
