import SwiftUI

/// 장바구니 캡처 → 상품 목록 → 상품별 최저가(등록한 쿠폰 적용가 포함)
@MainActor
final class CartScanModel: ObservableObject {
    struct Line: Identifiable {
        enum State {
            case idle, searching, waiting
            case done(CartMatchResponse)
            case failed(String)
        }

        let id = UUID()
        var name: String
        var price: Int?
        var quantity: Int
        var state: State = .idle
    }

    @Published var lines: [Line] = []
    @Published var isReading = false
    @Published var notice: String?
    @Published var isMatching = false
    @Published var showResults = false

    private var task: Task<Void, Never>?

    var searchable: [Line] { lines.filter { $0.name.trimmingCharacters(in: .whitespaces).count >= 2 } }

    var totalSaving: Decimal {
        lines.reduce(Decimal(0)) { sum, line in
            if case .done(let result) = line.state, let saving = result.saving { return sum + saving.value }
            return sum
        }
    }

    /// 캡처 이미지는 기기에서만 글자를 읽고, 읽은 글자만 서버로 보내 상품 목록으로 정리한다.
    func read(_ image: UIImage) async {
        isReading = true
        notice = nil
        defer { isReading = false }
        let text = await ImageSearch.recognizeLines(in: image)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            notice = "캡처에서 글자를 읽지 못했어요. 상품명과 가격이 또렷하게 보이는 화면으로 다시 시도해 주세요."
            return
        }
        do {
            let response: CartParseResponse = try await APIClient.shared.post("/cart/parse", body: TextBody(text: String(text.prefix(8000))))
            let known = Set(lines.map { $0.name })
            let added = response.items.filter { !known.contains($0.name) }
            lines.append(contentsOf: added.map { Line(name: $0.name, price: $0.price, quantity: $0.quantity) })
            notice = response.items.isEmpty ? (response.notice ?? "상품을 찾지 못했어요.") : nil
        } catch let error as APIError {
            notice = error.message
        } catch {
            notice = "캡처를 분석하지 못했어요."
        }
    }

    func addBlank() {
        lines.append(Line(name: "", price: nil, quantity: 1))
    }

    func remove(_ id: UUID) {
        lines.removeAll { $0.id == id }
    }

    func findAll() {
        task?.cancel()
        lines.removeAll { $0.name.trimmingCharacters(in: .whitespaces).count < 2 }
        for index in lines.indices { lines[index].state = .idle }
        let ids = lines.map(\.id)
        guard !ids.isEmpty else { return }
        isMatching = true
        showResults = true
        task = Task { [weak self] in
            for id in ids {
                if Task.isCancelled { break }
                await self?.match(id)
            }
            if !Task.isCancelled { self?.isMatching = false }
        }
    }

    func backToEdit() {
        task?.cancel()
        isMatching = false
        showResults = false
    }

    func stop() {
        task?.cancel()
        isMatching = false
    }

    func reset() {
        task?.cancel()
        isMatching = false
        showResults = false
        lines = []
        notice = nil
    }

    private func set(_ id: UUID, _ state: Line.State) {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[index].state = state
    }

    /// 공급처 호출 한도에 걸리면(busy) 잠시 기다렸다가 다시 시도한다.
    private func match(_ id: UUID) async {
        guard let line = lines.first(where: { $0.id == id }) else { return }
        let body = CartMatchRequest(name: line.name.trimmingCharacters(in: .whitespaces), price: line.price, quantity: max(1, min(line.quantity, 99)))
        let maxAttempts = 4
        for attempt in 1...maxAttempts {
            set(id, .searching)
            do {
                let result: CartMatchResponse = try await APIClient.shared.post("/cart/match", body: body)
                if result.status == "busy" && attempt < maxAttempts {
                    set(id, .waiting)
                    try await Task.sleep(nanoseconds: 15_000_000_000)
                    continue
                }
                set(id, .done(result))
                return
            } catch let error as APIError {
                if error.status == 429 && attempt < maxAttempts {
                    set(id, .waiting)
                    do { try await Task.sleep(nanoseconds: 15_000_000_000) } catch {
                        set(id, .idle)
                        return
                    }
                    continue
                }
                set(id, .failed(error.message))
                return
            } catch {
                // 화면을 벗어나거나 다시 시작해 취소된 경우
                set(id, .idle)
                return
            }
        }
    }
}

