import Foundation

/// 문서 분석: 요약(중요 문장 고르기), 질문과 관련된 부분 찾기, 표 통계, 계약서 주의 표현 찾기.
/// 모두 통계·규칙으로 계산한다. 문장을 새로 지어내지 않고, 원문에 있는 문장만 골라 보여 준다.
enum TextAnalysis {
    // MARK: 문장 · 단어

    static func sentences(_ text: String) -> [String] {
        var output: [String] = []
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            // 문장 끝 부호 뒤의 공백에서 자른다. (소수점 3.5 는 자르지 않는다)
            let marked = Rx.replace("([.!?。])\\s+", in: trimmed, with: "$1\u{1}")
            for piece in marked.components(separatedBy: "\u{1}") {
                let sentence = piece.trimmingCharacters(in: .whitespaces)
                if !sentence.isEmpty { output.append(sentence) }
            }
        }
        return output
    }

    private static let stopwords: Set<String> = [
        "그리고", "그러나", "하지만", "또한", "또는", "및", "등", "이", "그", "저", "것", "수", "때", "더", "위해", "대한", "대해", "관련", "통해",
        "있다", "있습니다", "없다", "없습니다", "한다", "합니다", "된다", "됩니다", "했다", "했습니다", "이다", "입니다", "있는", "하는", "되는", "같은",
        "the", "a", "an", "of", "to", "and", "in", "is", "are", "for", "on", "with", "that", "this", "it", "as", "be", "by", "or", "at",
    ]

    // 긴 것부터 떼어 낸다.
    private static let suffixes = [
        "으로부터", "에서는", "에게서", "으로써", "으로서", "이라는", "입니다", "습니다", "합니다", "됩니다", "했습니다", "에서", "에게", "한테", "으로", "까지", "부터", "처럼", "보다", "이나", "이며", "이고", "라는", "하는", "되는", "하여", "하고", "에는", "에도", "과의", "와의",
        "은", "는", "이", "가", "을", "를", "에", "의", "로", "와", "과", "도", "만", "며", "고", "다",
    ]

    /// 조사·어미를 대강 떼어 낸 낱말. (형태소 분석기가 아니라 근사치)
    static func stem(_ word: String) -> String {
        let lower = word.lowercased()
        guard lower.unicodeScalars.contains(where: { $0.value >= 0xAC00 && $0.value <= 0xD7A3 }) else { return lower }
        for suffix in suffixes where lower.count > suffix.count + 1 && lower.hasSuffix(suffix) {
            return String(lower.dropLast(suffix.count))
        }
        return lower
    }

    static func terms(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .map(stem)
            .filter { $0.count >= 2 && !stopwords.contains($0) && !$0.contains(where: \.isNumber) }
    }

    // MARK: 요약

    struct Summary {
        var points: [String]
        var keywords: [String]
        var sentenceCount: Int
    }

    /// 문서에서 가장 중요한 문장을 고른다. 낱말 빈도(TF-IDF)와 문장 위치로 점수를 매긴다.
    static func summarize(_ text: String, count requested: Int? = nil) -> Summary {
        let all = sentences(String(text.prefix(120_000)))
        let candidates = all.enumerated().filter { $0.element.count >= 12 }
        guard !candidates.isEmpty else { return Summary(points: all.prefix(3).map { $0 }, keywords: [], sentenceCount: all.count) }

        let tokenized = candidates.map { terms($0.element) }
        var documentFrequency: [String: Int] = [:]
        var termFrequency: [String: Int] = [:]
        for tokens in tokenized {
            for term in Set(tokens) { documentFrequency[term, default: 0] += 1 }
            for term in tokens { termFrequency[term, default: 0] += 1 }
        }
        let total = Double(candidates.count)
        func weight(_ term: String) -> Double {
            let df = Double(documentFrequency[term] ?? 1)
            return Double(termFrequency[term] ?? 1) * log(1 + total / df)
        }

        var scored: [(index: Int, score: Double)] = []
        for (position, tokens) in tokenized.enumerated() {
            guard !tokens.isEmpty else { continue }
            let unique = Set(tokens)
            var score = unique.reduce(0.0) { $0 + weight($1) } / (Double(tokens.count).squareRoot() + 2)
            // 앞부분 문장과 숫자가 든 문장은 조금 더 쳐 준다.
            if position < 3 { score *= 1.25 }
            if Rx.has("\\d", candidates[position].element) { score *= 1.1 }
            if candidates[position].element.count > 220 { score *= 0.8 }
            scored.append((position, score))
        }

        let want = min(candidates.count, max(1, requested ?? min(6, max(3, candidates.count / 8))))
        var picked: [Int] = []
        var pickedTerms: [Set<String>] = []
        // 비슷한 문장을 거듭 고르지 않는다.
        for item in scored.sorted(by: { $0.score > $1.score }) {
            let unique = Set(tokenized[item.index])
            let duplicate = pickedTerms.contains { other in
                let common = Double(unique.intersection(other).count)
                return common / Double(max(1, min(unique.count, other.count))) > 0.7
            }
            if duplicate { continue }
            picked.append(item.index)
            pickedTerms.append(unique)
            if picked.count == want { break }
        }
        let points = picked.sorted().map { clean(candidates[$0].element) }
        let keywords = termFrequency.keys
            .filter { $0.count >= 2 }
            .sorted { weight($0) == weight($1) ? $0 < $1 : weight($0) > weight($1) }
            .prefix(6)
        return Summary(points: points, keywords: Array(keywords), sentenceCount: all.count)
    }

    private static func clean(_ sentence: String) -> String {
        let stripped = Rx.replace("^[#\\-*•·\\d.)\\s]+(?=\\S)", in: sentence, with: "")
        let value = stripped.isEmpty ? sentence : stripped
        return value.count > 240 ? String(value.prefix(240)) + "…" : value
    }

    // MARK: 질문과 관련된 부분

    /// 질문의 낱말이 많이 겹치는 문장을 찾는다.
    static func passages(for question: String, in text: String, limit: Int = 3) -> [String] {
        let query = Set(terms(question))
        guard !query.isEmpty else { return [] }
        let all = sentences(String(text.prefix(200_000)))
        var scored: [(index: Int, score: Double)] = []
        for (index, sentence) in all.enumerated() {
            let tokens = Set(terms(sentence))
            var hits = 0.0
            for term in query {
                if tokens.contains(term) {
                    hits += 1
                } else if term.count >= 2, tokens.contains(where: { $0.hasPrefix(term) || term.hasPrefix($0) }) {
                    hits += 0.6
                }
            }
            if hits > 0 { scored.append((index, hits / Double(query.count).squareRoot())) }
        }
        return scored.sorted { $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score }
            .prefix(limit)
            .sorted { $0.index < $1.index }
            .map { clean(all[$0.index]) }
    }

    // MARK: 표 통계

    struct ColumnStat {
        let name: String
        let count: Int
        let sum: Double
        let min: Double
        let max: Double
        var mean: Double { count == 0 ? 0 : sum / Double(count) }
    }

    /// 탭·쉼표로 나뉜 표에서 숫자 열의 합계·평균·최소·최대를 구한다.
    static func tableStats(_ text: String) -> (rows: Int, columns: [ColumnStat])? {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("[") }
        guard lines.count >= 2 else { return nil }
        let separator: Character = lines[0].contains("\t") ? "\t" : ","
        let rows = lines.map { $0.split(separator: separator, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) } }
        let width = rows.map(\.count).max() ?? 0
        guard width >= 2 else { return nil }
        func number(_ cell: String) -> Double? {
            let cleaned = cell.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "원", with: "").replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "\"", with: "")
            return cleaned.isEmpty ? nil : Double(cleaned)
        }
        // 첫 줄에 숫자가 없으면 머리글로 본다.
        let hasHeader = rows[0].allSatisfy { number($0) == nil }
        let body = hasHeader ? Array(rows.dropFirst()) : rows
        var stats: [ColumnStat] = []
        for column in 0..<width {
            let values = body.compactMap { $0.count > column ? number($0[column]) : nil }
            guard values.count >= 2, Double(values.count) >= Double(body.count) * 0.6 else { continue }
            let name = hasHeader && rows[0].count > column && !rows[0][column].isEmpty ? rows[0][column] : "\(column + 1)번째 열"
            stats.append(ColumnStat(name: name, count: values.count, sum: values.reduce(0, +), min: values.min() ?? 0, max: values.max() ?? 0))
        }
        return stats.isEmpty ? nil : (body.count, stats)
    }

    static func format(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        let whole = rounded == rounded.rounded()
        let digits = whole ? String(Int64(rounded)) : String(rounded)
        // 천 단위 쉼표
        let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
        var integer = String(parts[0])
        let negative = integer.hasPrefix("-")
        if negative { integer.removeFirst() }
        var grouped = ""
        for (offset, character) in integer.reversed().enumerated() {
            if offset > 0, offset % 3 == 0 { grouped.append(",") }
            grouped.append(character)
        }
        let result = (negative ? "-" : "") + String(grouped.reversed())
        return parts.count > 1 ? result + "." + parts[1] : result
    }

    // MARK: 계약서 주의 표현

    private static let riskTerms: [(label: String, pattern: String)] = [
        ("위약금·손해배상", "위약금|위약벌|손해\\s*배상|배상\\s*책임|지체\\s*상금"),
        ("해지·해제", "해지|해제|중도\\s*해약|계약\\s*종료"),
        ("자동 갱신", "자동\\s*(?:으로\\s*)?(?:갱신|연장)|묵시적\\s*갱신"),
        ("일방적 변경·결정", "일방적|임의로|단독으로|사전\\s*통지\\s*없이|통보\\s*없이"),
        ("책임 면제", "면책|책임을?\\s*지지\\s*(?:않|아니)|책임이?\\s*없"),
        ("연체·이자", "연체|지연\\s*이자|지연\\s*손해금|가산금"),
        ("독점·경쟁 금지", "독점|전속|경업\\s*금지|경쟁\\s*금지"),
        ("권리 포기·양도", "포기|권리.{0,6}양도|귀속"),
        ("분쟁 관할", "관할\\s*법원|준거법|중재"),
        ("비밀 유지", "비밀\\s*유지|기밀"),
    ]

    /// 계약서에서 다시 확인해 볼 만한 표현이 든 문장을 찾는다. 법률 판단이 아니라 표현 찾기다.
    static func riskClauses(_ text: String, limit: Int = 8) -> [(label: String, sentence: String)] {
        var found: [(String, String)] = []
        var seen: Set<String> = []
        for sentence in sentences(String(text.prefix(200_000))) where sentence.count >= 10 {
            for term in riskTerms where Rx.has(term.pattern, sentence) {
                if seen.insert(sentence).inserted { found.append((term.label, clean(sentence))) }
                break
            }
            if found.count >= limit { break }
        }
        return found
    }
}

