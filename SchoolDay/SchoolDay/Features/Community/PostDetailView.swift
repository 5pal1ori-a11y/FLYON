import SwiftUI

/// 신고·차단 대상
private struct ModerationTarget: Identifiable, Hashable {
    let type: String   // "post" | "comment"
    let id: String
    let nickname: String
}

/// 글 하나와 댓글. 추천, 댓글 쓰기, 내 글·댓글 삭제, 신고, 차단.
struct PostDetailView: View {
    let onUpdate: (CommunityPost) -> Void
    let onRemove: (String) -> Void
    let onBlock: () -> Void

    @Environment(CommunityStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var post: CommunityPost
    @State private var comments: [CommunityComment] = []
    @State private var isLoaded = false
    @State private var loadError: String?
    @State private var draft = ""
    /// 답글을 다는 댓글 (nil이면 일반 댓글)
    @State private var replyTarget: CommunityComment?
    @State private var isSending = false
    @State private var notice: String?
    @State private var reportTarget: ModerationTarget?
    @State private var blockTarget: ModerationTarget?
    @State private var isConfirmingDelete = false
    @FocusState private var isCommentFocused: Bool

    init(post: CommunityPost, onUpdate: @escaping (CommunityPost) -> Void,
         onRemove: @escaping (String) -> Void, onBlock: @escaping () -> Void) {
        _post = State(initialValue: post)
        self.onUpdate = onUpdate
        self.onRemove = onRemove
        self.onBlock = onBlock
    }

    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SDSpace.l) {
                article
                if let notice {
                    Text(notice)
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSecondaryText)
                        .padding(.horizontal, SDSpace.l)
                        .padding(.vertical, SDSpace.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.sdFill, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
                }
                commentSection
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.bottom, SDSpace.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.sdBackground)
        .navigationTitle(CommunityChannel.title(for: post.channel))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("글 공유")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if post.mine {
                        Button(role: .destructive) {
                            isConfirmingDelete = true
                        } label: {
                            Label("글 삭제", systemImage: "trash")
                        }
                    } else {
                        moderationButtons(ModerationTarget(type: "post", id: post.id, nickname: post.nickname))
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("글 메뉴")
            }
        }
        .safeAreaInset(edge: .bottom) { commentBar }
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog("이 글을 삭제할까요?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("삭제", role: .destructive) { Task { await deletePost() } }
            Button("취소", role: .cancel) {}
        } message: {
            Text("댓글도 함께 지워지고 되돌릴 수 없어요.")
        }
        .confirmationDialog(
            "신고 이유를 골라 주세요", isPresented: Binding(get: { reportTarget != nil }, set: { if !$0 { reportTarget = nil } }),
            titleVisibility: .visible, presenting: reportTarget
        ) { target in
            ForEach(ReportReason.allCases) { reason in
                Button(reason.title) { Task { await report(target, reason: reason) } }
            }
            Button("취소", role: .cancel) {}
        } message: { _ in
            Text("여러 명이 신고한 글은 자동으로 가려지고, 운영자가 확인해요.")
        }
        .confirmationDialog(
            "이 사용자를 차단할까요?", isPresented: Binding(get: { blockTarget != nil }, set: { if !$0 { blockTarget = nil } }),
            titleVisibility: .visible, presenting: blockTarget
        ) { target in
            Button("\(target.nickname) 차단", role: .destructive) { Task { await block(target) } }
            Button("취소", role: .cancel) {}
        } message: { _ in
            Text("차단하면 이 사용자의 글과 댓글이 보이지 않아요. MY > 커뮤니티에서 풀 수 있어요.")
        }
    }

    @ViewBuilder
    private func moderationButtons(_ target: ModerationTarget) -> some View {
        Button {
            reportTarget = target
        } label: {
            Label("신고", systemImage: "exclamationmark.bubble")
        }
        Button(role: .destructive) {
            blockTarget = target
        } label: {
            Label("이 사용자 차단", systemImage: "hand.raised")
        }
    }

    // MARK: 본문

    private var article: some View {
        VStack(alignment: .leading, spacing: SDSpace.m) {
            PostMeta(nickname: post.nickname, level: post.level, createdAt: post.created_at, badgeSize: 40)
            Text(post.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(Color.sdText)
                .fixedSize(horizontal: false, vertical: true)
            Text(post.body)
                .font(.sdBody)
                .foregroundStyle(Color.sdText)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            Button {
                Task { await toggleLike() }
            } label: {
                Label(post.liked ? "추천함 \(post.like_count)" : "추천 \(post.like_count)", systemImage: post.liked ? "heart.fill" : "heart")
                    .font(.sdSubStrong)
                    .monospacedDigit()
                    .foregroundStyle(post.liked ? Color.white : Color.sdSecondaryText)
                    .padding(.horizontal, SDSpace.l)
                    .frame(minHeight: 44)
                    .background(post.liked ? Color.sdHero : Color.sdFill, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, SDSpace.xs)
            .sensoryFeedback(.selection, trigger: post.liked)
        }
        .padding(SDSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sdCard()
    }

    /// 공유할 글 내용 (닉네임은 넣지 않는다)
    private var shareText: String {
        let body = post.body.count > 200 ? String(post.body.prefix(200)) + "…" : post.body
        return "[\(CommunityChannel.title(for: post.channel))] \(post.title)\n\n\(body)\n\n스쿨데이 커뮤니티에서 공유"
    }

    /// 일반 댓글 아래에 그 댓글의 답글을 붙여 나열한다.
    private var threaded: [(comment: CommunityComment, isReply: Bool)] {
        let ids = Set(comments.map(\.id))
        var result: [(CommunityComment, Bool)] = []
        for comment in comments where comment.parent_id == nil || !ids.contains(comment.parent_id ?? "") {
            result.append((comment, comment.parent_id != nil))
            for reply in comments where reply.parent_id == comment.id {
                result.append((reply, true))
            }
        }
        return result
    }

    // MARK: 댓글

    @ViewBuilder
    private var commentSection: some View {
        SDSectionHeader(title: "댓글", detail: isLoaded ? "\(comments.count)개" : nil)
        if let loadError {
            SDCard {
                SDStateMessage(
                    systemImage: "exclamationmark.triangle", title: "댓글을 불러오지 못했어요", message: loadError,
                    retry: { Task { await load() } }
                )
            }
        } else if !isLoaded {
            SDCard { SDLoading() }
        } else if comments.isEmpty {
            SDCard {
                Text("아직 댓글이 없어요. 첫 댓글을 남겨 보세요.")
                    .font(.sdSub)
                    .foregroundStyle(Color.sdSubText)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
        } else {
            let rows = threaded
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.comment.id) { index, row in
                    commentRow(row.comment, isReply: row.isReply)
                    if index < rows.count - 1 { SDMenuDivider(inset: row.isReply ? 36 : 0) }
                }
            }
            .padding(.horizontal, SDSpace.l)
            .sdCard()
        }
    }

    private func commentRow(_ comment: CommunityComment, isReply: Bool) -> some View {
        HStack(alignment: .top, spacing: SDSpace.s) {
            if isReply {
                Image(systemName: "arrow.turn.down.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.sdSubText)
                    .frame(width: 20)
                    .padding(.top, SDSpace.s)
            }
            VStack(alignment: .leading, spacing: 6) {
                PostMeta(
                    nickname: comment.nickname, level: comment.level ?? "",
                    createdAt: comment.created_at, isAuthor: comment.is_author, badgeSize: 30
                )
                Text(comment.body)
                    .font(.sdBody)
                    .foregroundStyle(Color.sdText)
                    .fixedSize(horizontal: false, vertical: true)
                if !isReply {
                    Button("답글 달기") {
                        replyTarget = comment
                        isCommentFocused = true
                    }
                    .font(.sdCaptionStrong)
                    .foregroundStyle(Color.sdSubText)
                    .frame(minHeight: 32)
                    .buttonStyle(.plain)
                }
            }
            Menu {
                if comment.mine {
                    Button(role: .destructive) {
                        Task { await deleteComment(comment) }
                    } label: {
                        Label("댓글 삭제", systemImage: "trash")
                    }
                } else {
                    moderationButtons(ModerationTarget(type: "comment", id: comment.id, nickname: comment.nickname))
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline)
                    .foregroundStyle(Color.sdSubText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("댓글 메뉴")
        }
        .padding(.vertical, SDSpace.m)
    }

    private var commentBar: some View {
        VStack(spacing: SDSpace.xs) {
            if let replyTarget {
                HStack(spacing: SDSpace.s) {
                    Image(systemName: "arrow.turn.down.right")
                    Text("\(replyTarget.nickname) 님에게 답글")
                        .lineLimit(1)
                    Spacer()
                    Button {
                        self.replyTarget = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("답글 취소")
                }
                .font(.sdCaptionStrong)
                .foregroundStyle(Color.sdSecondaryText)
                .padding(.horizontal, SDSpace.l)
                .padding(.top, SDSpace.xs)
            }
            commentField
        }
        .background(Color.sdSurface)
    }

    private var commentField: some View {
        HStack(alignment: .bottom, spacing: SDSpace.s) {
            TextField(replyTarget == nil ? "댓글 쓰기" : "답글 쓰기", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .focused($isCommentFocused)
                .padding(.horizontal, SDSpace.l)
                .padding(.vertical, SDSpace.m)
                .background(Color.sdFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            Button {
                Task { await sendComment() }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(trimmedDraft.isEmpty || isSending ? Color.sdSubText.opacity(0.4) : Color.sdHero, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(trimmedDraft.isEmpty || isSending)
            .accessibilityLabel("댓글 올리기")
        }
        .padding(.horizontal, SDSpace.l)
        .padding(.vertical, SDSpace.s)
    }

    // MARK: 동작

    private func load() async {
        guard let token = store.session else { return }
        do {
            let response: PostDetailResponse = try await CommunityAPI.request("GET", "/posts/\(post.id)", token: token)
            post = response.post
            comments = response.comments
            loadError = nil
            isLoaded = true
            onUpdate(response.post)
        } catch is CancellationError {
            return
        } catch {
            store.handle(error)
            if !isLoaded { loadError = error.localizedDescription }
        }
    }

    private func toggleLike() async {
        guard let token = store.session else { return }
        do {
            let response: LikeResponse = try await CommunityAPI.request("POST", "/posts/\(post.id)/like", token: token)
            post.liked = response.liked
            post.like_count = response.like_count
            onUpdate(post)
        } catch {
            store.handle(error)
            notice = error.localizedDescription
        }
    }

    private func sendComment() async {
        guard let token = store.session, !trimmedDraft.isEmpty else { return }
        isSending = true
        defer { isSending = false }
        do {
            var body: [String: Any] = ["body": trimmedDraft]
            if let replyTarget { body["parent_id"] = replyTarget.id }
            let response: CommentResponse = try await CommunityAPI.request(
                "POST", "/posts/\(post.id)/comments", body: body, token: token
            )
            comments.append(response.comment)
            replyTarget = nil
            post.comment_count = comments.count
            onUpdate(post)
            draft = ""
            notice = nil
            isCommentFocused = false
        } catch {
            store.handle(error)
            notice = error.localizedDescription
        }
    }

    private func deleteComment(_ comment: CommunityComment) async {
        guard let token = store.session else { return }
        do {
            let _: OKResponse = try await CommunityAPI.request("DELETE", "/comments/\(comment.id)", token: token)
            comments.removeAll { $0.id == comment.id || $0.parent_id == comment.id }
            post.comment_count = comments.count
            onUpdate(post)
        } catch {
            store.handle(error)
            notice = error.localizedDescription
        }
    }

    private func deletePost() async {
        guard let token = store.session else { return }
        do {
            let _: OKResponse = try await CommunityAPI.request("DELETE", "/posts/\(post.id)", token: token)
            onRemove(post.id)
            dismiss()
        } catch {
            store.handle(error)
            notice = error.localizedDescription
        }
    }

    private func report(_ target: ModerationTarget, reason: ReportReason) async {
        guard let token = store.session else { return }
        do {
            let _: OKResponse = try await CommunityAPI.request(
                "POST", "/reports", body: ["target_type": target.type, "target_id": target.id, "reason": reason.rawValue], token: token
            )
            notice = "신고를 접수했어요. 운영자가 확인할게요."
        } catch {
            store.handle(error)
            notice = error.localizedDescription
        }
    }

    private func block(_ target: ModerationTarget) async {
        guard let token = store.session else { return }
        do {
            let _: OKResponse = try await CommunityAPI.request(
                "POST", "/blocks", body: ["target_type": target.type, "target_id": target.id], token: token
            )
            onBlock()
            if target.type == "post" {
                onRemove(post.id)
                dismiss()
            } else {
                comments.removeAll { $0.nickname == target.nickname }
                notice = "\(target.nickname) 님을 차단했어요."
            }
        } catch {
            store.handle(error)
            notice = error.localizedDescription
        }
    }
}