struct CartScanView: View {
    @StateObject private var model = CartScanModel()
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.openURL) private var openURL

    @State private var showPhotoSource = false
    @State private var openingOfferId: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                if model.showResults {
                    results
                } else if model.lines.isEmpty && !model.isReading {
                    intro
                } else {
                    editor
                }
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.vertical, Theme.Space.md)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .navigationTitle("장바구니 최저가")
        .navigationBarTitleDisplayMode(.inline)
        .photoSource(isPresented: $showPhotoSource) { image in
            Task { await model.read(image) }
        }
        .onDisappear { model.stop() }
    }

    // MARK: 시작

    private var intro: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            Text("장바구니 캡처를 올리면\n상품별 최저가를 찾아 드려요")
                .textStyle(.title)
            Text("쇼핑몰 장바구니 화면을 캡처해서 올려 주세요. 상품명과 가격을 읽어, 연결된 쇼핑몰에서 같은 상품을 더 싸게 살 수 있는지 찾아요.")
                .textStyle(.callout, color: Theme.Palette.inkSecondary)
            if let notice = model.notice {
                NoticeBanner(text: notice, kind: .warning)
            }
            Button {
                showPhotoSource = true
            } label: {
                Label("장바구니 캡처 올리기", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(PrimaryButtonStyle())
            Button {
                model.addBlank()
            } label: {
                Label("상품명 직접 입력", systemImage: "square.and.pencil")
            }
            .buttonStyle(SecondaryButtonStyle())
            couponLink
            NoticeBanner(text: "캡처 이미지는 이 기기 안에서만 글자를 읽고 서버로 보내지 않아요. 읽어 낸 상품명·가격만 검색에 사용하고 저장하지 않아요.")
            NoticeBanner(text: "가격은 연결된 쇼핑몰 8곳(11번가·SSG·GS SHOP·하이마트·롯데홈쇼핑·Hmall·풀무원·교보문고)에서 찾아요. 쿠팡·컬리 등은 검색 화면으로 바로 가는 링크를 함께 드려요.")
        }
    }

    @ViewBuilder
    private var couponLink: some View {
        if auth.isSignedIn {
            NavigationLink(value: Route.my(.coupons)) {
                linkRow("내 쿠폰 등록·관리", detail: "등록한 쿠폰을 적용한 예상 가격까지 계산해요")
            }
            .buttonStyle(.plain)
        } else {
            Button { app.showLogin = true } label: {
                linkRow("로그인하고 쿠폰 등록하기", detail: "쿠폰을 등록하면 적용한 예상 가격까지 계산해요")
            }
            .buttonStyle(.plain)
        }
    }

    private func linkRow(_ title: String, detail: String) -> some View {
        HStack(spacing: Theme.Space.sm) {
            Image(systemName: "ticket")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.Palette.ink)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.bodyStrong)
                Text(detail).textStyle(.caption, color: Theme.Palette.inkSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.Palette.inkTertiary)
        }
        .cardStyle()
        .contentShape(Rectangle())
    }

    // MARK: 목록 확인·수정

    private var editor: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text("읽은 상품을 확인해 주세요").textStyle(.title)
                Text("잘못 읽은 이름은 고치고, 필요 없는 상품은 지워 주세요.")
                    .textStyle(.callout, color: Theme.Palette.inkSecondary)
            }
            if model.isReading {
                LoadingView(text: "캡처에서 상품을 읽는 중이에요")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Space.lg)
            }
            if let notice = model.notice {
                NoticeBanner(text: notice, kind: .warning)
            }
            ForEach($model.lines) { $line in
                CartLineEditor(line: $line) { model.remove(line.id) }
            }
            HStack(spacing: Theme.Space.xs) {
                Button {
                    showPhotoSource = true
                } label: {
                    Label("캡처 추가", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(SecondaryButtonStyle())
                Button {
                    model.addBlank()
                } label: {
                    Label("직접 추가", systemImage: "plus")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .disabled(model.isReading)
            couponLink
            Button {
                model.findAll()
            } label: {
                Text(model.searchable.isEmpty ? "최저가 찾기" : "\(model.searchable.count)개 상품 최저가 찾기")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.searchable.isEmpty || model.isReading)
            if model.searchable.count > 3 {
                Text("쇼핑몰 호출 한도 때문에 상품이 많으면 몇 분 걸릴 수 있어요.")
                    .textStyle(.caption, color: Theme.Palette.inkTertiary)
            }
        }
    }

    // MARK: 결과

    private var results: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                if model.isMatching {
                    Text("최저가를 찾는 중이에요").textStyle(.title)
                    Text("상품을 하나씩 찾고 있어요. 화면을 벗어나면 멈춰요.")
                        .textStyle(.callout, color: Theme.Palette.inkSecondary)
                } else if model.totalSaving > 0 {
                    Text("최대 \(Format.won(model.totalSaving)) 아낄 수 있어요").textStyle(.title)
                    Text("장바구니 가격과 비교한 예상 금액이에요. 배송비는 포함하지 않았어요.")
                        .textStyle(.callout, color: Theme.Palette.inkSecondary)
                } else {
                    Text("찾은 결과예요").textStyle(.title)
                    Text("장바구니보다 확실히 더 싼 상품은 찾지 못했어요.")
                        .textStyle(.callout, color: Theme.Palette.inkSecondary)
                }
            }
            ForEach(model.lines) { line in
                CartResultCard(line: line, openingOfferId: openingOfferId) { offerId in open(offerId) }
            }
            NoticeBanner(text: "이름이 비슷한 상품을 찾은 것이라 용량·수량·옵션이 다를 수 있어요. 구매 전에 판매처에서 꼭 확인해 주세요. 구매 링크는 제휴 링크일 수 있고, 제휴 여부는 순위에 영향을 주지 않아요.")
            Button("목록 고치기") { model.backToEdit() }
                .buttonStyle(SecondaryButtonStyle())
            Button("새로 시작") { model.reset() }
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    private func open(_ offerId: Int) {
        guard openingOfferId == nil else { return }
        openingOfferId = offerId
        Task {
            defer { openingOfferId = nil }
            do {
                let response: ClickResponse = try await APIClient.shared.post("/offers/\(offerId)/click")
                guard let url = URL(string: response.url), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
                    app.show("구매 링크가 올바르지 않아요.")
                    return
                }
                openURL(url)
            } catch let error as APIError {
                app.show(error.message)
            } catch {}
        }
    }
}

