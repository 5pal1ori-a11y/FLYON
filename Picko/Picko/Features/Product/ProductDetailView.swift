import Charts
import SwiftUI

@MainActor
final class ProductDetailModel: ObservableObject {
    @Published var product: Product
    @Published var history: [PricePoint] = []
    @Published var refreshError: APIError?
    @Published var isRefreshing = false
    @Published var openingOfferId: Int?

    init(product: Product) { self.product = product }

    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            product = try await APIClient.shared.get("/products/\(product.id)")
            refreshError = nil
            if product.priceTrackingSupported {
                history = (try? await APIClient.shared.get("/products/\(product.id)/price-history")) ?? []
            }
        } catch let error as APIError {
            refreshError = error
        } catch {}
    }

    /// 서버가 클릭을 기록하고 구매 링크(제휴 링크 포함)를 돌려준다
    func purchaseURL(for offer: Offer) async throws -> URL {
        openingOfferId = offer.id
        defer { openingOfferId = nil }
        let response: ClickResponse = try await APIClient.shared.post("/offers/\(offer.id)/click")
        guard let url = URL(string: response.url), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw APIError(status: 0, code: "bad_link", message: "구매 링크가 올바르지 않아요.")
        }
        return url
    }
}

struct ProductDetailView: View {
    let recommendation: Recommendation?

