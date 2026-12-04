import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var router: Router

    @State private var query = ""
    @State private var showPhotoSource = false
    @State private var isAnalyzingPhoto = false
    @FocusState private var focused: Bool

    private let examples = [
        "부모님 선물로 15만 원 이하 무선 이어폰",
        "자취방에 놓을 조용한 공기청정기",
        "대학생 과제용 가벼운 노트북 100만 원 이하",
        "3만 원대 집들이 선물",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                header
                searchBox
                DataStatusNotice()
                exampleSection
                if !app.categories.isEmpty { categorySection }
                if !app.recentSearches.isEmpty { recentSearchSection }
                if !app.recentProducts.isEmpty { recentProductSection }
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.bottom, Theme.Space.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .photoSource(isPresented: $showPhotoSource) { image in
            router.push(.chat(initial: nil, conversationId: nil))
            PendingPhoto.shared.image = image
        }
        .refreshable { await app.bootstrap() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Image(Brand.logoWordmark)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 26)
                .foregroundStyle(Theme.Palette.ink)
                .accessibilityLabel(Brand.name)
                .padding(.top, Theme.Space.md)
            Text("무엇을 찾고 있나요?")
                .textStyle(.display)
                .padding(.top, Theme.Space.md)
            Text(Brand.tagline)
                .textStyle(.callout, color: Theme.Palette.inkSecondary)
        }
    }

    private var searchBox: some View {
        VStack(spacing: Theme.Space.xs) {
            HStack(spacing: Theme.Space.xs) {
                TextField("예: 20만 원 이하 무선 청소기", text: $query, axis: .vertical)
                    .font(TextStyle.body.font)
                    .lineLimit(1...3)
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit(submit)
                    .onChange(of: query) { _, value in
                        // 여러 줄 입력창에서 줄바꿈(return)은 검색으로 처리
                        if value.contains("\n") {
                            query = value.replacingOccurrences(of: "\n", with: " ")
                            submit()
                        }
                    }
                if !query.isEmpty {
                    Button(action: submit) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Theme.Palette.onInk)
                            .frame(width: 34, height: 34)
                            .background(Theme.Palette.ink, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("검색")
                }
            }
            .modifier(SearchFieldBackground())
            HStack(spacing: Theme.Space.xs) {
                Button {
                    router.push(.chat(initial: nil, conversationId: nil))
                    PendingPhoto.shared.startVoice = true
                } label: {
                    Label("말로 찾기", systemImage: "mic")
                }
                .buttonStyle(SecondaryButtonStyle())
                Button {
                    showPhotoSource = true
                } label: {
                    Label("사진으로 찾기", systemImage: "camera")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            Button {
                router.push(.cart)
            } label: {
                Label("장바구니 캡처로 최저가 찾기", systemImage: "cart")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var exampleSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            SectionHeader("이렇게 물어보세요")
            VStack(spacing: 0) {
                ForEach(examples, id: \.self) { example in
                    Button {
                        router.push(.chat(initial: example, conversationId: nil))
                    } label: {
                        HStack {
                            Text(example).textStyle(.body).multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.Palette.inkTertiary)
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if example != examples.last { Divider().overlay(Theme.Palette.line) }
                }
            }
        }
    }

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            SectionHeader(title: "카테고리") {
                Button("전체 보기") { app.selectedTab = .explore }
                    .font(TextStyle.callout.font)
                    .foregroundStyle(Theme.Palette.inkSecondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.xs), count: 4), spacing: Theme.Space.xs) {
                ForEach(app.categories.prefix(8)) { category in
                    NavigationLink(value: Route.category(category)) {
                        VStack(spacing: 6) {
                            Image(systemName: category.icon ?? "tag")
                                .font(.system(size: 20, weight: .regular))
                                .foregroundStyle(Theme.Palette.ink)
                                .frame(height: 26)
                            Text(category.name)
                                .textStyle(.caption)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, minHeight: 76)
                        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var recentSearchSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            SectionHeader(title: "최근 검색") {
                Button("지우기") { app.clearRecentSearches() }
                    .font(TextStyle.callout.font)
                    .foregroundStyle(Theme.Palette.inkSecondary)
            }
            FlowLayout(spacing: Theme.Space.xs) {
                ForEach(app.recentSearches, id: \.self) { item in
                    Button {
                        router.push(.chat(initial: item, conversationId: nil))
                    } label: {
                        Chip(text: item)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var recentProductSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            SectionHeader("최근 본 상품")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: Theme.Space.sm) {
                    ForEach(app.recentProducts) { ProductTile(product: $0) }
                }
            }
            .scrollClipDisabled()
            Text("최근 본 상품의 가격은 본 시점 기준이에요. 눌러서 최신 가격을 확인하세요.")
                .textStyle(.caption, color: Theme.Palette.inkTertiary)
        }
    }

    private func submit() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        focused = false
        query = ""
        router.push(.chat(initial: text, conversationId: nil))
    }
}

/// 홈에서 고른 사진·음성 시작 요청을 채팅 화면으로 넘기는 1회용 전달함
@MainActor
final class PendingPhoto {
    static let shared = PendingPhoto()
    var image: UIImage?
    var startVoice = false
}
