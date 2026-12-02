import MessageUI
import SwiftUI
import UserNotifications

/// 연결: AONE 이 쓸 수 있는 서비스의 실제 연결 상태. 연결되지 않은 것을 연결된 것처럼 보여 주지 않는다.
struct IntegrationsScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var refresh = 0
    @State private var notifications: UNAuthorizationStatus = .notDetermined
    @State private var detail: PlannedService?

    private let device = DeviceServices.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(spacing: 0) {
                        SectionTitle(text: "엔진").padding(.bottom, 4)
                        ListRow(symbol: "cpu", title: "AONE 엔진", subtitle: "요청 이해와 문서 분석을 이 iPhone 안에서 처리해요. 외부 AI나 서버를 쓰지 않아요") {
                            StatusBadge(text: "기기 안", tone: .positive)
                        }
                        Divider().overlay(Theme.divider)
                    }

                    VStack(spacing: 0) {
                        SectionTitle(text: "이 iPhone").padding(.bottom, 4)
                        permissionRow(symbol: "calendar", title: "캘린더", subtitle: "일정 확인과 추가", permission: device.calendarPermission) {
                            _ = await device.requestCalendar()
                        }
                        permissionRow(symbol: "checklist", title: "미리 알림", subtitle: "할 일 확인과 추가", permission: device.reminderPermission) {
                            _ = await device.requestReminders()
                        }
                        permissionRow(symbol: "person.crop.circle", title: "연락처", subtitle: "전화번호와 이메일 주소 찾기", permission: device.contactsPermission) {
                            _ = await device.requestContacts()
                        }
                        permissionRow(symbol: "mic", title: "음성 입력", subtitle: "마이크와 음성 인식", permission: voicePermission) {
                            _ = await SpeechRecognizer().requestPermission()
                        }
                        permissionRow(symbol: "bell", title: "알림", subtitle: "자동화 시간 알림", permission: notificationPermission) {
                            _ = await Notifier.shared.requestPermission()
                        }
                        ListRow(symbol: "envelope", title: "메일", subtitle: "메일 앱으로 초안을 열어요. 보내기는 직접 눌러요") {
                            StatusBadge(text: MFMailComposeViewController.canSendMail() ? "사용 가능" : "메일 계정 없음",
                                        tone: MFMailComposeViewController.canSendMail() ? .positive : .neutral)
                        }
                        Divider().overlay(Theme.divider)
                    }
                    .id(refresh)

                    VStack(spacing: 0) {
                        SectionTitle(text: "아직 연결할 수 없는 서비스").padding(.bottom, 4)
                        ForEach(PlannedService.all) { service in
                            Button { detail = service } label: {
                                ListRow(symbol: service.symbol, title: service.name, subtitle: service.summary) {
                                    StatusBadge(text: "준비 중")
                                }
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(Theme.divider)
                        }
                    }
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.vertical, 12)
            }
            .aoneScreen()
            .navigationTitle("연결")
            .sheet(item: $detail) { service in PlannedServiceSheet(service: service) }
            .task { await reload() }
            .onChange(of: scenePhase) { _, phase in
                // 설정 앱에서 권한을 바꾸고 돌아왔을 때 다시 읽는다.
                if phase == .active { Task { await reload() } }
            }
        }
    }

    private var voicePermission: DeviceServices.Permission {
        if SpeechRecognizer.isAuthorized { return .granted }
        return SpeechRecognizer.isDenied ? .denied : .notAsked
    }

    private var notificationPermission: DeviceServices.Permission {
        switch notifications {
        case .authorized, .provisional, .ephemeral: return .granted
        case .denied: return .denied
        default: return .notAsked
        }
    }

    private func reload() async {
        notifications = await Notifier.shared.status()
        refresh += 1
    }

    private func permissionRow(symbol: String, title: String, subtitle: String, permission: DeviceServices.Permission,
                               request: @escaping () async -> Void) -> some View {
        VStack(spacing: 0) {
            ListRow(symbol: symbol, title: title, subtitle: subtitle) {
                switch permission {
                case .granted:
                    StatusBadge(text: "허용됨", tone: .positive)
                case .notAsked:
                    Button("허용") {
                        Task {
                            await request()
                            await reload()
                        }
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .buttonStyle(.bordered)
                    .tint(Theme.ink)
                case .denied:
                    Button("설정 열기") { DeviceServices.openAppSettings() }
                        .font(.system(size: 14, weight: .semibold))
                        .buttonStyle(.bordered)
                        .tint(Theme.ink)
                }
            }
            Divider().overlay(Theme.divider)
        }
    }
}