    @StateObject private var model: ProductDetailModel
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.openURL) private var openURL
    @State private var showAlertSheet = false

    init(product: Product, recommendation: Recommendation?) {
        self.recommendation = recommendation
        _model = StateObject(wrappedValue: ProductDetailModel(product: product))
    }

    private var product: Product { model.product }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                if product.imageURL != nil {
                    ProductImage(url: product.imageURL, cornerRadius: Theme.Radius.lg)
                        .frame(maxWidth: .infinity)
                } else {
                    // 공급처가 이미지를 제공하지 않거나 표시를 허용하지 않는 상품: 큰 빈 칸 대신 낮은 자리 표시
                    HStack(spacing: Theme.Space.xs) {
                        Image(systemName: "photo").foregroundStyle(Theme.Palette.inkTertiary)
                        Text("판매처가 제공한 이미지가 없어요").textStyle(.callout, color: Theme.Palette.inkTertiary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 96)
                    .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
                }
                summary
                if product.isMock {
                    NoticeBanner(text: "개발용 샘플 상품이에요. 실제 상품·가격이 아니며 구매할 수 없어요.", kind: .warning)
                }
                if let error = model.refreshError {
                    NoticeBanner(text: "최신 가격을 확인하지 못했어요. \(error.message)", kind: .warning)
                }
                if let recommendation { reasonSection(recommendation) }
                offersSection
                if model.history.count >= 2 { historySection }
                infoSection
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.bottom, Theme.Space.xl)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    app.toggleCompare(product)
                } label: {
                    Image(systemName: app.isInCompare(product) ? "checkmark.rectangle.fill" : "rectangle.split.2x1")
                }
                .accessibilityLabel(app.isInCompare(product) ? "비교함에서 빼기" : "비교함에 담기")
                Button {
                    Task {
                        let handled = await app.toggleWish(product, signedIn: auth.isSignedIn)
                        if !handled { app.showLogin = true }
                    }
                } label: {
                    Image(systemName: app.isWished(product) ? "heart.fill" : "heart")
                        .foregroundStyle(app.isWished(product) ? Theme.Palette.accent : Theme.Palette.ink)
                }
                .accessibilityLabel(app.isWished(product) ? "관심 상품에서 빼기" : "관심 상품에 저장")
            }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .sheet(isPresented: $showAlertSheet) {
            PriceAlertSheet(product: product, existing: app.wishlist.first { $0.product.id == product.id }?.alert)
                .presentationDetents([.medium])
        }
        .task {
            app.rememberProduct(product)
            await model.refresh()
        }
        .refreshable { await model.refresh() }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let brand = product.brand {
                Text(brand).textStyle(.callout, color: Theme.Palette.inkSecondary)
            }
            Text(product.name).textStyle(.headline).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.won(product.lowestPrice?.value)).textStyle(.priceLarge)
                if product.offerCount > 1 { Text("최저가").textStyle(.callout, color: Theme.Palette.inkSecondary) }
            }
            .padding(.top, 4)
            if let offer = product.bestOffer {
                Text("\(offer.displaySeller) · \(Format.shipping(offer.shippingFee?.value))")
                    .textStyle(.callout, color: Theme.Palette.inkSecondary)
                Text("가격 확인: \(Format.dateTime(offer.dataUpdatedAt)) · 출처 \(offer.providerName)")
                    .textStyle(.caption, color: Theme.Palette.inkTertiary)
            }
        }
    }

    private func reasonSection(_ item: Recommendation) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            SectionHeader("추천 이유")
            if !item.reason.isEmpty {
                Text(item.reason).textStyle(.body).fixedSize(horizontal: false, vertical: true)
            }
            bulletList(title: "좋은 점", items: item.pros, symbol: "plus.circle", color: Theme.Palette.positive)
            bulletList(title: "살펴볼 점", items: item.cons, symbol: "minus.circle", color: Theme.Palette.inkSecondary)
            if let bestFor = item.bestFor, !bestFor.isEmpty {
                Text("이런 분께 맞아요: \(bestFor)").textStyle(.callout, color: Theme.Palette.inkSecondary)
            }
            Text(item.analysisSource == "llm"
                 ? "판매처가 제공한 상품 정보를 바탕으로 AI가 작성했어요. 실제 사용 후기가 아니에요."
                 : "판매처가 제공한 가격·조건을 기준으로 자동 정리했어요. 실제 사용 후기가 아니에요.")
                .textStyle(.caption, color: Theme.Palette.inkTertiary)
        }
        .cardStyle()
    }

    @ViewBuilder
    private func bulletList(title: String, items: [String], symbol: String, color: Color) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).textStyle(.captionStrong, color: Theme.Palette.inkSecondary)
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(color).padding(.top, 3)
                        Text(item).textStyle(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var offersSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            SectionHeader("판매처별 가격")
            if product.offers.isEmpty {
                Text("지금 확인할 수 있는 판매처가 없어요.").textStyle(.callout, color: Theme.Palette.inkSecondary)
            }
            VStack(spacing: 0) {
                ForEach(product.offers) { offer in
                    Button {
                        open(offer)
                    } label: {
                        HStack(spacing: Theme.Space.sm) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(offer.displaySeller).textStyle(.bodyStrong).lineLimit(1)
                                    if offer.id == product.bestOfferId, product.offers.count > 1 {
                                        Tag(text: "최저가", color: Theme.Palette.accent)
                                    }
                                    if offer.isAffiliate { Tag(text: "제휴") }
                                }
                                Text(offerCaption(offer)).textStyle(.caption, color: Theme.Palette.inkTertiary).lineLimit(1)
                            }
                            Spacer(minLength: Theme.Space.xs)
                            if model.openingOfferId == offer.id {
                                ProgressView().controlSize(.small)
                            } else {
                                Text(Format.won(offer.effectivePrice?.value)).textStyle(.price)
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.Palette.inkTertiary)
                            }
                        }
                        .frame(minHeight: 60)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(offer.isMock || model.openingOfferId != nil)
                    .accessibilityHint(offer.isMock ? "샘플 상품은 구매할 수 없어요" : "판매처 구매 페이지로 이동")
                    if offer.id != product.offers.last?.id { Divider().overlay(Theme.Palette.line) }
                }
            }
        }
    }

    private func offerCaption(_ offer: Offer) -> String {
        var parts = [Format.shipping(offer.shippingFee?.value)]
        switch offer.availabilityStatus {
        case "out_of_stock": parts.append("품절")
        case "unknown": parts.append("재고 판매처 확인")
        default: break
        }
        parts.append(Format.relative(offer.dataUpdatedAt) + " 확인")
        return parts.joined(separator: " · ")
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            SectionHeader("가격 변화")
            Chart(model.history) { point in
                LineMark(x: .value("날짜", point.recordedAt), y: .value("가격", NSDecimalNumber(decimal: point.price.value).doubleValue))
                    .foregroundStyle(Theme.Palette.ink)
                    .interpolationMethod(.stepEnd)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 160)
            .accessibilityLabel("가격 변화 그래프")
            Text("\(Brand.name)가 확인한 시점의 가격만 기록해요.")
                .textStyle(.caption, color: Theme.Palette.inkTertiary)
        }
    }

    private var infoSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            let attributions = Set(product.offers.map(\.attribution).filter { !$0.isEmpty })
            ForEach(attributions.sorted(), id: \.self) { Text($0) }
            Text("가격·배송비·재고는 판매처 사정으로 달라질 수 있어요. 결제 전 판매처에서 꼭 확인해 주세요.")
            if product.isAffiliate {
                Text("'제휴' 표시가 있는 링크로 구매하면 \(Brand.name)가 일정액의 수수료를 받을 수 있어요. 구매 가격은 달라지지 않고, 수수료는 추천 순서에 영향을 주지 않아요.")
            }
            if !product.priceTrackingSupported {
                Text("이 판매처는 가격 자동 추적을 지원하지 않아 가격 변화 그래프와 자동 알림이 제공되지 않아요.")
            }
        }
        .textStyle(.caption, color: Theme.Palette.inkTertiary)
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            if let offer = product.bestOffer, offer.isAffiliate {
                Text("제휴 링크: 구매 시 \(Brand.name)가 수수료를 받을 수 있어요")
                    .textStyle(.caption, color: Theme.Palette.inkSecondary)
            }
            HStack(spacing: Theme.Space.xs) {
                Button {
                    if auth.isSignedIn { showAlertSheet = true } else { app.showLogin = true }
                } label: {
                    Image(systemName: "bell")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.Palette.ink)
                        .frame(width: 52, height: 52)
                        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("가격 알림 설정")
                Button {
                    if let offer = product.bestOffer { open(offer) }
                } label: {
                    if model.openingOfferId != nil {
                        ProgressView().tint(Theme.Palette.onInk)
                    } else {
                        Text(product.isMock ? "샘플 상품은 구매할 수 없어요" : "최저가로 구매하러 가기")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(product.bestOffer == nil || product.isMock || model.openingOfferId != nil)
            }
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.vertical, Theme.Space.xs)
        .background(Theme.Palette.background)
    }

    private func open(_ offer: Offer) {
        Task {
            do {
                let url = try await model.purchaseURL(for: offer)
                openURL(url)
            } catch let error as APIError {
                app.show(error.message)
            } catch {}
        }
    }
}

