import UIKit
import Vision

/// 탑승권·e-티켓 사진에서 글자를 읽어 항공편명 후보를 뽑는다. 모든 처리는 기기 안에서 한다.
enum TicketScanner {
    /// 자주 보이는 항공사 2자리 코드. 여기 있는 코드로 시작하는 후보를 앞에 둔다.
    static let knownAirlines: Set<String> = [
        "KE", "OZ", "7C", "LJ", "TW", "BX", "RS", "ZE", "YP", "RF", "4V",
        "JL", "NH", "MM", "ZG", "CA", "MU", "CZ", "HO", "SC", "ZH", "CX", "HX", "UO", "CI", "BR", "IT",
        "SQ", "TR", "TG", "VN", "VJ", "PR", "5J", "MH", "D7", "AK", "GA", "QR", "EK", "EY", "TK",
        "AA", "DL", "UA", "AC", "HA", "AF", "KL", "LH", "BA", "AY", "LO", "QF", "NZ", "ET", "AI", "OM", "KC", "HY",
    ]

    static func recognizeText(in image: UIImage) async -> [String] {
        guard let cgImage = image.cgImage else { return [] }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-US", "ko-KR"]
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
            do {
                try handler.perform([request])
            } catch {
                return []
            }
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        }.value
    }

    /// 글자 줄들에서 편명처럼 생긴 것(항공사 코드 2자리 + 숫자 2~4자리)을 찾는다.
    static func flightNumbers(in lines: [String]) -> [String] {
        let pattern = #"(?<![A-Z0-9])([A-Z]{2}|[A-Z][0-9]|[0-9][A-Z])\s?([0-9]{2,4})(?![0-9A-Z])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var known: [String] = []
        var others: [String] = []
        for line in lines {
            let text = line.uppercased()
            let range = NSRange(text.startIndex..., in: text)
            for match in regex.matches(in: text, range: range) {
                guard let codeRange = Range(match.range(at: 1), in: text),
                      let numberRange = Range(match.range(at: 2), in: text) else { continue }
                let code = String(text[codeRange])
                let candidate = code + String(text[numberRange])
                if knownAirlines.contains(code) {
                    if !known.contains(candidate) { known.append(candidate) }
                } else if !others.contains(candidate) {
                    others.append(candidate)
                }
            }
        }
        return Array((known + others).prefix(8))
    }
}

extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
