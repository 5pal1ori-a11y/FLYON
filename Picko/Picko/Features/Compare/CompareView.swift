import SwiftUI

@MainActor
final class CompareModel: ObservableObject {
    @Published var comparison: Comparison?
    @Published var isLoading = false
    @Published var error: APIError?
    private var comparedIds: [Int] = []

    struct Body: Encodable { let productIds: [Int] }

    func compare(_ products: [Product]) async {
        let ids = products.map(\.id)
        guard ids.count >= 2 else {
            comparison = nil
            comparedIds = []
            return
        }
        guard ids != comparedIds || comparison == nil else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            comparison = try await APIClient.shared.post("/comparisons", body: Body(productIds: ids))
            comparedIds = ids
        } catch let apiError as APIError {
            error = apiError
            comparison = nil
        } catch {}
    }
}

struct CompareView: View {
    @EnvironmentObject private var app: AppState
    @StateObject private var model = CompareModel()

    private let labelWidth: CGFloat = 76
    private let columnWidth: CGFloat = 148

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                if app.compareTray.isEmpty {
                    StateView(systemImage: "rectangle.split.2x1", title: "비교할 상품을 담아 보세요",
                              message: "검색 결과나 상품 화면에서 비교 버튼을 누르면 최대 \(AppState.maxCompare)개까지 나란히 볼 수 있어요.",
                              actionTitle: "상품 찾으러 가기") { app.selectedTab = .home }
                        .padding(.top, Theme.Space.xxl)
                } else {
                    tray
                    if app.compareTray.count < 2 {
                        NoticeBanner(text: "상품을 하나 더 담으면 비교할 수 있어요.")
                    } else if model.isLoading {
                        LoadingView(text: "상품 정보를 나란히 정리하고 있어요")
                    } else if let error = model.error {
                        StateView(systemImage: "exclamationmark.triangle", title: "비교하지 못했어요", message: error.message,
                                  actionTitle: "다시 시도") { Task { await model.compare(app.compareTray) } }
                    } else if let comparison = model.comparison {
                        table(comparison)
                        analysis(comparison)
                    }
                }
            }
            .padding(.vertical, Theme.Space.md)
        }
        .screenBackground()
        .navigationTitle("비교")
        .toolbar {
            if !app.compareTray.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("비우기") { app.compareTray = [] }
                }
            }
        }
        .task(id: app.compareTray.map(\.id)) { await model.compare(app.compareTray) }
    }

    private var tray: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Space.xs) {
                ForEach(app.compareTray) { product in
                    HStack(spacing: 6) {
                        Text(product.name).textStyle(.callout).lineLimit(1).frame(maxWidth: 140)
                        Button {
                            app.toggleCompare(product)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Theme.Palette.inkSecondary)
                                .frame(width: 28, height: 36)
                        }
                        .accessibilityLabel("\(product.name) 빼기")
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 4)
                    .background(Theme.Palette.surface, in: Capsule())
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Theme.Space.screen)
        }
    }

    private func table(_ comparison: Comparison) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: Theme.Space.sm) {
                    Color.clear.frame(width: labelWidth, height: 1)
                    ForEach(comparison.products) { product in
                        NavigationLink(value: Route.product(product, recommendation: nil)) {
                            VStack(alignment: .leading, spacing: 6) {
                                ProductImage(url: product.imageURL, size: columnWidth)
                                if product.id == comparison.analysis.cheapestProductId {
                                    Tag(text: "가장 저렴", color: Theme.Palette.accent)
                                } else if product.isMock {
                                    Tag(text: "샘플", color: Theme.Palette.warning, background: Theme.Palette.warningSurface)
                                }
                                Text(product.name).textStyle(.caption).lineLimit(3).multilineTextAlignment(.leading)
                            }
                            .frame(width: columnWidth, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, Theme.Space.sm)
                ForEach(comparison.rows) { row in
                    Divider().overlay(Theme.Palette.line)
                    HStack(alignment: .top, spacing: Theme.Space.sm) {
                        Text(row.label)
                            .textStyle(.caption, color: Theme.Palette.inkSecondary)
                            .frame(width: labelWidth, alignment: .leading)
                        ForEach(Array(row.values.enumerated()), id: \.offset) { _, value in
                            Text(value ?? "정보 없음")
                                .textStyle(row.key == "price" ? .captionStrong : .caption,
                                           color: value == nil ? Theme.Palette.inkTertiary : Theme.Palette.ink)
                                .frame(width: columnWidth, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, Theme.Space.sm)
                }
            }
            .padding(.horizontal, Theme.Space.screen)
        }
    }

    private func analysis(_ comparison: Comparison) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            SectionHeader("한눈에 보기")
            ForEach(comparison.analysis.items, id: \.productId) { item in
                if let product = comparison.products.first(where: { $0.id == item.productId }),
                   !(item.pros.isEmpty && item.cons.isEmpty && item.bestFor == nil) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(product.name).textStyle(.bodyStrong).lineLimit(2)
                        ForEach(item.pros, id: \.self) { line("plus.circle", $0, Theme.Palette.positive) }
                        ForEach(item.cons, id: \.self) { line("minus.circle", $0, Theme.Palette.inkSecondary) }
                        if let bestFor = item.bestFor, !bestFor.isEmpty {
                            Text(bestFor).textStyle(.callout, color: Theme.Palette.inkSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle()
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(comparison.analysis.notes, id: \.self) { Text($0) }
                Text("판매처가 제공한 정보만 비교해요. 비어 있는 항목은 판매처에서 확인해 주세요.")
            }
            .textStyle(.caption, color: Theme.Palette.inkTertiary)
        }
        .padding(.horizontal, Theme.Space.screen)
    }

    private func line(_ symbol: String, _ text: String, _ color: Color) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(color).padding(.top, 3)
            Text(text).textStyle(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}
