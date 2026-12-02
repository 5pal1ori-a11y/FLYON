import Foundation

// AONE 엔진: 외부 AI·서버 없이 기기 안에서 요청을 이해하고 작업을 계획한다.
//
//   1. 문장을 요청 단위로 나누고 (analyze)
//   2. 요청마다 무엇을 원하는지 규칙으로 분류하고 (classify)
//   3. 필요한 도구를 순서대로 고르고 (advance → .need)
//   4. 도구가 실제로 실행된 결과만 가지고 답을 쓴다 (advance → .done)
//
// 언어 모델이 아니다. 정해진 종류의 요청만 이해하고, 모르는 요청은 모른다고 답한다.

struct BrainDocument {
    let id: String
    let title: String
    let kind: String
    let text: String
}

struct BrainToolResult {
    let name: String
    let arguments: JSONValue
    /// done / denied / failed
    let status: String
    let result: JSONValue?
    let summary: String
}

enum BrainTurn {
    case user(text: String, attachmentIDs: [String])
    case assistant(text: String, tools: [BrainToolResult])
}

struct BrainHistoryItem {
    let date: Date
    let text: String
}

struct BrainContext {
    var now: Date
    var calendar: Calendar
    var userName: String = ""
    var memories: [String] = []
    var documents: [BrainDocument] = []
    /// 다른 대화에서 요청했던 것과 실행한 작업 (기억 찾기용)
    var history: [BrainHistoryItem] = []
    var turns: [BrainTurn]
}

struct PlannedCall: Equatable {
    let name: String
    let arguments: JSONValue
}

enum BrainStep: Equatable {
    case reply(String)
    case tools([PlannedCall])
}

enum Brain {
    // MARK: 요청의 종류

    enum DocumentTask: Equatable {
        case summarize, risks, table, ask, translate
    }

    enum Intent: Equatable {
        case listEvents(start: Date, end: Date, label: String)
        case createEvent(title: String, start: Date?, minutes: Int)
        case listReminders
        case createReminder(title: String, due: Date?)
        case briefing(start: Date, end: Date, label: String)
        case searchContacts(name: String)
        case mail(name: String?, address: String?, subject: String, body: String)
        case call(name: String?, number: String?)
        case searchDocuments(query: String)
        case document(DocumentTask, question: String)
        case makeDocument(title: String, fromAttachment: Bool)
        case meetingPrep(start: Date, end: Date, label: String)
        case saveMemory(text: String)
        case recall(query: String)
        case automation(title: String, prompt: String, hour: Int, minute: Int, weekdays: [Int])
        case dateInfo
        case math(Double, String)
        case smalltalk(String)
        case needsDetail(String)
        case unknown
    }

    private enum Progress {
        case need([PlannedCall])
        case done(String)
    }

    static let askSuffix = "알려 주세요."

    // MARK: 한 단계 진행

    static func next(_ context: BrainContext) -> BrainStep {
        // 마지막 사용자 메시지와, 그 뒤에 이미 실행한 도구 결과
        var text = ""
        var attachmentIDs: [String] = []
        var results: [BrainToolResult] = []
        var previousUser: String?
        var previousReply: String?
        var found = false
        for turn in context.turns.reversed() {
            switch turn {
            case .assistant(let reply, let tools):
                if found {
                    if previousReply == nil { previousReply = reply }
                } else {
                    results.insert(contentsOf: tools, at: 0)
                }
            case .user(let userText, let ids):
                if found {
                    if previousUser == nil { previousUser = userText }
                } else {
                    text = userText
                    attachmentIDs = ids
                    found = true
                }
            }
            if previousUser != nil { break }
        }
        guard found else { return .reply(helpText) }

        let targets = documentTargets(text: text, attachmentIDs: attachmentIDs, context: context)
        var intents = analyze(text, context: context, hasDocument: !attachmentIDs.isEmpty)
        // 바로 앞에서 빠진 정보를 물어봤고 이번 말이 그 답이면, 앞 요청과 합쳐서 다시 이해한다.
        if intents.allSatisfy({ $0 == .unknown }), let previousUser, let previousReply, previousReply.hasSuffix(askSuffix) {
            let merged = analyze(text + " " + previousUser, context: context, hasDocument: !attachmentIDs.isEmpty)
            if !merged.allSatisfy({ $0 == .unknown }) { intents = merged }
        }

        var queue = results[...]
        var replies: [String] = []
        for intent in intents {
            switch advance(intent, queue: &queue, context: context, targets: targets) {
            case .need(let calls):
                return .tools(calls)
            case .done(let reply):
                if !reply.isEmpty, !replies.contains(reply) { replies.append(reply) }
            }
        }
        return .reply(replies.isEmpty ? unknownText : replies.joined(separator: "\n\n"))
    }

    /// 대화 제목: 첫 요청을 짧게 줄인다.
    static func title(for text: String) -> String {
        var value = Rx.squeeze(text.components(separatedBy: .newlines).first ?? text)
        value = Rx.replace("\\s*(?:좀\\s*)?(?:해\\s*)?(?:줘|주세요|줄래|주라|줘요|부탁해|부탁해요|부탁드려요)[.!?~]*$", in: value)
        value = Rx.replace("[.!?~]+$", in: value)
        return value.isEmpty ? "새 대화" : String(value.prefix(22))
    }

    // MARK: 문장 나누기

