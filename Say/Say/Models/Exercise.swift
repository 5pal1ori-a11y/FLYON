import Foundation

// 문제 모델과 생성기. 레슨의 표현·단어에서 다섯 가지 유형의 문제를 만든다.

enum ExerciseKind: String, Codable {
    case word     // A. 단어 뜻 고르기
    case order    // B. 문장 배열
    case listen   // C. 듣고 고르기
    case blank    // 빈칸 채우기
    case speak    // D. 따라 말하기
    case meaning    // 영어 문장 이해 (뜻 고르기)
    case translate  // 한국어를 영어로 쓰기
    case answer     // 질문에 직접 영어로 답하기
    case fix        // 틀렸던 문장 고치기 (문법 연습)

    var title: String {
        switch self {
        case .meaning: return "문장의 뜻을 고르세요"
        case .translate: return "영어로 써 보세요"
        case .answer: return "질문에 영어로 답해 보세요"
        case .fix: return "문장을 올바르게 고쳐 보세요"
        case .word: return "알맞은 뜻을 고르세요"
        case .order: return "영어 문장을 완성하세요"
        case .listen: return "들은 문장을 고르세요"
        case .blank: return "빈칸에 알맞은 단어를 고르세요"
        case .speak: return "문장을 소리 내어 말해 보세요"
        }
    }
}

struct Exercise: Identifiable {
    let id = UUID()
    let kind: ExerciseKind
    /// 이 문제가 다루는 표현 (오답 기록·복습에 쓴다). 단어 문제는 단어와 뜻.
    let source: Phrase
    /// 화면에 보여 줄 문제 문장
    let prompt: String
    /// 객관식 보기
    let options: [String]
    /// 정답 (객관식은 보기 중 하나, 배열은 띄어쓰기로 이은 문장)
    let answer: String
    /// 문장 배열용 단어 타일
    let tiles: [String]
    var isRetry: Bool = false
}

enum TextTools {
    /// 문장을 단어로 나눈다. 문장 부호는 떼고, 아포스트로피와 하이픈은 남긴다.
    static func tokens(_ sentence: String) -> [String] {
        sentence
            .components(separatedBy: .whitespaces)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?\"")) }
            .filter { !$0.isEmpty }
    }

    /// 비교용 정규화: 소문자, 글자·숫자만
    static func normalized(_ text: String) -> [String] {
        let lowered = text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "-", with: " ")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "' "))
        let filtered = String(lowered.unicodeScalars.filter { allowed.contains($0) })
        return filtered.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
    }

    /// 말한 문장이 목표 문장과 얼마나 같은지 (0...1). 목표 단어 중 순서대로 맞은 비율.
    static func similarity(spoken: String, target: String) -> Double {
        let a = normalized(spoken)
        let b = normalized(target)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        // 최장 공통 부분열
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 1...a.count {
            for j in 1...b.count {
                if a[i - 1] == b[j - 1] {
                    table[i][j] = table[i - 1][j - 1] + 1
                } else {
                    table[i][j] = max(table[i - 1][j], table[i][j - 1])
                }
            }
        }
        return Double(table[a.count][b.count]) / Double(b.count)
    }

    /// 목표 문장의 단어마다 말한 문장에 순서대로 들어 있는지 (발음 연습의 단어별 표시용)
    static func matchedFlags(spoken: String, target: String) -> [Bool] {
        let a = normalized(spoken)
        let words = tokens(target)
        let b = words.map { normalized($0).joined(separator: " ") }
        var flags = Array(repeating: false, count: b.count)
        guard !a.isEmpty, !b.isEmpty else { return flags }
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 1...a.count {
            for j in 1...b.count {
                table[i][j] = a[i - 1] == b[j - 1] ? table[i - 1][j - 1] + 1 : max(table[i - 1][j], table[i][j - 1])
            }
        }
        var i = a.count
        var j = b.count
        while i > 0, j > 0 {
            if a[i - 1] == b[j - 1] {
                flags[j - 1] = true
                i -= 1
                j -= 1
            } else if table[i - 1][j] >= table[i][j - 1] {
                i -= 1
            } else {
                j -= 1
            }
        }
        return flags
    }

    /// 목표 문장에서 말하지 못한 단어
    static func missedWords(spoken: String, target: String) -> [String] {
        let said = Set(normalized(spoken))
        var missed: [String] = []
        for token in tokens(target) {
            let key = normalized(token).joined(separator: " ")
            if !key.isEmpty, !said.contains(key), !missed.contains(token) { missed.append(token) }
        }
        return missed
    }
}

