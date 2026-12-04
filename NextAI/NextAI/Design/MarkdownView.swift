import SwiftUI
import UIKit

// 답변 표시용 마크다운. 제목, 문단, 목록, 표, 인용, 코드 블록, 구분선을 그린다.
// 굵게·기울임·링크 같은 글자 꾸밈은 AttributedString 의 인라인 해석을 쓴다.

enum MarkdownBlock: Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case list(items: [MarkdownListItem])
    case table(header: [String], rows: [[String]])
    case quote(String)
    case code(String)
    case rule
}

struct MarkdownListItem: Equatable {
    var marker: String   // "•" 또는 "1."
    var indent: Int
    var text: String
}

enum MarkdownParser {
    static func parse(_ source: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var list: [MarkdownListItem] = []
        var quote: [String] = []
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")

        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] }
            if !list.isEmpty { blocks.append(.list(items: list)); list = [] }
            if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: "\n"))); quote = [] }
        }

        var index = 0
        while index < lines.count {
            let raw = lines[index]
            let line = raw.trimmingCharacters(in: .whitespaces)

            if line.hasPrefix("```") {
                flush()
                var code: [String] = []
                index += 1
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[index])
                    index += 1
                }
                blocks.append(.code(code.joined(separator: "\n")))
                index += 1
                continue
            }
            if line.isEmpty { flush(); index += 1; continue }

            if line.hasPrefix("|"), index + 1 < lines.count, isTableSeparator(lines[index + 1]) {
                flush()
                let header = cells(line)
                var rows: [[String]] = []
                index += 2
                while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    var row = cells(lines[index])
                    while row.count < header.count { row.append("") }
                    rows.append(Array(row.prefix(header.count)))
                    index += 1
                }
                blocks.append(.table(header: header, rows: rows))
                continue
            }

            if let heading = heading(line) {
                flush()
                blocks.append(.heading(level: heading.0, text: heading.1))
            } else if isRule(line) {
                flush()
                blocks.append(.rule)
            } else if let item = listItem(raw) {
                if !paragraph.isEmpty || !quote.isEmpty { flush() }
                list.append(item)
            } else if line.hasPrefix(">") {
                if !paragraph.isEmpty || !list.isEmpty { flush() }
                quote.append(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))
            } else {
                if !list.isEmpty, raw.hasPrefix("  ") {
                    // 목록 항목이 다음 줄로 이어진 경우
                    list[list.count - 1].text += "\n" + line
                } else {
                    if !list.isEmpty || !quote.isEmpty { flush() }
                    paragraph.append(line)
                }
            }
            index += 1
        }
        flush()
        return blocks
    }

    private static func isRule(_ line: String) -> Bool {
        let marks = line.filter { $0 != " " }
        guard marks.count >= 3, let first = marks.first, first == "-" || first == "*" || first == "_" else { return false }
        return marks.allSatisfy { $0 == first }
    }

    private static func heading(_ line: String) -> (Int, String)? {
        var level = 0
        for character in line {
            if character == "#" { level += 1 } else { break }
        }
        guard level >= 1, level <= 6 else { return nil }
        let rest = line.dropFirst(level)
        guard rest.hasPrefix(" ") else { return nil }
        return (level, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func listItem(_ raw: String) -> MarkdownListItem? {
        let spaces = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        let line = raw.trimmingCharacters(in: .whitespaces)
        for bullet in ["- ", "* ", "• ", "+ "] where line.hasPrefix(bullet) {
            return MarkdownListItem(marker: "•", indent: min(spaces / 2, 3), text: String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces))
        }
        let digits = line.prefix { $0.isNumber }
        if !digits.isEmpty, digits.count <= 3 {
            let rest = line.dropFirst(digits.count)
            if rest.hasPrefix(". ") || rest.hasPrefix(") ") {
                return MarkdownListItem(marker: "\(digits).", indent: min(spaces / 2, 3), text: String(rest.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    private static func isTableSeparator(_ raw: String) -> Bool {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard line.hasPrefix("|"), line.contains("-") else { return false }
        return line.allSatisfy { "|-: ".contains($0) }
    }

    private static func cells(_ raw: String) -> [String] {
        var line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("|") { line.removeFirst() }
        if line.hasSuffix("|") { line.removeLast() }
        return line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let cleaned = text.replacingOccurrences(of: "<br>", with: "\n").replacingOccurrences(of: "<br/>", with: "\n")
        return (try? AttributedString(markdown: cleaned, options: options)) ?? AttributedString(cleaned)
    }
}

struct MarkdownView: View {
    let blocks: [MarkdownBlock]

    init(_ text: String) {
        blocks = MarkdownParser.parse(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(MarkdownParser.inline(text))
                .font(level <= 1 ? .title3.weight(.bold) : (level == 2 ? .headline : .subheadline.weight(.semibold)))
                .padding(.top, level <= 2 ? 6 : 2)
                .fixedSize(horizontal: false, vertical: true)
        case .paragraph(let text):
            Text(MarkdownParser.inline(text))
                .font(.body)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        case .list(let items):
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.marker)
                            .font(.body.monospacedDigit())
                            .foregroundStyle(Theme.muted)
                            .frame(minWidth: 14, alignment: .trailing)
                        Text(MarkdownParser.inline(item.text))
                            .font(.body)
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(item.indent) * 16)
                }
            }
        case .table(let header, let rows):
            MarkdownTable(header: header, rows: rows)
        case .quote(let text):
            Text(MarkdownParser.inline(text))
                .font(.body)
                .foregroundStyle(Theme.muted)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 12)
                .overlay(alignment: .leading) {
                    Rectangle().fill(Theme.line).frame(width: 2)
                }
        case .code(let text):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.system(.footnote, design: .monospaced))
                    .padding(12)
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
        case .rule:
            Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 2)
        }
    }
}

