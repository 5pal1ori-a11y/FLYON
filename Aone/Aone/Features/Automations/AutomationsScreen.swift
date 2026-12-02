import SwiftUI

/// 자동화: 정해진 시간에 알림을 보내고, 알림을 누르면 AONE 이 그 작업을 실행한다.
struct AutomationsScreen: View {
    @EnvironmentObject private var store: AppStore
    @State private var editing: Automation?
    @State private var notice: String?

    var body: some View {
        NavigationStack {
            Group {
                if store.automations.isEmpty {
                    EmptyState(
                        symbol: "clock.arrow.2.circlepath",
                        title: "자동화가 없어요",
                        message: "매일 아침 일정 요약처럼 반복하는 일을 등록해 보세요. 정해진 시간에 알림이 오고, 알림을 누르면 AONE이 실행해요.")
                } else {
                    List {
                        Section {
                            ForEach(store.automations) { automation in
                                row(automation)
                                    .listRowBackground(Theme.background)
                                    .swipeActions {
                                        Button("삭제", role: .destructive) { delete(automation) }
                                    }
                            }
                        } footer: {
                            Text("iOS에서는 앱이 꺼진 상태에서 스스로 작업을 실행할 수 없어요. 그래서 시간이 되면 알림을 보내고, 알림을 누르면 실행합니다.")
                                .font(.aoneCaption)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .aoneScreen()
            .navigationTitle("자동화")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = Automation(title: "", prompt: "", hour: 8, minute: 0) } label: { Image(systemName: "plus") }
                        .accessibilityLabel("자동화 추가")
                }
            }
            .sheet(item: $editing) { automation in
                AutomationEditor(automation: automation, isNew: store.automation(automation.id) == nil) { saved in
                    save(saved)
                }
            }
            .alert("알림", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("확인", role: .cancel) {}
            } message: {
                Text(notice ?? "")
            }
        }
    }

    private func row(_ automation: Automation) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Button { editing = automation } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(automation.title).font(.aoneHeadline).foregroundStyle(Theme.ink)
                        Text(automation.scheduleText).font(.aoneCallout).foregroundStyle(Theme.secondary)
                        Text(automation.prompt).font(.aoneCaption).foregroundStyle(Theme.secondary).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Toggle("", isOn: Binding(get: { automation.enabled }, set: { setEnabled(automation, $0) }))
                    .labelsHidden()
                    .tint(Theme.positive)
                    .accessibilityLabel("\(automation.title) 켜기")
            }
            HStack {
                Text(automation.runs.first.map { "마지막 실행 \($0.date.relativeText) · 총 \(automation.runs.count)회" } ?? "아직 실행한 적 없음")
                    .font(.aoneCaption)
                    .foregroundStyle(Theme.secondary)
                Spacer()
                if let conversationID = automation.runs.first?.conversationID, store.conversation(conversationID) != nil {
                    Button("결과 보기") {
                        store.currentConversationID = conversationID
                        store.tab = .chat
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .buttonStyle(.borderless)
                }
                Button("지금 실행") {
                    store.chatRequest = ChatRequest(text: automation.prompt, title: automation.title, automationID: automation.id)
                    store.tab = .chat
                }
                .font(.system(size: 13, weight: .semibold))
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 6)
    }

    private func setEnabled(_ automation: Automation, _ enabled: Bool) {
        Task {
            if enabled, !(await Notifier.shared.requestPermission()) {
                notice = "알림 권한이 없어 켤 수 없어요. iPhone 설정에서 AONE 알림을 허용해 주세요."
                return
            }
            store.updateAutomation(automation.id) { $0.enabled = enabled }
            if let updated = store.automation(automation.id) { await Notifier.shared.schedule(updated) }
        }
    }

    private func save(_ automation: Automation) {
        Task {
            var saved = automation
            if saved.enabled, !(await Notifier.shared.requestPermission()) {
                saved.enabled = false
                notice = "알림 권한이 없어 꺼진 상태로 저장했어요. iPhone 설정에서 AONE 알림을 허용한 뒤 켜 주세요."
            }
            if store.automation(saved.id) == nil {
                store.automations.insert(saved, at: 0)
            } else {
                store.updateAutomation(saved.id) { $0 = saved }
            }
            await Notifier.shared.schedule(saved)
        }
    }

    private func delete(_ automation: Automation) {
        Notifier.shared.cancel(automation.id)
        store.automations.removeAll { $0.id == automation.id }
    }
}

private struct AutomationEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var automation: Automation
    let isNew: Bool
    let onSave: (Automation) -> Void

    private let dayNames = ["일", "월", "화", "수", "목", "금", "토"]

    private var time: Binding<Date> {
        Binding(
            get: { Calendar.current.date(from: DateComponents(hour: automation.hour, minute: automation.minute)) ?? Date() },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                automation.hour = parts.hour ?? 8
                automation.minute = parts.minute ?? 0
            })
    }

    private var isValid: Bool {
        !automation.title.trimmingCharacters(in: .whitespaces).isEmpty && !automation.prompt.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("이름") {
                    TextField("예: 아침 일정 요약", text: $automation.title)
                }
                Section {
                    TextField("예: 오늘 내 일정과 할 일을 정리해 줘.", text: $automation.prompt, axis: .vertical)
                        .lineLimit(3...6)
                } header: {
                    Text("AONE이 할 일")
                } footer: {
                    Text("일정·할 일 추가처럼 무언가를 바꾸는 작업은 실행할 때마다 승인을 받아요.")
                }
                Section("시간") {
                    DatePicker("알림 시간", selection: time, displayedComponents: .hourAndMinute)
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { day in
                            let selected = automation.weekdays.isEmpty || automation.weekdays.contains(day)
                            Button { toggle(day) } label: {
                                Text(dayNames[day - 1])
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(selected ? Theme.onInk : Theme.ink)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(selected ? Theme.ink : Theme.surface, in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(dayNames[day - 1])요일")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    Text(automation.scheduleText).font(.aoneCaption).foregroundStyle(Theme.secondary)
                }
            }
            .navigationTitle(isNew ? "새 자동화" : "자동화 수정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("저장") {
                        automation.title = String(automation.title.trimmingCharacters(in: .whitespaces).prefix(40))
                        automation.prompt = String(automation.prompt.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
                        onSave(automation)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!isValid)
                }
            }
        }
    }

    private func toggle(_ day: Int) {
        var days = Set(automation.weekdays.isEmpty ? Array(1...7) : automation.weekdays)
        if days.contains(day) {
            if days.count > 1 { days.remove(day) }
        } else {
            days.insert(day)
        }
        automation.weekdays = days.count == 7 ? [] : days.sorted()
    }
}
