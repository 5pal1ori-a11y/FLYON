import Foundation
import PDFKit
import UIKit
import UniformTypeIdentifiers
import Vision

// 첨부 파일에서 글자를 꺼낸다. 원본 파일은 앱에 보관하지 않는다.
//  - PDF: PDFKit 으로 글자 추출. 글자가 거의 없는 스캔본은 Vision 으로 글자 인식(OCR).
//  - 이미지: Vision 글자 인식. (이미지의 장면·사물 이해는 아직 지원하지 않는다.)
//  - TXT·CSV·MD·JSON: 그대로 읽는다.
//  - DOCX·XLSX: iOS 에 읽는 API 가 없어 서버(/v1/extract)에서 꺼낸다. 서버는 저장하지 않는다.

struct ExtractError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum FileExtractor {
    static let maxChars = 40_000          // 파일 하나에서 AI 에게 넘기는 글자 수
    static let maxPDFPages = 150
    static let maxOCRPages = 20
    static let maxUploadBytes = 8 * 1024 * 1024
    static let maxLocalBytes = 40 * 1024 * 1024

    static let supportedTypes: [UTType] = {
        var types: [UTType] = [.pdf, .plainText, .commaSeparatedText, .tabSeparatedText, .json, .image]
        for ext in ["docx", "xlsx", "md", "csv"] {
            if let type = UTType(filenameExtension: ext) { types.append(type) }
        }
        return types
    }()

    static func newID() -> String {
        "f" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10).lowercased()
    }

    private static func finish(name: String, kind: String, text: String, note: String, alreadyTruncated: Bool = false) throws -> AttachedFile {
        let cleaned = text.replacingOccurrences(of: "\u{0000}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw ExtractError(message: "읽을 수 있는 글자가 없습니다") }
        let truncated = alreadyTruncated || cleaned.count > maxChars
        let body = cleaned.count > maxChars ? String(cleaned.prefix(maxChars)) : cleaned
        let fullNote = truncated ? "\(note) · 앞부분만 분석" : note
        return AttachedFile(id: newID(), name: name, kind: kind, text: body, truncated: truncated, note: fullNote)
    }

    /// 파일 앱에서 고른 파일
    static func extract(url: URL) async throws -> AttachedFile {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size > maxLocalBytes { throw ExtractError(message: "파일이 너무 큽니다 (40MB 이하)") }

        switch ext {
        case "pdf":
            guard let document = PDFDocument(url: url) else { throw ExtractError(message: "PDF 를 열지 못했습니다") }
            if document.isLocked { throw ExtractError(message: "암호가 걸린 PDF 는 읽을 수 없습니다") }
            return try await extractPDF(document, name: name)
        case "docx", "xlsx":
            if size > maxUploadBytes { throw ExtractError(message: "파일이 너무 큽니다 (8MB 이하)") }
            let data = try Data(contentsOf: url)
            let document = try await AgentAPI.extract(data: data, fileName: name)
            let note = document.kind == "xlsx" ? "시트 \(max(document.sheets.count, 1))개" : "문서"
            return try finish(name: name, kind: document.kind, text: document.text, note: note, alreadyTruncated: document.truncated)
        case "png", "jpg", "jpeg", "heic", "heif", "gif", "bmp", "tiff", "webp":
            let data = try Data(contentsOf: url)
            return try await extractImage(data: data, name: name)
        default:
            let data = try Data(contentsOf: url)
            if let type = UTType(filenameExtension: ext), type.conforms(to: .image) {
                return try await extractImage(data: data, name: name)
            }
            guard let text = decodeText(data) else { throw ExtractError(message: "지원하지 않는 형식입니다") }
            let kind = (ext == "csv" || ext == "tsv") ? "csv" : "text"
            return try finish(name: name, kind: kind, text: text, note: kind == "csv" ? "표 데이터" : "텍스트")
        }
    }

    /// 사진 보관함에서 고른 이미지
    static func extractImage(data: Data, name: String) async throws -> AttachedFile {
        guard let image = UIImage(data: data)?.cgImage else { throw ExtractError(message: "이미지를 열지 못했습니다") }
        let text = try await recognizeText(in: image)
        return try finish(name: name, kind: "image", text: text, note: "이미지 글자 인식")
    }

    private static func decodeText(_ data: Data) -> String? {
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .utf16) { return text }
        // 한글 Windows 에서 저장한 CSV (EUC-KR / CP949)
        let korean = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
        return String(data: data, encoding: korean)
    }

    private static func extractPDF(_ document: PDFDocument, name: String) async throws -> AttachedFile {
        let total = document.pageCount
        guard total > 0 else { throw ExtractError(message: "PDF 에 페이지가 없습니다") }
        let pages = min(total, maxPDFPages)
        var parts: [String] = []
        var length = 0
        for index in 0..<pages {
            guard let page = document.page(at: index), let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { continue }
            parts.append("[\(index + 1)쪽]\n\(text)")
            length += text.count
            if length > maxChars { break }
        }

        // 글자가 거의 없으면 스캔본으로 보고 글자 인식을 한다.
        if length < 40 * min(pages, 5) {
            var recognized: [String] = []
            let ocrPages = min(total, maxOCRPages)
            for index in 0..<ocrPages {
                try Task.checkCancellation()
                guard let page = document.page(at: index) else { continue }
                let bounds = page.bounds(for: .mediaBox)
                let scale = min(2200 / max(bounds.width, bounds.height), 3)
                let image = page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
                guard let cgImage = image.cgImage else { continue }
                let text = try await recognizeText(in: cgImage)
                if !text.isEmpty { recognized.append("[\(index + 1)쪽]\n\(text)") }
            }
            let note = total > ocrPages ? "\(total)쪽 중 \(ocrPages)쪽 글자 인식" : "\(total)쪽 · 글자 인식"
            return try finish(name: name, kind: "pdf", text: recognized.joined(separator: "\n\n"), note: note, alreadyTruncated: total > ocrPages)
        }

        let note = total > pages ? "\(total)쪽 중 \(pages)쪽" : "\(total)쪽"
        return try finish(name: name, kind: "pdf", text: parts.joined(separator: "\n\n"), note: note, alreadyTruncated: total > pages)
    }

    private static func recognizeText(in image: CGImage) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["ko-KR", "en-US"]
                request.usesLanguageCorrection = true
                do {
                    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
                    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                    continuation.resume(returning: lines.joined(separator: "\n"))
                } catch {
                    continuation.resume(throwing: ExtractError(message: "글자를 인식하지 못했습니다"))
                }
            }
        }
    }
}
