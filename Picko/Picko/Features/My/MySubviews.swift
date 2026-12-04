import SwiftUI
import UserNotifications

/// 불러오기 상태 공통 처리
private struct Loadable<Value, Content: View>: View {
    let load: () async throws -> Value
    @ViewBuilder let content: (Value, @escaping () async -> Void) -> Content

    @State private var value: Value?
    @State private var error: APIError?

    var body: some View {
        Group {
            if let value {
                content(value, reload)
            } else if let error {
                StateView(systemImage: "wifi.exclamationmark", title: "불러오지 못했어요", message: error.message,
                          actionTitle: "다시 시도") { Task { await reload() } }
                    .frame(maxHeight: .infinity)
            } else {
                LoadingView().frame(maxHeight: .infinity)
            }
        }
        .screenBackground()
        .task { if value == nil { await reload() } }
    }

    private func reload() async {
        do {
            value = try await load()
            error = nil
        } catch let apiError as APIError {
            error = apiError
        } catch {}
    }
}

// MARK: 쇼핑 취향
struct PreferencesView: View {
    var body: some View {
        Loadable(load: { try await APIClient.shared.get("/users/preferences") as Preferences }) { prefs, _ in
            PreferencesForm(initial: prefs)
        }
        .navigationTitle("쇼핑 취향")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PreferencesForm: View {
    @State private var prefs: Preferences
    @State private var budgetText: String
    @State private var preferredText: String
    @State private var excludedText: String
    @State private var isSaving = false
    @EnvironmentObject private var app: AppState

    private let priorityOptions = ["가격", "품질", "디자인", "브랜드", "빠른 배송"]

    init(initial: Preferences) {
        _prefs = State(initialValue: initial)
        _budgetText = State(initialValue: initial.budgetMax.map { "\(NSDecimalNumber(decimal: $0.value).intValue)" } ?? "")
        _preferredText = State(initialValue: initial.preferredBrands.joined(separator: ", "))
        _excludedText = State(initialValue: initial.excludedBrands.joined(separator: ", "))
    }

    struct Patch: Encodable {
        let budgetMax: Int?
        let clearBudget: Bool
        let preferredBrands: [String]
        let excludedBrands: [String]
        let priorities: [String]
        let personalizationEnabled: Bool
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                Toggle(isOn: $prefs.personalizationEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("취향을 추천에 반영").textStyle(.bodyStrong)
                        Text("끄면 아래 정보는 추천에 쓰이지 않아요.").textStyle(.caption, color: Theme.Palette.inkSecondary)
                    }
                }
                .tint(Theme.Palette.ink)

                section("평소 예산(상한)") {
                    HStack {
                        TextField("정하지 않음", text: $budgetText).keyboardType(.numberPad).font(TextStyle.body.font)
                        Text("원").textStyle(.body, color: Theme.Palette.inkTertiary)
                    }
                    .modifier(SearchFieldBackground())
                }
                section("중요하게 보는 것") {
                    FlowLayout(spacing: Theme.Space.xs) {
                        ForEach(priorityOptions, id: \.self) { option in
                            let selected = prefs.priorities.contains(option)
                            Button {
                                if selected { prefs.priorities.removeAll { $0 == option } } else { prefs.priorities.append(option) }
                            } label: { Chip(text: option, selected: selected) }
                            .buttonStyle(.plain)
                        }
                    }
                }
                section("좋아하는 브랜드") {
                    TextField("쉼표로 구분 (예: 소니, 애플)", text: $preferredText).font(TextStyle.body.font).modifier(SearchFieldBackground())
                }
                section("제외할 브랜드") {
                    TextField("쉼표로 구분", text: $excludedText).font(TextStyle.body.font).modifier(SearchFieldBackground())
                }
            }
            .padding(Theme.Space.screen)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button {
                Task { await save() }
            } label: {
                if isSaving { ProgressView().tint(Theme.Palette.onInk) } else { Text("저장") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isSaving)
            .padding(.horizontal, Theme.Space.screen)
            .padding(.vertical, Theme.Space.xs)
            .background(Theme.Palette.background)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(title).textStyle(.captionStrong, color: Theme.Palette.inkSecondary)
            content()
        }
    }