/// 사칙연산 계산기. ("12 * (3 + 4)", "1,200 x 3")
enum Calculator {
    static func evaluate(_ expression: String) -> Double? {
        let cleaned = expression
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "x", with: "*").replacingOccurrences(of: "X", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "곱하기", with: "*").replacingOccurrences(of: "나누기", with: "/")
            .replacingOccurrences(of: "더하기", with: "+").replacingOccurrences(of: "빼기", with: "-")
            .replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty, Rx.has("^[0-9.+\\-*/()%]+$", cleaned), Rx.has("[+\\-*/%]", cleaned), Rx.has("\\d", cleaned) else { return nil }
        var parser = Parser(Array(cleaned))
        guard let value = parser.expression(), parser.isAtEnd, value.isFinite else { return nil }
        return value
    }

    private struct Parser {
        let chars: [Character]
        var index = 0

        init(_ chars: [Character]) { self.chars = chars }

        var isAtEnd: Bool { index >= chars.count }
        private var current: Character? { index < chars.count ? chars[index] : nil }

        mutating func expression() -> Double? {
            guard var value = term() else { return nil }
            while let op = current, op == "+" || op == "-" {
                index += 1
                guard let right = term() else { return nil }
                value = op == "+" ? value + right : value - right
            }
            return value
        }

        private mutating func term() -> Double? {
            guard var value = factor() else { return nil }
            while let op = current, op == "*" || op == "/" || op == "%" {
                index += 1
                guard let right = factor() else { return nil }
                if op == "*" { value *= right } else {
                    guard right != 0 else { return nil }
                    value = op == "/" ? value / right : value.truncatingRemainder(dividingBy: right)
                }
            }
            return value
        }

        private mutating func factor() -> Double? {
            guard let character = current else { return nil }
            if character == "-" {
                index += 1
                return factor().map { -$0 }
            }
            if character == "(" {
                index += 1
                guard let value = expression(), current == ")" else { return nil }
                index += 1
                return value
            }
            let start = index
            while let digit = current, digit.isNumber || digit == "." { index += 1 }
            guard index > start else { return nil }
            return Double(String(chars[start..<index]))
        }
    }
}
