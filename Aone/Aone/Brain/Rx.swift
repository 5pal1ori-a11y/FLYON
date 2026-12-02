import Foundation

/// 정규식 도우미. (AONE 엔진은 Foundation 만 쓴다: 외부 AI·서버 없음)
enum Rx {
    struct Match {
        let range: NSRange
        let groups: [String?]

        /// n 번째 괄호 묶음 (없으면 nil)
        func group(_ index: Int) -> String? {
            index < groups.count ? groups[index] : nil
        }

        func int(_ index: Int) -> Int? {
            group(index).flatMap { Int($0) }
        }
    }

    private static var cache: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        lock.lock()
        defer { lock.unlock() }
        if let found = cache[pattern] { return found }
        guard let made = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        cache[pattern] = made
        return made
    }

    static func all(_ pattern: String, _ text: String) -> [Match] {
        guard let regex = regex(pattern) else { return [] }
        let source = NSString(string: text)
        return regex.matches(in: text, options: [], range: NSRange(location: 0, length: source.length)).map { result in
            let groups: [String?] = (0..<result.numberOfRanges).map { index in
                let range = result.range(at: index)
                return range.location == NSNotFound ? nil : source.substring(with: range)
            }
            return Match(range: result.range, groups: groups)
        }
    }

    static func first(_ pattern: String, _ text: String) -> Match? {
        all(pattern, text).first
    }

    static func has(_ pattern: String, _ text: String) -> Bool {
        first(pattern, text) != nil
    }

    static func replace(_ pattern: String, in text: String, with replacement: String = "") -> String {
        guard let regex = regex(pattern) else { return text }
        let source = NSString(string: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: NSRange(location: 0, length: source.length), withTemplate: replacement)
    }

    /// 주어진 범위들을 빈칸으로 바꾼다. (글자 위치가 어긋나지 않게 뒤에서부터)
    static func blank(_ ranges: [NSRange], in text: String) -> String {
        let source = NSMutableString(string: text)
        for range in ranges.sorted(by: { $0.location > $1.location }) where range.location != NSNotFound && range.location + range.length <= source.length {
            source.replaceCharacters(in: range, with: " ")
        }
        return String(source)
    }

    static func squeeze(_ text: String) -> String {
        replace("\\s+", in: text, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