    private func brands(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == "\n" }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let budget = Int(budgetText.filter(\.isNumber)).flatMap { $0 > 0 ? $0 : nil }
        let patch = Patch(budgetMax: budget, clearBudget: budget == nil, preferredBrands: brands(preferredText),
                          excludedBrands: brands(excludedText), priorities: prefs.priorities,
                          personalizationEnabled: prefs.personalizationEnabled)
        do {
            prefs = try await APIClient.shared.patch("/users/preferences", body: patch)
            app.show("저장했어요")
        } catch let error as APIError {
            app.show(error.message)
        } catch {}
    }
}

// MARK: 검색 기록
struct HistoryView: View {
    var body: some View {
        Loadable(load: { try await APIClient.shared.get("/users/searches") as [SearchHistoryItem] }) { items, _ in
            if items.isEmpty {
                StateView(systemImage: "clock", title: "검색 기록이 없어요", message: "기록 저장을 꺼 두었다면 '개인정보·기록 관리'에서 켤 수 있어요.")
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            NavigationLink(value: item.kind == "keyword" ? Route.search(query: item.query) : Route.chat(initial: item.query, conversationId: nil)) {
                                HStack(spacing: Theme.Space.sm) {
                                    Image(systemName: icon(item.kind)).foregroundStyle(Theme.Palette.inkTertiary).frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.query).textStyle(.body).lineLimit(2).multilineTextAlignment(.leading)
                                        Text("\(Format.relative(item.createdAt)) · 결과 \(item.resultCount)개")
                                            .textStyle(.caption, color: Theme.Palette.inkTertiary)
                                    }
                                    Spacer()
                                }
                                .frame(minHeight: 60)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(Theme.Palette.line)
                        }
                    }
                    .padding(.horizontal, Theme.Space.screen)
                }
            }
        }
        .navigationTitle("검색 기록")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "voice": return "mic"
        case "image": return "camera"
        case "ai": return "sparkles"
        case "category": return "square.grid.2x2"
        default: return "magnifyingglass"
        }
    }
}

