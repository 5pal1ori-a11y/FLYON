import SwiftUI

struct SettingsScreen: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var engine: AgentEngine
    @State private var confirmErase = false

    private var supportEmail: String {
        (Bundle.main.object(forInfoDictionaryKey: "SupportEmail") as? String) ?? ""
    }

    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("이름", text: $store.settings.userName)
                        .textContentType(.givenName)
                } header: {
                    Text("프로필")
                } footer: {
                    Text("AONE이 부를 이름이에요. 기기에만 저장되고, 답을 만들 때 AI 서버로 함께 전송돼요.")
                }

                Section("AI") {
                    Toggle("답변을 소리 내어 읽기", isOn: $store.settings.speakReplies)
                        .tint(Theme.positive)
                    NavigationLink {
                        MemoryScreen()
                    } label: {
                        HStack {
                            Text("기억 관리")
                            Spacer()
                            Text("\(store.memories.count)개").foregroundStyle(Theme.secondary)
                        }
                    }
                }

                Section("연결") {
                    Button("연결된 서비스 보기") { store.tab = .integrations }
                        .foregroundStyle(Theme.ink)
                }

                Section {
                    NavigationLink("개인정보 처리 안내") { LegalScreen(title: "개인정보 처리 안내", text: LegalText.privacy) }
                    NavigationLink("이용 안내") { LegalScreen(title: "이용 안내", text: LegalText.terms) }
                    Button("모든 기록 지우기", role: .destructive) { confirmErase = true }
                } header: {
                    Text("개인정보 및 보안")
                } footer: {
                    Text("대화, 문서, 기억, 자동화가 이 iPhone에서 모두 삭제돼요. 캘린더와 미리 알림에 이미 추가한 항목은 그대로 남아요.")
                }

                Section("지원") {
                    if !supportEmail.isEmpty, let url = URL(string: "mailto:\(supportEmail)") {
                        Link("문의하기", destination: url).foregroundStyle(Theme.ink)
                    }
                    HStack {
                        Text("버전")
                        Spacer()
                        Text(version).foregroundStyle(Theme.secondary)
                    }
                }
            }
            .navigationTitle("설정")
            .confirmationDialog("모든 기록을 지울까요? 되돌릴 수 없어요.", isPresented: $confirmErase, titleVisibility: .visible) {
                Button("모두 지우기", role: .destructive) {
                    engine.stop()
                    store.eraseAll()
                }
                Button("취소", role: .cancel) {}
            }
        }
    }
}

/// AONE 이 기억하는 내용을 보고, 더하고, 지운다.
private struct MemoryScreen: View {
    @EnvironmentObject private var store: AppStore
    @State private var newText = ""

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("예: 회의는 오전을 선호해", text: $newText)
                    Button("추가") {
                        if store.addMemory(newText) { newText = "" }
                    }
                    .disabled(newText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("대화 중에 \"기억해 줘\"라고 하면 여기에 저장돼요. 저장된 내용은 답을 만들 때 AI 서버로 함께 전송돼요. 민감한 정보는 넣지 마세요.")
            }
            Section("기억하고 있는 것") {
                if store.memories.isEmpty {
                    Text("아직 기억한 내용이 없어요.").foregroundStyle(Theme.secondary)
                } else {
                    ForEach(store.memories) { memory in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(memory.text).font(.aoneBody)
                            Text(memory.date.relativeText).font(.aoneCaption).foregroundStyle(Theme.secondary)
                        }
                    }
                    .onDelete { offsets in store.memories.remove(atOffsets: offsets) }
                }
            }
        }
        .navigationTitle("기억 관리")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !store.memories.isEmpty { EditButton() }
        }
    }
}

private struct LegalScreen: View {
    let title: String
    let text: String

    var body: some View {
        ScrollView {
            Text(text)
                .font(.aoneCallout)
                .foregroundStyle(Theme.ink)
                .lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.gutter)
        }
        .aoneScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum LegalText {
    static let privacy = """
    AONE은 회원가입 없이 사용하며, 광고·분석 도구를 넣지 않았습니다.

    1. 기기에만 저장하는 것
    대화 기록, 가져온 문서에서 꺼낸 글, AI가 작성한 문서, 기억, 자동화, 이름 설정은 이 iPhone 안에만 저장됩니다. 기기가 잠겨 있을 때는 읽을 수 없도록 보호합니다. 가져온 원본 파일은 보관하지 않습니다.

    2. AI 서버로 전송하는 것
    답을 만들기 위해 다음 내용이 AI 서버(Cloudflare Workers AI)로 전송됩니다. 서버는 국외에 있을 수 있습니다.
    - 입력한 글과 그 대화의 앞선 내용
    - 첨부하거나 AONE이 읽은 문서의 글
    - 작업에 쓰인 결과: 조회한 일정·할 일, 검색한 연락처의 이름·전화번호·이메일 주소
    - 기억에 저장한 내용과 이름 설정
    - 현재 날짜·시간과 시간대
    운영자 서버는 이 내용을 저장하지 않습니다.

    3. iPhone 권한
    캘린더, 미리 알림, 연락처, 마이크, 음성 인식, 알림 권한은 해당 기능을 쓸 때만 요청하며, iPhone 설정에서 언제든 끌 수 있습니다. 음성은 Apple 음성 인식으로 글자로 바뀌며, 기기가 지원하면 기기 안에서 처리됩니다. 녹음 파일은 저장하지 않습니다.

    4. 삭제
    설정 > 모든 기록 지우기로 기기에 저장된 내용을 모두 삭제할 수 있습니다. 앱을 삭제해도 모두 지워집니다.

    5. 주의
    주민등록번호, 비밀번호, 카드 번호, 건강 정보 같은 민감한 정보와 다른 사람의 개인정보는 필요한 범위를 넘어 입력하지 마세요.
    """

    static let terms = """
    1. AONE은 AI가 요청을 이해해 일정·할 일·문서·메일 초안 등을 처리하도록 돕는 앱입니다.

    2. AI의 답과 작성한 문서는 틀리거나 빠진 내용이 있을 수 있습니다. 계약, 의료, 법률, 금융처럼 중요한 일은 반드시 직접 확인하거나 전문가와 상의하세요.

    3. 일정·할 일 추가, 메일 작성, 전화 앱 열기, 자동화 만들기는 화면에서 승인한 뒤에만 실행됩니다. 메일은 메일 앱에서 직접 보내기를 눌러야 발송됩니다.

    4. AONE은 직접 전화를 걸어 통화하거나, 인터넷을 검색하거나, Google·Microsoft·Notion·Slack 계정에 접속하지 않습니다. 연결 탭에서 현재 상태를 확인할 수 있습니다.

    5. 다른 사람의 권리를 침해하거나 법을 어기는 용도로 사용하지 마세요.

    6. AI 서버의 하루 사용량이 다 차면 그날은 답을 받지 못할 수 있습니다.
    """
}
