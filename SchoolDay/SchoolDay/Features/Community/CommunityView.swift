import SwiftUI

@MainActor
@Observable
final class CommunityFeedModel {
    enum Scope: String, CaseIterable, Identifiable {
        case all, school
        var id: String { rawValue }
        var title: String { self == .all ? "전체" : "우리 학교" }
    }

    enum Sort: String, CaseIterable, Identifiable {
        case latest, popular
        var id: String { rawValue }
        var title: String { self == .latest ? "최신" : "인기" }
    }

    enum Period: String, CaseIterable, Identifiable {
        case day, week, month
        var id: String { rawValue }
        var title: String {
            switch self {
            case .day: return "오늘"
            case .week: return "이번 주"
            case .month: return "이번 달"
            }
        }
    }

    enum Phase { case loading, ready, failed(String) }

    /// "/posts"(목록), "/me/posts"(내가 쓴 글), "/me/likes"(추천한 글)
    let endpoint: String
    /// 전체 게시판 · 최신순일 때 위에 "이번 주 인기"를 함께 불러올지
    let showsHot: Bool
    var scope: Scope
    var sort: Sort
    var period: Period = .week
    /// nil이면 모든 게시판
    var channel: String?
    /// 검색어 (2자 이상일 때만 보낸다)
    var keyword = ""
    private(set) var posts: [CommunityPost] = []
    private(set) var hot: [CommunityPost] = []
    private(set) var phase: Phase = .loading
    private(set) var canLoadMore = false
    private(set) var isLoadingMore = false

    init(endpoint: String = "/posts", scope: Scope = .all, sort: Sort = .latest, channel: String? = nil, showsHot: Bool = false) {
        self.endpoint = endpoint
        self.scope = scope
        self.sort = sort
        self.channel = channel
        self.showsHot = showsHot
    }

    var filterKey: String { "\(endpoint)|\(scope.rawValue)|\(sort.rawValue)|\(period.rawValue)|\(channel ?? "")|\(keyword)" }

    private var isList: Bool { endpoint == "/posts" }

    private func query(before: String? = nil) -> [String: String] {
        guard isList else { return [:] }
        var query = ["scope": scope.rawValue, "sort": sort.rawValue]
        if sort == .popular { query["period"] = period.rawValue }
        if let channel { query["channel"] = channel }
        let trimmed = keyword.trimmingCharacters(in: .whitespaces)
        if trimmed.count >= 2 { query["q"] = trimmed }
        if let before { query["before"] = before }
        return query
    }

    func reload(store: CommunityStore, showsLoading: Bool) async {
        guard let token = store.session else { return }
        if showsLoading { phase = .loading }
        do {
            let response: PostsResponse = try await CommunityAPI.request("GET", endpoint, query: query(), token: token)
            posts = response.posts
            canLoadMore = isList && sort == .latest && response.posts.count >= 20
            if showsHot && channel == nil && sort == .latest && keyword.isEmpty {
                var hotQuery = query()
                hotQuery["sort"] = "popular"
                hotQuery["period"] = "week"
                let popular: PostsResponse? = try? await CommunityAPI.request("GET", "/posts", query: hotQuery, token: token)
                hot = Array((popular?.posts ?? []).filter { $0.like_count > 0 }.prefix(5))
            } else {
                hot = []
            }
            phase = .ready
        } catch is CancellationError {
            return
        } catch {
            store.handle(error)
            if posts.isEmpty || showsLoading { phase = .failed(error.localizedDescription) }
        }
    }

    func loadMore(store: CommunityStore) async {
        guard canLoadMore, !isLoadingMore, let token = store.session, let last = posts.last else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let response: PostsResponse = try await CommunityAPI.request(
                "GET", endpoint, query: query(before: last.created_at), token: token
            )
            let known = Set(posts.map(\.id))
            posts += response.posts.filter { !known.contains($0.id) }
            canLoadMore = response.posts.count >= 20
        } catch {
            store.handle(error)
            canLoadMore = false
        }
    }

    /// 스크린샷 모드(디버그 전용): 예시 글로 목록을 채운다.
    func showSample() {
        var list = DebugScreenshot.samplePosts
        switch endpoint {
        case "/me/posts": list = list.filter(\.mine)
        case "/me/likes": list = list.filter(\.liked)
        default: list = list.filter { channel == nil || $0.channel == channel }
        }
        if sort == .popular { list.sort { $0.like_count > $1.like_count } }
        posts = list
        hot = showsHot && channel == nil && sort == .latest
            ? Array(DebugScreenshot.samplePosts.sorted { $0.like_count > $1.like_count }.prefix(3)) : []
        canLoadMore = false
        phase = .ready
    }

    func insert(_ post: CommunityPost) {
        posts.insert(post, at: 0)
        phase = .ready
    }

    func update(_ post: CommunityPost) {
        if let index = posts.firstIndex(where: { $0.id == post.id }) { posts[index] = post }
        if let index = hot.firstIndex(where: { $0.id == post.id }) { hot[index] = post }
    }

    func remove(id: String) {
        posts.removeAll { $0.id == id }
        hot.removeAll { $0.id == id }
    }
}