    static func analyze(_ text: String, context: BrainContext, hasDocument: Bool) -> [Intent] {
        let flat = Rx.squeeze(text.replacingOccurrences(of: "\n", with: " "))
        guard !flat.isEmpty else {
            return hasDocument ? [.document(.summarize, question: "")] : [.unknown]
        }
        // 반복 일정(요일 나열)이나 따옴표가 있으면 쉼표로 나누지 않는다.
        let keepWhole = Rx.has("매일|매주|평일|주말마다|마다|[\"“”'‘’]", flat)
        var clauses = [flat]
        if !keepWhole {
            var marked = Rx.replace("\\s*(?:(?<![0-9]),|,(?![0-9])|그리고|그\\s*다음에|그런\\s*다음|그\\s*후에)\\s*", in: flat, with: "\u{1}")
            marked = Rx.replace("(주고|넣고|보내고|추가하고|등록하고|만들고|찾고|정리하고|요약하고|확인하고|저장하고|잡고)\\s+", in: marked, with: "$1\u{1}")
            clauses = marked.components(separatedBy: "\u{1}").map { Rx.squeeze($0) }.filter { !$0.isEmpty }
        }

        var intents: [Intent] = []
        var clauseTexts: [String] = []
        var lastDay: Date?
        for clause in clauses {
            var intent = classify(clause, context: context, inheritedDay: lastDay, hasDocument: hasDocument)
            var used = clause
            // 뜻을 알 수 없는 조각은 앞 조각에 붙여서 다시 본다. ("내일 3시" + "치과 예약 넣어 줘")
            if intent == .unknown, let previous = clauseTexts.last {
                let joined = previous + " " + clause
                let retry = classify(joined, context: context, inheritedDay: lastDay, hasDocument: hasDocument)
                if retry != .unknown {
                    intents.removeLast()
                    clauseTexts.removeLast()
                    intent = retry
                    used = joined
                }
            }
            let when = KoreanDate.parse(used, now: context.now, calendar: context.calendar)
            if let day = when.day ?? when.rangeStart { lastDay = day }
            intents.append(intent)
            clauseTexts.append(used)
        }
        // 아는 요청이 하나라도 있으면 모르는 조각은 버린다.
        if intents.contains(where: { $0 != .unknown }) { intents.removeAll { $0 == .unknown } }
        return intents
    }

    // MARK: 분류

    private static let createVerbs = "넣어|넣자|추가|등록|잡아|잡자|만들어|저장|적어|기록|예약해"
    private static let listVerbs = "알려|보여|정리|뭐|뭔|확인|있어|있나|있니|있는지|요약|브리핑|목록|어때|어떻게|말해|불러"
    private static let requestTail = "\\s*(?:좀\\s*)?(?:해\\s*)?(?:줘|주세요|줄래|주라|줘요|둬|놔|놓아\\s*줘|부탁해|부탁해요|부탁드려요|바랍니다|할래|하자|해|해요)?[.!?~]*\\s*$"

