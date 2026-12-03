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
    @State private var readMessage: String?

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
                VStack(alignment: .leading, spacing: 18) {
                    ScreenTitle(title: "항공편 등록", subtitle: "탑승권을 찍으면 편명을 읽어 등록해요")
                    scanCard
                    manualCard
                    resultCard
                }
                .padding(16)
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
                        readMessage = "사진을 불러오지 못했어요."
                    }
                    photoItem = nil
                }
            }
            .sheet(item: $ticket) { TicketSheet(flight: $0) }
        }
    }

    // MARK: 1. 탑승권 읽기

    private var scanCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("1", "탑승권에서 편명 읽기")

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Palette.board)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(8)
                        .opacity(isReading ? 0.4 : 1)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "text.viewfinder")
                            .font(.system(size: 38, weight: .light))
                            .foregroundStyle(Palette.amber)
                        Text("탑승권이나 e-티켓을 찍으면\n항공편명을 자동으로 읽어요")
                            .font(.app(13))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Palette.sub)
                    }
                }
                if isReading {
                    VStack(spacing: 8) {
                        ProgressView().tint(Palette.amber)
                        Text("글자를 읽는 중…").font(.app(13, weight: .medium)).foregroundStyle(Palette.ink)
                    }
                }
            }
            .frame(height: 190)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Palette.tileEdge, style: StrokeStyle(lineWidth: 1, dash: image == nil ? [6, 5] : []))
            )

            HStack(spacing: 10) {
                Button { showCamera = true } label: {
                    actionLabel("촬영하기", "camera.fill", filled: true)
                }
                .buttonStyle(.plain)
                .disabled(!cameraAvailable)
                .opacity(cameraAvailable ? 1 : 0.4)

                PhotosPicker(selection: $photoItem, matching: .images) {
                    actionLabel("사진에서 고르기", "photo.on.rectangle", filled: false)
                }
                .buttonStyle(.plain)
            }

            if !candidates.isEmpty {
                Text("읽은 편명을 골라 주세요")
                    .font(.app(12, weight: .medium))
                    .foregroundStyle(Palette.sub)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(candidates, id: \.self) { candidate in
                            Button {
                                flightNumber = candidate
                                Task { await lookup() }
                            } label: {
                                Text(candidate)
                                    .font(.board(15))
                                    .foregroundStyle(flightNumber == candidate ? Palette.board : Palette.amber)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(flightNumber == candidate ? Palette.amber : Palette.tile, in: Capsule())
                                    .overlay(Capsule().strokeBorder(Palette.amber.opacity(0.5), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            if let readMessage {
                Text(readMessage).font(.app(12)).foregroundStyle(Palette.warn)
            }
            Text("사진은 이 기기 안에서만 처리하고, 저장하거나 밖으로 보내지 않아요.")
                .font(.app(11))
                .foregroundStyle(Palette.faint)
        }
        .card()
    }

    // MARK: 2. 직접 입력

    private var manualCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("2", "편명 확인")
            HStack(spacing: 10) {
                TextField("예: KE017", text: $flightNumber)
                    .font(.board(20))
                    .foregroundStyle(Palette.amber)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($focused)
                    .onSubmit { Task { await lookup() } }
                    .padding(.horizontal, 14)
                    .frame(height: 50)
                    .background(Palette.board, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Palette.tileEdge, lineWidth: 1)
                    )
                Button {
                    focused = false
                    Task { await lookup() }
                } label: {
                    Group {
                        if isLooking { ProgressView().tint(Palette.board) } else { Text("조회").font(.app(16, weight: .bold)) }
                    }
                    .foregroundStyle(Palette.board)
                    .frame(width: 72, height: 50)
                    .background(Palette.amber, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(normalized.isEmpty || isLooking)
                .opacity(normalized.isEmpty ? 0.4 : 1)
            }
        }
        .card()
    }

    // MARK: 3. 결과

    @ViewBuilder
    private var resultCard: some View {
        if let found {
            VStack(alignment: .leading, spacing: 14) {
                sectionTitle("3", "이 항공편이 맞나요?")
                Button { ticket = found } label: {
                    BoardRow(flight: found)
                        .background(Palette.board, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                let saved = store.isSaved(found)
                Button {
                    store.save(found)
                    ticket = found
                } label: {
                    Label(saved ? "등록된 항공편이에요" : "내 항공편으로 등록",
                          systemImage: saved ? "checkmark.circle.fill" : "bookmark.fill")
                        .font(.app(16, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .foregroundStyle(saved ? Palette.good : Palette.board)
                        .background(saved ? Palette.raised : Palette.amber,
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(saved)
                .sensoryFeedback(.success, trigger: saved)
            }
            .card()
        } else if let notFound {
            VStack(alignment: .leading, spacing: 8) {
                Label("\(notFound) 편을 찾지 못했어요", systemImage: "exclamationmark.triangle")
                    .font(.app(15, weight: .bold))
                    .foregroundStyle(Palette.warn)
                Text("오늘 인천국제공항을 오가는 여객편만 조회할 수 있어요. 편명을 다시 확인해 주세요.")
                    .font(.app(13))
                    .foregroundStyle(Palette.sub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    // MARK: 동작

    private var normalized: String {
        flightNumber.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    private func read(_ picked: UIImage) async {
        image = picked
        isReading = true
        readMessage = nil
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
            readMessage = "편명을 찾지 못했어요. 글자가 잘 보이게 다시 찍거나 아래에 직접 입력해 주세요."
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

    // MARK: 조각

    private func sectionTitle(_ number: String, _ title: String) -> some View {
        HStack(spacing: 8) {
            Text(number)
                .font(.board(12))
                .foregroundStyle(Palette.board)
                .frame(width: 22, height: 22)
                .background(Palette.amber, in: Circle())
            Text(title)
                .font(.app(16, weight: .bold))
                .foregroundStyle(Palette.ink)
        }
    }

    private func actionLabel(_ title: String, _ icon: String, filled: Bool) -> some View {
        Label(title, systemImage: icon)
            .font(.app(15, weight: .bold))
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .foregroundStyle(filled ? Palette.board : Palette.ink)
            .background(filled ? Palette.amber : Palette.raised,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
