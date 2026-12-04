import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDeleteConversations = false
    @State private var confirmReset = false

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = (info?["CFBundleShortVersionString"] as? String) ?? "-"
        let build = (info?["CFBundleVersion"] as? String) ?? "-"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("오늘 남은 작업")
                        Spacer()
                        if let limits = model.limits {
                            Text("\(limits.remainingToday) / \(limits.dailyLimit)").foregroundStyle(Theme.muted).monospacedDigit()
                        } else {
                            Text("확인할 수 없음").foregroundStyle(Theme.muted)
                        }
                    }
                } header: {
                    Text("사용량")
                } footer: {
                    Text("요청 하나가 작업 1회입니다. 매일 자정(한국 시각)에 다시 채워집니다. 테스트 기간의 한도이며 바뀔 수 있습니다.")
                }

                Section {
                    Toggle("캘린더", isOn: Binding(get: { model.calendarEnabled }, set: { on in Task { await model.setCalendar(on) } }))
                    Toggle("미리알림", isOn: Binding(get: { model.remindersEnabled }, set: { on in Task { await model.setReminders(on) } }))
                } header: {
                    Text("연결")
                } footer: {
                    Text("켜면 요청에 필요할 때 일정과 할 일을 읽고, AI 가 읽은 내용은 답변을 만들기 위해 서버로 전송됩니다. 추가는 매번 승인을 받은 뒤에만 합니다. 수정과 삭제는 하지 않습니다.")
                }

                Section {
                    Toggle("답변 읽어 주기", isOn: $model.speakAnswers)
                } header: {
                    Text("음성")
                } footer: {
                    Text("답변이 오면 자동으로 소리 내어 읽습니다. 음성 입력과 읽기는 iPhone 의 기본 기능으로 처리합니다.")
                }

                Section {
                    NavigationLink("기억 관리") { MemoryListLink() }
                    Button("대화와 작업 기록 삭제", role: .destructive) { confirmDeleteConversations = true }
                        .disabled(model.conversations.isEmpty)
                    Button("모든 데이터 지우고 처음으로", role: .destructive) { confirmReset = true }
                } header: {
                    Text("데이터")
                } footer: {
                    Text("대화, 작업 기록, 기억은 이 iPhone 에만 저장되어 있습니다. 서버에는 지울 대화 데이터가 없습니다.")
                }

                Section("안내") {
                    NavigationLink("AI 와 데이터 처리 안내") {
                        InfoListView(title: "AI 와 데이터 처리 안내", items: Notice.dataItems)
                    }
                    NavigationLink("아직 지원하지 않는 기능") {
                        InfoListView(title: "아직 지원하지 않는 기능", items: Notice.unsupported)
                    }
                    HStack {
                        Text("버전")
                        Spacer()
                        Text(version).foregroundStyle(Theme.muted)
                    }
                }
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("닫기") { dismiss() }
                }
            }
            .confirmationDialog("모든 대화와 작업 기록을 지울까요?", isPresented: $confirmDeleteConversations, titleVisibility: .visible) {
                Button("삭제", role: .destructive) { model.deleteAllConversations() }
                Button("취소", role: .cancel) {}
            } message: {
                Text("이 기기에서 영구히 삭제되며 되돌릴 수 없습니다.")
            }
            .confirmationDialog("대화, 기억, 설정을 모두 지울까요?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("모두 지우기", role: .destructive) {
                    model.deleteAllConversations()
                    model.deleteAllMemories()
                    model.calendarEnabled = false
                    model.remindersEnabled = false
                    model.speakAnswers = false
                    model.memoryEnabled = true
                    dismiss()
                    model.onboarded = false
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("되돌릴 수 없습니다. 캘린더와 미리알림에 이미 추가한 항목은 지워지지 않습니다.")
            }
            .task { await model.refreshLimits() }
        }
    }
}

/// 설정 안에서 여는 기억 화면 (닫기 버튼 없이 뒤로 가기로 돌아온다)
private struct MemoryListLink: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            Section {
                Toggle("기억 사용", isOn: $model.memoryEnabled)
            } footer: {
                Text("기억을 추가하거나 고치려면 메인 화면 오른쪽 위 메뉴의 '기억'을 여세요.")
            }
            Section("저장된 기억 \(model.memories.count)개") {
                if model.memories.isEmpty {
                    Text("저장된 기억이 없습니다.").foregroundStyle(Theme.muted)
                }
                ForEach(model.memories) { memory in
                    Text(memory.content)
                        .swipeActions(edge: .trailing) {
                            Button("삭제", role: .destructive) { model.deleteMemory(memory.id) }
                        }
                }
            }
            if !model.memories.isEmpty {
                Section {
                    Button("기억 전체 삭제", role: .destructive) { model.deleteAllMemories() }
                }
            }
        }
        .navigationTitle("기억 관리")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct InfoListView: View {
    let title: String
    let items: [(String, String)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.0).font(.body.weight(.semibold))
                        Text(item.1).font(.subheadline).foregroundStyle(Theme.muted).lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(Theme.gutter)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
