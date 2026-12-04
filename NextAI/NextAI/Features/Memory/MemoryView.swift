import SwiftUI

/// 기억 관리. 저장된 기억을 직접 확인하고, 고치고, 지울 수 있다.
struct MemoryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var editing: MemoryItem?
    @State private var adding = false
    @State private var confirmDeleteAll = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("기억 사용", isOn: $model.memoryEnabled)
                } footer: {
                    Text("켜 두면 답변을 만들 때 아래 기억이 서버로 함께 전송되어 참고됩니다. AI 가 새 기억을 제안할 수 있지만, 승인하신 것만 저장됩니다. 기억은 이 iPhone 에만 보관됩니다.")
                }

                Section {
                    if model.memories.isEmpty {
                        Text("저장된 기억이 없습니다. \"보고서는 서술형으로 써 줘, 기억해 둬\"처럼 말하거나 오른쪽 위 + 로 직접 추가할 수 있습니다.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(model.memories) { memory in
                            Button { editing = memory } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(memory.content)
                                        .font(.body)
                                        .foregroundStyle(Theme.ink)
                                        .multilineTextAlignment(.leading)
                                    Text("\(memory.origin == "suggested" ? "AI 제안 · 승인함" : "직접 입력") · \(memory.createdAt.shortLabel)")
                                        .font(.caption)
                                        .foregroundStyle(Theme.muted)
                                }
                                .padding(.vertical, 2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing) {
                                Button("삭제", role: .destructive) { model.deleteMemory(memory.id) }
                            }
                        }
                    }
                } header: {
                    Text("저장된 기억 \(model.memories.count) / \(AppModel.maxMemories)")
                }

                if !model.memories.isEmpty {
                    Section {
                        Button("기억 전체 삭제", role: .destructive) { confirmDeleteAll = true }
                    }
                }
            }
            .navigationTitle("기억")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("닫기") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { adding = true } label: { Image(systemName: "plus") }
                        .disabled(model.memories.count >= AppModel.maxMemories)
                        .accessibilityLabel("기억 추가")
                }
            }
            .sheet(isPresented: $adding) {
                MemoryEditor(title: "기억 추가", initial: "") { text in
                    _ = model.addMemory(text)
                }
            }
            .sheet(item: $editing) { memory in
                MemoryEditor(title: "기억 수정", initial: memory.content) { text in
                    model.updateMemory(memory.id, content: text)
                }
            }
            .confirmationDialog("저장된 기억을 모두 지울까요?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                Button("전체 삭제", role: .destructive) { model.deleteAllMemories() }
                Button("취소", role: .cancel) {}
            } message: {
                Text("되돌릴 수 없습니다.")
            }
        }
    }
}

private struct MemoryEditor: View {
    let title: String
    let initial: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                TextField("예: 이메일은 짧고 정중하게 쓴다", text: $text, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($focused)
                    .padding(14)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                Text("\(text.count) / 300 · 주민등록번호, 비밀번호, 건강 정보 같은 민감한 내용은 저장하지 않는 것을 권합니다.")
                    .font(.caption)
                    .foregroundStyle(text.count > 300 ? Theme.danger : Theme.muted)
                Spacer()
            }
            .padding(Theme.gutter)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("저장") {
                        onSave(text)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.count > 300)
                }
            }
            .onAppear {
                text = initial
                focused = true
            }
        }
        .presentationDetents([.medium])
    }
}
