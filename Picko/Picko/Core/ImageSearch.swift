import PhotosUI
import SwiftUI
import UIKit
import Vision

/// 사진 검색 준비: 기기에서 글자(브랜드·모델명)를 인식하고, 업로드용으로 크기를 줄인다.
enum ImageSearch {
    static func recognizeText(in image: UIImage) async -> String {
        guard let cgImage = image.cgImage else { return "" }
        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let lines = (request.results as? [VNRecognizedTextObservation] ?? [])
                    .compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: lines.joined(separator: " "))
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["ko-KR", "en-US"]
            request.usesLanguageCorrection = false
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try VNImageRequestHandler(cgImage: cgImage, orientation: .up).perform([request])
                } catch {
                    continuation.resume(returning: "")
                }
            }
        }
    }

    /// 장바구니·쿠폰 캡처용: 화면에 보이는 줄 순서(위→아래, 같은 줄은 왼쪽→오른쪽)를 지켜 줄바꿈으로 잇는다.
    /// 이미지는 기기 안에서만 처리한다.
    static func recognizeLines(in image: UIImage) async -> String {
        guard let cgImage = image.cgImage else { return "" }
        let orientation = cgOrientation(image.imageOrientation)
        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let found: [(text: String, box: CGRect)] = (request.results as? [VNRecognizedTextObservation] ?? [])
                    .compactMap { observation in
                        guard let text = observation.topCandidates(1).first?.string else { return nil }
                        return (text, observation.boundingBox)
                    }
                // Vision 좌표는 아래가 0 이라 midY 가 큰 것이 위쪽이다
                let sorted = found.sorted { $0.box.midY > $1.box.midY }
                var rows: [[(text: String, box: CGRect)]] = []
                for item in sorted {
                    if let last = rows.last?.first, abs(last.box.midY - item.box.midY) < max(last.box.height, item.box.height) * 0.5 {
                        rows[rows.count - 1].append(item)
                    } else {
                        rows.append([item])
                    }
                }
                let lines = rows.map { row in row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
                continuation.resume(returning: lines.joined(separator: "\n"))
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["ko-KR", "en-US"]
            request.usesLanguageCorrection = false
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try VNImageRequestHandler(cgImage: cgImage, orientation: orientation).perform([request])
                } catch {
                    continuation.resume(returning: "")
                }
            }
        }
    }

    private static func cgOrientation(_ orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }

    /// 긴 변 1280px 이하 JPEG. 서버 제한(5MB)을 넘지 않게 한다.
    static func uploadData(for image: UIImage) -> Data? {
        let maxSide: CGFloat = 1280
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }

    static func search(image: UIImage) async throws -> AgentResult {
        let text = await recognizeText(in: image)
        var fields: [String: String] = [:]
        if !text.isEmpty { fields["ocr_text"] = String(text.prefix(1500)) }
        return try await APIClient.shared.upload("/ai/image-search", fields: fields, fileField: "image", fileData: uploadData(for: image))
    }
}

/// 카메라 촬영(UIImagePickerController 래퍼)
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

/// "사진으로 검색" 공통 동작: 촬영/앨범 선택 → 이미지 전달
struct PhotoSourceModifier: ViewModifier {
    @Binding var isPresented: Bool
    let onImage: (UIImage) -> Void

    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var pickerItem: PhotosPickerItem?

    func body(content: Content) -> some View {
        content
            .confirmationDialog("사진으로 검색", isPresented: $isPresented, titleVisibility: .visible) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("사진 촬영") { showCamera = true }
                }
                Button("앨범에서 선택") { showLibrary = true }
                Button("취소", role: .cancel) {}
            } message: {
                Text("사진은 검색에만 쓰고 저장하지 않아요.")
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker(onImage: onImage).ignoresSafeArea()
            }
            .photosPicker(isPresented: $showLibrary, selection: $pickerItem, matching: .images)
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        onImage(image)
                    }
                    pickerItem = nil
                }
            }
    }
}

extension View {
    func photoSource(isPresented: Binding<Bool>, onImage: @escaping (UIImage) -> Void) -> some View {
        modifier(PhotoSourceModifier(isPresented: isPresented, onImage: onImage))
    }
}
