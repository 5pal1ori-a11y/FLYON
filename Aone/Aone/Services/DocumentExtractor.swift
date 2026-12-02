import Compression
import Foundation
import PDFKit
import UIKit
import UniformTypeIdentifiers
import Vision

/// 가져온 파일에서 글을 꺼낸다. 모두 기기 안에서 처리하고, 원본 파일은 보관하지 않는다.
enum DocumentExtractor {
    enum ExtractError: Error {
        case unsupported
        case tooLarge
        case unreadable
        case noText

        var message: String {
            switch self {
            case .unsupported: return "지원하지 않는 파일 형식이에요. PDF, Word(docx), Excel(xlsx), CSV, TXT, MD, 이미지를 가져올 수 있어요."
            case .tooLarge: return "파일이 너무 커요. 20MB 이하 파일만 가져올 수 있어요."
            case .unreadable: return "파일을 읽지 못했어요. 파일이 손상되었거나 암호가 걸려 있을 수 있어요."
            case .noText: return "파일에서 글자를 찾지 못했어요."
            }
        }
    }

    struct Result {
        var kind: String
        var text: String
        var note: String?
    }

    static let maxBytes = 20 * 1024 * 1024
    static let maxCharacters = 300_000

    static let importTypes: [UTType] = {
        var types: [UTType] = [.pdf, .plainText, .commaSeparatedText, .image, .text]
        for ext in ["docx", "xlsx", "md"] {
            if let type = UTType(filenameExtension: ext) { types.append(type) }
        }
        return types
    }()

    /// 파일 선택기로 고른 파일
    static func extract(url: URL) async throws -> Result {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { throw ExtractError.unreadable }
        return try await extract(data: data, fileExtension: url.pathExtension.lowercased())
    }

    static func extract(data: Data, fileExtension ext: String) async throws -> Result {
        guard data.count <= maxBytes else { throw ExtractError.tooLarge }
        return try await Task.detached(priority: .userInitiated) { () throws -> Result in
            var result: Result
            switch ext {
            case "pdf":
                result = try pdf(data)
            case "docx":
                result = Result(kind: "docx", text: try docx(data))
            case "xlsx":
                result = Result(kind: "xlsx", text: try xlsx(data))
            case "csv":
                result = Result(kind: "csv", text: try plain(data))
            case "md", "markdown":
                result = Result(kind: "md", text: try plain(data))
            case "txt", "text", "log", "json":
                result = Result(kind: "txt", text: try plain(data))
            case "png", "jpg", "jpeg", "heic", "heif", "gif", "bmp", "tiff", "webp":
                result = try image(data)
            default:
                throw ExtractError.unsupported
            }
            result.text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !result.text.isEmpty else { throw ExtractError.noText }
            if result.text.count > maxCharacters {
                result.text = String(result.text.prefix(maxCharacters))
                result.note = "문서가 길어 앞부분 \(maxCharacters / 10000)만 자까지만 읽었어요."
            }
            return result
        }.value
    }

    // MARK: 텍스트

    private static func plain(_ data: Data) throws -> String {
        if let text = String(data: data, encoding: .utf8) { return text }
        // 한국어 윈도우에서 만든 파일 (EUC-KR / CP949)
        let korean = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
        if let text = String(data: data, encoding: korean) { return text }
        if let text = String(data: data, encoding: .utf16) { return text }
        throw ExtractError.unreadable
    }

    // MARK: PDF

