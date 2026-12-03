import PhotosUI
import SwiftUI
import UIKit

/// 항공편 등록: 탑승권을 찍거나 사진을 골라 편명을 읽고(OCR), 오늘 운항편에서 찾아 등록한다.
struct RegisterView: View {
    @Environment(FlightStore.self) private var store

    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var isReading = false
    @State private var candidates: [String] = []
    @State private var readFailed = false

    @State private var flightNumber = ""
    @State private var isLooking = false
    @State private var found: Flight?
    @State private var notFound: String?
    @State private var ticket: Flight?
    @FocusState private var focused: Bool

    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    VStack(alignment: .leading, spacing: Space.s) {
                        ScreenTitle(title: "항공편 등록")
                        Text("탑승권을 찍으면 편명을 읽어 \(store.airport.name)의 1주일 운항편에서 찾아 드려요.")
                            .font(.text)
                            .foregroundStyle(Palette.sub)
                            .lineSpacing(2)
                    }

                    scanSection
                    manualSection
                    resultSection
                }
                .padding(.horizontal, Space.screen)
                .padding(.top, Space.s)
                .padding(.bottom, Space.l)
                .animation(.easeOut(duration: 0.2), value: found)
                .animation(.easeOut(duration: 0.2), value: notFound)
                .animation(.easeOut(duration: 0.2), value: candidates)
            }
            .background(Palette.background)
            .scrollDismissesKeyboard(.interactively)
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { picked in
                    showCamera = false
                    if let picked { Task { await read(picked) } }
                }
                .ignoresSafeArea()
            }
            .onChange(of: photoItem) {
                guard let item = photoItem else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let picked = UIImage(data: data) {
                        await read(picked)
                    } else {
                        readFailed = true
                    }
                    photoItem = nil
                }
            }
            .sheet(item: $ticket) { TicketSheet(flight: $0) }
            .task {
                if DebugShot.screen == "register-found" {
                    flightNumber = "KE017"
                    candidates = ["KE017", "OZ102"]
                    await lookup()
                }
            }
        }
    }

    // MARK: 탑승권 읽기

    private var scanSection: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let image {
                preview(image)
            } else {
                dropZone
            }

            if !candidates.isEmpty {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(candidates.count == 1 ? "편명을 찾았어요" : "편명 후보 \(candidates.count)개를 찾았어요")
                        .font(.noteStrong)
                        .foregroundStyle(Palette.sub)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.s) {
                            ForEach(candidates, id: \.self) { candidate in
                                let selected = normalized == candidate
                                Button {
                                    flightNumber = candidate
                                    Task { await lookup() }
                                } label: {
                                    Text(candidate)
                                        .font(.code(15))
                                        .foregroundStyle(selected ? Palette.onBrand : Palette.ink)
                                        .padding(.horizontal, 14)
                                        .frame(height: 40)
                                        .background(selected ? Palette.brand : Palette.raised,
                                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(PressStyle())
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                    }
                }
            } else if readFailed {
                Label("편명을 읽지 못했어요. 글자가 잘 보이게 다시 찍거나 아래에 직접 입력해 주세요.",
                      systemImage: "exclamationmark.circle")
                    .font(.note)
                    .foregroundStyle(Palette.warn)
                    .lineSpacing(2)
            }
        }
    }

    /// 촬영 전: 무엇을 올리면 되는지와 두 가지 방법
    private var dropZone: some View {
        VStack(spacing: Space.l) {
            VStack(spacing: Space.s) {
                Image(systemName: "viewfinder")
                    .font(.system(size: 32, weight: .regular))
                    .foregroundStyle(Palette.ink)
                    .padding(.bottom, Space.xs)
                Text("탑승권 또는 e-티켓")
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                Text("사진은 이 기기 안에서만 읽고 저장하지 않아요.")
                    .font(.note)
                    .foregroundStyle(Palette.sub)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Space.s)

            sourceButtons
        }
        .surface(padding: Space.l)
    }

    /// 사진을 고른 뒤: 미리보기와 분석 상태
    private func preview(_ image: UIImage) -> some View {
        VStack(spacing: Space.m) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(height: 180)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .overlay {
                    if isReading {
                        ZStack {
                            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                                .fill(Palette.background.opacity(0.55))
                            ScanLine()
                        }
                    }
                }
                .accessibilityLabel("고른 탑승권 사진")

            HStack(spacing: Space.s) {
                if isReading {
                    ProgressView().controlSize(.small).tint(Palette.sub)
                    Text("글자를 읽는 중…")
                        .font(.note)
                        .foregroundStyle(Palette.sub)
                } else {
                    Image(systemName: candidates.isEmpty ? "exclamationmark.circle" : "checkmark.circle.fill")
                        .foregroundStyle(candidates.isEmpty ? Palette.warn : Palette.good)
                    Text(candidates.isEmpty ? "편명을 찾지 못했어요" : "읽기 완료")
                        .font(.note)
                        .foregroundStyle(Palette.sub)
                }
                Spacer()
                Button("다시 올리기") { reset() }
                    .font(.noteStrong)
                    .foregroundStyle(Palette.ink)
                    .buttonStyle(PressStyle())
                    .disabled(isReading)
            }
        }
        .surface()
    }

    private var sourceButtons: some View {
        HStack(spacing: 12) {
            Button { showCamera = true } label: {
                Label("촬영", systemImage: "camera.fill")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!cameraAvailable)
            .accessibilityLabel("카메라로 촬영")

            PhotosPicker(selection: $photoItem, matching: .images) {
                Label("사진 가져오기", systemImage: "photo")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    // MARK: 직접 입력

    private var manualSection: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("편명 직접 입력")
            HStack(spacing: 12) {
                TextField("", text: $flightNumber, prompt: Text("KE017").foregroundStyle(Palette.faint))
                    .font(.code(20))
                    .foregroundStyle(Palette.ink)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($focused)
                    .onSubmit { Task { await lookup() } }
                    .padding(.horizontal, Space.m)
                    .frame(height: 54)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.control + 2, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.control + 2, style: .continuous)
                            .strokeBorder(focused ? Palette.brand : Color.clear, lineWidth: 1.5)
                    )
                    .animation(.easeOut(duration: 0.15), value: focused)

                Button {
                    focused = false
                    Task { await lookup() }
                } label: {
                    if isLooking {
                        ProgressView().tint(Palette.onBrand)
                    } else {
                        Text("조회")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .frame(width: 88)
                .disabled(normalized.isEmpty || isLooking)
            }
        }
    }

    // MARK: 결과

    @ViewBuilder
    private var resultSection: some View {
        if let found {
            let saved = store.isSaved(found)
            VStack(alignment: .leading, spacing: Space.m) {
                SectionHeader(title: "찾은 항공편") {
                    if found.isSample { PreviewBadge() }
                }
                FlightList(flights: [found]) { ticket = $0 }
                if saved {
                    Label("내 항공편에 등록했어요", systemImage: "checkmark.circle.fill")
                        .font(.textStrong)
                        .foregroundStyle(Palette.good)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                } else {
                    Button {
                        store.save(found)
                        ticket = found
                    } label: {
                        Label("내 항공편으로 등록", systemImage: "bookmark.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
            }
            .sensoryFeedback(.success, trigger: saved)
            .transition(.opacity)
        } else if let notFound {
            EmptyState(
                icon: "airplane",
                title: "\(notFound) 편을 찾지 못했어요",
                message: "\(store.airport.name)의 1주일 여객편에서 찾아요.\n다른 공항 편이면 홈에서 공항을 바꿔 주세요."
            )
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .transition(.opacity)
        }
    }

    // MARK: 동작

    private var normalized: String {
        flightNumber.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    private func reset() {
        image = nil
        candidates = []
        readFailed = false
    }

    private func read(_ picked: UIImage) async {
        image = picked
        isReading = true
        readFailed = false
        candidates = []
        found = nil
        notFound = nil
        let lines = await TicketScanner.recognizeText(in: picked)
        let numbers = TicketScanner.flightNumbers(in: lines)
        isReading = false
        candidates = numbers
        if let first = numbers.first {
            flightNumber = first
            await lookup()
        } else {
            readFailed = true
        }
    }

    private func lookup() async {
        let target = normalized
        guard !target.isEmpty else { return }
        flightNumber = target
        isLooking = true
        found = nil
        notFound = nil
        let hit = await store.lookup(flightId: target)
        isLooking = false
        if let hit { found = hit } else { notFound = target }
    }
}

/// 글자를 읽는 동안 사진 위를 오르내리는 선
private struct ScanLine: View {
    @State private var down = false

    var body: some View {
        GeometryReader { proxy in
            Rectangle()
                .fill(Palette.brand)
                .frame(height: 2)
                .padding(.horizontal, Space.m)
                .offset(y: down ? proxy.size.height - Space.m : Space.m)
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { down = true }
                }
        }
        .accessibilityHidden(true)
    }
}

/// 기본 카메라로 한 장 찍기
struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void
        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}
