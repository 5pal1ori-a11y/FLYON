import SwiftUI

struct WishlistView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var auth: AuthStore
    @State private var isLoading = false
    @State private var error: APIError?
    @State private var alertTarget: WishlistItem?

    var body: some View {
        Group {
            if !auth.isSignedIn {
                StateView(systemImage: "heart", title: "마음에 드는 상품을 저장해 보세요",
                          message: "로그인하면 관심 상품을 저장하고, 목표 가격이 되면 알림을 받을 수 있어요.",
                          actionTitle: "로그인") { app.showLogin = true }
                    .frame(maxHeight: .infinity)
            } else if isLoading && app.wishlist.isEmpty {
                LoadingView().frame(maxHeight: .infinity)
            } else if let error, app.wishlist.isEmpty {
                StateView(systemImage: "wifi.exclamationmark", title: "관심 상품을 불러오지 못했어요", message: error.message,
                          actionTitle: "다시 시도") { Task { await load() } }
                    .frame(maxHeight: .infinity)
            } else if app.wishlist.isEmpty {
                StateView(systemImage: "heart", title: "저장한 상품이 없어요",
                          message: "상품의 하트를 누르면 여기에 모여요.", actionTitle: "상품 찾으러 가기") { app.selectedTab = .home }
                    .frame(maxHeight: .infinity)
            } else {
                list
            }
        }
        .screenBackground()
        .navigationTitle("관심 상품")
        .task(id: auth.isSignedIn) { if auth.isSignedIn { await load() } }
        .sheet(item: $alertTarget) { item in
            PriceAlertSheet(product: item.product, existing: item.alert)
                .presentationDetents([.medium])
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Space.md) {
                ForEach(app.wishlist) { item in
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        ProductRow(product: item.product)
                        HStack(spacing: Theme.Space.xs) {
                            changeTag(item)
                            Spacer()
                            Button {
                                alertTarget = item
                            } label: {
                                Chip(text: alertLabel(item.alert), systemImage: item.alert == nil ? "bell" : "bell.fill",
                                     selected: item.alert?.status == "triggered")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Divider().overlay(Theme.Palette.line)
                }
                Text("가격 변화는 저장한 시점의 가격과 지금 확인된 최저가를 비교한 값이에요.")
                    .textStyle(.caption, color: Theme.Palette.inkTertiary)
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.vertical, Theme.Space.sm)
        }
        .refreshable { await load() }
    }

    @ViewBuilder
    private func changeTag(_ item: WishlistItem) -> some View {
        if let change = item.priceChange?.value, change != 0 {
            let down = change < 0
            Tag(text: "저장 후 \(Format.won(abs(change))) \(down ? "내림" : "오름")",
                color: down ? Theme.Palette.positive : Theme.Palette.inkSecondary)
        } else if item.priceChange != nil {
            Tag(text: "저장 후 가격 변동 없음")
        } else {
            Tag(text: "가격 변화 확인 불가")
        }
    }

    private func alertLabel(_ alert: PriceAlert?) -> String {
        guard let alert else { return "가격 알림" }
        switch alert.status {
        case "triggered": return "목표가 도달"
        case "unsupported": return "\(Format.won(alert.targetPrice.value)) · 자동 알림 불가"
        default: return "\(Format.won(alert.targetPrice.value)) 이하 알림"
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await app.loadWishlist()
            error = nil
        } catch let apiError as APIError {
            error = apiError
        } catch {}
    }
}
