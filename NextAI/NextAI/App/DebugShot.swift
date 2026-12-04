import Foundation

/// 시뮬레이터 스크린샷용 화면 지정. (.github/workflows/nextai-build-check.yml)
/// 실행 인자 `-screenshotScreen <이름>` 으로 원하는 화면을 예시 데이터와 함께 바로 띄운다.
/// 예시 데이터는 파일로 저장하지 않으며, 릴리스 빌드에서는 항상 nil 이라 아무 동작도 하지 않는다.
enum DebugShot {
    static var screen: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "screenshotScreen")
        #else
        return nil
        #endif
    }

    static var isActive: Bool { screen != nil }

    static var onboardingPage: Int? {
        switch screen {
        case "onboarding-how": return 1
        case "onboarding-consent": return 2
        default: return nil
        }
    }

    /// 메인 화면 위에 바로 띄울 시트 이름 (ChatView.SheetKind 의 rawValue)
    static var sheet: String? {
        guard let screen, ["history", "memory", "settings", "voice"].contains(screen) else { return nil }
        return screen
    }

    @MainActor
    static func apply(to model: AppModel) {
        guard let screen else { return }
        model.onboarded = !screen.hasPrefix("onboarding")
        guard model.onboarded else { return }

        model.calendarEnabled = true
        model.limits = Limits(dailyLimit: 30, remainingToday: 27)
        model.memories = [
            MemoryItem(content: "보고서는 개조식보다 서술형을 선호한다", origin: "suggested"),
            MemoryItem(content: "이메일은 짧고 정중하게, 끝인사는 '감사합니다'로 쓴다"),
            MemoryItem(content: "금액은 만 원 단위로 반올림해서 보여 준다"),
        ]

        let now = Date()
        var meeting = Conversation(title: "회의록 핵심 정리", createdAt: now.addingTimeInterval(-300), updatedAt: now.addingTimeInterval(-240))
        meeting.files = [AttachedFile(id: "f1", name: "12월 주간회의.pdf", kind: "pdf", text: "", truncated: false, note: "3쪽")]
        meeting.messages = [
            ChatMessage(role: .user, text: "이 회의록 핵심만 표로 정리하고, 담당자별 할 일을 뽑아 줘", attachmentNames: ["12월 주간회의.pdf"]),
            ChatMessage(role: .assistant, text: """
            **회의 핵심**

            | 안건 | 결정 | 담당 | 기한 |
            |---|---|---|---|
            | 출시 일정 | 1월 20일에서 **2월 3일**로 연기 | - | - |
            | 마케팅 예산 | 1,500만 원 중 600만 원을 협업에 배정 | 이서연 | 12월 15일 |
            | 서버 비용 | - **증가율**: 전월 대비 18%<br>- **금액**: 210만 원에서 247만 8천 원<br>- 원인 분석 보고 예정 | 박준호 | 12월 10일 |
            | 베타 모집 | 테스터 200명 모집 공고를 게시하고, 신청자에게 안내 메일을 보낸다 | 김민수 | 12월 8일 |

            ### 담당자별 할 일
            - **이서연**: 협업 후보 5명 선정
            - **박준호**: 서버 비용 증가 원인 보고
            - **김민수**: 베타 테스터 모집 공고 게시
            """, task: TaskRun(
                title: "회의록 핵심 정리", isTask: true,
                plan: ["회의록에서 안건과 결정 사항 파악", "핵심 내용을 표로 정리", "담당자별 할 일 추출"],
                steps: [
                    TaskStep(id: "s1", tool: "calculate", title: "계산: 247.8-210", status: .done, detail: "= 37.8"),
                    TaskStep(id: "verify", tool: "verify", title: "결과 검증", status: .done, detail: "근거와 대조 완료"),
                ],
                status: .completed, verification: Verification(status: "passed", notes: []),
                startedAt: now.addingTimeInterval(-257), finishedAt: now.addingTimeInterval(-240))),
        ]

        var salary = Conversation(title: "월 저축액 계산", createdAt: now.addingTimeInterval(-7200), updatedAt: now.addingTimeInterval(-7100))
        salary.messages = [
            ChatMessage(role: .user, text: "월급 320만원에서 3.3% 떼면 얼마 남아?"),
            ChatMessage(role: .assistant, text: "3,094,400원이 남습니다.", task: TaskRun(title: "월 저축액 계산", status: .completed)),
        ]
        var dentist = Conversation(title: "치과 예약 일정 추가", createdAt: now.addingTimeInterval(-90000), updatedAt: now.addingTimeInterval(-90000))
        dentist.messages = [
            ChatMessage(role: .user, text: "내일 오후 3시에 치과 예약 일정 넣어 줘"),
            ChatMessage(role: .assistant, text: "캘린더에 추가했습니다.", task: TaskRun(title: "치과 예약 일정 추가", status: .completed)),
        ]
        model.conversations = [meeting, salary, dentist]

        if screen == "chat" || screen == "approval" || screen == "running" {
            model.currentID = meeting.id
        }
        if screen == "running" {
            var task = TaskRun(title: "분기 매출 분석", isTask: true, plan: ["매출 파일의 열과 행 확인", "합계와 평균 계산", "지역별 특징 정리"])
            task.steps = [
                TaskStep(id: "a", tool: "table_stats", title: "표 데이터 통계 계산", status: .done, detail: "1,204행 · 6열"),
                TaskStep(id: "b", tool: "calculate", title: "계산: 5700000/4", status: .running, detail: ""),
            ]
            var running = Conversation(title: "분기 매출 분석")
            running.messages = [
                ChatMessage(role: .user, text: "이 매출 파일에서 총매출과 평균, 지역별 특징을 알려 줘", attachmentNames: ["3분기 매출.xlsx"]),
                ChatMessage(role: .assistant, text: "", task: task),
            ]
            model.conversations.insert(running, at: 0)
            model.currentID = running.id
            model.isRunning = true
        }
        if screen == "approval" {
            model.approval = ApprovalRequest(
                id: "demo", action: "캘린더에 일정 추가", target: "이 iPhone 의 캘린더 · 개인",
                changes: [
                    ApprovalField(label: "제목", value: "치과 예약"),
                    ApprovalField(label: "시작", value: "2026년 12월 5일 (토) 오후 3:00"),
                    ApprovalField(label: "종료", value: "2026년 12월 5일 (토) 오후 4:00"),
                ],
                outcome: "새 일정 1개가 추가됩니다. 기존 일정은 바뀌지 않습니다.",
                reversibility: "추가한 뒤 캘린더 앱에서 직접 지울 수 있습니다.")
        }
    }
}
