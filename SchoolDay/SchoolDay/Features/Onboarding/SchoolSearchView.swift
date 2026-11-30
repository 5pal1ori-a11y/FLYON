import SwiftUI

@MainActor
@Observable
final class SchoolSearchViewModel {
    enum Phase {
        case idle
        case loading
        case results([School], hasMore: Bool)
        case empty
        case failed(String)
    }

    var query = ""
    var office: EducationOffice?
    var level: SchoolLevel?
    private(set) var phase: Phase = .idle

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }

    /// 검색 조건이 바뀔 때마다 달라지는 값 (.task(id:)용)
    var searchKey: String { "\(trimmedQuery)|\(office?.code ?? "")|\(level?.rawValue ?? "")" }

    func search(repository: SchoolRepository) async {
        let name = trimmedQuery
        guard name.count >= 2 else {
            phase = .idle
            return
        }
        // 입력이 이어지는 동안은 요청을 보내지 않는다.
        try? await Task.sleep(for: .milliseconds(350))
        if Task.isCancelled { return }

        phase = .loading
        do {
            let fetched = try await repository.searchSchools(name: name, officeCode: office?.code, level: level)
            if Task.isCancelled { return }
            phase = fetched.value.isEmpty ? .empty : .results(fetched.value, hasMore: fetched.isTruncated)
        } catch is CancellationError {
            return
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

/// STEP 2 학교 검색
struct SchoolSearchView: View {
    let onSelect: (School) -> Void

    @Environment(AppState.self) private var app
    @State private var model = SchoolSearchViewModel()
    @State private var retryCount = 0
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SDSpace.l) {
                Text("어느 학교에 다니나요?")
                    .font(.sdScreenTitle)
                    .foregroundStyle(Color.sdText)

                searchField
                filters
                results
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.bottom, SDSpace.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.sdBackground)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(model.searchKey)#\(retryCount)") {
            await model.search(repository: app.repository)
        }
        .onAppear {
            if DebugScreenshot.screen == "search", model.query.isEmpty {
                model.query = "서울고등"
            } else {
                isSearchFocused = model.trimmedQuery.isEmpty
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: SDSpace.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.sdSubText)
            TextField("학교 이름 검색", text: $model.query)
                .focused($isSearchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !model.query.isEmpty {
                Button {
                    model.query = ""
                    isSearchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.sdSubText)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("검색어 지우기")
            }
        }
        .padding(.leading, SDSpace.l)
        .padding(.trailing, model.query.isEmpty ? SDSpace.l : 0)
        .frame(minHeight: 52)
        .background(Color.sdSurface, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: SDSpace.xs) {
            Menu {
                Button("전체 지역") { model.office = nil }
                ForEach(EducationOffice.all) { office in
                    Button(office.name) { model.office = office }
                }
            } label: {
                HStack(spacing: SDSpace.xs) {
                    Text(model.office.map { "\($0.name)교육청" } ?? "전체 지역")
                    Image(systemName: "chevron.down").imageScale(.small)
                }
                .font(.sdCaptionStrong)
                .foregroundStyle(Color.sdSecondaryText)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(Color.sdSurface, in: Capsule())
                .frame(minHeight: 44)
            }
            .accessibilityLabel("시도교육청 선택")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: SDSpace.s) {
                    SDChip(title: "전체", isSelected: model.level == nil) { model.level = nil }
                    ForEach(SchoolLevel.allCases) { level in
                        SDChip(title: level.neisName, isSelected: model.level == level) { model.level = level }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        switch model.phase {
        case .idle:
            SDStateMessage(
                systemImage: "building.columns",
                title: "학교 이름을 두 글자 이상 입력해 주세요",
                message: "초등학교 · 중학교 · 고등학교를 찾을 수 있어요."
            )
            .padding(.top, SDSpace.xxl)
        case .loading:
            SDLoading()
        case .empty:
            SDStateMessage(
                systemImage: "magnifyingglass",
                title: "검색 결과가 없어요",
                message: "학교 이름이나 지역을 다시 확인해 주세요."
            )
            .padding(.top, SDSpace.xxl)
        case .failed(let message):
            SDStateMessage(
                systemImage: "exclamationmark.triangle",
                title: "학교를 찾지 못했어요",
                message: message,
                retry: { retryCount += 1 }
            )
            .padding(.top, SDSpace.xxl)
        case .results(let schools, let hasMore):
            VStack(spacing: SDSpace.s) {
                ForEach(schools) { school in
                    Button {
                        isSearchFocused = false
                        onSelect(school)
                    } label: {
                        SchoolResultRow(school: school)
                    }
                    .buttonStyle(.plain)
                }
                if hasMore {
                    Text("결과가 더 있어요. 학교 이름을 더 자세히 입력해 주세요.")
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                        .padding(.top, SDSpace.s)
                }
            }
        }
    }
}

private struct SchoolResultRow: View {
    let school: School

    var body: some View {
        HStack(spacing: SDSpace.m) {
            VStack(alignment: .leading, spacing: SDSpace.xs) {
                Text(school.name)
                    .font(.sdBodyStrong)
                    .foregroundStyle(Color.sdText)
                Text(school.address.isEmpty ? school.region : school.address)
                    .font(.sdCaption)
                    .foregroundStyle(Color.sdSubText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: SDSpace.s)
            Image(systemName: "chevron.right")
                .imageScale(.small)
                .foregroundStyle(Color.sdSubText)
        }
        .padding(SDSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.sdSurface, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
        .contentShape(Rectangle())
    }
}