    static func classify(_ clause: String, context: BrainContext, inheritedDay: Date?, hasDocument: Bool) -> Intent {
        let calendar = context.calendar
        let when = KoreanDate.parse(clause, now: context.now, calendar: calendar)
        let moment = KoreanDate.moment(when, now: context.now, calendar: calendar, fallbackDay: when.day == nil ? inheritedDay : nil)
        func has(_ pattern: String) -> Bool { Rx.has(pattern, clause) }

        // ── 자동화 (반복)
        if has("매일|매주|평일|주말마다|요일마다|마다|날마다"), when.hour != nil, !has("일정\\s*(?:넣어|추가|등록)") {
            var weekdays: [Int] = []
            if has("평일") {
                weekdays = [2, 3, 4, 5, 6]
            } else if has("주말") {
                weekdays = [1, 7]
            } else {
                let names: [(String, Int)] = [("일", 1), ("월", 2), ("화", 3), ("수", 4), ("목", 5), ("금", 6), ("토", 7)]
                for (name, index) in names where has("\(name)요일|매주\\s*[월화수목금토일,·\\s]*\(name)(?=[,·\\s]|마다|에|$)") {
                    weekdays.append(index)
                }
            }
            var task = Rx.blank(when.consumed, in: clause)
            task = Rx.replace("매일|매주|평일(?:에|마다)?|주말(?:에|마다)?|날마다|[월화수목금토일]요일(?:마다|에)?|마다|아침|저녁|오전|오후|밤|새벽", in: task, with: " ")
            task = Rx.replace("(?:^|\\s)(?:에는|에|부터)(?=\\s|$)", in: task, with: " ")
            task = Rx.squeeze(task)
            if task.isEmpty { return .needsDetail("반복해서 할 일을 함께 \(askSuffix)") }
            var prompt = task
            if !Rx.has("오늘|내일|이번\\s*주|다음\\s*주", prompt) { prompt = "오늘 " + prompt }
            let title = String(Rx.replace(requestTail, in: Rx.replace("(?:을|를)?\\s*(?:알려|보여|정리해|요약해|만들어)", in: task)).prefix(20))
            return .automation(title: title.isEmpty ? "반복 작업" : Rx.squeeze(title), prompt: prompt, hour: when.hour ?? 8, minute: when.minute ?? 0, weekdays: weekdays)
        }

        // ── 기억하기
        if has("기억해\\s*(?:줘|둬|주세요|놔)|기억해$|기억해\\.|메모해\\s*(?:줘|둬)|외워\\s*(?:줘|둬)"), !has("기억해\\?|기억나") {
            var memory = Rx.replace("(?:이거|이걸|그거|라고|다고|라는\\s*걸|는\\s*걸|을|를)?\\s*(?:꼭\\s*)?(?:기억해|메모해|외워)\\s*(?:줘|둬|주세요|놔)?[.!?~]*", in: clause)
            memory = Rx.squeeze(Rx.replace("^(?:나는|난|내가|저는|전|제가)\\s+", in: memory))
            return memory.count < 2 ? .needsDetail("기억할 내용을 함께 \(askSuffix)") : .saveMemory(text: memory)
        }

        let email = Rx.first("[A-Z0-9._%+\\-]+@[A-Z0-9.\\-]+\\.[A-Z]{2,}", clause)?.group(0)
        let phone = Rx.first("(?<![\\d:])(\\+?\\d[\\d\\- ]{6,}\\d)(?![\\d:])", clause)?.group(1)

        // ── 메일
        if has("메일|이메일|e-?mail"), has("보내|써|쓰|작성|전송|초안|답장") {
            let name = Rx.first("([가-힣A-Za-z]{2,12}?)\\s*(?:님|씨|선생님|대리님?|과장님?|팀장님?|부장님?|교수님)?\\s*(?:에게|한테|께)", clause)?.group(1)
            var content = ""
            if let quote = Rx.first("[\"“‘']([^\"”’']{2,})[\"”’']", clause)?.group(1) {
                content = quote
            } else if let said = Rx.first("(?:에게|한테|께)\\s*(.+?)(?:이라고|라고|다고)\\s*(?:메일|이메일)", clause)?.group(1) {
                content = said
            }
            var topic = Rx.blank(Rx.all("[A-Z0-9._%+\\-]+@[A-Z0-9.\\-]+\\.[A-Z]{2,}", clause).map(\.range), in: clause)
            topic = Rx.replace("[\"“‘'][^\"”’']*[\"”’']", in: topic, with: " ")
            topic = Rx.replace("[가-힣A-Za-z]{2,12}?\\s*(?:님|씨|선생님|대리님?|과장님?|팀장님?|부장님?|교수님)?\\s*(?:에게|한테|께)", in: topic, with: " ")
            topic = Rx.replace("(?:이라고|라고|다고)?\\s*(?:으로|로)?\\s*(?:메일|이메일|e-?mail)(?:을|를|도|로)?\\s*(?:하나\\s*)?(?:초안\\s*)?(?:보내|써|쓰|작성|전송|답장)[가-힣\\s]*[.!?~]*$", in: topic, with: " ")
            topic = Rx.squeeze(Rx.replace("(?:으로|로)$", in: Rx.squeeze(topic)))
            let subject = topic.isEmpty ? (content.isEmpty ? "안녕하세요" : String(content.prefix(30))) : topic
            let about = Rx.has("관련|관해|대해|건$", topic) ? topic : (topic.isEmpty ? "" : topic + " 관련")
            let greeting = "안녕하세요" + (name.map { ", \($0)님" } ?? "") + "."
            let main = content.isEmpty
                ? (about.isEmpty ? "(전하실 내용을 여기에 적어 주세요)" : "\(about)하여 연락드립니다.\n\n(전하실 내용을 여기에 적어 주세요)")
                : content
            let signature = context.userName.isEmpty ? "" : "\n\(context.userName) 드림"
            let body = "\(greeting)\n\n\(main)\n\n감사합니다.\(signature)"
            if name == nil, email == nil { return .needsDetail("메일을 받을 사람의 이름이나 주소를 \(askSuffix)") }
            return .mail(name: name, address: email, subject: subject, body: body)
        }

        // ── 연락처 찾기 (전화번호를 묻는 말은 전화 걸기보다 먼저 본다)
        if has("연락처|전화\\s*번호|번호|메일\\s*주소|이메일\\s*주소"), has("찾아|알려|뭐|뭔|검색|확인|보여|몇\\s*번") {
            var name = Rx.replace("(?:의|이|가)?\\s*(?:연락처|전화\\s*번호|휴대폰\\s*번호|핸드폰\\s*번호|번호|메일\\s*주소|이메일\\s*주소)(?:가|이|를|을|는|은|좀)?\\s*(?:좀\\s*)?(?:찾아|알려|뭐|뭔|검색|확인|보여|몇\\s*번)[가-힣\\s]*[.!?~]*$", in: clause)
            name = Rx.squeeze(Rx.replace("(?:님|씨)$", in: Rx.squeeze(name)))
            return name.isEmpty ? .needsDetail("찾을 사람의 이름을 \(askSuffix)") : .searchContacts(name: name)
        }

        // ── 전화
        if has("전화"), has("걸어|해\\s*줘|해줘|연결|하고\\s*싶|해\\s*주세요|할래|해$|해\\.|해야|예약|문의|물어") {
            if let phone { return .call(name: nil, number: phone) }
            let name = Rx.first("([가-힣A-Za-z0-9]{1,14}?)\\s*(?:님|씨)?\\s*(?:에게|한테|께|에|으로|로)\\s*(?:직접\\s*)?(?:다시\\s*)?전화", clause)?.group(1)
                ?? Rx.first("([가-힣A-Za-z0-9]{2,14})\\s+전화", clause)?.group(1)
            guard let name, !Rx.has("^(?:네가|니가|너가|직접|대신|내일|오늘|지금|좀|나|내가)$", name) else {
                return .needsDetail("전화할 사람이나 장소의 이름, 또는 전화번호를 \(askSuffix)")
            }
            return .call(name: name, number: nil)
        }

        // ── 회의 준비 자료
        if has("회의|미팅"), has("준비"), has("자료|문서|노트|메모") {
            let range = KoreanDate.range(when, calendar: calendar) ?? dayRange(offset: 1, context: context)
            return .meetingPrep(start: range.start, end: range.end, label: range.label)
        }

        // ── 문서 다루기
        let mentionsDocument = hasDocument || has("문서|파일|계약서|보고서|자료|PDF|엑셀|첨부|이거|이걸|이것")
        if mentionsDocument {
            if has("번역") { return .document(.translate, question: clause) }
            if has("위험|불리|독소|주의.{0,6}조항|문제.{0,6}조항|조심") { return .document(.risks, question: clause) }
            if has("문서로|보고서를?\\s*(?:만들|작성|써)|보고서로|회의록.{0,4}(?:만들|작성|써)|저장해"), has("만들|작성|써|저장") {
                return .makeDocument(title: documentTitle(clause), fromAttachment: true)
            }
            if has("분석|통계|합계|평균|총합|최대|최소") { return .document(.table, question: clause) }
            if has("요약|정리|핵심|간단히|줄여") { return .document(.summarize, question: clause) }
            if has("찾아|검색|어디|목록|보여"), !hasDocument, has("문서|파일|자료") {
                var query = Rx.replace("(?:관련|에\\s*대한|이름의|이라는)?\\s*(?:문서|파일|자료)(?:를|을|가|이|들)?\\s*(?:좀\\s*)?(?:찾아|검색|어디|목록|보여)[가-힣\\s]*[.!?~]*$", in: clause)
                query = Rx.squeeze(Rx.replace("^(?:내|저장된|보관함의?)\\s*", in: query))
                return .searchDocuments(query: query)
            }
            if hasDocument { return .document(.ask, question: clause) }
        }
        if has("문서|보고서|회의록|초안|기획서|양식"), has("만들어|작성해|써\\s*줘|써줘") {
            return .makeDocument(title: documentTitle(clause), fromAttachment: false)
        }

        // ── 할 일
        let mentionsTodo = has("할\\s*일|해야\\s*할|미리\\s*알림|리마인더|투두|to-?do")
        if has("(?:라고|하라고|으라고|자고)\\s*(?:좀\\s*)?(?:알려|리마인드|말해)"), when.hasTime || when.hasDay {
            var title = Rx.blank(when.consumed, in: clause)
            title = Rx.replace("으라고\\s*(?:좀\\s*)?(?:알려|리마인드|말해)[가-힣\\s]*[.!?~]*$", in: title, with: "기")
            title = Rx.replace("하라고\\s*(?:좀\\s*)?(?:알려|리마인드|말해)[가-힣\\s]*[.!?~]*$", in: title, with: "하기")
            title = Rx.replace("(?:라고|자고)\\s*(?:좀\\s*)?(?:알려|리마인드|말해)[가-힣\\s]*[.!?~]*$", in: title)
            title = cleanTitle(title)
            return .createReminder(title: title.isEmpty ? "알림" : title, due: moment ?? when.day)
        }
        if mentionsTodo, has(createVerbs) {
            var title = Rx.blank(when.consumed, in: clause)
            title = Rx.replace("(?:미리\\s*알림|리마인더|투두|to-?do|할\\s*일)(?:에|로|으로|도|을|를)?", in: title, with: " ")
            title = Rx.replace("(?:도|을|를|으로|로|라고)?\\s*(?:좀\\s*)?(?:\(createVerbs))\(requestTail)", in: title)
            title = cleanTitle(Rx.replace("[\"“”'‘’]", in: title))
            return title.isEmpty ? .needsDetail("추가할 할 일의 내용을 \(askSuffix)") : .createReminder(title: title, due: moment ?? when.day)
        }
        let mentionsSchedule = has("일정|스케줄|약속|캘린더|달력|계획")
        if mentionsTodo, has(listVerbs) || has("\\?$") {
            if mentionsSchedule, let range = KoreanDate.range(when, calendar: calendar) {
                return .briefing(start: range.start, end: range.end, label: range.label)
            }
            return .listReminders
        }

        // ── 일정
        if has("일정|스케줄|약속|예약|회의|미팅|모임|수업|캘린더|달력"), has(createVerbs) {
            var title = Rx.blank(when.consumed, in: clause)
            title = Rx.replace("(?:캘린더|달력)에", in: title, with: " ")
            title = Rx.replace("(?:도|을|를|으로|로|라고)?\\s*(?:좀\\s*)?(?:\(createVerbs))\(requestTail)", in: title)
            title = Rx.replace("(?:일정|스케줄)(?:도|을|를|으로|에)?\\s*$", in: Rx.squeeze(title))
            title = cleanTitle(title)
            if has("예약해"), !title.isEmpty, !title.hasSuffix("예약") { title += " 예약" }
            guard let start = moment else {
                return .needsDetail(title.isEmpty ? "추가할 일정의 이름과 날짜·시간을 \(askSuffix)" : "'\(title)' 일정의 날짜와 시간을 \(askSuffix)")
            }
            return .createEvent(title: title.isEmpty ? "일정" : title, start: start, minutes: 60)
        }
        if mentionsSchedule, has(listVerbs) || has("\\?$") || !when.isEmpty {
            let range = KoreanDate.range(when, calendar: calendar) ?? inheritedDay.map { dayRange(for: $0, context: context) } ?? dayRange(offset: 0, context: context)
            return .listEvents(start: range.start, end: range.end, label: range.label)
        }

        // ── "내일 뭐 있어?" 처럼 일정이라는 말 없이 묻는 경우
        if !when.isEmpty, has("뭐\\s*(?:있|해|하지)|비어|한가|바빠|약속\\s*있") {
            let range = KoreanDate.range(when, calendar: calendar) ?? dayRange(offset: 0, context: context)
            return .listEvents(start: range.start, end: range.end, label: range.label)
        }

        // ── 기억 찾기
        if has("기억나|기억해\\?|뭐였|어디였|누구였|언제였|전에|지난번|저번에|예전에|내가\\s*(?:선호|좋아)|나에\\s*대해|내\\s*(?:취향|선호)") {
            return .recall(query: clause)
        }

        // ── 날짜·계산
        if has("오늘.{0,6}(?:며칠|몇\\s*일|무슨\\s*요일|날짜)|지금\\s*몇\\s*시|몇\\s*월\\s*며칠") { return .dateInfo }
        let expression = Rx.replace("(?:은|는)?\\s*(?:얼마|몇|계산)[가-힣\\s]*[?.!~]*$|[=?]\\s*$", in: clause)
        if let value = Calculator.evaluate(expression) { return .math(value, Rx.squeeze(expression)) }

        // ── 인사·도움말
        if has("^(?:안녕|하이|헬로|hello|hi)(?:하세요|\\b|$)|반가워") { return .smalltalk("hello") }
        if has("고마워|감사|땡큐|thank") { return .smalltalk("thanks") }
        if has("너.{0,4}(?:누구|이름|뭐야)|넌\\s*누구|정체|aone.{0,6}(?:뭐|누구)") { return .smalltalk("who") }
        if has("뭐\\s*할\\s*수|무엇을\\s*할\\s*수|뭘\\s*할\\s*수|할\\s*수\\s*있는|도움말|사용법|기능|어떻게\\s*써") { return .smalltalk("help") }
        return .unknown
    }

