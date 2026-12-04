import SwiftUI

/// 내가 가진 쿠폰을 등록해 두면 장바구니 최저가 계산에 적용한다.
/// 쿠폰은 쇼핑몰에서 자동으로 가져올 수 없어 사용자가 직접 등록한다(캡처를 올리면 양식을 채워 준다).
struct CouponsView: View {
    @EnvironmentObject private var app: AppState

    @State private var coupons: [Coupon]?
    @State private var error: APIError?
    @State private var showForm = false
    @State private var deleting: Coupon?

    var body: some View {
        Group {
            if let coupons {
                if coupons.isEmpty {
                    StateView(systemImage: "ticket", title: "등록한 쿠폰이 없어요",
                              message: "가지고 있는 쿠폰을 등록하면 장바구니 최저가를 찾을 때 쿠폰을 적용한 예상 가격까지 계산해요.",
                              actionTitle: "쿠폰 등록") { showForm = true }
                        .frame(maxHeight: .infinity)
                } else {
                    list(coupons)
                }
            } else if let error {
                StateView(systemImage: "wifi.exclamationmark", title: "불러오지 못했어요", message: error.message,
                          actionTitle: "다시 시도") { Task { await reload() } }
                    .frame(maxHeight: .infinity)
            } else {
                LoadingView().frame(maxHeight: .infinity)
            }
        }
        .screenBackground()
        .navigationTitle("내 쿠폰")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("등록") { showForm = true }
                    .font(TextStyle.bodyStrong.font)
                    .tint(Theme.Palette.ink)
            }
        }
        .sheet(isPresented: $showForm) {
            CouponFormView { Task { await reload() } }
        }
        .confirmationDialog("이 쿠폰을 지울까요?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("지우기", role: .destructive) {
                if let coupon = deleting { Task { await delete(coupon) } }
            }
            Button("취소", role: .cancel) {}
        }
        .task { if coupons == nil { await reload() } }
    }

    private func list(_ coupons: [Coupon]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                NoticeBanner(text: "쿠폰 적용가는 등록한 조건으로 계산한 예상 금액이에요. 실제 적용 여부는 쇼핑몰 결제 화면에서 확인해 주세요.")
                ForEach(coupons) { coupon in
                    HStack(alignment: .top, spacing: Theme.Space.sm) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Tag(text: coupon.mall.isEmpty ? "모든 쇼핑몰" : coupon.mall)
                                if coupon.expired {
                                    Tag(text: "기간 만료", color: Theme.Palette.danger)
                                }
                            }
                            Text(coupon.name).textStyle(.bodyStrong)
                            Text(Self.benefit(coupon)).textStyle(.callout)
                            Text(Self.conditions(coupon)).textStyle(.caption, color: Theme.Palette.inkSecondary)
                        }
                        Spacer(minLength: 0)
                        IconButton(systemName: "trash", label: "쿠폰 지우기") { deleting = coupon }
                    }
                    .cardStyle()
                    .opacity(coupon.expired ? 0.55 : 1)
                }
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.vertical, Theme.Space.md)
        }
        .refreshable { await reload() }
    }

    static func benefit(_ coupon: Coupon) -> String {
        if coupon.kind == "percent" {
            let percent = "\(NSDecimalNumber(decimal: coupon.value.value).stringValue)% 할인"
            if let cap = coupon.maxDiscount { return "\(percent) (최대 \(Format.won(cap.value)))" }
            return percent
        }
        return "\(Format.won(coupon.value.value)) 할인"
    }

    static func conditions(_ coupon: Coupon) -> String {
        var parts: [String] = []
        if let minOrder = coupon.minOrder, minOrder.value > 0 {
            parts.append("\(Format.won(minOrder.value)) 이상 구매 시")
        } else {
            parts.append("최소 주문 금액 없음")
        }
        parts.append(coupon.expiresOn.map { "\($0)까지" } ?? "기간 제한 없음")
        return parts.joined(separator: " · ")
    }

    private func reload() async {
        do {
            coupons = try await APIClient.shared.get("/coupons")
            error = nil
        } catch let apiError as APIError {
            if coupons == nil { error = apiError } else { app.show(apiError.message) }
        } catch {}
    }

    private func delete(_ coupon: Coupon) async {
        do {
            try await APIClient.shared.delete("/coupons/\(coupon.id)")
            coupons?.removeAll { $0.id == coupon.id }
        } catch let apiError as APIError {
            app.show(apiError.message)
        } catch {}
    }
}

private struct CouponFormView: View {
    let onSaved: () -> Void

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var mall = ""
    @State private var name = ""
    @State private var kind = "amount"
    @State private var valueText = ""
    @State private var minOrderText = ""
    @State private var maxDiscountText = ""
    @State private var hasExpiry = false
    @State private var expiry = Date()

    @State private var showPhotoSource = false
    @State private var isReading = false
    @State private var isSaving = false
    @State private var message: String?
    @State private var messageIsWarning = false

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private var value: Int? { Int(valueText) }