/// 목표 가격 알림 설정
struct PriceAlertSheet: View {
    let product: Product
    let existing: PriceAlert?

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var priceText = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    struct AlertBody: Encodable { let productId: Int; let targetPrice: Int }

    private var target: Int? { Int(priceText.filter(\.isNumber)).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                Text("이 가격 이하가 되면 알려 드려요").textStyle(.title)
                Text("지금 최저가 \(Format.won(product.lowestPrice?.value))")
                    .textStyle(.callout, color: Theme.Palette.inkSecondary)
                HStack {
                    TextField("목표 가격", text: $priceText)
                        .keyboardType(.numberPad)
                        .font(TextStyle.priceLarge.font)
                    Text("원").textStyle(.headline, color: Theme.Palette.inkSecondary)
                }
                .modifier(SearchFieldBackground())
                if !product.priceTrackingSupported {
                    NoticeBanner(text: "이 판매처는 가격 자동 추적을 허용하지 않아요. 목표 가격은 저장되지만 자동 알림은 보내 드리지 못해요.", kind: .warning)
                }
                if let errorMessage {
                    NoticeBanner(text: errorMessage, kind: .warning)
                }
                Spacer()
                if let existing {
                    Button("알림 끄기", role: .destructive) { Task { await remove(existing) } }
                        .font(TextStyle.callout.font)
                        .frame(maxWidth: .infinity, minHeight: Theme.minTouch)
                }
                Button {
                    Task { await save() }
                } label: {
                    if isSaving { ProgressView().tint(Theme.Palette.onInk) } else { Text("알림 받기") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(target == nil || isSaving)
            }
            .padding(Theme.Space.screen)
            .screenBackground()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("닫기") { dismiss() } }
            }
            .onAppear {
                if let existing {
                    priceText = "\(NSDecimalNumber(decimal: existing.targetPrice.value).intValue)"
                } else if let lowest = product.lowestPrice?.value {
                    // 기본값: 현재가보다 5% 낮은 가격(100원 단위)
                    let suggested = (NSDecimalNumber(decimal: lowest).doubleValue * 0.95 / 100).rounded(.down) * 100
                    priceText = suggested > 0 ? "\(Int(suggested))" : ""
                }
            }
        }
    }

    private func save() async {
        guard let target else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let alert: PriceAlert = try await APIClient.shared.post("/price-alerts", body: AlertBody(productId: product.id, targetPrice: target))
            try? await app.loadWishlist()
            if alert.status == "unsupported" {
                app.show("목표 가격을 저장했어요. 이 판매처는 자동 알림이 어려워요")
            } else {
                let granted = await PushManager.shared.requestAuthorization()
                app.show(granted ? "가격이 내려가면 알려 드릴게요" : "저장했어요. 알림을 받으려면 설정에서 알림을 켜 주세요")
            }
            dismiss()
        } catch let error as APIError {
            errorMessage = error.message
        } catch {}
    }

    private func remove(_ alert: PriceAlert) async {
        do {
            try await APIClient.shared.delete("/price-alerts/\(alert.id)")
            try? await app.loadWishlist()
            app.show("가격 알림을 껐어요")
            dismiss()
        } catch let error as APIError {
            errorMessage = error.message
        } catch {}
    }
}
