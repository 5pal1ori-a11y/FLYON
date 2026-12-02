import Foundation

/// 도구 인자처럼 모양이 정해지지 않은 JSON 값.
enum JSONValue: Codable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "지원하지 않는 JSON 값")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let dict) = self { return dict[key] }
        return nil
    }

    /// 글자로 읽는다. 숫자도 글자로 바꿔 준다. (모델이 "60" 과 60 을 섞어 보낸다)
    var text: String? {
        switch self {
        case .string(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case .number(let value):
            return value == value.rounded() ? String(Int(value)) : String(value)
        default:
            return nil
        }
    }

    var int: Int? {
        switch self {
        case .number(let value): return Int(value)
        case .string(let value): return Int(value.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    var list: [JSONValue] {
        if case .array(let values) = self { return values }
        return []
    }
}

/// AI 가 요청한 도구 실행 한 건.
struct ToolCall: Identifiable, Codable, Equatable {
    enum Status: String, Codable {
        case pending          // 아직 시작 전
        case waitingApproval  // 사용자 승인 대기
        case running
        case done
        case denied           // 사용자가 승인하지 않음
        case failed
    }

    var id: String
    var name: String
    var arguments: JSONValue
    var status: Status = .pending
    /// 모델에게 돌려준 결과 (JSON 글자)
    var result: String?
    /// 화면에 보여 줄 한 줄 결과
    var summary: String?
    /// create_document 로 만든 문서
    var documentID: UUID?
}

struct Attachment: Identifiable, Codable, Equatable {
    var id: UUID          // 문서 보관함의 문서 id
    var title: String
    var kind: String
}

/// 대화의 한 줄. 사용자 메시지이거나, AI 의 한 단계(답변 글 + 도구 호출).
struct ChatItem: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case user, assistant }

    var id = UUID()
    var role: Role
    var text: String
    var attachments: [Attachment] = []
    var toolCalls: [ToolCall] = []
    var date = Date()
    /// 이 단계에서 난 오류 (사용자에게 보여 줄 문장)
    var error: String?
}

struct Conversation: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String = "새 대화"
    var items: [ChatItem] = []
    var createdAt = Date()
    var updatedAt = Date()
    var titleGenerated = false
}

struct MemoryItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    var date = Date()
}

struct StoredDocument: Identifiable, Codable, Equatable {
    enum Source: String, Codable {
        case imported   // 사용자가 가져온 파일
        case created    // AI 가 작성한 문서
    }

    var id = UUID()
    var title: String
    var kind: String      // pdf, docx, xlsx, csv, txt, md, image, note
    var text: String      // 추출했거나 작성한 글
    var source: Source
    var createdAt = Date()
    var updatedAt = Date()
    /// 사용자가 글을 고쳤는지 (원본 파일과 다를 수 있음)
    var edited = false
    /// 추출할 때 알려 둘 점 (예: 일부만 읽음)
    var note: String?

    var kindLabel: String {
        switch kind {
        case "pdf": return "PDF"
        case "docx": return "Word"
        case "xlsx": return "Excel"
        case "csv": return "CSV"
        case "md": return "Markdown"
        case "image": return "이미지"
        case "note": return "문서"
        default: return "텍스트"
        }
    }

    var symbol: String {
        switch kind {
        case "pdf": return "doc.richtext"
        case "xlsx", "csv": return "tablecells"
        case "image": return "photo"
        case "note": return "doc.text"
        default: return "doc.plaintext"
        }
    }
}

struct AutomationRun: Identifiable, Codable, Equatable {
    var id = UUID()
    var date = Date()
    var conversationID: UUID?
}

struct Automation: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var prompt: String
    var hour: Int
    var minute: Int
    /// 1=일 ... 7=토. 비어 있으면 매일
    var weekdays: [Int] = []
    var enabled = true
    var createdAt = Date()
    var runs: [AutomationRun] = []

    var scheduleText: String {
        let time = String(format: "%@ %d:%02d", hour < 12 ? "오전" : "오후", hour % 12 == 0 ? 12 : hour % 12, minute)
        let days = weekdays.sorted()
        if days.isEmpty || days.count == 7 { return "매일 \(time)" }
        if days == [2, 3, 4, 5, 6] { return "평일 \(time)" }
        if days == [1, 7] { return "주말 \(time)" }
        let names = ["", "일", "월", "화", "수", "목", "금", "토"]
        return days.filter { (1...7).contains($0) }.map { names[$0] }.joined(separator: "·") + " \(time)"
    }
}

struct AppSettings: Codable, Equatable {
    var consented = false
    var userName = ""
    var speakReplies = false
}

enum AppTab: Hashable {
    case chat, documents, automations, integrations, settings
}

/// 다른 화면에서 채팅으로 넘기는 요청. (문서 요약, 자동화 실행 등)
struct ChatRequest: Equatable {
    var text: String
    var attachments: [Attachment] = []
    var title: String?
    var automationID: UUID?
}