    private var canSave: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, let value, value > 0 else { return false }
        return kind == "amount" || value <= 100
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.md) {
                    Button {
                        showPhotoSource = true
                    } label: {
                        if isReading {
                            ProgressView()
                        } else {
                            Label("쿠폰 캡처로 자동 입력", systemImage: "photo.on.rectangle")
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(isReading)
                    if let message {
                        NoticeBanner(text: message, kind: messageIsWarning ? .warning : .info)
                    }

                    field("쿠폰 이름") {
                        TextField("예: 첫 구매 10% 쿠폰", text: $name)
                    }
                    field("쓸 수 있는 쇼핑몰") {
                        TextField("예: 11번가 (비워 두면 모든 쇼핑몰)", text: $mall)
                    }
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        Text("할인 방식").textStyle(.captionStrong, color: Theme.Palette.inkSecondary)
                        Picker("할인 방식", selection: $kind) {
                            Text("금액 할인(원)").tag("amount")
                            Text("비율 할인(%)").tag("percent")
                        }
                        .pickerStyle(.segmented)
                    }
                    field(kind == "percent" ? "할인율(%)" : "할인 금액(원)") {
                        numberField(kind == "percent" ? "예: 10" : "예: 3000", text: $valueText)
                    }
                    if kind == "percent", let value, value > 100 {
                        Text("할인율은 100% 이하여야 해요.").textStyle(.caption, color: Theme.Palette.danger)
                    }
                    if kind == "percent" {
                        field("최대 할인 금액(원) · 없으면 비워 두세요") {
                            numberField("예: 5000", text: $maxDiscountText)
                        }
                    }
                    field("최소 주문 금액(원) · 없으면 비워 두세요") {
                        numberField("예: 30000", text: $minOrderText)
                    }
                    Toggle(isOn: $hasExpiry) {
                        Text("유효기간 있음").textStyle(.body)
                    }
                    .tint(Theme.Palette.ink)
                    if hasExpiry {
                        DatePicker("사용 기한", selection: $expiry, displayedComponents: .date)
                            .font(TextStyle.body.font)
                            .environment(\.locale, Locale(identifier: "ko_KR"))
                    }
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving { ProgressView() } else { Text("등록하기") }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canSave || isSaving)
                    .padding(.top, Theme.Space.xs)
                    Text("캡처 이미지는 이 기기 안에서만 글자를 읽고 서버로 보내지 않아요.")
                        .textStyle(.caption, color: Theme.Palette.inkTertiary)
                }
                .padding(.horizontal, Theme.Space.screen)
                .padding(.vertical, Theme.Space.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .navigationTitle("쿠폰 등록")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("닫기") { dismiss() }.tint(Theme.Palette.ink)
                }
            }
            .photoSource(isPresented: $showPhotoSource) { image in
                Task { await fill(from: image) }
            }
        }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(title).textStyle(.captionStrong, color: Theme.Palette.inkSecondary)
            content()
                .font(TextStyle.body.font)
                .padding(.horizontal, Theme.Space.sm)
                .frame(minHeight: 48)
                .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        }
    }

    private func numberField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: Binding(
            get: { text.wrappedValue },
            set: { text.wrappedValue = String($0.filter(\.isNumber).prefix(9)) }
        ))
        .keyboardType(.numberPad)
    }

    private static func wholeNumber(_ money: Money?) -> String {
        guard let money else { return "" }
        return "\(NSDecimalNumber(decimal: money.value).intValue)"
    }

    private func fill(from image: UIImage) async {
        isReading = true
        defer { isReading = false }
        let text = await ImageSearch.recognizeLines(in: image)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            message = "캡처에서 글자를 읽지 못했어요. 직접 입력해 주세요."
            messageIsWarning = true
            return
        }
        do {
            let draft: CouponDraft = try await APIClient.shared.post("/coupons/parse", body: TextBody(text: String(text.prefix(8000))))
            if let draftName = draft.name, !draftName.isEmpty { name = draftName }
            if let draftMall = draft.mall { mall = draftMall }
            if let draftKind = draft.kind, draftKind == "percent" || draftKind == "amount" { kind = draftKind }
            if draft.value != nil { valueText = Self.wholeNumber(draft.value) }
            if draft.minOrder != nil { minOrderText = Self.wholeNumber(draft.minOrder) }
            if draft.maxDiscount != nil { maxDiscountText = Self.wholeNumber(draft.maxDiscount) }
            if let day = draft.expiresOn, let date = Self.dayFormatter.date(from: day) {
                hasExpiry = true
                expiry = date
            }
            if draft.recognized {
                message = "캡처에서 읽은 내용으로 채웠어요. 틀린 곳이 없는지 확인한 뒤 등록해 주세요."
                messageIsWarning = false
            } else {
                message = "할인 금액이나 할인율을 읽지 못했어요. 직접 입력해 주세요."
                messageIsWarning = true
            }
        } catch let error as APIError {
            message = error.message
            messageIsWarning = true
        } catch {}
    }

    private func save() async {
        guard let value, canSave else { return }
        isSaving = true
        defer { isSaving = false }
        let trimmedMall = mall.trimmingCharacters(in: .whitespaces)
        let body = CouponRequest(
            mall: trimmedMall.isEmpty ? nil : trimmedMall,
            name: name.trimmingCharacters(in: .whitespaces),
            kind: kind,
            value: value,
            minOrder: Int(minOrderText),
            maxDiscount: kind == "percent" ? Int(maxDiscountText).flatMap { $0 > 0 ? $0 : nil } : nil,
            expiresOn: hasExpiry ? Self.dayFormatter.string(from: expiry) : nil
        )
        do {
            let _: Coupon = try await APIClient.shared.post("/coupons", body: body)
            app.show("쿠폰을 등록했어요")
            onSaved()
            dismiss()
        } catch let error as APIError {
            message = error.message
            messageIsWarning = true
        } catch {}
    }
}
