import SwiftUI

enum SearchSource: Hashable {
    case query(String)
    case category(Category)

    var title: String {
        switch self {
        case .query(let text): return text
        case .category(let category): return category.name
        }
    }
}

enum SearchSort: String, CaseIterable, Identifiable {
    case relevance, priceAsc = "price_asc", priceDesc = "price_desc"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .relevance: return "관련도순"
        case .priceAsc: return "낮은 가격순"
        case .priceDesc: return "높은 가격순"
        }
    }
}

struct SearchFilter: Equatable {
    var priceMin: Int?
    var priceMax: Int?
    var brand: String?
    var provider: String?
    var freeShipping = false

    var activeCount: Int {
        [priceMin != nil || priceMax != nil, brand != nil, provider != nil, freeShipping].filter { $0 }.count
    }
}

@MainActor
final class SearchModel: ObservableObject {
    enum Phase: Equatable { case loading, loaded, failed(APIError) }

    @Published var phase: Phase = .loading
    @Published var products: [Product] = []
    @Published var response: SearchResponse?
    @Published var sort: SearchSort = .relevance
    @Published var filter = SearchFilter()
    @Published var isLoadingMore = false
    @Published var canLoadMore = false

    /// 필터 목록은 필터를 걸기 전 결과 기준으로 유지한다
    @Published var brands: [String] = []
    @Published var providers: [FilterProvider] = []

    let source: SearchSource
    private var page = 1
    private let limit = 20

    init(source: SearchSource) { self.source = source }

    func load() async {
        phase = .loading
        page = 1
        do {
            let result = try await fetch(page: 1)
            response = result
            products = result.products
            canLoadMore = result.products.count >= limit
            if filter.activeCount == 0 {
                brands = result.availableFilters?.brands ?? []
                providers = result.availableFilters?.providers ?? []
            }
            phase = .loaded
        } catch let error as APIError {
            phase = .failed(error)
        } catch {}
    }

    func loadMore() async {
        guard canLoadMore, !isLoadingMore, phase == .loaded else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let result = try await fetch(page: page + 1)
            page += 1
            let known = Set(products.map(\.id))
            let fresh = result.products.filter { !known.contains($0.id) }
            products += fresh
            canLoadMore = result.products.count >= limit && !fresh.isEmpty
        } catch {
            canLoadMore = false
        }
    }

    private func fetch(page: Int) async throws -> SearchResponse {
        switch source {
        case .query(let text):
            let query: [String: String?] = [
                "q": text, "sort": sort.rawValue, "page": "\(page)", "limit": "\(limit)",
                "price_min": filter.priceMin.map(String.init), "price_max": filter.priceMax.map(String.init),
                "brand": filter.brand, "provider": filter.provider,
                "free_shipping": filter.freeShipping ? "true" : nil,
            ]
            return try await APIClient.shared.get("/products/search", query: query)
        case .category(let category):
            let query: [String: String?] = ["sort": sort.rawValue, "page": "\(page)", "limit": "\(limit)"]
            return try await APIClient.shared.get("/categories/\(category.id)/products", query: query)
        }
    }
}

struct SearchResultsView: View {
    @StateObject private var model: SearchModel
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var router: Router
    @State private var showFilter = false

    init(source: SearchSource) {
        _model = StateObject(wrappedValue: SearchModel(source: source))
    }

    private var supportsFilter: Bool {
        if case .query = model.source { return true }
        return false
    }