    private static func cleanTitle(_ text: String) -> String {
        var value = Rx.replace("(?:^|\\s)(?:에는|에|부터|까지|쯤|경|에서)(?=\\s|$)", in: " " + text + " ", with: " ")
        value = Rx.squeeze(value)
        value = Rx.replace("(?:도|을|를|은|는|이|가)$", in: value)
        value = Rx.replace("[.!?~,]+$", in: value)
        return String(Rx.squeeze(value).prefix(60))
    }

    private static func documentTitle(_ clause: String) -> String {
        var value = Rx.replace("(?:을|를|로|으로)?\\s*(?:좀\\s*)?(?:만들어|작성해|써|저장해)[가-힣\\s]*[.!?~]*$", in: clause)
        value = Rx.replace("^(?:이\\s*(?:문서|파일|자료)(?:를|을)?|이거|이걸|이것을?)\\s*", in: Rx.squeeze(value))
        value = Rx.replace("(?:분석해서|정리해서|요약해서|읽고|바탕으로|가지고)\\s*", in: value, with: " ")
        value = Rx.squeeze(Rx.replace("문서$", in: Rx.squeeze(value)))
        return value.isEmpty ? "새 문서" : String(value.prefix(40))
    }

    private static func dayRange(offset: Int, context: BrainContext) -> (start: Date, end: Date, label: String) {
        let today = context.calendar.startOfDay(for: context.now)
        let day = context.calendar.date(byAdding: .day, value: offset, to: today) ?? today
        return dayRange(for: day, context: context)
    }

