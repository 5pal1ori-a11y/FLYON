import Foundation

// 앱 안에 저장하는 데이터. 대화·작업 기록·기억은 모두 이 기기의 파일로만 저장한다.

enum Role: String, Codable {
    case user
    case assistant
}

enum TaskStatus: String, Codable {
    case running
    case awaitingApproval
    case completed
    case failed
    case cancelled
}

enum StepStatus: String, Codable {
    case running
    case waiting     // 사용자 승인을 기다리는 중
    case done
    case failed
    case rejected    // 사용자가 승인하지 않음
}

struct TaskStep: Codable, Identifiable, Equatable {
    var id: String
    var tool: String
    var title: String
    var status: StepStatus
    var detail: String
}

struct SourceLink: Codable, Identifiable, Equatable {
    var title: String
    var url: String
    var id: String { url }
}

struct Verification: Codable, Equatable {
    /// passed | corrected | warning | unverified | skipped
    var status: String
    var notes: [String]
}

/// 요청 하나를 수행한 기록. 진행 화면과 작업 기록에 그대로 쓰인다.
struct TaskRun: Codable, Equatable {
    var title: String = ""
    var isTask: Bool = false          // 여러 단계의 작업인지, 단순 대화인지
    var plan: [String] = []
    var steps: [TaskStep] = []
    var status: TaskStatus = .running
    var sources: [SourceLink] = []
    var verification: Verification?
    var errorMessage: String?
    var startedAt: Date = Date()
    var finishedAt: Date?

    var hasDetail: Bool { isTask || !steps.isEmpty }
}

struct ChatMessage: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var role: Role
    var text: String
    var createdAt: Date = Date()
    var attachmentNames: [String] = []   // 사용자 메시지에 붙인 파일 이름
    var task: TaskRun?                   // 비서 메시지의 실행 기록
}

/// 첨부 파일에서 꺼낸 글자. 원본 파일은 보관하지 않는다.
struct AttachedFile: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var kind: String        // pdf | image | text | csv | docx | xlsx
    var text: String
    var truncated: Bool
    var note: String        // "12쪽 · 글자 인식" 같은 처리 요약
}

struct Conversation: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var title: String = "새 대화"
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var messages: [ChatMessage] = []
    var files: [AttachedFile] = []
}

struct MemoryItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var content: String
    var createdAt: Date = Date()
    /// user: 사용자가 직접 입력, suggested: AI 가 제안하고 사용자가 승인
    var origin: String = "user"
}

/// 승인 화면에 보여 줄 내용. 모델이 쓴 설명이 아니라 실제 실행 인자로 만든다.
struct ApprovalRequest: Identifiable, Equatable {
    var id: String
    var action: String                       // 실행할 작업
    var target: String                       // 실행 대상
    var changes: [ApprovalField]             // 변경될 데이터
    var outcome: String                      // 예상 결과
    var reversibility: String                // 취소 가능 여부
}

struct ApprovalField: Identifiable, Equatable {
    var label: String
    var value: String
    var id: String { label }
}

struct Limits: Equatable {
    var dailyLimit: Int
    var remainingToday: Int
}
