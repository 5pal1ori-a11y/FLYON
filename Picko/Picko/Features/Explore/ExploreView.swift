import SwiftUI

struct ExploreView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var router: Router
    @State private var query = ""
    @State private var expanded: Set<Int> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                HStack(spacing: Theme.Space.xs) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.Palette.inkTertiary)
                    TextField("상품명, 브랜드로 검색", text: $query)
                        .font(TextStyle.body.font)
                        .submitLabel(.search)
                        .onSubmit(submit)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.Palette.inkTertiary)
                        }
                        .accessibilityLabel("검색어 지우기")
                    }
                }
                .modifier(SearchFieldBackground())

                DataStatusNotice()

                if app.categories.isEmpty {
                    if let error = app.configError {
                        StateView(systemImage: "wifi.exclamationmark", title: "카테고리를 불러오지 못했어요", message: error.message,
                                  actionTitle: "다시 시도") { Task { await app.bootstrap() } }
                    } else if app.config == nil {
                        LoadingView()
                    } else {
                        StateView(systemImage: "square.grid.2x2", title: "등록된 카테고리가 없어요", message: "관리자 페이지에서 카테고리를 추가하면 여기에 보여요.")
                    }
                } else {
                    VStack(spacing: 0) {
                        ForEach(app.categories) { category in
                            categoryRow(category)
                            Divider().overlay(Theme.Palette.line)
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.vertical, Theme.Space.md)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .navigationTitle("탐색")
        .refreshable { await app.bootstrap() }
    }

    @ViewBuilder
    private func categoryRow(_ category: Category) -> some View {
        let isOpen = expanded.contains(category.id)
        Button {
            if category.children.isEmpty {
                router.push(.category(category))
            } else {
                withAnimation(.easeOut(duration: 0.2)) {
                    if isOpen { expanded.remove(category.id) } else { expanded.insert(category.id) }
                }
            }
        } label: {
            HStack(spacing: Theme.Space.sm) {
                Image(systemName: category.icon ?? "tag")
                    .font(.system(size: 18))
                    .frame(width: 28)
                    .foregroundStyle(Theme.Palette.ink)
                Text(category.name).textStyle(.bodyStrong)
                Spacer()
                Image(systemName: category.children.isEmpty ? "chevron.right" : (isOpen ? "chevron.up" : "chevron.down"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.Palette.inkTertiary)
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(category.children.isEmpty ? "" : (isOpen ? "하위 카테고리 접기" : "하위 카테고리 펼치기"))

        if isOpen {
            FlowLayout(spacing: Theme.Space.xs) {
                NavigationLink(value: Route.category(category)) { Chip(text: "전체", selected: true) }
                ForEach(category.children) { child in
                    NavigationLink(value: Route.category(child)) { Chip(text: child.name) }
                }
            }
            .buttonStyle(.plain)
            .padding(.leading, 40)
            .padding(.bottom, Theme.Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func submit() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        app.rememberSearch(text)
        router.push(.search(query: text))
    }
}
