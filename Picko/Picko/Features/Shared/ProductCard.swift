import SwiftUI

/// 목록용 상품 행. 탭하면 상세로 이동한다.
struct ProductRow: View {
    let product: Product
    var recommendation: Recommendation?
    var rank: Int?

    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var auth: AuthStore

    var body: some View {
        NavigationLink(value: Route.product(product, recommendation: recommendation)) {
            HStack(alignment: .top, spacing: Theme.Space.sm) {
                ProductImage(url: product.imageURL, size: 92)
                    .overlay(alignment: .topLeading) {
                        if let rank {
                            Text("\(rank)")
                                .font(TextStyle.captionStrong.font)
                                .foregroundStyle(Theme.Palette.onInk)
                                .frame(width: 22, height: 22)
                                .background(Theme.Palette.ink, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .padding(6)
                        }
                    }
                VStack(alignment: .leading, spacing: 4) {
                    if product.isMock || product.brand != nil {
                        HStack(spacing: 6) {
                            if product.isMock { Tag(text: "샘플", color: Theme.Palette.warning, background: Theme.Palette.warningSurface) }
                            if let brand = product.brand {
                                Text(brand).textStyle(.caption, color: Theme.Palette.inkSecondary).lineLimit(1)
                            }
                        }
                    }
                    Text(product.name)
                        .textStyle(.callout)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(Format.won(product.lowestPrice?.value))
                        .textStyle(.price)
                        .padding(.top, 2)
                    Text(priceCaption)
                        .textStyle(.caption, color: Theme.Palette.inkTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) { ProductQuickActions(product: product) }
        .accessibilityElement(children: .contain)
    }

    private var priceCaption: String {
        var parts: [String] = []
        if let offer = product.bestOffer {
            parts.append(product.offerCount > 1 ? "\(offer.displaySeller) 외 \(product.offerCount - 1)곳" : offer.displaySeller)
            parts.append(Format.shipping(offer.shippingFee?.value))
        }
        return parts.joined(separator: " · ")
    }
}

/// 관심·비교 담기 버튼
struct ProductQuickActions: View {
    let product: Product
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var auth: AuthStore

    var body: some View {
        HStack(spacing: 0) {
            Button {
                app.toggleCompare(product)
            } label: {
                Image(systemName: app.isInCompare(product) ? "checkmark.rectangle.fill" : "rectangle.split.2x1")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(app.isInCompare(product) ? Theme.Palette.ink : Theme.Palette.inkTertiary)
                    .frame(width: Theme.minTouch, height: Theme.minTouch)
            }
            .accessibilityLabel(app.isInCompare(product) ? "비교함에서 빼기" : "비교함에 담기")
            Button {
                Task {
                    let handled = await app.toggleWish(product, signedIn: auth.isSignedIn)
                    if !handled { app.showLogin = true }
                }
            } label: {
                Image(systemName: app.isWished(product) ? "heart.fill" : "heart")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(app.isWished(product) ? Theme.Palette.accent : Theme.Palette.inkTertiary)
                    .frame(width: Theme.minTouch, height: Theme.minTouch)
            }
            .accessibilityLabel(app.isWished(product) ? "관심 상품에서 빼기" : "관심 상품에 저장")
        }
        .buttonStyle(.plain)
    }
}

/// 가로 스크롤용 작은 카드
struct ProductTile: View {
    let product: Product

    var body: some View {
        NavigationLink(value: Route.product(product, recommendation: nil)) {
            VStack(alignment: .leading, spacing: 6) {
                ProductImage(url: product.imageURL, size: 132)
                Text(product.name).textStyle(.caption).lineLimit(2).multilineTextAlignment(.leading)
                Text(Format.won(product.lowestPrice?.value)).textStyle(.captionStrong)
            }
            .frame(width: 132, alignment: .leading)
        }
        .buttonStyle(.plain)
    }
}

/// 검색 입력창 모양의 버튼/필드 공통 바탕
struct SearchFieldBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Theme.Space.md)
            .frame(minHeight: 52)
            .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
    }
}

/// 공급처 연결 상태 안내(연결 전·샘플 데이터)
struct DataStatusNotice: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        if let error = app.configError {
            NoticeBanner(text: error.message, kind: .warning)
        } else if let config = app.config {
            if config.productData == "pending" {
                NoticeBanner(text: "쇼핑몰 연결을 준비하고 있어요. 연결이 끝나면 실제 상품과 가격을 보여 드려요.", kind: .warning)
            } else if config.hasSampleData {
                NoticeBanner(text: "개발용 샘플 데이터가 켜져 있어요. '샘플' 표시가 붙은 상품과 가격은 실제가 아니에요.", kind: .warning)
            }
        }
    }
}
