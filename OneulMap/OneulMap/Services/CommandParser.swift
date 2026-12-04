import Foundation

/// 자연어 요청을 규칙으로 해석한다. AI 모델은 아직 연결되어 있지 않으며,
/// 여기서 알아듣지 못한 요청에는 지어내지 않고 "지원하지 않는다"고 답한다.
enum CommandParser {
    enum Intent: Equatable {
        case route(destination: String, mode: TravelMode)
        case today
        case unsupported
    }

    static func parse(_ input: String) -> Intent {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .unsupported }

        if text.contains("일정") || text.contains("스케줄") || text.contains("언제 출발") {
            if destination(in: text) == nil { return .today }
        }
        if let destination = destination(in: text) {
            return .route(destination: destination, mode: mode(in: text))
        }
        return .unsupported
    }

    static func mode(in text: String) -> TravelMode {
        if text.contains("걸어") || text.contains("도보로") { return .walking }
        if text.contains("운전") || text.contains("자동차") || text.contains("차로") { return .driving }
        return .transit
    }

    /// "강남역까지 가는 법", "서울역으로 가려면", "인천공항 가는 방법" 같은 문장에서 목적지를 뽑는다.
    static func destination(in text: String) -> String? {
        let patterns = [
            "(.+?)(?:까지|으로|에|로)\\s*(?:(?:걸어서|걸어|도보로|차로|운전해서|대중교통으로|빨리|어떻게)\\s*)*(?:가는|가려|가야|갈|가자|가줘|가고)",
            "(.+?)\\s+가는\\s*(?:방법|법|길)",
            "(.+?)(?:까지|으로|로)\\s*(?:어떻게|얼마나|몇\\s*분)"
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            guard let match = regex.firstMatch(in: text, range: range),
                  let captured = Range(match.range(at: 1), in: text) else { continue }
            let cleaned = clean(String(text[captured]))
            if !cleaned.isEmpty { return cleaned }
        }
        return nil
    }

    private static func clean(_ raw: String) -> String {
        var value = raw
        // "내일 오전 9시까지 회사" 같은 문장에서 시각 표현을 덜어낸다.
        if let time = try? NSRegularExpression(pattern: "(?:오전|오후)?\\s*\\d+시(?:\\s*\\d+분)?(?:\\s*반)?(?:까지)?") {
            value = time.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..., in: value), withTemplate: " ")
        }
        // "공항까지 가장 안정적" 처럼 목적지 뒤에 말이 붙으면 "까지" 앞만 쓴다.
        if let marker = value.range(of: "까지") {
            value = String(value[..<marker.lowerBound])
        }
        let fillers = [
            "지금", "가장", "제일", "빨리", "빠르게", "안정적으로", "여기서", "현재 위치에서",
            "비가 오니까", "비 오니까", "걷는 거 적은 경로로", "걷는 거 적게", "오늘", "내일"
        ]
        for filler in fillers {
            value = value.replacingOccurrences(of: filler, with: " ")
        }
        return value.split(separator: " ").joined(separator: " ")
    }
}