    var body: some View {
        Group {
            switch model.phase {
            case .loading:
                LoadingView(text: "판매처에서 상품을 찾고 있어요")
                    .frame(maxHeight: .infinity)
            case .failed(let error):
                StateView(systemImage: "wifi.exclamationmark", title: "검색하지 못했어요", message: error.message,
                          actionTitle: "다시 시도") { Task { await model.load() } }
                    .frame(maxHeight: .infinity)
            case .loaded:
                results
            }
        }
        .screenBackground()
        .navigationTitle(model.source.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { if model.response == nil { await model.load() } }
        .sheet(isPresented: $showFilter) {
            FilterSheet(filter: model.filter, brands: model.brands, providers: model.providers) { newFilter in
                model.filter = newFilter
                Task { await model.load() }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var results: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Space.md) {
                controls
                if let notice = model.response?.notice {
                    NoticeBanner(text: notice, kind: .warning)
                }
                if model.products.isEmpty {
                    emptyState
                    if let query = model.response?.query {
                        ExternalSearchLinks(query: query).padding(.top, Theme.Space.sm)
                    }
                } else {
                    ForEach(model.products) { product in
                        ProductRow(product: product)
                            .onAppear {
                                if product.id == model.products.last?.id { Task { await model.loadMore() } }
                            }
                        Divider().overlay(Theme.Palette.line)
                    }
                    if model.isLoadingMore {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    }
                    if let query = model.response?.query {
                        ExternalSearchLinks(query: query).padding(.top, Theme.Space.xs)
                    }
                    footnote
                }
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.vertical, Theme.Space.sm)
        }
        .refreshable { await model.load() }
    }

    private var controls: some View {
        HStack(spacing: Theme.Space.xs) {
            Menu {
                Picker("정렬", selection: Binding(get: { model.sort }, set: { value in
                    model.sort = value
                    Task { await model.load() }
                })) {
                    ForEach(SearchSort.allCases) { Text($0.label).tag($0) }
                }
            } label: {
                Chip(text: model.sort.label, systemImage: "arrow.up.arrow.down")
            }
            if supportsFilter {
                Button { showFilter = true } label: {
                    Chip(text: model.filter.activeCount > 0 ? "필터 \(model.filter.activeCount)" : "필터",
                         systemImage: "slider.horizontal.3", selected: model.filter.activeCount > 0)
                }
                .buttonStyle(.plain)
            }
            Spacer()
            if case .query(let text) = model.source {
                Button {
                    router.push(.chat(initial: text, conversationId: nil))
                } label: {
                    Chip(text: "AI에게 묻기", systemImage: "sparkles")
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        let status = model.response?.dataStatus ?? "ok"
        if status == "no_provider" {
            StateView(systemImage: "link.badge.plus", title: "쇼핑몰 연결을 준비하고 있어요",
                      message: "판매처 API 연결이 끝나면 실제 상품과 가격을 보여 드려요.")
        } else if status == "all_failed" {
            StateView(systemImage: "exclamationmark.triangle", title: "판매처에서 응답이 없어요",
                      message: "잠시 후 다시 시도해 주세요.", actionTitle: "다시 시도") { Task { await model.load() } }
        } else if model.filter.activeCount > 0 {
            StateView(systemImage: "slider.horizontal.3", title: "조건에 맞는 상품이 없어요",
                      message: "필터를 줄이면 더 많은 상품을 볼 수 있어요.", actionTitle: "필터 지우기") {
                model.filter = SearchFilter()
                Task { await model.load() }
            }
        } else {
            StateView(systemImage: "magnifyingglass", title: "검색 결과가 없어요", message: "다른 단어로 검색하거나 AI에게 조건을 말해 보세요.")
        }
    }

    private var footnote: some View {
        VStack(alignment: .leading, spacing: 4) {
            let attributions = Set((model.response?.providers ?? []).compactMap(\.attribution).filter { !$0.isEmpty })
            ForEach(attributions.sorted(), id: \.self) { Text($0) }
            Text("가격과 재고는 판매처 사정으로 달라질 수 있어요. 구매 전 판매처에서 확인해 주세요.")
            if model.products.contains(where: \.isAffiliate) {
                Text("일부 링크로 구매하면 \(Brand.name)가 제휴 수수료를 받을 수 있어요. 수수료는 추천 순서에 영향을 주지 않아요.")
            }
        }
        .textStyle(.caption, color: Theme.Palette.inkTertiary)
        .padding(.top, Theme.Space.xs)
    }
}

struct FilterSheet: View {
    @State var filter: SearchFilter
    let brands: [String]
    let providers: [FilterProvider]
    let onApply: (SearchFilter) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var minText = ""
    @State private var maxText = ""

    private let presets: [(String, Int?, Int?)] = [
        ("5만 원 이하", nil, 50_000), ("5~10만 원", 50_000, 100_000), ("10~30만 원", 100_000, 300_000),
        ("30~100만 원", 300_000, 1_000_000), ("100만 원 이상", 1_000_000, nil),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.lg) {
                    VStack(alignment: .leading, spacing: Theme.Space.sm) {
                        SectionHeader("가격")
                        FlowLayout(spacing: Theme.Space.xs) {
                            ForEach(presets, id: \.0) { preset in
                                let selected = filter.priceMin == preset.1 && filter.priceMax == preset.2
                                Button {
                                    if selected { setPrice(nil, nil) } else { setPrice(preset.1, preset.2) }
                                } label: { Chip(text: preset.0, selected: selected) }
                                .buttonStyle(.plain)
                            }
                        }
                        HStack(spacing: Theme.Space.xs) {
                            priceField("최소", text: $minText)
                            Text("~").textStyle(.body, color: Theme.Palette.inkTertiary)
                            priceField("최대", text: $maxText)
                        }
                    }
                    if !brands.isEmpty {
                        optionSection("브랜드", options: brands.map { ($0, $0) }, selection: $filter.brand)
                    }
                    if providers.count > 1 {
                        optionSection("판매처", options: providers.map { ($0.code, $0.name) }, selection: $filter.provider)
                    }
                    Toggle(isOn: $filter.freeShipping) {
                        Text("무료배송만 보기").textStyle(.body)
                    }
                    .tint(Theme.Palette.ink)
                }
                .padding(Theme.Space.screen)
            }
            .screenBackground()
            .navigationTitle("필터")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("초기화") {
                        filter = SearchFilter()
                        minText = ""
                        maxText = ""
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button("적용하기") {
                    filter.priceMin = Int(minText.filter(\.isNumber))
                    filter.priceMax = Int(maxText.filter(\.isNumber))
                    if let low = filter.priceMin, let high = filter.priceMax, low > high {
                        filter.priceMin = high
                        filter.priceMax = low
                    }
                    onApply(filter)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, Theme.Space.screen)
                .padding(.vertical, Theme.Space.sm)
                .background(Theme.Palette.background)
            }
            .onAppear {
                minText = filter.priceMin.map(String.init) ?? ""
                maxText = filter.priceMax.map(String.init) ?? ""
            }
        }
    }

    private func setPrice(_ low: Int?, _ high: Int?) {
        filter.priceMin = low
        filter.priceMax = high
        minText = low.map(String.init) ?? ""
        maxText = high.map(String.init) ?? ""
    }

    private func priceField(_ placeholder: String, text: Binding<String>) -> some View {
        HStack {
            TextField(placeholder, text: text)
                .keyboardType(.numberPad)
                .font(TextStyle.body.font)
            Text("원").textStyle(.body, color: Theme.Palette.inkTertiary)
        }
        .padding(.horizontal, Theme.Space.sm)
        .frame(minHeight: 48)
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
    }

    private func optionSection(_ title: String, options: [(String, String)], selection: Binding<String?>) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            SectionHeader(title)
            FlowLayout(spacing: Theme.Space.xs) {
                ForEach(options, id: \.0) { option in
                    let selected = selection.wrappedValue == option.0
                    Button {
                        selection.wrappedValue = selected ? nil : option.0
                    } label: { Chip(text: option.1, selected: selected) }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