private struct CartLineEditor: View {
    @Binding var line: CartScanModel.Line
    let onDelete: () -> Void

    private var priceText: Binding<String> {
        Binding(
            get: { line.price.map(String.init) ?? "" },
            set: { line.price = Int($0.filter(\.isNumber).prefix(9)) }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack(alignment: .top, spacing: Theme.Space.xs) {
                TextField("상품명", text: $line.name, axis: .vertical)
                    .font(TextStyle.body.font)
                    .lineLimit(1...3)
                Button(action: onDelete) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.Palette.inkTertiary)
                        .frame(width: Theme.minTouch, height: Theme.minTouch, alignment: .topTrailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("이 상품 지우기")
            }
            Divider().overlay(Theme.Palette.line)
            HStack(spacing: Theme.Space.xs) {
                Text("장바구니 가격").textStyle(.caption, color: Theme.Palette.inkSecondary)
                TextField("모르면 비워 두세요", text: priceText)
                    .font(TextStyle.callout.font)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                Text("원").textStyle(.callout, color: Theme.Palette.inkSecondary)
            }
        }
        .cardStyle()
    }
}

private struct CartResultCard: View {
    let line: CartScanModel.Line
    let openingOfferId: Int?
    let onBuy: (Int) -> Void

    @State private var showOthers = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(line.name).textStyle(.bodyStrong).lineLimit(2)
                if let price = line.price {
                    Text("장바구니 가격 \(Format.won(Decimal(price)))")
                        .textStyle(.caption, color: Theme.Palette.inkSecondary)
                }
            }
            Divider().overlay(Theme.Palette.line)
            content
        }
        .cardStyle()
    }

    @ViewBuilder
    private var content: some View {
        switch line.state {
        case .idle:
            status("차례를 기다리고 있어요", loading: false)
        case .searching:
            status("쇼핑몰에서 찾는 중이에요", loading: true)
        case .waiting:
            status("쇼핑몰 호출 한도 때문에 잠시 기다리는 중이에요", loading: true)
        case .failed(let message):
            Text(message).textStyle(.callout, color: Theme.Palette.danger)
        case .done(let result):
            if result.status == "ok", !result.candidates.isEmpty {
                matched(result)
            } else {
                Text(result.notice ?? fallbackMessage(result.status))
                    .textStyle(.callout, color: Theme.Palette.inkSecondary)
            }
            ExternalSearchLinks(query: result.query)
        }
    }

    private func fallbackMessage(_ status: String) -> String {
        switch status {
        case "not_found": return "연결된 쇼핑몰에서 같은 상품을 찾지 못했어요."
        case "busy": return "쇼핑몰 호출 한도에 걸렸어요. 잠시 후 다시 시도해 주세요."
        case "no_provider": return "연결된 상품 데이터 공급처가 없어요."
        default: return "쇼핑몰이 응답하지 않았어요. 잠시 후 다시 시도해 주세요."
        }
    }

    private func status(_ text: String, loading: Bool) -> some View {
        HStack(spacing: Theme.Space.xs) {
            if loading { ProgressView().controlSize(.small) }
            Text(text).textStyle(.callout, color: Theme.Palette.inkSecondary)
        }
    }

    @ViewBuilder
    private func matched(_ result: CartMatchResponse) -> some View {
        let best = result.candidates.first { $0.offerId == result.bestOfferId }
        let others = result.candidates.filter { $0.offerId != best?.offerId }
        if let best {
            HStack(spacing: 6) {
                Tag(text: "찾은 최저가", color: Theme.Palette.onInk, background: Theme.Palette.ink)
                if let saving = result.saving {
                    Tag(text: "\(Format.won(saving.value)) 절약", color: Theme.Palette.positive)
                }
            }
            candidateRow(best)
        }
        if let notice = result.notice {
            Text(notice).textStyle(.caption, color: Theme.Palette.inkSecondary)
        }
        if !others.isEmpty {
            if best == nil {
                ForEach(others) { candidateRow($0) }
            } else {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showOthers.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(showOthers ? "다른 후보 접기" : "다른 후보 \(others.count)개 보기")
                            .textStyle(.captionStrong, color: Theme.Palette.inkSecondary)
                        Image(systemName: showOthers ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.Palette.inkSecondary)
                    }
                    .frame(minHeight: Theme.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showOthers {
                    ForEach(others) { candidateRow($0) }
                }
            }
        }
    }

    private func candidateRow(_ candidate: CartCandidate) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            NavigationLink(value: Route.product(candidate.product, recommendation: nil)) {
                HStack(alignment: .top, spacing: Theme.Space.sm) {
                    ProductImage(url: candidate.product.imageURL, size: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            if let seller = candidate.sellerName {
                                Text(seller).textStyle(.captionStrong, color: Theme.Palette.inkSecondary)
                            }
                            Tag(text: candidate.certainty == "same" ? "모델명 일치" : "비슷한 상품")
                        }
                        Text(candidate.title)
                            .textStyle(.callout)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if candidate.couponDiscount.value > 0 {
                            Text(Format.won(candidate.price.value))
                                .textStyle(.caption, color: Theme.Palette.inkTertiary)
                                .strikethrough()
                            Text("\(Format.won(candidate.finalPrice.value))")
                                .textStyle(.price)
                            Text("쿠폰 '\(candidate.couponName ?? "쿠폰")' \(Format.won(candidate.couponDiscount.value)) 할인 적용 예상가")
                                .textStyle(.caption, color: Theme.Palette.positive)
                        } else {
                            Text(Format.won(candidate.price.value)).textStyle(.price)
                        }
                        Text(Format.shipping(candidate.shippingFee?.value))
                            .textStyle(.caption, color: Theme.Palette.inkSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let caution = candidate.caution {
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
                    Text(caution).font(TextStyle.caption.font)
                }
                .foregroundStyle(Theme.Palette.warning)
            }
            Button {
                onBuy(candidate.offerId)
            } label: {
                if openingOfferId == candidate.offerId {
                    ProgressView()
                } else {
                    Text("판매처에서 보기")
                }
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(openingOfferId != nil)
        }
    }
}