/// 커뮤니티 안의 화면 이동
enum CommunityRoute: Hashable {
    case channel(String)
    case school
    case search
}

/// 커뮤니티 탭: 피드 · 인기 · 채널 · 내 활동
struct CommunityView: View {
    let profile: StudentProfile

    enum Tab: String, CaseIterable, Identifiable {
        case feed, popular, channels, activity
        var id: String { rawValue }
        var title: String {
            switch self {
            case .feed: return "피드"
            case .popular: return "인기"
            case .channels: return "채널"
            case .activity: return "내 활동"
            }
        }
    }

    @Environment(AppState.self) private var app
    @Environment(CommunityStore.self) private var store
    @State private var tab: Tab = .feed
    @State private var path: [CommunityRoute] = []
    @State private var feed = CommunityFeedModel(showsHot: true)
    @State private var popular = CommunityFeedModel(sort: .popular)
    @State private var isJoining = false
    @State private var isComposing = false
    @State private var schoolError: String?

    /// 스크린샷 모드(디버그 전용)에서 예시 글로 화면을 보여 준다.
    private var isSample: Bool { DebugScreenshot.screen?.hasPrefix("community-") == true }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if isSample || (CommunityAPI.isConfigured && store.isJoined) {
                    joined
                } else if !CommunityAPI.isConfigured {
                    unavailable
                } else {
                    intro
                }
            }
            .background(Color.sdBackground)
            .navigationTitle("커뮤니티")
            .navigationDestination(for: CommunityPost.self) { post in
                PostDetailView(
                    post: post,
                    onUpdate: { feed.update($0); popular.update($0) },
                    onRemove: { feed.remove(id: $0); popular.remove(id: $0) },
                    onBlock: { Task { await feed.reload(store: store, showsLoading: false) } }
                )
            }
            .navigationDestination(for: CommunityRoute.self) { route in
                switch route {
                case .channel(let id): ChannelFeedView(channel: id, schoolOnly: false, isSample: isSample)
                case .school: ChannelFeedView(channel: nil, schoolOnly: true, isSample: isSample)
                case .search: CommunitySearchView()
                }
            }
            .toolbar {
                if isSample || store.isJoined {
                    ToolbarItem(placement: .primaryAction) {
                        NavigationLink(value: CommunityRoute.search) {
                            Image(systemName: "magnifyingglass")
                        }
                        .accessibilityLabel("글 검색")
                    }
                }
            }
            .sheet(isPresented: $isJoining) {
                CommunityJoinSheet(school: profile.school)
            }
            .sheet(isPresented: $isComposing) {
                ComposeSheet(initialChannel: nil) { feed.insert($0) }
            }
            .onAppear {
                switch DebugScreenshot.screen {
                case "community-channels": tab = .channels
                case "community-popular": tab = .popular
                default: break
                }
            }
            .onChange(of: app.pendingCommunityChannel, initial: true) { _, channel in
                // 홈 등 다른 탭에서 특정 게시판을 열어 달라고 한 경우
                guard let channel else { return }
                app.pendingCommunityChannel = nil
                path = [.channel(channel)]
            }
        }
    }

    // MARK: 준비 안 됨 (서버 정보가 없는 빌드)

    private var unavailable: some View {
        ScrollView {
            SDStateMessage(
                systemImage: "bubble.left.and.bubble.right",
                title: "커뮤니티를 준비하고 있어요",
                message: "이 빌드에는 커뮤니티 서버 정보가 들어 있지 않아요."
            )
            .padding(.top, 80)
            .padding(.horizontal, SDSpace.xl)
        }
    }

    // MARK: 가입 전 소개

    private var intro: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SDSpace.xxl) {
                VStack(alignment: .leading, spacing: SDSpace.s) {
                    Text("전국 친구들과\n이야기해 보세요")
                        .font(.sdScreenTitle)
                        .foregroundStyle(Color.sdText)
                    Text("학교생활 이야기, 공부 질문, 동아리 소식을 나눠요.")
                        .font(.sdBody)
                        .foregroundStyle(Color.sdSecondaryText)
                }

                VStack(alignment: .leading, spacing: SDSpace.m) {
                    SDSectionHeader(title: "함께 지켜요")
                    SDMenuGroup {
                        rule("person.crop.circle.badge.checkmark", "만 14세 이상만 이용할 수 있어요")
                        SDMenuDivider()
                        rule("eye.slash", "닉네임과 학교급만 보여요. 학교 이름과 실명은 보이지 않아요")
                        SDMenuDivider()
                        rule("hand.raised", "욕설, 따돌림, 개인정보(이름·연락처·사진)는 올리지 않아요")
                        SDMenuDivider()
                        rule("exclamationmark.bubble", "불편한 글은 신고하거나 그 사용자를 차단할 수 있어요")
                    }
                }

                VStack(spacing: SDSpace.m) {
                    Button("커뮤니티 시작하기") { isJoining = true }
                        .buttonStyle(SDPrimaryButtonStyle())
                    NavigationLink {
                        LegalDocumentView(document: .community)
                    } label: {
                        Text("커뮤니티 규칙 전체 보기")
                            .font(.sdCaptionStrong)
                            .foregroundStyle(Color.sdSubText)
                            .frame(minHeight: 44)
                    }
                }
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.bottom, SDSpace.xxl)
        }
    }

    private func rule(_ systemImage: String, _ text: String) -> some View {
        HStack(alignment: .center, spacing: SDSpace.m) {
            SDIconTile(systemImage: systemImage, size: 36)
            Text(text)
                .font(.sdSub)
                .foregroundStyle(Color.sdText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, SDSpace.m)
        .accessibilityElement(children: .combine)
    }

    // MARK: 가입한 뒤: 위쪽 메뉴 + 내용

    private var joined: some View {
        VStack(spacing: 0) {
            CommunityTabBar(selection: $tab)
            switch tab {
            case .feed: feedTab
            case .popular: popularTab
            case .channels: ChannelsTab(isSample: isSample)
            case .activity: ActivityTab(isSample: isSample)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // 글쓰기: 엄지가 닿는 오른쪽 아래에 항상 떠 있다.
            Button {
                isComposing = true
            } label: {
                Label("글쓰기", systemImage: "pencil")
                    .font(.sdSubStrong)
                    .foregroundStyle(.white)
                    .padding(.horizontal, SDSpace.xl)
                    .frame(height: 52)
                    .background(Color.sdHero, in: Capsule())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!isSample)
            .padding(.trailing, SDSpace.xl)
            .padding(.bottom, SDSpace.l)
        }
        .task { if !isSample { await store.refresh() } }
    }

    // MARK: 피드

    private var feedTab: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: SDSpace.l) {
                if !isSample, let schoolID = store.schoolID, schoolID != profile.school.id {
                    schoolMismatch
                }
                HStack(spacing: SDSpace.s) {
                    ForEach(CommunityFeedModel.Scope.allCases) { scope in
                        SDChip(title: scope.title, isSelected: feed.scope == scope) { feed.scope = scope }
                    }
                    Spacer()
                }
                .padding(.vertical, -SDSpace.xs)

                if !feed.hot.isEmpty {
                    HotStrip(posts: feed.hot, isSample: isSample)
                }

                if !feed.hot.isEmpty { SDBand() }

                SDFlatHeader(title: feed.scope == .school ? "우리 학교 최신 글" : "최신 글")
                    .padding(.bottom, -SDSpace.s)

                PostFeedList(model: feed, isSample: isSample, emptyTitle: "아직 글이 없어요", emptyMessage: "첫 번째 글을 남겨 보세요.")
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.top, SDSpace.l)
            .padding(.bottom, 96)
        }
        .refreshable { if !isSample { await feed.reload(store: store, showsLoading: false) } }
        .task(id: feed.filterKey) {
            if isSample { feed.showSample() } else { await feed.reload(store: store, showsLoading: true) }
        }
    }

    // MARK: 인기

    private var popularTab: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: SDSpace.l) {
                HStack(spacing: SDSpace.s) {
                    ForEach(CommunityFeedModel.Period.allCases) { period in
                        SDChip(title: period.title, isSelected: popular.period == period) { popular.period = period }
                    }
                    Spacer()
                    Menu {
                        Picker("범위", selection: $popular.scope) {
                            ForEach(CommunityFeedModel.Scope.allCases) { Text($0.title).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Text(popular.scope.title)
                            Image(systemName: "chevron.down").imageScale(.small)
                        }
                        .font(.sdCaptionStrong)
                        .foregroundStyle(Color.sdSecondaryText)
                        .frame(minHeight: 44)
                    }
                }
                .padding(.vertical, -SDSpace.xs)
                Text("추천이 많은 순서예요.")
                    .font(.sdCaption)
                    .foregroundStyle(Color.sdSubText)
                    .padding(.horizontal, SDSpace.xs)
                PostFeedList(model: popular, isSample: isSample, ranked: true,
                             emptyTitle: "아직 인기 글이 없어요", emptyMessage: "추천을 받은 글이 여기에 모여요.")
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.top, SDSpace.l)
            .padding(.bottom, 96)
        }
        .refreshable { if !isSample { await popular.reload(store: store, showsLoading: false) } }
        .task(id: popular.filterKey) {
            if isSample { popular.showSample() } else { await popular.reload(store: store, showsLoading: true) }
        }
    }

    /// 앱에 등록한 학교를 바꿨을 때: 커뮤니티의 "우리 학교"도 바꿀지 묻는다.
    private var schoolMismatch: some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            Text("등록한 학교가 바뀌었어요")
                .font(.sdSubStrong)
                .foregroundStyle(Color.sdText)
            Text(schoolError ?? "커뮤니티의 '우리 학교'도 \(profile.school.name)(으)로 바꿀까요? 30일에 한 번만 바꿀 수 있어요.")
                .font(.sdCaption)
                .foregroundStyle(schoolError == nil ? Color.sdSubText : Color.sdDanger)
            Button("우리 학교 바꾸기") {
                Task {
                    do {
                        try await store.changeSchool(to: profile.school)
                        schoolError = nil
                        await feed.reload(store: store, showsLoading: false)
                    } catch {
                        schoolError = error.localizedDescription
                    }
                }
            }
            .font(.sdCaptionStrong)
            .foregroundStyle(Color.sdPrimary)
            .frame(minHeight: 44)
        }
        .padding(.horizontal, SDSpace.l)
        .padding(.top, SDSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.sdFill, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
    }
}