// MARK: AI 대화 기록
struct ConversationsView: View {
    var body: some View {
        Loadable(load: { try await APIClient.shared.get("/ai/conversations") as [Conversation] }) { items, reload in
            if items.isEmpty {
                StateView(systemImage: "bubble.left.and.bubble.right", title: "대화 기록이 없어요", message: "홈에서 찾는 상품을 말해 보세요.")
                    .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(items) { item in
                        NavigationLink(value: Route.chat(initial: nil, conversationId: item.id)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title ?? "대화").textStyle(.body).lineLimit(2)
                                Text(Format.relative(item.updatedAt)).textStyle(.caption, color: Theme.Palette.inkTertiary)
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(Theme.Palette.background)
                        .swipeActions {
                            Button("삭제", role: .destructive) {
                                Task {
                                    try? await APIClient.shared.delete("/ai/conversations/\(item.id)")
                                    await reload()
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle("AI 대화 기록")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: 알림
struct NotificationSettingsView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.openURL) private var openURL
    @State private var status: UNAuthorizationStatus = .notDetermined

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                VStack(alignment: .leading, spacing: Theme.Space.sm) {
                    Text("가격 알림").textStyle(.headline)
                    Text(statusText).textStyle(.callout, color: Theme.Palette.inkSecondary)
                    switch status {
                    case .notDetermined:
                        Button("알림 켜기") {
                            Task {
                                _ = await PushManager.shared.requestAuthorization()
                                status = await PushManager.shared.authorizationStatus()
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    case .denied:
                        Button("설정 열기") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    default:
                        EmptyView()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle()

                let alerts = app.wishlist.filter { $0.alert != nil }
                VStack(alignment: .leading, spacing: Theme.Space.sm) {
                    SectionHeader("설정한 알림 \(alerts.count)개")
                    if alerts.isEmpty {
                        Text("관심 상품에서 목표 가격을 정하면 여기에 보여요.").textStyle(.callout, color: Theme.Palette.inkSecondary)
                    }
                    ForEach(alerts) { item in
                        ProductRow(product: item.product)
                        if let alert = item.alert {
                            Text(alert.status == "unsupported"
                                 ? "목표 \(Format.won(alert.targetPrice.value)) · 이 판매처는 자동 알림을 지원하지 않아요"
                                 : "목표 \(Format.won(alert.targetPrice.value)) 이하가 되면 알려 드려요")
                                .textStyle(.caption, color: Theme.Palette.inkSecondary)
                        }
                        Divider().overlay(Theme.Palette.line)
                    }
                }
                Text("알림은 목표 가격에 도달했을 때만 보내요. 광고성 알림은 보내지 않아요.")
                    .textStyle(.caption, color: Theme.Palette.inkTertiary)
            }
            .padding(Theme.Space.screen)
        }
        .screenBackground()
        .navigationTitle("알림")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            status = await PushManager.shared.authorizationStatus()
            try? await app.loadWishlist()
        }
    }

    private var statusText: String {
        switch status {
        case .authorized, .provisional, .ephemeral: return "알림이 켜져 있어요. 목표 가격에 도달하면 알려 드려요."
        case .denied: return "알림이 꺼져 있어요. 설정에서 \(Brand.name) 알림을 허용해 주세요."
        default: return "관심 상품이 목표 가격 이하가 되면 알림을 받을 수 있어요."
        }
    }
}

// MARK: 요금제
struct PlansView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var auth: AuthStore

    var body: some View {
        Loadable(load: { try await APIClient.shared.get("/plans") as [Plan] }) { plans, _ in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.md) {
                    if app.config?.billingEnforced == false {
                        NoticeBanner(text: "유료 결제는 아직 열리지 않았어요. 지금은 모든 기능을 무료로 쓸 수 있고, 결제가 열리면 미리 알려 드려요.")
                    }
                    ForEach(plans) { plan in
                        VStack(alignment: .leading, spacing: Theme.Space.sm) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(plan.name).textStyle(.headline)
                                if (auth.user?.tier ?? "free").lowercased() == plan.code.lowercased() { Tag(text: "이용 중") }
                                Spacer()
                                Text(plan.priceKrw == 0 ? "무료" : "월 \(Format.won(Decimal(plan.priceKrw)))").textStyle(.price)
                            }
                            ForEach(plan.features, id: \.self) { feature in
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(Theme.Palette.inkSecondary).padding(.top, 3)
                                    Text(feature).textStyle(.callout)
                                }
                            }
                            if plan.priceKrw > 0 {
                                Text("결제 준비 중").textStyle(.caption, color: Theme.Palette.inkTertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardStyle()
                    }
                    Text("유료 요금제는 App Store 인앱결제로 제공될 예정이에요. 가격과 구성은 출시 전에 바뀔 수 있어요.")
                        .textStyle(.caption, color: Theme.Palette.inkTertiary)
                }
                .padding(Theme.Space.screen)
            }
        }
        .navigationTitle("요금제")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: 제휴 링크 안내
struct AffiliateNoticeView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                Text("제휴 링크는 이렇게 운영해요").textStyle(.title)
                paragraph("수수료", "'제휴' 표시가 있는 링크로 상품을 구매하면 \(Brand.name)가 판매처로부터 일정액의 수수료를 받을 수 있어요. 구매하는 가격은 달라지지 않아요.")
                paragraph("추천 순서", "추천 순위는 예산, 사용 목적, 상품 조건, 구매 조건만으로 정해요. 수수료가 있는지, 얼마인지는 순위 계산에 들어가지 않아요.")
                paragraph("표시", "수수료가 생길 수 있는 링크에는 항상 '제휴' 표시와 안내 문구를 구매 버튼 가까이에 보여 드려요.")
                paragraph("상품 정보", "상품명·가격·이미지는 판매처가 제공한 정보예요. 실제 가격과 재고는 판매처 페이지에서 확인해 주세요.")
                let affiliates = (app.config?.providers ?? []).filter(\.isAffiliate)
                if !affiliates.isEmpty {
                    paragraph("제휴 중인 판매처", affiliates.map(\.name).joined(separator: ", "))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Space.screen)
        }
        .screenBackground()
        .navigationTitle("제휴 링크 안내")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func paragraph(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).textStyle(.bodyStrong)
            Text(text).textStyle(.callout, color: Theme.Palette.inkSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: 개인정보·기록 관리
struct PrivacySettingsView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var auth: AuthStore
    @State private var saveHistory = true
    @State private var loaded = false
    @State private var showClearConfirm = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                if auth.isSignedIn {
                    Toggle(isOn: Binding(get: { saveHistory }, set: { value in
                        saveHistory = value
                        Task { await setSaveHistory(value) }
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("검색·대화 기록 저장").textStyle(.bodyStrong)
                            Text("끄면 새 검색 기록을 계정에 남기지 않아요.").textStyle(.caption, color: Theme.Palette.inkSecondary)
                        }
                    }
                    .tint(Theme.Palette.ink)
                    .disabled(!loaded)
                }
                Button("기록 모두 지우기") { showClearConfirm = true }
                    .buttonStyle(SecondaryButtonStyle())
                VStack(alignment: .leading, spacing: 6) {
                    Text("이렇게 다뤄요").textStyle(.bodyStrong)
                    Text("· 검색어와 대화 내용은 상품을 찾고 추천을 만드는 데만 써요.")
                    Text("· 사진은 검색에만 쓰고 서버에 저장하지 않아요. 음성은 Apple 음성 인식으로 글자로 바꾼 뒤 글자만 보내요.")
                    Text("· 장바구니·쿠폰 캡처는 이 기기 안에서만 글자를 읽고 이미지를 서버로 보내지 않아요. 등록한 쿠폰은 계정에 저장되고 탈퇴하면 삭제돼요.")
                    Text("· 추천은 Picko 서버에서 자체 분석 엔진으로 만들어요. 검색어·사진·대화 내용을 외부 AI 업체로 보내지 않아요.")
                    Text("· 최근 검색어와 최근 본 상품은 이 기기에만 저장돼요.")
                    Text("· 탈퇴하면 계정과 모든 기록이 삭제돼요.")
                }
                .textStyle(.callout, color: Theme.Palette.inkSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Space.screen)
        }
        .screenBackground()
        .navigationTitle("개인정보·기록 관리")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("검색·대화 기록을 모두 지울까요?", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("모두 지우기", role: .destructive) { Task { await clear() } }
            Button("취소", role: .cancel) {}
        }
        .task {
            guard auth.isSignedIn, !loaded else { return }
            if let prefs: Preferences = try? await APIClient.shared.get("/users/preferences") {
                saveHistory = prefs.saveHistoryEnabled
                loaded = true
            }
        }
    }

    private func setSaveHistory(_ value: Bool) async {
        do {
            let _: Preferences = try await APIClient.shared.patch("/users/preferences", body: ["save_history_enabled": value])
        } catch let error as APIError {
            saveHistory = !value
            app.show(error.message)
        } catch {}
    }

    private func clear() async {
        app.clearLocalHistory()
        if auth.isSignedIn {
            do {
                try await APIClient.shared.delete("/users/searches")
            } catch let error as APIError {
                app.show(error.message)
                return
            } catch {}
        }
        app.show("기록을 지웠어요")
    }
}
