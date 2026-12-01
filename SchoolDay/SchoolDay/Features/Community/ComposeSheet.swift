import SwiftUI

/// 글쓰기. 글자만 올릴 수 있고, 링크·전화번호·욕설은 서버에서 한 번 더 막는다.
struct ComposeSheet: View {
    let initialChannel: String?
    let onPosted: (CommunityPost) -> Void

    @Environment(CommunityStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var channel = "free"
    @State private var title = ""
    @State private var text = ""
    @State private var isPosting = false
    @State private var errorMessage: String?

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canPost: Bool {
        (2...40).contains(trimmedTitle.count) && (1...1000).contains(trimmedText.count) && !isPosting
    }

    var body: some View {
        SDSheet(title: "글쓰기", primaryTitle: isPosting ? "올리는 중" : "올리기", isPrimaryEnabled: canPost, onPrimary: post) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: SDSpace.s) {
                    ForEach(CommunityChannel.all) { item in
                        SDChip(title: item.title, isSelected: channel == item.id) { channel = item.id }
                    }
                }
            }
            .padding(.vertical, -SDSpace.xs)

            SDFieldGroup {
                TextField("제목 (2~40자)", text: $title)
                    .font(.sdBodyStrong)
                    .frame(minHeight: 52)
                SDMenuDivider(inset: 0)
                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("내용을 써 주세요")
                            .font(.sdBody)
                            .foregroundStyle(Color.sdSubText.opacity(0.7))
                            .padding(.top, SDSpace.m)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $text)
                        .font(.sdBody)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 180)
                        .padding(.horizontal, -5)
                        .padding(.top, SDSpace.xs)
                        .accessibilityLabel("내용")
                }
            }

            HStack(alignment: .top) {
                Text(errorMessage ?? "이름·연락처·링크와 다른 친구가 불쾌할 표현은 올릴 수 없어요.")
                    .font(.sdCaption)
                    .foregroundStyle(errorMessage == nil ? Color.sdSubText : Color.sdDanger)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: SDSpace.m)
                Text("\(trimmedText.count)/1000")
                    .font(.sdCaption)
                    .monospacedDigit()
                    .foregroundStyle(trimmedText.count > 1000 ? Color.sdDanger : Color.sdSubText)
            }
            .padding(.horizontal, SDSpace.xs)
        }
        .presentationDetents([.large])
        .onAppear {
            if let initialChannel { channel = initialChannel }
        }
    }

    private func post() {
        guard let token = store.session else { return }
        isPosting = true
        errorMessage = nil
        Task {
            do {
                let response: PostResponse = try await CommunityAPI.request(
                    "POST", "/posts", body: ["channel": channel, "title": trimmedTitle, "body": trimmedText], token: token
                )
                onPosted(response.post)
                dismiss()
            } catch {
                store.handle(error)
                errorMessage = error.localizedDescription
            }
            isPosting = false
        }
    }
}