/// 글쓴이 표식: 학교급 첫 글자를 넣은 파스텔 원 (사진·실명을 쓰지 않는다)
struct AuthorBadge: View {
    let level: String
    var size: CGFloat = 36

    private var tone: SDTone {
        switch level {
        case "초등": return SubjectColor.palette[1]
        case "중등": return SubjectColor.palette[2]
        case "고등": return SubjectColor.palette[0]
        default: return SubjectColor.neutral
        }
    }

    var body: some View {
        Text(level.isEmpty ? "?" : String(level.prefix(1)))
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundStyle(tone.ink)
            .frame(width: size, height: size)
            .background(tone.fill, in: Circle())
            .accessibilityHidden(true)
    }
}

/// 글쓴이 줄: 닉네임 · 학교급 · 시간
struct PostMeta: View {
    let nickname: String
    let level: String
    let createdAt: String
    var isAuthor = false
    var badgeSize: CGFloat = 36

    var body: some View {
        HStack(spacing: SDSpace.s) {
            AuthorBadge(level: level, size: badgeSize)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(nickname)
                        .font(.sdCaptionStrong)
                        .foregroundStyle(Color.sdText)
                        .lineLimit(1)
                    if isAuthor { SDTag(text: "글쓴이", foreground: .sdPrimary, background: .sdPrimarySoft) }
                }
                Text([level.isEmpty ? "" : "\(level)학생", CommunityTime.relative(createdAt)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Color.sdSubText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

/// 글 목록의 한 장
struct PostRow: View {
    let post: CommunityPost

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 글쓴이 줄: 표식 · 닉네임 · 게시판 · 시간
            HStack(spacing: 10) {
                AuthorBadge(level: post.level, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(post.nickname)
                            .font(.sdSubStrong)
                            .foregroundStyle(Color.sdText)
                            .lineLimit(1)
                        if post.mine {
                            Text("내 글").font(.sdMicro).foregroundStyle(Color.sdPrimary)
                        }
                    }
                    HStack(spacing: 4) {
                        Text(CommunityChannel.title(for: post.channel))
                            .foregroundStyle(Color.sdPrimary)
                        Text("·")
                        Text([post.level.isEmpty ? "" : "\(post.level)", CommunityTime.relative(post.created_at)]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                    }
                    .font(.caption)
                    .foregroundStyle(Color.sdSubText)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(post.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.sdText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(post.body)
                    .font(.system(size: 15))
                    .foregroundStyle(Color.sdSecondaryText)
                    .lineSpacing(2)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }

            HStack(spacing: SDSpace.l) {
                Label("\(post.like_count)", systemImage: post.liked ? "heart.fill" : "heart")
                    .foregroundStyle(post.liked ? Color.sdDanger : Color.sdSubText)
                    .accessibilityLabel("추천 \(post.like_count)")
                Label("\(post.comment_count)", systemImage: "bubble.right")
                    .foregroundStyle(Color.sdSubText)
                    .accessibilityLabel("댓글 \(post.comment_count)")
                Spacer()
            }
            .font(.sdCaptionStrong)
            .monospacedDigit()
            .padding(.top, 2)
        }
        .padding(.vertical, SDSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.sdSeparator).frame(height: 1)
        }
        .contentShape(Rectangle())
    }
}