enum ExerciseBuilder {
    /// 일반 레슨: 단어 → 듣기 → 빈칸 → 배열 → 말하기 순으로 섞어 만든다.
    static func lesson(_ lesson: Lesson) -> [Exercise] {
        let course = Course.shared
        let chapterPhrases = course.chapter(id: lesson.chapterID)?.lessons
            .filter { $0.kind == .normal }.flatMap { $0.phrases } ?? lesson.phrases
        let wordPool = course.allWords
        var result: [Exercise] = []

        if lesson.kind == .bonus {
            // 챕터 전체에서 고른 복습 문제
            let picked = Array(lesson.phrases.shuffled().prefix(8))
            for (i, phrase) in picked.enumerated() {
                switch i % 4 {
                case 0: result.append(listen(phrase, pool: chapterPhrases))
                case 1: result.append(order(phrase, pool: chapterPhrases))
                case 2: result.append(blank(phrase, words: lesson.words, pool: wordPool))
                default: result.append(speak(phrase))
                }
            }
            for word in lesson.words.shuffled().prefix(3) {
                result.insert(self.word(word, pool: wordPool), at: 0)
            }
            return result
        }

        let phrases = lesson.phrases
        for word in lesson.words.shuffled().prefix(3) {
            result.append(self.word(word, pool: wordPool))
        }
        for phrase in phrases.prefix(2) {
            result.append(listen(phrase, pool: chapterPhrases))
        }
        if phrases.count > 2 {
            result.append(blank(phrases[2], words: lesson.words, pool: wordPool))
        }
        for phrase in phrases.suffix(2) {
            result.append(order(phrase, pool: chapterPhrases))
        }
        if phrases.count > 1 {
            result.append(meaning(phrases[1], pool: chapterPhrases))
        }
        if let last = phrases.last {
            result.append(translate(last))
        }
        for phrase in phrases.shuffled().prefix(2) {
            result.append(speak(phrase))
        }
        // 레슨에 질문 문장이 있으면 직접 답해 보는 문제로 마무리한다.
        if let question = phrases.first(where: { $0.en.hasSuffix("?") }) {
            result.append(answer(question))
        }
        return result
    }

    /// 복습: 약한 표현 위주로 만든다. 발음이 약한 문장은 말하기 문제로 낸다.
    static func review(items: [ReviewItem]) -> [Exercise] {
        let course = Course.shared
        var result: [Exercise] = []
        for (i, item) in items.enumerated() {
            let phrase = Phrase(en: item.en, ko: item.ko)
            if item.isWord {
                result.append(word(phrase, pool: course.allWords))
            } else if item.kind == .pronunciation {
                result.append(speak(phrase))
            } else {
                switch i % 3 {
                case 0: result.append(order(phrase, pool: course.allPhrases))
                case 1: result.append(listen(phrase, pool: course.allPhrases))
                default: result.append(blank(phrase, words: [], pool: course.allWords))
                }
            }
        }
        return result
    }

    // MARK: - 유형별

    static func word(_ word: Phrase, pool: [Phrase]) -> Exercise {
        var options = [word.ko]
        for candidate in pool.shuffled() where options.count < 4 {
            if candidate.ko != word.ko, candidate.en.lowercased() != word.en.lowercased(), !options.contains(candidate.ko) {
                options.append(candidate.ko)
            }
        }
        return Exercise(kind: .word, source: word, prompt: word.en, options: options.shuffled(), answer: word.ko, tiles: [])
    }

    static func listen(_ phrase: Phrase, pool: [Phrase]) -> Exercise {
        var options = [phrase.en]
        for candidate in pool.shuffled() where options.count < 3 {
            if !options.contains(candidate.en) { options.append(candidate.en) }
        }
        return Exercise(kind: .listen, source: phrase, prompt: phrase.en, options: options.shuffled(), answer: phrase.en, tiles: [])
    }

    static func order(_ phrase: Phrase, pool: [Phrase]) -> Exercise {
        let tokens = TextTools.tokens(phrase.en)
        let lowered = Set(tokens.map { $0.lowercased() })
        var tiles = tokens
        var extra = 0
        for candidate in pool.shuffled() where extra < 2 {
            for token in TextTools.tokens(candidate.en).shuffled() {
                if !lowered.contains(token.lowercased()), !tiles.contains(where: { $0.lowercased() == token.lowercased() }) {
                    tiles.append(token.lowercased())
                    extra += 1
                    break
                }
            }
        }
        var shuffled = tiles.shuffled()
        if shuffled == tiles, tiles.count > 1 { shuffled = tiles.reversed() }
        return Exercise(kind: .order, source: phrase, prompt: phrase.ko, options: [], answer: tokens.joined(separator: " "), tiles: shuffled)
    }

