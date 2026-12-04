import SwiftUI

/// 가격을 불러올 수 없는 쇼핑몰(쿠팡·컬리 등)의 검색 화면으로 바로 가는 링크.
/// 상품이나 가격을 보여 주지 않는다. 링크 목록은 서버가 내려준다.
struct ExternalSearchLinks: View {
    let query: String

    @Environment(\.openURL) private var openURL
    @State private var response: ExternalSearchResponse?

    var body: some View {
        Group {
            if let response, !response.sites.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text("다른 쇼핑몰에서도 찾아보기").textStyle(.captionStrong, color: Theme.Palette.inkSecondary)
                    FlowLayout(spacing: Theme.Space.xs) {
                        ForEach(response.sites) { site in
                            Button {
                                if let url = URL(string: site.url), url.scheme == "https" { openURL(url) }
                            } label: {
                                Chip(text: site.name, systemImage: "arrow.up.right")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(site.name)에서 \(query) 검색")
                        }
                    }
                    if let notice = response.notice {
                        Text(notice).textStyle(.caption, color: Theme.Palette.inkTertiary)
                    }
                }
            }
        }
        .task(id: query) {
            let keyword = query.trimmingCharacters(in: .whitespaces)
            guard !keyword.isEmpty else { return }
            response = try? await APIClient.shared.get("/external-search", query: ["q": keyword])
        }
    }
}