/// 아직 연결되지 않은 서비스와, 연결하려면 무엇이 필요한지.
struct PlannedService: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let summary: String
    let explanation: String
    let requirements: [String]
    let alternative: String

    static let all: [PlannedService] = [
        PlannedService(
            id: "call", name: "AI 전화", symbol: "phone.arrow.up.right",
            summary: "AI가 대신 전화해 예약·문의하기",
            explanation: "AONE이 직접 전화를 걸어 상대방과 대화하는 기능은 아직 연결되어 있지 않아요. iPhone 앱은 일반 전화 통화에 끼어들 수 없어서, 서버에서 전화를 거는 통신 서비스가 따로 필요합니다.",
            requirements: [
                "전화 발신 서비스 계약과 발신번호 등록 (발신번호 거짓표시 금지, 전기통신사업법)",
                "실시간 음성 인식·합성 서버와 그 이용 요금",
                "상대방에게 AI 음성임을 먼저 알리는 안내, 통화 녹음 시 동의 절차",
                "보호자(성인) 명의의 사업자 계약",
            ],
            alternative: "지금은 '○○에 전화 걸어 줘'라고 하면 번호를 찾아 전화 앱을 열어 드려요. 통화는 직접 하셔야 합니다."),
        PlannedService(
            id: "google", name: "Google", symbol: "g.circle",
            summary: "Gmail · Calendar · Drive · Contacts",
            explanation: "Google 계정 연결은 아직 준비되지 않았어요. Gmail과 Drive는 Google이 '제한된 범위'로 분류해, 앱이 Google의 인증 심사와 보안 평가를 통과해야 일반 사용자에게 제공할 수 있습니다.",
            requirements: [
                "Google Cloud 프로젝트와 OAuth 동의 화면 등록",
                "개인정보 처리방침 웹 주소와 앱 인증 심사",
                "Gmail·Drive 범위에 대한 보안 평가 (비용 발생)",
                "토큰을 안전하게 보관할 서버",
            ],
            alternative: "iPhone 설정에서 Google 계정을 추가하면 그 캘린더·연락처·메일이 iPhone 기본 앱에 들어오고, AONE은 그 기본 앱을 통해 일정과 연락처를 다룰 수 있어요."),
        PlannedService(
            id: "microsoft", name: "Microsoft 365", symbol: "square.grid.2x2",
            summary: "Outlook · OneDrive · Teams",
            explanation: "Microsoft 계정 연결은 아직 준비되지 않았어요.",
            requirements: ["Microsoft Entra 앱 등록과 권한 동의", "토큰을 안전하게 보관할 서버"],
            alternative: "iPhone 설정에 Outlook 계정을 추가하면 그 캘린더와 연락처를 AONE이 기본 앱을 통해 다룰 수 있어요."),
        PlannedService(
            id: "notion", name: "Notion", symbol: "note.text",
            summary: "페이지 검색과 작성",
            explanation: "Notion 연결은 아직 준비되지 않았어요.",
            requirements: ["Notion 공개 통합(OAuth) 등록", "토큰을 안전하게 보관할 서버"],
            alternative: "문서를 파일로 내보내 문서 탭에서 가져오면 AONE이 읽을 수 있어요."),
        PlannedService(
            id: "slack", name: "Slack", symbol: "number",
            summary: "메시지 요약과 전송",
            explanation: "Slack 연결은 아직 준비되지 않았어요.",
            requirements: ["Slack 앱 등록과 워크스페이스 관리자 승인", "토큰을 안전하게 보관할 서버"],
            alternative: "내용을 복사해 채팅에 붙여 넣으면 요약하거나 답장 초안을 써 드려요."),
        PlannedService(
            id: "chat", name: "자유 대화 · 일반 지식", symbol: "text.bubble",
            summary: "아무 질문에나 답하기, 글 지어 쓰기, 번역",
            explanation: "AONE 엔진은 언어 모델이 아니라, 정해진 종류의 요청을 규칙으로 이해하는 엔진이에요. 그래서 일반 지식 질문, 자유로운 대화, 새 글 짓기, 번역은 하지 못합니다. 문서 요약도 문장을 새로 쓰는 것이 아니라 원문에서 중요한 문장을 골라 보여 주는 방식이에요.",
            requirements: [
                "언어 모델: 외부 AI 서비스(유료·서버 전송) 또는 iPhone 내장 모델(지원 기기 한정)",
            ],
            alternative: "일정, 할 일, 연락처, 메일 초안, 문서 요약·검색·표 계산, 자동화, 기억은 지금 바로 쓸 수 있어요. 채팅에서 \"뭐 할 수 있어?\"라고 물어보세요."),
        PlannedService(
            id: "web", name: "웹 검색", symbol: "magnifyingglass",
            summary: "최신 정보 찾아보기",
            explanation: "AONE은 아직 인터넷을 검색할 수 없어요. 뉴스나 실시간 정보는 답하지 못합니다.",
            requirements: ["검색 서비스 이용 계약(유료)과 서버 연동", "검색 결과를 읽고 정리할 언어 모델"],
            alternative: "찾은 내용을 붙여 넣거나 파일로 첨부하면 정리해 드려요."),
    ]
}

private struct PlannedServiceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let service: PlannedService

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: service.symbol).font(.system(size: 28)).foregroundStyle(Theme.ink)
                        Text(service.name).font(.aoneTitle).foregroundStyle(Theme.ink)
                        StatusBadge(text: "아직 연결할 수 없음")
                    }
                    Text(service.explanation).font(.aoneBody).foregroundStyle(Theme.ink).lineSpacing(4)
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "연결하려면 필요한 것")
                        ForEach(service.requirements, id: \.self) { requirement in
                            HStack(alignment: .top, spacing: 10) {
                                Text("·").foregroundStyle(Theme.secondary)
                                Text(requirement).font(.aoneCallout).foregroundStyle(Theme.ink)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "지금 할 수 있는 것")
                        Text(service.alternative).font(.aoneCallout).foregroundStyle(Theme.ink).lineSpacing(3)
                    }
                }
                .padding(Theme.gutter)
            }
            .aoneScreen()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("닫기") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }
}
