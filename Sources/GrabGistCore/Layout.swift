import CoreGraphics
import Foundation

/// One line of text found by OCR. `box` is in Vision's normalized space:
/// 0...1 on both axes, origin at the bottom-left.
public struct RecognizedLine: Sendable, Equatable {
    public var text: String
    public var box: CGRect

    public init(text: String, box: CGRect) {
        self.text = text
        self.box = box
    }
}

/// A visual row of the image: one or more pieces of text at the same height.
public struct LayoutRow: Sendable, Equatable {
    /// Text pieces from left to right. More than one means visible columns.
    public var cells: [String]
    /// Leading indentation in characters, relative to the leftmost text in the image.
    public var indent: Int
    /// True when a visible vertical gap separates this row from the previous one.
    public var startsParagraph: Bool

    public init(cells: [String], indent: Int = 0, startsParagraph: Bool = false) {
        self.cells = cells
        self.indent = indent
        self.startsParagraph = startsParagraph
    }
}

/// Turns OCR boxes back into reading-order rows, columns, paragraphs and indentation.
public enum LayoutAnalyzer {
    private struct Piece {
        var text: String
        var rect: CGRect
    }

    /// - Parameter imageSize: pixel size of the image, so that horizontal and
    ///   vertical distances are compared in the same unit.
    public static func rows(from lines: [RecognizedLine], imageSize: CGSize = CGSize(width: 1, height: 1)) -> [LayoutRow] {
        let pieces = lines
            .filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { line in
                Piece(text: line.text, rect: CGRect(
                    x: line.box.minX * imageSize.width,
                    y: line.box.minY * imageSize.height,
                    width: line.box.width * imageSize.width,
                    height: line.box.height * imageSize.height
                ))
            }
        guard !pieces.isEmpty else { return [] }

        let lineHeight = median(pieces.map { $0.rect.height })
        let charWidth = max(median(pieces.map { $0.rect.width / CGFloat(max($0.text.count, 1)) }), 0.0001)

        // Top of the page first (Vision's y grows upward).
        let sorted = pieces.sorted { $0.rect.midY > $1.rect.midY }

        // Pieces whose vertical centers are close belong to one row.
        var groups: [[Piece]] = []
        for piece in sorted {
            if let anchor = groups.last?.first, abs(anchor.rect.midY - piece.rect.midY) < lineHeight * 0.5 {
                groups[groups.count - 1].append(piece)
            } else {
                groups.append([piece])
            }
        }

        let leftEdge = pieces.map { $0.rect.minX }.min() ?? 0
        var rows: [LayoutRow] = []
        var previousBottom: CGFloat?
        for group in groups {
            let ordered = group.sorted { $0.rect.minX < $1.rect.minX }
            var cells: [String] = []
            var cellRight = -CGFloat.infinity
            for piece in ordered {
                if cells.isEmpty || piece.rect.minX - cellRight > charWidth * 2 {
                    cells.append(piece.text)
                } else {
                    cells[cells.count - 1] += " " + piece.text
                }
                cellRight = max(cellRight, piece.rect.maxX)
            }
            let top = group.map { $0.rect.maxY }.max() ?? 0
            let bottom = group.map { $0.rect.minY }.min() ?? 0
            let startsParagraph = previousBottom.map { $0 - top > lineHeight * 0.9 } ?? false
            let indent = Int(((ordered[0].rect.minX - leftEdge) / charWidth).rounded())
            rows.append(LayoutRow(cells: cells, indent: indent >= 2 ? indent : 0, startsParagraph: startsParagraph))
            previousBottom = bottom
        }
        return rows
    }

    private static func median(_ values: [CGFloat]) -> CGFloat {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }
}

/// Plain text: rows on their own lines, columns separated by tabs (they paste
/// into spreadsheets as cells), indentation kept, blank line between paragraphs.
public enum PlainTextRenderer {
    public static func render(_ rows: [LayoutRow]) -> String {
        var out: [String] = []
        for row in rows {
            if row.startsParagraph, !out.isEmpty { out.append("") }
            out.append(String(repeating: " ", count: row.indent) + row.cells.joined(separator: "\t"))
        }
        return out.joined(separator: "\n")
    }
}

/// Best-effort Markdown from layout alone: tables from aligned columns, lists
/// from bullet characters, paragraphs from vertical gaps.
public enum MarkdownRenderer {
    static let bulletPrefixes: [Character] = ["•", "◦", "▪", "●", "·", "‣", "⁃", "–", "*", "-"]

    public static func render(_ rows: [LayoutRow]) -> String {
        var blocks: [String] = []
        var paragraph: [String] = []
        var index = 0

        func flushParagraph() {
            if !paragraph.isEmpty {
                blocks.append(paragraph.joined(separator: "\n"))
                paragraph.removeAll()
            }
        }

        while index < rows.count {
            let row = rows[index]

            // A table: two or more consecutive rows with the same number (>= 2) of cells.
            if row.cells.count >= 2 {
                var end = index + 1
                while end < rows.count, rows[end].cells.count == row.cells.count, !rows[end].startsParagraph {
                    end += 1
                }
                if end - index >= 2 {
                    flushParagraph()
                    blocks.append(table(Array(rows[index..<end])))
                    index = end
                    continue
                }
            }

            if row.startsParagraph { flushParagraph() }
            let line = row.cells.joined(separator: " ")
            paragraph.append(listItem(line) ?? line)
            index += 1
        }
        flushParagraph()
        return blocks.joined(separator: "\n\n")
    }

    /// "• Milk" becomes "- Milk". "-5" and "*emphasis*" are left alone.
    static func listItem(_ line: String) -> String? {
        guard let first = line.first, bulletPrefixes.contains(first) else { return nil }
        let afterBullet = line.dropFirst()
        if "-*".contains(first), afterBullet.first != " " { return nil }
        let rest = afterBullet.trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? nil : "- " + rest
    }

    static func table(_ rows: [LayoutRow]) -> String {
        func line(_ cells: [String]) -> String {
            "| " + cells.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |"
        }
        let header = line(rows[0].cells)
        let separator = "|" + Array(repeating: " --- |", count: rows[0].cells.count).joined()
        let body = rows.dropFirst().map { line($0.cells) }
        return ([header, separator] + body).joined(separator: "\n")
    }
}