    static func blank(_ phrase: Phrase, words: [Phrase], pool: [Phrase]) -> Exercise {
        let tokens = TextTools.tokens(phrase.en)
        let known = Set(words.map { $0.en.lowercased() })
        // 레슨 단어가 문장에 있으면 그 단어를, 없으면 가장 긴 단어를 비운다.
        let candidates = tokens.count > 1 ? Array(tokens.dropFirst()) : tokens
        let target = candidates.first { known.contains($0.lowercased()) }
            ?? candidates.max { $0.count < $1.count }
            ?? phrase.en
        // 단어 단위로 찾아 비운다. (다른 단어 안의 같은 글자를 건드리지 않게)
        var pieces = phrase.en.components(separatedBy: " ")
        let punctuation = CharacterSet(charactersIn: ".,!?\"")
        if let i = pieces.firstIndex(where: { $0.trimmingCharacters(in: punctuation) == target }) {
            pieces[i] = pieces[i].replacingOccurrences(of: target, with: "_____")
        }
        let prompt = pieces.joined(separator: " ")
        var options = [target]
        for candidate in pool.shuffled() where options.count < 4 {
            let word = candidate.en
            if !word.contains(" "), !options.contains(where: { $0.lowercased() == word.lowercased() }),
               !tokens.contains(where: { $0.lowercased() == word.lowercased() }) {
                options.append(word)
            }
        }
        return Exercise(kind: .blank, source: phrase, prompt: prompt, options: options.shuffled(), answer: target, tiles: [])
    }

    static func meaning(_ phrase: Phrase, pool: [Phrase]) -> Exercise {
        var options = [phrase.ko]
        for candidate in pool.shuffled() where options.count < 3 {
            if !options.contains(candidate.ko) { options.append(candidate.ko) }
        }
        return Exercise(kind: .meaning, source: phrase, prompt: phrase.en, options: options.shuffled(), answer: phrase.ko, tiles: [])
    }

    static func translate(_ phrase: Phrase) -> Exercise {
        Exercise(kind: .translate, source: phrase, prompt: phrase.ko, options: [], answer: phrase.en, tiles: [])
    }

    static func answer(_ question: Phrase) -> Exercise {
        Exercise(kind: .answer, source: question, prompt: question.en, options: [], answer: "", tiles: [])
    }

    /// 무한 연습: 지금 레벨까지의 표현에서 무작위로 10문제를 만든다. 몇 번이든 새로 만들 수 있다.
    /// AI·마이크 없이 풀 수 있는 유형만 써서 인터넷이 없어도 계속할 수 있다.
    static func practice(level: Int) -> [Exercise] {
        let course = Course.shared
        let lessons = course.allLessons.filter { $0.kind == .normal && $0.level <= max(1, level) }
        let phrases = lessons.flatMap { $0.phrases }.shuffled()
        let words = lessons.flatMap { $0.words }.shuffled()
        var result: [Exercise] = []
        for (i, phrase) in phrases.prefix(7).enumerated() {
            switch i % 4 {
            case 0: result.append(listen(phrase, pool: phrases))
            case 1: result.append(order(phrase, pool: phrases))
            case 2: result.append(meaning(phrase, pool: phrases))
            default: result.append(blank(phrase, words: [], pool: course.allWords))
            }
        }
        for item in words.prefix(3) {
            result.append(word(item, pool: course.allWords))
        }
        return result.shuffled()
    }

    /// 회화에서 교정받은 문장으로 만드는 문법 연습: 틀렸던 문장을 보고 올바른 문장을 배열한다.
    static func drill(_ records: [CorrectionRecord]) -> [Exercise] {
        var result: [Exercise] = []
        for record in records {
            let phrase = Phrase(en: record.better, ko: record.note)
            let base = order(phrase, pool: Course.shared.allPhrases)
            guard base.tiles.count >= 3 else { continue }
            result.append(Exercise(kind: .fix, source: phrase, prompt: record.said, options: [], answer: base.answer, tiles: base.tiles))
        }
        return result
    }

    static func speak(_ phrase: Phrase) -> Exercise {
        Exercise(kind: .speak, source: phrase, prompt: phrase.en, options: [], answer: phrase.en, tiles: [])
    }
}