    private static func dayRange(for day: Date, context: BrainContext) -> (start: Date, end: Date, label: String) {
        let end = context.calendar.date(byAdding: .day, value: 1, to: day) ?? day
        return (day, end, KoreanDate.dayLabel(day, calendar: context.calendar))
    }

    // MARK: 문서 고르기

    static func documentTargets(text: String, attachmentIDs: [String], context: BrainContext) -> [BrainDocument] {
        func find(_ ids: [String]) -> [BrainDocument] {
            ids.compactMap { id in context.documents.first { $0.id == id } }
        }
        let attached = find(attachmentIDs)
        if !attached.isEmpty { return attached }
        // 문장에 문서 제목이 들어 있으면 그 문서
        let words = TextAnalysis.terms(text)
        let named = context.documents.filter { document in
            let title = Set(TextAnalysis.terms(document.title))
            return !title.isEmpty && title.isSubset(of: Set(words))
        }
        if let first = named.first { return [first] }
        // 이 대화에서 가장 최근에 첨부한 문서
        for turn in context.turns.reversed() {
            if case .user(_, let ids) = turn, !find(ids).isEmpty { return find(ids) }
        }
        return []
    }

    // MARK: 요청 실행

    private static func take(_ name: String, _ queue: inout ArraySlice<BrainToolResult>) -> BrainToolResult? {
        guard let first = queue.first, first.name == name else { return nil }
        queue.removeFirst()
        return first
    }

    private static func call(_ name: String, _ arguments: [String: JSONValue]) -> PlannedCall {
        PlannedCall(name: name, arguments: .object(arguments))
    }

    /// 도구가 끝난 뒤 한 줄로 알린다. 실행되지 않았으면 그대로 말한다.
    private static func outcome(_ result: BrainToolResult) -> String {
        let summary = result.summary.trimmingCharacters(in: .whitespaces)
        if summary.isEmpty { return result.status == "done" ? "완료했어요." : "실행하지 못했어요." }
        return summary.hasSuffix(".") ? summary : summary + "."
    }