/// 표. 열 너비를 글자 길이로 먼저 정한 뒤 칸마다 그 너비를 고정한다.
/// (너비를 고정해야 여러 줄 칸의 높이가 정확히 계산되어 행이 겹치지 않는다.)
private struct MarkdownTable: View {
    let header: [String]
    let rows: [[String]]

    private static let maxColumnWidth: CGFloat = 240
    private static let minColumnWidth: CGFloat = 40

    private var columnWidths: [CGFloat] {
        let font = UIFont.preferredFont(forTextStyle: .subheadline)
        let bold = UIFont.systemFont(ofSize: font.pointSize, weight: .semibold)
        return header.indices.map { column in
            var widest: CGFloat = 0
            let cells = [header[column]] + rows.map { column < $0.count ? $0[column] : "" }
            for cell in cells {
                let plain = String(MarkdownParser.inline(cell).characters)
                for line in plain.components(separatedBy: "\n") {
                    let width = (line as NSString).size(withAttributes: [.font: bold]).width
                    widest = max(widest, width)
                    if widest >= MarkdownTable.maxColumnWidth { break }
                }
            }
            return min(MarkdownTable.maxColumnWidth, max(MarkdownTable.minColumnWidth, ceil(widest) + 2))
        }
    }

    var body: some View {
        let widths = columnWidths
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                row(header, widths: widths, isHeader: true)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, cells in
                    Rectangle().fill(Theme.line).frame(height: 1)
                    row(cells, widths: widths, isHeader: false)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 2)
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
    }

    private func row(_ cells: [String], widths: [CGFloat], isHeader: Bool) -> some View {
        HStack(alignment: .top, spacing: 18) {
            ForEach(Array(widths.enumerated()), id: \.offset) { index, width in
                Text(MarkdownParser.inline(index < cells.count ? cells[index] : ""))
                    .font(isHeader ? .footnote.weight(.semibold) : .subheadline)
                    .foregroundStyle(isHeader ? Theme.muted : Theme.ink)
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
                    .frame(width: width, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
    }
}