    private static func pdf(_ data: Data) throws -> Result {
        guard let document = PDFDocument(data: data), !document.isLocked else { throw ExtractError.unreadable }
        var parts: [String] = []
        for index in 0..<document.pageCount {
            if let text = document.page(at: index)?.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                parts.append(text)
            }
        }
        if !parts.isEmpty {
            return Result(kind: "pdf", text: parts.joined(separator: "\n\n"))
        }
        // 글자 정보가 없는 스캔 PDF: 앞쪽 몇 쪽만 글자 인식을 한다.
        let limit = min(document.pageCount, 8)
        for index in 0..<limit {
            guard let page = document.page(at: index) else { continue }
            let thumbnail = page.thumbnail(of: CGSize(width: 1600, height: 2200), for: .mediaBox)
            if let cgImage = thumbnail.cgImage, let text = try? recognize(cgImage), !text.isEmpty {
                parts.append(text)
            }
        }
        var result = Result(kind: "pdf", text: parts.joined(separator: "\n\n"))
        result.note = document.pageCount > limit
            ? "스캔한 PDF라 글자 인식으로 앞 \(limit)쪽만 읽었어요. 인식이 틀린 곳이 있을 수 있어요."
            : "스캔한 PDF라 글자 인식으로 읽었어요. 인식이 틀린 곳이 있을 수 있어요."
        return result
    }

    // MARK: 이미지 (글자 인식)

    private static func image(_ data: Data) throws -> Result {
        guard let cgImage = UIImage(data: data)?.cgImage else { throw ExtractError.unreadable }
        let text = try recognize(cgImage)
        return Result(kind: "image", text: text, note: "이미지 속 글자만 인식했어요. 그림 자체의 내용은 분석하지 않아요.")
    }

    private static func recognize(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ko-KR", "en-US"]
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }

    // MARK: Word / Excel (zip 안의 XML)

    private static func docx(_ data: Data) throws -> String {
        let zip = try MiniZip(data)
        guard let xml = zip.string("word/document.xml") else { throw ExtractError.unreadable }
        var text = xml
        for (pattern, replacement) in [("</w:p>", "\n"), ("<w:br[^>]*/>", "\n"), ("<w:tab[^>]*/>", "\t"), ("</w:tc>", "\t")] {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return unescape(stripTags(text))
    }

    private static func xlsx(_ data: Data) throws -> String {
        let zip = try MiniZip(data)
        var shared: [String] = []
        if let xml = zip.string("xl/sharedStrings.xml") {
            for item in matches("<si>(.*?)</si>", in: xml) {
                let pieces = matches("<t[^>]*>(.*?)</t>", in: item)
                shared.append(unescape(pieces.joined()))
            }
        }
        let sheets = zip.names.filter { $0.hasPrefix("xl/worksheets/sheet") && $0.hasSuffix(".xml") }.sorted { $0.count == $1.count ? $0 < $1 : $0.count < $1.count }
        guard !sheets.isEmpty else { throw ExtractError.unreadable }
        var output: [String] = []
        for (index, name) in sheets.prefix(6).enumerated() {
            guard let xml = zip.string(name) else { continue }
            if sheets.count > 1 { output.append("[시트 \(index + 1)]") }
            for row in matches("<row[^>]*>(.*?)</row>", in: xml).prefix(2000) {
                var cells: [Int: String] = [:]
                var next = 0
                for cell in fullMatches("<c\\b([^>]*?)(?:/>|>(.*?)</c>)", in: row) {
                    let attributes = cell.count > 1 ? cell[1] : ""
                    let inner = cell.count > 2 ? cell[2] : ""
                    var column = next
                    if let ref = matches("r=\"([A-Z]+)[0-9]+\"", in: attributes).first {
                        column = ref.unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1
                    }
                    next = column + 1
                    var value = ""
                    if attributes.contains("t=\"s\"") {
                        if let v = matches("<v>(.*?)</v>", in: inner).first, let i = Int(v), i < shared.count { value = shared[i] }
                    } else if attributes.contains("t=\"inlineStr\"") {
                        value = unescape(matches("<t[^>]*>(.*?)</t>", in: inner).joined())
                    } else if let v = matches("<v>(.*?)</v>", in: inner).first {
                        value = unescape(v)
                    }
                    if !value.isEmpty, column >= 0, column < 200 { cells[column] = value }
                }
                guard let last = cells.keys.max() else { continue }
                output.append((0...last).map { cells[$0] ?? "" }.joined(separator: "\t"))
            }
        }
        return output.joined(separator: "\n")
    }

    /// 첫 번째 괄호 묶음만 모아 돌려준다.
    private static func matches(_ pattern: String, in text: String) -> [String] {
        fullMatches(pattern, in: text).compactMap { $0.count > 1 ? $0[1] : nil }
    }

    private static func fullMatches(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let source = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map { match in
            (0..<match.numberOfRanges).map { index in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : source.substring(with: range)
            }
        }
    }

    private static func stripTags(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }

    private static func unescape(_ text: String) -> String {
        stripTags(text)
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}

/// docx/xlsx 를 읽기 위한 최소한의 zip 읽기. (저장·deflate 방식만, zip64·암호 미지원)
struct MiniZip {
    private struct Entry {
        let method: Int
        let compressedSize: Int
        let size: Int
        let offset: Int
    }

    private let bytes: [UInt8]
    private var entries: [String: Entry] = [:]

    var names: [String] { Array(entries.keys) }

    init(_ data: Data) throws {
        bytes = [UInt8](data)
        let count = bytes.count
        guard count > 22 else { throw DocumentExtractor.ExtractError.unreadable }
        // 끝에서부터 중앙 디렉터리 끝 표시(PK\5\6)를 찾는다.
        var end = -1
        var index = count - 22
        let stop = max(0, count - 22 - 65_535)
        while index >= stop {
            if bytes[index] == 0x50, bytes[index + 1] == 0x4B, bytes[index + 2] == 0x05, bytes[index + 3] == 0x06 {
                end = index
                break
            }
            index -= 1
        }
        guard end >= 0 else { throw DocumentExtractor.ExtractError.unreadable }
        let total = u16(end + 10)
        var position = u32(end + 16)
        for _ in 0..<total {
            guard position + 46 <= count, u32(position) == 0x02014B50 else { break }
            let method = u16(position + 10)
            let compressedSize = u32(position + 20)
            let size = u32(position + 24)
            let nameLength = u16(position + 28)
            let extraLength = u16(position + 30)
            let commentLength = u16(position + 32)
            let offset = u32(position + 42)
            guard position + 46 + nameLength <= count else { break }
            let name = String(decoding: bytes[(position + 46)..<(position + 46 + nameLength)], as: UTF8.self)
            entries[name] = Entry(method: method, compressedSize: compressedSize, size: size, offset: offset)
            position += 46 + nameLength + extraLength + commentLength
        }
    }

    private func u16(_ offset: Int) -> Int {
        Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
    }

    private func u32(_ offset: Int) -> Int {
        Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 | Int(bytes[offset + 2]) << 16 | Int(bytes[offset + 3]) << 24
    }

    func string(_ name: String) -> String? {
        guard let data = data(name) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    func data(_ name: String) -> [UInt8]? {
        guard let entry = entries[name] else { return nil }
        let header = entry.offset
        guard header >= 0, header + 30 <= bytes.count, u32(header) == 0x04034B50 else { return nil }
        let start = header + 30 + u16(header + 26) + u16(header + 28)
        guard entry.compressedSize >= 0, start + entry.compressedSize <= bytes.count else { return nil }
        // 압축을 풀었을 때 지나치게 큰 항목은 읽지 않는다. (압축 폭탄 방지)
        guard entry.size >= 0, entry.size <= 60 * 1024 * 1024 else { return nil }
        if entry.method == 0 {
            return Array(bytes[start..<(start + entry.compressedSize)])
        }
        guard entry.method == 8, entry.size > 0 else { return entry.size == 0 ? [] : nil }
        var output = [UInt8](repeating: 0, count: entry.size)
        let written = bytes.withUnsafeBufferPointer { source -> Int in
            guard let base = source.baseAddress else { return 0 }
            return output.withUnsafeMutableBufferPointer { destination -> Int in
                guard let target = destination.baseAddress else { return 0 }
                return compression_decode_buffer(target, entry.size, base + start, entry.compressedSize, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == entry.size else { return nil }
        return output
    }
}