    private static func advance(_ intent: Intent, queue: inout ArraySlice<BrainToolResult>, context: BrainContext, targets: [BrainDocument]) -> Progress {
        let calendar = context.calendar
        switch intent {
        case .listEvents(let start, let end, let label):
            guard let result = take("list_calendar_events", &queue) else {
                return .need([call("list_calendar_events", ["start": .string(KoreanDate.wire(start, calendar: calendar)), "end": .string(KoreanDate.wire(end, calendar: calendar))])])
            }
            return .done(eventsText(result, label: label, multiDay: end.timeIntervalSince(start) > 86_400 * 1.5, calendar: calendar))

        case .createEvent(let title, let start, let minutes):
            guard let start else { return .done("'\(title)' 일정의 날짜와 시간을 \(askSuffix)") }
            guard let result = take("create_calendar_event", &queue) else {
                return .need([call("create_calendar_event", ["title": .string(title), "start": .string(KoreanDate.wire(start, calendar: calendar)), "duration_minutes": .number(Double(minutes))])])
            }
            return .done(outcome(result))

        case .listReminders:
            guard let result = take("list_reminders", &queue) else { return .need([call("list_reminders", [:])]) }
            return .done(remindersText(result, calendar: calendar))

        case .createReminder(let title, let due):
            guard let result = take("create_reminder", &queue) else {
                var arguments: [String: JSONValue] = ["title": .string(title)]
                if let due { arguments["due"] = .string(KoreanDate.wire(due, calendar: calendar)) }
                return .need([call("create_reminder", arguments)])
            }
            return .done(outcome(result))

        case .briefing(let start, let end, let label):
            guard let events = take("list_calendar_events", &queue) else {
                return .need([
                    call("list_calendar_events", ["start": .string(KoreanDate.wire(start, calendar: calendar)), "end": .string(KoreanDate.wire(end, calendar: calendar))]),
                    call("list_reminders", [:]),
                ])
            }
            guard let reminders = take("list_reminders", &queue) else { return .need([call("list_reminders", [:])]) }
            return .done(eventsText(events, label: label, multiDay: end.timeIntervalSince(start) > 86_400 * 1.5, calendar: calendar) + "\n\n" + remindersText(reminders, calendar: calendar))

        case .searchContacts(let name):
            guard let result = take("search_contacts", &queue) else { return .need([call("search_contacts", ["query": .string(name)])]) }
            guard result.status == "done" else { return .done(outcome(result)) }
            let contacts = result.result?["contacts"]?.list ?? []
            if contacts.isEmpty { return .done("연락처에서 '\(name)'을(를) 찾지 못했어요.") }
            return .done("'\(name)' 연락처예요.\n" + contacts.map(contactLine).joined(separator: "\n"))

        case .mail(let name, let address, let subject, let body):
            var target = address
            if target == nil, let name {
                guard let found = take("search_contacts", &queue) else { return .need([call("search_contacts", ["query": .string(name)])]) }
                guard found.status == "done" else { return .done(outcome(found)) }
                let contacts = (found.result?["contacts"]?.list ?? []).filter { !($0["emails"]?.list ?? []).isEmpty }
                if contacts.isEmpty {
                    return .done("연락처에서 '\(name)' 님의 이메일 주소를 찾지 못했어요. 주소를 넣어 다시 요청해 주세요. 예: name@example.com 으로 메일 써 줘")
                }
                let addresses = contacts.flatMap { ($0["emails"]?.list ?? []).compactMap(\.text) }
                if contacts.count > 1 || addresses.count > 1 {
                    return .done("'\(name)'(으)로 찾은 주소가 여러 개예요. 보낼 주소를 넣어 다시 요청해 주세요.\n" + contacts.map(contactLine).joined(separator: "\n"))
                }
                target = addresses.first
            }
            guard let target else { return .done("메일을 받을 사람의 이름이나 주소를 \(askSuffix)") }
            guard let result = take("compose_email", &queue) else {
                return .need([call("compose_email", ["to": .string(target), "subject": .string(subject), "body": .string(body)])])
            }
            return .done(outcome(result))

        case .call(let name, let number):
            var target = number
            var label = name
            if target == nil, let name {
                guard let found = take("search_contacts", &queue) else { return .need([call("search_contacts", ["query": .string(name)])]) }
                guard found.status == "done" else { return .done(outcome(found)) }
                let contacts = (found.result?["contacts"]?.list ?? []).filter { !($0["phones"]?.list ?? []).isEmpty }
                if contacts.isEmpty {
                    return .done("연락처에서 '\(name)'의 전화번호를 찾지 못했어요. AONE은 인터넷에서 번호를 찾을 수 없으니, 번호를 넣어 다시 요청해 주세요. 예: 02-123-4567 로 전화 걸어 줘")
                }
                let numbers = contacts.flatMap { ($0["phones"]?.list ?? []).compactMap(\.text) }
                if contacts.count > 1 || numbers.count > 1 {
                    return .done("'\(name)'(으)로 찾은 번호가 여러 개예요. 걸 번호를 넣어 다시 요청해 주세요.\n" + contacts.map(contactLine).joined(separator: "\n"))
                }
                target = numbers.first
                label = contacts.first?["name"]?.text ?? name
            }
            guard let target else { return .done("전화할 사람이나 장소의 이름, 또는 전화번호를 \(askSuffix)") }
            guard let result = take("open_dialer", &queue) else {
                var arguments: [String: JSONValue] = ["number": .string(target)]
                if let label { arguments["name"] = .string(label) }
                return .need([call("open_dialer", arguments)])
            }
            let note = result.status == "done" ? " AONE은 통화를 대신할 수 없어서, 통화는 직접 하셔야 해요." : ""
            return .done(outcome(result) + note)

        case .searchDocuments(let query):
            guard let result = take("search_documents", &queue) else { return .need([call("search_documents", ["query": .string(query)])]) }
            guard result.status == "done" else { return .done(outcome(result)) }
            let documents = result.result?["documents"]?.list ?? []
            if documents.isEmpty { return .done(query.isEmpty ? "문서 보관함이 비어 있어요." : "'\(query)'에 맞는 문서를 찾지 못했어요.") }
            let lines = documents.map { "- \($0["title"]?.text ?? "(제목 없음)") (\($0["type"]?.text ?? "문서"))" }
            return .done("문서 \(documents.count)개를 찾았어요. 문서 탭에서 열 수 있어요.\n" + lines.joined(separator: "\n"))

        case .document(let task, let question):
            guard let document = targets.first else {
                return .done("어떤 문서인지 알 수 없어요. 입력창의 + 버튼으로 파일을 첨부하거나, 문서 탭에서 문서를 열고 '질문하기'를 눌러 주세요.")
            }
            return .done(documentText(task, question: question, document: document))

        case .makeDocument(let title, let fromAttachment):
            guard let result = take("create_document", &queue) else {
                let content: String
                var name = title
                if fromAttachment, let document = targets.first {
                    content = reportContent(for: document)
                    if name == "새 문서" || name.count < 6 { name = "\(document.title) 요약 보고서" }
                } else if fromAttachment {
                    return .done("어떤 문서로 만들지 알 수 없어요. 파일을 첨부한 뒤 다시 요청해 주세요.")
                } else {
                    content = outlineContent(title: title)
                }
                return .need([call("create_document", ["title": .string(name), "content": .string(content)])])
            }
            let note = fromAttachment
                ? " 원문에서 중요한 문장을 골라 정리한 것이라, 빠진 내용이 없는지 확인해 주세요."
                : " AONE 엔진은 글을 지어내지 못해서 목차와 틀만 만들었어요. 내용은 문서 탭에서 직접 채워 주세요."
            return .done(outcome(result) + (result.status == "done" ? note : ""))

        case .meetingPrep(let start, let end, let label):
            guard let events = take("list_calendar_events", &queue) else {
                return .need([
                    call("list_calendar_events", ["start": .string(KoreanDate.wire(start, calendar: calendar)), "end": .string(KoreanDate.wire(end, calendar: calendar))]),
                    call("list_reminders", [:]),
                ])
            }
            guard let reminders = take("list_reminders", &queue) else { return .need([call("list_reminders", [:])]) }
            guard let result = take("create_document", &queue) else {
                let content = meetingContent(label: label, events: events, reminders: reminders, calendar: calendar)
                return .need([call("create_document", ["title": .string("\(label) 회의 준비"), "content": .string(content)])])
            }
            return .done(outcome(result) + (result.status == "done" ? " 캘린더의 일정과 남은 할 일을 모아 틀을 만들었어요. 안건과 자료는 직접 채워 주세요." : ""))

        case .saveMemory(let text):
            guard let result = take("save_memory", &queue) else { return .need([call("save_memory", ["text": .string(text)])]) }
            return .done(outcome(result))

        case .recall(let query):
            return .done(recallText(query, context: context))

        case .automation(let title, let prompt, let hour, let minute, let weekdays):
            guard let result = take("create_automation", &queue) else {
                return .need([call("create_automation", [
                    "title": .string(title), "prompt": .string(prompt), "hour": .number(Double(hour)), "minute": .number(Double(minute)),
                    "weekdays": .array(weekdays.map { JSONValue.number(Double($0)) }),
                ])])
            }
            return .done(outcome(result) + (result.status == "done" ? " 시간이 되면 알림을 보내고, 알림을 누르면 실행해요." : ""))

        case .dateInfo:
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "ko_KR")
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "yyyy년 M월 d일 EEEE"
            return .done("오늘은 \(formatter.string(from: context.now))이고, 지금은 \(KoreanDate.timeLabel(context.now, calendar: calendar))예요.")

        case .math(let value, let expression):
            return .done("\(expression) = \(TextAnalysis.format(value))")

        case .smalltalk(let kind):
            switch kind {
            case "hello":
                return .done((context.userName.isEmpty ? "안녕하세요." : "안녕하세요, \(context.userName) 님.") + " 일정, 할 일, 문서, 메일 초안을 도와드릴게요. 무엇을 할까요?")
            case "thanks": return .done("도움이 되었다면 다행이에요.")
            case "who": return .done("저는 AONE이에요. 외부 AI 없이 이 iPhone 안에서 돌아가는 엔진으로, 일정·할 일·연락처·문서·메일 초안·자동화 요청을 이해하고 실행해요. 일반 지식 질문이나 자유로운 대화는 아직 못 해요.")
            default: return .done(helpText)
            }

        case .needsDetail(let question):
            return .done(question)

        case .unknown:
            return .done(unknownText)
        }
    }

    // MARK: 답 쓰기

    static let helpText = """
    이런 요청을 이해해요.
    - 일정: "내일 일정 알려 줘", "금요일 오후 3시에 치과 예약 넣어 줘"
    - 할 일: "할 일 정리해 줘", "우유 사기 할 일에 추가해 줘"
    - 연락처·전화·메일: "김민수 전화번호 알려 줘", "김민수에게 회의 관련 메일 써 줘"
    - 문서: 파일을 첨부하고 "요약해 줘", "위험한 조항 찾아 줘", "보고서로 만들어 줘"
    - 자동화: "평일 아침 8시에 일정 알려 줘"
    - 기억: "회의는 오전이 좋아, 기억해 줘"
    """

    static let unknownText = "그 요청은 아직 이해하지 못했어요. AONE 엔진은 외부 AI 없이 기기 안에서 돌아가서, 일반 지식 질문이나 자유로운 대화는 못 해요.\n\n" + helpText

    private static func contactLine(_ contact: JSONValue) -> String {
        let name = contact["name"]?.text ?? "(이름 없음)"
        let phones = (contact["phones"]?.list ?? []).compactMap(\.text)
        let emails = (contact["emails"]?.list ?? []).compactMap(\.text)
        let details = (phones + emails).joined(separator: ", ")
        return "- \(name)" + (details.isEmpty ? "" : ": \(details)")
    }

    private static func eventsText(_ result: BrainToolResult, label: String, multiDay: Bool, calendar: Calendar) -> String {
        guard result.status == "done" else { return outcome(result) }
        let events = result.result?["events"]?.list ?? []
        if events.isEmpty { return "\(label)에는 캘린더에 일정이 없어요." }
        let lines: [String] = events.map { event in
            let title = event["title"]?.text ?? "(제목 없음)"
            var time = "하루 종일"
            if event["all_day"] != .bool(true), let start = event["start"]?.text.flatMap({ KoreanDate.fromWire($0, calendar: calendar) }) {
                time = KoreanDate.timeLabel(start, calendar: calendar)
                if multiDay { time = KoreanDate.dayLabel(start, calendar: calendar) + " " + time }
            } else if multiDay, let start = event["start"]?.text.flatMap({ KoreanDate.fromWire($0, calendar: calendar) }) {
                time = KoreanDate.dayLabel(start, calendar: calendar) + " 하루 종일"
            }
            let place = event["location"]?.text.map { " (\($0))" } ?? ""
            return "- \(time) \(title)\(place)"
        }
        return "\(label) 일정은 \(events.count)개예요.\n" + lines.joined(separator: "\n")
    }

    private static func remindersText(_ result: BrainToolResult, calendar: Calendar) -> String {
        guard result.status == "done" else { return outcome(result) }
        let reminders = result.result?["reminders"]?.list ?? []
        if reminders.isEmpty { return "미리 알림에 남은 할 일이 없어요." }
        let lines: [String] = reminders.prefix(20).map { reminder in
            let title = reminder["title"]?.text ?? "(제목 없음)"
            guard let due = reminder["due"]?.text.flatMap({ KoreanDate.fromWire($0, calendar: calendar) }) else { return "- \(title)" }
            return "- \(title) (\(KoreanDate.dayLabel(due, calendar: calendar))까지)"
        }
        let more = reminders.count > 20 ? "\n외 \(reminders.count - 20)개" : ""
        return "남은 할 일은 \(reminders.count)개예요.\n" + lines.joined(separator: "\n") + more
    }

    private static func documentText(_ task: DocumentTask, question: String, document: BrainDocument) -> String {
        let source = "원문에 있는 문장을 그대로 골라 보여 드려요. 빠진 내용이 있을 수 있으니 중요한 문서는 직접 확인해 주세요."
        switch task {
        case .translate:
            return "번역은 아직 못 해요. AONE 엔진은 외부 AI 없이 동작해서 다른 언어로 옮기는 기능이 없어요."
        case .summarize:
            if let stats = TextAnalysis.tableStats(document.text), document.kind == "xlsx" || document.kind == "csv" {
                return tableText(stats, title: document.title)
            }
            let summary = TextAnalysis.summarize(document.text)
            guard !summary.points.isEmpty else { return "'\(document.title)'에서 요약할 문장을 찾지 못했어요." }
            var text = "'\(document.title)'의 핵심 문장 \(summary.points.count)개예요. (전체 \(summary.sentenceCount)문장)\n" + summary.points.map { "- \($0)" }.joined(separator: "\n")
            if !summary.keywords.isEmpty { text += "\n\n자주 나온 낱말: " + summary.keywords.joined(separator: ", ") }
            return text + "\n\n" + source
        case .risks:
            let clauses = TextAnalysis.riskClauses(document.text)
            if clauses.isEmpty { return "'\(document.title)'에서 위약금, 해지, 자동 갱신, 면책 같은 표현을 찾지 못했어요. 표현을 찾아본 것일 뿐 법률 검토는 아니에요." }
            return "'\(document.title)'에서 다시 확인해 볼 표현이 든 문장 \(clauses.count)개예요.\n" + clauses.map { "- [\($0.label)] \($0.sentence)" }.joined(separator: "\n")
                + "\n\n정해 둔 표현이 들어 있는 문장을 찾은 것일 뿐, 유리·불리를 판단한 것이 아니에요. 계약 전에는 전문가의 검토를 받으세요."
        case .table:
            guard let stats = TextAnalysis.tableStats(document.text) else {
                return "'\(document.title)'에서 숫자로 된 표를 찾지 못했어요. 엑셀이나 CSV 파일이면 열별 합계와 평균을 계산해 드려요."
            }
            return tableText(stats, title: document.title)
        case .ask:
            let passages = TextAnalysis.passages(for: question, in: document.text)
            if passages.isEmpty { return "'\(document.title)'에서 질문과 관련된 문장을 찾지 못했어요. 문서에 나오는 낱말로 다시 물어봐 주세요." }
            return "'\(document.title)'에서 관련된 부분이에요.\n" + passages.map { "- \($0)" }.joined(separator: "\n") + "\n\n" + source
        }
    }

    private static func tableText(_ stats: (rows: Int, columns: [TextAnalysis.ColumnStat]), title: String) -> String {
        let lines = stats.columns.map { column in
            "- \(column.name): 합계 \(TextAnalysis.format(column.sum)), 평균 \(TextAnalysis.format(column.mean)), 최소 \(TextAnalysis.format(column.min)), 최대 \(TextAnalysis.format(column.max))"
        }
        return "'\(title)' 표의 숫자 열을 계산했어요. (자료 \(stats.rows)줄)\n" + lines.joined(separator: "\n")
    }

    private static func reportContent(for document: BrainDocument) -> String {
        var parts = ["# \(document.title) 요약 보고서", "원문: \(document.title)"]
        if let stats = TextAnalysis.tableStats(document.text), document.kind == "xlsx" || document.kind == "csv" {
            parts.append("## 숫자 요약 (자료 \(stats.rows)줄)")
            parts.append(stats.columns.map { "- \($0.name): 합계 \(TextAnalysis.format($0.sum)), 평균 \(TextAnalysis.format($0.mean)), 최소 \(TextAnalysis.format($0.min)), 최대 \(TextAnalysis.format($0.max))" }.joined(separator: "\n"))
        } else {
            let summary = TextAnalysis.summarize(document.text, count: 8)
            parts.append("## 핵심 내용")
            parts.append(summary.points.map { "- \($0)" }.joined(separator: "\n"))
            if !summary.keywords.isEmpty {
                parts.append("## 자주 나온 낱말")
                parts.append(summary.keywords.joined(separator: ", "))
            }
        }
        parts.append("## 확인할 점")
        parts.append("- 이 보고서는 원문에서 문장과 숫자를 골라 정리한 것입니다. 해석이나 결론은 직접 더해 주세요.")
        return parts.joined(separator: "\n\n")
    }

    private static func outlineContent(title: String) -> String {
        """
        # \(title)

        ## 1. 목적
        (이 문서를 쓰는 이유를 적어 주세요)

        ## 2. 배경
        (지금 상황과 필요한 이유)

        ## 3. 주요 내용
        - 
        - 
        - 

        ## 4. 일정과 담당
        - 

        ## 5. 다음에 할 일
        - 
        """
    }

    private static func meetingContent(label: String, events: BrainToolResult, reminders: BrainToolResult, calendar: Calendar) -> String {
        var parts = ["# \(label) 회의 준비"]
        parts.append("## 그날 일정")
        parts.append(eventsText(events, label: label, multiDay: false, calendar: calendar))
        parts.append("## 남은 할 일")
        parts.append(remindersText(reminders, calendar: calendar))
        parts.append("## 안건\n1. \n2. \n3. ")
        parts.append("## 준비할 자료\n- ")
        parts.append("## 회의 뒤 할 일\n- ")
        return parts.joined(separator: "\n\n")
    }

    private static func recallText(_ query: String, context: BrainContext) -> String {
        let cleaned = Rx.replace("기억나|기억해|뭐였|어디였|누구였|언제였|전에|지난번|저번에|예전에|내가|나에\\s*대해|알려|줘|지\\?*", in: query, with: " ")
        let terms = Set(TextAnalysis.terms(cleaned))
        func score(_ text: String) -> Int {
            let words = Set(TextAnalysis.terms(text))
            return terms.reduce(0) { total, term in
                total + (words.contains(term) || words.contains(where: { $0.hasPrefix(term) || term.hasPrefix($0) }) ? 1 : 0)
            }
        }
        var lines: [String] = []
        let memories = terms.isEmpty ? context.memories : context.memories.filter { score($0) > 0 }
        if !memories.isEmpty {
            lines.append("기억하고 있는 내용이에요.\n" + memories.prefix(6).map { "- \($0)" }.joined(separator: "\n"))
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.calendar = context.calendar
        formatter.timeZone = context.calendar.timeZone
        formatter.dateFormat = "M월 d일"
        var scoredHistory: [(item: BrainHistoryItem, score: Int)] = []
        for item in context.history {
            let value = score(item.text)
            if value > 0 { scoredHistory.append((item, value)) }
        }
        scoredHistory.sort { left, right in
            left.score == right.score ? left.item.date > right.item.date : left.score > right.score
        }
        let past = Array(scoredHistory.prefix(5))
        if !past.isEmpty {
            let pastLines: [String] = past.map { entry in
                "- " + formatter.string(from: entry.item.date) + ": " + entry.item.text
            }
            lines.append("지난 기록에서 찾았어요.\n" + pastLines.joined(separator: "\n"))
        }
        if lines.isEmpty {
            return "관련된 기억이나 지난 기록을 찾지 못했어요. \"…기억해 줘\"라고 하면 기억해 둘게요."
        }
        return lines.joined(separator: "\n\n")
    }
}
